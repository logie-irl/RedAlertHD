import SwiftUI
import GameCore

/// The player's saved battles: carry one on, watch it again from the first move, or delete it.
struct SavedBattlesView: View {
    var onStart: (GameViewModel) -> Void
    var onBack: () -> Void
    @State private var saves: [(url: URL, file: SaveFile)] = []

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.08, blue: 0.07).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("SAVED BATTLES").font(Palette.title(30)).tracking(3).foregroundStyle(Palette.accent)
                    Spacer()
                    Button("Back") { onBack() }.keyboardShortcut(.cancelAction)
                }
                Text("Save a battle from the gear menu while you play. Each save also holds the whole battle so far, so it can be watched again.")
                    .font(Palette.body(13)).foregroundStyle(Palette.dim)
                if saves.isEmpty {
                    Spacer()
                    Text("No saved battles yet.").font(Palette.body(16)).foregroundStyle(Palette.dim).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(saves, id: \.url) { entry in row(entry.url, entry.file) }
                        }
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: 980)
        }
        .onAppear { saves = SaveStore.list() }
    }

    private func row(_ url: URL, _ file: SaveFile) -> some View {
        let s = file.state
        var progress = "Turn \(s.turn)"
        if let w = s.winner { progress = "Won by the " + s.nation(of: w).displayName }
        let medals = "\(s.sideName(.british)) \(s.medalCount(.british)) · \(s.sideName(.german)) \(s.medalCount(.german)) medals"
        let how = file.hotseat ? "Two players" : "You command the \(s.sideName(file.humanSide)) · \((file.difficulty ?? .commander).displayName)"
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(file.scenario.name).font(Palette.title(16)).foregroundStyle(Palette.text)
                Text(progress + " · " + medals).font(Palette.body(12)).foregroundStyle(Palette.dim)
                Text("\(how) · saved \(file.savedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(Palette.body(11)).foregroundStyle(Palette.dim)
            }
            Spacer()
            Button("Continue") { onStart(GameViewModel(restoring: file)) }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                .disabled(s.winner != nil)
            Button("Watch replay") { onStart(GameViewModel(replaying: file)) }
                .disabled(s.history.isEmpty)
            Button(role: .destructive) {
                SaveStore.delete(url)
                saves = SaveStore.list()
            } label: { Image(systemName: "trash") }
                .help("Delete this save")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accent.opacity(0.25), lineWidth: 1))
    }
}

/// The level of the computer opponent, in the game's own menu style. Stored for every new battle.
struct DifficultyMenu: View {
    @AppStorage("ai.difficulty") private var raw = AIDifficulty.commander.rawValue
    private var level: AIDifficulty { AIDifficulty(rawValue: raw) ?? .commander }

    var body: some View {
        Menu {
            ForEach(AIDifficulty.allCases, id: \.self) { d in
                Button { raw = d.rawValue } label: {
                    if d == level { Label(d.displayName, systemImage: "checkmark") } else { Text(d.displayName) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text("Opponent: \(level.displayName)").font(Palette.body(13)).foregroundStyle(Palette.text).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.accent)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(level.summary)
        .accessibilityLabel("Computer opponent: \(level.displayName)")
    }
}

/// Set up a generated battle: choices on the left, the battlefield they give on the right.
struct SkirmishView: View {
    var onStart: (GameViewModel) -> Void
    var onBack: () -> Void
    @State private var options = SkirmishOptions()
    @State private var seed = UInt64.random(in: 1...999_999)
    @State private var playGerman = false
    @State private var hotseat = false

    private var scenario: ScenarioDefinition { Skirmish.make(options, seed: seed) }
    private var lower: Nation { options.french ? .french : (options.canadian ? .canadian : .british) }
    private static let brass = Color(red: 0.45, green: 0.38, blue: 0.2)

    var body: some View {
        // The preview is painted in the ground of the chosen year.
        let _ = (Palette.groundYear = options.year)
        return ZStack {
            MenuBackdrop(dimmed: true).ignoresSafeArea()
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("SKIRMISH").font(Palette.title(32)).tracking(4).foregroundStyle(Palette.accent)
                    Spacer()
                    Button("Back") { onBack() }.keyboardShortcut(.cancelAction)
                }
                HStack(alignment: .top, spacing: 24) {
                    choices.frame(width: 430)
                    preview
                }
            }
            .padding(36)
            .frame(maxWidth: 1240)
        }
    }

    // MARK: Left: the choices

    private var choices: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("YEAR") {
                HStack(spacing: 6) {
                    ForEach(1914...1918, id: \.self) { year in yearButton(year) }
                }
                Text(Self.yearNote(options.year)).font(Palette.body(11)).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            group("ARMIES") {
                HStack(spacing: 8) {
                    armyBadge(.british, selected: lower == .british) { options.french = false; options.canadian = false }
                    armyBadge(.canadian, selected: lower == .canadian) { options.french = false; options.canadian = true }
                    armyBadge(.french, selected: lower == .french) { options.french = true; options.canadian = false }
                    Text("v.").font(Palette.body(12)).foregroundStyle(Palette.dim)
                    armyBadge(.german, selected: true, fixed: true) {}
                }
            }
            group("YOU COMMAND") {
                HStack(spacing: 10) {
                    commandBadge(lower, selected: !hotseat && !playGerman) { hotseat = false; playGerman = false }
                    commandBadge(.german, selected: !hotseat && playGerman) { hotseat = false; playGerman = true }
                    chip("Two players", selected: hotseat) { hotseat = true }
                }
                if !hotseat { DifficultyMenu().frame(width: 250) }
                HouseCardsToggle()
            }
            group("GROUND") {
                HStack(spacing: 6) {
                    ForEach(SkirmishOptions.Ground.allCases, id: \.self) { g in
                        chip(g.displayName, selected: options.ground == g) { options.ground = g }
                    }
                }
            }
            group("SIZE") {
                HStack(spacing: 6) {
                    ForEach(SkirmishOptions.Size.allCases, id: \.self) { size in
                        chip(size.displayName + " · " + String(size.units), selected: options.size == size) { options.size = size }
                    }
                }
                Toggle("Tanks and field guns", isOn: $options.tanks)
                    .toggleStyle(.switch).tint(Self.brass)
                    .font(Palette.body(13)).foregroundStyle(options.year >= 1916 ? Palette.text : Palette.dim)
                    .disabled(options.year < 1916)
                    .help("From 1916. The Germans bring field guns until their own tanks arrive in 1918.")
                Toggle("Objectives in the middle ground", isOn: $options.objectives)
                    .toggleStyle(.switch).tint(Self.brass).font(Palette.body(13)).foregroundStyle(Palette.text)
                    .help("One to three hexes worth a medal each to whichever side stands on them.")
                Toggle("Special personnel", isOn: $options.personnel)
                    .toggleStyle(.switch).tint(Self.brass).font(Palette.body(13)).foregroundStyle(Palette.text)
                    .help("Each side adds one to three figures of its choice before the battle: Officers, Bombers, Marksmen and the rest.")
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.3), lineWidth: 1))
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Palette.title(11)).tracking(2).foregroundStyle(Palette.dim)
            content()
        }
    }

    /// A year with the colour of its ground beneath it: green fields in 1914, brown waste by 1918.
    private func yearButton(_ year: Int) -> some View {
        let wear = Double(year - 1914) / 4
        let ground = Color(red: 0.30 + 0.12 * wear, green: 0.44 - 0.16 * wear, blue: 0.20 - 0.06 * wear)
        let selected = options.year == year
        return Button { options.year = year } label: {
            VStack(spacing: 0) {
                Text(String(year)).font(Palette.title(15)).foregroundStyle(selected ? Palette.text : Palette.dim)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                ground.frame(height: 9)
            }
            .background(Color.black.opacity(selected ? 0.75 : 0.4))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Palette.accent : Palette.accent.opacity(0.2), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(year))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static func yearNote(_ year: Int) -> String {
        switch year {
        case ...1914: return "Open warfare: no trenches yet, green fields, caps and spiked helmets."
        case 1915: return "The lines have dug in: trenches and wire on both sides."
        case 1916: return "No-man's-land is shelled before the battle. The first tanks may appear."
        case 1917: return "Churned, cratered ground. Mark IV tanks replace the Mark I."
        default: return "Scarred wasteland. The Germans may field their own A7V tanks."
        }
    }

    private func armyBadge(_ nation: Nation, selected: Bool, fixed: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                SideEmblem(side: nation == .german ? .german : .british, height: 20, nation: nation)
                Text(nation.adjective).font(Palette.body(12)).foregroundStyle(selected ? Palette.text : Palette.dim)
            }
            .frame(width: 80, height: 62)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(selected ? 0.75 : 0.35)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected && !fixed ? Palette.accent : Palette.accent.opacity(0.2), lineWidth: selected && !fixed ? 2 : 1))
            .opacity(selected ? 1 : 0.7)
        }
        .buttonStyle(.plain)
        .disabled(fixed)
        .accessibilityLabel(nation.displayName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func commandBadge(_ nation: Nation, selected: Bool, action: @escaping () -> Void) -> some View {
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

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Palette.body(13)).foregroundStyle(selected ? Palette.text : Palette.dim)
                .padding(.horizontal, 12).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(selected ? 0.75 : 0.35)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Palette.accent : Palette.accent.opacity(0.2), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Right: the battlefield

    private var preview: some View {
        let sc = scenario
        return VStack(alignment: .leading, spacing: 12) {
            ScenarioMapPreview(scenario: sc)
                .aspectRatio(1.25, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.3), lineWidth: 1))
                .id("\(seed)-\(options.year)-\(options.ground.rawValue)-\(options.size.rawValue)-\(options.tanks)-\(options.french)-\(options.canadian)-\(options.objectives)")
                .accessibilityLabel("Preview of the battlefield")
            HStack(spacing: 12) {
                Button { seed = UInt64.random(in: 1...999_999) } label: { Label("Different ground", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Lay the same kind of battlefield out afresh")
                Text("Battlefield no. \(seed) · first to \(sc.medalsToWin) medals")
                    .font(Palette.body(12)).foregroundStyle(Palette.dim)
                Spacer()
                Button {
                    onStart(GameViewModel(mode: hotseat ? .hotseat : .vsAI, scenario: sc,
                                          humanSide: playGerman && !hotseat ? .german : .british))
                } label: {
                    Text("BEGIN").font(Palette.title(17)).tracking(2).foregroundStyle(Palette.text)
                        .padding(.horizontal, 30).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Self.brass))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// Text size for the whole interface. In a menu it shows as a submenu; elsewhere as a pop-up.
struct TextSizePicker: View {
    @AppStorage(Palette.textScaleKey) private var scale = 1.0

    var body: some View {
        Picker("Text size", selection: $scale) {
            ForEach(Palette.textSizes.indices, id: \.self) { i in
                Text(Palette.textSizes[i].name).tag(Palette.textSizes[i].scale)
            }
        }
        .help("Makes the writing in panels, menus, briefings and the rules reference larger or smaller.")
    }
}

/// Whether new battles add the game's own house cards to the Combat deck. One setting, shown
/// wherever a battle is set up. A battle keeps the deck it started with.
struct HouseCardsToggle: View {
    static let key = "rules.houseCards"
    @AppStorage(HouseCardsToggle.key) private var on = false

    var body: some View {
        Toggle("House cards", isOn: $on)
            .toggleStyle(.switch).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            .font(Palette.body(12)).foregroundStyle(Palette.text)
            .fixedSize()
            .help("Adds this game's own cards to the Combat deck. They are not part of the board game. So far: Strafing Run, three copies, 2 HQ: an aircraft attacks any one enemy soldier unit with 4 dice.")
    }
}
