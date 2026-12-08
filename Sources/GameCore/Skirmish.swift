import Foundation

/// Choices for a generated battle.
public struct SkirmishOptions: Codable, Sendable, Equatable {
    public enum Size: String, Codable, CaseIterable, Sendable {
        case small, medium, large
        public var displayName: String { rawValue.capitalized }
        public var units: Int { self == .small ? 6 : (self == .medium ? 9 : 12) }
    }
    public enum Ground: String, Codable, CaseIterable, Sendable {
        case open, wooded, village, shellTorn
        public var displayName: String {
            switch self {
            case .open: return "Open country"
            case .wooded: return "Woodland"
            case .village: return "Village"
            case .shellTorn: return "Shell-torn"
            }
        }
    }
    public var size: Size = .medium
    public var ground: Ground = .open
    public var year = 1916
    public var french = false          // the French hold the lower edge instead of the British
    public var canadian = false        // the Canadian Corps holds it (ignored when `french` is set)
    public var tanks = false
    public var objectives = true       // ground in the middle worth a medal to whoever stands on it
    public var personnel = false       // each side adds special personnel of its choice at set-up
    public init() {}
}

/// Builds an original battlefield from a few choices. The same options and seed always give the
/// same battle. Nothing here comes from a published scenario.
public enum Skirmish {
    public static func make(_ o: SkirmishOptions, seed: UInt64) -> ScenarioDefinition {
        var rng = SeededRNG(seed: seed == 0 ? 1 : seed)
        func pick(_ n: Int) -> Int { Int(rng.next() % UInt64(max(1, n))) }
        var grid = Array(repeating: Array(repeating: Character("."), count: 12), count: 11)
        func length(_ row: Int) -> Int { row % 2 == 0 ? 12 : 11 }

        // The two front lines, from 1915 on: a trench each, with gaps, and wire out in front.
        let dugIn = o.year >= 1915
        if dugIn {
            for row in [1, 9] {
                for col in 0..<length(row) where pick(8) != 0 { grid[row][col] = "t" }
            }
            for row in [3, 7] {
                for col in 0..<length(row) where pick(3) == 0 { grid[row][col] = "w" }
            }
        }
        // The ground between.
        func scatter(_ code: Character, _ count: Int, rows: ClosedRange<Int> = 3...7) {
            var placed = 0, tries = 0
            while placed < count && tries < 200 {
                tries += 1
                let row = rows.lowerBound + pick(rows.count), col = pick(length(row))
                if grid[row][col] == "." { grid[row][col] = code; placed += 1 }
            }
        }
        switch o.ground {
        case .open: scatter("f", 3); scatter("h", 3)
        case .wooded: scatter("f", 11); scatter("h", 2)
        case .village: scatter("b", 5, rows: 4...6); scatter("f", 3); scatter(o.year >= 1916 ? "r" : "b", 2, rows: 4...6)
        case .shellTorn: scatter("o", 10); scatter("r", 3); scatter("f", 1)
        }
        if o.year >= 1917 && o.ground != .shellTorn { scatter("o", 4) }

        // The armies: support weapons and the rest infantry, laid out along the front line.
        var units: [UnitPlacement] = []
        func deploy(_ side: Side) {
            let n = o.size.units
            let guns = o.size == .large ? 2 : 1
            let mortars = o.size == .small ? 0 : (o.size == .large ? 2 : 1)
            var armour = 0, fieldGuns = 0
            if o.tanks && o.year >= 1916 {
                let wanted = o.size == .large ? 2 : 1
                // The Germans had no tanks of their own until 1918; before that they bring field guns up instead.
                if side == .german && o.year < 1918 { fieldGuns = wanted } else { armour = wanted }
            }
            let front = side == .british ? 9 : 1, rear = side == .british ? 10 : 0, support = side == .british ? 8 : 2
            var kinds: [UnitKind] = Array(repeating: .machineGun, count: guns) + Array(repeating: .mortar, count: mortars)
            kinds += Array(repeating: .infantry, count: max(0, n - kinds.count - armour - fieldGuns))
            // Up to eight units hold the front line; the rest stand in support just ahead of it.
            let inFront = Array(kinds.prefix(8)), behind = Array(kinds.dropFirst(8))
            for (row, group) in [(front, inFront), (support, behind)] {
                for (i, kind) in group.enumerated() {
                    let col = min(length(row) - 1, Int((Double(i) + 0.5) * Double(length(row)) / Double(group.count)))
                    units.append(UnitPlacement(side: side, kind: kind, col: col, row: row))
                }
            }
            let heavy = armour + fieldGuns
            for i in 0..<heavy {
                let col = min(11, Int((Double(i) + 0.5) * 12.0 / Double(heavy)))
                if i < armour {
                    let model: TankModel
                    if side == .german { model = .a7v }
                    else if o.french { model = .schneider }
                    else { model = o.year == 1916 ? (i == 0 ? .markIMale : .markIFemale) : (i == 0 ? .markIVMale : .markIVFemale) }
                    units.append(.tank(model, side: side, col: col, row: rear))
                } else {
                    units.append(UnitPlacement(side: side, kind: .fieldArtillery, col: col, row: rear))
                }
            }
        }
        deploy(.british)
        deploy(.german)

        let army = o.french ? "French" : (o.canadian ? "Canadian" : "British")
        var sc = ScenarioDefinition(
            name: "Skirmish: \(o.ground.displayName), \(o.year)",
            introduction: "A \(o.size.rawValue) action between the \(army) and German armies somewhere on the Western Front.",
            objectives: [], width: 12, height: 11, rows: grid.map { String($0) }, units: units,
            handSize: o.size == .small ? 4 : (o.size == .medium ? 5 : 6),
            medalsToWin: o.size == .small ? 4 : (o.size == .medium ? 6 : 7), firstSide: .british)
        let assets = SideAssets(commandCards: sc.handSize, combatCards: o.size == .small ? 2 : 3,
                                hq: o.size == .small ? 6 : (o.size == .medium ? 8 : 10),
                                artillery: o.size == .small ? 2 : (o.size == .medium ? 3 : 4))
        sc.british = assets
        sc.german = assets
        sc.id = "skirmish"
        sc.campaign = "Skirmish"
        sc.date = String(o.year)
        sc.source = "Generated by the game"
        sc.rollForFirstPlayer = true
        if o.french {
            sc.nations = ["british": .french]
            sc.britishName = "French"
        } else if o.canadian {
            sc.nations = ["british": .canadian]
            sc.britishName = "Canadian"
        }
        if o.year >= 1916 {
            sc.noMansLandRows = [4, 5, 6]
            sc.shellingSide = .british
        }
        sc.objectives = ["First to \(sc.medalsToWin) Victory Medals wins.", "1 medal for each soldier unit eliminated; a tank is worth 2."]
        var special = ["Both sides roll for the first move."]

        // Ground worth holding: one hex in each part of the middle, a feature where there is one.
        // (Chosen last, so the same seed gives the same ground with or without objectives.)
        if o.objectives {
            let bands: [(String, ClosedRange<Int>)] = o.size == .small ? [("Centre", 4...7)]
                : (o.size == .medium ? [("West", 1...4), ("East", 7...10)] : [("West", 0...3), ("Centre", 4...7), ("East", 8...10)])
            var chosen: [MedalObjective] = []
            for (where_, cols) in bands {
                var features: [(HexCoord, Character)] = [], open: [(HexCoord, Character)] = []
                for row in 4...6 {
                    for col in cols where col < length(row) {
                        let code = grid[row][col]
                        if "bhfr".contains(code) { features.append((HexCoord(col, row), code)) }
                        else if code == "." { open.append((HexCoord(col, row), code)) }
                    }
                }
                let pool = features.isEmpty ? open : features
                guard !pool.isEmpty else { continue }
                let (hex, code) = pool[pick(pool.count)]
                let noun: String
                switch code {
                case "b": noun = "Farm"
                case "h": noun = "Knoll"
                case "f": noun = "Copse"
                case "r": noun = "Ruins"
                default: noun = "Crossroads"
                }
                chosen.append(MedalObjective(name: "\(where_) \(noun)", hexes: [hex]))
            }
            if !chosen.isEmpty {
                sc.medalObjectives = chosen
                sc.objectives.append("1 medal for each of \(chosen.map(\.name).joined(separator: ", ")) while one of your units stands on it.")
            }
        }
        // Special personnel: each side picks its own at set-up, from what its army has.
        if o.personnel {
            let count = o.size == .small ? 1 : (o.size == .medium ? 2 : 3)
            sc.bomberPlacement = Side.allCases.map { side in
                BomberPlacement(side: side, count: count, allowed: Specialist.available(to: sc.nation(of: side)))
            }
            special.append("Each side adds \(count) special personnel of its choice before the battle.")
        }
        sc.specialRules = special
        return sc
    }
}
