import SwiftUI
import AppKit
import GameCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched via `swift run` (no app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct RedAlertMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Red Alert") {
            RootView()
                .frame(minWidth: 1180, minHeight: 760)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
    }
}

struct RootView: View {
    enum Screen { case menu, battles, saves, skirmish, campaign, editor, settings }
    @State private var game: GameViewModel?
    /// A fleet battle on the new rules, when one is being played.
    @State private var fleet: FleetViewModel?
    @State private var screen = Screen.menu
    @AppStorage(Palette.textScaleKey) private var textScale = 1.0
    /// The size the screen is currently drawn at; follows `textScale` a moment later.
    @State private var appliedScale = Double(Palette.textScale)

    var body: some View {
        // A change of text size redraws whatever is on screen; the battle itself is untouched.
        Group { content }
            .id(appliedScale)
            .onChange(of: textScale) { _, new in
                // Wait until the menu that made the choice has closed: rebuilding the screen while
                // its own pop-up is still open brings the app down.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    Palette.textScale = CGFloat(new >= 0.8 && new <= 1.6 ? new : 1)
                    appliedScale = Double(Palette.textScale)
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let fleet {
            FleetBattleView(vm: fleet) { self.fleet = nil }
        } else if let game {
            BattleView(vm: game) {
                // A finished campaign battle moves the front; either way the player returns to the map.
                if let link = game.campaign, game.mode != .replay {
                    CampaignStore.record(link, state: game.state, humanSide: game.humanSide)
                    screen = .campaign
                }
                // A playtest goes back to the editor it came from.
                if game.fromEditor { screen = .editor }
                self.game = nil
            }
        } else {
            switch screen {
            case .menu:
                MainMenuView(onStart: { self.game = $0 }, onChooseBattle: { screen = .battles },
                             onSaves: { screen = .saves }, onSkirmish: { screen = .skirmish }, onCampaign: { screen = .campaign }, onEditor: { screen = .editor }, onSettings: { screen = .settings },
                             onFleet: { fleet = FleetViewModel.practice() })
            case .battles:
                ScenarioSelectView(onStart: { screen = .menu; self.game = $0 }, onBack: { screen = .menu })
            case .settings:
                SettingsView(onStart: { screen = .menu; self.game = $0 }, onBack: { screen = .menu })
            case .saves:
                SavedBattlesView(onStart: { screen = .menu; self.game = $0 }, onBack: { screen = .menu })
            case .campaign:
                CampaignView(onStart: { self.game = $0 }, onBack: { screen = .menu })
            case .editor:
                ScenarioEditorView(onPlaytest: { self.game = $0 }, onBack: { screen = .menu })
            case .skirmish:
                SkirmishView(onStart: { screen = .menu; self.game = $0 }, onBack: { screen = .menu })
            }
        }
    }
}
