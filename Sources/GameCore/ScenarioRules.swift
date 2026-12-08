import Foundation

/// A Victory Medal objective: one hex or a group of hexes (a trench line, a hill, a town).
/// Types follow the rulebook's "Objective Medals" section.
public struct MedalObjective: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case temporary   // held while a unit of the side occupies any hex of the group
        case permanent   // kept for good once taken
        case majority    // held by the side occupying more of the group's hexes than the opponent
        case vacant      // held while no enemy unit stands on any hex of the group
        case retained    // taken by occupying; kept after leaving, until an enemy unit occupies a hex of the group
        case perUnit     // worth its value for each of the side's units on the group's hexes
    }
    public enum Timing: String, Codable, Sendable {
        case immediate    // taken the moment the condition is met
        case startOfTurn  // taken only at the start of the claiming side's turn (always lost immediately)
    }

    public var name: String
    public var hexes: [HexCoord]
    public var side: Side?              // who may claim it; nil = either side
    public var kind: Kind
    public var timing: Timing
    public var value: Int               // medals it is worth
    public var requires: String?        // another objective the same side must also hold (e.g. second line)
    public var initialHolder: Side?     // already controlled at the start of the scenario
    /// Only units of this kind count towards it (Tanks: "a tank beyond the enemy front line").
    public var unitKind: UnitKind? = nil
    /// Only soldier units count towards it (not tanks).
    public var soldiersOnly: Bool? = nil
    /// Taking it wins the battle outright.
    public var suddenDeath: Bool? = nil

    public init(name: String, hexes: [HexCoord], side: Side? = nil, kind: Kind = .temporary, timing: Timing = .immediate,
                value: Int = 1, requires: String? = nil, initialHolder: Side? = nil) {
        self.name = name
        self.hexes = hexes
        self.side = side
        self.kind = kind
        self.timing = timing
        self.value = value
        self.requires = requires
        self.initialHolder = initialHolder
    }

    enum CodingKeys: String, CodingKey { case name, hexes, side, kind, timing, value, requires, initialHolder, unitKind, soldiersOnly, suddenDeath }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        hexes = try c.decode([HexCoord].self, forKey: .hexes)
        side = try c.decodeIfPresent(Side.self, forKey: .side)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .temporary
        timing = try c.decodeIfPresent(Timing.self, forKey: .timing) ?? .immediate
        value = try c.decodeIfPresent(Int.self, forKey: .value) ?? 1
        requires = try c.decodeIfPresent(String.self, forKey: .requires)
        initialHolder = try c.decodeIfPresent(Side.self, forKey: .initialHolder)
        unitKind = try c.decodeIfPresent(UnitKind.self, forKey: .unitKind)
        soldiersOnly = try c.decodeIfPresent(Bool.self, forKey: .soldiersOnly)
        suddenDeath = try c.decodeIfPresent(Bool.self, forKey: .suddenDeath)
    }

    public var coord: HexCoord { hexes.first ?? HexCoord(0, 0) }
    public var permanent: Bool { kind == .permanent }

    /// Plain-language summary shown in the objectives panel.
    public var summary: String {
        let who = side.map { $0 == .british ? "British" : "German" } ?? "Either side"
        let worth = value == 1 ? "1 medal" : "\(value) medals"
        let group = hexes.count > 1 ? " (\(hexes.count) hexes)" : ""
        let when = timing == .startOfTurn ? " at the start of their turn" : ""
        switch kind {
        case .temporary: return "\(name)\(group): \(who) gain \(worth) while occupying it\(when); lost as soon as it is vacated."
        case .permanent: return "\(name)\(group): \(who) gain \(worth) for good by occupying it\(when)."
        case .majority: return "\(name)\(group): \(worth) to the side holding more of these hexes\(when); lost as soon as the majority is lost."
        case .vacant:
            let prize = suddenDeath == true ? "win the battle" : "gain \(worth)"
            return "\(name)\(group): \(who) \(prize)\(when) while no enemy unit stands there."
        case .retained: return "\(name)\(group): \(who) gain \(worth) by occupying it\(when); kept until the enemy moves back in."
        case .perUnit: return "\(name)\(group): \(who) gain \(worth) for each unit there\(when); lost as each unit leaves or falls."
        }
    }
}

public struct SideAssets: Codable, Sendable, Equatable {
    public var commandCards: Int
    public var combatCards: Int
    public var hq: Int
    public var artillery: Int
    /// Command cards dealt at the start when that is fewer than the hand the side builds up to.
    public var openingHand: Int? = nil
    public init(commandCards: Int, combatCards: Int, hq: Int, artillery: Int) {
        self.commandCards = commandCards
        self.combatCards = combatCards
        self.hq = hq
        self.artillery = artillery
    }
}

/// Reserve Artillery Observation Advantage: the side with the majority of units on (or next to)
/// these hexes buys its first targeting die for free.
public struct ObservationRule: Codable, Sendable, Equatable {
    public var name: String
    public var hexes: [HexCoord]
    public var includeAdjacent: Bool
}

public struct BomberPlacement: Codable, Sendable, Equatable {
    public var side: Side
    public var count: Int
    /// Special personnel the player may choose from. Nil means Bombers only (the base game).
    public var allowed: [Specialist]? = nil

    public init(side: Side, count: Int, allowed: [Specialist]? = nil) {
        self.side = side
        self.count = count
        self.allowed = allowed
    }

    public var choices: [Specialist] { allowed ?? [.bomber] }
}

/// Scenario rules that stay in force for the whole battle.
public struct ScenarioRules: Codable, Sendable, Equatable {
    public var artillery: [Side: Int] = [:]           // reserve artillery strength (max targeting dice)
    public var breakthroughSide: Side? = nil          // may exit units off the opponent's baseline for medals
    /// Which army sits in each seat, keyed by the side's raw value (nil = British and German).
    public var nations: [String: Nation]? = nil
    public var timePressureSide: Side? = nil          // may take a medal instead of drawing 2 after a Recon card
    public var concealedTanks: Side? = nil            // this side's tanks cannot be targeted until revealed
    public var observation: ObservationRule? = nil
    public var sideNames: [Side: String] = [:]        // e.g. "Canadian" for the British army at Vimy
    public var specialRules: [String] = []
    public init() {}

    public func artilleryStrength(_ side: Side) -> Int { artillery[side] ?? 0 }
}
