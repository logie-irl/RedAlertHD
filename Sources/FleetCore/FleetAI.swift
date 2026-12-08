import Foundation

/// A plain computer opponent. It plays through the same commands as a person, sees only its own
/// hand, and never looks at the random generator.
public enum FleetAI {

    public static func nextCommand(in s: FleetState) -> FleetCommand? {
        guard s.winner == nil else { return nil }
        if let p = s.pending { return answer(p, in: s) }
        switch s.phase {
        case .gameOver:
            return nil
        case .playCard:
            return chooseCard(in: s)
        case .order:
            // Free stars first, if the card is in hand.
            if FleetEngine.canPlay(.improvedLogistics, s.active, in: s),
               let card = s.combatHand(s.active).first(where: { $0.kind == .improvedLogistics }) {
                return .playCombat(card: card.id, unit: nil)
            }
            return .order(chooseOrders(in: s))
        case .action:
            if !s.battleStarted && s.moved.isEmpty, let repair = chooseRepair(in: s) { return repair }
            if !s.battleStarted, let move = chooseMove(in: s) { return move }
            if let attack = chooseAttack(in: s) { return attack }
            // Take a combat card while the hand is short, otherwise the two stars.
            return .endTurnWith(drawCombat: s.combatHand(s.active).count < 3, discard: nil)
        }
    }

    // MARK: Decisions owed

    private static func answer(_ p: Pending, in s: FleetState) -> FleetCommand {
        switch p {
        case .redAlert(let e, let canDisregard, let canEngineer):
            if canDisregard { return .disregard }
            guard let d = s.unit(e.defender) else { return .retire(path: []) }
            // Two or more red alerts on a ship worth keeping in line: call the engineers.
            if e.redAlerts >= 2, d.shipClass != .fighter, FleetEngine.canPlay(.superiorEngineers, d.faction, in: s),
               let card = s.combatHand(d.faction).first(where: { $0.kind == .superiorEngineers }) {
                return .playCombat(card: card.id, unit: nil)
            }
            // Spend stars to hold the line with the bigger ships.
            if canEngineer && d.shipClass == .capital { return .engineer }
            let paths = FleetEngine.retirePaths(for: d, steps: e.redAlerts * 2, in: s)
            // Prefer a path that passes through nothing dangerous.
            let safest = paths.min { risk($0, for: d, in: s) < risk($1, for: d, in: s) }
            return .retire(path: safest ?? [])
        case .battleBack(let e):
            guard let d = s.unit(e.defender), let a = s.unit(e.attacker),
                  let dice = FleetEngine.attackDice(attacker: d, target: a, in: s) else { return .battleBack(false) }
            if FleetEngine.canPlay(.battleBack, d.faction, in: s), s.starCount(d.faction) >= 1,
               let card = s.combatHand(d.faction).first(where: { $0.kind == .battleBack }) {
                return .battleBackWith(card.id)
            }
            let stars = s.starCount(d.faction)
            return .battleBack(stars >= 2 && (dice >= 3 || (dice >= 2 && stars >= 4)))
        case .pursuit(let e):
            guard s.unit(e.attacker) != nil else { return .pursue(false) }
            return .pursue(s.board.feature(at: e.defenderHex) == nil)
        case .keepCard(let cards):
            return .keep(cards.first?.id ?? "")
        case .declared(let e):
            // Strike first when a close-quarters attack comes in and the card is to hand.
            if let card = FleetEngine.reactionCards(to: e, in: s).first(where: { $0.kind == .ambush }) { return .react(card.id) }
            if let card = FleetEngine.firstStrike(against: e, in: s) { return .react(card.id) }
            return .pass
        case .rolled(let e, let faces, let attackerAsks):
            let asker = s.unit(attackerAsks ? e.attacker : e.defender)
            let wanted: CombatKind = attackerAsks ? .capitalShipSuperPhaser : .evasiveManoeuvres
            let worthIt = attackerAsks ? faces.contains(.redAlert) : faces.filter { $0 == .blast }.count >= 2
            if worthIt, let f = asker?.faction, let card = s.combatHand(f).first(where: { $0.kind == wanted }) {
                return .react(card.id)
            }
            return .pass
        case .jam:
            return .pass
        case .pickCombat(let cards, let espionage):
            // Hand back the cheapest card; take the dearest.
            let sorted = cards.sorted { $0.kind.starCost < $1.kind.starCost }
            return .keep((espionage ? sorted.first : sorted.last)?.id ?? "")
        }
    }

    private static func risk(_ path: [Hex], for u: FleetUnit, in s: FleetState) -> Int {
        var r = 0
        for h in path {
            if let other = s.unit(at: h) { r += other.faction == u.faction ? 1 : 2 }
            if s.board.feature(at: h) == .asteroid { r += 1 }
        }
        return r
    }

    // MARK: Cards and orders

    private static func chooseCard(in s: FleetState) -> FleetCommand {
        let hand = s.hand(s.active)
        let playable = hand.filter { !$0.kind.isReaction }
        guard !playable.isEmpty else { return .endTurn }
        var best = playable[0]
        var bestValue = -1
        for card in playable {
            var t = s
            t.played = card
            t.orderCount = hand.count
            t.phase = .order
            t.effective = nil
            t.mirrored = false
            if card.kind == .counterAttack, let copied = s.lastCommand[s.active.opponent.rawValue] {
                t.effective = copied
                t.mirrored = true
            }
            var value = chooseOrders(in: t).count * 10 + (card.kind == .scout ? 3 : 0)
            // The dice for I'm in Command are not rolled yet: expect about half the hand.
            if card.kind == .imInCommand { value = hand.count * 5 + 6 }
            // Light speed brings no combat: only worth it when nothing can shoot anyway.
            if card.kind == .lightSpeed { value = value / 3 }
            if value > bestValue {
                best = card
                bestValue = value
            }
        }
        return .playCard(best.id)
    }

    /// Greedy: take the units nearest the enemy first, as long as the card still allows the set.
    private static func chooseOrders(in s: FleetState) -> [Int] {
        let enemies = s.units(of: s.active.opponent)
        let mine = s.units(of: s.active).sorted { a, b in
            let da = nearest(a.position, enemies), db = nearest(b.position, enemies)
            return da != db ? da < db : a.id < b.id
        }
        // Direct from Star Base costs a star a unit: keep two in reserve.
        var limit = mine.count
        if s.kindInPlay == .directFromStarBase { limit = max(0, s.starCount(s.active) - 2) }
        var chosen: [Int] = []
        for u in mine where chosen.count < limit && FleetEngine.canOrder(chosen + [u.id], in: s) {
            chosen.append(u.id)
        }
        return chosen
    }

    private static func nearest(_ h: Hex, _ units: [FleetUnit]) -> Int {
        units.map { $0.position.distance(to: h) }.min() ?? 99
    }

    // MARK: Moving and fighting

    /// The value of standing on a hex: the best attack available from it, then closeness.
    private static func standing(_ u: FleetUnit, at h: Hex, in s: FleetState, entering: Bool) -> Int {
        var t = s
        guard let i = t.index(of: u.id) else { return 0 }
        t.units[i].position = h
        let feature = s.board.feature(at: h)
        if entering && feature == .planet && u.type != .fighter { t.enteredPlanet.append(u.id) }
        var best = 0
        for enemy in t.units where enemy.faction != u.faction {
            if let dice = FleetEngine.attackDice(attacker: t.units[i], target: enemy, in: t) {
                best = max(best, dice * 10 + (4 - min(4, enemy.ships)))
            }
        }
        var value = best * 10 - nearest(h, s.units(of: u.faction.opponent))
        if entering && feature == .asteroid { value -= 15 }
        return value
    }

    /// Clear a red alert marker from an ordered unit when a star can be spared.
    private static func chooseRepair(in s: FleetState) -> FleetCommand? {
        guard s.starCount(s.active) >= 1 else { return nil }
        for id in s.ordered {
            if let u = s.unit(id), u.redAlertMarker { return .clearMarker(id) }
        }
        return nil
    }

    private static func chooseMove(in s: FleetState) -> FleetCommand? {
        for id in s.ordered {
            guard let u = s.unit(id), FleetEngine.canMove(u, in: s), !s.moved.contains(id) else { continue }
            let here = standing(u, at: u.position, in: s, entering: false)
            var bestHex: Hex? = nil
            var bestValue = here
            let options = FleetEngine.reach(of: u, fullImpulse: false, in: s)
            for h in options.keys.sorted(by: { $0.row != $1.row ? $0.row < $1.row : $0.col < $1.col }) {
                let value = standing(u, at: h, in: s, entering: true)
                if value > bestValue {
                    bestValue = value
                    bestHex = h
                }
            }
            if let h = bestHex { return .move(unit: id, to: h, fullImpulse: false) }
        }
        return nil
    }

    private static func chooseAttack(in s: FleetState) -> FleetCommand? {
        var candidates = s.ordered.filter { id in s.unit(id).map { FleetEngine.canAttack($0, in: s) } ?? false }
        if let b = s.bonus { candidates.insert(b, at: 0) }
        for id in candidates {
            guard let u = s.unit(id) else { continue }
            var best: (target: Int, value: Int)? = nil
            for targetID in FleetEngine.targets(of: u, in: s) {
                guard let d = s.unit(targetID), let dice = FleetEngine.attackDice(attacker: u, target: d, in: s) else { continue }
                let value = dice * 10 + d.victoryPoints - d.ships
                if best == nil || value > best!.value { best = (targetID, value) }
            }
            if let b = best {
                // Add a combat card for extra dice when one fits and two stars would be left over.
                if let d = s.unit(b.target), !s.combatPlayed.contains(u.faction.rawValue) {
                    let close = u.position.distance(to: d.position) == 1
                    for card in s.combatHand(u.faction) where card.kind.timing == .onAttack {
                        if card.kind.attackBonus(attacker: u, target: d, closeQuarters: close) != nil,
                           s.starCount(u.faction) >= card.kind.starCost + 2 {
                            return .attackWith(unit: id, target: b.target, card: card.id)
                        }
                    }
                }
                return .attack(unit: id, target: b.target)
            }
        }
        return nil
    }
}
