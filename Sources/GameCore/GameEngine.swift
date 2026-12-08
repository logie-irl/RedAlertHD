import Foundation

public struct AttackPreview: Codable, Sendable, Hashable {
    public let attackerID: Int
    public let targetID: Int
    public let target: HexCoord
    public let range: Int
    public let isClose: Bool
    public let baseDice: Int
    public let attackerPenalty: Int
    public let dice: Int
    public let ignoreSoldiers: Int
    public let ignoreFlags: Int
    public let targetStrength: Int
    public let expectedHits: Double
    public let retreatChance: Double
    public let eliminationChance: Double
    public var cardNotes: [String] = []
    /// Deadly sides score hits (close combat; Bomber at range 2).
    public var deadlyHits = false

    public var notes: [String] {
        var n: [String] = [isClose ? "Close combat: Soldier, Burst and Deadly hit." : "Ranged fire: Soldier and Burst hit."]
        n.append(contentsOf: cardNotes)
        if attackerPenalty > 0 { n.append("Attacker entered difficult terrain: −\(attackerPenalty) die.") }
        if ignoreSoldiers > 0 { n.append("Target terrain ignores \(ignoreSoldiers) Soldier symbol(s).") }
        if ignoreFlags >= 99 { n.append("Every Flag is ignored.") }
        else if ignoreFlags > 0 { n.append("Target terrain ignores \(ignoreFlags) Flag(s).") }
        return n
    }
}

/// Exact combat odds by enumerating every die outcome (dice counts are small).
public enum Dice {
    public struct Outcome: Sendable { public var hits: Int; public var flags: Int; public var hq: Int }

    public static func score(_ faces: [DieFace], close: Bool, ignoreSoldiers: Int, ignoreFlags: Int) -> Outcome {
        let soldiers = faces.filter { $0 == .soldier }.count
        var hits = max(0, soldiers - ignoreSoldiers) + faces.filter { $0 == .burst }.count
        if close { hits += faces.filter { $0 == .deadly }.count }
        let flags = max(0, faces.filter { $0 == .flag }.count - ignoreFlags)
        return Outcome(hits: hits, flags: flags, hq: faces.filter { $0 == .hq }.count)
    }

    /// (expected hits, P(retreat flag but survives), P(eliminated by hits alone)).
    /// Exact, via the multinomial distribution over symbol counts (no per-roll enumeration).
    public static func odds(dice: Int, close: Bool, ignoreSoldiers: Int, ignoreFlags: Int,
                            strength: Int) -> (Double, Double, Double) {
        guard dice > 0 else { return (0, 0, 0) }
        let n = min(dice, 12)
        var fact = [1.0]
        for i in 1...n { fact.append(fact[i - 1] * Double(i)) }
        let pSoldier = 2.0 / 6.0, pOther = 1.0 / 6.0
        var eh = 0.0, flagged = 0.0, killed = 0.0
        for so in 0...n {
            for bu in 0...(n - so) {
                for hq in 0...(n - so - bu) {
                    for fl in 0...(n - so - bu - hq) {
                        let de = n - so - bu - hq - fl
                        let ways = fact[n] / (fact[so] * fact[bu] * fact[hq] * fact[fl] * fact[de])
                        let p = ways * pow(pSoldier, Double(so)) * pow(pOther, Double(n - so))
                        let hits = max(0, so - ignoreSoldiers) + bu + (close ? de : 0)
                        eh += p * Double(hits)
                        if hits >= strength { killed += p } else if fl > ignoreFlags { flagged += p }
                    }
                }
            }
        }
        return (eh, flagged, killed)
    }
}

/// The deterministic rules engine. The only way to change a GameState.
public enum GameEngine {

    // MARK: Setup

    public static func newGame(scenario: ScenarioDefinition, seed: UInt64,
                               cards: [CardDefinition] = CardLibrary.standard,
                               combatCards: [CombatCardDefinition] = CombatLibrary.standard,
                               houseCards: Bool = false) -> GameState {
        var rng = SeededRNG(seed: seed)
        var units: [BattleUnit] = []
        let map = scenario.makeMap()
        for (i, p) in scenario.units.enumerated() where map.contains(HexCoord(p.col, p.row)) {
            if p.kind == .tank {
                // A tank's strength is its tokens plus the model itself.
                let model = p.tank ?? .markIVMale
                let full = max(0, p.tokens ?? model.spec.tokens) + 1
                var unit = BattleUnit(id: i + 1, side: p.side, kind: .tank, position: HexCoord(p.col, p.row),
                                      strength: min(p.strength ?? full, full), fullStrength: full)
                var tank = TankState(model: model)
                tank.captured = p.captured ?? false
                tank.tokenMedals = p.tokenMedals
                tank.alwaysOrdered = p.alwaysOrdered
                if p.immobile == true {
                    tank.immobile = true
                    tank.condition = .boggedDown
                }
                unit.tank = tank
                units.append(unit)
                continue
            }
            units.append(BattleUnit(id: i + 1, side: p.side, kind: p.kind,
                                    position: HexCoord(p.col, p.row),
                                    strength: p.strength ?? p.kind.def.maxStrength,
                                    bomber: (p.bomber ?? false) && p.kind == .infantry,
                                    fullStrength: p.kind.def.maxStrength))
            if let sp = p.specialist, sp.canJoin(p.kind) { units[units.count - 1].specialist = sp }
        }
        UnitNames.assign(to: &units, seed: seed, nations: scenario.resolvedNations)
        // One command deck shared by both players, as in the box.
        var deck = CardLibrary.makeDeck(from: cards)
        rng.shuffle(&deck)
        var hands: [Side: [CommandCard]] = [:]
        var sizes: [Side: Int] = [:]
        for side in [scenario.firstSide, scenario.firstSide.opponent] {
            let n = min(scenario.assets(side).openingHand ?? scenario.assets(side).commandCards, deck.count)
            sizes[side] = scenario.assets(side).commandCards
            hands[side] = Array(deck.prefix(n))
            deck.removeFirst(n)
        }
        var rules = MatchRules(handSize: scenario.handSize, medalsToWin: scenario.medalsToWin, firstSide: scenario.firstSide)
        rules.handSizes = sizes
        rules.combatHandLimit = scenario.combatHandLimit ?? 5
        var state = GameState(
            scenarioName: scenario.name, map: map, units: units,
            rules: rules,
            activeSide: scenario.firstSide, turn: 1, phase: .playCard,
            hands: hands, decks: [:], discards: [:],
            activeCard: nil, ordered: [], moved: [:], attacked: [],
            medals: [.british: 0, .german: 0],
            hq: [.british: scenario.assets(.british).hq, .german: scenario.assets(.german).hq], rng: rng,
            log: ["Battle begins: \(scenario.name)."], history: [], seed: seed, winner: nil)
        state.commandDeck = deck
        // One shared combat deck; each side starts with the scenario's number of cards.
        var combatDeck = CombatLibrary.makeDeck(from: combatCards + (houseCards ? CombatLibrary.house : []))
        state.rng.shuffle(&combatDeck)
        state.combatDeck = combatDeck
        for side in Side.allCases {
            for _ in 0..<scenario.assets(side).combatCards { drawCombatCard(for: side, &state) }
        }
        // Scenario rules.
        var sr = ScenarioRules()
        sr.artillery = [.british: scenario.assets(.british).artillery, .german: scenario.assets(.german).artillery]
        sr.breakthroughSide = scenario.breakthroughSide
        sr.timePressureSide = scenario.timePressureSide
        sr.concealedTanks = scenario.concealedTanks
        sr.nations = scenario.resolvedNations
        sr.observation = scenario.observation
        if let n = scenario.britishName { sr.sideNames[.british] = n }
        sr.specialRules = scenario.specialRules ?? []
        state.scenarioRules = sr
        var setup: [GameEvent] = []
        state.objectives = scenario.allMedalObjectives
        for (i, o) in state.objectives.enumerated() {
            if let h = o.initialHolder {
                state.objectiveHolders[i] = h
                state.medals[h, default: 0] += o.value
            }
        }
        // Who moves first: fixed, or both roll two targeting dice (re-roll ties).
        if scenario.rollForFirstPlayer == true {
            var b = 0, g = 0
            repeat {
                b = state.rng.rollDie() + state.rng.rollDie()
                g = state.rng.rollDie() + state.rng.rollDie()
            } while b == g
            let first: Side = b > g ? .british : .german
            state.rules.firstSide = first
            state.activeSide = first
            setup.append(.firstPlayerRolled(british: b, german: g, first: first))
        }
        // No-Man's-Land shelling, rolled by the scenario's starting (or named) player.
        if let rows = scenario.noMansLandRows, !rows.isEmpty {
            shellNoMansLand(rows: rows, by: scenario.shellingSide ?? state.activeSide, &state, &setup)
        }
        // Scenario set-up choices (Bombers placed by each side, in order).
        state.pendingBombers = (scenario.bomberPlacement ?? []).filter { $0.count > 0 }
        if !state.pendingBombers.isEmpty { state.phase = .setup }
        startOfTurn(&state, &setup)
        updateObjectives(&state, &setup)
        state.log.append(contentsOf: setup.map(\.description))
        if houseCards { state.houseCards = true }
        return state
    }

    // MARK: Queries (used by UI and AI; never mutate)

    /// No choice or reaction is waiting to be answered.
    static func nothingPending(_ s: GameState) -> Bool {
        s.pendingReaction == nil && s.pendingChoice == nil && s.pendingReplacements == nil
            && s.attackInProgress == nil && s.pendingArtillery == nil && s.pendingReconDraw.isEmpty
    }

    public static func canAct(_ u: BattleUnit, in s: GameState) -> Bool {
        guard s.winner == nil, s.phase == .act, u.side == s.activeSide, s.activeCard != nil,
              s.pendingReconDraw.isEmpty, s.pendingChoice == nil, s.pendingReplacements == nil else { return false }
        if s.ordered.contains(u.id) { return true }
        // A tank a scenario orders every turn acts on top of the command card (see `order`).
        if u.tank?.alwaysOrdered == true { return s.orderPlan.mode == .normal || s.orderPlan.mode == .infantryAssault }
        return canOrder(id: u.id, at: u.position, kind: u.kind, in: s)
    }

    public static func eligibleUnits(in s: GameState) -> [BattleUnit] {
        s.units.filter { canAct($0, in: s) }
    }

    /// Hexes reachable from `start` within `allowance`, and their cost. Units block, except friendly
    /// units when `throughFriends` (Rush & Rotation); terrain that ends movement stops the unit unless
    /// `ignoreStops` (Rush & Rotation, Trench Raid).
    static func reach(_ u: BattleUnit, from start: HexCoord? = nil, allowance: Int, ignoreStops: Bool = false,
                      throughFriends: Bool = false, in s: GameState) -> [HexCoord: Int] {
        let origin = start ?? u.position
        var best: [HexCoord: Int] = [:]
        var cheapest: [HexCoord: Int] = [origin: 0]
        var frontier: [(HexCoord, Int)] = [(origin, 0)]
        while !frontier.isEmpty {
            let (p, cost) = frontier.removeFirst()
            if p != origin && !ignoreStops && s.map.rules(at: p).stopsMovement { continue }
            for n in p.neighbors() where s.map.contains(n) {
                let occupant = s.unit(at: n)
                if let o = occupant, o.id != u.id, !(throughFriends && o.side == u.side) { continue }
                if s.map.terrain(at: n).isImpassable(for: u.kind) { continue }
                let nc = cost + s.map.rules(at: n).moveCost
                guard nc <= allowance else { continue }
                if let b = cheapest[n], b <= nc { continue }
                cheapest[n] = nc
                frontier.append((n, nc))
                if occupant == nil { best[n] = nc }
            }
        }
        return best
    }

    /// Reposition: an ordered machine gun or mortar that has battled (and not moved) may still move.
    public static func canRepositionAfterBattle(_ u: BattleUnit, in s: GameState) -> Bool {
        s.effects.contains(.reposition) && (u.kind == .machineGun || u.kind == .mortar) && u.side == s.activeSide
            && s.attacked.contains(u.id) && s.moved[u.id] == nil && !s.repositioned.contains(u.id)
            && s.ordered.contains(u.id) && s.attackInProgress == nil
    }

    /// Reachable hexes and their movement cost.
    public static func legalMoves(for unitID: Int, in s: GameState) -> [HexCoord: Int] {
        guard let u = s.unit(unitID), canAct(u, in: s), s.pendingReaction == nil, s.attackInProgress == nil else { return [:] }
        if u.kind == .tank { return tankMoves(u, in: s) }
        // Advance Over the Top: the bonus hexes straight after the unit's normal move.
        if let x = s.pendingExtraMove, x.unitID == u.id {
            guard !s.map.rules(at: u.position).stopsMovement else { return [:] }
            return reach(u, allowance: x.hexes, in: s)
        }
        if canRepositionAfterBattle(u, in: s) { return reach(u, allowance: 2, in: s) }
        guard !s.battleStarted, s.moved[u.id] == nil else { return [:] }
        let plan = s.orderPlan
        switch plan.mode {
        case .stormOfFire:
            return [:]
        case .rushAndRotation:
            let dest = reach(u, allowance: 6, ignoreStops: true, throughFriends: true, in: s)
            return dest.filter { entry in
                s.units.contains { $0.side == u.side && $0.id != u.id && $0.position.distance(to: entry.key) == 1 }
            }
        case .normal, .infantryAssault:
            break
        }
        if let raid = s.trenchRaid, raid.unitID == u.id { return reach(u, allowance: 4, ignoreStops: true, in: s) }
        // Machine Gun Barrage: the barraging machine guns stay put.
        if u.kind == .machineGun && s.effects.contains(.machineGunBarrage) { return [:] }
        var allowance = u.kind.def.moveAllowance
        if plan.mode == .infantryAssault && u.kind == .infantry { allowance = 3 }
        if s.effects.contains(.reposition) && (u.kind == .machineGun || u.kind == .mortar) { allowance = 3 }
        if u.specialist == .officer && u.kind == .infantry { allowance = max(allowance, 3) }   // Officer: 3 without battling
        // A unit leaving a mine crater must stop on the adjacent hex.
        if s.map.terrain(at: u.position) == .mineCrater { allowance = min(allowance, 1) }
        return reach(u, allowance: allowance, in: s)
    }

    /// Line of sight (rulebook p.14 and the hill rules on p.32). Units, blocking terrain and the
    /// board-edge half-hexes block. Hills block sight past them unless both firer and target are
    /// on hills; the target's own hex never blocks.
    public static func lineOfSight(from a: HexCoord, to b: HexCoord, in s: GameState) -> Bool {
        let path = a.line(to: b)
        guard path.count > 2 else { return true }
        let bothHigh = s.map.rules(at: a).elevated && s.map.rules(at: b).elevated
        for h in path.dropFirst().dropLast() {
            if !s.map.contains(h) || s.unit(at: h) != nil { return false }
            let r = s.map.rules(at: h)
            if r.blocksLOS { return false }
            if r.elevated && !bothHigh { return false }
        }
        return true
    }

    public static func preview(attacker: BattleUnit, target: BattleUnit, in s: GameState,
                               modifiers m: AttackModifiers = AttackModifiers()) -> AttackPreview? {
        let def = attacker.kind.def
        let range = attacker.position.distance(to: target.position)
        guard target.side != attacker.side, range >= 1, range <= attacker.reach,
              range == 1 || !def.needsLOS || lineOfSight(from: attacker.position, to: target.position, in: s) else { return nil }
        let close = range == 1
        // Special personnel can change the unit's dice (Light Machine Gun, Heavy Weapons Loader).
        var base: Int
        if let spec = attacker.tank?.model.spec {
            base = close ? spec.closeDice : spec.rangedDice[range - 2]
        } else {
            base = attacker.specialist?.dice(for: attacker.kind, range: range) ?? def.diceByRange[range - 1]
        }
        let here = s.map.rules(at: attacker.position)
        // A soldier unit standing in a ford may not battle.
        if s.map.terrain(at: attacker.position) == .waterway && attacker.kind.isSoldierUnit { return nil }
        // Concealed tanks (scenario rule) cannot be picked out until one has battled or an enemy is beside one.
        if target.kind == .tank, s.scenarioRules.concealedTanks == target.side, s.tanksRevealed != true {
            let spotted = s.units.contains { t in
                t.kind == .tank && t.side == target.side
                    && s.units.contains { $0.side != target.side && $0.position.distance(to: t.position) == 1 }
            }
            if !spotted { return nil }
        }
        let ownTurn = attacker.side == s.activeSide
        let raider = ownTurn && s.trenchRaid?.unitID == attacker.id
        var penalty = (s.moved[attacker.id] ?? 0) > 0 && !raider ? here.attackerPenalty : 0
        // A unit battling from a hex with wire rolls 1 die fewer.
        if s.map.hasWire(attacker.position) { penalty += 1 }
        // Tanks: a ditched tank cannot battle; a bogged one only after a failed recovery this turn, at 1 die fewer.
        if let tank = attacker.tank {
            if tank.condition == .ditched { return nil }
            if tank.condition == .boggedDown {
                if ownTurn && !tank.recoveryFailed && tank.immobile != true { return nil }
                penalty += 1
            }
        }
        guard base - penalty > 0 else { return nil }
        // Combat card and special personnel bonuses.
        var notes = m.notes
        var bonus = m.extraDice + (close ? m.extraCloseDice : 0)
        if ownTurn && s.effects.contains(.machineGunBarrage) && joinsMachineGunBarrage(attacker, in: s) { bonus += 1; notes.append("Machine Gun Barrage: +1 die.") }
        if ownTurn && s.effects.contains(.mortarBarrage) && attacker.kind == .mortar { bonus += 1; notes.append("Mortar Barrage: +1 die.") }
        if ownTurn && s.orderPlan.bonusDice > 0 {
            bonus += s.orderPlan.bonusDice
            notes.append("\(s.orderPlan.card?.name ?? "Command card"): +\(s.orderPlan.bonusDice) die.")
        }
        if raider && close { bonus += 1; notes.append("Trench Raid: +1 die.") }
        var deadly = close
        if attacker.kind == .mortar, !close, s.isRanged(target) {
            bonus += 1
            deadly = true
            notes.append("Spotter's range marker: +1 die and Deadly sides also hit.")
        }
        if attacker.bomber {
            if close { bonus += 1; notes.append("Bomber: +1 die in close combat.") }
            if range == 2 { deadly = true; notes.append("Bomber: Deadly sides also hit at range 2.") }
        }
        if let sp = attacker.specialist {
            if sp.dice(for: attacker.kind, range: range) != nil { notes.append("\(sp.displayName): \(base) dice at this range.") }
            if sp == .marksman, !close, (s.moved[attacker.id] ?? 0) == 0 {
                bonus += 1
                notes.append("Marksman: +1 die (the unit has not moved).")
            }
        }
        if s.map.hasWire(attacker.position) { notes.append("Battling from wire: −1 die.") }
        if let tank = attacker.tank {
            if tank.condition == .boggedDown { notes.append("Bogged down: −1 die.") }
            if range >= 2 && range <= tank.model.spec.deadlyReach { deadly = true; notes.append("Tank cannon: Deadly sides also hit at this range.") }
        }
        if attacker.kind == .fieldArtillery, range == 2 || range == 3,
           lineOfSight(from: attacker.position, to: target.position, in: s) {
            deadly = true
            notes.append("Field gun firing over open sights: Deadly sides also hit.")
        }
        let dice = base - penalty + bonus
        let t = s.map.rules(at: target.position)
        var ignoreS = close ? t.ignoreSoldiersClose : t.ignoreSoldiersRanged
        var ignoreF = close ? t.ignoreFlagsClose : t.ignoreFlagsRanged
        // Hill: close combat from an adjacent hill gets no hill protection for the defender.
        if close && t.elevated && here.elevated && !s.map.hasCrater(target.position) { ignoreS = 0 }
        // Flag rules, in the order they come into play (a later card wins): Gas Attack with the
        // Command card, then Hold at All Costs in answer to it, then Lice at the attack itself.
        if ownTurn && !close && s.effects.contains(.gasAttack) && target.kind.isSoldierUnit {
            ignoreF = 0
            notes.append("Gas Attack: the target must take every Flag.")
        }
        if s.holdAtAllCosts == target.side {
            ignoreF = 99
            notes.append("Hold at All Costs: the target ignores every Flag.")
        }
        if m.flagsCannotBeIgnored { ignoreF = 0 }
        // Tankschreck: a soldier unit attacked in close combat by a tank may not ignore Flags,
        // unless it stands in a building.
        if close, attacker.kind == .tank, target.kind.isSoldierUnit, target.kind != .fieldArtillery {
            let ground = s.map.terrain(at: target.position)
            if ground != .building && ground != .fortifiedBuilding && ground != .church && ground != .bunker
                && s.holdAtAllCosts != target.side {
                ignoreF = 0
                notes.append("Tank in close combat: the target may not ignore Flags.")
            }
        }
        // Flame-thrower: its close-combat target may not ignore Flags, whatever it stands in.
        if close, attacker.specialist == .flamethrower, s.holdAtAllCosts != target.side {
            ignoreF = 0
            notes.append("Flame-thrower: the target may not ignore Flags.")
        }
        var (eh, rc, ec) = Dice.odds(dice: dice, close: deadly, ignoreSoldiers: ignoreS, ignoreFlags: ignoreF, strength: target.strength)
        if target.kind == .tank {
            // A tank gets nothing from terrain, ignores its first Flag and never retreats; only
            // Bursts (and Deadly where it hits) count, and they must be confirmed by a second roll.
            ignoreS = 0
            ignoreF = s.holdAtAllCosts == target.side ? 99 : 1
            (eh, rc, ec) = tankOdds(dice: dice, deadlyHits: deadly, strength: target.strength)
            let counted = deadly ? "Bursts and Deadly" : "Bursts"
            notes.append("Target is a tank: Soldiers do no harm; \(counted) are rolled again and only Bursts then count. It never retreats.")
        }
        var p = AttackPreview(attackerID: attacker.id, targetID: target.id, target: target.position, range: range,
                              isClose: close, baseDice: base, attackerPenalty: penalty, dice: dice,
                              ignoreSoldiers: ignoreS, ignoreFlags: ignoreF, targetStrength: target.strength,
                              expectedHits: eh, retreatChance: rc, eliminationChance: ec, cardNotes: notes)
        p.deadlyHits = deadly
        return p
    }

    public static func adjacentEnemies(of u: BattleUnit, in s: GameState) -> [BattleUnit] {
        s.units.filter { $0.side != u.side && $0.position.distance(to: u.position) == 1 }
    }

    /// True if a barrage card lets this unit make its second attack now (a unit that moved may not).
    static func barrageSecondAttack(_ u: BattleUnit, in s: GameState) -> Bool {
        guard s.attackCount[u.id] == 1, s.moved[u.id] == nil, u.side == s.activeSide else { return false }
        return (joinsMachineGunBarrage(u, in: s) && s.effects.contains(.machineGunBarrage))
            || (u.kind == .mortar && s.effects.contains(.mortarBarrage))
    }

    /// Machine Gun Barrage takes in machine gun units and, from the Tanks Expansion, a tank that
    /// carries machine guns and has stayed where it was this turn.
    static func joinsMachineGunBarrage(_ u: BattleUnit, in s: GameState) -> Bool {
        if u.kind == .machineGun { return true }
        guard let tank = u.tank else { return false }
        return tank.model.spec.female && tank.condition == .operational && s.moved[u.id] == nil
    }

    // MARK: Engineers and Forward Observers (French Army Expansion)

    public static let fortifyCost = 2

    /// Hexes an Engineer unit may fortify now: its own or an adjacent one. It must be ordered (or
    /// able to be), not yet have moved or battled, and have no enemy next to it.
    public static func fortifyHexes(for unitID: Int, in s: GameState) -> [HexCoord] {
        guard let u = s.unit(unitID), u.kind == .infantry, u.specialist == .engineer, u.side == s.activeSide,
              s.phase == .act, canAct(u, in: s), nothingPending(s),
              s.moved[u.id] == nil, !s.attacked.contains(u.id), !s.noBattle.contains(u.id),
              adjacentEnemies(of: u, in: s).isEmpty else { return [] }
        let orderCost = s.ordered.contains(u.id) ? 0 : s.orderPlan.hqPerUnit
        guard s.hqCount(u.side) >= fortifyCost + orderCost else { return [] }
        return ([u.position] + u.position.neighbors()).filter { h in
            guard s.map.contains(h), !s.map.isFortified(h), !s.map.hasWire(h) else { return false }
            if let other = s.unit(at: h), other.side != u.side { return false }
            switch s.map.terrain(at: h) {
            case .waterway, .river, .stream, .bridge, .footbridge: return false
            default: return true
            }
        }
    }

    static func fortify(_ uid: Int, _ hex: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        let u = try actingUnit(uid, in: s)
        guard fortifyHexes(for: uid, in: s).contains(hex) else { throw RuleError.invalidTarget }
        order(uid, &s, &e)
        s.hq[u.side, default: 0] -= fortifyCost
        e.append(.hqSpent(side: u.side, amount: fortifyCost))
        var positions = s.map.fortified ?? []
        positions.insert(hex)
        s.map.fortified = positions
        // The work takes the place of the unit's move and its battle.
        s.moved[uid] = 0
        s.attacked.insert(uid)
        e.append(.hexFortified(hex: hex, by: uid))
    }

    /// True if one of the side's Forward Observers (infantry with a Spotter) can see an enemy unit
    /// on this hex within 5 hexes.
    public static func forwardObserverSees(_ target: HexCoord, for side: Side, in s: GameState) -> Bool {
        guard let enemy = s.unit(at: target), enemy.side != side else { return false }
        return s.units.contains { u in
            u.side == side && u.kind == .infantry && u.specialist == .spotter
                && u.position.distance(to: target) <= 5 && lineOfSight(from: u.position, to: target, in: s)
        }
    }

    /// Hexes a unit may move and still battle this turn.
    static func moveAndFireLimit(_ u: BattleUnit, in s: GameState) -> Int {
        if let raid = s.trenchRaid, raid.unitID == u.id { return 4 }
        if s.orderPlan.mode == .infantryAssault && u.kind == .infantry { return 2 }
        if u.specialist == .elite && u.kind == .infantry { return 2 }      // Elite: 2 hexes and still battle
        if let model = u.tank?.model { return model.spec.moveAllowance }    // a tank battles after its full move
        return u.kind.def.moveAndFire
    }

    /// Whether the unit may still battle this turn (its own attack, a barrage's second, or Battle Fury).
    public static func mayBattle(_ u: BattleUnit, in s: GameState) -> Bool {
        guard s.pendingAdvance == nil, nothingPending(s), canAct(u, in: s), !s.noBattle.contains(u.id),
              s.orderPlan.mode != .rushAndRotation else { return false }
        if s.battleFury.contains(u.id) || barrageSecondAttack(u, in: s) || hasTankBonus(u.id, in: s) { return true }
        guard !s.attacked.contains(u.id) else { return false }
        return (s.moved[u.id] ?? 0) <= moveAndFireLimit(u, in: s)
    }

    public static func attackOptions(for unitID: Int, in s: GameState,
                                     modifiers: AttackModifiers = AttackModifiers()) -> [AttackPreview] {
        guard let u = s.unit(unitID), mayBattle(u, in: s) else { return [] }
        let fury = s.battleFury.contains(u.id)
        let again = barrageSecondAttack(u, in: s)
        let raid = s.trenchRaid?.unitID == u.id
        let adjacent = adjacentEnemies(of: u, in: s)
        // Battle Fury and a Trench Raid are close combats only.
        let candidates = (adjacent.isEmpty && !fury && !raid) ? s.units.filter { $0.side != u.side } : adjacent
        var m = modifiers
        let officerLed = fury && (s.officerFury?.contains(u.id) ?? false)
        if fury && !officerLed { m.extraCloseDice += 1; m.notes.append("Battle Fury: +1 die.") }
        if officerLed { m.notes.append("Officer: a second close combat.") }
        var options = candidates.compactMap { preview(attacker: u, target: $0, in: s, modifiers: m) }
        // A tank's bonus combat: close combat only, unless it is a female tank.
        if hasTankBonus(u.id, in: s), u.tank?.model.spec.female != true { options = options.filter(\.isClose) }
        // Mortar Barrage's second attack must be ranged.
        if again && u.kind == .mortar { options = options.filter { !$0.isClose } }
        return options
    }

    /// Empty wire hexes a mortar may shell (a Burst removes the wire).
    public static func wireTargets(for unitID: Int, in s: GameState) -> [HexCoord] {
        guard let u = s.unit(unitID), u.kind == .mortar, mayBattle(u, in: s),
              adjacentEnemies(of: u, in: s).isEmpty, !s.battleFury.contains(u.id) else { return [] }
        return s.map.wire.filter { h in
            s.unit(at: h) == nil && (2...u.kind.def.range).contains(u.position.distance(to: h))
        }.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
    }

    /// An infantry unit on a wire hex may remove the wire instead of battling.
    public static func canClearWire(_ unitID: Int, in s: GameState) -> Bool {
        guard let u = s.unit(unitID), u.kind == .infantry, s.map.hasWire(u.position) else { return false }
        return mayBattle(u, in: s) && !s.battleFury.contains(u.id)
    }

    /// A unit of the breakthrough side on the enemy baseline that can still move may exit for a medal.
    public static func canExit(_ unitID: Int, in s: GameState) -> Bool {
        guard let u = s.unit(unitID), s.scenarioRules.breakthroughSide == u.side, canAct(u, in: s), nothingPending(s),
              s.orderPlan.mode != .rushAndRotation, s.orderPlan.mode != .stormOfFire,
              !s.battleStarted, (u.tank?.model.spec.moveAllowance ?? u.kind.def.moveAllowance) > (s.moved[u.id] ?? 0),
              u.tank?.immobile != true, u.tank == nil || u.tank?.condition == .operational else { return false }
        let enemyBaseline = u.side.baselineAtTop ? s.map.height - 1 : 0
        guard u.position.row == enemyBaseline else { return false }
        // A unit that entered terrain that ends movement this turn may go no further.
        if (s.moved[u.id] ?? 0) > 0 && s.map.rules(at: u.position).stopsMovement { return false }
        return true
    }

    /// Trench Raid: the raider has fought and may go back to its starting hex.
    public static func canReturnRaider(in s: GameState) -> Bool {
        guard let raid = s.trenchRaid, !raid.returned, let u = s.unit(raid.unitID), u.side == s.activeSide,
              s.attacked.contains(u.id), u.position != raid.origin, s.unit(at: raid.origin) == nil,
              s.pendingAdvance == nil, nothingPending(s) else { return false }
        return true
    }

    // MARK: Reserve artillery queries

    /// Whether the active side's reserve artillery may fire on `target` now.
    public static func canOrderArtillery(at target: HexCoord, in s: GameState) -> Bool {
        guard s.winner == nil, s.phase == .act, s.activeCard != nil,
              s.artilleryShots < s.orderPlan.artilleryAttacks, s.attacked.isEmpty, s.pendingAdvance == nil,
              nothingPending(s), s.map.contains(target) else { return false }
        guard maxTargetingDice(for: s.activeSide, in: s) > 0 else { return false }
        return canOrder(id: nextArtilleryOrderID(in: s), at: target, kind: nil, in: s)
    }

    /// Pseudo unit id that records the artillery's first order against the card's capacity.
    public static let artilleryOrderID = -1
    /// The pseudo id of the next artillery attack this turn (-1, then -2 with Artillery Bombard).
    static func nextArtilleryOrderID(in s: GameState) -> Int { -(s.artilleryShots + 1) }

    /// The side holding the Observation Advantage, if any.
    public static func observationAdvantage(in s: GameState) -> Side? {
        guard let o = s.scenarioRules.observation else { return nil }
        var area = Set(o.hexes)
        if o.includeAdjacent { for h in o.hexes { for n in h.neighbors() where s.map.contains(n) { area.insert(n) } } }
        let b = s.units.filter { $0.side == .british && area.contains($0.position) }.count
        let g = s.units.filter { $0.side == .german && area.contains($0.position) }.count
        return b > g ? .british : (g > b ? .german : nil)
    }

    /// Free targeting dice (Observation Advantage gives the first die free).
    public static func freeTargetingDice(for side: Side, in s: GameState) -> Int {
        observationAdvantage(in: s) == side ? 1 : 0
    }

    /// Most targeting dice the side can roll now: limited by battery strength and HQ (plus any free
    /// die, and with Artillery Bombard the dice already paid for this turn).
    public static func maxTargetingDice(for side: Side, in s: GameState) -> Int {
        let strength = s.scenarioRules.artilleryStrength(side)
        return min(strength, s.hqCount(side) + freeTargetingDice(for: side, in: s) + s.artilleryDicePaid)
    }

    /// HQ the next artillery attack with `dice` targeting dice would cost.
    public static func artilleryCost(dice: Int, for side: Side, in s: GameState) -> Int {
        max(0, dice - freeTargetingDice(for: side, in: s) - s.artilleryDicePaid)
    }

    /// The template hexes around a target, numbered 1-6 clockwise from the hex up-right of the
    /// target as seen by the firing player (the template's arrow points at the enemy baseline).
    public static func templateHexes(around t: HexCoord, firedBy side: Side) -> [HexCoord] {
        let n = t.neighbors()   // E, NE, NW, W, SW, SE (screen directions, row 0 at top)
        let order = side.baselineAtTop ? [n[4], n[3], n[2], n[1], n[0], n[5]]   // German: arrow points down the screen
                                       : [n[1], n[0], n[5], n[4], n[3], n[2]]   // British: arrow points up the screen
        return order
    }

    // MARK: Commands

    @discardableResult
    public static func apply(_ command: Command, to s: inout GameState) throws -> [GameEvent] {
        guard s.winner == nil else { throw RuleError.gameOver }
        var events: [GameEvent] = []
        if case .switchRetreat = command {
            try switchRetreat(&s, &events)
        } else {
            s.retreatChoice = nil
            try dispatch(command, &s, &events)
        }
        if s.winner == nil { updateObjectives(&s, &events) }
        s.history.append(command)
        s.log.append(contentsOf: events.map(\.description))
        return events
    }

    /// Commands that, as the first card play or order after a Command card, give the defender the
    /// chance to answer that Command card (Hold at All Costs, Lost Messenger).
    static func opensCommandWindow(_ c: Command) -> Bool {
        switch c {
        case .playCombatCard, .playCombatCardWith, .attackWithCard, .move, .attack, .crossFire, .recoverTank, .artillery,
             .clearWire, .shellWire, .exitBattlefield: return true
        default: return false
        }
    }

    static func dispatch(_ command: Command, _ s: inout GameState, _ events: inout [GameEvent]) throws {
        // Scenario set-up (placing Bombers) comes before anything else.
        if s.phase == .setup {
            switch command {
            case .placeBomber, .placeSpecialist: break
            default: throw RuleError.setupPending
            }
        }
        // Recon: the player first chooses which drawn card to keep (or takes a Time Pressure medal).
        if !s.pendingReconDraw.isEmpty {
            switch command {
            case .keepCommandCard, .takeTimePressureMedal: break
            default: throw RuleError.choicePending
            }
        }
        // While a player may react, only their answer is accepted.
        if s.pendingReaction != nil {
            switch command {
            case .react, .declineReaction: break
            default: throw RuleError.reactionPending
            }
        }
        if s.pendingChoice != nil {
            switch command {
            case .chooseCard, .chooseHex: break
            default: throw RuleError.choicePending
            }
        }
        if s.pendingReplacements != nil {
            switch command {
            case .assignReplacement, .finishReplacements: break
            default: throw RuleError.choicePending
            }
        }
        // An unanswered Gaining Ground offer lapses when the player does anything else.
        if s.pendingAdvance != nil {
            switch command {
            case .advance, .advanceWithFury, .holdGround: break
            default: s.pendingAdvance = nil
            }
        }
        // Advance Over the Top: the bonus move must be made straight away, or it is lost.
        if let x = s.pendingExtraMove {
            if case .move(let uid, _) = command, uid == x.unitID {} else { s.pendingExtraMove = nil }
        }
        // The defender may answer the Command card before the first card play or order. The command
        // is checked first (on a copy), so an illegal one never opens the window.
        if s.phase == .act && !s.commandWindowDone && opensCommandWindow(command) {
            var trial = s
            trial.commandWindowDone = true
            var scratch: [GameEvent] = []
            try dispatch(command, &trial, &scratch)
            s.commandWindowDone = true
            if offerReaction(.commandPlayed, attacker: nil, defender: nil, deferred: command, &s, &events) { return }
        }

        switch command {
        case .playCard(let cardID):
            try playCommandCard(cardID, CardPlayOptions(), &s, &events)

        case .playCardWith(let cardID, let options):
            try playCommandCard(cardID, options, &s, &events)

        case .move(let uid, let to):
            try performMove(uid, to, &s, &events)

        case .attack(let uid, let tid):
            try performAttack(uid, tid, card: nil, &s, &events)

        case .crossFire(let ids, let tid):
            try performCrossFire(ids, tid, &s, &events)

        case .recoverTank(let uid, let hqDice):
            guard nothingPending(s) else { throw RuleError.reactionPending }
            try recoverTank(uid, hqDice: hqDice, &s, &events)

        case .ditchTank(let uid):
            try ditchTank(uid, &s, &events)

        case .switchRetreat:
            break       // handled in `apply`, ahead of the checks above

        case .fortify(let uid, let hex):
            try fortify(uid, hex, &s, &events)

        case .attackWithCard(let uid, let tid, let cardID):
            let card = try combatCardInHand(cardID, side: s.activeSide, in: s)
            guard card.timing == .beforeOwnCloseCombat || card.timing == .beforeOwnCombat else { throw RuleError.wrongTiming }
            guard ownSlotOpen(card, in: s) else { throw RuleError.combatCardAlreadyPlayed }
            // Under Direct From HQ the attacker's own order costs tokens too: both must be affordable.
            let orderCost = s.unit(uid).map { !s.ordered.contains($0.id) && $0.tank?.alwaysOrdered != true ? s.orderPlan.hqPerUnit : 0 } ?? 0
            guard s.hqCount(s.activeSide) >= card.hqCost + orderCost else { throw RuleError.notEnoughHQ }
            if card.timing == .beforeOwnCloseCombat, let u = s.unit(uid), let t = s.unit(tid),
               u.position.distance(to: t.position) != 1 { throw RuleError.wrongTiming }
            // Validate the attack on a scratch copy first so a refused attack doesn't spend the card.
            var trial = s
            var scratch: [GameEvent] = []
            try performAttack(uid, tid, card: card, &trial, &scratch)
            spendCombatCard(card, side: s.activeSide, &s, &events)
            markOwnPlay(card, &s)
            try performAttack(uid, tid, card: card, &s, &events)

        case .playCombatCard(let cardID, let targetID):
            try playOwnCombatCard(cardID, CardChoice(unitID: targetID), &s, &events)

        case .playCombatCardWith(let cardID, let choice):
            try playOwnCombatCard(cardID, choice, &s, &events)

        case .react(let cardID):
            try react(cardID, &s, &events)

        case .declineReaction:
            try declineReaction(&s, &events)

        case .chooseCard(let id):
            try chooseCard(id, &s, &events)

        case .chooseHex(let h):
            try chooseHex(h, &s, &events)

        case .assignReplacement(let uid):
            try assignReplacement(uid, &s, &events)

        case .finishReplacements:
            guard s.pendingReplacements != nil else { throw RuleError.wrongTiming }
            finishReplacements(&s, &events)

        case .returnRaider:
            guard canReturnRaider(in: s), let raid = s.trenchRaid,
                  let i = s.units.firstIndex(where: { $0.id == raid.unitID }) else { throw RuleError.illegalMove }
            let from = s.units[i].position
            s.units[i].position = raid.origin
            s.trenchRaid?.returned = true
            events.append(.unitReturned(id: raid.unitID, from: from, to: raid.origin))

        case .endTurnChoosing(let choice):
            guard s.phase == .act else { throw RuleError.mustPlayCard }
            try endTurnEconomy(choice, &s, &events)
            endTurn(&s, &events)

        case .advance(let uid):
            guard let pa = s.pendingAdvance, pa.unitID == uid, s.unit(at: pa.to) == nil,
                  let i = s.units.firstIndex(where: { $0.id == uid }) else { throw RuleError.noAdvance }
            let from = s.units[i].position
            s.units[i].position = pa.to
            s.pendingAdvance = nil
            // Battle Fury in play: a successful bonus attack earns one more.
            if pa.furyContinues { s.battleFury.insert(uid) }
            if pa.officer == true {
                var led = s.officerFury ?? []
                led.insert(uid)
                s.officerFury = led
            }
            events.append(.unitAdvanced(id: uid, from: from, to: pa.to, battleFury: pa.furyContinues))

        case .advanceWithFury(let uid, let cardID):
            // Battle Fury combat card: gain ground and make a bonus close combat.
            guard let pa = s.pendingAdvance, pa.unitID == uid, pa.battleFury, s.unit(at: pa.to) == nil,
                  let i = s.units.firstIndex(where: { $0.id == uid }) else { throw RuleError.noAdvance }
            let card = try combatCardInHand(cardID, side: s.activeSide, in: s)
            guard card.effect == .battleFury else { throw RuleError.wrongTiming }
            guard ownSlotOpen(card, in: s) else { throw RuleError.combatCardAlreadyPlayed }
            guard s.hqCount(s.activeSide) >= card.hqCost else { throw RuleError.notEnoughHQ }
            spendCombatCard(card, side: s.activeSide, &s, &events)
            markOwnPlay(card, &s)
            let from = s.units[i].position
            s.units[i].position = pa.to
            s.battleFury.insert(uid)
            s.pendingAdvance = nil
            events.append(.unitAdvanced(id: uid, from: from, to: pa.to, battleFury: true))

        case .artillery(let target, let dice):
            try fireReserveArtillery(at: target, dice: dice, &s, &events)

        case .clearWire(let uid):
            guard canClearWire(uid, in: s), let u = s.unit(uid) else { throw RuleError.noWire }
            order(uid, &s, &events)
            s.attacked.insert(uid)
            s.attackCount[uid, default: 0] += 1
            removeWire(at: u.position, &s, &events)

        case .shellWire(let uid, let hex):
            guard wireTargets(for: uid, in: s).contains(hex), let u = s.unit(uid) else { throw RuleError.noWire }
            order(uid, &s, &events)
            s.attacked.insert(uid)
            s.attackCount[uid, default: 0] += 1
            var bonus = s.orderPlan.bonusDice
            if s.effects.contains(.mortarBarrage) && u.side == s.activeSide { bonus += 1 }
            let n = u.kind.def.diceByRange[u.position.distance(to: hex) - 1] + bonus - (s.map.hasWire(u.position) ? 1 : 0)
            var rolls: [Int] = []
            for _ in 0..<max(0, n) { rolls.append(s.rng.rollDie()) }
            events.append(.shellsLanded(hex: hex, faces: rolls, onTarget: false))
            // No HQ for symbols rolled against wire; a Burst removes it.
            if rolls.contains(where: { DieFace(roll: $0) == .burst }) {
                s.map.wire.remove(hex)
                events.append(.wireRemoved(hex: hex))
            }

        case .exitBattlefield(let uid):
            guard canExit(uid, in: s), let u = s.unit(uid) else { throw RuleError.notOnBaseline }
            order(uid, &s, &events)
            s.units.removeAll { $0.id == uid }
            s.exitedUnits.append(uid)
            s.moved[uid] = (s.moved[uid] ?? 0) + 1
            s.medals[u.side, default: 0] += u.kind == .tank ? 2 : 1      // a tank that breaks through earns 2
            events.append(.unitExited(id: uid, side: u.side))
            events.append(.medalAwarded(side: u.side, reason: "breakthrough off the enemy baseline"))
            checkWin(&s, &events)

        case .keepCommandCard(let id):
            guard let keep = s.pendingReconDraw.first(where: { $0.id == id }) else { throw RuleError.cardNotInHand }
            let side = s.activeSide
            s.hands[side, default: []].append(keep)
            s.commandDiscard.append(contentsOf: s.pendingReconDraw.filter { $0.id != id })
            s.pendingReconDraw = []
            // Still short of a full hand (Mata Hari Spy): one extra card.
            if s.hand(side).count < s.rules.handLimit(for: side), let c = drawCommandCard(&s) {
                s.hands[side, default: []].append(c)
            }
            passTurn(&s, &events)

        case .takeTimePressureMedal:
            let side = s.activeSide
            guard !s.pendingReconDraw.isEmpty, s.scenarioRules.timePressureSide == side,
                  s.medalCount(side) + 1 < s.rules.medalsToWin else { throw RuleError.wrongTiming }
            // A medal instead of the second card: keep the first card drawn, return the other to the deck.
            s.hands[side, default: []].append(s.pendingReconDraw[0])
            s.commandDeck.insert(contentsOf: s.pendingReconDraw.dropFirst(), at: 0)
            s.pendingReconDraw = []
            s.medals[side, default: 0] += 1
            events.append(.medalAwarded(side: side, reason: "time pressure (Recon)"))
            passTurn(&s, &events)

        case .placeBomber(let uid):
            try placeSpecialist(uid, .bomber, &s, &events)

        case .placeSpecialist(let uid, let type):
            try placeSpecialist(uid, type, &s, &events)

        case .holdGround:
            guard s.pendingAdvance != nil else { throw RuleError.noAdvance }
            s.pendingAdvance = nil

        case .endTurn:
            // Default end-of-turn choice: draw a combat card if there is room, otherwise take HQ.
            guard s.phase == .act else { throw RuleError.mustPlayCard }
            let room = s.combatHand(s.activeSide).count < s.rules.combatHandLimit
                && !(s.combatDeck.isEmpty && s.combatDiscard.isEmpty)
            try endTurnEconomy(EndTurnChoice(takeHQ: !room), &s, &events)
            endTurn(&s, &events)
        }
    }

    // MARK: Internals

    static func actingUnit(_ id: Int, in s: GameState) throws -> BattleUnit {
        guard s.phase == .act else { throw RuleError.mustPlayCard }
        guard let u = s.unit(id), u.side == s.activeSide else { throw RuleError.notYourUnit }
        guard canAct(u, in: s) else { throw RuleError.cannotOrder }
        return u
    }

    static func removeWire(at h: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) {
        s.map.wire.remove(h)
        if s.map.terrain(at: h) == .wire { s.map.setTerrain(.open, at: h) }
        e.append(.wireRemoved(hex: h))
    }

    /// Move a unit: the normal move, an Advance Over the Top bonus, or a Reposition after battle.
    static func performMove(_ uid: Int, _ to: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        let u = try actingUnit(uid, in: s)
        guard nothingPending(s) else { throw RuleError.reactionPending }
        if u.kind == .tank {
            try performTankMove(u, to, &s, &e)
            return
        }
        if let x = s.pendingExtraMove, x.unitID == uid {
            guard legalMoves(for: uid, in: s)[to] != nil else { throw RuleError.illegalMove }
            s.pendingExtraMove = nil
            relocate(uid, to: to, &s)
            e.append(.unitMoved(id: uid, from: u.position, to: to))
            return
        }
        if canRepositionAfterBattle(u, in: s) {
            guard let cost = legalMoves(for: uid, in: s)[to] else { throw RuleError.illegalMove }
            relocate(uid, to: to, &s)
            s.repositioned.insert(uid)
            s.moved[uid] = cost
            e.append(.unitMoved(id: uid, from: u.position, to: to))
            return
        }
        guard !s.battleStarted else { throw RuleError.battleStarted }
        guard s.moved[uid] == nil else { throw RuleError.alreadyMoved }
        guard let cost = legalMoves(for: uid, in: s)[to] else { throw RuleError.illegalMove }
        order(uid, &s, &e)
        relocate(uid, to: to, &s)
        s.moved[uid] = cost
        e.append(.unitMoved(id: uid, from: u.position, to: to))
        // Engineers cut the wire as they enter it, and the unit may still battle at full effect.
        if u.specialist == .engineer, u.kind == .infantry, s.map.hasWire(to) { removeWire(at: to, &s, &e) }
        // Trench Foot: the defender may send the unit back where it came from.
        if let moved = s.unit(uid),
           offerReaction(.unitMoved, attacker: moved, defender: nil, fromHex: u.position, &s, &e) { return }
        afterMove(uid, &s, &e)
    }

    static func relocate(_ uid: Int, to: HexCoord, _ s: inout GameState) {
        if let i = s.units.firstIndex(where: { $0.id == uid }) { s.units[i].position = to }
    }

    /// Advance Over the Top: roll two dice after the unit's normal move; each Soldier is a bonus hex.
    static func afterMove(_ uid: Int, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard s.effects.contains(.advanceOverTheTop), s.winner == nil, let u = s.unit(uid), u.side == s.activeSide,
              u.kind.isSoldierUnit, (s.moved[uid] ?? 0) > 0, !s.noBattle.contains(uid) else { return }
        let rolls = [s.rng.rollDie(), s.rng.rollDie()]
        let n = rolls.filter { DieFace(roll: $0) == .soldier }.count
        e.append(.extraMoveRolled(id: uid, faces: rolls, hexes: n))
        guard n > 0 else { return }
        s.pendingExtraMove = ExtraMove(unitID: uid, hexes: n)
        if legalMoves(for: uid, in: s).isEmpty { s.pendingExtraMove = nil }
    }

    /// Each flag that is not ignored: retreat one hex towards the unit's own baseline (never sideways;
    /// terrain does not stop a retreat). Each hex that cannot be taken costs one figure.
    /// HQ tokens in the box: both sides draw from one pool, and an empty pool gives nothing.
    public static let hqPool = 30

    /// Take HQ tokens from the common pool; returns how many there were to take.
    @discardableResult
    static func gainHQ(_ side: Side, _ wanted: Int, _ s: inout GameState) -> Int {
        let left = max(0, hqPool - s.hqCount(.british) - s.hqCount(.german))
        let got = max(0, min(wanted, left))
        s.hq[side, default: 0] += got
        return got
    }

    /// The owner of the unit that has just retreated moves it to the other hex it could have taken.
    static func switchRetreat(_ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard let c = s.retreatChoice, let i = s.units.firstIndex(where: { $0.id == c.unitID }),
              s.map.contains(c.to), s.unit(at: c.to) == nil else { throw RuleError.illegalMove }
        let from = s.units[i].position
        s.units[i].position = c.to
        s.retreatChoice = nil
        e.append(.unitRetreated(id: c.unitID, from: from, to: c.to))
    }

    static func applyRetreats(_ id: Int, flags: Int, by side: Side, _ s: inout GameState, _ e: inout [GameEvent]) {
        var other: HexCoord? = nil
        defer {
            // Only the last step can be swapped: an earlier one decides where the later ones go.
            if let other, s.unit(id) != nil { s.retreatChoice = RetreatChoice(unitID: id, to: other) }
        }
        for _ in 0..<max(0, flags) {
            guard let t = s.unit(id) else { return }
            let step = t.side.retreatRowStep
            let options = t.position.neighbors().filter {
                $0.row - t.position.row == step && s.map.contains($0) && s.unit(at: $0) == nil
                    && !s.map.terrain(at: $0).isImpassable(for: t.kind)
            }
            if let dest = options.max(by: {
                (s.map.rules(at: $0).ignoreSoldiersRanged, -$0.col) < (s.map.rules(at: $1).ignoreSoldiersRanged, -$1.col)
            }) {
                if let i = s.units.firstIndex(where: { $0.id == t.id }) { s.units[i].position = dest }
                e.append(.unitRetreated(id: t.id, from: t.position, to: dest))
                other = options.first { $0 != dest }
                // A barraging gun or a trench raider driven back by the unit it attacked may not battle (again) this turn.
                if t.side == s.activeSide,
                   s.trenchRaid?.unitID == t.id || (s.effects.contains(.machineGunBarrage) && joinsMachineGunBarrage(t, in: s)) {
                    s.noBattle.insert(t.id)
                }
            } else {
                other = nil
                e.append(.retreatBlocked(id: t.id))
                if inflict(t.id, 1, by: side, &s, &e) { return }
            }
        }
    }

    // MARK: Special personnel

    /// Units of the side now placing that may still take a figure of this type.
    public static func specialistHosts(for type: Specialist, in s: GameState) -> [BattleUnit] {
        guard s.phase == .setup, let next = s.pendingBombers.first, next.choices.contains(type) else { return [] }
        return s.units.filter { $0.side == next.side && $0.specialist == nil && type.canJoin($0.kind) }
    }

    /// Set-up: attach one special personnel figure. One per unit, on the proper kind of unit.
    static func placeSpecialist(_ uid: Int, _ type: Specialist, _ s: inout GameState, _ events: inout [GameEvent]) throws {
        guard specialistHosts(for: type, in: s).contains(where: { $0.id == uid }),
              let i = s.units.firstIndex(where: { $0.id == uid }) else { throw RuleError.invalidTarget }
        s.units[i].specialist = type
        events.append(type == .bomber ? .bomberPlaced(id: uid) : .specialistPlaced(id: uid, type: type))
        s.pendingBombers[0].count -= 1
        if s.pendingBombers[0].count <= 0 { s.pendingBombers.removeFirst() }
        // Skip a side with no unit left that could take any of its figures.
        while let n = s.pendingBombers.first,
              !n.choices.contains(where: { t in s.units.contains { $0.side == n.side && $0.specialist == nil && t.canJoin($0.kind) } }) {
            s.pendingBombers.removeFirst()
        }
        if s.pendingBombers.isEmpty {
            s.phase = .playCard
            startOfTurn(&s, &events)
        }
    }

    /// Casualty check: the unit lost figures and survived, so the opponent rolls one die for its
    /// special personnel figure. A Deadly removes it. No medal is given for the figure.
    static func casualtyCheck(_ id: Int, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard let i = s.units.firstIndex(where: { $0.id == id }), s.units[i].specialist != nil else { return }
        let roll = s.rng.rollDie()
        let lost = DieFace(roll: roll) == .deadly
        e.append(.specialistChecked(id: id, roll: roll, lost: lost))
        if lost { s.units[i].specialist = nil }
    }

    // MARK: Victory medals

    /// How many of `side`'s units stand on an objective's hexes (those that count towards it).
    static func occupants(_ o: MedalObjective, _ side: Side, in s: GameState) -> Int {
        o.hexes.filter { h in
            guard let u = s.unit(at: h), u.side == side else { return false }
            if o.soldiersOnly == true && !u.kind.isSoldierUnit { return false }
            return o.unitKind == nil || u.kind == o.unitKind
        }.count
    }

    /// Whether `side` currently meets an objective's condition.
    static func qualifies(_ o: MedalObjective, _ side: Side, in s: GameState) -> Bool {
        guard o.side == nil || o.side == side else { return false }
        // Some objectives count one kind of unit only (a tank beyond the enemy line).
        func counts(_ h: HexCoord, _ who: Side) -> Bool {
            guard let u = s.unit(at: h), u.side == who else { return false }
            if o.soldiersOnly == true && !u.kind.isSoldierUnit { return false }
            return o.unitKind == nil || u.kind == o.unitKind
        }
        let mine = o.hexes.filter { counts($0, side) }.count
        let theirs = o.hexes.filter { counts($0, side.opponent) }.count
        let held: Bool
        switch o.kind {
        case .majority: held = mine > theirs
        case .vacant: held = !o.hexes.contains { s.unit(at: $0)?.side == side.opponent }
        case .temporary, .permanent, .retained, .perUnit: held = mine > 0
        }
        guard held else { return false }
        if let r = o.requires, let j = s.objectives.firstIndex(where: { $0.name == r }) {
            return s.objectiveHolders[j] == side
        }
        return true
    }

    private static func claim(_ i: Int, _ side: Side, _ s: inout GameState, _ e: inout [GameEvent]) {
        s.objectiveHolders[i] = side
        s.medals[side, default: 0] += s.objectives[i].value
        e.append(.objectiveTaken(name: s.objectives[i].name, side: side))
        if s.objectives[i].suddenDeath == true && s.winner == nil {
            s.winner = side
            e.append(.gameWon(side: side))
        }
    }

    private static func release(_ i: Int, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard let h = s.objectiveHolders[i] else { return }
        s.objectiveHolders[i] = nil
        s.medals[h, default: 0] -= s.objectives[i].value
        e.append(.objectiveLost(name: s.objectives[i].name, side: h))
    }

    /// Re-checks objectives after any change: temporary and majority medals are lost the moment the
    /// condition fails; immediate objectives are taken the moment it is met. Permanent medals stay.
    static func updateObjectives(_ s: inout GameState, _ e: inout [GameEvent]) {
        var changed = true
        var passes = 0
        while changed && passes < 4 {
            changed = false
            passes += 1
            for i in s.objectives.indices {
                let o = s.objectives[i]
                if o.kind == .perUnit {
                    // Each unit that leaves or falls takes its medal with it; new arrivals count at the start of a turn.
                    if let h = s.objectiveHolders[i] {
                        let had = s.objectiveCounts?[i] ?? 0
                        let now = occupants(o, h, in: s)
                        if now < had {
                            s.medals[h, default: 0] -= (had - now) * o.value
                            s.objectiveCounts?[i] = now
                            if now == 0 { s.objectiveHolders[i] = nil }
                            e.append(.objectiveLost(name: o.name, side: h))
                            changed = true
                        }
                    }
                    continue
                }
                if let h = s.objectiveHolders[i] {
                    // A retained medal stays after the unit leaves; only an enemy moving in takes it away.
                    let lost = o.kind == .retained ? o.hexes.contains { s.unit(at: $0)?.side == h.opponent }
                                                   : !qualifies(o, h, in: s)
                    if o.kind != .permanent && lost { release(i, &s, &e); changed = true }
                    continue
                }
                guard o.timing == .immediate else { continue }
                let order = o.side.map { [$0] } ?? [s.activeSide, s.activeSide.opponent]
                if let c = order.first(where: { qualifies(o, $0, in: s) }) { claim(i, c, &s, &e); changed = true }
            }
        }
        checkWin(&s, &e)
    }

    /// Start of a turn: start-of-turn objectives the active side now meets are taken.
    static func startOfTurn(_ s: inout GameState, _ e: inout [GameEvent]) {
        guard s.phase != .setup else { return }
        let side = s.activeSide
        for i in s.objectives.indices where s.objectives[i].kind == .perUnit {
            let o = s.objectives[i]
            guard o.side == nil || o.side == side, s.objectiveHolders[i] == nil || s.objectiveHolders[i] == side else { continue }
            let had = s.objectiveHolders[i] == side ? (s.objectiveCounts?[i] ?? 0) : 0
            let now = occupants(o, side, in: s)
            guard now > had else { continue }
            var counts = s.objectiveCounts ?? [:]
            counts[i] = now
            s.objectiveCounts = counts
            s.objectiveHolders[i] = side
            s.medals[side, default: 0] += (now - had) * o.value
            e.append(.objectiveTaken(name: o.name, side: side))
        }
        for i in s.objectives.indices where s.objectives[i].timing == .startOfTurn && s.objectiveHolders[i] == nil
            && s.objectives[i].kind != .perUnit {
            if qualifies(s.objectives[i], side, in: s) { claim(i, side, &s, &e) }
        }
        checkWin(&s, &e)
    }

    static func checkWin(_ s: inout GameState, _ e: inout [GameEvent]) {
        guard s.winner == nil else { return }
        for side in [s.activeSide, s.activeSide.opponent] where s.medalCount(side) >= s.rules.medalsToWin {
            s.winner = side
            e.append(.gameWon(side: side))
            return
        }
    }

    /// Returns true if the unit was destroyed.
    @discardableResult
    static func inflict(_ id: Int, _ hits: Int, by side: Side, _ s: inout GameState, _ e: inout [GameEvent]) -> Bool {
        guard let i = s.units.firstIndex(where: { $0.id == id }) else { return true }
        let before = s.units[i].strength
        s.units[i].strength -= hits
        let remaining = max(0, s.units[i].strength)
        // Scenario rule: each tank token knocked off this tank is a medal to the other side.
        if s.units[i].tank?.tokenMedals == true {
            let tokens = max(0, before - 1) - max(0, remaining - 1)
            if tokens > 0 {
                let gainer = s.units[i].side.opponent
                s.medals[gainer, default: 0] += tokens
                for _ in 0..<tokens { e.append(.medalAwarded(side: gainer, reason: "a tank token knocked off")) }
                if remaining > 0 { checkWin(&s, &e) }
            }
        }
        e.append(.unitHit(id: id, hits: hits, remaining: remaining))
        guard remaining == 0 else {
            casualtyCheck(id, &s, &e)
            return false
        }
        let victim = s.units.remove(at: i)
        var roll = s.fallen ?? []
        roll.append(FallenUnit(id: victim.id, side: victim.side, kind: victim.kind, name: victim.name,
                               turn: s.turn, position: victim.position))
        s.fallen = roll
        // The medal goes to the victim's opponent (artillery can hit friendly units).
        let gainer = victim.side.opponent
        // A tank is worth 2 Victory Medals, or 1 once ditched.
        s.medals[gainer, default: 0] += victim.tank?.medalValue ?? 1
        s.tankBonus?.remove(victim.id)
        e.append(.unitDestroyed(id: id, by: gainer))
        if !s.units.contains(where: { $0.side == victim.side }) && s.winner == nil {
            s.winner = gainer
            e.append(.gameWon(side: gainer))
        }
        checkWin(&s, &e)
        return true
    }

    /// Clear everything that lasts only for one turn.
    static func resetTurn(_ s: inout GameState) {
        s.activeCard = nil
        s.ordered = []
        s.orderEntries = []
        s.orderPlan = OrderPlan()
        s.pendingAdvance = nil
        s.battleFury = []
        s.officerFury = nil
        resetTanks(&s)
        s.furyAttacks = [:]
        s.moved = [:]
        s.attacked = []
        s.effects = []
        s.attackCount = [:]
        s.artilleryFired = false
        s.artilleryShots = 0
        s.artilleryDicePaid = 0
        s.pendingArtillery = nil
        s.combatPlayedOnOwnTurn = false
        s.combatPlayedOnEnemyTurn = false
        s.pendingReaction = nil
        s.attackInProgress = nil
        s.pendingChoice = nil
        s.pendingReplacements = nil
        s.pendingExtraMove = nil
        s.trenchRaid = nil
        s.repositioned = []
        s.noBattle = []
        s.bonusCombatCardID = nil
        s.holdAtAllCosts = nil
        s.shellShortage = false
        s.commandWindowDone = false
    }

    /// Phase 5: discard the command card and draw (Recon: draw two and keep one), then pass the turn.
    static func endTurn(_ s: inout GameState, _ e: inout [GameEvent]) {
        let side = s.activeSide
        let recon = s.orderPlan.card?.isRecon ?? false
        if let c = s.activeCard { s.commandDiscard.append(c) }
        let strikeFirst = s.strikeFirstSide
        resetTurn(&s)
        s.strikeFirstSide = nil
        // Strike First: the player who used it draws their replacement first.
        if let sf = strikeFirst, let c = drawCommandCard(&s) { s.hands[sf, default: []].append(c) }
        if recon {
            var drawn: [CommandCard] = []
            for _ in 0..<2 { if let c = drawCommandCard(&s) { drawn.append(c) } }
            if drawn.count == 2 {
                s.pendingReconDraw = drawn
                e.append(.reconDraw(side: side))
                return          // the turn passes once the player keeps a card
            }
            s.hands[side, default: []].append(contentsOf: drawn)
        } else {
            // One replacement card; a hand still short after Mata Hari Spy draws one extra.
            let need = s.rules.handLimit(for: side) - s.hand(side).count
            for _ in 0..<min(2, max(0, need)) {
                if let c = drawCommandCard(&s) { s.hands[side, default: []].append(c) }
            }
        }
        passTurn(&s, &e)
    }

    static func drawCommandCard(_ s: inout GameState) -> CommandCard? {
        if s.commandDeck.isEmpty {
            s.commandDeck = s.commandDiscard
            s.commandDiscard = []
            s.rng.shuffle(&s.commandDeck)
        }
        return s.commandDeck.isEmpty ? nil : s.commandDeck.removeFirst()
    }

    static func passTurn(_ s: inout GameState, _ e: inout [GameEvent]) {
        let side = s.activeSide
        e.append(.turnEnded(side: side))
        s.activeSide = side.opponent
        if s.activeSide == s.rules.firstSide { s.turn += 1 }
        s.phase = .playCard
        startOfTurn(&s, &e)
    }
}
