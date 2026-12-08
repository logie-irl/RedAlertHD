import Foundation

/// When a combat card may be played.
public enum CombatTiming: String, Codable, Sendable {
    /// Alongside your command card, before ordering units.
    case withCommand
    /// On one ordered unit, before it moves.
    case onUnit
    /// With one of your attacks, for extra dice.
    case onAttack
    /// After one of your units wins a close-quarters combat.
    case afterCloseQuarters
    /// When one of your units battles back.
    case onBattleBack
    /// When one of your units faces a red alert.
    case onRedAlert
    /// When the enemy declares a combat against one of your units, before the dice.
    case onDeclared
    /// Straight after a combat roll.
    case afterRoll
    /// When the enemy plays a command card.
    case onCommand
}

/// The combat cards built so far: 32 titles, 46 of the 50 cards. Still to come: Phase
/// Interception, Boarding Party and Fighter Swarm (see Data/combat-cards.json).
/// Star costs are those supplied by the owner and still await a check against the cards.
public enum CombatKind: String, Codable, CaseIterable, Sendable {
    case improvedLogistics, troubleWithParasites, fullImpulse, capFighterSecondWave
    case orderFlagship, orderBattleship, orderCruiser, orderDestroyer, battlePlan
    case lockOnFlagship, lockOnBattleship, lockOnCruiser, lockOnDestroyer, lockOnFighter
    case fireTorpedoes, phaserBroadside, lightSpeed, warpAttack
    case battleFury, battleBack, superiorEngineers
    case ambush, holdYourFire, simultaneousBattle, fighterEvade, warpEscape
    case evasiveManoeuvres, capitalShipSuperPhaser, transmissionJam
    case combatCardEspionage, counterIntelligence, cloakingDevice

    public var title: String {
        switch self {
        case .improvedLogistics: return "Improved Logistics"
        case .troubleWithParasites: return "Trouble with Parasites"
        case .fullImpulse: return "Full Impulse"
        case .capFighterSecondWave: return "Cap Fighter Second Wave"
        case .orderFlagship: return "Order Flagship"
        case .orderBattleship: return "Order Battleship"
        case .orderCruiser: return "Order Cruiser"
        case .orderDestroyer: return "Order Destroyer"
        case .battlePlan: return "Battle Plan"
        case .lockOnFlagship: return "Lock On Target Flagship"
        case .lockOnBattleship: return "Lock On Target Battleship"
        case .lockOnCruiser: return "Lock On Target Cruiser"
        case .lockOnDestroyer: return "Lock On Target Destroyer"
        case .lockOnFighter: return "Lock On Target Fighter"
        case .fireTorpedoes: return "Fire Torpedoes"
        case .phaserBroadside: return "Phaser Broadside"
        case .lightSpeed: return "Light Speed"
        case .warpAttack: return "Warp Attack"
        case .battleFury: return "Battle Fury"
        case .battleBack: return "Battle Back"
        case .superiorEngineers: return "Superior Engineers"
        case .ambush: return "Ambush"
        case .holdYourFire: return "Hold Your Fire"
        case .simultaneousBattle: return "Simultaneous Battle"
        case .fighterEvade: return "Fighter Evade"
        case .warpEscape: return "Warp Escape"
        case .evasiveManoeuvres: return "Evasive Manoeuvres"
        case .capitalShipSuperPhaser: return "Capital Ship Super Phaser"
        case .transmissionJam: return "Transmission Jam"
        case .combatCardEspionage: return "Combat Card Espionage"
        case .counterIntelligence: return "Counter Intelligence"
        case .cloakingDevice: return "Cloaking Device"
        }
    }

    public var copies: Int {
        switch self {
        case .battleFury: return 4
        case .improvedLogistics, .troubleWithParasites, .fireTorpedoes, .phaserBroadside, .lightSpeed, .warpAttack,
             .battleBack, .superiorEngineers, .ambush, .holdYourFire, .capitalShipSuperPhaser: return 2
        default: return 1
        }
    }

    public var starCost: Int {
        switch self {
        case .improvedLogistics, .battleBack, .counterIntelligence: return 0
        case .orderFlagship, .orderBattleship, .orderCruiser, .orderDestroyer, .holdYourFire: return 1
        case .lockOnFlagship, .lockOnBattleship, .lockOnCruiser, .lockOnDestroyer, .lockOnFighter,
             .lightSpeed, .superiorEngineers, .simultaneousBattle, .fighterEvade, .warpEscape,
             .capitalShipSuperPhaser, .cloakingDevice: return 2
        case .battleFury, .battlePlan, .fireTorpedoes, .phaserBroadside, .troubleWithParasites: return 3
        case .capFighterSecondWave, .fullImpulse, .warpAttack, .evasiveManoeuvres, .combatCardEspionage: return 4
        case .ambush, .transmissionJam: return 5
        }
    }

    public var timing: CombatTiming {
        switch self {
        case .improvedLogistics, .troubleWithParasites, .fullImpulse, .capFighterSecondWave,
             .orderFlagship, .orderBattleship, .orderCruiser, .orderDestroyer, .battlePlan,
             .combatCardEspionage, .counterIntelligence: return .withCommand
        case .lightSpeed, .warpAttack, .cloakingDevice: return .onUnit
        case .ambush, .holdYourFire, .simultaneousBattle, .fighterEvade, .warpEscape: return .onDeclared
        case .evasiveManoeuvres, .capitalShipSuperPhaser: return .afterRoll
        case .transmissionJam: return .onCommand
        case .lockOnFlagship, .lockOnBattleship, .lockOnCruiser, .lockOnDestroyer, .lockOnFighter,
             .fireTorpedoes, .phaserBroadside: return .onAttack
        case .battleFury: return .afterCloseQuarters
        case .battleBack: return .onBattleBack
        case .superiorEngineers: return .onRedAlert
        }
    }

    /// The extra unit type an Order card adds.
    public var ordersType: ShipType? {
        switch self {
        case .orderFlagship: return .flagship
        case .orderBattleship: return .battleship
        case .orderCruiser: return .cruiser
        case .orderDestroyer: return .destroyer
        default: return nil
        }
    }

    /// Extra dice this card gives an attack, or nil if it does not apply to it.
    public func attackBonus(attacker: FleetUnit, target: FleetUnit, closeQuarters: Bool) -> Int? {
        switch self {
        case .lockOnFlagship: return target.type == .flagship ? 1 : nil
        case .lockOnBattleship: return target.type == .battleship ? 1 : nil
        case .lockOnCruiser: return target.type == .cruiser ? 1 : nil
        case .lockOnDestroyer: return target.type == .destroyer ? 1 : nil
        case .lockOnFighter: return target.type == .fighter ? 1 : nil
        case .fireTorpedoes: return !closeQuarters && attacker.type != .fighter ? 2 : nil
        case .phaserBroadside: return closeQuarters && attacker.type != .fighter ? 2 : nil
        default: return nil
        }
    }

    /// A short description in the project's own words.
    public var summary: String {
        switch self {
        case .improvedLogistics: return "With your command card: collect 5 stars."
        case .troubleWithParasites: return "With your command card: your opponent drops to 2 stars."
        case .fullImpulse: return "With your command card: every ordered unit may move 1 hex further."
        case .capFighterSecondWave: return "With your command card: return up to 3 lost cap fighters."
        case .orderFlagship: return "With your command card: also order your flagship; it may move 1 extra hex."
        case .orderBattleship: return "With your command card: also order one battleship unit anywhere."
        case .orderCruiser: return "With your command card: also order one cruiser unit anywhere."
        case .orderDestroyer: return "With your command card: also order one destroyer unit anywhere."
        case .battlePlan: return "With a Scout, Probe or Advance card: also order 1 unit in each of the other two sectors."
        case .lockOnFlagship: return "With an attack on a flagship: 1 extra die."
        case .lockOnBattleship: return "With an attack on a battleship unit: 1 extra die."
        case .lockOnCruiser: return "With an attack on a cruiser unit: 1 extra die."
        case .lockOnDestroyer: return "With an attack on a destroyer unit: 1 extra die."
        case .lockOnFighter: return "With an attack on a fighter unit: 1 extra die."
        case .fireTorpedoes: return "With a ranged attack (not fighters): 2 extra dice."
        case .phaserBroadside: return "With a close-quarters attack (not fighters): 2 extra dice."
        case .lightSpeed: return "On an ordered unit before it moves: it may move up to 5 hexes and may not combat."
        case .warpAttack: return "On an ordered unit before it moves: it may move up to 3 hexes, then fight at close quarters only."
        case .battleFury: return "After winning a close-quarters combat: pursue into the hex and make a bonus combat."
        case .battleBack: return "When battling back: it costs 1 star in place of 2, with 1 extra die."
        case .superiorEngineers: return "When a unit (not fighters) faces red alerts: all are resolved and it need not retire."
        case .ambush: return "When the enemy declares a close-quarters combat: your unit battles first with 1 extra die, and may not battle back."
        case .holdYourFire: return "When the enemy declares a combat: roll 3 dice. With any stars the combat is called off and you pay the enemy that many stars."
        case .simultaneousBattle: return "When the enemy declares a combat: both units roll at the same moment."
        case .fighterEvade: return "When the enemy declares a combat on your fighters: they retire up to 3 hexes and the attacker loses its combat."
        case .warpEscape: return "When the enemy declares a close-quarters combat: your unit jumps to an empty baseline hex in its sector."
        case .evasiveManoeuvres: return "After the enemy's roll against you: ignore every blast."
        case .capitalShipSuperPhaser: return "After your capital unit's roll: each red alert also scores a hit."
        case .transmissionJam: return "When the enemy plays a command card: it orders only 1 unit, unless they roll a star on one die."
        case .combatCardEspionage: return "With your command card: take up to 3 of the enemy's combat cards at random, return one, discard the rest."
        case .counterIntelligence: return "With your command card: take one card from the combat discard pile. You may play it this turn."
        case .cloakingDevice: return "On an ordered unit before it moves: it cloaks. Cloaked it moves 4 hexes through other units and cannot start a combat; attacks on it roll 1 die, and a hit breaks the cloak."
        }
    }
}

public struct CombatCard: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: CombatKind

    public init(id: String, kind: CombatKind) {
        self.id = id
        self.kind = kind
    }
}

public enum CombatDeck {
    public static func standard() -> [CombatCard] {
        var out: [CombatCard] = []
        for kind in CombatKind.allCases {
            for n in 1...kind.copies {
                out.append(CombatCard(id: "c-\(kind.rawValue)#\(n)", kind: kind))
            }
        }
        return out
    }
}
