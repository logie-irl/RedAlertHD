import Foundation

/// Heuristic AI. Sees only public state plus its own hands, and acts only via legal Commands.
///
/// Per eligible unit it compares: firing in place, moving within move-and-fire range then firing,
/// or a full move to advance. Each option is scored by expected damage, kill chance, advance
/// and the change in expected incoming fire ("exposure"). Command and Combat cards are valued by
/// simple heuristics; reactions are answered when they clearly pay off.
public enum SimpleAI {
    public struct Weights: Sendable {
        public var risk = 0.35       // penalty per expected incoming hit
        public var push = 0.25       // reward per hex closer to the nearest enemy
        public var minAttack = 0.15  // ignore attacks worth less than this
        public var minMove = 0.2     // ignore moves worth less than this
        public var focus = 0.0       // extra value for firing at a unit that is already weakened
        public var objective = 1.0   // how much objective hexes count
        public var usesCombatCards = true
        public var reacts = true     // answers the opponent's plays with combat cards
        public var crossFires = true
        public var cardNoise = 0     // chance in 100 of playing a command card other than the best
        public var fortifies = true  // Engineers dig in when they have nothing better to do
        public init() {}
    }

    /// The next command at a given level of play.
    public static func nextCommand(in s: GameState, difficulty: AIDifficulty) -> Command? {
        nextCommand(in: s, weights: difficulty.weights)
    }

    public static func nextCommand(in s: GameState, weights w: Weights = Weights()) -> Command? {
        guard s.winner == nil else { return nil }
        if s.phase == .setup { return placeBomber(in: s) }
        if s.pendingReaction != nil { return w.reacts ? reaction(in: s) : .declineReaction }
        if let c = s.pendingChoice { return choice(c, in: s) }
        let me = s.activeSide
        if !s.pendingReconDraw.isEmpty { return reconChoice(in: s) }
        if s.pendingReplacements != nil { return replacementChoice(in: s) }
        let enemies = s.units.filter { $0.side != me }

        if let pa = s.pendingAdvance, let u = s.unit(pa.unitID), u.side == me {
            guard shouldAdvance(pa, unit: u, in: s) else { return .holdGround }
            // Battle Fury: worth it when an enemy will be adjacent after the advance.
            if pa.battleFury, w.usesCombatCards,
               let fury = s.combatHand(me).first(where: { $0.effect == .battleFury && $0.hqCost <= s.hqCount(me) && GameEngine.ownSlotOpen($0, in: s) }),
               s.units.contains(where: { $0.side != me && $0.position.distance(to: pa.to) == 1 }) {
                return .advanceWithFury(unitID: u.id, cardID: fury.id)
            }
            return .advance(unitID: u.id)
        }

        if s.phase == .playCard { return chooseCommandCard(in: s, noise: w.cardNoise) }
        guard !enemies.isEmpty else { return endTurnCommand(in: s) }

        if w.usesCombatCards, GameEngine.canPlayWithCommand(in: s), let c = combatCardChoice(in: s, enemies: enemies) { return c }

        // Advance Over the Top: take the bonus hexes if they help.
        if let x = s.pendingExtraMove, let u = s.unit(x.unitID), u.side == me, let m = bestExtraMove(u, in: s, w) { return m }

        // Breakthrough: a unit on the enemy baseline leaves the battlefield for a medal.
        if let u = s.units.first(where: { $0.side == me && GameEngine.canExit($0.id, in: s) }) {
            return .exitBattlefield(unitID: u.id)
        }

        // Tanks: a bogged tank is ordered to recover (buying a die when HQ is plentiful); one that
        // has just failed and cannot usefully fire stays as it is rather than being ditched.
        if let t = s.units.first(where: { $0.side == me && GameEngine.canRecoverTank($0.id, in: s) }) {
            let spare = s.hqCount(me) - s.orderPlan.hqPerUnit
            let free = t.tank?.model.spec.recoveryDice ?? 1
            return .recoverTank(unitID: t.id, hqDice: (spare >= 4 || free == 0) ? 1 : 0)
        }

        // All movement precedes all battle, so moves are chosen first; attacks are
        // only issued once no worthwhile move remains.
        var best: (value: Double, command: Command)?
        var bestMove: (value: Double, command: Command)?
        /// The best move that fell short of the level's threshold: made anyway if the turn would
        /// otherwise pass with no unit moving or fighting, so a cautious level never just sits.
        var idleMove: (value: Double, command: Command)?
        func consider(_ v: Double, _ c: Command) {
            if case .move = c {
                if bestMove == nil || v > bestMove!.value { bestMove = (v, c) }
            } else if best == nil || v > best!.value { best = (v, c) }
        }

        let payPerOrder = s.orderPlan.hqPerUnit
        for u in s.units where u.side == me && GameEngine.canAct(u, in: s)
            && (!s.attacked.contains(u.id) || s.battleFury.contains(u.id) || GameEngine.barrageSecondAttack(u, in: s)
                || GameEngine.hasTankBonus(u.id, in: s)) {
            // Direct From HQ: keep one HQ back rather than order a marginal unit.
            if payPerOrder > 0 && !s.ordered.contains(u.id) && s.hqCount(me) <= payPerOrder { continue }
            let baseExposure = exposure(of: u, at: u.position, in: s)
            let (fireHere, target) = bestAttack(for: u, at: u.position, movedCost: nil, in: s)
            if let target, fireHere > w.minAttack {
                // A unit already hurt is nearer to giving up its medal.
                let hurt = s.unit(target).map { Double(max(0, $0.fullStrength - $0.strength)) / Double(max(1, $0.fullStrength)) } ?? 0
                consider(fireHere + w.focus * hurt, .attack(unitID: u.id, targetID: target))
            }
            // An Engineer with nothing worth shooting at fortifies the hex it stands on, when the
            // enemy can reach it and the tokens can be spared.
            if w.fortifies, u.specialist == .engineer, fireHere <= w.minAttack, baseExposure > 0.35,
               s.hqCount(me) >= GameEngine.fortifyCost + payPerOrder + 3,
               GameEngine.fortifyHexes(for: u.id, in: s).contains(u.position) {
                let held = objectiveValue(of: u, at: u.position, in: s)
                consider(0.25 + 0.4 * baseExposure + 0.5 * w.objective * held, .fortify(unitID: u.id, hex: u.position))
            }
            // A tank moves a hex at a time, so it may still have a step left after its first.
            guard s.moved[u.id] == nil || (u.kind == .tank && !s.battleStarted), !s.attacked.contains(u.id) else { continue }

            let limit = GameEngine.moveAndFireLimit(u, in: s)
            let nearest = enemies.map { $0.position.distance(to: u.position) }.min() ?? 0
            for (hex, cost) in GameEngine.legalMoves(for: u.id, in: s) {
                let exp = exposure(of: u, at: hex, in: s)
                let newNearest = enemies.map { $0.position.distance(to: hex) }.min() ?? 0
                let advance = Double(nearest - newNearest) * w.push
                var v: Double
                if cost <= limit && s.orderPlan.mode != .rushAndRotation {
                    let (fireThere, _) = bestAttack(for: u, at: hex, movedCost: cost, in: s)
                    v = fireThere - fireHere + advance - w.risk * (exp - baseExposure)
                } else {
                    v = advance * 1.5 - w.risk * (exp - baseExposure) - (fireHere > w.minAttack ? fireHere : 0)
                }
                v += Double(s.map.rules(at: hex).ignoreSoldiersRanged) * 0.1
                v += w.objective * (objectiveValue(of: u, at: hex, in: s) - objectiveValue(of: u, at: u.position, in: s))
                if u.kind == .tank {
                    // Each bog die is a 1-in-6 chance of losing the tank's mobility.
                    v -= 0.3 * Double(GameEngine.tankBogDice(step: cost, entering: hex, takingGround: false, side: me, in: s))
                }
                if v > w.minMove { consider(v, .move(unitID: u.id, to: hex)) }
                else if v > 0, idleMove == nil || v > idleMove!.value { idleMove = (v, .move(unitID: u.id, to: hex)) }
            }
        }
        if let m = bestMove?.command { return m }
        // The reserve artillery always fires before any unit battles.
        if s.attacked.isEmpty, let a = artilleryChoice(in: s) { return a }
        // Wire Cutters: free the ordered infantry standing in wire before they fight.
        if w.usesCombatCards, let wc = s.combatHand(me).first(where: { $0.effect == .wireCutters }),
           GameEngine.ownTurnBlocker(wc, in: s) == nil,
           GameEngine.wireCutterUnits(in: s).contains(where: { !s.attacked.contains($0.id) }) {
            return .playCombatCard(cardID: wc.id, targetID: nil)
        }
        // Machine Gun Cross Fire: one combined roll when that beats the guns firing separately
        // (it usually does against cover, where each separate attack would lose a Flag or a Soldier).
        if w.crossFires, let cf = crossFireChoice(in: s), cf.value > w.minAttack { return cf.command }
        if let b = best?.command { return w.usesCombatCards ? withAttackCard(b, in: s) : b }
        // Nothing to shoot at: clear wire.
        for u in s.units where u.side == me {
            if GameEngine.canClearWire(u.id, in: s) { return .clearWire(unitID: u.id) }
            if let h = GameEngine.wireTargets(for: u.id, in: s).first { return .shellWire(unitID: u.id, hex: h) }
        }
        // Trench Raid: slip back to the start line if it is safer there.
        if GameEngine.canReturnRaider(in: s), let raid = s.trenchRaid, let u = s.unit(raid.unitID),
           exposure(of: u, at: raid.origin, in: s) < exposure(of: u, at: u.position, in: s) {
            return .returnRaider
        }
        if s.moved.isEmpty && s.attacked.isEmpty, let m = idleMove { return m.command }
        return endTurnCommand(in: s)
    }

    // MARK: Command cards

    /// `noise` is the chance in 100 of playing some other legal card. The "dice" for that are the
    /// turn and move counts, never the game's random numbers, so a replay stays in step.
    static func chooseCommandCard(in s: GameState, noise: Int = 0) -> Command? {
        let me = s.activeSide
        let enemies = s.units.filter { $0.side != me }
        var best: (Double, Command)?
        var all: [Command] = []
        for c in s.hand(me) where GameEngine.commandCardBlocker(c, side: me, in: s) == nil {
            let (v, o) = cardValue(c, s, me, enemies)
            let cmd: Command = o == CardPlayOptions() ? .playCard(c.id) : .playCardWith(c.id, o)
            all.append(cmd)
            if best == nil || v > best!.0 { best = (v, cmd) }
        }
        if noise > 0, all.count > 1 {
            let pick = abs(s.turn &* 7919 &+ s.history.count &* 104729)
            if pick % 100 < noise { return all[(pick / 100) % all.count] }
        }
        if let b = best { return b.1 }
        return s.hand(me).first.map { Command.playCard($0.id) }
    }

    /// How useful a Command card is right now, and the options to play it with.
    static func cardValue(_ card: CommandCard, _ s: GameState, _ me: Side, _ enemies: [BattleUnit]) -> (Double, CardPlayOptions) {
        guard let c = GameEngine.effectiveCard(card, for: me, in: s) else {
            return (card.effect == .strikeFirst ? -5 : -1, CardPlayOptions())
        }
        let mine = s.units.filter { $0.side == me }
        func engaged(_ u: BattleUnit) -> Bool { enemies.contains { $0.position.distance(to: u.position) <= 4 } }
        func inSection(_ u: BattleUnit, _ secs: [Sector]) -> Bool {
            secs.contains { $0.contains(u.position, mapWidth: s.map.width, for: me) }
        }
        let hq = s.hqCount(me)
        let artillery = s.scenarioRules.artilleryStrength(me)
        switch c.effect {
        case .section:
            let inSec = mine.filter { inSection($0, c.sectors) }
            let eng = inSec.filter(engaged)
            var v = Double(min(c.totalOrders, eng.count)) + Double(min(c.totalOrders, inSec.count)) * 0.3
            if c.isRecon { v += 0.4 }
            if !c.battlefieldOnly && artillery > 0 && hq >= 2 { v += 0.3 }
            return (v, CardPlayOptions())
        case .artilleryBombard:
            if artillery > 0 && GameEngine.maxTargetingDice(for: me, in: s) >= 2 {
                return (1.6 + 0.3 * Double(min(artillery, hq)), CardPlayOptions(bombardMode: .artilleryTwice))
            }
            return (0.6, CardPlayOptions(bombardMode: .orderOneUnit))
        case .bigShow:
            return (Double(s.hand(me).count) * 0.55 + 0.3, CardPlayOptions())
        case .directFromHQ:
            let n = min(max(0, hq - 1), mine.filter(engaged).count)
            return (Double(n) * 0.9, CardPlayOptions())
        case .infantryAssault:
            var bestSector = Sector.centre, bestCount = -1.0
            for sec in Sector.allCases {
                let inf = mine.filter { $0.kind == .infantry && inSection($0, [sec]) }
                let v = Double(inf.filter(engaged).count) + Double(inf.count) * 0.3
                if v > bestCount { bestCount = v; bestSector = sec }
            }
            return (bestCount * 1.05, CardPlayOptions(sector: bestSector))
        case .replacements:
            let missing = Double(mine.reduce(0) { $0 + $1.missing })
            return (min(missing, Double(s.hand(me).count) * 0.67) * 0.6, CardPlayOptions())
        case .rushAndRotation:
            return (0.4, CardPlayOptions())
        case .stormOfFire:
            let shooters = mine.filter { u in
                GameEngine.adjacentEnemies(of: u, in: s).isEmpty
                    && enemies.contains { e in (2...u.kind.def.range).contains(e.position.distance(to: u.position)) }
            }
            return (Double(min(4, shooters.count)) * 1.1, CardPlayOptions())
        case .whistlesAndBugleCalls:
            let g = GameEngine.connectedGroups(of: me, in: s)
                .map { grp in grp.filter { id in s.unit(id).map(engaged) ?? false }.count }.max() ?? 0
            return (Double(g) * 0.95, CardPlayOptions())
        case .counterAttack, .strikeFirst:
            return (-1, CardPlayOptions())
        }
    }

    // MARK: Set-up, choices, Recon, Replacements and artillery

    /// Special personnel at set-up: the most useful figure the side may choose, on the eligible
    /// unit nearest the enemy (support weapons take their Loader wherever they stand).
    static func placeBomber(in s: GameState) -> Command? {
        guard let p = s.pendingBombers.first else { return nil }
        let enemies = s.units.filter { $0.side != p.side }
        func nearest(_ u: BattleUnit) -> Int { enemies.map { $0.position.distance(to: u.position) }.min() ?? 99 }
        let preference: [Specialist] = [.officer, .elite, .lightMachineGun, .flamethrower, .bomber, .marksman, .heavyWeapons, .engineer, .spotter]
        for type in preference where p.choices.contains(type) && type.implemented {
            let hosts = GameEngine.specialistHosts(for: type, in: s)
            guard let u = hosts.min(by: { (nearest($0), $0.id) < (nearest($1), $1.id) }) else { continue }
            return type == .bomber ? .placeBomber(unitID: u.id) : .placeSpecialist(unitID: u.id, type: type)
        }
        // Nothing useful fits: take any legal placement so set-up can finish.
        for type in p.choices {
            if let u = GameEngine.specialistHosts(for: type, in: s).first { return .placeSpecialist(unitID: u.id, type: type) }
        }
        return nil
    }

    /// Espionage / Mata Hari: give back the least useful card. Short Supply: the safest baseline hex.
    static func choice(_ pc: PendingChoice, in s: GameState) -> Command {
        switch pc.kind {
        case .espionage:
            let theirs = s.combatHand(pc.side.opponent).filter { pc.cards.contains($0.id) }
            let giveBack = theirs.min { ($0.hqCost, $0.id) < ($1.hqCost, $1.id) }
            return .chooseCard(giveBack?.id ?? pc.cards[0])
        case .mataHari:
            let theirs = s.hand(pc.side.opponent).filter { pc.cards.contains($0.id) }
            func worth(_ c: CommandCard) -> Int { c.isTactic ? 2 : (c.ordersAll ? 4 : c.totalOrders) }
            let giveBack = theirs.min { (worth($0), $0.id) < (worth($1), $1.id) }
            return .chooseCard(giveBack?.id ?? pc.cards[0])
        case .shortSupply:
            let enemies = s.units.filter { $0.side != pc.side }
            func score(_ h: HexCoord) -> Double {
                let cover = Double(s.map.rules(at: h).ignoreSoldiersRanged)
                let near = Double(enemies.map { $0.position.distance(to: h) }.min() ?? 0)
                return cover - near * 0.1
            }
            let pick = pc.hexes.max { score($0) < score($1) } ?? pc.hexes[0]
            return .chooseHex(pick)
        }
    }

    /// Recon: take the Time Pressure medal when allowed, otherwise keep the more useful card.
    static func reconChoice(in s: GameState) -> Command {
        let me = s.activeSide
        if s.scenarioRules.timePressureSide == me && s.medalCount(me) + 1 < s.rules.medalsToWin {
            return .takeTimePressureMedal
        }
        let enemies = s.units.filter { $0.side != me }
        let best = s.pendingReconDraw.max { cardValue($0, s, me, enemies).0 < cardValue($1, s, me, enemies).0 }
        return .keepCommandCard(best?.id ?? s.pendingReconDraw[0].id)
    }

    /// Replacements: figures to the unit most in need near the front; infantry first for Soldier results.
    static func replacementChoice(in s: GameState) -> Command {
        let me = s.activeSide
        let enemies = s.units.filter { $0.side != me }
        let targets = GameEngine.replacementTargets(in: s)
        guard !targets.isEmpty, let pool = s.pendingReplacements else { return .finishReplacements }
        func score(_ u: BattleUnit) -> Double {
            let near = Double(enemies.map { $0.position.distance(to: u.position) }.min() ?? 9)
            return Double(u.missing) - near * 0.15 + (pool.infantry > 0 && u.kind == .infantry ? 2 : 0)
        }
        let pick = targets.max { score($0) < score($1) }!
        return .assignReplacement(unitID: pick.id)
    }

    /// Fire the reserve artillery when the expected damage to the enemy is worth the HQ spent.
    /// Uses only public information (no peeking at dice).
    static func artilleryChoice(in s: GameState) -> Command? {
        let me = s.activeSide
        let maxDice = GameEngine.maxTargetingDice(for: me, in: s)
        let free = GameEngine.freeTargetingDice(for: me, in: s) + s.artilleryDicePaid
        // Keep 1 HQ back for a reaction card unless the dice are already paid for.
        let dice = min(maxDice, max(free, s.hqCount(me) + free - 1))
        guard dice >= 1 else { return nil }
        let pMatch = 1 - pow(5.0 / 6.0, Double(dice - 1))           // a die shares its number with another
        let onTargetDice = Double(dice) * pMatch
        let ringDice = Double(dice) / 6
        let box = s.effects.contains(.boxBarrage)
        func hitChance(_ h: HexCoord, onTarget: Bool) -> Double {
            let protected = !box && s.map.rules(at: h).ignoreSoldiersRanged > 0
            return (onTarget || box ? 2.0 / 6 : 1.0 / 6) + (protected ? 0 : 2.0 / 6)
        }
        var best: (Double, HexCoord)?
        for target in s.units.filter({ $0.side != me }).map(\.position) where GameEngine.canOrderArtillery(at: target, in: s) {
            var v = 0.0
            func score(_ h: HexCoord, _ d: Double, onTarget: Bool) {
                guard let u = s.unit(at: h) else { return }
                let hits = d * hitChance(h, onTarget: onTarget)
                let kill = u.strength <= 1 ? hits : hits / Double(u.strength)
                v += (u.side == me ? -1.3 : 1) * (hits + kill)
            }
            score(target, onTargetDice, onTarget: true)
            for h in GameEngine.templateHexes(around: target, firedBy: me) { score(h, ringDice, onTarget: false) }
            if best == nil || v > best!.0 { best = (v, target) }
        }
        let cost = GameEngine.artilleryCost(dice: dice, for: me, in: s)
        guard let pick = best, pick.0 > 0.25 * Double(cost) + 0.3 else { return nil }
        return .artillery(target: pick.1, dice: dice)
    }

    // MARK: Combat cards

    /// Answer a reaction window: play the card when it clearly pays off.
    public static func reaction(in s: GameState) -> Command {
        guard let r = s.pendingReaction else { return .declineReaction }
        let side = r.side
        let hq = s.hqCount(side)
        let a = r.attackerID.flatMap { s.unit($0) }
        let d = r.defenderID.flatMap { s.unit($0) }
        for id in r.options {
            if let c = s.combatHand(side).first(where: { $0.id == id }) {
                guard c.hqCost <= hq else { continue }
                switch c.effect {
                case .buttAndBayonet, .returnFire, .surpriseAmbush:
                    if let d, let a, GameEngine.preview(attacker: d, target: a, in: s) != nil { return .react(cardID: id) }
                case .bodyArmour:
                    return .react(cardID: id)
                case .holdAtAllCosts:
                    let plan = s.orderPlan
                    if plan.totalOrders >= 3 && hq >= c.hqCost + 1 { return .react(cardID: id) }
                case .lostMessenger:
                    if s.orderPlan.totalOrders >= 3 { return .react(cardID: id) }
                case .trenchFoot:
                    if let a, s.units.contains(where: { $0.side == side && $0.position.distance(to: a.position) <= 1 })
                        || s.objectives.contains(where: { $0.hexes.contains(a.position) }) {
                        return .react(cardID: id)
                    }
                case .shellShortage:
                    if let pa = s.pendingArtillery, pa.dice >= 3 { return .react(cardID: id) }
                default:
                    break
                }
            } else if let d, let a, let p = GameEngine.preview(attacker: d, target: a, in: s),
                      p.expectedHits >= 1.0 || a.strength <= 2 {
                // Strike First (a Command card).
                return .react(cardID: id)
            }
        }
        return .declineReaction
    }

    /// End of turn: draw while the combat hand is thin, otherwise bank HQ (using Improved Logistics if held).
    static func endTurnCommand(in s: GameState) -> Command {
        let me = s.activeSide
        let hand = s.combatHand(me)
        let canDraw = hand.count < s.rules.combatHandLimit && !(s.combatDeck.isEmpty && s.combatDiscard.isEmpty)
        if canDraw && (hand.count < 2 || s.hqCount(me) >= 4) { return .endTurnChoosing(EndTurnChoice(takeHQ: false)) }
        if let l = hand.first(where: { $0.effect == .improvedLogistics }), GameEngine.ownSlotOpen(l, in: s) {
            return .endTurnChoosing(EndTurnChoice(takeHQ: true, logisticsCardID: l.id))
        }
        return .endTurnChoosing(EndTurnChoice(takeHQ: true))
    }

    /// A "with your command card" play worth its HQ, if any.
    static func combatCardChoice(in s: GameState, enemies: [BattleUnit]) -> Command? {
        let me = s.activeSide
        let hq = s.hqCount(me)
        var best: (Double, Command)?
        func offer(_ v: Double, _ c: Command) { if v > 0.6, best == nil || v > best!.0 { best = (v, c) } }
        let mine = s.units.filter { $0.side == me }
        let onObjective: (BattleUnit) -> Bool = { u in s.objectives.contains { $0.hexes.contains(u.position) } }
        for card in s.combatHand(me) where card.timing == .withCommand && GameEngine.ownTurnBlocker(card, in: s) == nil {
            let cost = Double(card.hqCost) * 0.35
            let targets = GameEngine.combatTargets(card, in: s)
            switch card.effect {
            case .machineGunBarrage, .mortarBarrage:
                let kind: UnitKind = card.effect == .machineGunBarrage ? .machineGun : .mortar
                let shooters = mine.filter { $0.kind == kind && GameEngine.canAct($0, in: s) && !GameEngine.attackOptions(for: $0.id, in: s).isEmpty }
                offer(Double(shooters.count) * 1.2 - cost, .playCombatCard(cardID: card.id, targetID: nil))
            case .threeOnAMatch:
                if let t = targets.min(by: { $0.strength < $1.strength }) {
                    offer((t.strength == 1 ? 1.4 : 0.6) - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                }
            case .strafingRun:
                // Four dice at range: half of them hit on average, less whatever the cover takes off.
                func worth(_ t: BattleUnit) -> Double {
                    let expected = max(0.3, Double(CombatLibrary.strafingDice) * 0.5 - Double(s.map.rules(at: t.position).ignoreSoldiersRanged))
                    return expected * 0.6 + (Double(t.strength) <= expected ? 1.2 : 0) + (onObjective(t) ? 0.4 : 0)
                }
                if let t = targets.max(by: { worth($0) < worth($1) }) {
                    offer(worth(t) - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                }
            case .physician:
                if let t = targets.max(by: { $0.missing < $1.missing }) {
                    let n = min(t.missing, card.maxHQCost ?? 3, hq - 1)
                    if n >= 2 { offer(Double(n) * 0.5, .playCombatCardWith(cardID: card.id, choice: CardChoice(unitID: t.id, amount: n))) }
                }
            case .stretcherBearer:
                // Remove a last-figure enemy holding an objective, or rescue one of ours before it yields a medal.
                if let t = targets.first(where: { $0.side != me && onObjective($0) }) {
                    offer(1.8 - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                } else if let t = targets.first(where: { u in u.side == me && enemies.contains { $0.position.distance(to: u.position) <= 2 } }) {
                    offer(1.3 - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                }
            case .gasAttack:
                let ready = mine.filter { GameEngine.canAct($0, in: s) && $0.kind != .infantry }
                offer(Double(ready.count) * 0.4 - cost, .playCombatCard(cardID: card.id, targetID: nil))
            case .messengerPigeons:
                offer(1.4 - cost, .playCombatCard(cardID: card.id, targetID: nil))
            case .boxBarrage:
                if s.scenarioRules.artilleryStrength(me) >= 2 && hq >= card.hqCost + 2 && s.orderPlan.artilleryAttacks > 0 {
                    offer(1.1 - cost, .playCombatCard(cardID: card.id, targetID: nil))
                }
            case .advanceOverTheTop:
                let movers = mine.filter { GameEngine.canAct($0, in: s) && GameEngine.adjacentEnemies(of: $0, in: s).isEmpty }
                offer(Double(min(3, movers.count)) * 0.35 + 0.2 - cost, .playCombatCard(cardID: card.id, targetID: nil))
            case .espionage:
                if s.combatHand(me.opponent).count >= 2 { offer(1.0 - cost, .playCombatCard(cardID: card.id, targetID: nil)) }
            case .mataHari:
                if s.hand(me.opponent).count >= 3 { offer(1.3 - cost, .playCombatCard(cardID: card.id, targetID: nil)) }
            case .shortSupply:
                if let t = targets.first(where: { $0.side != me && onObjective($0) }) {
                    offer(1.6 - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                }
            case .tactician:
                if let c = s.orderPlan.card, let current = c.sectors.first {
                    func count(_ sec: Sector) -> Int {
                        mine.filter { u in sec.contains(u.position, mapWidth: s.map.width, for: me)
                            && enemies.contains { $0.position.distance(to: u.position) <= 4 } }.count
                    }
                    if let better = Sector.allCases.max(by: { count($0) < count($1) }), count(better) >= count(current) + 2 {
                        offer(Double(count(better) - count(current)) * 0.6 - cost,
                              .playCombatCardWith(cardID: card.id, choice: CardChoice(sector: better)))
                    }
                }
            case .trenchRaid:
                if let t = targets.first(where: { u in enemies.contains { (2...4).contains($0.position.distance(to: u.position)) } }) {
                    offer(1.2 - cost, .playCombatCard(cardID: card.id, targetID: t.id))
                }
            default:
                break
            }
        }
        return best?.1
    }

    /// Upgrade an attack with Hand Grenade (close) or Lice (target in cover) when affordable.
    static func withAttackCard(_ c: Command, in s: GameState) -> Command {
        guard case .attack(let uid, let tid) = c, let u = s.unit(uid), let t = s.unit(tid) else { return c }
        let me = s.activeSide
        let close = u.position.distance(to: t.position) == 1
        let flags = close ? s.map.rules(at: t.position).ignoreFlagsClose : s.map.rules(at: t.position).ignoreFlagsRanged
        // Under Direct From HQ the unit's own order has to be paid for as well.
        let orderCost = s.ordered.contains(uid) || u.tank?.alwaysOrdered == true ? 0 : s.orderPlan.hqPerUnit
        for card in s.combatHand(me) where card.hqCost + orderCost <= s.hqCount(me) && GameEngine.ownSlotOpen(card, in: s) {
            if card.effect == .handGrenade && close { return .attackWithCard(unitID: uid, targetID: tid, cardID: card.id) }
            if card.effect == .lice && flags > 0 { return .attackWithCard(unitID: uid, targetID: tid, cardID: card.id) }
        }
        return c
    }

    /// Advance Over the Top: the best bonus hex, if it is worth taking.
    static func bestExtraMove(_ u: BattleUnit, in s: GameState, _ w: Weights) -> Command? {
        let enemies = s.units.filter { $0.side != u.side }
        let nearest = enemies.map { $0.position.distance(to: u.position) }.min() ?? 0
        let here = exposure(of: u, at: u.position, in: s)
        var best: (Double, HexCoord)?
        for (hex, _) in GameEngine.legalMoves(for: u.id, in: s) {
            let newNearest = enemies.map { $0.position.distance(to: hex) }.min() ?? 0
            var v = Double(nearest - newNearest) * w.push - w.risk * (exposure(of: u, at: hex, in: s) - here)
            v += Double(s.map.rules(at: hex).ignoreSoldiersRanged) * 0.1
            v += objectiveValue(of: u, at: hex, in: s) - objectiveValue(of: u, at: u.position, in: s)
            if v > 0.1, best == nil || v > best!.0 { best = (v, hex) }
        }
        return best.map { .move(unitID: u.id, to: $0.1) }
    }

    /// Advance when it earns a Battle Fury attack on an adjacent enemy, or the new hex is at least as safe.
    static func shouldAdvance(_ pa: PendingAdvance, unit u: BattleUnit, in s: GameState) -> Bool {
        let enemyNext = s.units.contains(where: { $0.side != u.side && $0.position.distance(to: pa.to) == 1 })
        if (pa.battleFury || pa.furyContinues) && enemyNext { return true }
        if s.objectives.contains(where: { $0.hexes.contains(pa.to) }) { return true }
        let coverTo = s.map.rules(at: pa.to).ignoreSoldiersRanged
        let coverHere = s.map.rules(at: u.position).ignoreSoldiersRanged
        return coverTo >= coverHere && exposure(of: u, at: pa.to, in: s) <= exposure(of: u, at: u.position, in: s) + 0.3
    }

    /// Reward for standing on (or approaching) objective hexes; denying the enemy counts too.
    static func objectiveValue(of u: BattleUnit, at hex: HexCoord, in s: GameState) -> Double {
        var v = 0.0
        for o in s.objectives {
            if let k = o.unitKind, k != u.kind { continue }       // not an objective this unit can take
            let mine = o.side == nil || o.side == u.side
            let worth = Double(o.value)
            if o.hexes.contains(hex) {
                v += (mine ? 1.5 : 0.6) * worth
            } else if mine, let d = o.hexes.map({ hex.distance(to: $0) }).min() {
                v -= 0.05 * worth * Double(d)
            }
        }
        // Breakthrough: every row nearer the enemy baseline is worth a little.
        if s.scenarioRules.breakthroughSide == u.side {
            let target = u.side.baselineAtTop ? s.map.height - 1 : 0
            v -= 0.04 * Double(abs(hex.row - target))
        }
        return v
    }

    /// The best cross fire available, if combining the guns is worth more than their best separate attacks.
    static func crossFireChoice(in s: GameState) -> (value: Double, command: Command)? {
        let me = s.activeSide
        let guns = s.units.filter { $0.side == me && $0.canCrossFire && GameEngine.mayBattle($0, in: s) }
        guard guns.count >= 2 else { return nil }
        // Direct From HQ: do not spend HQ ordering extra guns into a cross fire.
        guard s.orderPlan.hqPerUnit == 0 || guns.allSatisfy({ s.ordered.contains($0.id) }) else { return nil }
        var best: (value: Double, command: Command)?
        for t in s.units where t.side != me {
            // Guns already ordered come first; drop guns from the end until the card's orders cover the rest.
            var able = guns.filter { GameEngine.canCrossFire($0, at: t, in: s) }
                .sorted { (s.ordered.contains($0.id) ? 0 : 1, $0.id) < (s.ordered.contains($1.id) ? 0 : 1, $1.id) }
            var found: AttackPreview?
            while able.count >= 2 {
                if let p = GameEngine.crossFirePreview(attackers: able.map(\.id), target: t.id, in: s) { found = p; break }
                able.removeLast()
            }
            guard let p = found else { continue }
            let together = attackValue(p)
            let apart = able.reduce(0.0) { $0 + bestAttack(for: $1, at: $1.position, movedCost: nil, in: s).0 }
            if together > apart + 0.05, best == nil || together > best!.value {
                best = (together, .crossFire(unitIDs: able.map(\.id), targetID: t.id))
            }
        }
        return best
    }

    static func attackValue(_ p: AttackPreview) -> Double {
        p.expectedHits + p.retreatChance * 0.3 + p.eliminationChance * 2.0
    }

    /// The same, knowing the target: a tank gives up two medals where a soldier unit gives one.
    static func attackValue(_ p: AttackPreview, in s: GameState) -> Double {
        let tank = s.unit(p.targetID)?.kind == .tank
        return p.expectedHits + p.retreatChance * 0.3 + p.eliminationChance * (tank ? 4.0 : 2.0)
    }

    /// Dice a unit rolls at a range, from its own figures: each tank model has its own.
    static func dice(of e: BattleUnit, atRange r: Int) -> Int {
        if let spec = e.tank?.model.spec {
            if r == 1 { return spec.closeDice }
            return r - 2 < spec.rangedDice.count ? spec.rangedDice[r - 2] : 0
        }
        let table = e.kind.def.diceByRange
        return r >= 1 && r - 1 < table.count ? table[r - 1] : 0
    }

    /// Best attack value for `u` if it stood at `hex` (hypothetical; does not mutate the real state).
    static func bestAttack(for u: BattleUnit, at hex: HexCoord, movedCost: Int?, in s: GameState) -> (Double, Int?) {
        var h = s
        if let i = h.units.firstIndex(where: { $0.id == u.id }) { h.units[i].position = hex }
        if let c = movedCost { h.moved[u.id] = c }
        let best = GameEngine.attackOptions(for: u.id, in: h).max { attackValue($0, in: h) < attackValue($1, in: h) }
        return (best.map { attackValue($0, in: h) } ?? 0, best?.targetID)
    }

    /// Expected hits enemies could inflict on `u` at `hex` next turn (assumes they may step 1 closer; ignores LOS).
    static func exposure(of u: BattleUnit, at hex: HexCoord, in s: GameState) -> Double {
        let t = s.map.rules(at: hex)
        var total = 0.0
        for e in s.units where e.side != u.side {
            let d = e.position.distance(to: hex)
            // A bogged or ditched tank, or one fixed in place, cannot close the distance.
            let step = (e.tank.map { $0.condition == .operational } ?? true) ? 1 : 0
            guard d >= 1, d <= e.reach + step else { continue }
            let r = max(1, d - step)
            let close = r == 1
            total += Dice.odds(dice: dice(of: e, atRange: r), close: close,
                               ignoreSoldiers: close ? t.ignoreSoldiersClose : t.ignoreSoldiersRanged,
                               ignoreFlags: 0, strength: 99).0
        }
        return total
    }

    /// Kept for callers that score a Section card on its own.
    static func cardScore(_ c: CommandCard, _ s: GameState, _ me: Side, _ enemies: [BattleUnit]) -> Double {
        cardValue(c, s, me, enemies).0
    }
}
