import Foundation

/// A hex that awards a Victory Medal while (temporary) or once (permanent) occupied.
public struct ObjectiveHex: Codable, Sendable, Equatable {
    public var name: String
    public var col: Int
    public var row: Int
    public var side: Side?        // nil = either side may claim it
    public var permanent: Bool
    public var coord: HexCoord { HexCoord(col, row) }
}

public struct UnitPlacement: Codable, Sendable {
    public var side: Side
    public var kind: UnitKind
    public var col: Int
    public var row: Int
    public var strength: Int?
    public var bomber: Bool? = nil     // infantry unit with a Special Personnel Bomber figure
    public var tank: TankModel? = nil  // Tanks Expansion: which tank this is (kind must be .tank)
    public var specialist: Specialist? = nil   // special personnel assigned on the scenario map
    public var tokens: Int? = nil              // tanks: tank tokens at set-up, when the scenario changes them
    public var captured: Bool? = nil           // tanks: a captured tank fighting for the other side
    public var immobile: Bool? = nil           // tanks: bogged for the whole battle (may not move or recover)
    public var alwaysOrdered: Bool? = nil      // tanks: ordered every turn on top of the command card
    public var tokenMedals: Bool? = nil        // tanks: each token knocked off gives the opponent a medal

    public init(side: Side, kind: UnitKind, col: Int, row: Int, strength: Int? = nil, bomber: Bool? = nil) {
        self.side = side
        self.kind = kind
        self.col = col
        self.row = row
        self.strength = strength
        self.bomber = bomber
    }

    /// A tank of the given model with its full set of tokens.
    public static func tank(_ model: TankModel, side: Side, col: Int, row: Int) -> UnitPlacement {
        var p = UnitPlacement(side: side, kind: .tank, col: col, row: row)
        p.tank = model
        return p
    }
}

/// A scenario as stored on disk (JSON). The built-in demo is original content; scenarios
/// transcribed from a rulebook the user owns are loaded from a local folder and never committed.
public struct ScenarioDefinition: Codable, Sendable {
    public var name: String
    public var introduction: String
    public var objectives: [String]
    public var width: Int
    public var height: Int
    /// One string per row; each character is a terrain code from `legend`.
    public var rows: [String]
    public var units: [UnitPlacement]
    public var handSize: Int
    public var medalsToWin: Int
    public var firstSide: Side
    public var startingHQ: Int? = nil
    public var objectiveHexes: [ObjectiveHex]? = nil
    public var startingCombatCards: Int? = nil   // default 2 each
    public var combatHandLimit: Int? = nil       // maximum Combat cards in hand (default 5)

    // Rulebook scenario format (all optional so older files still load).
    public var id: String? = nil
    public var number: Int? = nil                // order in the scenario book
    public var campaign: String? = nil           // e.g. "Loos 1915"
    public var date: String? = nil
    public var source: String? = nil             // where the layout came from
    public var british: SideAssets? = nil
    public var german: SideAssets? = nil
    public var wire: [HexCoord]? = nil
    public var craters: [HexCoord]? = nil
    public var medalObjectives: [MedalObjective]? = nil
    public var noMansLandRows: [Int]? = nil
    public var shellingSide: Side? = nil         // who rolls the No-Man's-Land shelling
    public var breakthroughSide: Side? = nil
    public var timePressureSide: Side? = nil
    public var observation: ObservationRule? = nil
    public var rollForFirstPlayer: Bool? = nil   // both roll 2 targeting dice; highest moves first
    public var bomberPlacement: [BomberPlacement]? = nil
    /// Fortified position tokens: a unit there ignores 1 more Soldier and 1 more Flag.
    public var fortified: [HexCoord]? = nil
    /// Which army sits in each seat (default: British at the bottom, Germans at the top).
    public var nations: [String: Nation]? = nil
    /// Tanks of this side cannot be targeted until one of them has battled or an enemy stands next to one.
    public var concealedTanks: Side? = nil
    public var britishName: String? = nil        // e.g. "Canadian"

    /// The army in a seat. A lower side named "Canadian" (the Vimy battles) is the Canadian Corps
    /// unless the scenario says otherwise.
    public func nation(of side: Side) -> Nation {
        if let n = nations?[side.rawValue] { return n }
        if side == .british && britishName == "Canadian" { return .canadian }
        return Nation.standard(for: side)
    }
    /// `nations` with the seats filled in, for the engine.
    public var resolvedNations: [String: Nation] {
        ["british": nation(of: .british), "german": nation(of: .german)]
    }
    public var specialRules: [String]? = nil
    /// Roads and bridges turned from the default direction (up the board). Appearance only.
    public var turns: [HexTurn]? = nil
    public var labels: [MapLabel]? = nil         // place names printed on the map

    public static let legend: [Character: Terrain] = [
        ".": .open, "t": .trench, "c": .communicationTrench, "w": .wire, "o": .crater,
        "f": .woods, "h": .hills, "b": .building, "r": .ruins, "k": .bunker, "=": .road,
        "m": .mineCrater, "s": .sunkenLane, "B": .fortifiedBuilding,
        "~": .waterway, "R": .river, "+": .bridge, "x": .footbridge, "C": .church, "S": .stream
    ]

    public func assets(_ side: Side) -> SideAssets {
        let given = side == .british ? british : german
        return given ?? SideAssets(commandCards: handSize, combatCards: startingCombatCards ?? 2,
                                   hq: startingHQ ?? 0, artillery: 0)
    }

    public func makeMap() -> BattleMap {
        var cells: [Terrain] = []
        for r in 0..<height {
            let chars = r < rows.count ? Array(rows[r]) : []
            for c in 0..<width {
                cells.append(c < chars.count ? (Self.legend[chars[c]] ?? .open) : .open)
            }
        }
        var map = BattleMap(width: width, height: height, cells: cells,
                            wire: Set(wire ?? []), craters: Set(craters ?? []))
        if let f = fortified, !f.isEmpty { map.fortified = Set(f) }
        if let t = turns, !t.isEmpty {
            map.rotations = Dictionary(t.map { (HexCoord($0.col, $0.row), (($0.steps % 6) + 6) % 6) }, uniquingKeysWith: { _, last in last })
        }
        // Legacy "w"/"o" tiles become tokens on countryside.
        for c in map.allCoords {
            switch map.terrain(at: c) {
            case .wire: map.setTerrain(.open, at: c); map.wire.insert(c)
            case .crater: map.setTerrain(.open, at: c); map.craters.insert(c)
            default: break
            }
        }
        return map
    }

    /// All medal objectives, including the simple single-hex ones of older scenario files.
    public var allMedalObjectives: [MedalObjective] {
        (objectiveHexes ?? []).map {
            MedalObjective(name: $0.name, hexes: [$0.coord], side: $0.side, kind: $0.permanent ? .permanent : .temporary)
        } + (medalObjectives ?? []).map { objective in
            // Leave out any hex that is not on the board (the half-hex ending each offset row).
            var o = objective
            o.hexes = o.hexes.filter { $0.row >= 0 && $0.row < height && $0.col >= 0 && $0.col < (($0.row & 1) == 1 ? width - 1 : width) }
            return o
        }
    }
}

/// A road or bridge turned from running up the board: `steps` of 30 degrees clockwise, 0 to 5.
public struct HexTurn: Codable, Sendable, Equatable {
    public var col: Int
    public var row: Int
    public var steps: Int
    public init(col: Int, row: Int, steps: Int) { self.col = col; self.row = row; self.steps = steps }
}

/// A place name drawn on the map (e.g. "La Boisselle").
public struct MapLabel: Codable, Sendable, Equatable {
    public var text: String
    public var col: Int
    public var row: Int
}

public enum Scenarios {
    /// "Ridge 104" — an original demonstration scenario (fictional location).
    /// Germans hold the top edge (row 0), British the bottom edge.
    public static let demo: ScenarioDefinition = {
        let german: [(Int, Int, UnitKind)] = [(0, 1, .infantry), (2, 1, .infantry), (3, 1, .machineGun), (6, 1, .infantry),
                                              (7, 1, .infantry), (9, 1, .infantry), (10, 1, .infantry), (4, 1, .infantry),
                                              (6, 0, .mortar)]
        let british: [(Int, Int, UnitKind)] = [(0, 9, .infantry), (2, 9, .infantry), (4, 9, .infantry), (5, 9, .infantry),
                                               (6, 9, .infantry), (9, 9, .machineGun), (10, 9, .infantry), (8, 9, .infantry),
                                               (5, 10, .mortar)]
        return ScenarioDefinition(
            name: "Ridge 104 (Demonstration)",
            introduction: "Spring 1917. A British brigade must cross shell-torn ground to break a German trench line. An original scenario for testing the engine.",
            objectives: ["First side to earn 5 Victory Medals wins.",
                         "1 medal for each enemy unit destroyed.",
                         "1 temporary medal for each objective hex you occupy (the Ruins and two shell craters in no-man's land); lost if you leave it."],
            width: 12, height: 11,
            rows: [
                "..f..hh..b..",
                "tttt..tt.ttt",
                ".o..w..o.w..",
                "..ww.oo.ww..",
                ".o...r...o.f",
                "f..o..oo..o.",
                "..o..r..o...",
                "..ww.o..ww.o",
                ".w..o..w..o.",
                "ttt.ttt..ttt",
                "..b..ff..h.."
            ],
            units: british.map { UnitPlacement(side: .british, kind: $0.2, col: $0.0, row: $0.1, strength: nil) }
                 + german.map { UnitPlacement(side: .german, kind: $0.2, col: $0.0, row: $0.1, strength: nil) },
            handSize: 4, medalsToWin: 5, firstSide: .british, startingHQ: 2,
            objectiveHexes: [
                ObjectiveHex(name: "West Crater", col: 1, row: 4, side: nil, permanent: false),
                ObjectiveHex(name: "The Ruins", col: 5, row: 4, side: nil, permanent: false),
                ObjectiveHex(name: "East Crater", col: 10, row: 5, side: nil, permanent: false)
            ])
    }()
}

public extension ScenarioDefinition {
    /// An empty standard battlefield for the scenario editor: open ground, no units, even assets.
    static func blank(name: String) -> ScenarioDefinition {
        var s = ScenarioDefinition(name: name, introduction: "", objectives: [], width: 12, height: 11,
                                   rows: Array(repeating: String(repeating: ".", count: 12), count: 11), units: [],
                                   handSize: 5, medalsToWin: 5, firstSide: .british)
        let assets = SideAssets(commandCards: 5, combatCards: 2, hq: 6, artillery: 2)
        s.british = assets
        s.german = assets
        return s
    }

    /// The terrain code at a hex, and a copy of the rows with one hex changed. Rows are padded to
    /// the full width so a short row in an old file cannot be indexed past its end.
    func terrainCode(at c: HexCoord) -> Character {
        guard c.row >= 0, c.row < rows.count else { return "." }
        let chars = Array(rows[c.row])
        return c.col >= 0 && c.col < chars.count ? chars[c.col] : "."
    }

    mutating func setTerrainCode(_ code: Character, at c: HexCoord) {
        guard c.row >= 0, c.row < height, c.col >= 0, c.col < width else { return }
        while rows.count < height { rows.append(String(repeating: ".", count: width)) }
        var chars = Array(rows[c.row])
        while chars.count < width { chars.append(".") }
        chars[c.col] = code
        rows[c.row] = String(chars)
        // A direction belongs to the road or bridge that was here; other ground has none.
        if !canTurn(at: c), let all = turns {
            let kept = all.filter { !($0.col == c.col && $0.row == c.row) }
            turns = kept.isEmpty ? nil : kept
        }
    }

    /// Whether the ground at a hex has a direction that can be turned (a road or a bridge).
    func canTurn(at c: HexCoord) -> Bool { "=+x".contains(terrainCode(at: c)) }

    func rotation(at c: HexCoord) -> Int { turns?.last(where: { $0.col == c.col && $0.row == c.row })?.steps ?? 0 }

    /// Turn the road or bridge at a hex a further 30 degrees clockwise.
    mutating func turn(at c: HexCoord) {
        guard canTurn(at: c) else { return }
        let next = (rotation(at: c) + 1) % 6
        var all = (turns ?? []).filter { !($0.col == c.col && $0.row == c.row) }
        if next != 0 { all.append(HexTurn(col: c.col, row: c.row, steps: next)) }
        turns = all.isEmpty ? nil : all
    }

    /// Problems that would stop the scenario being played, in plain words. Empty when it is ready.
    var problems: [String] {
        var out: [String] = []
        let map = makeMap()
        for side in Side.allCases where !units.contains(where: { $0.side == side }) {
            out.append("The \(nation(of: side).adjective) side has no units.")
        }
        var seen = Set<HexCoord>()
        for u in units {
            let c = HexCoord(u.col, u.row)
            if !map.contains(c) { out.append("A unit stands off the board at column \(u.col + 1), row \(u.row + 1).") }
            else if map.terrain(at: c).isImpassable(for: u.kind) { out.append("A \(u.kind.def.name.lowercased()) stands on \(map.terrain(at: c).displayName.lowercased()), which it cannot enter.") }
            if !seen.insert(c).inserted { out.append("Two units share the hex at column \(u.col + 1), row \(u.row + 1).") }
        }
        if medalsToWin < 1 { out.append("Medals to win must be at least 1.") }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { out.append("The scenario needs a name.") }
        return out
    }
}
