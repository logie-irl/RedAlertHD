import Foundation

/// Playing Command cards (Section and Tactic cards), combat cards on your own turn, the choices
/// some cards ask for, and the end-of-turn card economy.
extension GameEngine {

    // MARK: Command cards

    /// The card a Counter Attack would copy for `side` now: the opponent's last Command card, mirrored.
    public static func counterAttackCopy(for side: Side, in s: GameState) -> PlayedCommand? {
        guard let last = s.lastPlays[side.opponent] else { return nil }
        var o = last.options
        o.sector = o.sector?.mirrored
        return PlayedCommand(card: last.card.mirrored, options: o)
    }

    /// The card that is resolved if `card` is played now (a Counter Attack's copy; nil if it orders nothing).
    public static func effectiveCard(_ card: CommandCard, for side: Side, in s: GameState) -> CommandCard? {
        switch card.effect {
        case .counterAttack: return counterAttackCopy(for: side, in: s)?.card
        case .strikeFirst: return nil
        default: return card
        }
    }

    /// Why this Command card cannot be played as the turn's card now (nil if it can).
    public static func commandCardBlocker(_ card: CommandCard, side: Side, in s: GameState) -> RuleError? {
        let others = s.hand(side).filter { $0.id != card.id }
        let otherPlayable = others.contains { c in
            c.effect != .strikeFirst && !(c.effect == .counterAttack && s.lastPlays[side.opponent] == nil)
        }
        switch card.effect {
        case .strikeFirst:
            // A reaction card: it is only played as the turn's card when nothing else can be.
            return otherPlayable ? .wrongTiming : nil
        case .counterAttack:
            return s.lastPlays[side.opponent] == nil && otherPlayable ? .nothingToCopy : nil
        default:
            return nil
        }
    }

    static func playCommandCard(_ id: String, _ options: CardPlayOptions, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard s.phase == .playCard else { throw RuleError.cardAlreadyPlayed }
        let side = s.activeSide
        var hand = s.hand(side)
        guard let idx = hand.firstIndex(where: { $0.id == id }) else { throw RuleError.cardNotInHand }
        let card = hand[idx]
        if let why = commandCardBlocker(card, side: side, in: s) { throw why }
        let handCount = hand.count            // Big Show and Replacements count the card itself
        hand.remove(at: idx)
        s.hands[side] = hand
        s.activeCard = card
        s.phase = .act
        s.commandWindowDone = false
        e.append(.cardPlayed(side: side, card: card.name))

        var effective = effectiveCard(card, for: side, in: s)
        var opts = options
        if card.effect == .counterAttack, let copy = counterAttackCopy(for: side, in: s) {
            opts = CardPlayOptions(sector: options.sector ?? copy.options.sector,
                                   bombardMode: options.bombardMode ?? copy.options.bombardMode)
            e.append(.cardCopied(side: side, card: copy.card.name))
        }
        if let c = effective {
            if c.effect == .infantryAssault && opts.sector == nil { opts.sector = .centre }
            if c.effect == .artilleryBombard && opts.bombardMode == nil {
                opts.bombardMode = s.scenarioRules.artilleryStrength(side) > 0 ? .artilleryTwice : .orderOneUnit
            }
            s.lastPlays[side] = PlayedCommand(card: c, options: opts)
        } else {
            s.lastPlays[side] = nil
            effective = nil
        }
        s.orderPlan = buildPlan(effective, opts, handCount: handCount, &s, &e)
    }

    /// Turn a Command card into this turn's orders. Big Show and Replacements roll their dice here.
    static func buildPlan(_ card: CommandCard?, _ o: CardPlayOptions, handCount: Int,
                          _ s: inout GameState, _ e: inout [GameEvent]) -> OrderPlan {
        var plan = OrderPlan()
        plan.card = card
        guard let c = card else { return plan }
        let side = s.activeSide
        switch c.effect {
        case .section:
            plan.allowances = sectionAllowances(c)
        case .artilleryBombard:
            if o.bombardMode == .orderOneUnit {
                plan.allowances = [OrderAllowance(label: "1 unit anywhere", count: 1)]
            } else {
                plan.allowances = [OrderAllowance(label: "Reserve artillery, two attacks", count: 2, artilleryOnly: true)]
                plan.artilleryAttacks = 2
            }
        case .bigShow:
            let faces = rollDice(max(1, handCount), card: c.name, &s, &e)
            let soldiers = faces.filter { $0 == .soldier }.count
            let deadly = faces.filter { $0 == .deadly }.count
            let flags = faces.filter { $0 == .flag }.count
            let hq = faces.filter { $0 == .hq }.count
            if soldiers > 0 {
                plan.allowances.append(OrderAllowance(label: "\(soldiers) infantry", kinds: [.infantry], count: soldiers, battlefieldOnly: true))
            }
            if deadly > 0 {
                plan.allowances.append(OrderAllowance(label: "\(deadly) machine gun or mortar", kinds: [.machineGun, .mortar],
                                                      count: deadly, battlefieldOnly: true))
            }
            if flags > 0 {
                plan.allowances.append(OrderAllowance(label: "\(flags) of your choice", count: flags, battlefieldOnly: true))
            }
            if hq > 0 {
                let got = gainHQ(side, hq, &s)
                if got > 0 { e.append(.hqGained(side: side, amount: got)) }
            }
            plan.bonusDice = 1
            // Both decks are shuffled with their own discards; cards in hand stay there.
            s.commandDeck.append(contentsOf: s.commandDiscard)
            s.commandDiscard = []
            s.rng.shuffle(&s.commandDeck)
            s.combatDeck.append(contentsOf: s.combatDiscard)
            s.combatDiscard = []
            s.rng.shuffle(&s.combatDeck)
            e.append(.decksReshuffled)
        case .counterAttack, .strikeFirst:
            break
        case .directFromHQ:
            plan.allowances = [OrderAllowance(label: "Any battlefield units, 1 HQ each", count: 99, battlefieldOnly: true)]
            plan.hqPerUnit = 1
            plan.noHQFromRolls = true
        case .infantryAssault:
            if s.units.contains(where: { $0.side == side && $0.kind == .infantry }) {
                let sec = o.sector ?? .centre
                plan.allowances = [OrderAllowance(label: "All infantry in \(sec.displayName)", sectors: [sec], kinds: [.infantry],
                                                  count: 99, battlefieldOnly: true)]
                plan.mode = .infantryAssault
            } else {
                plan.allowances = [OrderAllowance(label: "1 unit anywhere (no infantry left)", count: 1)]
            }
        case .replacements:
            let faces = rollDice(max(1, handCount), card: c.name, &s, &e)
            let pool = ReplacementPool(infantry: faces.filter { $0 == .soldier }.count,
                                       any: faces.filter { $0 == .flag || $0 == .hq }.count)
            s.pendingReplacements = pool
            if !replacementTargetsExist(s) { s.pendingReplacements = nil }
        case .rushAndRotation:
            plan.allowances = [OrderAllowance(label: "Up to 4 soldier units", kinds: [.infantry, .machineGun, .mortar],
                                              count: 4, battlefieldOnly: true)]
            plan.mode = .rushAndRotation
        case .stormOfFire:
            plan.allowances = [OrderAllowance(label: "Up to 4 units not next to an enemy", count: 4, battlefieldOnly: true)]
            plan.mode = .stormOfFire
            plan.bonusDice = 1
        case .whistlesAndBugleCalls:
            plan.allowances = [OrderAllowance(label: "One connected group", count: 99, battlefieldOnly: true)]
            plan.groups = connectedGroups(of: side, in: s)
        }
        plan.summary = plan.allowances.isEmpty ? "No orders" : plan.allowances.map(\.label).joined(separator: " + ")
        return plan
    }

    /// What a Command card would order if played now, without rolling any dice (for previews):
    /// the plan and the units it could order. Big Show and Replacements depend on the dice, so
    /// every unit that might be ordered is shown.
    public static func previewOrders(_ card: CommandCard, options: CardPlayOptions = CardPlayOptions(),
                                     side: Side, in s: GameState) -> (plan: OrderPlan, units: [Int]) {
        var t = s
        t.activeSide = side
        t.phase = .act
        t.activeCard = card
        t.ordered = []
        t.orderEntries = []
        t.moved = [:]
        t.attacked = []
        let eff = effectiveCard(card, for: side, in: s)
        var plan = OrderPlan()
        plan.card = eff
        switch eff?.effect {
        case .bigShow?:
            plan.allowances = [OrderAllowance(label: "Decided by the dice", count: 99, battlefieldOnly: true)]
            plan.summary = "Roll 1 die per card in your hand"
        case .replacements?:
            let damaged = s.units.filter { $0.side == side && $0.missing > 0 }.map(\.id)
            plan.allowances = [OrderAllowance(label: "Units that recover figures", unitIDs: damaged, count: 99)]
            plan.summary = "Roll 1 die per card in your hand"
        default:
            var o = options
            if card.effect == .counterAttack, let copy = counterAttackCopy(for: side, in: s) {
                o = CardPlayOptions(sector: options.sector ?? copy.options.sector,
                                    bombardMode: options.bombardMode ?? copy.options.bombardMode)
            }
            if eff?.effect == .infantryAssault && o.sector == nil { o.sector = .centre }
            var scratch: [GameEvent] = []
            plan = buildPlan(eff, o, handCount: s.hand(side).count, &t, &scratch)
        }
        t.orderPlan = plan
        let units = t.units.filter { $0.side == side && canOrder(id: $0.id, at: $0.position, kind: $0.kind, in: t) }.map(\.id)
        return (plan, units)
    }

    static func rollDice(_ n: Int, card: String, _ s: inout GameState, _ e: inout [GameEvent]) -> [DieFace] {
        var rolls: [Int] = []
        for _ in 0..<n { rolls.append(s.rng.rollDie()) }
        e.append(.tacticRolled(card: card, faces: rolls))
        return rolls.map(DieFace.init(roll:))
    }

    // MARK: Replacements

    /// Units that could take a replacement figure from what is left in the pool.
    public static func replacementTargets(in s: GameState) -> [BattleUnit] {
        guard let pool = s.pendingReplacements else { return [] }
        return s.units.filter { u in
            u.side == s.activeSide && u.missing > 0 && (pool.any > 0 || (pool.infantry > 0 && u.kind == .infantry))
        }
    }

    static func replacementTargetsExist(_ s: GameState) -> Bool { !replacementTargets(in: s).isEmpty }

    static func assignReplacement(_ uid: Int, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard var pool = s.pendingReplacements else { throw RuleError.wrongTiming }
        guard let i = s.units.firstIndex(where: { $0.id == uid }), s.units[i].side == s.activeSide,
              s.units[i].missing > 0 else { throw RuleError.invalidTarget }
        // Soldier results go to infantry first; Flag and HQ results can go anywhere.
        if s.units[i].kind == .infantry && pool.infantry > 0 {
            pool.infantry -= 1
        } else if pool.any > 0 {
            pool.any -= 1
        } else {
            throw RuleError.invalidTarget
        }
        s.units[i].strength += 1
        if !pool.recovered.contains(uid) { pool.recovered.append(uid) }
        e.append(.unitRecovered(id: uid, figures: 1))
        s.pendingReplacements = pool
        if !replacementTargetsExist(s) { finishReplacements(&s, &e) }
    }

    /// Units that recovered a figure may be ordered.
    static func finishReplacements(_ s: inout GameState, _ e: inout [GameEvent]) {
        let recovered = s.pendingReplacements?.recovered ?? []
        s.pendingReplacements = nil
        if !recovered.isEmpty {
            s.orderPlan.allowances = [OrderAllowance(label: "Units that recovered figures", unitIDs: recovered, count: 99)]
        }
        s.orderPlan.summary = s.orderPlan.allowances.isEmpty ? "No orders" : s.orderPlan.allowances.map(\.label).joined(separator: " + ")
    }

    // MARK: Combat cards on your own turn

    /// Cards "with your Command card" are played before any order is given.
    public static func canPlayWithCommand(in s: GameState) -> Bool {
        s.winner == nil && s.phase == .act && s.ordered.isEmpty && s.moved.isEmpty && s.attacked.isEmpty
            && s.artilleryShots == 0 && s.pendingAdvance == nil && nothingPending(s)
    }

    /// Ordered infantry standing in wire (Wire Cutters).
    public static func wireCutterUnits(in s: GameState) -> [BattleUnit] {
        s.units.filter { $0.side == s.activeSide && $0.kind == .infantry && s.ordered.contains($0.id) && s.map.hasWire($0.position) }
    }

    /// Empty hexes on the unit owner's own baseline in the unit's section (Short Supply).
    public static func shortSupplyHexes(for u: BattleUnit, in s: GameState) -> [HexCoord] {
        let row = u.side.baselineAtTop ? 0 : s.map.height - 1
        let secs = s.sectors(of: u.position, for: u.side)
        return (0..<s.map.rowLength(row)).map { HexCoord($0, row) }.filter { h in
            s.map.contains(h) && s.unit(at: h) == nil && secs.contains { $0.contains(h, mapWidth: s.map.width, for: u.side) }
        }
    }

    /// Valid unit targets for a card that targets a unit (empty if it takes none).
    public static func combatTargets(_ card: CombatCard, in s: GameState) -> [BattleUnit] {
        let me = s.activeSide
        switch card.effect {
        case .threeOnAMatch:
            return s.units.filter { $0.side != me && $0.kind.isSoldierUnit }      // the card says a soldier unit: not a tank
        case .strafingRun:
            return s.units.filter { $0.side != me && $0.kind.isSoldierUnit }      // machine-gun fire: no use against armour
        case .stretcherBearer:
            return s.units.filter { $0.kind.isSoldierUnit && $0.strength == 1 }
        case .shortSupply:
            return s.units.filter { !shortSupplyHexes(for: $0, in: s).isEmpty }
        case .trenchRaid:
            return s.units.filter { u in
                u.side == me && u.kind == .infantry && canAct(u, in: s) && s.moved[u.id] == nil && !s.attacked.contains(u.id)
            }
        case .physician:
            return s.units.filter { u in u.side == me && u.kind.isSoldierUnit && u.missing > 0 && canAct(u, in: s) }
        default:
            return []
        }
    }

    /// Why this combat card cannot be played on your own turn right now (nil if it can, given a
    /// valid target). Reaction cards are offered by the engine at their moment instead.
    public static func ownTurnBlocker(_ card: CombatCard, in s: GameState) -> RuleError? {
        let side = s.activeSide
        guard s.phase == .act else { return .mustPlayCard }
        guard ownSlotOpen(card, in: s) else { return .combatCardAlreadyPlayed }
        guard s.hqCount(side) >= card.hqCost else { return .notEnoughHQ }
        let c = s.orderPlan.card
        switch card.timing {
        case .withCommand:
            if card.effect == .physician {
                guard !s.battleStarted, nothingPending(s), s.pendingAdvance == nil else { return .wrongTiming }
            } else {
                guard canPlayWithCommand(in: s) else { return .wrongTiming }
            }
        case .afterMovement:
            guard nothingPending(s), s.pendingAdvance == nil, !wireCutterUnits(in: s).isEmpty else { return .wrongTiming }
        default:
            return .wrongTiming
        }
        switch card.effect {
        case .messengerPigeons:
            guard let c, c.isSingleSection, c.family == .recon || c.family == .probe || c.family == .attack else { return .wrongTiming }
        case .tactician:
            guard let c, c.isSingleSection, c.family == .probe || c.family == .attack || c.family == .assault else { return .wrongTiming }
        case .counterIntelligence:
            guard s.combatDiscard.contains(where: { $0.id != card.id }) else { return .invalidTarget }
        case .boxBarrage, .shellShortage:
            guard s.scenarioRules.artilleryStrength(side) > 0 else { return .noArtillery }
        default:
            break
        }
        if card.effect.targetsUnit && combatTargets(card, in: s).isEmpty { return .invalidTarget }
        return nil
    }

    static func playOwnCombatCard(_ cid: String, _ ch: CardChoice, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        let side = s.activeSide
        let card = try combatCardInHand(cid, side: side, in: s)
        if let why = ownTurnBlocker(card, in: s) { throw why }
        var cost = card.hqCost
        if card.effect == .physician { cost = max(card.hqCost, min(card.maxHQCost ?? 3, ch.amount ?? card.hqCost)) }
        guard s.hqCount(side) >= cost else { throw RuleError.notEnoughHQ }
        var target: BattleUnit? = nil
        if card.effect.targetsUnit {
            guard let tid = ch.unitID, let t = s.unit(tid), combatTargets(card, in: s).contains(where: { $0.id == tid })
            else { throw RuleError.invalidTarget }
            target = t
        }
        switch card.effect {
        case .tactician:
            guard ch.sector != nil else { throw RuleError.invalidTarget }
        case .counterIntelligence:
            guard let pick = ch.cardID, s.combatDiscard.contains(where: { $0.id == pick }) else { throw RuleError.invalidTarget }
        case .physician:
            guard let t = target, cost <= t.missing else { throw RuleError.invalidTarget }
        default:
            break
        }

        spendCombatCard(card, side: side, cost: cost, &s, &e)
        markOwnPlay(card, &s)

        switch card.effect {
        case .advanceOverTheTop, .boxBarrage, .gasAttack, .machineGunBarrage, .mortarBarrage, .reposition:
            s.effects.insert(card.effect)

        case .messengerPigeons:
            let named = s.orderPlan.card?.sectors ?? []
            for sec in Sector.allCases where !named.contains(sec) {
                s.orderPlan.allowances.append(OrderAllowance(label: "1 in \(sec.displayName) (pigeons)", sectors: [sec], count: 1,
                                                             battlefieldOnly: true, fromCard: false))
            }
            s.orderPlan.summary = s.orderPlan.allowances.map(\.label).joined(separator: " + ")

        case .tactician:
            let sec = ch.sector ?? .centre
            for i in s.orderPlan.allowances.indices where s.orderPlan.allowances[i].fromCard {
                s.orderPlan.allowances[i].sectors = [sec]
                let n = s.orderPlan.allowances[i].count
                s.orderPlan.allowances[i].label = n >= 99 ? "All in \(sec.displayName)" : "\(n) in \(sec.displayName)"
            }
            s.orderPlan.card?.sectors = [sec]
            if var lp = s.lastPlays[side] {
                lp.card.sectors = [sec]
                s.lastPlays[side] = lp
            }
            s.orderPlan.summary = s.orderPlan.allowances.map(\.label).joined(separator: " + ")

        case .espionage:
            let theirs = s.combatHand(side.opponent)
            var idx = Array(theirs.indices)
            s.rng.shuffle(&idx)
            let sample = idx.prefix(3).map { theirs[$0].id }
            if sample.count > 1 { s.pendingChoice = PendingChoice(kind: .espionage, side: side, cards: sample) }

        case .counterIntelligence:
            if let pick = ch.cardID, let i = s.combatDiscard.firstIndex(where: { $0.id == pick }) {
                let c = s.combatDiscard.remove(at: i)
                s.combatHands[side, default: []].append(c)
                s.bonusCombatCardID = c.id
                e.append(.combatCardRecovered(side: side, card: c.name))
            }

        case .mataHari:
            let theirs = s.hand(side.opponent)
            var idx = Array(theirs.indices)
            s.rng.shuffle(&idx)
            let sample = idx.prefix(3).map { theirs[$0].id }
            if sample.count > 1 { s.pendingChoice = PendingChoice(kind: .mataHari, side: side, cards: sample) }

        case .physician:
            if let t = target, let i = s.units.firstIndex(where: { $0.id == t.id }) {
                order(t.id, &s, &e)
                s.units[i].strength += cost
                e.append(.unitRecovered(id: t.id, figures: cost))
            }

        case .shortSupply:
            if let t = target {
                let hexes = shortSupplyHexes(for: t, in: s)
                if hexes.count == 1 {
                    relocateForShortSupply(t.id, to: hexes[0], &s, &e)
                } else {
                    s.pendingChoice = PendingChoice(kind: .shortSupply, side: t.side, unitID: t.id, hexes: hexes)
                }
            }

        case .stretcherBearer:
            if let t = target {
                s.units.removeAll { $0.id == t.id }
                e.append(.unitRemoved(id: t.id))
            }

        case .threeOnAMatch:
            if let t = target {
                let roll = s.rng.rollDie()
                e.append(.combatCardRolled(card: card.name, target: t.id, faces: [roll]))
                let face = DieFace(roll: roll)
                if face == .soldier || face == .burst { inflict(t.id, 1, by: side, &s, &e) }
            }

        case .strafingRun:
            // An aircraft rakes one unit: ranged fire from above, so cover counts but sight does not.
            if let t = target {
                var rolls: [Int] = []
                for _ in 0..<CombatLibrary.strafingDice { rolls.append(s.rng.rollDie()) }
                e.append(.combatCardRolled(card: card.name, target: t.id, faces: rolls))
                let faces = rolls.map(DieFace.init(roll:))
                let ground = s.map.rules(at: t.position)
                let ignoreFlags = s.holdAtAllCosts == t.side ? 99 : ground.ignoreFlagsRanged
                let o = Dice.score(faces, close: false, ignoreSoldiers: ground.ignoreSoldiersRanged, ignoreFlags: ignoreFlags)
                if o.hq > 0 && !s.orderPlan.noHQFromRolls {
                    let got = gainHQ(side, o.hq, &s)
                    if got > 0 { e.append(.hqGained(side: side, amount: got)) }
                }
                let destroyed = o.hits > 0 && inflict(t.id, o.hits, by: side, &s, &e)
                if !destroyed { applyRetreats(t.id, flags: o.flags, by: side, &s, &e) }
            }

        case .trenchRaid:
            if let t = target {
                order(t.id, &s, &e)
                s.trenchRaid = TrenchRaid(unitID: t.id, origin: t.position)
            }

        case .wireCutters:
            for u in wireCutterUnits(in: s) { removeWire(at: u.position, &s, &e) }

        default:
            break
        }
    }

    // MARK: Choices

    static func chooseCard(_ id: String, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard let pc = s.pendingChoice, pc.kind == .espionage || pc.kind == .mataHari, pc.cards.contains(id)
        else { throw RuleError.invalidTarget }
        let victim = pc.side.opponent
        let gone = Set(pc.cards.filter { $0 != id })
        if pc.kind == .espionage {
            let lost = s.combatHand(victim).filter { gone.contains($0.id) }
            s.combatHands[victim] = s.combatHand(victim).filter { !gone.contains($0.id) }
            s.combatDiscard.append(contentsOf: lost)
            e.append(.cardsDiscarded(side: victim, count: lost.count, command: false))
        } else {
            let lost = s.hand(victim).filter { gone.contains($0.id) }
            s.hands[victim] = s.hand(victim).filter { !gone.contains($0.id) }
            s.commandDiscard.append(contentsOf: lost)
            e.append(.cardsDiscarded(side: victim, count: lost.count, command: true))
        }
        s.pendingChoice = nil
    }

    static func chooseHex(_ h: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard let pc = s.pendingChoice, pc.kind == .shortSupply, pc.hexes.contains(h), let uid = pc.unitID,
              s.unit(uid) != nil, s.unit(at: h) == nil else { throw RuleError.invalidTarget }
        s.pendingChoice = nil
        relocateForShortSupply(uid, to: h, &s, &e)
    }

    static func relocateForShortSupply(_ uid: Int, to h: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard let i = s.units.firstIndex(where: { $0.id == uid }) else { return }
        let from = s.units[i].position
        s.units[i].position = h
        if s.units[i].side == s.activeSide { s.noBattle.insert(uid) }
        e.append(.unitRelocated(id: uid, from: from, to: h))
    }

    // MARK: End-of-turn economy

    /// End-of-turn combat-card economy: draw a card or take HQ (Improved Logistics: 4), and
    /// optionally turn in one card for 1 HQ if no combat card was played this turn.
    static func endTurnEconomy(_ c: EndTurnChoice, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        let side = s.activeSide
        guard nothingPending(s) else { throw RuleError.reactionPending }
        if let turnIn = c.turnInCardID {
            guard !s.combatPlayedOnOwnTurn, c.logisticsCardID == nil else { throw RuleError.combatCardAlreadyPlayed }
            let card = try combatCardInHand(turnIn, side: side, in: s)
            s.combatHands[side] = s.combatHand(side).filter { $0.id != card.id }
            s.combatDiscard.append(card)
            _ = gainHQ(side, 1, &s)
            e.append(.cardTurnedIn(side: side))
        }
        if c.takeHQ {
            var amount = 2
            if let lid = c.logisticsCardID {
                let card = try combatCardInHand(lid, side: side, in: s)
                guard card.effect == .improvedLogistics else { throw RuleError.wrongTiming }
                guard ownSlotOpen(card, in: s) else { throw RuleError.combatCardAlreadyPlayed }
                spendCombatCard(card, side: side, &s, &e)
                markOwnPlay(card, &s)
                amount = 4
            }
            let got = gainHQ(side, amount, &s)
            e.append(.hqTaken(side: side, amount: got))
        } else {
            guard s.combatHand(side).count < s.rules.combatHandLimit else { throw RuleError.handFull }
            if drawCombatCard(for: side, &s) { e.append(.combatCardDrawn(side: side)) }
        }
    }

    /// Draw one combat card (reshuffling the discard pile if the deck is empty). Returns false if none left.
    @discardableResult
    static func drawCombatCard(for side: Side, _ s: inout GameState) -> Bool {
        if s.combatDeck.isEmpty {
            s.combatDeck = s.combatDiscard
            s.combatDiscard = []
            s.rng.shuffle(&s.combatDeck)
        }
        guard !s.combatDeck.isEmpty, s.combatHand(side).count < s.rules.combatHandLimit else { return false }
        s.combatHands[side, default: []].append(s.combatDeck.removeFirst())
        return true
    }
}
