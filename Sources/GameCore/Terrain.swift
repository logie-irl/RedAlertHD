import Foundation

public struct TerrainRules: Sendable, Equatable {
    public var stopsMovement: Bool          // entering ends the unit's move
    public var attackerPenalty: Int         // dice lost by a unit that entered this hex this turn
    public var ignoreSoldiersRanged: Int    // soldier symbols the defender ignores vs ranged fire
    public var ignoreSoldiersClose: Int     // ... vs close combat
    public var ignoreFlagsRanged: Int
    public var ignoreFlagsClose: Int
    public var blocksLOS: Bool              // blocks LOS when it lies between firer and target
    public var standard: Bool               // false = custom terrain not in the base game
    public var elevated = false             // hills: see the hill line-of-sight rules
    public var moveCost: Int { 1 }
}

/// Terrain tiles. Wire and shell craters are tokens placed on top of a tile (see `BattleMap`).
/// Values follow the base-game rulebook terrain section (pages 30-34).
public enum Terrain: String, Codable, CaseIterable, Sendable {
    case open, trench, communicationTrench, wire, crater, woods, hills, building, ruins, bunker, road
    case mineCrater, sunkenLane, fortifiedBuilding
    case waterway, river, bridge, footbridge      // Tanks Expansion: fordable water, impassable water, crossings
    case church, stream                           // French Army Expansion

    public var displayName: String {
        switch self {
        case .open: return "Countryside"
        case .trench: return "Trench"
        case .communicationTrench: return "Communication trench"
        case .wire: return "Barbed wire"
        case .crater: return "Shell crater"
        case .woods: return "Forest"
        case .hills: return "Hill"
        case .building: return "Buildings"
        case .ruins: return "Building rubble"
        case .bunker: return "Bunker"
        case .road: return "Road (custom)"
        case .mineCrater: return "Mine crater"
        case .sunkenLane: return "Sunken lane"
        case .fortifiedBuilding: return "Fortified buildings"
        case .waterway: return "Waterway (fordable)"
        case .river: return "Waterway (impassable)"
        case .bridge: return "Bridge"
        case .footbridge: return "Footbridge"
        case .church: return "Church"
        case .stream: return "Stream (fordable)"
        }
    }

    public var rules: TerrainRules {
        func r(_ stop: Bool, _ pen: Int, _ sr: Int, _ sc: Int, _ fr: Int, _ fc: Int, _ los: Bool, std: Bool = true) -> TerrainRules {
            TerrainRules(stopsMovement: stop, attackerPenalty: pen, ignoreSoldiersRanged: sr, ignoreSoldiersClose: sc,
                         ignoreFlagsRanged: fr, ignoreFlagsClose: fc, blocksLOS: los, standard: std)
        }
        switch self {
        case .open:                return r(false, 0, 0, 0, 0, 0, false)
        case .trench:              return r(false, 0, 2, 1, 2, 1, false)
        case .communicationTrench: return r(false, 0, 2, 1, 2, 1, false, std: false)   // ⚠ treated as trench
        case .wire:                return r(true, 0, 0, 0, 0, 0, false)                // legacy: wire token on countryside
        case .crater:              return r(false, 0, 1, 1, 1, 1, false)                // legacy: crater token on countryside
        case .woods:               return r(true, 1, 1, 1, 0, 0, true)
        case .hills:
            var h = r(false, 0, 1, 1, 0, 0, false)
            h.elevated = true
            return h
        case .building:            return r(true, 1, 1, 1, 1, 1, true)
        case .ruins:               return r(true, 0, 1, 1, 1, 1, true)
        // French Army rulebook p.15: 2 Soldiers at range, 1 in close combat, every Flag; blocks sight.
        case .bunker:              return r(true, 1, 2, 1, 99, 99, true)
        case .road:                return r(false, 0, 0, 0, 0, 0, false, std: false)
        case .mineCrater:          return r(true, 0, 1, 1, 1, 1, false)
        // Scenario terrain (rulebook scenario notes).
        case .sunkenLane:          return r(false, 0, 1, 1, 1, 1, false)                // Hawthorn Ridge
        case .fortifiedBuilding:   return r(true, 1, 2, 2, 2, 2, true)                 // La Boisselle, Mametz
        // Tanks rulebook pp. 18-19. A soldier unit that fords must stop and may not battle from the water.
        case .waterway:            return r(true, 0, 0, 0, 0, 0, false)
        case .river:               return r(true, 0, 0, 0, 0, 0, false)
        case .bridge, .footbridge: return r(false, 0, 0, 0, 0, 0, false)
        // French Army rulebook p.15: a church is a building that lets its garrison ignore 2 Flags.
        case .church:              return r(true, 1, 1, 1, 2, 2, true)
        // A scenario stream: ford it and stop, no cover, but (unlike a canal) the unit may still battle.
        case .stream:              return r(true, 0, 0, 0, 0, 0, false)
        }
    }

    /// Terrain on which a 3-or-more On Target artillery hit leaves a shell crater token.
    public var takesShellCrater: Bool {
        switch self {
        case .ruins, .mineCrater, .crater, .building, .fortifiedBuilding: return false
        case .waterway, .river, .bridge, .footbridge, .stream, .church, .bunker: return false
        default: return true
        }
    }
}

public extension Terrain {
    /// Ground this kind of unit can never enter. Nobody crosses impassable water; tanks and field
    /// guns cannot ford and are too heavy for a footbridge.
    func isImpassable(for kind: UnitKind) -> Bool {
        switch self {
        case .river: return true
        case .waterway, .footbridge, .stream: return kind == .tank || kind == .fieldArtillery
        default: return false
        }
    }
}

public struct BattleMap: Codable, Sendable {
    public let width: Int
    public let height: Int
    public var cells: [Terrain]
    /// Wire tokens. A unit entering must stop; a unit on wire has no terrain protection.
    public var wire: Set<HexCoord> = []
    /// Shell crater tokens. Protection becomes that of a shell crater; movement and sight keep the tile's rules.
    public var craters: Set<HexCoord> = []
    /// Fortified position tokens (optional so older saves load). Their protection adds to the hex's own.
    public var fortified: Set<HexCoord>? = nil
    /// How far a road or bridge is turned from running up the board, in steps of 30 degrees clockwise
    /// (0 to 5). Appearance only; optional so older saves load.
    public var rotations: [HexCoord: Int]? = nil

    public func rotation(at c: HexCoord) -> Int { rotations?[c] ?? 0 }

    public func isFortified(_ c: HexCoord) -> Bool { fortified?.contains(c) ?? false }

    public init(width: Int, height: Int, cells: [Terrain], wire: Set<HexCoord> = [], craters: Set<HexCoord> = []) {
        self.width = width
        self.height = height
        self.cells = cells
        self.wire = wire
        self.craters = craters
    }

    /// Offset (odd) rows are half a hex to the right, so their last hex is a half-hex on the board
    /// edge. Half-hexes are not part of the battlefield: no unit may enter them.
    public func rowLength(_ row: Int) -> Int { row & 1 == 1 ? width - 1 : width }

    public func contains(_ c: HexCoord) -> Bool {
        c.row >= 0 && c.row < height && c.col >= 0 && c.col < rowLength(c.row)
    }

    /// The tile at a hex (tokens not included).
    public func terrain(at c: HexCoord) -> Terrain {
        guard c.row >= 0 && c.row < height && c.col >= 0 && c.col < width else { return .open }
        return cells[c.row * width + c.col]
    }

    public mutating func setTerrain(_ t: Terrain, at c: HexCoord) {
        guard c.row >= 0 && c.row < height && c.col >= 0 && c.col < width else { return }
        cells[c.row * width + c.col] = t
    }

    public func hasWire(_ c: HexCoord) -> Bool { wire.contains(c) || terrain(at: c) == .wire }
    public func hasCrater(_ c: HexCoord) -> Bool { craters.contains(c) || terrain(at: c) == .crater }

    /// The rules in force at a hex once tokens are applied.
    public func rules(at c: HexCoord) -> TerrainRules {
        var r = terrain(at: c).rules
        if hasCrater(c) {
            let k = Terrain.crater.rules
            r.ignoreSoldiersRanged = k.ignoreSoldiersRanged
            r.ignoreSoldiersClose = k.ignoreSoldiersClose
            r.ignoreFlagsRanged = k.ignoreFlagsRanged
            r.ignoreFlagsClose = k.ignoreFlagsClose
        }
        if hasWire(c) {
            r.stopsMovement = true
            r.ignoreSoldiersRanged = 0
            r.ignoreSoldiersClose = 0
            r.ignoreFlagsRanged = 0
            r.ignoreFlagsClose = 0
        }
        if isFortified(c) {
            // Sandbagged position: one more Soldier and one more Flag ignored, on top of the terrain.
            r.ignoreSoldiersRanged += 1
            r.ignoreSoldiersClose += 1
            if r.ignoreFlagsRanged < 99 { r.ignoreFlagsRanged += 1 }
            if r.ignoreFlagsClose < 99 { r.ignoreFlagsClose += 1 }
        }
        return r
    }

    /// Short description of a hex including tokens, e.g. "Trench + wire".
    public func describe(_ c: HexCoord) -> String {
        var s = terrain(at: c).displayName
        if craters.contains(c) { s += " + shell crater" }
        if isFortified(c) { s += " + fortified position" }
        if wire.contains(c) { s += " + wire" }
        return s
    }

    public var allCoords: [HexCoord] {
        (0..<height).flatMap { r in (0..<rowLength(r)).map { HexCoord($0, r) } }
    }

    /// Board-edge half-hexes (drawn, never played): left and right ends of each offset row.
    public var halfHexes: [HexCoord] {
        (0..<height).filter { $0 & 1 == 1 }.flatMap { [HexCoord(-1, $0), HexCoord(width - 1, $0)] }
    }
}
