import SwiftUI
import GameCore

/// One step of the guided first battle: what to tell the player, and how the game knows they have
/// done it. A step with no test waits for the Continue button.
struct TutorialStep {
    let title: String
    let text: String
    /// True once the player has done what the step asks.
    let done: (@MainActor (GameViewModel) -> Bool)?

    init(_ title: String, _ text: String, done: (@MainActor (GameViewModel) -> Bool)? = nil) {
        self.title = title
        self.text = text
        self.done = done
    }
}

@MainActor
enum Tutorial {
    /// A small battle on ground made by the game: a short trench line each, open country between,
    /// and one objective in the middle.
    static var scenario: ScenarioDefinition {
        var o = SkirmishOptions()
        o.size = .small
        o.year = 1915
        o.ground = .open
        var s = Skirmish.make(o, seed: 1915)
        s.name = "Tutorial: The First Trench"
        s.id = "tutorial"
        s.campaign = "Tutorial"
        s.introduction = "A quiet sector, 1915. Your company holds the lower trench; the enemy holds the upper one. Take four medals to win."
        s.rollForFirstPlayer = nil
        s.firstSide = .british
        return s
    }

    static let steps: [TutorialStep] = [
        TutorialStep("Welcome", "You command the army at the bottom of the map. You win by collecting Victory Medals: one for each enemy unit you destroy, and one while you hold the objective hex ringed in the middle. The medal count is in the top bar. This guide will walk you through a turn."),
        TutorialStep("1. Play a Command card", "Your hand is in the left panel. Each card orders units in the left flank, the centre or the right flank; the dashed lines on the map divide them. Click a card to see which units it would order, then press Play (or drag the card onto the map).",
                     done: { vm in vm.state.phase == .act && vm.state.activeSide == vm.humanSide }),
        TutorialStep("2. Move", "Units the card can order are ringed in gold. Click one, then click a green hex to move it. Infantry may move one hex and still battle, or two hexes and not battle. Move a unit now.",
                     done: { vm in !vm.state.moved.isEmpty || !vm.state.attacked.isEmpty }),
        TutorialStep("Move first, then fight", "Finish all your moves before any unit battles: once the first shot is fired, no other unit may move this turn. If you change your mind about a move, Take Back Move undoes it until dice are rolled."),
        TutorialStep("3. Battle", "Select an ordered unit with an enemy in range and click a red hex to attack. Hover over a target first: the panel shows how many dice you roll, what cover the enemy has and your exact chances. If no enemy is in range yet, press End Turn and attack on a later turn.",
                     done: { vm in !vm.state.attacked.isEmpty || vm.state.activeSide != vm.humanSide }),
        TutorialStep("Reading the dice", "Soldier and Burst faces are hits at any range. Deadly is a hit in close combat. A Flag forces the target back a hex. An HQ face gives you an HQ token. Cover lets the target ignore some Soldiers or Flags, so trenches are hard to shoot into and easier to storm up close."),
        TutorialStep("4. End the turn", "When your units have moved and fought, press End Turn. You then choose between drawing a Combat card and taking HQ tokens, and you draw a new Command card.",
                     done: { vm in vm.state.activeSide != vm.humanSide || vm.state.turn > 1 }),
        TutorialStep("The enemy's turn", "The enemy now plays a card and acts the same way. If one of your Combat cards can answer something they do, the game stops and asks whether to play it.",
                     done: { vm in vm.state.activeSide == vm.humanSide && vm.state.turn > 1 }),
        TutorialStep("Combat cards and HQ tokens", "Combat cards sit beside your Command cards. Each costs the HQ tokens shown on its seal. Some are played on your turn, some with an attack, and some in answer to the enemy. Hover over one to read it."),
        TutorialStep("Over to you", "That is a whole turn. Push for the objective, wear down units that are already hurt, and keep your own men in cover. How to Play on the main menu has the full rules, and you can hover over any hex for its details. Good luck."),
    ]
}

/// The coach's panel, shown over the battlefield during the tutorial.
struct TutorialPanel: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        if let index = vm.tutorialStep, Tutorial.steps.indices.contains(index) {
            let step = Tutorial.steps[index]
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("TUTORIAL · \(index + 1) OF \(Tutorial.steps.count)").font(Palette.title(10)).tracking(2).foregroundStyle(Palette.dim)
                    Spacer()
                    Button("End tutorial") { vm.tutorialStep = nil }
                        .buttonStyle(.plain).font(Palette.body(11)).foregroundStyle(Palette.dim)
                }
                Text(step.title).font(Palette.title(16)).foregroundStyle(Palette.accent)
                Text(step.text).font(Palette.body(13)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if step.done != nil {
                        Text("Waiting for you to do this…").font(Palette.body(11)).italic().foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    Button(index == Tutorial.steps.count - 1 ? "Finish" : (step.done == nil ? "Continue" : "Skip this step")) { vm.tutorialNext() }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                }
            }
            .padding(14)
            .frame(width: 360 * min(1.2, max(1, Palette.textScale)), alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.86)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.6), radius: 8, y: 3)
            .accessibilityElement(children: .combine)
        }
    }
}
