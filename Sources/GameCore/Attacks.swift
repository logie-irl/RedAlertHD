import Foundation

/// An attack that has been declared and is waiting on a reaction window before it rolls or resolves.
public struct AttackInProgress: Codable, Sendable, Equatable {
    public var attackerID: Int
    public var targetID: Int
    public var close: Bool
    public var modifiers: AttackModifiers
    public var attackerStart: HexCoord
    public var defenderStart: HexCoord
    public var isFury: Bool
    public var rolls: [Int]? = nil
    public var preview: AttackPreview? = nil
    public var cancelSoldierHits = false       // Body Armour
    /// Machine Gun Cross Fire: the other guns firing with `attackerID` (optional so older saves still load).
    public var partnerIDs: [Int]? = nil

    /// Every unit taking part in the attack, the lead first.
    public var attackerIDs: [Int] { [attackerID] + (partnerIDs ?? []) }
}

/// Attacks and reaction windows.
///
/// An attack runs in three steps, each of which can pause for the defender:
///   declare → [Surprise Ambush / Strike First] → roll → [Body Armour] → resolve → [Butt & Bayonet / Return Fire]
/// Counter-attacks made by reaction cards resolve at once and open no further windows.
extension GameEngine {

    // MARK: Attacks

    static func performAttack(_ uid: Int, _ tid: Int, card: CombatCard?, _ s: inout GameState, _ events: inout [GameEvent]) throws {
        let u = try actingUnit(uid, in: s)
        guard nothingPending(s) else { throw RuleError.reactionPending }
        guard !s.noBattle.contains(uid), s.orderPlan.mode != .rushAndRotation else { throw RuleError.cannotBattle }
        let isFury = s.battleFury.contains(uid)
        let tankBonus = hasTankBonus(uid, in: s)
        let again = barrageSecondAttack(u, in: s) || tankBonus
        guard isFury || again || !s.attacked.contains(uid) else { throw RuleError.alreadyAttacked }
        guard isFury || again || (s.moved[uid] ?? 0) <= moveAndFireLimit(u, in: s) else { throw RuleError.movedTooFar }
        guard let t = s.unit(tid), t.side != u.side else { throw RuleError.illegalTarget }
        let raid = s.trenchRaid?.unitID == uid
        let range = u.position.distance(to: t.position)
        guard range >= 1, range <= u.reach, !(isFury || raid) || range == 1 else { throw RuleError.illegalTarget }
        if again && !isFury && u.kind == .mortar && range == 1 { throw RuleError.illegalTarget }
        // A male tank's bonus combat must be a close combat.
        if tankBonus && range > 1 && u.tank?.model.spec.female != true { throw RuleError.illegalTarget }
        if range > 1 && !adjacentEnemies(of: u, in: s).isEmpty { throw RuleError.mustCloseCombat }
        var mods = AttackModifiers.forCard(card?.effect)
        // An Officer's second close combat is an ordinary one; only the Battle Fury card adds a die.
        let officerLed = isFury && (s.officerFury?.contains(uid) ?? false)
        if isFury && !officerLed { mods.extraCloseDice += 1; mods.notes.append("Battle Fury: +1 die.") }
        if officerLed { mods.notes.append("Officer: a second close combat.") }
        guard preview(attacker: u, target: t, in: s, modifiers: mods) != nil else { throw RuleError.noLineOfSight }
        order(uid, &s, &events)
        s.attacked.insert(uid)
        s.attackCount[uid, default: 0] += 1
        if u.kind == .tank && s.scenarioRules.concealedTanks == u.side { s.tanksRevealed = true }
        if tankBonus { useTankBonus(uid, &s) }
        if isFury {
            s.battleFury.remove(uid)
            s.furyAttacks[uid, default: 0] += 1
        }
        s.attackInProgress = AttackInProgress(attackerID: uid, targetID: tid, close: range == 1, modifiers: mods,
                                              attackerStart: u.position, defenderStart: t.position, isFury: isFury)
        // Surprise Ambush / Strike First: after the close combat is declared, before the roll.
        if range == 1, offerReaction(.closeCombatDeclared, attacker: u, defender: t, &s, &events) { return }
        rollAttack(&s, &events)
    }

    // MARK: Machine Gun Cross Fire

    /// Why this gun cannot add its fire to a cross fire on `t` right now (nil = it can).
    static func crossFireBlocker(_ u: BattleUnit, at t: BattleUnit, in s: GameState) -> RuleError? {
        guard u.canCrossFire, t.side != u.side else { return .illegalTarget }
        guard canAct(u, in: s) else { return .cannotOrder }
        guard !s.noBattle.contains(u.id), s.orderPlan.mode != .rushAndRotation else { return .cannotBattle }
        guard s.trenchRaid?.unitID != u.id, !s.battleFury.contains(u.id) else { return .illegalTarget }
        let again = barrageSecondAttack(u, in: s)
        guard again || !s.attacked.contains(u.id) else { return .alreadyAttacked }
        guard again || (s.moved[u.id] ?? 0) <= moveAndFireLimit(u, in: s) else { return .movedTooFar }
        let range = u.position.distance(to: t.position)
        guard range >= 2, range <= u.reach else { return .illegalTarget }
        guard adjacentEnemies(of: u, in: s).isEmpty else { return .mustCloseCombat }
        guard preview(attacker: u, target: t, in: s) != nil else { return .noLineOfSight }
        return nil
    }

    /// True if this unit could join a cross fire on that target now.
    public static func canCrossFire(_ u: BattleUnit, at t: BattleUnit, in s: GameState) -> Bool {
        nothingPending(s) && s.pendingAdvance == nil && crossFireBlocker(u, at: t, in: s) == nil
    }

    /// Other machine guns of the same side that could still fire this turn, and so might join `unitID` in a cross fire.
    public static func crossFireCandidates(for unitID: Int, in s: GameState) -> [BattleUnit] {
        guard let lead = s.unit(unitID), lead.canCrossFire, mayBattle(lead, in: s),
              adjacentEnemies(of: lead, in: s).isEmpty else { return [] }
        return s.units.filter {
            $0.id != lead.id && $0.side == lead.side && $0.canCrossFire && mayBattle($0, in: s)
                && adjacentEnemies(of: $0, in: s).isEmpty && !s.battleFury.contains($0.id)
        }
    }

    /// Enemy units that every one of these guns can fire on, with the combined roll for each.
    public static func crossFireOptions(attackers ids: [Int], in s: GameState) -> [AttackPreview] {
        guard ids.count >= 2 else { return [] }
        return s.units.compactMap { crossFirePreview(attackers: ids, target: $0.id, in: s) }
    }

    /// The single roll made when these guns fire together: each gun works out its own dice, the dice
    /// are added, and the target's protection (ignored Soldiers and Flags) applies once to the whole roll.
    public static func crossFirePreview(attackers ids: [Int], target tid: Int, in s: GameState) -> AttackPreview? {
        guard let t = s.unit(tid), nothingPending(s), s.pendingAdvance == nil else { return nil }
        // Ordering one gun can use up the order another needed, so order them in turn on a copy.
        var trial = s
        var ignored: [GameEvent] = []
        for id in ids {
            guard let u = trial.unit(id), crossFireBlocker(u, at: t, in: trial) == nil else { return nil }
            order(id, &trial, &ignored)
        }
        return combinedFire(attackers: ids, target: t, in: s)
    }

    /// The combined roll itself, without asking whether the guns may still declare it (used once
    /// the cross fire has been declared and the guns are already marked as having battled).
    static func combinedFire(attackers ids: [Int], target t: BattleUnit, in s: GameState) -> AttackPreview? {
        guard ids.count >= 2, Set(ids).count == ids.count else { return nil }
        var parts: [AttackPreview] = []
        for id in ids {
            guard let u = s.unit(id), u.canCrossFire, u.position.distance(to: t.position) >= 2,
                  let p = preview(attacker: u, target: t, in: s) else { return nil }
            parts.append(p)
        }
        let lead = parts[0]
        let dice = parts.reduce(0) { $0 + $1.dice }
        let (eh, rc, ec) = Dice.odds(dice: dice, close: false, ignoreSoldiers: lead.ignoreSoldiers,
                                     ignoreFlags: lead.ignoreFlags, strength: t.strength)
        let split = parts.map { String($0.dice) }.joined(separator: " + ")
        var notes = ["Cross fire: \(parts.count) machine guns, \(split) dice, rolled together."]
        for n in parts.flatMap(\.cardNotes) where !notes.contains(n) { notes.append(n) }
        if lead.ignoreSoldiers > 0 || (lead.ignoreFlags > 0 && lead.ignoreFlags < 99) {
            notes.append("The target's cover counts once against the whole roll.")
        }
        return AttackPreview(attackerID: lead.attackerID, targetID: t.id, target: t.position, range: lead.range,
                             isClose: false, baseDice: parts.reduce(0) { $0 + $1.baseDice },
                             attackerPenalty: parts.reduce(0) { $0 + $1.attackerPenalty }, dice: dice,
                             ignoreSoldiers: lead.ignoreSoldiers, ignoreFlags: lead.ignoreFlags, targetStrength: t.strength,
                             expectedHits: eh, retreatChance: rc, eliminationChance: ec, cardNotes: notes)
    }

    /// Declare a cross fire. Every gun must be able to make this ranged attack on its own; each one
    /// has then battled (a barraging gun has used one of its two attacks).
    static func performCrossFire(_ ids: [Int], _ tid: Int, _ s: inout GameState, _ events: inout [GameEvent]) throws {
        guard s.phase == .act else { throw RuleError.mustPlayCard }
        guard nothingPending(s), s.pendingAdvance == nil else { throw RuleError.reactionPending }
        guard ids.count >= 2, Set(ids).count == ids.count, let target = s.unit(tid) else { throw RuleError.illegalTarget }
        // Work on a copy: ordering the first gun can use up the order the second one needed.
        var t = s
        var ev = events
        var dice: [Int] = []
        for id in ids {
            guard let u = t.unit(id), u.side == t.activeSide else { throw RuleError.notYourUnit }
            if let why = crossFireBlocker(u, at: target, in: t) { throw why }
            guard let p = preview(attacker: u, target: target, in: t) else { throw RuleError.noLineOfSight }
            dice.append(p.dice)
            order(id, &t, &ev)
            t.attacked.insert(id)
            t.attackCount[id, default: 0] += 1
        }
        guard let lead = t.unit(ids[0]) else { throw RuleError.illegalTarget }
        ev.append(.crossFire(attackers: ids, target: tid, dice: dice))
        var atk = AttackInProgress(attackerID: lead.id, targetID: tid, close: false, modifiers: AttackModifiers(),
                                   attackerStart: lead.position, defenderStart: target.position, isFury: false)
        atk.partnerIDs = Array(ids.dropFirst())
        t.attackInProgress = atk
        s = t
        events = ev
        rollAttack(&s, &events)
    }

    /// Roll the declared attack (unless the attacker was wiped out or forced back meanwhile).
    static func rollAttack(_ s: inout GameState, _ e: inout [GameEvent]) {
        guard var atk = s.attackInProgress else { return }
        guard s.winner == nil, let a = s.unit(atk.attackerID), a.position == atk.attackerStart,
              let t = s.unit(atk.targetID),
              let p = atk.partnerIDs == nil ? preview(attacker: a, target: t, in: s, modifiers: atk.modifiers)
                                            : combinedFire(attackers: atk.attackerIDs, target: t, in: s) else {
            s.attackInProgress = nil
            if s.winner == nil { e.append(.attackCancelled(id: atk.attackerID)) }
            return
        }
        var rolls: [Int] = []
        for _ in 0..<p.dice { rolls.append(s.rng.rollDie()) }
        e.append(.diceRolled(attacker: a.id, target: t.id, faces: rolls))
        atk.rolls = rolls
        atk.preview = p
        s.attackInProgress = atk
        // Body Armour: after a ranged roll that scores Soldier hits, before the results.
        let soldierHits = max(0, rolls.filter { DieFace(roll: $0) == .soldier }.count - p.ignoreSoldiers)
        if !p.isClose, soldierHits > 0, t.kind.isSoldierUnit,
           offerReaction(.rangedRolled, attacker: a, defender: t, &s, &e) { return }
        finishAttack(&s, &e)
    }

    /// Apply the rolled attack, then offer Gaining Ground and the after-combat reactions.
    static func finishAttack(_ s: inout GameState, _ e: inout [GameEvent]) {
        guard let atk = s.attackInProgress, let rolls = atk.rolls, let p = atk.preview else {
            s.attackInProgress = nil
            return
        }
        s.attackInProgress = nil
        let uid = atk.attackerID
        let side = s.unit(uid)?.side ?? s.activeSide
        let faces = rolls.map(DieFace.init(roll:))
        var o = Dice.score(faces, close: p.deadlyHits, ignoreSoldiers: p.ignoreSoldiers, ignoreFlags: p.ignoreFlags)
        if atk.cancelSoldierHits {
            o.hits -= max(0, faces.filter { $0 == .soldier }.count - p.ignoreSoldiers)
            e.append(.soldierHitsCancelled(id: atk.targetID))
        }
        applyOutcome(o, faces: faces, p, attackerKind: s.unit(uid)?.kind, side: side, &s, &e)
        guard s.winner == nil else { return }
        // Gaining Ground: after a close combat that empties the defender's hex, the attacker may advance.
        let raid = s.trenchRaid?.unitID == uid
        // A tank must take the ground it has cleared (and may then bog, or earn a bonus combat).
        if p.isClose, let a = s.unit(uid), a.kind == .tank, s.unit(at: p.target) == nil {
            tankTakesGround(uid, to: p.target, &s, &e)
            guard s.winner == nil else { return }
        }
        if p.isClose, let a = s.unit(uid), a.kind.def.canGainGround, s.unit(at: p.target) == nil,
           raid || !((s.moved[uid] ?? 0) > 0 && s.map.rules(at: a.position).stopsMovement) {
            let officerLed = s.officerFury?.contains(uid) ?? false
            // Battle Fury card: up to two bonus combats. An Officer: one more close combat, once a turn.
            var continues = atk.isFury && !officerLed && (s.furyAttacks[uid] ?? 0) < 2
            let officer = a.specialist == .officer && !atk.isFury && (s.furyAttacks[uid] ?? 0) == 0 && !raid
            if officer { continues = true }
            var offer = PendingAdvance(unitID: uid, to: p.target, battleFury: !atk.isFury, furyContinues: continues)
            if officer { offer.officer = true }
            s.pendingAdvance = offer
            e.append(.advanceOffered(id: uid, to: p.target))
        }
        // Butt & Bayonet / Return Fire: the defender held its ground.
        // After a cross fire the rulebook does not say which gun Return Fire answers; the game takes
        // the first of the firing guns that the defender can legally hit (the lead gun when it can).
        var answered = s.unit(uid)
        if atk.partnerIDs != nil, let d = s.unit(atk.targetID) {
            answered = atk.attackerIDs.compactMap { s.unit($0) }.first { preview(attacker: d, target: $0, in: s) != nil } ?? answered
        }
        if let d = s.unit(atk.targetID), d.position == atk.defenderStart, let a = answered {
            offerReaction(p.isClose ? .closeCombatResolved : .rangedResolved, attacker: a, defender: d, &s, &e)
        }
    }

    static func applyOutcome(_ o: Dice.Outcome, faces: [DieFace], _ p: AttackPreview, attackerKind: UnitKind?, side: Side,
                             _ s: inout GameState, _ e: inout [GameEvent]) {
        // A mortar Burst also blows away wire in the target hex.
        if attackerKind == .mortar, s.map.wire.contains(p.target), faces.contains(.burst) {
            s.map.wire.remove(p.target)
            e.append(.wireRemoved(hex: p.target))
        }
        if o.hq > 0 && !(side == s.activeSide && s.orderPlan.noHQFromRolls) {
            let got = gainHQ(side, o.hq, &s)
            if got > 0 { e.append(.hqGained(side: side, amount: got)) }
        }
        if s.unit(p.targetID)?.kind == .tank {
            resolveAgainstTank(p.targetID, faces: faces, deadlyHits: p.deadlyHits, ignoreFlags: p.ignoreFlags,
                               attacker: s.unit(p.attackerID), artillery: false, by: side, &s, &e)
            return
        }
        let stood = s.unit(p.targetID)?.position
        if o.hits > 0, inflict(p.targetID, o.hits, by: side, &s, &e) { return }
        applyRetreats(p.targetID, flags: o.flags, by: side, &s, &e)
        // Spotter: a mortar that hits at range and leaves its target where it stood has found the range.
        if o.hits > 0, !p.isClose, let a = s.unit(p.attackerID), a.kind == .mortar, a.specialist == .spotter,
           let t = s.unit(p.targetID), t.position == stood, !s.isRanged(t) {
            var marks = s.rangeMarks ?? [:]
            marks[t.id] = t.position
            s.rangeMarks = marks
            e.append(.rangeMarked(id: t.id))
        }
    }

    /// Roll and resolve an attack at once (counter-attacks from reaction cards).
    static func resolveAttack(_ p: AttackPreview, side: Side, _ s: inout GameState, _ e: inout [GameEvent]) {
        var rolls: [Int] = []
        for _ in 0..<p.dice { rolls.append(s.rng.rollDie()) }
        e.append(.diceRolled(attacker: p.attackerID, target: p.targetID, faces: rolls))
        let faces = rolls.map(DieFace.init(roll:))
        let o = Dice.score(faces, close: p.deadlyHits, ignoreSoldiers: p.ignoreSoldiers, ignoreFlags: p.ignoreFlags)
        applyOutcome(o, faces: faces, p, attackerKind: s.unit(p.attackerID)?.kind, side: side, &s, &e)
    }

    static func counter(_ d: BattleUnit, _ a: BattleUnit, _ m: AttackModifiers, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard s.winner == nil, let p = preview(attacker: d, target: a, in: s, modifiers: m) else { return }
        resolveAttack(p, side: d.side, &s, &e)
    }

    // MARK: Reaction windows

    /// Cards the reacting side could play in this window right now.
    public static func reactionOptions(_ w: PendingReaction.Window, side: Side, attacker: BattleUnit?, defender: BattleUnit?,
                                       in s: GameState) -> [String] {
        var out: [String] = []
        let hq = s.hqCount(side)
        func combat(_ effect: CombatEffect, _ ok: Bool) {
            guard ok, !s.combatPlayedOnEnemyTurn,
                  let c = s.combatHand(side).first(where: { $0.effect == effect && $0.hqCost <= hq }) else { return }
            out.append(c.id)
        }
        switch w {
        case .commandPlayed:
            combat(.holdAtAllCosts, true)
            let c = s.orderPlan.card
            combat(.lostMessenger, c?.family == .probe || c?.family == .attack || c?.effect == .infantryAssault)
        case .closeCombatDeclared:
            guard let a = attacker, let d = defender else { break }
            let canStrike = preview(attacker: d, target: a, in: s) != nil
            combat(.surpriseAmbush, canStrike && d.kind.isSoldierUnit)
            if canStrike, let sf = s.hand(side).first(where: { $0.effect == .strikeFirst }) { out.append(sf.id) }
        case .unitMoved:
            combat(.trenchFoot, attacker?.kind.isSoldierUnit ?? false)
        case .rangedRolled:
            combat(.bodyArmour, defender?.kind.isSoldierUnit ?? false)
        case .closeCombatResolved:
            guard let a = attacker, let d = defender else { break }
            combat(.buttAndBayonet, d.position.distance(to: a.position) == 1 && preview(attacker: d, target: a, in: s) != nil)
        case .rangedResolved:
            guard let a = attacker, let d = defender else { break }
            combat(.returnFire, adjacentEnemies(of: d, in: s).isEmpty && preview(attacker: d, target: a, in: s) != nil)
        case .artilleryDeclared:
            combat(.shellShortage, true)
        }
        return out
    }

    /// Open a reaction window for the non-active side if it holds a card that fits. Returns true if
    /// play now waits for their answer.
    @discardableResult
    static func offerReaction(_ w: PendingReaction.Window, attacker: BattleUnit?, defender: BattleUnit?,
                              fromHex: HexCoord? = nil, deferred: Command? = nil,
                              _ s: inout GameState, _ e: inout [GameEvent]) -> Bool {
        guard s.winner == nil else { return false }
        let side = s.activeSide.opponent
        let options = reactionOptions(w, side: side, attacker: attacker, defender: defender, in: s)
        guard !options.isEmpty else { return false }
        s.pendingReaction = PendingReaction(window: w, side: side, attackerID: attacker?.id, defenderID: defender?.id,
                                            options: options, deferred: deferred, fromHex: fromHex)
        e.append(.reactionOffered(side: side, defender: defender?.id ?? attacker?.id ?? 0))
        return true
    }

    static func react(_ cardID: String, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard let r = s.pendingReaction, r.options.contains(cardID) else { throw RuleError.noReaction }
        let side = r.side
        var effect: CombatEffect? = nil
        if let cmd = s.hand(side).first(where: { $0.id == cardID }) {
            // Strike First is a Command card: it goes to the discard pile; its owner draws first at turn end.
            s.hands[side] = s.hand(side).filter { $0.id != cardID }
            s.commandDiscard.append(cmd)
            s.strikeFirstSide = side
            e.append(.commandCardReaction(side: side, card: cmd.name))
        } else {
            let card = try combatCardInHand(cardID, side: side, in: s)
            guard !s.combatPlayedOnEnemyTurn else { throw RuleError.combatCardAlreadyPlayed }
            guard s.hqCount(side) >= card.hqCost else { throw RuleError.notEnoughHQ }
            spendCombatCard(card, side: side, &s, &e)
            s.combatPlayedOnEnemyTurn = true
            effect = card.effect
        }
        s.pendingReaction = nil

        switch r.window {
        case .commandPlayed:
            var deferred = r.deferred
            if effect == .holdAtAllCosts {
                s.holdAtAllCosts = side
                e.append(.flagsIgnoredForTurn(side: side))
            }
            if effect == .lostMessenger {
                reduceOrdersToOne(&s)
                e.append(.ordersReduced(side: s.activeSide))
                // A Combat card committed with the Command card goes back to its owner's hand. It was
                // never paid for, so the refund is automatic; the play itself is used up.
                if let d = deferred, let cid = withCommandCardID(d),
                   let back = s.combatHand(s.activeSide).first(where: { $0.id == cid }) {
                    s.combatPlayedOnOwnTurn = true
                    e.append(.combatCardRefunded(side: s.activeSide, card: back.name))
                    deferred = nil
                }
            }
            if let d = deferred { replay(d, &s, &e) }

        case .closeCombatDeclared:
            if let d = s.unit(r.defenderID ?? -1), let a = s.unit(r.attackerID ?? -1) {
                let m = effect == .surpriseAmbush
                    ? AttackModifiers(extraDice: 1, notes: ["Surprise Ambush: battles first with +1 die."])
                    : AttackModifiers(notes: ["Strike First: battles first."])
                counter(d, a, m, &s, &e)
            }
            rollAttack(&s, &e)

        case .unitMoved:
            if let id = r.attackerID, let from = r.fromHex, let i = s.units.firstIndex(where: { $0.id == id }) {
                let at = s.units[i].position
                if s.unit(at: from) == nil { s.units[i].position = from }
                s.moved[id] = 99            // no further movement
                s.noBattle.insert(id)       // and no battle this turn
                e.append(.unitReturned(id: id, from: at, to: s.units[i].position))
            }

        case .rangedRolled:
            s.attackInProgress?.cancelSoldierHits = true
            finishAttack(&s, &e)

        case .closeCombatResolved, .rangedResolved:
            if let d = s.unit(r.defenderID ?? -1), let a = s.unit(r.attackerID ?? -1) {
                let m = r.window == .closeCombatResolved
                    ? AttackModifiers(extraDice: 1, notes: ["Butt & Bayonet: battle back with +1 die."])
                    : AttackModifiers(extraDice: 2, notes: ["Return Fire: +2 dice."])
                counter(d, a, m, &s, &e)
            }

        case .artilleryDeclared:
            s.shellShortage = true
            resumeArtillery(&s, &e)
        }
    }

    static func declineReaction(_ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard let r = s.pendingReaction else { throw RuleError.noReaction }
        s.pendingReaction = nil
        switch r.window {
        case .commandPlayed: if let d = r.deferred { replay(d, &s, &e) }
        case .closeCombatDeclared: rollAttack(&s, &e)
        case .unitMoved: if let id = r.attackerID { afterMove(id, &s, &e) }
        case .rangedRolled: finishAttack(&s, &e)
        case .closeCombatResolved, .rangedResolved: break
        case .artilleryDeclared: resumeArtillery(&s, &e)
        }
    }

    /// Carry out a command that was waiting on a reaction window. If the reaction made it illegal
    /// (Lost Messenger leaves no order for it), it simply does not happen.
    static func replay(_ c: Command, _ s: inout GameState, _ e: inout [GameEvent]) {
        var t = s
        var ev = e
        do {
            try dispatch(c, &t, &ev)
            s = t
            e = ev
        } catch {
            s.log.append("The planned action can no longer be carried out.")
        }
    }

    static func withCommandCardID(_ c: Command) -> String? {
        switch c {
        case .playCombatCard(let id, _): return id
        case .playCombatCardWith(let id, _): return id
        default: return nil
        }
    }

    /// Lost Messenger: only 1 battlefield unit may be ordered, and no reserve artillery.
    static func reduceOrdersToOne(_ s: inout GameState) {
        var plan = s.orderPlan
        var kept = plan.allowances.filter { $0.fromCard && !$0.artilleryOnly }
        if kept.count > 1 { kept = [kept[0]] }
        plan.allowances = kept.map { a in
            var b = a
            b.count = 1
            b.battlefieldOnly = true
            b.label = "1 battlefield unit" + (a.sectors.map { " in " + $0.map(\.displayName).joined(separator: " & ") } ?? "")
            return b
        }
        plan.artilleryAttacks = 0
        plan.summary = plan.allowances.map(\.label).joined(separator: " + ")
        s.orderPlan = plan
    }

    // MARK: Combat card bookkeeping

    static func combatCardInHand(_ id: String, side: Side, in s: GameState) throws -> CombatCard {
        guard let c = s.combatHand(side).first(where: { $0.id == id }) else { throw RuleError.notInHand }
        return c
    }

    /// The active side's one combat card for the turn is still free (or this is the card Counter
    /// Intelligence allows them to play as well).
    public static func ownSlotOpen(_ card: CombatCard, in s: GameState) -> Bool {
        !s.combatPlayedOnOwnTurn || card.id == s.bonusCombatCardID
    }

    static func markOwnPlay(_ card: CombatCard, _ s: inout GameState) {
        if card.id == s.bonusCombatCardID {
            s.bonusCombatCardID = nil
        } else {
            s.combatPlayedOnOwnTurn = true
        }
    }

    /// Pay a card's HQ and move it from hand to the shared discard pile.
    static func spendCombatCard(_ card: CombatCard, side: Side, cost: Int? = nil, _ s: inout GameState, _ e: inout [GameEvent]) {
        s.hq[side, default: 0] -= cost ?? card.hqCost
        s.combatHands[side] = s.combatHand(side).filter { $0.id != card.id }
        s.combatDiscard.append(card)
        e.append(.combatCardPlayed(side: side, card: card.name))
    }
}
