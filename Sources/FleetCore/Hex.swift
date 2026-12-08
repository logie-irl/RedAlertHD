import Foundation

/// Offset ("odd-r", pointy-top) hex coordinate. Row 0 is the top of the star-field.
public struct Hex: Hashable, Codable, Sendable, CustomStringConvertible {
    public var col: Int
    public var row: Int

    public init(_ col: Int, _ row: Int) {
        self.col = col
        self.row = row
    }

    public var description: String { "(\(col),\(row))" }

    var cube: (x: Int, y: Int, z: Int) {
        let x = col - (row - (row & 1)) / 2
        let z = row
        return (x, -x - z, z)
    }

    /// Horizontal position in hex-widths.
    public var xPos: Double { Double(col) + ((row & 1) == 1 ? 0.5 : 0) }

    public func distance(to other: Hex) -> Int {
        let a = cube, b = other.cube
        return max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
    }

    public func neighbors() -> [Hex] {
        let evenRow = [(1, 0), (0, -1), (-1, -1), (-1, 0), (-1, 1), (0, 1)]
        let oddRow = [(1, 0), (1, -1), (0, -1), (-1, 0), (0, 1), (1, 1)]
        let d = (row & 1) == 0 ? evenRow : oddRow
        return d.map { Hex(col + $0.0, row + $0.1) }
    }

    /// The hexes strictly between two hexes, on the centre-to-centre line pushed slightly to one
    /// side. Where the line runs along a hex edge the two signs of `nudge` give the hexes on
    /// either side of it; elsewhere both give the same hexes.
    func between(_ other: Hex, nudge: Double) -> [Hex] {
        let n = distance(to: other)
        guard n > 1 else { return [] }
        let a = cube, b = other.cube
        var out: [Hex] = []
        for i in 1..<n {
            let t = Double(i) / Double(n)
            // Unequal pushes on the three axes, so a point exactly on an edge always falls the
            // same way for one sign and the opposite way for the other.
            let x = Double(a.x) + Double(b.x - a.x) * t + nudge
            let y = Double(a.y) + Double(b.y - a.y) * t + 2 * nudge
            let z = Double(a.z) + Double(b.z - a.z) * t - 3 * nudge
            out.append(Hex.rounded(x, y, z))
        }
        return out
    }

    static func rounded(_ x: Double, _ y: Double, _ z: Double) -> Hex {
        var rx = x.rounded(), ry = y.rounded(), rz = z.rounded()
        let dx = abs(rx - x), dy = abs(ry - y), dz = abs(rz - z)
        if dx > dy && dx > dz {
            rx = -ry - rz
        } else if dy > dz {
            ry = -rx - rz
        } else {
            rz = -rx - ry
        }
        _ = ry
        let ix = Int(rx), iz = Int(rz)
        return Hex(ix + (iz - (iz & 1)) / 2, iz)
    }
}

public enum Sector: String, Codable, CaseIterable, Sendable {
    case left, centre, right

    /// The same sector seen from the other side of the table.
    public var mirrored: Sector {
        switch self {
        case .left: return .right
        case .centre: return .centre
        case .right: return .left
        }
    }
}

/// Things that sit on a hex of the star-field (rulebook p.29–31).
public enum Feature: String, Codable, Sendable {
    case asteroid, planet, debris
}

/// The star-field: 13 hexes wide by 11 deep. Every other row is half a hex shorter at each end;
/// those side half-hexes are not part of the battlefield (rulebook p.6).
public struct Board: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var features: [Hex: Feature]

    public init(width: Int = 13, height: Int = 11, features: [Hex: Feature] = [:]) {
        self.width = width
        self.height = height
        self.features = features
    }

    public func rowWidth(_ row: Int) -> Int { (row & 1) == 0 ? width : width - 1 }

    public func contains(_ h: Hex) -> Bool {
        h.row >= 0 && h.row < height && h.col >= 0 && h.col < rowWidth(h.row)
    }

    public var allHexes: [Hex] {
        var out: [Hex] = []
        for row in 0..<height {
            for col in 0..<rowWidth(row) { out.append(Hex(col, row)) }
        }
        return out
    }

    public func feature(at h: Hex) -> Feature? { features[h] }

    /// Sectors as seen from the bottom edge. The two dotted lines run through hexes 4 and 8 of
    /// the full rows, so those hexes belong to a wing and to the centre; on the short rows the
    /// lines fall between hexes.
    public func sectorsFromBottom(of h: Hex) -> [Sector] {
        let a = (width - 1) / 3
        let b = width - 1 - a
        var out: [Sector] = []
        if (h.row & 1) == 0 {
            if h.col <= a { out.append(.left) }
            if h.col >= a && h.col <= b { out.append(.centre) }
            if h.col >= b { out.append(.right) }
        } else {
            if h.col < a { out.append(.left) }
            if h.col >= a && h.col < b { out.append(.centre) }
            if h.col >= b { out.append(.right) }
        }
        return out
    }

    /// Sectors from a faction's own side of the table.
    public func sectors(of h: Hex, for faction: Faction) -> [Sector] {
        let s = sectorsFromBottom(of: h)
        return faction.baselineAtTop ? s.map { $0.mirrored } : s
    }

    public func baselineRow(for faction: Faction) -> Int { faction.baselineAtTop ? 0 : height - 1 }

    /// Every planet hex joined to this one: adjacent planet hexes form one planet group.
    public func planetGroup(containing h: Hex) -> Set<Hex> {
        guard features[h] == .planet else { return [] }
        var seen: Set<Hex> = [h]
        var frontier = [h]
        while let cur = frontier.popLast() {
            for n in cur.neighbors() where features[n] == .planet && !seen.contains(n) {
                seen.insert(n)
                frontier.append(n)
            }
        }
        return seen
    }

    public func samePlanet(_ a: Hex, _ b: Hex) -> Bool {
        features[a] == .planet && planetGroup(containing: a).contains(b)
    }
}
