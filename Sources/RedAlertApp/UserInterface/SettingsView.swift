import SwiftUI
import GameCore

/// Settings, reached from the main menu: how the game looks and behaves, and the rules reference.
/// Every switch here is also in the gear menu during a battle; they are the same settings.
struct SettingsView: View {
    var onStart: (GameViewModel) -> Void = { _ in }
    var onBack: () -> Void

    @AppStorage(Palette.saveEnergyKey) private var saveEnergy = true
    @AppStorage(Bakery.key) private var fastDrawing = true
    @AppStorage(Wildlife.key) private var wildlife = true
    @AppStorage("view.flipped") private var germansAtBottom = false
    @AppStorage("control.dragUnits") private var dragUnits = false
    @State private var showHowTo = false

    private static let brass = Color(red: 0.45, green: 0.38, blue: 0.2)

    var body: some View {
        ZStack {
            MenuBackdrop(dimmed: true).ignoresSafeArea()
            Color.black.opacity(0.66).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("SETTINGS").font(Palette.title(32)).tracking(4).foregroundStyle(Palette.accent)
                    Spacer()
                    Button("Back") { onBack() }.keyboardShortcut(.cancelAction)
                }
                VStack(alignment: .leading, spacing: 20) {
                    group("LEARNING THE GAME") {
                        HStack(spacing: 12) {
                            Button {
                                let vm = GameViewModel(mode: .vsAI, scenario: Tutorial.scenario, humanSide: .british, seed: 1915, difficulty: .recruit)
                                vm.tutorialStep = 0
                                onStart(vm)
                            } label: {
                                Label("Tutorial", systemImage: "flag").font(Palette.title(14))
                                    .padding(.horizontal, 14).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent).tint(Self.brass)
                            Button { showHowTo = true } label: {
                                Label("How to Play", systemImage: "book").font(Palette.title(14))
                                    .padding(.horizontal, 14).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent).tint(Self.brass)
                        }
                        note("The tutorial is a small guided battle. How to Play is the full rules, chapter by chapter.")
                    }
                    group("READING") {
                        HStack(spacing: 12) {
                            Text("Text size").font(Palette.body(14)).foregroundStyle(Palette.text)
                            TextSizePicker().labelsHidden().pickerStyle(.segmented).frame(width: 380)
                        }
                        note("Makes the writing in panels, menus, briefings and the rules reference larger or smaller.")
                    }
                    group("POWER") {
                        toggle("Save energy", $saveEnergy, "Draws at half the frame rate, which is much easier on the battery. Switch it off for the smoothest animation.")
                        toggle("Fast drawing", $fastDrawing, "Turns the art into textures once, instead of redrawing it every frame. Leave it on unless something on the battlefield looks wrong.")
                    }
                    group("BATTLEFIELD") {
                        toggle("Germans at the bottom", Binding(get: { germansAtBottom }, set: { on in
                            germansAtBottom = on
                            Palette.boardFlipped = on
                        }), "Turns the battlefield round so the upper army sits at the foot of the screen.")
                        toggle("Drag units to move", $dragUnits, "Move a unit by dragging it to a hex, as well as by clicking.")
                        toggle("Wildlife", $wildlife, "Crows, hares, rats and songbirds on a quiet battlefield.")
                    }
                }
                .padding(22)
                .frame(maxWidth: 760, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.3), lineWidth: 1))
                Text("House cards and the computer's level are chosen where a battle is set up. Graphics details, animation speed and the battle log are in the gear menu during a battle.")
                    .font(Palette.body(12)).foregroundStyle(Palette.dim).frame(maxWidth: 760, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(36)
            .frame(maxWidth: 1000, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: $showHowTo) { HowToPlayView() }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Palette.title(11)).tracking(2).foregroundStyle(Palette.dim)
            content()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(title, isOn: value).toggleStyle(.switch).tint(Self.brass)
                .font(Palette.body(14)).foregroundStyle(Palette.text)
            note(help)
        }
    }
}
