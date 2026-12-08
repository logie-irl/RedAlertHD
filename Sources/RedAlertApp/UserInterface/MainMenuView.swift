import SwiftUI
import AppKit
import GameCore

struct MainMenuView: View {
    var onStart: (GameViewModel) -> Void
    var onChooseBattle: () -> Void
    var onSaves: () -> Void = {}
    var onSkirmish: () -> Void = {}
    var onCampaign: () -> Void = {}
    var onEditor: () -> Void = {}
    var onSettings: () -> Void = {}

    var body: some View {
        ZStack {
            background
            HStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text("RED ALERT").font(Palette.title(52)).foregroundStyle(Palette.accent)
                    Text("Western Front Tactical Command · version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0 dev")").font(Palette.body(15)).foregroundStyle(Palette.dim)
                        .padding(.bottom, 26)
                    // The ways to play, large.
                    menuButton("Continue Battle", enabled: GameViewModel.loadAutosave() != nil) {
                        if let s = GameViewModel.loadAutosave() { onStart(GameViewModel(restoring: s)) }
                    }
                    menuButton("Choose a Battle") { onChooseBattle() }
                    menuButton("Skirmish") { onSkirmish() }
                    menuButton("Historical Campaign") { onCampaign() }

                    // Everything else: one quiet line.
                    Rectangle().fill(Palette.accent.opacity(0.35)).frame(width: 320, height: 1).padding(.vertical, 12)
                    HStack(spacing: 26) {
                        smallButton("Saved Battles") { onSaves() }
                        smallButton("Editor") { onEditor() }
                        smallButton("Settings") { onSettings() }
                        smallButton("Quit") { NSApplication.shared.terminate(nil) }
                    }
                }
                .padding(50)
                Spacer()
            }
        }
    }

    private var background: some View {
        ZStack {
            MenuBackdrop()
            // Darken behind the menu so the text stays legible over the animation.
            LinearGradient(colors: [Color.black.opacity(0.7), Color.black.opacity(0.25), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased()).font(Palette.title(13)).foregroundStyle(Palette.text)
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func menuButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title.uppercased()).font(Palette.title(17))
                if !enabled { Text("coming later").font(Palette.body(11)).foregroundStyle(Palette.dim) }
            }
            .foregroundStyle(enabled ? Palette.text : Palette.dim.opacity(0.6))
            .frame(minWidth: 320, alignment: .leading)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
