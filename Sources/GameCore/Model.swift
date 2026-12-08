import Foundation

// MARK: - Randomness (SplitMix64, fully deterministic and serialisable)

public struct SeededRNG: Codable, Sendable {
    public var state: UInt64
    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 1...6
    public mutating func rollDie() -> Int { Int(next() % 6) + 1 }

    public mutating func shuffle<T>(_ a: inout [T]) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            a.swapAt(i, j)
        }
    }
}

// MARK: - Battle dice

/// One six-sided battle die: two Soldier faces, and one each of Burst, HQ, Flag and Deadly.
public enum DieFace: String, Codable, CaseIterable, Sendable {
    case soldier, burst, hq, flag, deadly

    /// Map a d6 roll (1...6) to a face.
    public init(roll: Int) {
        switch roll {
        case 1, 2: self = .soldier
        case 3: self = .burst
        case 4: self = .hq
        case 5: self = .flag
        default: self = .deadly
        }
    }

    public var symbol: String {
        switch self {
        case .soldier: return "Soldier"
        case .burst: return "Burst"
        case .hq: return "HQ"
        case .flag: return "Flag"
        case .deadly: return "Deadly"
        }
    }
}

// MARK: - Sides and units

public enum Side: String, Codable, CaseIterable, Sendable {
    case british, german
    public var opponent: Side { self == .british ? .german : .british }
    public var displayName: String { self == .british ? "British Army" : "Imperial German Army" }
    /// Armies face each other across the long edges: Germans at the top (row 0), British at the bottom.
    public var baselineAtTop: Bool { self == .german }
    /// Row step towards this side's own baseline (retreat direction).
    public var retreatRowStep: Int { baselineAtTop ? -1 : 1 }
}

public enum UnitKind: String, Codable, CaseIterable, Sendable {
    case infantry, machineGun, mortar
    case tank                      // Tanks Expansion; the model and its state are in `BattleUnit.tank`
    case fieldArtillery            // Tanks Expansion: a gun and four crew on the battlefield

    /// Infantry, machine-gun and mortar teams are all "soldier units"; a tank is not.
    public var isSoldierUnit: Bool { self != .tank }

    /// Machine Gun Cross Fire: only machine gun units may combine their fire on one target.
    public var canCrossFire: Bool { self == .machineGun }
}

public struct UnitTypeDef: Sendable {
    public let name: String
    public let maxStrength: Int
    public let moveAllowance: Int
    public let moveAndFire: Int      // max hexes moved and still allowed to battle (0 = any move forbids battle)
    public let range: Int
    public let diceByRange: [Int]    // index 0 = range 1 (close combat)
    public let needsLOS: Bool
    public let canGainGround: Bool   // may advance after a successful close combat (and Battle Fury)
}

public extension UnitKind {
    /// Values from the base-game rulebook (see RULES_IMPLEMENTATION.md).
    var def: UnitTypeDef {
        switch self {
        case .infantry:
            return UnitTypeDef(name: "Infantry", maxStrength: 4, moveAllowance: 2, moveAndFire: 1,
                               range: 4, diceByRange: [3, 2, 1, 1], needsLOS: true, canGainGround: true)
        case .machineGun:
            // ⚠ strength 4 (weapon + 3 crew) assumed from the figure count.
            return UnitTypeDef(name: "Machine Gun", maxStrength: 4, moveAllowance: 1, moveAndFire: 0,
                               range: 5, diceByRange: [3, 3, 3, 1, 1], needsLOS: true, canGainGround: false)
        case .mortar:
            return UnitTypeDef(name: "Mortar", maxStrength: 4, moveAllowance: 1, moveAndFire: 0,
                               range: 6, diceByRange: [3, 2, 2, 2, 1, 1], needsLOS: false, canGainGround: false)
        case .fieldArtillery:
            // Tanks rulebook p.16: moves 1 and may not then battle; needs no line of sight.
            return UnitTypeDef(name: "Field Artillery", maxStrength: 4, moveAllowance: 1, moveAndFire: 0,
                               range: 7, diceByRange: [3, 2, 2, 2, 1, 1, 1], needsLOS: false, canGainGround: false)
        case .tank:
            // Mark IV and A7V (Tanks rulebook pp. 12-13). Strength is tokens + 1 and is set per model;
            // a tank takes ground through its own rule, not the infantry one.
            return UnitTypeDef(name: "Tank", maxStrength: 2, moveAllowance: 2, moveAndFire: 2,
                               range: 4, diceByRange: [4, 3, 2, 1], needsLOS: true, canGainGround: false)
        }
    }
}

/// A unit has just retreated and had two hexes to choose from: its owner may still take the other.
public struct RetreatChoice: Codable, Sendable, Equatable {
    public let unitID: Int
    public let to: HexCoord
}

/// An offer to advance into a hex vacated by a successful close combat.
public struct PendingAdvance: Codable, Sendable, Equatable {
    public let unitID: Int
    public let to: HexCoord
    /// The unit may play a Battle Fury combat card with this advance for a bonus close combat.
    public let battleFury: Bool
    /// An Officer leads the unit: advancing earns its one further close combat (no Battle Fury die).
    public var officer: Bool? = nil
    /// Battle Fury already in play: advancing gives the unit its second bonus close combat.
    public var furyContinues: Bool = false

    public init(unitID: Int, to: HexCoord, battleFury: Bool, furyContinues: Bool = false) {
        self.unitID = unitID
        self.to = to
        self.battleFury = battleFury
        self.furyContinues = furyContinues
    }
}

public struct BattleUnit: Codable, Identifiable, Sendable {
    public let id: Int
    public let side: Side
    public let kind: UnitKind
    public var position: HexCoord
    public var strength: Int
    /// Special Personnel Bomber attached (infantry only): +1 die in close combat, and Deadly
    /// sides also hit at range 2. The figure is not removed for losses; it falls with the unit.
    public var bomber: Bool {
        get { specialist == .bomber }
        set { if newValue { specialist = .bomber } else if specialist == .bomber { specialist = nil } }
    }
    /// The special personnel figure attached to the unit, if any (French Army Expansion). A Bomber is one of them.
    public var specialist: Specialist? = nil
    /// The unit's full (original) strength: Replacements and Physician never restore beyond it.
    public var fullStrength: Int
    /// The unit's own name, e.g. "B Company, 36th (Ulster) Division" (see `UnitNames`).
    public var title: String? = nil
    /// Tanks Expansion: the model and condition of a tank (nil for every other unit).
    public var tank: TankState? = nil

    public init(id: Int, side: Side, kind: UnitKind, position: HexCoord, strength: Int, bomber: Bool = false,
                fullStrength: Int? = nil) {
        self.id = id
        self.side = side
        self.kind = kind
        self.position = position
        self.strength = strength
        self.specialist = bomber ? .bomber : nil
        self.fullStrength = fullStrength ?? max(strength, kind.def.maxStrength)
    }

    enum CodingKeys: String, CodingKey { case id, side, kind, position, strength, bomber, fullStrength, title, tank, specialist }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        side = try c.decode(Side.self, forKey: .side)
        kind = try c.decode(UnitKind.self, forKey: .kind)
        position = try c.decode(HexCoord.self, forKey: .position)
        strength = try c.decode(Int.self, forKey: .strength)
        // Older saves recorded a Bomber as a flag.
        let legacyBomber = try c.decodeIfPresent(Bool.self, forKey: .bomber) ?? false
        specialist = try c.decodeIfPresent(Specialist.self, forKey: .specialist) ?? (legacyBomber ? .bomber : nil)
        fullStrength = try c.decodeIfPresent(Int.self, forKey: .fullStrength) ?? kind.def.maxStrength
        title = try c.decodeIfPresent(String.self, forKey: .title)
        tank = try c.decodeIfPresent(TankState.self, forKey: .tank)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(side, forKey: .side)
        try c.encode(kind, forKey: .kind)
        try c.encode(position, forKey: .position)
        try c.encode(strength, forKey: .strength)
        try c.encode(fullStrength, forKey: .fullStrength)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(tank, forKey: .tank)
        try c.encodeIfPresent(specialist, forKey: .specialist)
    }

    /// Figures lost and not yet restored.
    public var missing: Int { max(0, fullStrength - strength) }

    /// Its own name when it has one, otherwise the short label.
    public var name: String { title ?? label }
    /// Short label used in the log, where the number matches the messages: "Br Infantry #3".
    public var label: String {
        let who = side == .british ? "Br" : "Ge"
        if let t = tank { return who + " " + t.model.spec.name + (t.captured ? " (captured)" : "") + " #" + String(id) }
        let extra = specialist.map { " + " + $0.displayName } ?? ""
        return "\(who) \(kind.def.name)\(extra) #\(id)"
    }
}

// MARK: - Commands, events, errors

public enum Command: Codable, Sendable, Equatable {
    case playCard(String)
    case playCardWith(String, CardPlayOptions)                        // Infantry Assault section, Artillery Bombard mode
    case move(unitID: Int, to: HexCoord)
    case attack(unitID: Int, targetID: Int)
    case attackWithCard(unitID: Int, targetID: Int, cardID: String)   // Hand Grenade / Lice
    case crossFire(unitIDs: [Int], targetID: Int)                     // two or more machine guns, one target, one roll
    case recoverTank(unitID: Int, hqDice: Int)                        // Tanks: order a bogged tank to try to recover
    case ditchTank(unitID: Int)                                       // Tanks: abandon a tank after a failed recovery
    case fortify(unitID: Int, hex: HexCoord)                          // French Army: an Engineer digs a fortified position
    case playCombatCard(cardID: String, targetID: Int?)               // a combat card played on your own turn
    case playCombatCardWith(cardID: String, choice: CardChoice)       // ... with a section, amount or discard pick
    case react(cardID: String)                                        // answer a reaction window with a card
    case declineReaction
    case chooseCard(String)                                           // Espionage / Mata Hari: the card given back
    case chooseHex(HexCoord)                                          // Short Supply: the baseline hex
    case assignReplacement(unitID: Int)                               // Replacements: one figure back to this unit
    case finishReplacements
    case returnRaider                                                 // Trench Raid: back to the starting hex
    case endTurnChoosing(EndTurnChoice)
    case artillery(target: HexCoord, dice: Int)                       // order the reserve artillery
    case clearWire(unitID: Int)                                       // infantry removes wire instead of battling
    case shellWire(unitID: Int, hex: HexCoord)                        // mortar fires on a wire hex
    case exitBattlefield(unitID: Int)                                 // breakthrough off the enemy baseline
    case advanceWithFury(unitID: Int, cardID: String)                 // gain ground and play Battle Fury
    case keepCommandCard(String)                                      // Recon: keep one of the two drawn
    case takeTimePressureMedal                                        // Recon under Time Pressure: medal instead
    case placeBomber(unitID: Int)                                     // scenario set-up
    case placeSpecialist(unitID: Int, type: Specialist)               // scenario set-up: additional special personnel
    case advance(unitID: Int)      // accept Gaining Ground
    case holdGround                // decline Gaining Ground
    case switchRetreat             // the owner of a unit that just retreated takes the other retreat hex instead
    case endTurn
}

public enum GameEvent: Codable, Sendable, Equatable {
    case cardPlayed(side: Side, card: String)
    case unitOrdered(id: Int)
    case unitMoved(id: Int, from: HexCoord, to: HexCoord)
    case diceRolled(attacker: Int, target: Int, faces: [Int])
    case hqGained(side: Side, amount: Int)
    case unitHit(id: Int, hits: Int, remaining: Int)
    case unitRetreated(id: Int, from: HexCoord, to: HexCoord)
    case retreatBlocked(id: Int)
    case advanceOffered(id: Int, to: HexCoord)
    case unitAdvanced(id: Int, from: HexCoord, to: HexCoord, battleFury: Bool)
    case unitDestroyed(id: Int, by: Side)
    case objectiveTaken(name: String, side: Side)
    case objectiveLost(name: String, side: Side)
    case turnEnded(side: Side)
    case gameWon(side: Side)
    case combatCardPlayed(side: Side, card: String)
    case combatCardDrawn(side: Side)
    case hqTaken(side: Side, amount: Int)
    case cardTurnedIn(side: Side)
    case combatCardRolled(card: String, target: Int, faces: [Int])
    case unitRecovered(id: Int, figures: Int)
    case unitRemoved(id: Int)
    case reactionOffered(side: Side, defender: Int)
    case artilleryFired(side: Side, target: HexCoord, targeting: [Int], onTarget: Int)
    case shellsLanded(hex: HexCoord, faces: [Int], onTarget: Bool)
    case craterCreated(hex: HexCoord)
    case wireRemoved(hex: HexCoord)
    case unitExited(id: Int, side: Side)
    case medalAwarded(side: Side, reason: String)
    case noMansLandShelled(side: Side, craters: [HexCoord])
    case bomberPlaced(id: Int)
    case specialistPlaced(id: Int, type: Specialist)
    case specialistChecked(id: Int, roll: Int, lost: Bool)            // casualty check after the unit lost figures
    case reconDraw(side: Side)
    case firstPlayerRolled(british: Int, german: Int, first: Side)
    case hqSpent(side: Side, amount: Int)
    case tacticRolled(card: String, faces: [Int])
    case cardCopied(side: Side, card: String)
    case extraMoveRolled(id: Int, faces: [Int], hexes: Int)
    case unitReturned(id: Int, from: HexCoord, to: HexCoord)
    case unitRelocated(id: Int, from: HexCoord, to: HexCoord)
    case cardsDiscarded(side: Side, count: Int, command: Bool)
    case combatCardRecovered(side: Side, card: String)
    case combatCardRefunded(side: Side, card: String)
    case ordersReduced(side: Side)
    case decksReshuffled
    case attackCancelled(id: Int)
    case commandCardReaction(side: Side, card: String)
    case flagsIgnoredForTurn(side: Side)
    case soldierHitsCancelled(id: Int)
    case crossFire(attackers: [Int], target: Int, dice: [Int])        // dice[i] = dice contributed by attackers[i]
    case tankBogRolled(id: Int, faces: [Int], bogged: Bool)
    case tankConfirmRolled(id: Int, faces: [Int], hits: Int)
    case tankRecoverRolled(id: Int, faces: [Int], recovered: Bool)
    case tankDitched(id: Int)
    case hexFortified(hex: HexCoord, by: Int)
    case rangeMarked(id: Int)

    public var description: String {
        switch self {
        case .tankBogRolled(let id, let f, let bogged):
            let roll = f.map { DieFace(roll: $0).symbol }.joined(separator: " ")
            return "Tank #\(id) rolls to bog: \(roll). " + (bogged ? "It bogs down." : "It keeps going.")
        case .tankConfirmRolled(let id, let f, let hits):
            let roll = f.map { DieFace(roll: $0).symbol }.joined(separator: " ")
            return "Hits on tank #\(id) are rolled again: \(roll). " + (hits == 0 ? "No damage." : "\(hits) confirmed.")
        case .tankRecoverRolled(let id, let f, let ok):
            let roll = f.map { DieFace(roll: $0).symbol }.joined(separator: " ")
            return "Tank #\(id) tries to recover: \(roll). " + (ok ? "It is free." : "It stays bogged.")
        case .tankDitched(let id): return "Tank #\(id) is ditched by its crew."
        case .hexFortified(_, let id): return "The Engineers of unit #\(id) dig a fortified position."
        case .rangeMarked(let id): return "The Spotter has the range of unit #\(id): mortars roll 1 more die at it and Deadly sides hit."
        case .crossFire(let a, let t, let d):
            let guns = a.map { "#" + String($0) }.joined(separator: ", ")
            let dice = d.map { String($0) }.joined(separator: " + ")
            return "Cross fire: machine guns \(guns) fire together at #\(t) (\(dice) dice)."
        case .cardPlayed(let s, let c): return "\(s.displayName) plays \(c)."
        case .unitOrdered(let id): return "Unit #\(id) receives orders."
        case .unitMoved(let id, _, _): return "Unit #\(id) moves."
        case .diceRolled(let a, let t, let f): return "Unit #\(a) attacks #\(t): \(f.map { DieFace(roll: $0).symbol }.joined(separator: " "))"
        case .hqGained(let s, let n): return "\(s.displayName) gains \(n) HQ token(s)."
        case .unitHit(let id, let h, let r): return "Unit #\(id) takes \(h) hit(s), \(r) figures remain."
        case .unitRetreated(let id, _, _): return "Unit #\(id) retreats."
        case .retreatBlocked(let id): return "Unit #\(id) cannot retreat and takes a casualty."
        case .unitDestroyed(let id, let by): return "Unit #\(id) destroyed. Medal to \(by.displayName)."
        case .advanceOffered(let id, _): return "Unit #\(id) may gain ground."
        case .unitAdvanced(let id, _, _, let fury): return "Unit #\(id) gains ground\(fury ? " — Battle Fury!" : ".")"
        case .objectiveTaken(let n, let s): return "\(s.displayName) takes \(n) (+1 medal)."
        case .objectiveLost(let n, let s): return "\(s.displayName) loses \(n) (−1 medal)."
        case .combatCardPlayed(let s, let c): return "\(s.displayName) plays combat card: \(c)."
        case .combatCardDrawn(let s): return "\(s.displayName) draws a combat card."
        case .hqTaken(let s, let n): return "\(s.displayName) takes \(n) HQ."
        case .cardTurnedIn(let s): return "\(s.displayName) turns in a combat card for 1 HQ."
        case .combatCardRolled(let c, let t, let f): return "\(c) on #\(t): " + f.map { DieFace(roll: $0).symbol }.joined(separator: " ")
        case .unitRecovered(let id, let n): return "Unit #\(id) recovers \(n) figure(s)."
        case .unitRemoved(let id): return "Unit #\(id) is carried from the field."
        case .reactionOffered(let s, let d): return "\(s.displayName) may respond with unit #\(d)."
        case .artilleryFired(let s, let t, let dice, let on):
            return "\(s.displayName) reserve artillery fires on (\(t.col),\(t.row)): targeting dice \(dice.map(String.init).joined(separator: " "))\(on > 0 ? ", \(on) on target" : "")."
        case .shellsLanded(let h, let f, let on):
            return "Shells \(on ? "on target" : "land") at (\(h.col),\(h.row)): \(f.map { DieFace(roll: $0).symbol }.joined(separator: " "))"
        case .craterCreated(let h): return "A shell crater opens at (\(h.col),\(h.row))."
        case .wireRemoved(let h): return "Wire cleared at (\(h.col),\(h.row))."
        case .unitExited(let id, let s): return "Unit #\(id) breaks through off the enemy baseline (+1 medal to \(s.displayName))."
        case .medalAwarded(let s, let why): return "\(s.displayName) gains a medal: \(why)."
        case .noMansLandShelled(let s, let c): return "\(s.displayName) shells No-Man's-Land: \(c.count) crater(s)."
        case .bomberPlaced(let id): return "A Bomber joins unit #\(id)."
        case .specialistPlaced(let id, let type): return "\(type.displayName) joins unit #\(id)."
        case .specialistChecked(let id, let roll, let lost):
            return "Casualty check for unit #\(id)'s special personnel: \(DieFace(roll: roll).symbol). " + (lost ? "The figure is lost." : "It survives.")
        case .reconDraw(let s): return "\(s.displayName) draws two command cards and keeps one (Recon)."
        case .firstPlayerRolled(let b, let g, let f): return "Roll for the first move: British \(b), German \(g). \(f.displayName) moves first."
        case .turnEnded(let s): return "\(s.displayName) ends their turn."
        case .gameWon(let s): return "\(s.displayName) win the battle!"
        case .hqSpent(let s, let n): return "\(s.displayName) spends \(n) HQ."
        case .tacticRolled(let c, let f): return "\(c): " + f.map { DieFace(roll: $0).symbol }.joined(separator: " ")
        case .cardCopied(let s, let c): return "\(s.displayName) counter-attacks with \(c)."
        case .extraMoveRolled(let id, let f, let n):
            return "Unit #\(id) over the top: " + f.map { DieFace(roll: $0).symbol }.joined(separator: " ") + (n > 0 ? " (+\(n) hex)" : " (no extra move)")
        case .unitReturned(let id, _, _): return "Unit #\(id) returns to where it started."
        case .unitRelocated(let id, _, _): return "Unit #\(id) falls back to its baseline (Short Supply)."
        case .cardsDiscarded(let s, let n, let cmd): return "\(s.displayName) lose \(n) \(cmd ? "Command" : "Combat") card(s)."
        case .combatCardRecovered(let s, let c): return "\(s.displayName) recover \(c) from the discard pile."
        case .combatCardRefunded(let s, let c): return "\(c) goes back to \(s.displayName)'s hand, HQ refunded."
        case .ordersReduced(let s): return "\(s.displayName)'s orders are lost: only 1 battlefield unit may be ordered."
        case .decksReshuffled: return "Both decks are shuffled with their discards."
        case .attackCancelled(let id): return "Unit #\(id) can no longer make its attack."
        case .commandCardReaction(let s, let c): return "\(s.displayName) play \(c)!"
        case .flagsIgnoredForTurn(let s): return "\(s.displayName) will hold at all costs: Flags are ignored this turn."
        case .soldierHitsCancelled(let id): return "Body armour saves unit #\(id) from the Soldier hits."
        }
    }
}

public enum RuleError: Error, LocalizedError, Equatable {
    case gameOver, cardAlreadyPlayed, mustPlayCard, cardNotInHand
    case notYourUnit, cannotOrder, illegalMove, illegalTarget, noLineOfSight
    case alreadyAttacked, movedTooFar, alreadyMoved, mustCloseCombat, battleStarted, noAdvance
    case notInHand, notEnoughHQ, wrongTiming, combatCardAlreadyPlayed, invalidTarget, reactionPending, noReaction, handFull
    case noArtillery, artilleryAlreadyFired, notInSection, noWire, notOnBaseline, choicePending, setupPending
    case cannotBattle, nothingToCopy
    case tankCannotRecover

    public var errorDescription: String? {
        switch self {
        case .gameOver: return "The battle is over."
        case .cardAlreadyPlayed: return "A Command Card has already been played this turn."
        case .mustPlayCard: return "Play a Command Card first."
        case .cardNotInHand: return "That card is not in your hand."
        case .notYourUnit: return "That is not one of your units."
        case .cannotOrder: return "That unit cannot be ordered by this card."
        case .illegalMove: return "That unit cannot move there."
        case .illegalTarget: return "That target is out of range."
        case .noLineOfSight: return "No line of sight to that target."
        case .alreadyAttacked: return "That unit has already attacked."
        case .movedTooFar: return "Units that move more than one hex cannot attack."
        case .alreadyMoved: return "That unit has already moved."
        case .mustCloseCombat: return "A unit adjacent to the enemy may only attack an adjacent unit."
        case .battleStarted: return "All movement must be finished before any battle begins."
        case .noAdvance: return "No unit may gain ground right now."
        case .notInHand: return "That combat card is not in your hand."
        case .notEnoughHQ: return "Not enough HQ tokens to play that card."
        case .wrongTiming: return "That card can't be played at this moment."
        case .combatCardAlreadyPlayed: return "Only one combat card may be played per turn (and one in reaction)."
        case .invalidTarget: return "That is not a valid target for this card."
        case .reactionPending: return "Waiting for the defender to respond."
        case .noReaction: return "There is nothing to respond to."
        case .handFull: return "Your combat card hand is full."
        case .noArtillery: return "The reserve artillery cannot be ordered with this card, or there is no HQ to spend."
        case .artilleryAlreadyFired: return "The reserve artillery has already fired this turn (it always fires first)."
        case .notInSection: return "That hex is not in a section this card orders."
        case .noWire: return "There is no wire there."
        case .notOnBaseline: return "Only a unit on the enemy baseline can break through."
        case .choicePending: return "Finish the choice in progress first."
        case .setupPending: return "Finish placing the special personnel first."
        case .cannotBattle: return "That unit may not battle this turn."
        case .nothingToCopy: return "Your opponent has not played a Command card to copy yet."
        case .tankCannotRecover: return "That tank cannot do that now."
        }
    }
}
