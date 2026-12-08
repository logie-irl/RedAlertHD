import Foundation

public enum Phase: String, Codable, Sendable {
    case playCard, order, action, gameOver
}

public enum EngagementKind: String, Codable, Sendable {
    case ordered, battleBack, bonus
    /// A defender battling first: Ambush, First Strike, Simultaneous Battle.
    case first
}

/// One attack while it is being worked through: the roll, any red alert, the reply, the pursuit.
public struct Engagement: Codable, Equatable, Sendable {
    public var attacker: Int
    public var defender: Int
    public var closeQuarters: Bool
    public var kind: EngagementKind
    /// Where the target stood when it was attacked.
    public var defenderHex: Hex
    public var redAlerts: Int
    /// True once the target has been destroyed or has left its hex.
    public var vacated: Bool
    /// Dice added by a combat card.
    public var extraDice: Int
    /// The target may not battle back (Ambush, a broken cloak).
    public var noBattleBack: Bool
    /// The target's owner has had the chance to answer the declared attack.
    public var declaredDone: Bool
    public var superPhaser: Bool
    public var evasive: Bool
    /// Simultaneous Battle: the attacker's dice, rolled before the reply.
    public var preRolled: [DieFace]?
    /// The attacker as it stood when the attack was declared.
    public var attackerHex: Hex?
    public var attackerFaction: Faction?
    public var attackerClass: ShipClass?

    public init(attacker: Int, defender: Int, closeQuarters: Bool, kind: EngagementKind, defenderHex: Hex) {
        self.attacker = attacker
        self.defender = defender
        self.closeQuarters = closeQuarters
        self.kind = kind
        self.defenderHex = defenderHex
        self.redAlerts = 0
        self.vacated = false
        self.extraDice = 0
        self.noBattleBack = false
        self.declaredDone = false
        self.superPhaser = false
        self.evasive = false
        self.preRolled = nil
        self.attackerHex = nil
        self.attackerFaction = nil
        self.attackerClass = nil
    }
}

/// A decision one player owes before anything else can happen.
public enum Pending: Codable, Equatable, Sendable {
    /// The attacked unit's owner answers a red alert: retire along a path, or, when allowed,
    /// disregard it (flagship nearby) or have engineering repair it (2 stars).
    case redAlert(Engagement, canDisregard: Bool, canEngineer: Bool)
    /// The attacked unit's owner may battle back for 2 stars.
    case battleBack(Engagement)
    /// A destroyer that cleared its target's hex may pursue for 2 stars.
    case pursuit(Engagement)
    /// Scout: two cards drawn, one to keep.
    case keepCard([CommandCard])
    /// An attack has been declared: the target's owner may answer with a card before the dice.
    case declared(Engagement)
    /// The dice are down: first the attacker, then the target's owner, may play an after-roll card.
    case rolled(Engagement, faces: [DieFace], attackerAsks: Bool)
    /// A command card has been played: the other side may jam it.
    case jam
    /// Choose one of these combat cards: the one to hand back (espionage) or to take (counter intelligence).
    case pickCombat([CombatCard], espionage: Bool)
}

public enum FleetCommand: Codable, Equatable, Sendable {
    case playCard(String)
    case order([Int])
    /// Remove a red alert marker: 1 star for an ordered unit, 2 for any other.
    case clearMarker(Int)
    case move(unit: Int, to: Hex, fullImpulse: Bool)
    case attack(unit: Int, target: Int)
    case retire(path: [Hex])
    case disregard
    case engineer
    case battleBack(Bool)
    case pursue(Bool)
    case keep(String)
    /// End the turn taking two stars.
    case endTurn
    /// Play a combat card: with the command card, on a unit, or in answer to a red alert.
    case playCombat(card: String, unit: Int?)
    /// Attack with a combat card that adds dice.
    case attackWith(unit: Int, target: Int, card: String)
    /// Battle back using the Battle Back card.
    case battleBackWith(String)
    /// End the turn: either two stars, or one star and a combat card; first, optionally, turn in
    /// one combat card for a star (only if none was played this turn).
    case endTurnWith(drawCombat: Bool, discard: String?)
    /// Decline to play a card when offered the chance.
    case pass
    /// Play a card in answer: Ambush, First Strike, Hold Your Fire, Simultaneous Battle,
    /// Evasive Manoeuvres, Super Phaser, Transmission Jam.
    case react(String)
    /// Fighter Evade: the path the fighters retire along.
    case evade(card: String, path: [Hex])
    /// Warp Escape: the baseline hex to jump to.
    case escape(card: String, to: Hex)
    /// A cloaked unit drops its cloak in place of moving.
    case uncloak(Int)
}

public struct AttackReport: Equatable, Sendable {
    public var attacker: Int
    public var target: Int
    public var kind: EngagementKind
    public var range: Int
    public var dice: [DieFace]
    public var hits: Int
    public var blastsIgnored: Int
    public var stars: Int
    public var redAlerts: Int
}

public enum FleetEvent: Equatable, Sendable {
    case cardPlayed(Faction, CommandCard)
    case starsGained(Faction, Int)
    case starsSpent(Faction, Int)
    case unitsOrdered([Int])
    case markerCleared(Int)
    case markerPlaced(Int)
    case moved(unit: Int, from: Hex, path: [Hex])
    /// A roll for entering or sitting in an asteroid field, or for retiring through something.
    case hazardRoll(unit: Int, faces: [DieFace], hits: Int)
    case attack(AttackReport)
    /// A hit on a flagship with no cap fighters left has to be confirmed.
    case confirmRoll(unit: Int, faces: [DieFace], destroyed: Bool)
    case shipsLost(unit: Int, count: Int)
    case unitDestroyed(FleetUnit, by: Faction)
    case debris(Hex)
    case commandCardLost(Faction)
    case redAlertIgnored(unit: Int, engineered: Bool)
    case retired(unit: Int, from: Hex, path: [Hex], blocked: Int)
    case pursued(unit: Int, to: Hex)
    case cardDrawn(Faction)
    /// The dice rolled for I'm in Command.
    case commandRoll(Faction, [DieFace])
    case combatPlayed(Faction, CombatCard)
    case combatDrawn(Faction)
    /// Hold Your Fire: the three dice, and whether the combat was called off.
    case ceasefire(faces: [DieFace], held: Bool)
    /// Transmission Jam: the die rolled to get the orders through.
    case jamRoll(face: DieFace, jammed: Bool)
    case cloakChanged(unit: Int, cloaked: Bool)
    case turnEnded(next: Faction)
    case victory(Faction)
}

public enum FleetError: Error, Equatable, Sendable {
    case gameOver, wrongPhase, decisionPending, nothingPending, illegalResponse
    case noSuchCard, noSuchUnit, cannotOrder, cannotMove, cannotAttack
    case notEnoughStars, illegalRetreat, cannotPlayCard
}

public struct FleetState: Codable, Sendable {
    public var scenarioName: String
    public var board: Board
    public var units: [FleetUnit]
    public var active: Faction
    public var turn: Int
    public var phase: Phase
    public var rng: FleetRNG
    public var seed: UInt64

    public var deck: [CommandCard]
    public var discard: [CommandCard]
    /// Keyed by faction raw value.
    public var hands: [String: [CommandCard]]
    public var stars: [String: Int]
    /// Stars left in the common pool (36 in the box).
    public var pool: Int
    public var points: [String: Int]
    public var kills: [String: Int]
    public var victoryPoints: Int
    public var unitLimit: Int?
    public var winner: Faction?

    // This turn.
    public var played: CommandCard?
    /// How many units a class card may order: the hand size when it was played.
    public var orderCount: Int
    public var ordered: [Int]
    public var moved: [Int]
    /// Units that entered an asteroid field or planet this turn (no pursuit for them).
    public var stopped: [Int]
    public var enteredPlanet: [Int]
    public var fought: [Int]
    public var pursued: [Int]
    /// A unit entitled to one bonus combat after a pursuit.
    public var bonus: Int?
    public var battleStarted: Bool
    public var pending: Pending?

    // The card in play.
    /// What a Counter-Attack is acting as.
    public var effective: CommandKind?
    /// Counter-Attack swaps the wings.
    public var mirrored: Bool
    /// The last command each side played (what it acted as), keyed by faction raw value.
    public var lastCommand: [String: CommandKind]
    /// I'm in Command: orders rolled, keyed by class raw value, plus "any".
    public var allowance: [String: Int]
    /// Direct from Star Base: no stars from combat rolls this turn.
    public var noStarGain: Bool
    /// Move, Combat, Move: units that have made their second move.
    public var secondMoves: [Int]

    // Combat cards.
    public var combatDeck: [CombatCard]
    public var combatDiscard: [CombatCard]
    public var combatHands: [String: [CombatCard]]
    /// Factions (raw values) that have played a combat card this turn.
    public var combatPlayed: [String]
    public var extraOrderTypes: [ShipType]
    /// Units ordered by an Order combat card: no command card bonus or restriction.
    public var extraOrdered: [Int]
    public var flagshipBoost: Int?
    public var battlePlan: Bool
    public var fullImpulseAll: Bool
    public var lightSpeedUnits: [Int]
    public var warpAttackUnits: [Int]
    public var drawCombatAtEnd: Bool
    /// An attack waiting while the target battles first.
    public var suspended: Engagement?
    /// The command card in play orders only one unit.
    public var jammed: Bool
    /// Factions (raw values) owed a command card at the end of the turn for a First Strike.
    public var replacements: [String]

    public var history: [FleetCommand]

    public init(scenarioName: String, board: Board, units: [FleetUnit], active: Faction, rng: FleetRNG,
                seed: UInt64, deck: [CommandCard], victoryPoints: Int, unitLimit: Int?) {
        self.scenarioName = scenarioName
        self.board = board
        self.units = units
        self.active = active
        self.turn = 1
        self.phase = .playCard
        self.rng = rng
        self.seed = seed
        self.deck = deck
        self.discard = []
        self.hands = [:]
        self.stars = [:]
        self.pool = 36
        self.points = [:]
        self.kills = [:]
        self.victoryPoints = victoryPoints
        self.unitLimit = unitLimit
        self.winner = nil
        self.played = nil
        self.orderCount = 0
        self.ordered = []
        self.moved = []
        self.stopped = []
        self.enteredPlanet = []
        self.fought = []
        self.pursued = []
        self.bonus = nil
        self.battleStarted = false
        self.pending = nil
        self.effective = nil
        self.mirrored = false
        self.lastCommand = [:]
        self.allowance = [:]
        self.noStarGain = false
        self.secondMoves = []
        self.combatDeck = []
        self.combatDiscard = []
        self.combatHands = [:]
        self.combatPlayed = []
        self.extraOrderTypes = []
        self.extraOrdered = []
        self.flagshipBoost = nil
        self.battlePlan = false
        self.fullImpulseAll = false
        self.lightSpeedUnits = []
        self.warpAttackUnits = []
        self.drawCombatAtEnd = false
        self.suspended = nil
        self.jammed = false
        self.replacements = []
        self.history = []
    }

    public func hand(_ f: Faction) -> [CommandCard] { hands[f.rawValue] ?? [] }
    public func combatHand(_ f: Faction) -> [CombatCard] { combatHands[f.rawValue] ?? [] }
    /// What the card in play acts as (a Counter-Attack acts as the card it copies).
    public var kindInPlay: CommandKind? { effective ?? played?.kind }
    public func starCount(_ f: Faction) -> Int { stars[f.rawValue] ?? 0 }
    public func score(_ f: Faction) -> Int { points[f.rawValue] ?? 0 }
    public func killCount(_ f: Faction) -> Int { kills[f.rawValue] ?? 0 }

    public func unit(_ id: Int) -> FleetUnit? { units.first { $0.id == id } }
    public func unit(at h: Hex) -> FleetUnit? { units.first { $0.position == h } }
    func index(of id: Int) -> Int? { units.firstIndex { $0.id == id } }

    public func units(of f: Faction) -> [FleetUnit] { units.filter { $0.faction == f } }

    /// The player who owes the pending decision, if there is one.
    public var respondent: Faction? {
        guard let p = pending else { return nil }
        switch p {
        case .redAlert(let e, _, _), .battleBack(let e):
            return unit(e.defender)?.faction ?? active.opponent
        case .pursuit(let e):
            return unit(e.attacker)?.faction ?? active
        case .keepCard, .pickCombat:
            return active
        case .jam:
            return active.opponent
        case .declared(let e):
            return unit(e.defender)?.faction ?? active.opponent
        case .rolled(let e, _, let attackerAsks):
            let asker = attackerAsks ? e.attacker : e.defender
            return unit(asker)?.faction ?? active
        }
    }

    /// Whose move it is right now: the respondent if a decision is owed, else the active player.
    public var toAct: Faction { respondent ?? active }
}

// MARK: Scenarios

public struct FleetAssets: Codable, Equatable, Sendable {
    public var commandCards: Int
    public var combatCards: Int
    public var stars: Int

    public init(commandCards: Int = 5, combatCards: Int = 0, stars: Int = 4) {
        self.commandCards = commandCards
        self.combatCards = combatCards
        self.stars = stars
    }
}

public struct FeaturePlacement: Codable, Equatable, Sendable {
    public var col: Int
    public var row: Int
    public var kind: Feature

    public init(_ col: Int, _ row: Int, _ kind: Feature) {
        self.col = col
        self.row = row
        self.kind = kind
    }
}

public struct UnitPlacement: Codable, Equatable, Sendable {
    public var faction: Faction
    public var type: ShipType
    public var heavy: Bool?
    public var col: Int
    public var row: Int

    public init(_ faction: Faction, _ type: ShipType, heavy: Bool = false, _ col: Int, _ row: Int) {
        self.faction = faction
        self.type = type
        self.heavy = heavy
        self.col = col
        self.row = row
    }
}

public struct FleetScenario: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var briefing: String
    public var victoryPoints: Int
    public var unitLimit: Int?
    public var firstPlayer: Faction
    public var commonwealth: FleetAssets
    public var confederation: FleetAssets
    public var features: [FeaturePlacement]
    public var units: [UnitPlacement]

    public init(id: String, name: String, briefing: String, victoryPoints: Int, unitLimit: Int? = nil,
                firstPlayer: Faction, commonwealth: FleetAssets = FleetAssets(), confederation: FleetAssets = FleetAssets(),
                features: [FeaturePlacement], units: [UnitPlacement]) {
        self.id = id
        self.name = name
        self.briefing = briefing
        self.victoryPoints = victoryPoints
        self.unitLimit = unitLimit
        self.firstPlayer = firstPlayer
        self.commonwealth = commonwealth
        self.confederation = confederation
        self.features = features
        self.units = units
    }

    public func assets(for f: Faction) -> FleetAssets { f == .commonwealth ? commonwealth : confederation }

    /// An original practice battle (not a published layout): nine units a side, mirrored through
    /// the centre of the star-field, with four asteroid fields and two small planets.
    public static let demonstration: FleetScenario = {
        let top: [(ShipType, Int, Int)] = [
            (.flagship, 6, 0), (.battleship, 5, 1), (.cruiser, 3, 1), (.cruiser, 8, 1),
            (.destroyer, 2, 2), (.destroyer, 10, 2), (.fighter, 4, 2), (.fighter, 6, 2), (.fighter, 8, 2)
        ]
        var units: [UnitPlacement] = []
        for (type, col, row) in top {
            units.append(UnitPlacement(.commonwealth, type, col, row))
            let mirrorRow = 10 - row
            let mirrorCol = ((mirrorRow & 1) == 0 ? 12 : 11) - col
            units.append(UnitPlacement(.confederation, type, mirrorCol, mirrorRow))
        }
        return FleetScenario(
            id: "demo-first-contact",
            name: "First Contact",
            briefing: "Two patrol groups meet in an unclaimed belt. Neither will give way. Break the enemy line.",
            victoryPoints: 15,
            unitLimit: 8,
            firstPlayer: .confederation,
            commonwealth: FleetAssets(commandCards: 5, combatCards: 2, stars: 4),
            confederation: FleetAssets(commandCards: 5, combatCards: 2, stars: 4),
            features: [
                FeaturePlacement(3, 4, .asteroid), FeaturePlacement(9, 6, .asteroid),
                FeaturePlacement(1, 5, .asteroid), FeaturePlacement(10, 5, .asteroid),
                FeaturePlacement(10, 3, .planet), FeaturePlacement(1, 7, .planet)
            ],
            units: units)
    }()
}
