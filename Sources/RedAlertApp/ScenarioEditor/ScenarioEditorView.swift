import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GameCore

/// Where the editor keeps its work: the scenario being edited (so a playtest can come back to it)
/// and the finished scenarios, which go in the same folder Choose a Battle reads.
enum EditorStore {
    static let group = "My Scenarios"
    private static var draftURL: URL { SaveStore.base.appendingPathComponent("editor-draft.json") }

    static func loadDraft() -> ScenarioDefinition? {
        guard let data = try? Data(contentsOf: draftURL) else { return nil }
        return try? JSONDecoder().decode(ScenarioDefinition.self, from: data)
    }

    static func saveDraft(_ s: ScenarioDefinition) {
        try? FileManager.default.createDirectory(at: SaveStore.base, withIntermediateDirectories: true)
        try? JSONEncoder().encode(s).write(to: draftURL, options: .atomic)
    }

    static func url(forID id: String) -> URL { ScenarioLibrary.userFolder.appendingPathComponent("\(id).json") }

    static func data(_ s: ScenarioDefinition) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(s)
    }

    static func save(_ s: ScenarioDefinition) throws {
        guard let id = s.id else { return }
        try FileManager.default.createDirectory(at: ScenarioLibrary.userFolder, withIntermediateDirectories: true)
        try data(s).write(to: url(forID: id), options: .atomic)
    }

    static func saved() -> [ScenarioDefinition] { ScenarioLibrary.all().filter { $0.campaign == group } }
}

/// The scenario editor: tools on the left, the battlefield in the middle, the scenario's details
/// on the right. Click or drag on the map to use the chosen tool.
struct ScenarioEditorView: View {
    var onPlaytest: (GameViewModel) -> Void
    var onBack: () -> Void

    enum Tool: Equatable {
        case terrain(Character), turn, wire, crater, fortified, unit, removeUnit, objective
    }

    @State private var draft: ScenarioDefinition = EditorStore.loadDraft() ?? .blank(name: "My Scenario")
    @State private var tool: Tool = .terrain("t")
    @State private var unitSide: Side = .british
    @State private var unitKind: UnitKind = .infantry
    @State private var tankModel: TankModel = .markIVMale
    @State private var specialist: Specialist?
    @State private var strength = 0                 // 0 = full strength
    @State private var objectiveIndex: Int?
    @State private var undoStack: [ScenarioDefinition] = []
    @State private var lastHex: HexCoord?
    @State private var strokeAdds = true
    @State private var message = ""
    @State private var library: [ScenarioDefinition] = []
    @State private var confirmNew = false
    @State private var confirmDelete = false

    private static let brass = Color(red: 0.45, green: 0.38, blue: 0.2)
    private static let terrainOrder: [Character] = Array(".tcfhbrBk=ms~R+xCS")

    private var year: Int { Palette.historicalYear(of: draft) ?? 1916 }
    private var lower: Nation { draft.nation(of: .british) }

    var body: some View {
        let _ = (Palette.groundYear = year)
        return ZStack {
            Color(red: 0.07, green: 0.08, blue: 0.07).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { tools.padding(14) }.frame(width: 250).background(Color.black.opacity(0.45))
                    mapArea
                    ScrollView { details.padding(14) }.frame(width: 330).background(Color.black.opacity(0.45))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { library = ScenarioLibrary.all() }
        .onDisappear { EditorStore.saveDraft(draft) }
        .confirmationDialog("Start a new scenario? Anything not saved will be lost.", isPresented: $confirmNew) {
            Button("New scenario", role: .destructive) { change { draft = .blank(name: "My Scenario") }; objectiveIndex = nil; message = "" }
        }
        .confirmationDialog("Delete the saved copy of this scenario?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { deleteSaved() }
        }
    }

    // MARK: Header: file actions

    private var header: some View {
        HStack(spacing: 12) {
            Button { EditorStore.saveDraft(draft); onBack() } label: { Label("Menu", systemImage: "chevron.left") }
                .buttonStyle(.plain).foregroundStyle(Palette.dim).keyboardShortcut(.cancelAction)
            Text("SCENARIO EDITOR").font(Palette.title(22)).tracking(3).foregroundStyle(Palette.accent)
            Spacer()
            Text(message).font(Palette.body(12)).foregroundStyle(Palette.text).lineLimit(2)
            Button("Undo") { undo() }.disabled(undoStack.isEmpty).keyboardShortcut("z", modifiers: .command)
            Button("New") { confirmNew = true }
            Menu("Open") {
                let mine = library.filter { $0.campaign == EditorStore.group }
                if mine.isEmpty { Text("No saved scenarios yet") }
                ForEach(mine.indices, id: \.self) { i in
                    Button(mine[i].name) { open(mine[i], asCopy: false) }
                }
                Divider()
                Menu("Start from a copy of…") {
                    ForEach(library.indices, id: \.self) { i in
                        Button(library[i].name) { open(library[i], asCopy: true) }
                    }
                }
                Button("Import scenario files…") { _ = ScenarioLibrary.importWithPanel(); library = ScenarioLibrary.all() }
            }
            .fixedSize()
            Button("Save") { save() }.keyboardShortcut("s", modifiers: .command)
            Button("Export…") { export() }
            if draft.id != nil { Button("Delete") { confirmDelete = true } }
            Menu("Playtest") {
                Button("Command the \(lower.adjective) side") { playtest(.vsAI, .british) }
                Button("Command the German side") { playtest(.vsAI, .german) }
                Button("Two players") { playtest(.hotseat, .british) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.black.opacity(0.6))
    }

    // MARK: Left: tools

    private var tools: some View {
        VStack(alignment: .leading, spacing: 14) {
            group("GROUND") {
                Button { resetGround() } label: {
                    Label("Reset to grassland", systemImage: "leaf").frame(maxWidth: .infinity)
                }
                .help("Turn every hex back to open countryside and clear wire, craters and fortified positions. Units and objectives stay. Undo brings it all back.")
                .padding(.bottom, 4)
                ForEach(Self.terrainOrder, id: \.self) { code in
                    if let terrain = ScenarioDefinition.legend[code] {
                        toolRow(.terrain(code), terrain.displayName) {
                            RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: Palette.terrainFill(terrain))).frame(width: 18, height: 14)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.5)))
                        }
                    }
                }
            }
            group("DIRECTION") {
                toolRow(.turn, "Turn a road or bridge") { Image(systemName: "arrow.clockwise").frame(width: 18) }
                Text("Each click turns it 30°. Clicking a road or bridge again with its own ground tool does the same.")
                    .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            group("ON THE GROUND") {
                toolRow(.wire, "Wire") { Image(systemName: "scribble").frame(width: 18) }
                toolRow(.crater, "Shell crater") { Image(systemName: "circle.dotted").frame(width: 18) }
                toolRow(.fortified, "Fortified position") { Image(systemName: "shield").frame(width: 18) }
            }
            group("UNITS") {
                Picker("Side", selection: $unitSide) {
                    Text(lower.adjective).tag(Side.british)
                    Text("German").tag(Side.german)
                }
                .pickerStyle(.segmented).labelsHidden()
                Picker("Type", selection: $unitKind) {
                    ForEach(UnitKind.allCases, id: \.self) { Text($0.def.name).tag($0) }
                }
                .labelsHidden()
                if unitKind == .tank {
                    Picker("Model", selection: $tankModel) {
                        ForEach(TankModel.allCases, id: \.self) { Text($0.spec.name).tag($0) }
                    }
                    .labelsHidden()
                } else {
                    Picker("Personnel", selection: $specialist) {
                        Text("No special personnel").tag(Specialist?.none)
                        ForEach(Specialist.available(to: draft.nation(of: unitSide)).filter { $0.canJoin(unitKind) }, id: \.self) {
                            Text($0.displayName).tag(Specialist?.some($0))
                        }
                    }
                    .labelsHidden()
                    Stepper(strength == 0 ? "Full strength" : "Strength \(strength)", value: $strength, in: 0...max(1, unitKind.def.maxStrength - 1))
                        .font(Palette.body(12)).foregroundStyle(Palette.text)
                }
                toolRow(.unit, "Place this unit") { Image(systemName: "plus.circle").frame(width: 18) }
                toolRow(.removeUnit, "Remove units") { Image(systemName: "minus.circle").frame(width: 18) }
            }
            Text("Click or drag on the map. Click wire, a crater or an objective hex again to take it away. Hover over a hex to read what is on it.")
                .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: unitKind) { _, kind in
            if let sp = specialist, !sp.canJoin(kind) { specialist = nil }
            strength = min(strength, max(0, kind.def.maxStrength - 1))
            tool = .unit
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Palette.title(11)).tracking(2).foregroundStyle(Palette.dim)
            content()
        }
    }

    private func toolRow<Icon: View>(_ t: Tool, _ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        let on = tool == t
        return Button { tool = t } label: {
            HStack(spacing: 8) {
                icon().foregroundStyle(Palette.text)
                Text(title).font(Palette.body(13)).foregroundStyle(on ? Palette.text : Palette.dim)
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Palette.accent.opacity(0.22) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Palette.accent : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Middle: the battlefield

    private var mapArea: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ScenarioMapPreview(scenario: draft)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in paint(at: value.location, size: geo.size) }
                        .onEnded { _ in lastHex = nil })
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accent.opacity(0.4)))
            let british = draft.units.filter { $0.side == .british }.count, german = draft.units.count - british
            let problems = draft.problems
            HStack {
                Text("\(lower.adjective) \(british) units · German \(german) units").font(Palette.body(12)).foregroundStyle(Palette.dim)
                Spacer()
                Text(problems.first ?? "Ready to play.").font(Palette.body(12))
                    .foregroundStyle(problems.isEmpty ? Palette.dim : Color(red: 0.95, green: 0.55, blue: 0.4)).lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Use the current tool on the hex under a point. A drag paints each hex once.
    private func paint(at point: CGPoint, size: CGSize) {
        let map = draft.makeMap()
        guard let c = ScenarioMapPreview.Layout(map: map, size: size).hex(at: point, in: map) else { return }
        let first = lastHex == nil
        guard c != lastHex else { return }
        if first { pushUndo() }
        lastHex = c
        switch tool {
        case .terrain(let code):
            // Clicking a road or bridge with its own tool turns it; dragging lays more of it.
            if first, draft.terrainCode(at: c) == code, draft.canTurn(at: c) { draft.turn(at: c) }
            else { draft.setTerrainCode(code, at: c) }
        case .turn:
            if draft.canTurn(at: c) { draft.turn(at: c) } else if first { message = "Only roads and bridges can be turned." }
        case .wire:
            if first { strokeAdds = !(draft.wire ?? []).contains(c) }
            draft.wire = toggled(draft.wire, c, add: strokeAdds)
        case .crater:
            if first { strokeAdds = !(draft.craters ?? []).contains(c) }
            draft.craters = toggled(draft.craters, c, add: strokeAdds)
        case .fortified:
            if first { strokeAdds = !(draft.fortified ?? []).contains(c) }
            draft.fortified = toggled(draft.fortified, c, add: strokeAdds)
        case .unit:
            draft.units.removeAll { $0.col == c.col && $0.row == c.row }
            var p = unitKind == .tank ? UnitPlacement.tank(tankModel, side: unitSide, col: c.col, row: c.row)
                                      : UnitPlacement(side: unitSide, kind: unitKind, col: c.col, row: c.row, strength: strength == 0 ? nil : strength)
            if unitKind != .tank, let sp = specialist, sp.canJoin(unitKind) { p.specialist = sp }
            draft.units.append(p)
        case .removeUnit:
            draft.units.removeAll { $0.col == c.col && $0.row == c.row }
        case .objective:
            guard let i = objectiveIndex, var list = draft.medalObjectives, list.indices.contains(i) else {
                message = "Add an objective on the right, then paint its hexes."
                return
            }
            if first { strokeAdds = !list[i].hexes.contains(c) }
            if strokeAdds { if !list[i].hexes.contains(c) { list[i].hexes.append(c) } } else { list[i].hexes.removeAll { $0 == c } }
            draft.medalObjectives = list
        }
    }

    /// Every hex back to open countryside, with nothing lying on it. Units and objectives stay.
    private func resetGround() {
        pushUndo()
        draft.rows = Array(repeating: String(repeating: ".", count: draft.width), count: draft.height)
        draft.wire = nil
        draft.craters = nil
        draft.fortified = nil
        draft.turns = nil
        message = "The ground is reset to grassland. Undo brings it back."
    }

    private func toggled(_ list: [HexCoord]?, _ c: HexCoord, add: Bool) -> [HexCoord]? {
        var out = list ?? []
        if add { if !out.contains(c) { out.append(c) } } else { out.removeAll { $0 == c } }
        return out.isEmpty ? nil : out
    }

    // MARK: Right: the scenario's details

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            group("SCENARIO") {
                TextField("Name", text: $draft.name).textFieldStyle(.roundedBorder)
                Text("Briefing").font(Palette.body(11)).foregroundStyle(Palette.dim)
                TextEditor(text: $draft.introduction).font(Palette.body(12)).frame(height: 80)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.15)))
                Picker("Year", selection: Binding(get: { year }, set: { draft.date = String($0) })) {
                    ForEach(1914...1918, id: \.self) { Text(String($0)).tag($0) }
                }
                Picker("Lower army", selection: Binding(get: { lower }, set: { setLower($0) })) {
                    Text("British").tag(Nation.british)
                    Text("Canadian").tag(Nation.canadian)
                    Text("French").tag(Nation.french)
                }
                Picker("Moves first", selection: $draft.firstSide) {
                    Text(lower.adjective).tag(Side.british)
                    Text("German").tag(Side.german)
                }
                Stepper("First to \(draft.medalsToWin) medals", value: $draft.medalsToWin, in: 1...12)
                Toggle("Shell no-man's-land before the battle", isOn: Binding(
                    get: { draft.noMansLandRows != nil },
                    set: { on in draft.noMansLandRows = on ? [4, 5, 6] : nil; draft.shellingSide = on ? draft.firstSide : nil }))
            }
            .font(Palette.body(12)).foregroundStyle(Palette.text)
            assetsGroup(.german)
            assetsGroup(.british)
            group("OBJECTIVES") {
                let list = draft.medalObjectives ?? []
                ForEach(list.indices, id: \.self) { i in objectiveRow(i) }
                Button("Add an objective") {
                    pushUndo()
                    var all = draft.medalObjectives ?? []
                    all.append(MedalObjective(name: "Objective \(all.count + 1)", hexes: []))
                    draft.medalObjectives = all
                    objectiveIndex = all.count - 1
                    tool = .objective
                }
                Text("Choose an objective, then paint its hexes on the map. They are ringed in yellow.")
                    .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func assetsGroup(_ side: Side) -> some View {
        let binding = Binding<SideAssets>(get: { draft.assets(side) },
                                          set: { if side == .british { draft.british = $0 } else { draft.german = $0 } })
        return group(draft.nation(of: side).displayName.uppercased()) {
            Stepper("Command cards \(binding.wrappedValue.commandCards)", value: binding.commandCards, in: 2...7)
            Stepper("Combat cards \(binding.wrappedValue.combatCards)", value: binding.combatCards, in: 0...6)
            Stepper("HQ tokens \(binding.wrappedValue.hq)", value: binding.hq, in: 0...15)
            Stepper("Reserve artillery \(binding.wrappedValue.artillery)", value: binding.artillery, in: 0...6)
        }
        .font(Palette.body(12)).foregroundStyle(Palette.text)
    }

    private func objectiveRow(_ i: Int) -> some View {
        let on = objectiveIndex == i && tool == .objective
        let item = Binding<MedalObjective>(
            get: { (draft.medalObjectives ?? []).indices.contains(i) ? draft.medalObjectives![i] : MedalObjective(name: "", hexes: []) },
            set: { if (draft.medalObjectives ?? []).indices.contains(i) { draft.medalObjectives![i] = $0 } })
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(on ? "Painting" : "Paint") { objectiveIndex = i; tool = .objective }
                    .buttonStyle(.borderedProminent).tint(on ? Self.brass : Color.gray.opacity(0.4)).controlSize(.small)
                TextField("Name", text: item.name).textFieldStyle(.roundedBorder)
                Button { removeObjective(i) } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Palette.dim)
                    .help("Remove this objective")
            }
            HStack {
                Picker("Kind", selection: item.kind) {
                    Text("While held").tag(MedalObjective.Kind.temporary)
                    Text("Kept once taken").tag(MedalObjective.Kind.permanent)
                    Text("Most hexes").tag(MedalObjective.Kind.majority)
                }
                .labelsHidden()
                Picker("Side", selection: item.side) {
                    Text("Either side").tag(Side?.none)
                    Text(lower.adjective).tag(Side?.some(.british))
                    Text("German").tag(Side?.some(.german))
                }
                .labelsHidden()
            }
            Stepper("\(item.wrappedValue.value) medal\(item.wrappedValue.value == 1 ? "" : "s") · \(item.wrappedValue.hexes.count) hexes", value: item.value, in: 1...3)
        }
        .font(Palette.body(12)).foregroundStyle(Palette.text)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(on ? 0.6 : 0.3)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Palette.accent : Color.clear, lineWidth: 1))
    }

    private func removeObjective(_ i: Int) {
        guard var all = draft.medalObjectives, all.indices.contains(i) else { return }
        pushUndo()
        all.remove(at: i)
        draft.medalObjectives = all.isEmpty ? nil : all
        objectiveIndex = nil
        if tool == .objective { tool = .terrain(".") }
    }

    private func setLower(_ nation: Nation) {
        pushUndo()
        switch nation {
        case .french: draft.nations = ["british": .french]; draft.britishName = "French"
        case .canadian: draft.nations = ["british": .canadian]; draft.britishName = "Canadian"
        default: draft.nations = nil; draft.britishName = nil
        }
    }

    // MARK: Undo and files

    private func pushUndo() {
        undoStack.append(draft)
        if undoStack.count > 60 { undoStack.removeFirst(undoStack.count - 60) }
    }

    private func change(_ body: () -> Void) { pushUndo(); body() }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        draft = previous
        if let i = objectiveIndex, !(draft.medalObjectives ?? []).indices.contains(i) { objectiveIndex = nil }
    }

    /// The scenario as it will be saved and played: its victory lines written out from its settings.
    private func finished() -> ScenarioDefinition {
        var s = draft
        s.campaign = EditorStore.group
        s.number = nil
        s.source = "Made in the scenario editor"
        if s.date == nil { s.date = String(year) }
        if s.id == nil || s.id?.hasPrefix("custom-") != true { s.id = "custom-" + UUID().uuidString.prefix(8).lowercased() }
        s.handSize = max(s.assets(.british).commandCards, s.assets(.german).commandCards)
        var lines = ["First to \(s.medalsToWin) Victory Medals wins.", "1 medal for each soldier unit eliminated; a tank is worth 2."]
        for o in s.medalObjectives ?? [] where !o.hexes.isEmpty {
            let who = o.side.map { "the " + s.nation(of: $0).adjective + " side" } ?? "either side"
            let how: String
            switch o.kind {
            case .permanent: how = "kept once taken"
            case .majority: how = "to the side holding most of its hexes"
            default: how = "while a unit stands on it"
            }
            lines.append("\(o.name): \(o.value) medal\(o.value == 1 ? "" : "s") for \(who), \(how).")
        }
        s.objectives = lines
        s.medalObjectives = (s.medalObjectives ?? []).filter { !$0.hexes.isEmpty }
        if s.medalObjectives?.isEmpty == true { s.medalObjectives = nil }
        return s
    }

    private func save() {
        if let problem = draft.problems.first { message = "Not saved: " + problem; return }
        let s = finished()
        do {
            try EditorStore.save(s)
            draft.id = s.id
            draft.campaign = s.campaign
            library = ScenarioLibrary.all()
            message = "Saved. It is under \"\(EditorStore.group)\" in Choose a Battle."
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = draft.name + ".json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try EditorStore.data(finished()).write(to: url, options: .atomic); message = "Exported." }
        catch { message = "Could not export: \(error.localizedDescription)" }
    }

    private func open(_ s: ScenarioDefinition, asCopy: Bool) {
        pushUndo()
        var copy = s
        if asCopy {
            copy.id = nil
            copy.name = s.name + " (copy)"
            copy.campaign = EditorStore.group
            copy.number = nil
        }
        draft = copy
        objectiveIndex = nil
        message = asCopy ? "Working on a copy; the original is untouched." : ""
    }

    private func deleteSaved() {
        guard let id = draft.id else { return }
        try? FileManager.default.removeItem(at: EditorStore.url(forID: id))
        draft.id = nil
        library = ScenarioLibrary.all()
        message = "The saved copy is deleted. The scenario is still open here."
    }

    private func playtest(_ mode: GameViewModel.Mode, _ side: Side) {
        if let problem = draft.problems.first { message = "Cannot play yet: " + problem; return }
        EditorStore.saveDraft(draft)
        let vm = GameViewModel(mode: mode, scenario: finished(), humanSide: side)
        vm.fromEditor = true
        onPlaytest(vm)
    }
}
