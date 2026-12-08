import Foundation

/// Ties a battle to the campaign it is being fought for, so its result can move the front.
public struct CampaignLink: Codable, Equatable, Sendable {
    public var name: String
    public var sector: Int
    public init(name: String, sector: Int) { self.name = name; self.sector = sector }
}

/// Where a campaign stands. The sectors form a map: lanes side by side, columns one behind the
/// other from the start line to the final objectives. The player may attack any sector in the first
/// column, or any that touches one already held. A win takes the sector. A loss brings a
/// counter-attack that retakes the most advanced held sector beside it, so the front moves back;
/// a loss never ends the campaign. The campaign is won when a sector in the last column is held.
///
/// This is the game's own framework for linking battles; it changes nothing inside a battle
/// beyond the HQ tokens a side starts with.
public struct CampaignProgress: Codable, Equatable, Sendable {
    public struct BattleResult: Codable, Equatable, Sendable {
        public var sector: Int
        public var won: Bool
        public var medalsFor: Int
        public var medalsAgainst: Int
        public var seed: UInt64
        /// The held sector given up to the counter-attack after a defeat.
        public var lost: Int? = nil
    }

    public var name: String
    public var side: Side
    public var length: Int
    public var rows: Int
    public var held: [Int] = []
    public var streak = 0
    public var results: [BattleResult] = []

    public init(name: String, side: Side, length: Int) {
        self.name = name
        self.side = side
        self.length = max(1, length)
        self.rows = Self.lanes(for: length)
    }

    /// Lanes on the map for a campaign of this many battles.
    public static func lanes(for length: Int) -> Int { length <= 3 ? 1 : (length <= 8 ? 2 : (length <= 15 ? 3 : 4)) }

    public var columns: Int { (length + rows - 1) / rows }
    public func column(of sector: Int) -> Int { sector / rows }
    public func lane(of sector: Int) -> Int { sector % rows }

    /// Sectors that share a border with this one.
    public func neighbours(of sector: Int) -> [Int] {
        var out: [Int] = []
        if lane(of: sector) > 0 { out.append(sector - 1) }
        if lane(of: sector) < rows - 1 { out.append(sector + 1) }
        out.append(sector - rows)
        out.append(sector + rows)
        return out.filter { $0 >= 0 && $0 < length }
    }

    public func holds(_ sector: Int) -> Bool { held.contains(sector) }

    public func canAttack(_ sector: Int) -> Bool {
        guard !isWon, sector >= 0, sector < length, !holds(sector) else { return false }
        return column(of: sector) == 0 || neighbours(of: sector).contains(where: holds)
    }

    /// Every sector open to attack now, nearest the start first.
    public var targets: [Int] { (0..<length).filter(canAttack) }

    public var isWon: Bool { held.contains { column(of: $0) == columns - 1 } }
    public var battlesFought: Int { results.count }
    public var victories: Int { results.filter(\.won).count }
    public var defeats: Int { results.count - victories }
    public var medalsFor: Int { results.reduce(0) { $0 + $1.medalsFor } }
    public var medalsAgainst: Int { results.reduce(0) { $0 + $1.medalsAgainst } }

    /// Extra HQ tokens for an attack on this sector: 2 for coming off a victory, and 1 for each
    /// held sector beside it after the first (an attack supported from two sides). Never more than 4.
    public func hqBonus(for sector: Int) -> Int {
        let support = neighbours(of: sector).filter(holds).count
        return min(4, (streak > 0 ? 2 : 0) + max(0, support - 1))
    }

    /// Enter a finished battle. Returns false, and changes nothing, when the sector was not open to
    /// attack or the battle has been entered already (a finished save opened twice).
    @discardableResult
    public mutating func record(sector: Int, won: Bool, medalsFor: Int, medalsAgainst: Int, seed: UInt64) -> Bool {
        guard canAttack(sector) else { return false }
        guard !results.contains(where: { $0.seed == seed && $0.sector == sector }) else { return false }
        var result = BattleResult(sector: sector, won: won, medalsFor: medalsFor, medalsAgainst: medalsAgainst, seed: seed)
        if won {
            held.append(sector)
            held.sort()
            streak += 1
        } else {
            streak = 0
            // The counter-attack falls on the most advanced held sector beside the one attacked.
            let beside = neighbours(of: sector).filter(holds)
            if let gone = beside.max(by: { (column(of: $0), $0) < (column(of: $1), $1) }) {
                held.removeAll { $0 == gone }
                result.lost = gone
            }
        }
        results.append(result)
        return true
    }

    /// A verdict on a finished campaign: fewer lost battles is better.
    public var verdict: String {
        guard isWon else { return "In progress" }
        switch defeats {
        case 0: return "A flawless advance"
        case 1...2: return "A hard-won victory"
        case 3...5: return "A costly victory"
        default: return "A victory of attrition"
        }
    }
}
