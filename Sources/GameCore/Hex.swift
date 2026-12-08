import Foundation

/// Offset ("odd-r", pointy-top) hex coordinate. Row 0 is the top of the map.
public struct HexCoord: Hashable, Codable, Sendable {
    public var col: Int
    public var row: Int

    public init(_ col: Int, _ row: Int) {
        self.col = col
        self.row = row
    }

    var cube: (x: Int, y: Int, z: Int) {
        let x = col - (row - (row & 1)) / 2
        let z = row
        return (x, -x - z, z)
    }

    /// Horizontal position in hex-widths (used for retreat direction).
    public var xPos: Double { Double(col) + ((row & 1) == 1 ? 0.5 : 0) }

    public func distance(to other: HexCoord) -> Int {
        let a = cube, b = other.cube
        return max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
    }

    public func neighbors() -> [HexCoord] {
        let evenRow = [(1, 0), (0, -1), (-1, -1), (-1, 0), (-1, 1), (0, 1)]
        let oddRow = [(1, 0), (1, -1), (0, -1), (-1, 0), (0, 1), (1, 1)]
        let d = (row & 1) == 0 ? evenRow : oddRow
        return d.map { HexCoord(col + $0.0, row + $0.1) }
    }

    /// Hexes on the straight line from self to other, inclusive.
    public func line(to other: HexCoord) -> [HexCoord] {
        let n = distance(to: other)
        if n == 0 { return [self] }
        let a = cube, b = other.cube
        return (0...n).map { i in
            let t = Double(i) / Double(n)
            let x = Double(a.x) + Double(b.x - a.x) * t + 1e-6
            let y = Double(a.y) + Double(b.y - a.y) * t + 1e-6
            let z = Double(a.z) + Double(b.z - a.z) * t - 2e-6
            return HexCoord.fromRoundedCube(x, y, z)
        }
    }

    static func fromRoundedCube(_ x: Double, _ y: Double, _ z: Double) -> HexCoord {
        var rx = x.rounded(), ry = y.rounded(), rz = z.rounded()
        let dx = abs(rx - x), dy = abs(ry - y), dz = abs(rz - z)
        if dx > dy && dx > dz {
            rx = -ry - rz
        } else if dy > dz {
            ry = -rx - rz
        } else {
            rz = -rx - ry
        }
        let ix = Int(rx), iz = Int(rz)
        return HexCoord(ix + (iz - (iz & 1)) / 2, iz)
    }
}

public enum Sector: String, Codable, CaseIterable, Sendable {
    case left, centre, right

    /// The same section seen from the other end of the table.
    public var mirrored: Sector {
        switch self {
        case .left: return .right
        case .centre: return .centre
        case .right: return .left
        }
    }

    /// Section membership from a player's own side of the table. The top player faces the
    /// other way, so their left section is the bottom player's right section.
    public func contains(_ c: HexCoord, mapWidth width: Int, for side: Side) -> Bool {
        (side.baselineAtTop ? mirrored : self).contains(c, mapWidth: width)
    }

    /// Board sections as seen from the bottom edge. On the 12-wide board the two section lines
    /// run between columns 3|4 and 7|8 on full rows, and through hexes 3 and 7 of the offset
    /// (odd) rows, so those odd-row hexes belong to two sections.
    public func contains(_ c: HexCoord, mapWidth width: Int) -> Bool {
        let third = width / 3
        let col = c.col
        if c.row & 1 == 0 {
            switch self {
            case .left: return col < third
            case .centre: return col >= third && col < 2 * third
            case .right: return col >= 2 * third
            }
        }
        switch self {
        case .left: return col <= third - 1
        case .centre: return col >= third - 1 && col <= 2 * third - 1
        case .right: return col >= 2 * third - 1
        }
    }
}
