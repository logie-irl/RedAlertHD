import Foundation

// MARK: - Order allowances
//
// A played Command card becomes an `OrderPlan`: a list of allowances ("2 units in Left",
// "1 infantry anywhere", "all battlefield units in Centre"). A unit (or the reserve artillery,
// recorded at its target hex) may be ordered if every order issued so far, plus the new one,
// can be fitted to the allowances. The fit is a small bipartite matching, so a unit in a hex
// shared by two sections never wastes an order the player needs elsewhere, and an ordered unit
// is only ever counted once.

public struct OrderAllowance: Codable, Sendable, Equatable {
    public var label: String
    public var sectors: [Sector]? = nil        // nil: anywhere on the battlefield
    public var kinds: [UnitKind]? = nil        // nil: any kind of unit
    public var unitIDs: [Int]? = nil           // only these units (Replacements)
    public var count: Int                      // 99 = every eligible unit
    public var battlefieldOnly = false         // may not order the reserve artillery
    public var artilleryOnly = false           // only the reserve artillery (Artillery Bombard)
    public var fromCard = true                 // false: added by a combat card (Messenger Pigeons)

    public init(label: String, sectors: [Sector]? = nil, kinds: [UnitKind]? = nil, unitIDs: [Int]? = nil,
                count: Int, battlefieldOnly: Bool = false, artilleryOnly: Bool = false, fromCard: Bool = true) {
        self.label = label
        self.sectors = sectors
        self.kinds = kinds
        self.unitIDs = unitIDs
        self.count = count
        self.battlefieldOnly = battlefieldOnly
        self.artilleryOnly = artilleryOnly
        self.fromCard = fromCard
    }
}

/// How ordered units move and battle under the card being resolved.
public enum OrderMode: String, Codable, Sendable {
    case normal
    case stormOfFire       // stay in place, +1 die; units next to an enemy cannot be ordered
    case infantryAssault   // infantry: move 2 and battle, or 3 without battling
    case rushAndRotation   // move up to 6 through friendly units, end next to a friend, no battle
}

/// The orders a played Command card gives this turn.
public struct OrderPlan: Codable, Sendable, Equatable {
    public var card: CommandCard? = nil        // the card being resolved (a Counter Attack's copy)
    public var allowances: [OrderAllowance] = []
    public var mode: OrderMode = .normal
    public var groups: [[Int]]? = nil          // Whistles & Bugle Calls: ordered units must share a group
    public var hqPerUnit = 0                   // Direct From HQ: HQ paid per unit ordered
    public var bonusDice = 0                   // Big Show, Storm of Fire: extra die for ordered units
    public var noHQFromRolls = false           // Direct From HQ
    public var artilleryAttacks = 1            // Artillery Bombard: the reserve artillery fires twice
    public var summary = ""
    public init() {}

    /// Units this plan can order at most (99 = no fixed limit).
    public var totalOrders: Int { min(99, allowances.reduce(0) { $0 + $1.count }) }
    public var unlimited: Bool { allowances.contains { $0.count >= 99 } }

    /// Sections to highlight on the map (all three when any allowance reaches the whole battlefield).
    public var highlightSectors: [Sector] {
        if allowances.contains(where: { $0.sectors == nil && !$0.artilleryOnly }) { return Sector.allCases }
        var out: [Sector] = []
        for a in allowances { for s in a.sectors ?? [] where !out.contains(s) { out.append(s) } }
        return Sector.allCases.filter { out.contains($0) }
    }
}

/// One order already issued this turn: the unit (or artillery pseudo-unit), where it stood when
/// ordered, and its kind (artillery has none).
public struct OrderEntry: Codable, Sendable, Equatable {
    public var id: Int
    public var hex: HexCoord
    public var kind: UnitKind?
}

extension GameEngine {

    static func fits(_ a: OrderAllowance, id: Int, hex: HexCoord, kind: UnitKind?, side: Side, mapWidth: Int) -> Bool {
        let artillery = id < 0
        if artillery && a.battlefieldOnly { return false }
        if !artillery && a.artilleryOnly { return false }
        if let ks = a.kinds {
            guard let k = kind, ks.contains(k) else { return false }
        }
        if let ids = a.unitIDs, !ids.contains(id) { return false }
        if let secs = a.sectors, !secs.contains(where: { $0.contains(hex, mapWidth: mapWidth, for: side) }) { return false }
        return true
    }

    /// Whether every entry can be given its own place in the allowances (capacitated matching).
    static func assignable(_ entries: [OrderEntry], _ allowances: [OrderAllowance], side: Side, mapWidth: Int) -> Bool {
        let n = entries.count, m = allowances.count
        guard n > 0 else { return true }
        guard m > 0 else { return false }
        var table = [[Bool]](repeating: [Bool](repeating: false, count: m), count: n)
        for e in 0..<n {
            for a in 0..<m {
                table[e][a] = fits(allowances[a], id: entries[e].id, hex: entries[e].hex, kind: entries[e].kind,
                                   side: side, mapWidth: mapWidth)
            }
            if !table[e].contains(true) { return false }
        }
        var assigned = [Int](repeating: -1, count: n)
        var load = [Int](repeating: 0, count: m)
        var seen = Set<Int>()
        func place(_ e: Int) -> Bool {
            for a in 0..<m where table[e][a] && !seen.contains(a) {
                seen.insert(a)
                if load[a] < allowances[a].count {
                    assigned[e] = a
                    load[a] += 1
                    return true
                }
                for o in 0..<n where o != e && assigned[o] == a {
                    assigned[o] = -1
                    load[a] -= 1
                    if place(o) {
                        assigned[e] = a
                        load[a] += 1
                        return true
                    }
                    assigned[o] = a
                    load[a] += 1
                }
            }
            return false
        }
        for e in 0..<n {
            seen = []
            if !place(e) { return false }
        }
        return true
    }

    /// Whether a new order for this unit (or, for a negative id, the reserve artillery firing at
    /// `hex`) fits the card in play alongside the orders already given.
    public static func canOrder(id: Int, at hex: HexCoord, kind: UnitKind?, in s: GameState) -> Bool {
        guard s.phase == .act, s.activeCard != nil, !s.ordered.contains(id) else { return false }
        let plan = s.orderPlan
        let side = s.activeSide
        if id >= 0 {
            guard let u = s.unit(id), u.side == side else { return false }
            if plan.mode == .stormOfFire && !adjacentEnemies(of: u, in: s).isEmpty { return false }
            if plan.mode == .rushAndRotation && u.kind != .infantry && u.kind != .machineGun && u.kind != .mortar { return false }
            if let groups = plan.groups {
                let ids = s.orderEntries.map(\.id).filter { $0 >= 0 } + [id]
                guard groups.contains(where: { g in ids.allSatisfy { g.contains($0) } }) else { return false }
            }
            if plan.hqPerUnit > 0 && s.hqCount(side) < plan.hqPerUnit { return false }
        }
        let entries = s.orderEntries + [OrderEntry(id: id, hex: hex, kind: kind)]
        return assignable(entries, plan.allowances, side: side, mapWidth: s.map.width)
    }

    /// Record an order (for a unit, at its current hex). Direct From HQ charges its HQ here.
    static func order(_ id: Int, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard !s.ordered.contains(id), let u = s.unit(id) else { return }
        // A tank the scenario orders every turn does not use up one of the card's orders.
        if u.tank?.alwaysOrdered == true {
            s.ordered.insert(id)
            e.append(.unitOrdered(id: id))
            return
        }
        s.orderEntries.append(OrderEntry(id: id, hex: u.position, kind: u.kind))
        s.ordered.insert(id)
        if s.orderPlan.hqPerUnit > 0 {
            s.hq[u.side, default: 0] -= s.orderPlan.hqPerUnit
            e.append(.hqSpent(side: u.side, amount: s.orderPlan.hqPerUnit))
        }
        e.append(.unitOrdered(id: id))
    }

    /// Connected groups of a side's units (hexes adjacent to each other), for Whistles & Bugle Calls.
    static func connectedGroups(of side: Side, in s: GameState) -> [[Int]] {
        let mine = s.units.filter { $0.side == side }
        var seen = Set<Int>()
        var groups: [[Int]] = []
        for u in mine where !seen.contains(u.id) {
            var group: [Int] = []
            var stack = [u]
            seen.insert(u.id)
            while let x = stack.popLast() {
                group.append(x.id)
                for y in mine where !seen.contains(y.id) && y.position.distance(to: x.position) == 1 {
                    seen.insert(y.id)
                    stack.append(y)
                }
            }
            groups.append(group.sorted())
        }
        return groups
    }

    /// The allowances a Section card gives.
    static func sectionAllowances(_ c: CommandCard) -> [OrderAllowance] {
        if c.perSector {
            return c.sectors.map {
                OrderAllowance(label: "\(c.count) in \($0.displayName)", sectors: [$0], count: c.count, battlefieldOnly: c.battlefieldOnly)
            }
        }
        let named = c.sectors.map(\.displayName).joined(separator: " & ")
        return [OrderAllowance(label: c.ordersAll ? "All in \(named)" : "\(c.count) in \(named)",
                               sectors: c.sectors, count: c.count, battlefieldOnly: c.battlefieldOnly)]
    }
}

public extension Sector {
    var displayName: String {
        switch self {
        case .left: return "Left"
        case .centre: return "Centre"
        case .right: return "Right"
        }
    }
}
