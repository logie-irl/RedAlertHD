import SwiftUI
import GameCore

/// The campaign screen: the campaigns on the left, and for the chosen one a map of its sectors.
/// Pick a sector on the front and fight for it. A win takes it; a loss brings a counter-attack
/// that pushes the front back. Reach the far side of the map to win the campaign.
struct CampaignView: View {
    var onStart: (GameViewModel) -> Void
    var onBack: () -> Void

    @State private var campaigns: [Campaign] = []
    @State private var progress: [String: CampaignProgress] = [:]
    @State private var selected: String?
    @State private var target: Int?
    @State private var playGerman = false
    @State private var confirmRestart = false
    @AppStorage("campaign.selected") private var remembered = ""
    @AppStorage("campaign.carryOver") private var carryOver = true

    private static let brass = Color(red: 0.45, green: 0.38, blue: 0.2)
    private var campaign: Campaign? { campaigns.first { $0.name == selected } }

    var body: some View {
        ZStack {
            MenuBackdrop(dimmed: true).ignoresSafeArea()
            Color.black.opacity(0.66).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("HISTORICAL CAMPAIGN").font(Palette.title(32)).tracking(4).foregroundStyle(Palette.accent)
                    Spacer()
                    Button("Back") { onBack() }.keyboardShortcut(.cancelAction)
                }
                HStack(alignment: .top, spacing: 22) {
                    list.frame(width: 330)
                    if let campaign { detail(campaign) } else { Spacer() }
                }
            }
            .padding(36)
            .frame(maxWidth: 1320)
        }
        .onAppear {
            campaigns = CampaignCatalogue.all()
            progress = CampaignStore.all()
            selected = campaigns.contains { $0.name == remembered } ? remembered : campaigns.first?.name
        }
        .onChange(of: selected) { _, new in remembered = new ?? ""; target = nil }
        .confirmationDialog("Start this campaign again? Its progress will be cleared.", isPresented: $confirmRestart) {
            Button("Start again", role: .destructive) {
                if let name = selected { CampaignStore.set(nil, for: name); progress[name] = nil; target = nil }
            }
        }
    }

    // MARK: The campaigns

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(campaigns) { c in
                    let p = progress[c.name]
                    Button { selected = c.name } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                SideEmblem(side: .british, height: 11, nation: c.nation(of: .british))
                                Text(c.name).font(Palette.title(14)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                            }
                            Text(status(c, p)).font(Palette.body(11)).foregroundStyle(Palette.dim)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(selected == c.name ? 0.75 : 0.4)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected == c.name ? Palette.accent : Palette.accent.opacity(0.2),
                                                                                lineWidth: selected == c.name ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == c.name ? .isSelected : [])
                }
            }
        }
    }

    private func status(_ c: Campaign, _ p: CampaignProgress?) -> String {
        guard let p else { return "\(c.sectors.count) sectors · not begun" }
        if p.isWon { return "Won in \(p.battlesFought) battles · \(p.verdict)" }
        return "\(p.held.count) of \(c.sectors.count) sectors held · \(p.victories) won, \(p.defeats) lost"
    }

    // MARK: The chosen campaign

    private func detail(_ c: Campaign) -> some View {
        let saved = progress[c.name]
        let p = saved ?? CampaignProgress(name: c.name, side: playGerman ? .german : .british, length: c.sectors.count)
        let open = p.targets
        let aim = target.flatMap { open.contains($0) ? $0 : nil } ?? open.first
        let bonus = aim.map { carryOver ? p.hqBonus(for: $0) : 0 } ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text(c.blurb + " The arrows show every attack open to you: click a sector to choose it, and reach the far side to win.")
                .font(Palette.body(13)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            CampaignMap(campaign: c, progress: p, selected: aim) { target = $0 }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.3), lineWidth: 1))
            if let last = saved?.results.last, last.sector < c.sectors.count {
                Text(report(c, last, won: p.isWon)).font(Palette.body(13)).foregroundStyle(Palette.text)
            }
            HStack(spacing: 12) {
                if saved == nil {
                    Text("COMMAND").font(Palette.title(11)).tracking(2).foregroundStyle(Palette.dim)
                    sideChip(c.nation(of: .british), selected: !playGerman) { playGerman = false }
                    sideChip(c.nation(of: .german), selected: playGerman) { playGerman = true }
                } else {
                    Button("Start again") { confirmRestart = true }
                    Text("Medals \(p.medalsFor) for, \(p.medalsAgainst) against").font(Palette.body(12)).foregroundStyle(Palette.dim)
                }
                DifficultyMenu().frame(width: 200)
                HouseCardsToggle()
                Toggle("Carry-over", isOn: $carryOver)
                    .toggleStyle(.switch).tint(Self.brass).font(Palette.body(12)).foregroundStyle(Palette.text)
                    .help("Extra HQ tokens for the attacker: 2 when the last battle was won, and 1 for each held sector beside the target after the first. Never more than 4.")
                Spacer()
                if let aim {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button { begin(c, progress: p, sector: aim) } label: {
                            Text("ATTACK: \(Campaign.shortName(c.sectors[aim]).uppercased())")
                                .font(Palette.title(15)).tracking(1.5).foregroundStyle(Palette.text).lineLimit(1)
                                .padding(.horizontal, 24).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Self.brass))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                        if bonus > 0 {
                            Text("You start with \(bonus) extra HQ token\(bonus == 1 ? "" : "s")").font(Palette.body(11)).foregroundStyle(Palette.accent)
                        }
                    }
                } else if p.isWon {
                    Text("CAMPAIGN WON · \(p.verdict.uppercased())").font(Palette.title(15)).tracking(1.5).foregroundStyle(Palette.accent)
                }
            }
        }
    }

    private func report(_ c: Campaign, _ r: CampaignProgress.BattleResult, won: Bool) -> String {
        let place = Campaign.shortName(c.sectors[r.sector])
        let score = "\(r.medalsFor) medals to \(r.medalsAgainst)"
        if r.won {
            return won ? "\(place) is taken, \(score). The line is broken and the campaign is won." : "\(place) is taken, \(score). The front moves forward."
        }
        if let lost = r.lost, lost < c.sectors.count {
            return "Beaten at \(place), \(score). The counter-attack retakes \(Campaign.shortName(c.sectors[lost])) and the front falls back."
        }
        return "Beaten at \(place), \(score). The line stands where it was."
    }

    private func sideChip(_ nation: Nation, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SideEmblem(side: nation == .german ? .german : .british, height: 13, nation: nation)
                Text(nation.adjective).font(Palette.body(13)).foregroundStyle(selected ? Palette.text : Palette.dim)
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(selected ? 0.75 : 0.35)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Palette.accent : Palette.accent.opacity(0.2), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Command the " + nation.displayName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func begin(_ c: Campaign, progress p: CampaignProgress, sector: Int) {
        if progress[c.name] == nil {
            CampaignStore.set(p, for: c.name)
            progress[c.name] = p
        }
        let vm = GameViewModel(mode: .vsAI, scenario: c.battle(for: sector, progress: p, carryOver: carryOver), humanSide: p.side)
        vm.campaign = CampaignLink(name: c.name, sector: sector)
        onStart(vm)
    }
}

/// The map: one territory for each sector, in lanes running from the start line on the left to the
/// final objectives on the right. Held ground carries the player's colours, the rest the enemy's.
/// Sectors open to attack are outlined in brass; click one to choose it.
struct CampaignMap: View {
    let campaign: Campaign
    let progress: CampaignProgress
    let selected: Int?
    var onSelect: (Int) -> Void = { _ in }

    private var seed: UInt64 { campaign.name.unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) } }
    /// When the map came on screen, so the last battle's result can flash for a moment.
    @State private var shownAt = Date().timeIntervalSinceReferenceDate
    @Environment(\.controlActiveState) private var windowState
    @AppStorage(Palette.saveEnergyKey) private var saveEnergy = true

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / Double(Palette.frameRate(saving: saveEnergy, active: windowState != .inactive, full: 30)))) { timeline in
                Canvas { ctx, size in
                    draw(&ctx, size, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                let shapes = Self.territories(count: progress.length, rows: progress.rows, in: geo.size, seed: seed)
                if let k = shapes.firstIndex(where: { Self.contains($0, point) }), progress.canAttack(k) { onSelect(k) }
            }
        }
        .onAppear { shownAt = Date().timeIntervalSinceReferenceDate }
        .onChange(of: progress.results.count) { _, _ in shownAt = Date().timeIntervalSinceReferenceDate }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityAdjustableAction { direction in
            let open = progress.targets
            guard !open.isEmpty else { return }
            let at = selected.flatMap { open.firstIndex(of: $0) } ?? 0
            onSelect(open[(at + (direction == .increment ? 1 : open.count - 1)) % open.count])
        }
    }

    private var summary: String {
        if progress.isWon { return "Campaign map. The campaign is won." }
        let open = progress.targets.map { Campaign.shortName(campaign.sectors[$0]) }.joined(separator: ", ")
        let aim = selected.map { ". Chosen: " + Campaign.shortName(campaign.sectors[$0]) } ?? ""
        return "Campaign map. \(progress.held.count) of \(progress.length) sectors held. Open to attack: \(open)\(aim)."
    }

    private static func colour(_ nation: Nation) -> Color {
        switch nation.parent {
        case .french: return Palette.french
        case .german: return Palette.german
        default: return Palette.british
        }
    }

    /// The territories, as polygons that share their jagged borders: sector k lies in column
    /// k / rows (left to right) and lane k % rows (top to bottom).
    static func territories(count: Int, rows: Int, in size: CGSize, seed: UInt64) -> [[CGPoint]] {
        let rows = max(1, rows)
        let cols = max(1, (count + rows - 1) / rows)
        let inset: CGFloat = 18
        let lead: CGFloat = 62                 // open margin on the left, where attacks cross the start line
        let w = (size.width - inset * 2 - lead) / CGFloat(cols), h = (size.height - inset * 2) / CGFloat(rows)
        var state = seed &* 6364136223846793005 &+ 1442695040888963407
        func noise() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 2001) / 1000 - 1      // -1...1
        }
        // A lattice at half-cell steps; inner points are pushed about, the rim stays straight.
        var lattice: [[CGPoint]] = []
        for j in 0...(rows * 2) {
            var line: [CGPoint] = []
            for i in 0...(cols * 2) {
                let edgeX = i == 0 || i == cols * 2, edgeY = j == 0 || j == rows * 2
                let dx = edgeX ? 0 : noise() * w * 0.13, dy = edgeY ? 0 : noise() * h * 0.13
                line.append(CGPoint(x: inset + lead + CGFloat(i) * w / 2 + dx, y: inset + CGFloat(j) * h / 2 + dy))
            }
            lattice.append(line)
        }
        return (0..<count).map { k in
            let i = (k / rows) * 2, j = (k % rows) * 2
            return [lattice[j][i], lattice[j][i + 1], lattice[j][i + 2], lattice[j + 1][i + 2],
                    lattice[j + 2][i + 2], lattice[j + 2][i + 1], lattice[j + 2][i], lattice[j + 1][i]]
        }
    }

    /// Whether a point lies inside a polygon (crossing count).
    static func contains(_ polygon: [CGPoint], _ p: CGPoint) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// The three lattice points of a territory's edge towards a neighbour (see `territories`).
    private func edge(of k: Int, towards n: Int, in shapes: [[CGPoint]]) -> [CGPoint]? {
        let p = shapes[k]
        if n == k + progress.rows { return [p[2], p[3], p[4]] }     // the next column: right edge
        if n == k - progress.rows { return [p[6], p[7], p[0]] }     // the column behind: left edge
        if n == k + 1 { return [p[4], p[5], p[6]] }                 // the lane below
        if n == k - 1 { return [p[0], p[1], p[2]] }                 // the lane above
        return nil
    }

    private func middle(_ points: [CGPoint]) -> CGPoint {
        CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
    }

    /// The colours of an army's arrows, from the outside of the band to its core: the Union Jack's
    /// blue, white and red for the British; black and white for the Germans.
    private static func arrowColours(_ nation: Nation) -> [Color] {
        let navy = Color(red: 0.05, green: 0.16, blue: 0.45), white = Color(red: 0.96, green: 0.95, blue: 0.92)
        let red = Color(red: 0.80, green: 0.08, blue: 0.14)
        switch nation {
        case .german: return [white, Color(red: 0.06, green: 0.06, blue: 0.07), white]
        case .french: return [Color(red: 0.10, green: 0.22, blue: 0.58), white, red]
        case .canadian: return [red, white, navy]
        default: return [navy, white, red]
        }
    }

    /// A sweeping arrow as drawn on a staff map: a band that starts narrow inside the ground it
    /// comes from, bows towards its target and broadens into a barbed head. `grown` (0 to 1) is how
    /// far it has pushed out so far; `scale` narrows the whole shape for the inner colour bands.
    private func sweep(from a: CGPoint, bend c: CGPoint, to b: CGPoint, grown: CGFloat, width: CGFloat, scale: CGFloat) -> Path {
        func at(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
        func normal(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            let dx = 2 * u * (c.x - a.x) + 2 * t * (b.x - c.x), dy = 2 * u * (c.y - a.y) + 2 * t * (b.y - c.y)
            let l = max(0.001, hypot(dx, dy))
            return CGPoint(x: -dy / l, y: dx / l)
        }
        let length = max(1, hypot(b.x - a.x, b.y - a.y))
        let headLength = min(width * 2.3, length * 0.42)
        let g = max(0.02, min(1, grown))
        let neck = max(0, g - headLength / length)                 // where the head begins
        let tipBack = (1 - scale) * headLength * 0.62 / length     // inner bands stop short of the point
        let tip = at(max(neck, g - tipBack))
        var left: [CGPoint] = [], right: [CGPoint] = []
        let steps = 22
        for i in 0...steps {
            let t = neck * CGFloat(i) / CGFloat(steps)
            // Narrow where it leaves its own ground, full width at the neck.
            let half = width * scale * (0.22 + 0.78 * pow(t / max(0.001, 1 - headLength / length), 0.75).clamped(0, 1)) / 2
            let p = at(t), n = normal(t)
            left.append(CGPoint(x: p.x + n.x * half, y: p.y + n.y * half))
            right.append(CGPoint(x: p.x - n.x * half, y: p.y - n.y * half))
        }
        let base = at(neck), n = normal(neck)
        let barb = width * scale * 1.15                             // half the width of the head
        let setBack = headLength * 0.16 * scale                     // the barbs sweep back a little
        let dir = CGPoint(x: n.y, y: -n.x)
        var path = Path()
        path.move(to: left[0])
        for p in left.dropFirst() { path.addLine(to: p) }
        path.addLine(to: CGPoint(x: base.x + n.x * barb - dir.x * setBack, y: base.y + n.y * barb - dir.y * setBack))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: base.x - n.x * barb - dir.x * setBack, y: base.y - n.y * barb - dir.y * setBack))
        for p in right.reversed() { path.addLine(to: p) }
        path.closeSubpath()
        return path
    }

    /// Draw one arrow of attack in an army's colours. It pushes out of its own ground, holds, fades
    /// and pushes out again, so the map keeps showing where the blows can fall.
    private func attackArrow(from a: CGPoint, to b: CGPoint, bow: CGFloat, nation: Nation, bold: Bool, strength: Double,
                             size: CGFloat, time: Double, offset: Double, in ctx: inout GraphicsContext) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(1, hypot(dx, dy))
        let bend = CGPoint(x: (a.x + b.x) / 2 - dy / length * length * bow, y: (a.y + b.y) / 2 + dx / length * length * bow)
        // One cycle: 1.1 s pushing out, a long hold, half a second fading.
        let cycle = 4.6
        let phase = (time + offset).truncatingRemainder(dividingBy: cycle)
        let push = min(1, phase / 1.1)
        let grown = CGFloat(1 - pow(1 - push, 3))                   // fast at first, easing to a stop
        let fade = phase > cycle - 0.5 ? (cycle - phase) / 0.5 : 1
        let width = size * (bold ? 1.3 : 1)
        let colours = Self.arrowColours(nation)
        var g = ctx
        g.opacity = strength * fade
        let outer = sweep(from: a, bend: bend, to: b, grown: grown, width: width, scale: 1)
        g.fill(outer.offsetBy(dx: 2.5, dy: 3.5), with: .color(.black.opacity(0.45)))                 // a shadow, to lift it off the map
        g.fill(outer, with: .color(colours[0]))
        g.fill(sweep(from: a, bend: bend, to: b, grown: grown, width: width, scale: 0.62), with: .color(colours[1]))
        g.fill(sweep(from: a, bend: bend, to: b, grown: grown, width: width, scale: 0.27), with: .color(colours[2]))
        g.stroke(outer, with: .color(.black.opacity(0.85)), style: StrokeStyle(lineWidth: bold ? 1.6 : 1.1, lineJoin: .round))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, time: Double) {
        let count = min(progress.length, campaign.sectors.count)
        let shapes = Self.territories(count: progress.length, rows: progress.rows, in: size, seed: seed)
        let side = progress.side
        let mine = Self.colour(campaign.nation(of: side)), theirs = Self.colour(campaign.nation(of: side.opponent))
        let pulse = 0.5 + 0.5 * sin(time * 2.6)
        let red = Color(red: 0.85, green: 0.22, blue: 0.16)
        let sinceShown = time - shownAt
        let last = progress.results.last

        // 1. The ground: who holds what.
        for k in 0..<count {
            var path = Path()
            path.addLines(shapes[k])
            path.closeSubpath()
            let held = progress.holds(k), open = progress.canAttack(k), chosen = k == selected
            let fill: Color = held ? mine.opacity(0.55) : (chosen ? Palette.accent.opacity(0.24 + 0.16 * pulse) : theirs.opacity(open ? 0.42 : 0.26))
            ctx.fill(path, with: .color(fill))
            ctx.stroke(path, with: .color(Color.black.opacity(0.75)), lineWidth: 2)
            if chosen {
                ctx.stroke(path, with: .color(red.opacity(0.65 + 0.35 * pulse)), style: StrokeStyle(lineWidth: 3.5, lineJoin: .round, dash: [9, 5]))
            } else if open {
                ctx.stroke(path, with: .color(Palette.accent.opacity(0.75)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            // The last battle, for a moment after the map appears: taken ground lights up, lost ground flares red.
            if sinceShown < 2.6, let r = last, !progress.isWon || r.won {
                let fade = max(0, 1 - sinceShown / 2.6)
                if r.won && r.sector == k { ctx.fill(path, with: .color(.white.opacity(0.55 * fade))) }
                if !r.won && (r.lost == k || r.sector == k) { ctx.fill(path, with: .color(red.opacity((r.lost == k ? 0.6 : 0.3) * fade))) }
            }
        }

        // 2. The front line: every border between held ground and the enemy, and the start line
        //    where nothing beyond it is held yet. It crawls, so the eye finds it.
        var front = Path()
        for k in 0..<count {
            if progress.holds(k) {
                for n in progress.neighbours(of: k) where n < count && !progress.holds(n) {
                    if let e = edge(of: k, towards: n, in: shapes) { front.addLines(e) }
                }
            } else if progress.column(of: k) == 0 {
                let p = shapes[k]
                front.addLines([p[6], p[7], p[0]])
            }
        }
        ctx.stroke(front, with: .color(.black.opacity(0.6)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        ctx.stroke(front, with: .color(red.opacity(0.75 + 0.25 * pulse)),
                   style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [3, 7], dashPhase: CGFloat(time * 9)))

        // 3. The ways forward, as sweeping arrows in the attacker's colours: one into every sector
        //    open to attack, from each held sector beside it or across the start line. The chosen
        //    attack is drawn boldest and last, with fainter arrows showing where it would lead.
        if !progress.isWon {
            let nation = campaign.nation(of: side)
            var arrows: [(from: CGPoint, to: CGPoint, bow: CGFloat, chosen: Bool, strength: Double, offset: Double)] = []
            // Sized to the map: broad enough to read the colours, never so broad as to bury a name.
            let cellWidth = (shapes[0].map(\.x).max() ?? 0) - (shapes[0].map(\.x).min() ?? 0)
            let cellHeight = (shapes[0].map(\.y).max() ?? 0) - (shapes[0].map(\.y).min() ?? 0)
            let girth = min(30, max(13, min(cellWidth, cellHeight) * 0.085))
            func route(from h: Int, to k: Int) -> (CGPoint, CGPoint, CGFloat)? {
                guard let e = edge(of: h, towards: k, in: shapes) else { return nil }
                let from = middle(shapes[h]), across = e[1], centre = middle(shapes[k])
                // A move along a lane passes above the names; a move between lanes passes to their left.
                let sideways = abs(k - h) == 1 && progress.rows > 1
                let clear = sideways ? CGPoint(x: -cellWidth * 0.20, y: 0) : CGPoint(x: 0, y: -cellHeight * 0.17)
                // From the heart of the ground held, over the border, well into the target.
                let start = CGPoint(x: from.x + (across.x - from.x) * 0.08 + clear.x, y: from.y + (across.y - from.y) * 0.08 + clear.y)
                let end = CGPoint(x: across.x + (centre.x - across.x) * 0.66 + clear.x, y: across.y + (centre.y - across.y) * 0.66 + clear.y)
                return (start, end, sideways ? (k > h ? -0.20 : 0.20) : (progress.lane(of: k) % 2 == 0 ? -0.18 : 0.18))
            }
            for k in 0..<count where progress.canAttack(k) {
                let centre = middle(shapes[k])
                let supporters = progress.neighbours(of: k).filter { $0 < count && progress.holds($0) }
                for h in supporters {
                    if let r = route(from: h, to: k) { arrows.append((r.0, r.1, r.2, k == selected, k == selected ? 1 : 0.85, Double(h) * 0.37)) }
                }
                if supporters.isEmpty {
                    let across = shapes[k][7]                   // the middle of its left edge: the start line
                    let start = CGPoint(x: 4, y: across.y + cellHeight * 0.02)
                    let end = CGPoint(x: across.x + (centre.x - across.x) * 0.66, y: across.y + (centre.y - across.y) * 0.66 - cellHeight * 0.17)
                    arrows.append((start, end, progress.lane(of: k) % 2 == 0 ? -0.14 : 0.14, k == selected, k == selected ? 1 : 0.85, Double(k) * 0.41))
                }
            }
            // Where the chosen attack would open the way next.
            if let aim = selected, progress.canAttack(aim) {
                for n in progress.neighbours(of: aim) where n < count && !progress.holds(n) && !progress.canAttack(n) {
                    if let r = route(from: aim, to: n) { arrows.append((r.0, r.1, r.2, false, 0.42, 1.4 + Double(n) * 0.23)) }
                }
            }
            for a in arrows where !a.chosen {
                attackArrow(from: a.from, to: a.to, bow: a.bow, nation: nation, bold: false, strength: a.strength, size: girth, time: time, offset: a.offset, in: &ctx)
            }
            for a in arrows where a.chosen {
                attackArrow(from: a.from, to: a.to, bow: a.bow, nation: nation, bold: true, strength: 1, size: girth, time: time, offset: a.offset, in: &ctx)
            }
        }

        // 4. Flags and names, over everything.
        for k in 0..<count {
            let points = shapes[k]
            let held = progress.holds(k), open = progress.canAttack(k), chosen = k == selected
            let goal = progress.column(of: k) == progress.columns - 1
            let centre = middle(points)
            let cx = centre.x, cy = centre.y
            let width = (points.map(\.x).max() ?? 0) - (points.map(\.x).min() ?? 0)
            // Whose flag flies here; it stirs a little in the wind.
            let holder = campaign.nation(of: held ? side : side.opponent)
            let flagWidth: CGFloat = holder == .german ? 15 : 26, flagHeight: CGFloat = holder == .german ? 15 : 13
            let stir = CGFloat(sin(time * 1.7 + Double(k) * 1.3)) * 1.4
            ctx.opacity = held ? 1 : (open ? 0.8 : 0.5)
            ctx.draw(Image(nsImage: Emblems.emblem(holder)).interpolation(.high),
                     in: CGRect(x: cx - flagWidth / 2 + stir * 0.5, y: cy - 36 + stir, width: flagWidth, height: flagHeight))
            ctx.opacity = 1
            let tag = chosen ? "ATTACK HERE" : (goal && !held ? "OBJECTIVE" : "\(k + 1)")
            ctx.draw(Text(tag).font(Palette.title(10)).tracking(chosen || goal ? 1.5 : 0)
                .foregroundStyle(chosen ? Color(red: 0.95, green: 0.45, blue: 0.35) : (goal && !held ? Palette.accent : Palette.dim)),
                     at: CGPoint(x: cx, y: cy - 11))
            let label = ctx.resolve(Text(Campaign.shortName(campaign.sectors[k])).font(Palette.title(count > 12 ? 11 : 13))
                .foregroundStyle(held || open ? Palette.text : Palette.dim))
            let box = CGSize(width: max(40, width - 22), height: 44)
            let measured = label.measure(in: box)
            // A dark slip behind the name keeps it readable where an arrow passes under it.
            let slip = CGRect(x: cx - measured.width / 2 - 4, y: cy - 1, width: measured.width + 8, height: measured.height + 2)
            ctx.fill(Path(roundedRect: slip, cornerRadius: 3), with: .color(.black.opacity(0.45)))
            ctx.draw(label, in: CGRect(x: cx - measured.width / 2, y: cy, width: measured.width, height: measured.height))
            // What has happened here so far.
            let fought = progress.results.filter { $0.sector == k }
            if !fought.isEmpty {
                let wins = fought.filter(\.won).count, losses = fought.count - wins
                ctx.draw(Text("won \(wins) · lost \(losses)").font(Palette.body(10)).foregroundStyle(Palette.dim),
                         at: CGPoint(x: cx, y: cy + measured.height + 10))
            }
        }
    }
}

private extension CGFloat {
    func clamped(_ low: CGFloat, _ high: CGFloat) -> CGFloat { Swift.min(high, Swift.max(low, self)) }
}
