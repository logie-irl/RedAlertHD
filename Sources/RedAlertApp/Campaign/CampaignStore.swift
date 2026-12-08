import Foundation
import GameCore

/// A campaign on offer: a named line of battles.
struct Campaign: Identifiable {
    var name: String
    var blurb: String
    var sectors: [ScenarioDefinition]
    var id: String { name }

    func nation(of side: Side) -> Nation { sectors.first?.nation(of: side) ?? Nation.standard(for: side) }

    /// The battle for a sector as it will be fought: the scenario, with any HQ tokens the campaign
    /// has earned the attacker added to its starting assets.
    func battle(for sector: Int, progress: CampaignProgress, carryOver: Bool) -> ScenarioDefinition {
        var sc = sectors[sector]
        let bonus = carryOver ? progress.hqBonus(for: sector) : 0
        guard bonus > 0 else { return sc }
        var assets = sc.assets(progress.side)
        assets.hq = min(GameEngine.hqPool, assets.hq + bonus)
        if progress.side == .british { sc.british = assets } else { sc.german = assets }
        let who = sc.nation(of: progress.side).adjective
        sc.specialRules = (sc.specialRules ?? []) + ["Campaign: the \(who) side starts with \(bonus) extra HQ token\(bonus == 1 ? "" : "s"), earned on the campaign map."]
        return sc
    }

    /// A short name for a sector on the map: the place in brackets if the title has one, otherwise
    /// the title up to its date.
    static func shortName(_ scenario: ScenarioDefinition) -> String {
        let name = scenario.name
        if let open = name.firstIndex(of: "("), let close = name[open...].firstIndex(of: ")") {
            return String(name[name.index(after: open)..<close])
        }
        for dash in [" – ", " - ", ": "] {
            if let r = name.range(of: dash) {
                return String(dash == ": " ? name[r.upperBound...] : name[..<r.lowerBound])
            }
        }
        return name
    }
}

enum CampaignCatalogue {
    /// The game's own campaign across generated ground, then one for every group of three or more
    /// battles in the scenario library, each in book order.
    static func all() -> [Campaign] {
        var out = [westernFront]
        var groups: [String: [ScenarioDefinition]] = [:]
        var order: [String] = []
        for s in ScenarioLibrary.all() {
            guard let c = s.campaign, s.number != nil else { continue }
            if groups[c] == nil { order.append(c) }
            groups[c, default: []].append(s)
        }
        for name in order {
            guard let battles = groups[name], battles.count >= 3 else { continue }
            let first = battles.first?.date ?? "", last = battles.last?.date ?? ""
            out.append(Campaign(name: name, blurb: "\(battles.count) battles from your scenario library" + (first.isEmpty ? "." : ", \(first) to \(last)."),
                                sectors: battles))
        }
        return out
    }

    /// Seven generated battles, one sector after another from the open fields of 1914 to 1918.
    static let westernFront: Campaign = {
        let plan: [(Int, SkirmishOptions.Ground, SkirmishOptions.Size, Bool, String)] = [
            (1914, .open, .small, false, "The Frontier"), (1915, .wooded, .medium, false, "The Wood"),
            (1915, .village, .medium, false, "The Crossroads"), (1916, .shellTorn, .medium, false, "The Ridge"),
            (1917, .village, .large, true, "The Ruined Town"), (1917, .shellTorn, .large, true, "The Salient"),
            (1918, .open, .large, true, "The Breakthrough"),
        ]
        let sectors = plan.enumerated().map { i, p -> ScenarioDefinition in
            var o = SkirmishOptions()
            o.year = p.0; o.ground = p.1; o.size = p.2; o.tanks = p.3
            var s = Skirmish.make(o, seed: UInt64(1914 + i * 37))
            s.name = "\(p.4), \(p.0)"
            s.id = "campaign-western-front-\(i)"
            s.campaign = "The Western Front, 1914–1918"
            return s
        }
        return Campaign(name: "The Western Front, 1914–1918",
                        blurb: "Seven battles on ground made by the game, from open country to the last offensives.", sectors: sectors)
    }()
}

/// Campaign progress, kept beside the saved battles.
enum CampaignStore {
    private static var url: URL { SaveStore.base.appendingPathComponent("campaigns-v2.json") }

    static func all() -> [String: CampaignProgress] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: CampaignProgress].self, from: data)) ?? [:]
    }

    static func progress(_ name: String) -> CampaignProgress? { all()[name] }

    static func set(_ progress: CampaignProgress?, for name: String) {
        var everything = all()
        everything[name] = progress
        try? FileManager.default.createDirectory(at: SaveStore.base, withIntermediateDirectories: true)
        try? JSONEncoder().encode(everything).write(to: url, options: .atomic)
    }

    /// Enter a finished campaign battle. Returns true when it moved the front.
    @discardableResult
    static func record(_ link: CampaignLink, state: GameState, humanSide: Side) -> Bool {
        guard let winner = state.winner, var p = progress(link.name) else { return false }
        let moved = p.record(sector: link.sector, won: winner == humanSide, medalsFor: state.medalCount(humanSide),
                             medalsAgainst: state.medalCount(humanSide.opponent), seed: state.seed)
        if moved { set(p, for: link.name) }
        return moved
    }
}
