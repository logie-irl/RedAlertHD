import SwiftUI
import AppKit
import GameCore

/// Choose a battle: the scenario book on the left, briefing, map and starting assets on the right.
struct ScenarioSelectView: View {
    var onStart: (GameViewModel) -> Void
    var onBack: () -> Void

    @State private var scenarios: [ScenarioDefinition] = ScenarioLibrary.all()
    @State private var selection: Int = 0
    @AppStorage("ground.year") private var groundYear = 1916
    @AppStorage("select.mode") private var hotseat = false
    @AppStorage("select.side") private var playGerman = false

    private var current: ScenarioDefinition? { scenarios.indices.contains(selection) ? scenarios[selection] : nil }

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 330)
                .background(Color.black.opacity(0.55))
            Rectangle().fill(Color.black.opacity(0.6)).frame(width: 1)
            if let s = current {
                // The briefing scrolls; the choices and To Battle stay in view beneath it.
                VStack(spacing: 0) {
                    ScrollView { detail(s).padding(24).frame(maxWidth: .infinity, alignment: .leading) }
                    Rectangle().fill(Palette.accent.opacity(0.3)).frame(height: 1)
                    controls(s)
                        .padding(.horizontal, 24).padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .background(Color.black.opacity(0.45))
                }
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.07, green: 0.08, blue: 0.07).ignoresSafeArea())
        .onExitCommand { onBack() }
    }

    // MARK: List

    private var groups: [(String, [Int])] {
        var order: [String] = []
        var map: [String: [Int]] = [:]
        for (i, s) in scenarios.enumerated() {
            let g = s.campaign ?? "Demonstration"
            if map[g] == nil { order.append(g) }
            map[g, default: []].append(i)
        }
        return order.map { ($0, map[$0]!) }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { onBack() } label: { Label("Menu", systemImage: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(Palette.dim)
                Spacer()
                Menu {
                    Button("Import scenario files…") {
                        _ = ScenarioLibrary.importWithPanel()
                        scenarios = ScenarioLibrary.all()
                    }
                    Button("Open scenarios folder") { ScenarioLibrary.revealFolder() }
                    Button("Reload") { scenarios = ScenarioLibrary.all() }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuIndicator(.hidden).fixedSize()
            }
            .padding(14)
            Text("CHOOSE A BATTLE").font(Palette.title(22)).foregroundStyle(Palette.accent).padding(.horizontal, 14)
            Text("\(scenarios.count) scenario\(scenarios.count == 1 ? "" : "s")").font(Palette.body(11)).foregroundStyle(Palette.dim)
                .padding(.horizontal, 14).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(groups, id: \.0) { group in
                        Text(group.0.uppercased()).font(Palette.title(11)).foregroundStyle(Palette.dim)
                            .padding(.top, 10).padding(.horizontal, 14)
                        ForEach(group.1, id: \.self) { i in row(i) }
                    }
                    if scenarios.count == 1 {
                        Text("Only the demonstration is installed. Put scenario files in ~/RedAlertHD/LocalContent/Scenarios or import them from the … menu.")
                            .font(Palette.body(11)).foregroundStyle(Palette.dim).padding(14)
                    }
                    ForEach(ScenarioLibrary.loadErrors, id: \.self) {
                        Text("⚠ \($0)").font(Palette.body(10)).foregroundStyle(.orange).padding(.horizontal, 14)
                    }
                }
                .padding(.bottom, 20)
            }
        }
    }

    private func row(_ i: Int) -> some View {
        let s = scenarios[i]
        let on = i == selection
        return Button { selection = i } label: {
            HStack(spacing: 10) {
                Text(s.number.map { "\($0)" } ?? "★")
                    .font(Palette.title(13)).foregroundStyle(on ? Color.black : Palette.accent)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(on ? Palette.accent : Color.white.opacity(0.06)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.name).font(Palette.title(13)).foregroundStyle(Palette.text).lineLimit(2)
                    if let d = s.date { Text(d).font(Palette.body(10)).foregroundStyle(Palette.dim) }
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(on ? Palette.accent.opacity(0.14) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Detail

    private func detail(_ s: ScenarioDefinition) -> some View {
        // The ground matches the year of the battle; without a date the players choose.
        let fixedYear = Palette.historicalYear(of: s)
        let _ = (Palette.groundYear = fixedYear ?? ((1914...1918).contains(groundYear) ? groundYear : 1916))
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.name.uppercased()).font(Palette.title(26)).foregroundStyle(Palette.accent)
                Text([s.campaign, s.date].compactMap { $0 }.joined(separator: " · ")).font(Palette.body(13)).foregroundStyle(Palette.dim)
            }
            HStack(alignment: .top, spacing: 20) {
                ScenarioMapPreview(scenario: s)
                    .id("\(s.name)-\(Palette.groundYear)")
                    .frame(width: 430, height: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accent.opacity(0.4)))
                VStack(alignment: .leading, spacing: 12) {
                    assets(s, .german)
                    assets(s, .british)
                    Text("Victory: \(s.medalsToWin) medals").font(Palette.title(14)).foregroundStyle(Palette.text)
                }
                .frame(minWidth: 220, alignment: .leading)
            }
            Text(s.introduction).font(Palette.body(14)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            section("Victory conditions", s.objectives)
            section("Special rules", s.specialRules ?? [])
            if let src = s.source {
                Text(src).font(Palette.body(10)).foregroundStyle(Palette.dim)
            }
        }
        .frame(maxWidth: 1100, alignment: .leading)
    }

    private func sideName(_ s: ScenarioDefinition, _ side: Side) -> String {
        let nation = s.nation(of: side)
        return side == .british ? (s.britishName ?? nation.adjective) : nation.adjective
    }

    private func assets(_ s: ScenarioDefinition, _ side: Side) -> some View {
        let a = s.assets(side)
        let first = s.rollForFirstPlayer == true ? false : s.firstSide == side
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                SideEmblem(side: side, height: 13, nation: s.nation(of: side))
                Text(sideName(s, side).uppercased()).font(Palette.title(13))
                    .foregroundStyle(s.nation(of: side) == .french ? Palette.french : (side == .british ? Palette.british : Palette.german))
                if first { Text("MOVES FIRST").font(Palette.title(9)).foregroundStyle(Color.black)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(Capsule().fill(Palette.accent)) }
            }
            Text("Command cards \(a.commandCards) · Combat cards \(a.combatCards)").font(Palette.body(12)).foregroundStyle(Palette.text)
            Text("HQ tokens \(a.hq) · Reserve artillery \(a.artillery)").font(Palette.body(12)).foregroundStyle(Palette.text)
        }
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !lines.isEmpty {
                Text(title.uppercased()).font(Palette.title(11)).foregroundStyle(Palette.dim)
                ForEach(lines, id: \.self) {
                    Text("• \($0)").font(Palette.body(13)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The choices and To Battle. On one line when the window is wide enough; otherwise on two, so
    /// nothing is ever pushed off the edge.
    private func controls(_ s: ScenarioDefinition) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                playersChoice
                commandChoice(s)
                battleOptions(s)
                Spacer(minLength: 8)
                toBattle(s)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    playersChoice
                    commandChoice(s)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 14) {
                    battleOptions(s)
                    Spacer(minLength: 8)
                    toBattle(s)
                }
            }
            // Narrower still: one thing to a line.
            VStack(alignment: .leading, spacing: 10) {
                playersChoice
                HStack(spacing: 14) { commandChoice(s) }
                HStack(spacing: 14) { battleOptions(s) }
                toBattle(s)
            }
        }
    }

    private var playersChoice: some View {
        Picker("Players", selection: $hotseat) {
            Text("Against the computer").tag(false)
            Text("Two players").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().frame(width: 270)
    }

    @ViewBuilder private func commandChoice(_ s: ScenarioDefinition) -> some View {
        if !hotseat {
            Text("Command").font(Palette.body(12)).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
            Picker("Command", selection: $playGerman) {
                Text(sideName(s, .british)).tag(false)
                Text("German").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 180)
            DifficultyMenu().frame(width: 200)
        }
    }

    @ViewBuilder private func battleOptions(_ s: ScenarioDefinition) -> some View {
        HouseCardsToggle()
        if Palette.historicalYear(of: s) == nil {
            YearMenu(year: $groundYear).frame(width: 190)
                .help("This battle has no historical date: choose how worn the ground is.")
        } else {
            Text("Ground: \(Palette.groundLabel(Palette.historicalYear(of: s) ?? 1916))")
                .font(Palette.body(12)).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
        }
    }

    private func toBattle(_ s: ScenarioDefinition) -> some View {
        Button {
            onStart(GameViewModel(mode: hotseat ? .hotseat : .vsAI, scenario: s,
                                  humanSide: playGerman && !hotseat ? .german : .british))
        } label: {
            Text("TO BATTLE").font(Palette.title(16)).lineLimit(1).fixedSize()
                .padding(.horizontal, 18).padding(.vertical, 6)
        }
        .fixedSize()
        .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
        .keyboardShortcut(.return, modifiers: [])
    }
}

/// A small top-down drawing of a scenario map: terrain, wire, craters, objectives and units.
struct ScenarioMapPreview: View {
    let scenario: ScenarioDefinition
    /// The hex under the pointer, and where the pointer is, for the description shown beside it.
    @State private var hovered: HexCoord?
    @State private var pointer = CGPoint.zero

    /// Where the hexes fall in a drawing of a given size.
    struct Layout {
        let w: CGFloat, r: CGFloat, ox: CGFloat, oy: CGFloat
        init(map: BattleMap, size: CGSize) {
            let cols = CGFloat(map.width) + 0.5
            let rows = CGFloat(map.height - 1) * 0.75 + 1
            w = min(size.width / cols, size.height / (rows * 2 / sqrt(3)))   // hex width
            r = w / sqrt(3)                                                   // hex radius
            ox = (size.width - cols * w) / 2 + w / 2
            oy = (size.height - rows * 2 * r) / 2 + r
        }
        func centre(_ c: HexCoord) -> CGPoint {
            CGPoint(x: ox + w * (CGFloat(c.col) + (c.row & 1 == 1 ? 0.5 : 0)), y: oy + r * 1.5 * CGFloat(c.row))
        }
        /// The hex whose centre is nearest a point, if the point is on the board.
        func hex(at p: CGPoint, in map: BattleMap) -> HexCoord? {
            var best: (HexCoord, CGFloat)?
            for c in map.allCoords {
                let q = centre(c)
                let d = hypot(q.x - p.x, q.y - p.y)
                if d <= r, best == nil || d < best!.1 { best = (c, d) }
            }
            return best?.0
        }
    }

    /// What is on a hex. A unit comes first, with what it can do; then the ground and its effect,
    /// and any medal the hex carries.
    private func describe(_ c: HexCoord, map: BattleMap) -> [String] {
        var lines: [String] = []
        for u in scenario.units where u.col == c.col && u.row == c.row {
            let army = scenario.nation(of: u.side).adjective
            var what: String
            if let tank = u.tank { what = tank.spec.name + " tank" } else { what = u.kind.def.name }
            if let sp = u.specialist { what += " with " + sp.displayName } else if u.bomber == true { what += " with Bomber" }
            let captured = u.captured == true ? "captured " : ""
            lines.append("\(army) \(captured)\(what)")
            let strength = u.strength ?? (u.tank.map { $0.spec.tokens + 1 } ?? u.kind.def.maxStrength)
            if let spec = u.tank?.spec {
                let dice = ([spec.closeDice] + spec.rangedDice).map(String.init).joined(separator: "-")
                lines.append("Strength \(strength). Moves \(spec.moveAllowance). Dice by range \(dice).")
            } else {
                let def = u.kind.def
                lines.append("Strength \(strength). Moves \(def.moveAllowance)\(def.moveAndFire > 0 && def.moveAndFire < def.moveAllowance ? " (\(def.moveAndFire) and still battle)" : ""). Dice by range \(def.diceByRange.map(String.init).joined(separator: "-")).")
            }
            if let sp = u.specialist { lines.append(sp.displayName + ": " + sp.summary) }
        }
        let ground = map.describe(c)
        let groundLine = ground.prefix(1).uppercased() + ground.dropFirst()
        let rules = map.rules(at: c)
        var effects: [String] = []
        if rules.ignoreSoldiersRanged > 0 || rules.ignoreSoldiersClose > 0 {
            effects.append(rules.ignoreSoldiersRanged == rules.ignoreSoldiersClose
                ? "ignores \(rules.ignoreSoldiersRanged) Soldier"
                : "ignores \(rules.ignoreSoldiersRanged) Soldier at range, \(rules.ignoreSoldiersClose) in close combat")
        }
        if rules.ignoreFlagsRanged > 0 || rules.ignoreFlagsClose > 0 {
            effects.append(rules.ignoreFlagsRanged == rules.ignoreFlagsClose
                ? "ignores \(rules.ignoreFlagsRanged) Flag"
                : "ignores \(rules.ignoreFlagsRanged) Flag at range, \(rules.ignoreFlagsClose) in close combat")
        }
        if rules.stopsMovement { effects.append("entering ends the move") }
        if rules.attackerPenalty > 0 { effects.append("−\(rules.attackerPenalty) die on the turn it is entered") }
        if rules.blocksLOS { effects.append("blocks line of sight") }
        let effectLine = effects.isEmpty ? "no effect on movement or combat." : "a unit here " + effects.joined(separator: "; ") + "."
        if lines.isEmpty {
            lines.append(groundLine)
            lines.append(effectLine.prefix(1).uppercased() + effectLine.dropFirst())
        } else {
            lines.append("On \(ground): \(effectLine)")
        }
        for o in scenario.allMedalObjectives where o.hexes.contains(c) {
            let who = o.side.map { scenario.nation(of: $0).adjective + " only" } ?? "either side"
            lines.append("Objective: \(o.name) (\(o.value) medal\(o.value == 1 ? "" : "s"), \(who)).")
        }
        return lines
    }

    var body: some View {
        GeometryReader { geo in
            let map = scenario.makeMap()
            drawing
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        pointer = p
                        hovered = Layout(map: map, size: geo.size).hex(at: p, in: map)
                    case .ended:
                        hovered = nil
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let c = hovered {
                        let lines = describe(c, map: map)
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(lines.indices, id: \.self) { i in
                                Text(lines[i]).font(i == 0 ? Palette.title(12) : Palette.body(11))
                                    .foregroundStyle(i == 0 ? Palette.accent : Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(8)
                        .frame(width: 230, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.88)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.accent.opacity(0.5), lineWidth: 1))
                        // Beside the pointer, flipped to stay inside the drawing.
                        .offset(x: pointer.x > geo.size.width - 250 ? pointer.x - 244 : pointer.x + 14,
                                y: pointer.y > geo.size.height - 130 ? max(0, pointer.y - 120) : pointer.y + 14)
                        .allowsHitTesting(false)
                    }
                }
        }
    }

    /// A small picture of what stands on a hex, so each kind of ground can be told apart at a glance.
    /// `turn` is the direction of a road or bridge, in steps of 30 degrees clockwise from up the board.
    static func drawFeature(_ t: Terrain, at p: CGPoint, radius r: CGFloat, turn: Int, in ctx: inout GraphicsContext) {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: p.x + x * r, y: p.y + y * r, width: w * r, height: h * r)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat) -> Path { Path(ellipseIn: rect(x - d / 2, y - d / 2, d, d)) }
        /// A band through the centre, turned to the hex's direction.
        func band(width: CGFloat, _ colour: Color, planks: Bool = false) {
            var g = ctx
            g.translateBy(x: p.x, y: p.y)
            g.rotate(by: .degrees(Double(turn) * 30))
            g.fill(Path(CGRect(x: -width * r / 2, y: -r * 0.95, width: width * r, height: r * 1.9)), with: .color(colour))
            if planks {
                var y = -r * 0.8
                while y < r * 0.85 {
                    g.fill(Path(CGRect(x: -width * r / 2, y: y, width: width * r, height: max(0.6, r * 0.04))), with: .color(.black.opacity(0.35)))
                    y += r * 0.22
                }
            }
        }
        func ripple(_ y: CGFloat, _ colour: Color) {
            var w = Path()
            w.move(to: CGPoint(x: p.x - r * 0.5, y: p.y + y * r))
            w.addQuadCurve(to: CGPoint(x: p.x, y: p.y + y * r), control: CGPoint(x: p.x - r * 0.25, y: p.y + (y - 0.14) * r))
            w.addQuadCurve(to: CGPoint(x: p.x + r * 0.5, y: p.y + y * r), control: CGPoint(x: p.x + r * 0.25, y: p.y + (y + 0.14) * r))
            ctx.stroke(w, with: .color(colour), lineWidth: max(1, r * 0.06))
        }
        let ink = Color.black.opacity(0.75)
        let stone = Color(red: 0.70, green: 0.67, blue: 0.60), roof = Color(red: 0.50, green: 0.24, blue: 0.18)
        let water = Color(red: 0.62, green: 0.80, blue: 0.90).opacity(0.75)
        switch t {
        case .woods:
            for (x, y, d) in [(-0.30, 0.12, 0.46), (0.26, 0.16, 0.42), (0.0, -0.24, 0.50)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.fill(circle(x, y, d), with: .color(Color(red: 0.13, green: 0.30, blue: 0.14)))
                ctx.stroke(circle(x, y, d), with: .color(ink), lineWidth: 0.6)
            }
        case .hills:
            for (inset, shade) in [(0.0, 0.16), (0.2, 0.26)] as [(CGFloat, Double)] {
                ctx.fill(Path(ellipseIn: rect(-0.6 + inset, -0.38 + inset * 0.7, 1.2 - inset * 2, 0.76 - inset * 1.4)), with: .color(.white.opacity(shade)))
            }
            ctx.stroke(Path(ellipseIn: rect(-0.6, -0.38, 1.2, 0.76)), with: .color(ink.opacity(0.6)), lineWidth: 0.8)
        case .building, .fortifiedBuilding:
            ctx.fill(Path(rect(-0.42, -0.30, 0.84, 0.60)), with: .color(roof))
            ctx.stroke(Path(rect(-0.42, -0.30, 0.84, 0.60)), with: .color(ink), lineWidth: t == .fortifiedBuilding ? 2.2 : 0.8)
            ctx.fill(Path(rect(-0.42, -0.03, 0.84, 0.06)), with: .color(.black.opacity(0.35)))
        case .ruins:
            for (x, y, w, h) in [(-0.42, -0.30, 0.34, 0.26), (0.10, -0.26, 0.30, 0.18), (-0.30, 0.08, 0.22, 0.22), (0.12, 0.10, 0.28, 0.16)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                ctx.fill(Path(rect(x, y, w, h)), with: .color(stone.opacity(0.85)))
                ctx.stroke(Path(rect(x, y, w, h)), with: .color(ink), lineWidth: 0.6)
            }
        case .bunker:
            let body = Path(roundedRect: rect(-0.46, -0.28, 0.92, 0.56), cornerRadius: r * 0.12)
            ctx.fill(body, with: .color(Color(red: 0.62, green: 0.62, blue: 0.58)))
            ctx.stroke(body, with: .color(ink), lineWidth: 1)
            ctx.fill(Path(rect(-0.30, -0.05, 0.60, 0.10)), with: .color(.black.opacity(0.8)))
        case .church:
            ctx.fill(Path(rect(-0.50, -0.14, 1.0, 0.28)), with: .color(stone))
            ctx.fill(Path(rect(-0.12, -0.42, 0.26, 0.84)), with: .color(stone))
            ctx.stroke(Path(rect(-0.50, -0.14, 1.0, 0.28)), with: .color(ink), lineWidth: 0.6)
            ctx.stroke(Path(rect(-0.12, -0.42, 0.26, 0.84)), with: .color(ink), lineWidth: 0.6)
        case .road:
            band(width: 0.34, Color(red: 0.78, green: 0.72, blue: 0.55))
        case .sunkenLane:
            ctx.fill(Path(rect(-0.8, -0.16, 1.6, 0.32)), with: .color(Color(red: 0.30, green: 0.24, blue: 0.16)))
            ctx.fill(Path(rect(-0.8, -0.20, 1.6, 0.05)), with: .color(ink))
            ctx.fill(Path(rect(-0.8, 0.15, 1.6, 0.05)), with: .color(ink))
        case .mineCrater:
            ctx.fill(Path(ellipseIn: rect(-0.62, -0.46, 1.24, 0.92)), with: .color(Color(red: 0.42, green: 0.34, blue: 0.24)))
            ctx.fill(Path(ellipseIn: rect(-0.44, -0.30, 0.88, 0.60)), with: .color(Color(red: 0.16, green: 0.12, blue: 0.08)))
        case .waterway:
            ripple(-0.2, water); ripple(0.2, water)
            for (x, y) in [(-0.3, 0.0), (0.1, -0.38), (0.34, 0.04), (-0.05, 0.4)] as [(CGFloat, CGFloat)] {
                ctx.fill(circle(x, y, 0.12), with: .color(stone.opacity(0.8)))
            }
        case .river:
            ripple(-0.32, water); ripple(0.0, water); ripple(0.32, water)
        case .stream:
            var w = Path()
            w.move(to: CGPoint(x: p.x - r * 0.85, y: p.y))
            w.addCurve(to: CGPoint(x: p.x + r * 0.85, y: p.y), control1: CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.4),
                       control2: CGPoint(x: p.x + r * 0.3, y: p.y + r * 0.4))
            ctx.stroke(w, with: .color(Color(red: 0.35, green: 0.55, blue: 0.68)), lineWidth: max(2, r * 0.2))
        case .bridge:
            ripple(-0.3, water); ripple(0.3, water)
            band(width: 0.52, Color(red: 0.66, green: 0.61, blue: 0.50), planks: true)
        case .footbridge:
            ripple(-0.3, water); ripple(0.3, water)
            band(width: 0.22, Color(red: 0.55, green: 0.40, blue: 0.24), planks: true)
        default:
            break
        }
    }

    private var drawing: some View {
        Canvas { ctx, size in
            let map = scenario.makeMap()
            let layout = Layout(map: map, size: size)
            let r = layout.r
            func centre(_ c: HexCoord) -> CGPoint { layout.centre(c) }
            func hex(_ p: CGPoint, _ rad: CGFloat) -> Path {
                var path = Path()
                for i in 0..<6 {
                    let a = CGFloat.pi / 180 * (60 * CGFloat(i) - 30)
                    let q = CGPoint(x: p.x + rad * cos(a), y: p.y + rad * sin(a))
                    if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
                }
                path.closeSubpath()
                return path
            }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.12, green: 0.13, blue: 0.10)))
            for c in map.allCoords {
                let t = map.terrain(at: c)
                ctx.fill(hex(centre(c), r * 0.98), with: .color(Color(nsColor: Palette.terrainFill(t))))
                ctx.stroke(hex(centre(c), r), with: .color(.black.opacity(0.25)), lineWidth: 0.5)
                let p = centre(c)
                if t == .trench || t == .communicationTrench {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.55, y: p.y - r * 0.15, width: r * 1.1, height: r * 0.3)),
                             with: .color(Color(red: 0.18, green: 0.13, blue: 0.08)))
                }
                Self.drawFeature(t, at: p, radius: r, turn: map.rotation(at: c), in: &ctx)
                if map.isFortified(c) {
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r * 0.62, y: p.y - r * 0.62, width: r * 1.24, height: r * 1.24)),
                               with: .color(Color(red: 0.85, green: 0.80, blue: 0.62).opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
                if map.hasWire(c) {
                    var z = Path()
                    z.move(to: CGPoint(x: p.x - r * 0.6, y: p.y))
                    for k in 1...6 { z.addLine(to: CGPoint(x: p.x - r * 0.6 + r * 0.2 * CGFloat(k), y: p.y + (k % 2 == 0 ? -r * 0.2 : r * 0.2))) }
                    ctx.stroke(z, with: .color(.black.opacity(0.8)), lineWidth: 1)
                }
                if map.hasCrater(c) {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.3, y: p.y - r * 0.22, width: r * 0.6, height: r * 0.44)),
                             with: .color(Color(red: 0.2, green: 0.15, blue: 0.1)))
                }
            }
            // Objectives.
            for o in scenario.allMedalObjectives {
                for h in o.hexes {
                    ctx.stroke(hex(centre(h), r * 0.82), with: .color(Color(red: 0.95, green: 0.82, blue: 0.4).opacity(0.85)), lineWidth: 1.2)
                }
            }
            if let h = hovered, map.contains(h) {
                ctx.stroke(hex(centre(h), r * 0.95), with: .color(.white.opacity(0.9)), lineWidth: 2)
            }
            // Units.
            for u in scenario.units {
                let p = centre(HexCoord(u.col, u.row))
                let box = CGRect(x: p.x - r * 0.42, y: p.y - r * 0.42, width: r * 0.84, height: r * 0.84)
                ctx.fill(Path(roundedRect: box, cornerRadius: 2),
                         with: .color(u.side == .british ? Color(red: 0.78, green: 0.15, blue: 0.15) : Color(white: 0.12)))
                let tag: String
                switch u.kind {
                case .infantry:
                    if let sp = u.specialist { tag = UnitNode.initial(of: sp) } else { tag = (u.bomber ?? false) ? "B" : "R" }
                case .machineGun: tag = "MG"
                case .mortar: tag = "MT"
                case .tank: tag = "T"
                case .fieldArtillery: tag = "FA"
                }
                ctx.draw(Text(tag).font(.system(size: r * 0.5, weight: .heavy)).foregroundColor(.white), at: p)
            }
        }
    }
}
