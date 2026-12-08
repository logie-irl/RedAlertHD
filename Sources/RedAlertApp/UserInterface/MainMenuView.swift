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
    var onFleet: () -> Void = {}

    /// The colour of the alert lamps.
    private static let alert = Color(red: 0.92, green: 0.22, blue: 0.20)

    var body: some View {
        ZStack {
            background
            HStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text("RED ALERT").font(Palette.title(58)).foregroundStyle(MainMenuView.alert)
                        .shadow(color: MainMenuView.alert.opacity(0.6), radius: 14)
                    Text("Space Fleet Warfare · version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")").font(Palette.body(15)).foregroundStyle(Palette.dim)
                        .padding(.bottom, 26)
                    menuButton("Fleet Battle") { onFleet() }
                    Text("A practice battle against the computer: nine units a side.").font(Palette.body(12)).foregroundStyle(Palette.dim)

                    Rectangle().fill(MainMenuView.alert.opacity(0.45)).frame(width: 320, height: 1).padding(.vertical, 12)
                    HStack(spacing: 26) {
                        smallButton("Settings") { onSettings() }
                        smallButton("Quit") { NSApplication.shared.terminate(nil) }
                    }

                    // The screens inherited from The Great War, until the fleet versions replace them.
                    Text("THE GREAT WAR (BEING REPLACED)").font(Palette.title(10)).foregroundStyle(Palette.dim.opacity(0.7))
                        .padding(.top, 34)
                    HStack(spacing: 18) {
                        oldButton("Battles") { onChooseBattle() }
                        oldButton("Skirmish") { onSkirmish() }
                        oldButton("Campaign") { onCampaign() }
                        oldButton("Editor") { onEditor() }
                        oldButton("Saves") { onSaves() }
                    }
                }
                .padding(50)
                Spacer()
            }
        }
    }

    private func oldButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Palette.body(12)).foregroundStyle(Palette.dim)
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var background: some View {
        ZStack {
            StarfieldBackdrop()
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
