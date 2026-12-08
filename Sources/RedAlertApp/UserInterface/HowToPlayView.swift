import SwiftUI
import GameCore

/// The rules reference, laid out like a printed manual: a contents column, and cream pages with
/// numbered steps, call-out boxes and tables. All wording is our own summary of how this app plays.
struct HowToPlayView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var chapter: Chapter = .turn

    enum Chapter: String, CaseIterable, Identifiable {
        case turn = "The Turn"
        case command = "Command Cards"
        case units = "Units"
        case combat = "Battle Dice & Combat"
        case terrain = "Terrain"
        case artillery = "Reserve Artillery"
        case combatCards = "Combat Cards & HQ"
        case victory = "Victory Medals"
        case controls = "Controls"
        var id: String { rawValue }
        var number: Int { (Chapter.allCases.firstIndex(of: self) ?? 0) + 1 }
    }

    private static let paper = Color(red: 0.93, green: 0.89, blue: 0.78)
    private static let ink = Color(red: 0.14, green: 0.12, blue: 0.09)
    private static let red = Color(red: 0.55, green: 0.11, blue: 0.09)
    private static let rule = Color(red: 0.45, green: 0.36, blue: 0.20)
    private static let box = Color(red: 0.86, green: 0.80, blue: 0.64)

    var body: some View {
        HStack(spacing: 0) {
            contents
            page
        }
        .frame(width: 940, height: 660)
    }

    // MARK: Contents column

    private var contents: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("RED ALERT").font(Palette.title(17)).foregroundStyle(Palette.accent)
            Text("RULES OF PLAY").font(Palette.title(10)).tracking(2).foregroundStyle(Palette.dim).padding(.bottom, 14)
            ForEach(Chapter.allCases) { c in
                Button { chapter = c } label: {
                    HStack(spacing: 8) {
                        Text("\(c.number)").font(Palette.title(12)).frame(width: 16, alignment: .trailing)
                            .foregroundStyle(chapter == c ? Palette.accent : Palette.dim)
                        Text(c.rawValue).font(Palette.body(13))
                            .foregroundStyle(chapter == c ? Palette.text : Palette.dim)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6).padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 5).fill(chapter == c ? Color.white.opacity(0.09) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("A personal project for use with the board game. Not for sale or distribution. Red Alert: Space Fleet Warfare belongs to PSC Games and Richard Borg.")
                .font(Palette.body(9)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).padding(.top, 8)
        }
        .padding(18)
        .frame(width: 230)
        .frame(maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.10, blue: 0.08))
    }

    // MARK: Page

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(chapter.number)").font(.system(size: 44 * Palette.textScale, weight: .black, design: .serif)).foregroundStyle(Self.red)
                    Text(chapter.rawValue.uppercased()).font(.system(size: 26 * Palette.textScale, weight: .heavy, design: .serif)).tracking(1.5)
                        .foregroundStyle(Self.ink)
                }
                Rectangle().fill(Self.red).frame(height: 3)
                Rectangle().fill(Self.rule).frame(height: 1).padding(.top, -10)
                chapterBody
                HStack {
                    if chapter.number > 1 {
                        Button("‹ \(Chapter.allCases[chapter.number - 2].rawValue)") { chapter = Chapter.allCases[chapter.number - 2] }
                    }
                    Spacer()
                    Text("— \(chapter.number) —").font(.system(size: 11 * Palette.textScale, design: .serif)).foregroundStyle(Self.rule)
                    Spacer()
                    if chapter.number < Chapter.allCases.count {
                        Button("\(Chapter.allCases[chapter.number].rawValue) ›") { chapter = Chapter.allCases[chapter.number] }
                    }
                }
                .buttonStyle(.plain).font(.system(size: 12 * Palette.textScale, weight: .semibold, design: .serif)).foregroundStyle(Self.red)
                .padding(.top, 10)
            }
            .padding(34)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Self.paper)
        .id(chapter)
    }

    @ViewBuilder
    private var chapterBody: some View {
        switch chapter {
        case .turn:
            para("Players take turns. On your turn you work through five phases in order.")
            step(1, "Play a Command card", "Drag a card from your hand onto the map. It decides which units you may order this turn.")
            step(2, "Order units", "Units you may order have a gold ring. A unit is ordered the moment you move it or battle with it.")
            step(3, "Move", "Move every unit you want to move before any unit battles. Once the first shot is fired, movement is over.")
            step(4, "Battle", "Ordered units attack one at a time. The reserve artillery, if ordered, always fires first.")
            step(5, "End the turn", "Discard the Command card and draw a new one. Then draw a Combat card or take 2 HQ tokens.")
            note("REMEMBER", "A unit next to an enemy may only fight that enemy in close combat. It cannot fire at something further away.")
        case .command:
            para("The Command deck has 58 cards: 40 Section cards and 18 Tactic cards. Both players draw from the same deck.")
            heading("Section cards")
            para("The battlefield is split into Left, Centre and Right, seen from your own side. A Section card orders a number of units in the sections it names. The small diagram on the card shows how many in each.")
            table(["Card", "Orders"], [
                ["Recon", "1 unit in one section. Draw two cards at the end of the turn and keep one."],
                ["Probe", "2 units in one section"], ["Attack", "3 units in one section"],
                ["Assault", "Every battlefield unit in one section"],
                ["Recon in Force", "1 unit in each section"], ["Forward", "2 battlefield units in each section"],
                ["Out Flanked", "2 units on the Left and 2 on the Right"]
            ])
            note("ON THE LINE", "A unit standing on a line between two sections counts for either one, but only once.")
            heading("Tactic cards")
            para("Tactic cards (steel-blue) break the pattern: Artillery Bombard, Big Show, Counter Attack, Direct From HQ, Infantry Assault, Replacements, Rush & Rotation, Storm of Fire, Strike First and Whistles & Bugle Calls. Hover a card to read exactly what it does.")
        case .units:
            para("Each unit is a group of figures in one hex. Hits remove figures; a unit is wiped out when its last figure falls.")
            table(["Unit", "Figures", "Move", "Move and battle", "Dice by range (1, 2, 3…)", "Needs line of sight"],
                  UnitKind.allCases.map { (k: UnitKind) -> [String] in
                      let d = k.def
                      return [d.name, "\(d.maxStrength)", "\(d.moveAllowance)", d.moveAndFire == 0 ? "No" : "Up to \(d.moveAndFire)",
                              d.diceByRange.map(String.init).joined(separator: " · "), d.needsLOS ? "Yes" : "No"]
                  })
            note("BOMBERS", "An infantry unit with a Bomber rolls 1 extra die in close combat, and its Deadly results also hit at range 2.")
            para("Only infantry may gain ground: after a close combat that empties the enemy's hex, the attacker may move into it.")
            note("MACHINE GUN CROSS FIRE", "Two or more ordered machine guns may fire at the same enemy unit. Each gun counts its own dice and they are rolled as one roll, so the target's cover counts once, not once for each gun. Select a machine gun, tick the other guns under Cross Fire (or Shift-click them on the map), then click the target.")
        case .combat:
            para("Roll the number of battle dice for the unit and the range. Each die has six sides.")
            dieRow("person.fill", "Soldier (two sides)", "A hit. Terrain may let the target ignore some.")
            dieRow("burst.fill", "Burst", "Always a hit.")
            dieRow("xmark.octagon.fill", "Deadly", "A hit in close combat only.")
            dieRow("flag.fill", "Flag", "The target retreats 1 hex toward its own baseline. Terrain may let it ignore some.")
            dieRow("star.fill", "HQ", "The attacker gains 1 HQ token.")
            note("RETREATS", "A unit that cannot retreat loses a figure for each hex it could not take.")
            para("Before you confirm an attack, hover the target: the panel shows the dice, the terrain effects and the exact odds.")
        case .terrain:
            para("Terrain protects the unit standing in it by cancelling Soldier and Flag results, and some terrain ends movement.")
            table(["Terrain", "Movement", "Ignores vs fire", "Ignores in close combat", "Blocks sight"],
                  [Terrain.open, .woods, .building, .fortifiedBuilding, .ruins, .hills, .trench, .crater, .mineCrater, .sunkenLane].map { (t: Terrain) -> [String] in
                      let r = t.rules
                      func ig(_ s: Int, _ f: Int) -> String { s + f == 0 ? "—" : "\(s) Soldier, \(f) Flag" }
                      return [t.displayName, r.stopsMovement ? "Stop" : "Free",
                              ig(r.ignoreSoldiersRanged, r.ignoreFlagsRanged), ig(r.ignoreSoldiersClose, r.ignoreFlagsClose),
                              r.blocksLOS ? "Yes" : (r.elevated ? "Past it" : "No")]
                  })
            note("WIRE", "Wire stops movement, gives no protection, and costs a unit battling from it 1 die. Infantry may clear it instead of battling; a mortar's Burst blows it away.")
            para("A unit that enters forest or buildings rolls 1 die fewer that turn.")
        case .artillery:
            para("Some battles give a side reserve artillery off the board. It is ordered with Artillery Bombard, or with one order from a Section card.")
            step(1, "Press Fire artillery", "Choose how many targeting dice to buy: 1 HQ token each, up to the battery's strength.")
            step(2, "Pick the target hex", "The template shows the target and the six hexes around it, numbered clockwise.")
            step(3, "Roll the targeting dice", "Dice that match each other land on the target. Each other die lands on its numbered hex.")
            step(4, "Roll for effect", "On the target, Burst and Deadly hit; around it only Bursts. Soldiers hit unless terrain stops them.")
            note("DIRECT HIT", "Three or more matching dice leave a shell crater on the target and ignore its cover.")
        case .combatCards:
            para("The Combat deck has 40 cards. Each has an HQ cost on its red seal, paid in HQ tokens when you play it.")
            table(["When", "How it works"], [
                ["On your turn", "Most cards are played with your Command card, before you order units. A few are played with one attack."],
                ["On the enemy's turn", "Reaction cards are offered to you at the right moment. Choose Play or Pass."],
                ["Limit", "One Combat card each per turn: one for the active player, one for the defender."],
                ["End of turn", "Draw 1 Combat card (hand limit 5) or take 2 HQ. If you played none, you may first turn one in for 1 HQ."]
            ])
            note("HQ TOKENS", "You earn HQ from HQ results on your battle dice and at the end of your turn. Spend them on Combat cards and artillery.")
        case .victory:
            para("The first side to reach the scenario's number of Victory Medals wins at once. The goal and every objective are in the top bar.")
            table(["Medal", "How you earn it"], [
                ["Unit", "1 medal for each enemy unit wiped out."],
                ["Temporary objective", "Held while you occupy the hex or group; lost when you leave."],
                ["Permanent objective", "Yours for the rest of the battle once taken."],
                ["Majority objective", "Held by whoever occupies more of the group's hexes."],
                ["Breakthrough", "In some battles, 1 medal for each unit that leaves by the enemy's baseline."]
            ])
        case .controls:
            table(["Action", "How"], [
                ["Play a Command card", "Drag it onto the map, or Tab to it and press Return"],
                ["Read a card", "Hover it; click the card in play to read it in full"],
                ["Select, move, attack", "Click a unit, then a green hex to move or a red hex to attack"],
                ["Fire the artillery", "⌘A, then click the target hex"],
                ["End the turn", "⌘↩"],
                ["Zoom", "+ and −, or pinch. 0 fits the whole battlefield"],
                ["Pan", "Scroll"],
                ["Grid, sound, side panel", "G, M, ⌘["],
                ["Battle log, ground, speed", "The gear menu"]
            ])
        }
    }

    // MARK: Building blocks

    private func para(_ text: String) -> some View {
        Text(text).font(.system(size: 14 * Palette.textScale, design: .serif)).foregroundStyle(Self.ink)
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 13 * Palette.textScale, weight: .heavy, design: .serif)).tracking(1.2)
            .foregroundStyle(Self.red).padding(.top, 6)
    }

    private func step(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.system(size: 15 * Palette.textScale, weight: .black, design: .serif)).foregroundStyle(Self.paper)
                .frame(width: 28, height: 28).background(Circle().fill(Self.red))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15 * Palette.textScale, weight: .bold, design: .serif)).foregroundStyle(Self.ink)
                Text(text).font(.system(size: 13 * Palette.textScale, design: .serif)).foregroundStyle(Self.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func note(_ label: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label).font(.system(size: 10 * Palette.textScale, weight: .heavy, design: .serif)).tracking(1).foregroundStyle(Self.paper)
                .padding(.horizontal, 7).padding(.vertical, 4).background(Self.red)
            Text(text).font(.system(size: 13 * Palette.textScale, design: .serif)).italic().foregroundStyle(Self.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.box)
        .overlay(Rectangle().strokeBorder(Self.rule.opacity(0.7), lineWidth: 1))
    }

    private func dieRow(_ symbol: String, _ name: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Color(red: 0.97, green: 0.94, blue: 0.86))
                RoundedRectangle(cornerRadius: 7).strokeBorder(Self.rule, lineWidth: 1.5)
                Image(systemName: symbol).font(.system(size: 17 * Palette.textScale, weight: .bold)).foregroundStyle(Self.ink)
            }
            .frame(width: 38, height: 38)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            Text(name).font(.system(size: 14 * Palette.textScale, weight: .bold, design: .serif)).foregroundStyle(Self.ink).frame(width: 150, alignment: .leading)
            Text(text).font(.system(size: 13 * Palette.textScale, design: .serif)).foregroundStyle(Self.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// A ruled table with a dark header row, like the reference tables in a printed rulebook.
    private func table(_ headers: [String], _ rows: [[String]]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                    Text(h.uppercased()).font(.system(size: 10 * Palette.textScale, weight: .heavy, design: .serif)).tracking(0.8)
                        .foregroundStyle(Self.paper)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(Self.ink)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { j, cell in
                        Text(cell).font(.system(size: 12.5 * Palette.textScale, weight: j == 0 ? .bold : .regular, design: .serif))
                            .foregroundStyle(Self.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .background(i % 2 == 0 ? Self.paper : Self.box.opacity(0.7))
                    }
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Self.rule, lineWidth: 1))
    }
}
