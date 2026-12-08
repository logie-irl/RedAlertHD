import Foundation

/// Deterministic generator (SplitMix64). All randomness in a game comes from the state's copy.
public struct FleetRNG: Codable, Equatable, Sendable {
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

public enum Faction: String, Codable, CaseIterable, Sendable {
    case commonwealth, confederation

    public var opponent: Faction { self == .commonwealth ? .confederation : .commonwealth }

    public var displayName: String {
        self == .commonwealth ? "Commonwealth Alliance" : "Rebel Confederation"
    }

    /// The rulebook's maps put the Commonwealth along the top edge.
    public var baselineAtTop: Bool { self == .commonwealth }
}

public enum ShipClass: String, Codable, CaseIterable, Sendable {
    case capital, strike, fighter
}

/// The six faces of a battle die (rulebook p.9).
public enum DieFace: String, Codable, CaseIterable, Sendable {
    case blast, fighter, capital, strike, star, redAlert

    public static func face(_ roll: Int) -> DieFace {
        let all = DieFace.allCases
        return all[max(0, min(all.count - 1, roll - 1))]
    }

    /// The face that hits a unit of this class.
    public static func symbol(for c: ShipClass) -> DieFace {
        switch c {
        case .capital: return .capital
        case .strike: return .strike
        case .fighter: return .fighter
        }
    }
}

public enum ShipType: String, Codable, CaseIterable, Sendable {
    case flagship, battleship, cruiser, destroyer, fighter

    public var shipClass: ShipClass {
        switch self {
        case .flagship, .battleship: return .capital
        case .cruiser, .destroyer: return .strike
        case .fighter: return .fighter
        }
    }

    /// Sub-light movement in hexes.
    public var movement: Int {
        switch self {
        case .flagship: return 1
        case .battleship, .cruiser, .destroyer: return 2
        case .fighter: return 4
        }
    }

    /// Dice by distance to the target; the first entry is close quarters (adjacent).
    public var diceByRange: [Int] {
        switch self {
        case .flagship: return [2, 3, 3, 1]
        case .battleship: return [3, 3, 3, 1]
        case .cruiser: return [3, 3, 2, 1]
        case .destroyer: return [3, 2, 1]
        case .fighter: return [3, 1]
        }
    }

    public var range: Int { diceByRange.count }

    public var displayName: String {
        switch self {
        case .flagship: return "Flagship"
        case .battleship: return "Battleship"
        case .cruiser: return "Cruiser"
        case .destroyer: return "Destroyer"
        case .fighter: return "Long-range Fighter"
        }
    }
}

/// One squadron (or the flagship with its cap fighters) on one hex.
public struct FleetUnit: Codable, Identifiable, Equatable, Sendable {
    public let id: Int
    public var faction: Faction
    public var type: ShipType
    public var heavy: Bool
    /// Figures left. For the flagship this counts the flagship itself plus its cap fighters.
    public var ships: Int
    public var position: Hex
    public var redAlertMarker: Bool
    /// Under a cloaking device.
    public var cloaked: Bool

    public init(id: Int, faction: Faction, type: ShipType, heavy: Bool = false, at position: Hex) {
        self.id = id
        self.faction = faction
        self.type = type
        self.heavy = type == .flagship ? false : heavy
        self.position = position
        self.redAlertMarker = false
        self.cloaked = false
        self.ships = FleetUnit.startingShips(type, heavy: heavy)
    }

    public static func startingShips(_ type: ShipType, heavy: Bool) -> Int {
        type == .flagship || heavy ? 4 : 3
    }

    public var shipClass: ShipClass { type.shipClass }
    public var startingShips: Int { FleetUnit.startingShips(type, heavy: heavy) }
    public var capFighters: Int { type == .flagship ? max(0, ships - 1) : 0 }

    public var name: String {
        if type == .flagship { return "Flagship" }
        return (heavy ? "Heavy " : "") + type.displayName + " Squadron"
    }

    /// Points the enemy scores for destroying this unit.
    public var victoryPoints: Int {
        switch type {
        case .flagship: return 8
        case .battleship: return heavy ? 7 : 6
        case .cruiser, .destroyer: return heavy ? 4 : 3
        case .fighter: return heavy ? 2 : 1
        }
    }

    /// Purchase points.
    public var cost: Int {
        switch type {
        case .flagship: return 26
        case .battleship: return heavy ? 23 : 18
        case .cruiser: return heavy ? 16 : 11
        case .destroyer: return heavy ? 15 : 10
        case .fighter: return heavy ? 6 : 4
        }
    }

    /// Dice before any reduction, or nil when the target is out of range. Losses never reduce
    /// a unit's dice; the flagship adds one die per cap fighter at close quarters.
    public func dice(atRange r: Int) -> Int? {
        let table = type.diceByRange
        guard r >= 1, r <= table.count else { return nil }
        return table[r - 1] + (r == 1 ? capFighters : 0)
    }
}
