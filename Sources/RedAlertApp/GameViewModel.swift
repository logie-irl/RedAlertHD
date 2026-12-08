import SwiftUI
import SpriteKit
import GameCore

/// Bridges UI intent to validated engine Commands. Holds no rules of its own.
@MainActor
final class GameViewModel: ObservableObject {
    enum Mode { case vsAI, hotseat, replay }

    @Published private(set) var state: GameState
    @Published private(set) var selectedUnitID: Int? = nil
    @Published private(set) var moves: [HexCoord: Int] = [:]
    @Published private(set) var attacks: [AttackPreview] = []
    @Published var hoveredHex: HexCoord? = nil {
        didSet {
            guard artilleryMode else { return }
            if let h = hoveredHex, GameEngine.canOrderArtillery(at: h, in: state) {
                scene.showTemplate(target: h, ring: GameEngine.templateHexes(around: h, firedBy: state.activeSide).filter { state.map.contains($0) })
            } else {
                scene.showTemplate(target: nil, ring: [])
            }
        }
    }
    @Published var message: String = ""
    @Published var lastCombat: String = ""
    /// Faces of the most recent dice roll and whether it was close combat (for the dice readout).
    @Published private(set) var lastRoll: [DieFace] = []
    @Published private(set) var lastRollClose = false
    @Published private(set) var aiThinking = false
    @Published var handHidden = false
    /// A card the player has picked up but not yet played (previewed on the map).
    @Published private(set) var selectedCardID: String? = nil
    /// True while the opening bombardment plays; the player takes control afterwards.
    @Published private(set) var introPlaying = false
    /// A combat card waiting for the player to click its target unit.
    @Published private(set) var targetingCardID: String? = nil
    /// Hand Grenade / Lice: added to the player's next attack.
    @Published private(set) var armedCardID: String? = nil
    /// The end-of-turn choice (draw a combat card or take HQ) is open.
    @Published var endTurnChoiceOpen = false
    /// True when none of the player's units can still move or attack this turn.
    @Published private(set) var outOfOrders = false
    /// Briefly names a combat card as it is played (by either side).
    @Published private(set) var cardBanner: String? = nil
    /// Announces whose turn has just begun (shown large over the map for a moment).
    @Published private(set) var turnBanner: Side? = nil
    /// A Command card waiting for its section or mode to be chosen before it is played.
    @Published var pendingPlayCard: CommandCard? = nil
    /// A combat card waiting for a section (Tactician), a discard pick (Counter Intelligence)
    /// or an amount of HQ (Physician, once its unit is chosen).
    @Published var choiceCard: CombatCard? = nil
    @Published private(set) var physicianTargetID: Int? = nil
    @Published var showGrid = true { didSet { scene.showGrid = showGrid } }
    @Published var animationSpeed: Double = 1 { didSet { scene.animationSpeed = animationSpeed } }

    let mode: Mode
    let humanSide: Side
    let scenario: ScenarioDefinition
    let scene: BattleScene

    /// Reserve artillery: the player is choosing a target hex.
    @Published private(set) var artilleryMode = false
    @Published var artilleryDice = 1

    /// The guided first battle: the step the coach is on, or nil when no tutorial is running.
    @Published var tutorialStep: Int?
    /// The scenario editor started this battle as a playtest.
    var fromEditor = false

    /// Move the coach on by hand (Continue, or skipping a step).
    func tutorialNext() {
        guard let i = tutorialStep else { return }
        tutorialStep = i + 1 < Tutorial.steps.count ? i + 1 : nil
        tutorialCheck()
    }

    /// Move the coach on when the player has done what the current step asks.
    private func tutorialCheck() {
        while let i = tutorialStep, Tutorial.steps.indices.contains(i), let done = Tutorial.steps[i].done, done(self) {
            tutorialStep = i + 1 < Tutorial.steps.count ? i + 1 : nil
        }
    }

    /// The campaign this battle is fought for, if any.
    var campaign: CampaignLink?

    /// How well the computer plays in this battle.
    let difficulty: AIDifficulty
    /// The level chosen on the main menu (Commander until the player picks another).
    static var chosenDifficulty: AIDifficulty {
        UserDefaults.standard.string(forKey: "ai.difficulty").flatMap(AIDifficulty.init(rawValue:)) ?? .commander
    }

    init(mode: Mode, scenario: ScenarioDefinition = Scenarios.demo, humanSide: Side = .british,
         seed: UInt64 = UInt64.random(in: 1...UInt64.max), difficulty: AIDifficulty? = nil) {
        self.mode = mode
        self.scenario = scenario
        self.humanSide = humanSide
        self.difficulty = difficulty ?? Self.chosenDifficulty
        state = GameEngine.newGame(scenario: scenario, seed: seed, cards: CardArt.shared.deck,
                                   houseCards: UserDefaults.standard.bool(forKey: HouseCardsToggle.key))
        scene = BattleScene(size: CGSize(width: 1100, height: 760))
        commonInit(intro: true)
    }

    /// Carry on a saved battle.
    init(restoring file: SaveFile) {
        mode = file.hotseat ? .hotseat : .vsAI
        scenario = file.scenario
        humanSide = file.humanSide
        difficulty = file.difficulty ?? Self.chosenDifficulty
        state = file.state
        campaign = file.campaign
        scene = BattleScene(size: CGSize(width: 1100, height: 760))
        commonInit(intro: false)
    }

    /// Watch a saved battle again from its first move: the battle is rebuilt from its seed and
    /// each recorded command is applied in turn.
    init(replaying file: SaveFile) {
        mode = .replay
        scenario = file.scenario
        humanSide = file.humanSide
        difficulty = file.difficulty ?? .commander
        state = GameEngine.newGame(scenario: file.scenario, seed: file.state.seed, cards: CardArt.shared.deck,
                                   houseCards: file.state.houseCards ?? false)
        replayCommands = file.state.history
        replayFinal = file.state
        scene = BattleScene(size: CGSize(width: 1100, height: 760))
        commonInit(intro: false)
    }

    // MARK: Replay

    private var replayCommands: [Command] = []
    /// The position as it was saved, shown if the recording cannot be followed to its end.
    private var replayFinal: GameState?
    @Published private(set) var replayIndex = 0
    @Published private(set) var replayPlaying = false
    @Published private(set) var replayError: String? = nil
    var replayTotal: Int { replayCommands.count }
    var replayFinished: Bool { replayIndex >= replayCommands.count || replayError != nil }

    /// Apply the next recorded command.
    func replayStep() {
        guard mode == .replay, !replayFinished else { replayPlaying = false; return }
        let cmd = replayCommands[replayIndex]
        do {
            let events = try GameEngine.apply(cmd, to: &state)
            scene.play(events: events)
            summarise(events)
            replayIndex += 1
        } catch {
            // The recording no longer fits the rules (it was made by an older version of the game).
            replayPlaying = false
            if let final = replayFinal {
                // Show how the battle stood when it was saved, so the viewer still sees the outcome.
                state = final
                replayError = "This battle was recorded by an earlier version of the game and cannot be followed past move \(replayIndex). This is the position as it was saved."
                replayIndex = replayCommands.count
            } else {
                replayError = "The replay stops here: this battle was recorded by an earlier version of the game."
            }
        }
        refresh()
    }

    func toggleReplay() {
        guard mode == .replay else { return }
        replayPlaying.toggle()
        guard replayPlaying else { return }
        Task { @MainActor in
            while self.replayPlaying && !self.replayFinished {
                self.replayStep()
                let pause = max(0.35, self.scene.busyRemaining + (self.animationSpeed > 0 ? 0.35 / self.animationSpeed : 0.05))
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            }
            self.replayPlaying = false
        }
    }

    /// The scenario's own year decides the ground; battles without a date use the players' choice.
    var groundYearFixed: Bool { Palette.historicalYear(of: scenario) != nil }
    @Published private(set) var groundYear = 1916

    func setGroundYear(_ year: Int) {
        guard !groundYearFixed else { return }
        UserDefaults.standard.set(year, forKey: "ground.year")
        Palette.groundYear = year
        groundYear = year
        scene.refreshGround()
        refresh()
    }

    /// Bumped whenever a graphics switch changes, so menus and panels redraw.
    @Published private(set) var graphicsRevision = 0

    /// Turn one of the optional graphics on or off and redraw the battlefield with it.
    /// Turn the battlefield round so the other army is at the foot of the screen.
    func flipBoard(_ on: Bool) {
        scene.setFlipped(on)
        refresh()
    }

    /// Baked drawing: art turned into textures once, instead of redrawn as shapes every frame.
    func setBaked(_ on: Bool) {
        scene.setBaked(on)
        refresh()
    }

    func setGraphics(_ feature: GraphicsOptions.Feature, _ on: Bool) {
        GraphicsOptions.set(feature, on)
        graphicsRevision += 1
        scene.refreshGround()
        refresh()
    }

    func setAllGraphics(_ on: Bool) {
        for f in GraphicsOptions.Feature.allCases { GraphicsOptions.set(f, on) }
        graphicsRevision += 1
        scene.refreshGround()
        refresh()
    }

    // MARK: Tanks

    func recoverTank(hqDice: Int) {
        guard let id = selectedUnitID else { return }
        send(.recoverTank(unitID: id, hqDice: hqDice))
    }

    func ditchTank() {
        guard let id = selectedUnitID else { return }
        send(.ditchTank(unitID: id))
    }

    // MARK: Machine Gun Cross Fire

    /// Guns added to the selected machine gun's fire (the selected gun leads).
    @Published private(set) var crossFireGuns: [Int] = []
    private var crossFireLead: Int?

    /// Other machine guns that could fire with the selected one this turn.
    var crossFireCandidates: [BattleUnit] {
        guard isHumanTurn, let id = selectedUnitID else { return [] }
        return GameEngine.crossFireCandidates(for: id, in: state)
    }

    func toggleCrossFire(_ unitID: Int) {
        guard crossFireCandidates.contains(where: { $0.id == unitID }) else { return }
        if let i = crossFireGuns.firstIndex(of: unitID) { crossFireGuns.remove(at: i) } else { crossFireGuns.append(unitID) }
        message = crossFireGuns.isEmpty ? "" : "Cross fire: click a red target that all \(crossFireGuns.count + 1) guns can hit."
        refresh()
    }

    /// Shift-click: add or remove one of your machine guns from the selected gun's cross fire.
    func hexShiftClicked(_ c: HexCoord) {
        guard isHumanTurn, !handHidden, let u = state.unit(at: c), u.side == state.activeSide,
              u.id != selectedUnitID, crossFireCandidates.contains(where: { $0.id == u.id }) else { hexClicked(c); return }
        toggleCrossFire(u.id)
    }

    private func commonInit(intro: Bool) {
        Palette.groundYear = Palette.historicalYear(of: scenario) ?? Palette.chosenGroundYear
        groundYear = Palette.groundYear
        Palette.nations = [.british: state.nation(of: .british), .german: state.nation(of: .german)]
        scene.mapTitle = scenario.name
        scene.configure(map: state.map, labels: scenario.labels ?? [])
        scene.onHexClick = { [weak self] c in self?.hexClicked(c) }
        scene.onReady = { [weak self] in self?.refresh() }
        scene.onUnitDragBegin = { [weak self] c in self?.pickUpUnit(at: c) ?? false }
        scene.onHexShiftClick = { [weak self] c in self?.hexShiftClicked(c) }
        scene.onHexHover = { [weak self] c in self?.hoveredHex = c }
        refresh()
        if intro && animationSpeed > 0 {
            introPlaying = true
            let shelled = scenario.noMansLandRows == nil ? [] : Array(state.map.craters)
            scene.playOpeningBombardment(craters: shelled) { [weak self] in self?.introFinished() }
        } else if isAITurn {
            runAI()
        }
    }

    private func introFinished() {
        introPlaying = false
        refresh()
        if isAITurn { runAI() }
    }

    // MARK: Derived

    var viewingSide: Side { mode == .vsAI ? humanSide : state.activeSide }
    /// The computer is to act: its turn, its reaction, or its set-up choice.
    var isAITurn: Bool {
        mode == .vsAI && state.choosingSide != humanSide && state.winner == nil
    }
    /// The AI is deciding how to answer something the human did (a reaction or a choice).
    var awaitingEnemyReaction: Bool {
        mode == .vsAI && state.activeSide == humanSide && state.choosingSide != humanSide && state.winner == nil
    }
    var isHumanTurn: Bool {
        mode != .replay && !isAITurn && state.winner == nil && !introPlaying && !awaitingEnemyReaction && state.phase != .setup
    }
    /// Bombers the player at the screen must place during set-up.
    var bomberPlacement: BomberPlacement? {
        guard mode != .replay, state.phase == .setup, let b = state.pendingBombers.first, !introPlaying else { return nil }
        return (mode == .hotseat || b.side == humanSide) ? b : nil
    }
    /// The figure the player has picked to place next, when the scenario offers a choice.
    @Published var chosenSpecialist: Specialist?

    /// The type that a click will place now.
    func specialistToPlace(_ b: BomberPlacement) -> Specialist {
        if let c = chosenSpecialist, b.choices.contains(c) { return c }
        return b.choices.first { !GameEngine.specialistHosts(for: $0, in: state).isEmpty } ?? b.choices.first ?? .bomber
    }

    /// Recon: the two cards to choose between (the player at the screen only).
    var reconChoice: [CommandCard] {
        guard !state.pendingReconDraw.isEmpty, !isAITurn, !handHidden else { return [] }
        return state.pendingReconDraw
    }
    var canTakeTimePressureMedal: Bool {
        state.scenarioRules.timePressureSide == state.activeSide && state.medalCount(state.activeSide) + 1 < state.rules.medalsToWin
    }
    func sideName(_ side: Side) -> String { state.sideName(side) }
    /// A reaction window the human must answer (often during the enemy's turn).
    var reactionOffer: PendingReaction? {
        guard mode != .replay, let r = state.pendingReaction, !introPlaying else { return nil }
        if mode == .vsAI { return r.side == humanSide ? r : nil }
        return r
    }
    /// The cards offered in a reaction window, as the player sees them (combat cards and Strike First).
    func reactionCards(_ r: PendingReaction) -> [ReactionCard] {
        var out: [ReactionCard] = []
        for id in r.options {
            if let c = state.combatHand(r.side).first(where: { $0.id == id }) {
                out.append(ReactionCard(id: id, name: c.name, cost: c.costLabel, text: c.text))
            } else if let c = state.hand(r.side).first(where: { $0.id == id }) {
                out.append(ReactionCard(id: id, name: c.name, cost: "", text: c.text))
            }
        }
        return out
    }
    /// A choice the player at the screen must make (Espionage, Mata Hari Spy, Short Supply).
    var choicePrompt: PendingChoice? {
        guard mode != .replay, let c = state.pendingChoice, !introPlaying, !handHidden else { return nil }
        return (mode == .hotseat || c.side == humanSide) ? c : nil
    }
    /// Espionage: the sampled enemy combat cards. Mata Hari: the sampled enemy command cards.
    var choiceCombatCards: [CombatCard] {
        guard let c = choicePrompt, c.kind == .espionage else { return [] }
        return state.combatHand(c.side.opponent).filter { c.cards.contains($0.id) }
    }
    var choiceCommandCards: [CommandCard] {
        guard let c = choicePrompt, c.kind == .mataHari else { return [] }
        return state.hand(c.side.opponent).filter { c.cards.contains($0.id) }
    }
    /// Replacements waiting to be handed out by the player at the screen.
    var replacementPool: ReplacementPool? {
        guard isHumanTurn, !handHidden, state.activeSide == viewingSide else { return nil }
        return state.pendingReplacements
    }
    /// The combat cards of the player at the screen.
    var combatHand: [CombatCard] {
        guard !handHidden else { return [] }
        return state.combatHand(mode == .vsAI ? humanSide : state.choosingSide)
    }
    /// Medals a side currently holds from objectives (the rest are for units wiped out).
    func objectiveMedals(_ side: Side) -> Int {
        state.objectiveMedals(side)
    }
    var targetingCard: CombatCard? { targetingCardID.flatMap { id in combatHand.first { $0.id == id } } }
    var physicianTarget: BattleUnit? { physicianTargetID.flatMap { state.unit($0) } }
    var armedCard: CombatCard? { armedCardID.flatMap { id in combatHand.first { $0.id == id } } }
    /// Valid targets for the card being aimed.
    var combatTargetIDs: Set<Int> {
        guard let c = targetingCard else { return [] }
        return Set(GameEngine.combatTargets(c, in: state).map(\.id))
    }
    var canPlayCards: Bool {
        isHumanTurn && !handHidden && state.phase == .playCard && viewingSide == state.activeSide
    }
    var selectedCard: CommandCard? {
        guard canPlayCards, let id = selectedCardID else { return nil }
        return visibleHand.first { $0.id == id }
    }
    /// The player's own ordering of their hand (display only; the rules don't care about order).
    @Published private var handOrder: [Side: [String]] = [:]

    var visibleHand: [CommandCard] {
        guard !handHidden else { return [] }
        let cards = state.hand(viewingSide)
        let order = handOrder[viewingSide] ?? []
        // Cards the player has placed keep their place; newly drawn cards go to the end.
        return cards.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.id) ?? (order.count + a.offset)
            let ib = order.firstIndex(of: b.element.id) ?? (order.count + b.offset)
            return ia < ib
        }.map(\.element)
    }

    /// Bring a card to the front of the hand (the last, fully visible card of the stack).
    func bringToFront(_ card: CommandCard) {
        SoundFX.shared.play(.cardFlip, volume: 0.7)
        moveCard(card, toSlot: visibleHand.count)
    }

    /// Put down a card that was picked up but not played.
    func putDownCard() {
        guard selectedCardID != nil else { return }
        selectedCardID = nil
        refresh()
    }

    /// Move a card to a new slot in the hand.
    func moveCard(_ card: CommandCard, toSlot slot: Int) {
        var ids = visibleHand.map(\.id)
        guard let from = ids.firstIndex(of: card.id) else { return }
        ids.remove(at: from)
        let target = slot > from ? slot - 1 : slot
        ids.insert(card.id, at: max(0, min(target, ids.count)))
        handOrder[viewingSide] = ids
    }
    var selectedUnit: BattleUnit? { selectedUnitID.flatMap { state.unit($0) } }
    /// A Gaining Ground offer the human player must answer.
    var advanceOffer: PendingAdvance? { isHumanTurn && !handHidden ? state.pendingAdvance : nil }

    var phaseDescription: String {
        if let w = state.winner { return "\(sideName(w)) victory" }
        if let b = state.pendingBombers.first {
            return b.choices == [.bomber] ? "Set-up: place \(b.count) Bomber\(b.count == 1 ? "" : "s")"
                                          : "Set-up: place \(b.count) special personnel"
        }
        if !state.pendingReconDraw.isEmpty { return "Recon: keep one card" }
        switch state.phase {
        case .playCard:
            if introPlaying { return "Bombardment…" }
            if let c = selectedCard {
                let p = GameEngine.previewOrders(c, side: viewingSide, in: state)
                let n = p.plan.unlimited ? p.units.count : min(p.plan.totalOrders, p.units.count)
                return "\(c.name): \(n) unit\(n == 1 ? "" : "s")"
            }
            return "Play a Command card"
        case .act:
            if state.pendingReplacements != nil { return "Replacements" }
            let plan = state.orderPlan
            let limit = plan.unlimited ? "all" : "\(plan.totalOrders)"
            let units = state.ordered.filter { $0 >= 0 }.count
            return "\(state.battleStarted ? "Battle" : "Orders") · \(units)/\(limit) ordered"
        case .setup:
            return "Set-up"
        }
    }

    /// One short line of guidance under the phase title.
    var contextHelp: String {
        if state.winner != nil { return "Start a new battle from the menu." }
        if let b = bomberPlacement {
            return b.choices == [.bomber] ? "Click an infantry unit to give it a Bomber."
                                          : "Choose a figure, then click the unit it joins."
        }
        if !reconChoice.isEmpty { return "Keep one card; the other is discarded." }
        if artilleryMode { return "Click a hex to fire \(artilleryDice) targeting dice." }
        if reactionOffer != nil { return "Play a card in answer, or pass." }
        if let c = choicePrompt {
            switch c.kind {
            case .espionage, .mataHari: return "Choose the card your opponent keeps."
            case .shortSupply: return "Click a highlighted baseline hex."
            }
        }
        if let pool = replacementPool { return "Click damaged units: \(pool.infantry) infantry, \(pool.any) any." }
        if let x = state.pendingExtraMove, state.activeSide == viewingSide {
            return "Unit #\(x.unitID) may move \(x.hexes) more hex\(x.hexes == 1 ? "" : "es")."
        }
        if awaitingEnemyReaction { return "The enemy is deciding…" }
        if isAITurn { return "The enemy is issuing orders…" }
        if let c = targetingCard { return "\(c.name): click a highlighted unit." }
        if let c = armedCard { return "\(c.name) armed for your next attack." }
        switch state.phase {
        case .playCard:
            return selectedCard != nil ? "Release over the map to play it." : "Drag a card onto the map."
        case .act:
            if selectedUnit != nil { return "Green: move. Red: attack." }
            return state.battleStarted ? "Attack with ordered units, then End Turn." : "Click a gold-ringed unit. Move first, then battle."
        case .setup:
            return "Waiting for set-up."
        }
    }

    func attackPreview(on hex: HexCoord) -> AttackPreview? { attacks.first { $0.target == hex } }

    // MARK: Intents

    func playCard(_ card: CommandCard) {
        guard canPlayCards else { return }
        if let why = GameEngine.commandCardBlocker(card, side: state.activeSide, in: state) {
            message = why == .nothingToCopy ? "Nothing to copy yet: your opponent has not played a Command card."
                : "\(card.name) is played in answer to an enemy close combat, not as your turn's card."
            selectedCardID = nil
            refresh()
            return
        }
        selectedCardID = nil
        // Infantry Assault and Artillery Bombard ask for a section or a mode first.
        if card.effect == .infantryAssault || (card.effect == .artilleryBombard && artilleryStrength > 0) {
            pendingPlayCard = card
            refresh()
            return
        }
        send(.playCard(card.id))
    }

    /// Pick up (or put down) a card to preview which sectors and units it would order.
    func selectCard(_ card: CommandCard) {
        guard canPlayCards else { return }
        selectedCardID = selectedCardID == card.id ? nil : card.id
        refresh()
    }

    /// Pick up a card without toggling (used when a drag starts).
    func pickUpCard(_ card: CommandCard) {
        guard canPlayCards, selectedCardID != card.id else { return }
        SoundFX.shared.play(.cardFlip, volume: 0.6)
        selectedCardID = card.id
        refresh()
    }

    func playSelectedCard() {
        if let c = selectedCard { playCard(c) }
    }

    /// Open the end-of-turn choice (draw a combat card or take HQ).
    func endTurn() {
        guard isHumanTurn, state.phase == .act, state.pendingReaction == nil, state.pendingChoice == nil,
              state.pendingReplacements == nil, state.activeSide == viewingSide else { return }
        targetingCardID = nil
        armedCardID = nil
        endTurnChoiceOpen = true
        SoundFX.shared.play(.click, volume: 0.6)
    }

    /// Room to draw another combat card at the end of the turn.
    var canDrawCombatCard: Bool {
        state.combatHand(state.activeSide).count < state.rules.combatHandLimit
            && !(state.combatDeck.isEmpty && state.combatDiscard.isEmpty)
    }

    func confirmEndTurn(_ choice: EndTurnChoice) {
        guard isHumanTurn else { return }
        endTurnChoiceOpen = false
        send(.endTurnChoosing(choice))
        if mode == .hotseat && state.winner == nil && state.pendingReconDraw.isEmpty { handHidden = true }
    }

    // MARK: Combat cards

    /// Why a combat card can't be used right now (nil if it can).
    func combatCardBlocker(_ c: CombatCard) -> String? {
        if c.timing.isReaction { return "A reaction: you are offered it at the right moment on your opponent's turn." }
        switch c.timing {
        case .afterOwnCloseCombat: return "Offered when one of your units wins a close combat and may gain ground."
        case .endOfTurn: return "Choose it when you end your turn and take HQ."
        default: break
        }
        let side = state.activeSide
        guard isHumanTurn, side == viewingSide else { return "Not your turn." }
        if state.phase == .playCard { return "Play a Command Card first." }
        if c.timing == .beforeOwnCloseCombat || c.timing == .beforeOwnCombat {
            if !GameEngine.ownSlotOpen(c, in: state) { return "You have already played a combat card this turn." }
            if state.hqCount(side) < c.hqCost { return "Needs \(c.hqCost) HQ (you have \(state.hqCount(side)))." }
            return nil
        }
        guard let err = GameEngine.ownTurnBlocker(c, in: state) else { return nil }
        switch err {
        case .combatCardAlreadyPlayed: return "You have already played a combat card this turn."
        case .notEnoughHQ: return "Needs \(c.hqCost) HQ (you have \(state.hqCount(side)))."
        case .mustPlayCard: return "Play a Command Card first."
        case .noArtillery: return "No reserve artillery in this scenario."
        case .invalidTarget: return c.effect == .counterIntelligence ? "The Combat discard pile is empty." : "No valid target."
        default:
            switch c.effect {
            case .messengerPigeons: return "Only with a Recon, Probe or Attack that names one section."
            case .tactician: return "Only with a Probe, Attack or Assault that names one section."
            case .wireCutters: return "Needs one of your ordered infantry units standing in wire."
            case .physician: return "Play it during orders, before any battle."
            default: return "Play it with your Command Card, before ordering any unit."
            }
        }
    }

    func useCombatCard(_ c: CombatCard) {
        if let why = combatCardBlocker(c) { message = why; return }
        switch c.timing {
        case .withCommand:
            switch c.effect.target {
            case .unit, .unitAndAmount:
                targetingCardID = targetingCardID == c.id ? nil : c.id
                selectedUnitID = nil
                refresh()
            case .sector, .discardCard:
                choiceCard = c
            case .none:
                send(.playCombatCard(cardID: c.id, targetID: nil))
            }
        case .afterMovement:
            send(.playCombatCard(cardID: c.id, targetID: nil))
        case .beforeOwnCloseCombat, .beforeOwnCombat:
            armedCardID = armedCardID == c.id ? nil : c.id
            refresh()
        default:
            break
        }
    }

    /// Tactician: the section; Counter Intelligence: the card taken back; Physician: the HQ spent.
    func confirmChoiceCard(_ choice: CardChoice) {
        guard let c = choiceCard else { return }
        choiceCard = nil
        var ch = choice
        if c.effect == .physician { ch.unitID = physicianTargetID }
        physicianTargetID = nil
        send(.playCombatCardWith(cardID: c.id, choice: ch))
    }

    func cancelChoiceCard() {
        choiceCard = nil
        physicianTargetID = nil
        refresh()
    }

    /// Infantry Assault and Artillery Bombard: the section or mode chosen before the card is played.
    func confirmPlay(_ options: CardPlayOptions) {
        guard let c = pendingPlayCard else { return }
        pendingPlayCard = nil
        send(.playCardWith(c.id, options))
    }

    func chooseCard(_ id: String) { send(.chooseCard(id)) }
    func finishReplacements() { send(.finishReplacements) }
    func returnRaider() { send(.returnRaider) }

    // MARK: Reserve artillery, wire, breakthrough, Recon

    var artilleryStrength: Int { state.scenarioRules.artilleryStrength(state.activeSide) }
    var artilleryCost: Int { GameEngine.artilleryCost(dice: artilleryDice, for: state.activeSide, in: state) }
    var maxArtilleryDice: Int { GameEngine.maxTargetingDice(for: state.activeSide, in: state) }
    var observationSide: Side? { GameEngine.observationAdvantage(in: state) }

    /// Why the artillery can't be ordered now (nil if it can).
    var artilleryBlocker: String? {
        guard isHumanTurn else { return "Not your turn." }
        guard state.phase == .act, let card = state.activeCard else { return "Play a Command Card first." }
        if artilleryStrength == 0 { return "No reserve artillery in this scenario." }
        let plan = state.orderPlan
        if plan.artilleryAttacks == 0 || !plan.allowances.contains(where: { !$0.battlefieldOnly }) {
            return "\(plan.card?.name ?? card.name) orders battlefield units only."
        }
        if state.artilleryShots >= plan.artilleryAttacks { return "The artillery has already fired this turn." }
        if !state.attacked.isEmpty { return "The artillery must fire before any unit battles." }
        if maxArtilleryDice == 0 { return "No HQ tokens to buy targeting dice." }
        if !state.map.allCoords.contains(where: { GameEngine.canOrderArtillery(at: $0, in: state) }) {
            return "No order left in a section for the artillery."
        }
        return nil
    }

    func toggleArtillery() {
        if artilleryMode { artilleryMode = false; scene.showTemplate(target: nil, ring: []); refresh(); return }
        if let why = artilleryBlocker { message = why; return }
        selectedUnitID = nil
        artilleryDice = maxArtilleryDice
        artilleryMode = true
        refresh()
    }

    func clearWire() {
        guard let id = selectedUnitID else { return }
        send(.clearWire(unitID: id))
    }

    /// Engineers: the hexes the selected unit may fortify, each with a name the player can pick from.
    var fortifyChoices: [(hex: HexCoord, label: String)] {
        guard let id = selectedUnitID, let u = state.unit(id) else { return [] }
        let here = BattleScene.center(u.position)
        return GameEngine.fortifyHexes(for: id, in: state).map { h -> (hex: HexCoord, label: String) in
            if h == u.position { return (h, "This hex") }
            let p = BattleScene.center(h)
            let east = p.x > here.x + 1, west = p.x < here.x - 1
            let north = p.y > here.y + 1, south = p.y < here.y - 1
            let name = (north ? "Up" : south ? "Down" : "") + (north || south ? (east ? "-right" : west ? "-left" : "") : (east ? "Right" : "Left"))
            return (h, "\(name): \(state.map.describe(h))")
        }
    }

    func fortify(_ hex: HexCoord) {
        guard let id = selectedUnitID else { return }
        send(.fortify(unitID: id, hex: hex))
    }

    func exitBattlefield() {
        guard let id = selectedUnitID else { return }
        send(.exitBattlefield(unitID: id))
    }

    func keepCommandCard(_ c: CommandCard) {
        send(.keepCommandCard(c.id))
        if mode == .hotseat && state.winner == nil { handHidden = true }
    }
    func takeTimePressureMedal() {
        send(.takeTimePressureMedal)
        if mode == .hotseat && state.winner == nil { handHidden = true }
    }

    /// The Battle Fury card the player could play with the current advance, if any.
    var furyCard: CombatCard? {
        guard let pa = advanceOffer, pa.battleFury else { return nil }
        return combatHand.first {
            $0.effect == .battleFury && $0.hqCost <= state.hqCount(state.activeSide) && GameEngine.ownSlotOpen($0, in: state)
        }
    }

    func advanceWithFury() {
        guard let pa = advanceOffer, let c = furyCard else { return }
        selectedUnitID = pa.unitID
        send(.advanceWithFury(unitID: pa.unitID, cardID: c.id))
    }

    func react(_ cardID: String) {
        guard let r = reactionOffer, r.options.contains(cardID) else { return }
        send(.react(cardID: cardID))
    }

    func declineReaction() {
        guard reactionOffer != nil else { return }
        send(.declineReaction)
    }

    func revealHand() { handHidden = false }

    func advance() {
        guard let pa = advanceOffer else { return }
        selectedUnitID = pa.unitID
        send(.advance(unitID: pa.unitID))
    }

    func holdGround() {
        guard advanceOffer != nil else { return }
        send(.holdGround)
    }

    func deselect() {
        selectedUnitID = nil
        selectedCardID = nil
        targetingCardID = nil
        armedCardID = nil
        endTurnChoiceOpen = false
        artilleryMode = false
        choiceCard = nil
        physicianTargetID = nil
        pendingPlayCard = nil
        scene.showTemplate(target: nil, ring: [])
        refresh()
    }

    /// Drag-to-move: pick up one of the player's units that can act. True if it is now selected.
    func pickUpUnit(at c: HexCoord) -> Bool {
        guard mode != .replay, isHumanTurn, !handHidden, state.phase == .act, bomberPlacement == nil, !artilleryMode,
              targetingCardID == nil, replacementPool == nil, advanceOffer == nil, choicePrompt == nil,
              state.pendingReaction == nil, state.pendingReconDraw.isEmpty,
              let u = state.unit(at: c), u.side == state.activeSide,
              GameEngine.eligibleUnits(in: state).contains(where: { $0.id == u.id }) else { return false }
        if selectedUnitID != u.id { hexClicked(c) }
        return selectedUnitID == u.id
    }

    func hexClicked(_ c: HexCoord) {
        guard mode != .replay else { return }
        // Set-up: click infantry to give them Bombers.
        if let b = bomberPlacement {
            let type = specialistToPlace(b)
            if let u = state.unit(at: c), GameEngine.specialistHosts(for: type, in: state).contains(where: { $0.id == u.id }) {
                send(type == .bomber ? .placeBomber(unitID: u.id) : .placeSpecialist(unitID: u.id, type: type))
            } else {
                let hosts = type.hosts.map { $0.def.name.lowercased() }.joined(separator: " or ")
                message = "A \(type.displayName) joins one of your \(hosts) units that has no special personnel yet."
            }
            return
        }
        // Short Supply: the unit's owner picks the baseline hex.
        if let pc = choicePrompt, pc.kind == .shortSupply {
            if pc.hexes.contains(c) { send(.chooseHex(c)) } else { message = "Click one of the highlighted baseline hexes." }
            return
        }
        guard isHumanTurn, !handHidden, state.pendingReaction == nil, state.pendingReconDraw.isEmpty,
              state.pendingChoice == nil else { return }
        if replacementPool != nil {
            if let u = state.unit(at: c), GameEngine.replacementTargets(in: state).contains(where: { $0.id == u.id }) {
                send(.assignReplacement(unitID: u.id))
            } else {
                message = "Click one of your damaged units (highlighted) to return a figure."
            }
            return
        }
        if let pa = advanceOffer, c == pa.to { advance(); return }
        if artilleryMode {
            if GameEngine.canOrderArtillery(at: c, in: state) {
                artilleryMode = false
                scene.showTemplate(target: nil, ring: [])
                send(.artillery(target: c, dice: artilleryDice))
            } else {
                message = "The artillery can only target a hex in a section your card orders."
            }
            return
        }
        if let card = targetingCard {
            if let u = state.unit(at: c), combatTargetIDs.contains(u.id) {
                targetingCardID = nil
                if card.effect == .physician {
                    physicianTargetID = u.id
                    choiceCard = card
                    refresh()
                } else {
                    send(.playCombatCard(cardID: card.id, targetID: u.id))
                }
            } else {
                targetingCardID = nil
                message = "\(card.name) not played."
                refresh()
            }
            return
        }
        if let sel = selectedUnitID {
            if moves[c] != nil { send(.move(unitID: sel, to: c)); return }
            if GameEngine.wireTargets(for: sel, in: state).contains(c), state.unit(at: c) == nil {
                send(.shellWire(unitID: sel, hex: c)); return
            }
            if let p = attackPreview(on: c) {
                if !crossFireGuns.isEmpty {
                    let guns = [sel] + crossFireGuns
                    crossFireGuns = []
                    send(.crossFire(unitIDs: guns, targetID: p.targetID))
                } else if let card = armedCard, p.isClose || card.timing == .beforeOwnCombat {
                    armedCardID = nil
                    send(.attackWithCard(unitID: sel, targetID: p.targetID, cardID: card.id))
                } else {
                    send(.attack(unitID: sel, targetID: p.targetID))
                }
                return
            }
        }
        if let u = state.unit(at: c), u.side == state.activeSide {
            if state.phase == .playCard { message = RuleError.mustPlayCard.localizedDescription; return }
            if GameEngine.canAct(u, in: state) {
                selectedUnitID = u.id
                message = ""
            } else {
                message = "That unit cannot be ordered with the current card."
            }
        } else {
            selectedUnitID = nil
        }
        refresh()
    }

    /// The battle as it stands, with everything needed to carry it on or replay it.
    var saveFile: SaveFile {
        SaveFile(title: "\(scenario.name), turn \(state.turn)", savedAt: Date(), scenario: scenario, state: state,
                 humanSide: humanSide, hotseat: mode == .hotseat, difficulty: difficulty, campaign: campaign)
    }

    /// The autosave, written at the end of every turn.
    func save() {
        guard mode != .replay else { return }
        do {
            try SaveStore.write(saveFile, to: SaveStore.autosaveURL)
        } catch {
            message = "Autosave failed: \(error.localizedDescription)"
        }
    }

    /// A save of the player's own, kept until they delete it.
    func saveAs() {
        guard mode != .replay else { return }
        do {
            try SaveStore.write(saveFile, to: SaveStore.newSlotURL(for: saveFile))
            message = "Battle saved. Find it under Saved Battles on the main menu."
        } catch {
            message = "Save failed: \(error.localizedDescription)"
        }
    }

    static func loadAutosave() -> SaveFile? { SaveStore.read(SaveStore.autosaveURL) }

    // MARK: Engine bridge

    // MARK: Retreat choice and undo

    /// The retreat the player already said to leave as it is.
    private var keptRetreat: RetreatChoice?
    /// A unit of the player's has just retreated and could have gone to the other hex behind it.
    var retreatOffer: RetreatChoice? {
        guard mode != .replay, let c = state.retreatChoice, c != keptRetreat, state.winner == nil, let u = state.unit(c.unitID),
              mode != .vsAI || u.side == humanSide else { return nil }
        return c
    }

    func switchRetreat() {
        guard retreatOffer != nil else { return }
        do {
            let events = try GameEngine.apply(.switchRetreat, to: &state)
            scene.play(events: events)
            summarise(events)
        } catch {
            message = error.localizedDescription
        }
        refresh()
    }

    func keepRetreat() {
        keptRetreat = state.retreatChoice
        refresh()
    }

    /// The position before the player's last move, kept only while nothing has been rolled or revealed since.
    @Published private var undoState: GameState?
    var canUndoMove: Bool { undoState != nil && isHumanTurn && !handHidden && state.winner == nil }

    func undoMove() {
        guard canUndoMove, let before = undoState else { return }
        undoState = nil
        state = before
        selectedUnitID = nil
        message = "Move taken back."
        refresh()
    }

    private func send(_ cmd: Command) {
        do {
            let before = state
            let events = try GameEngine.apply(cmd, to: &state)
            // A plain move can be taken back until dice are rolled or the enemy is offered an answer.
            if case .move = cmd, state.rng.state == before.rng.state, state.pendingReaction == nil,
               state.pendingAdvance == nil, state.pendingExtraMove == nil, before.pendingExtraMove == nil {
                undoState = before
            } else {
                undoState = nil
            }
            scene.play(events: events)
            summarise(events)
            message = ""
            if cmd.endsTurn { selectedUnitID = nil; targetingCardID = nil; armedCardID = nil; save() }
            if let x = state.pendingExtraMove, state.activeSide == viewingSide { selectedUnitID = x.unitID }
            if let id = selectedUnitID, state.pendingAdvance?.unitID != id, state.unit(id) == nil
                || (GameEngine.legalMoves(for: id, in: state).isEmpty && GameEngine.attackOptions(for: id, in: state).isEmpty) {
                selectedUnitID = nil
            }
        } catch {
            message = error.localizedDescription
        }
        refresh()
        // A card that orders nothing (no unit of yours in its section) goes straight on to the
        // end-of-turn choice, the same panel every other turn ends with.
        switch cmd {
        case .playCard, .playCardWith:
            if outOfOrders && state.winner == nil { endTurnChoiceOpen = true }
        default:
            break
        }
        if isAITurn { runAI() }
    }

    /// The AI defender answers the human's attack after the dice have landed.
    private func runAIReaction() {
        Task { @MainActor in
            let pause = max(0.3, self.scene.busyRemaining + (self.animationSpeed > 0 ? 0.4 / self.animationSpeed : 0))
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            guard self.awaitingEnemyReaction else { return }
            let cmd = self.difficulty.weights.reacts ? SimpleAI.reaction(in: self.state) : Command.declineReaction
            do {
                let events = try GameEngine.apply(cmd, to: &self.state)
                self.scene.play(events: events)
                self.summarise(events)
            } catch {
                self.message = "AI error: \(error.localizedDescription)"
                _ = try? GameEngine.apply(.declineReaction, to: &self.state)
            }
            self.refresh()
        }
    }

    private func announceTurn(_ side: Side) {
        guard state.winner == nil else { return }
        turnBanner = side
        let turn = state.turn
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self.turnBanner == side && self.state.turn == turn && self.state.activeSide == side { self.turnBanner = nil }
        }
    }

    /// The player at the screen is the one to act now.
    var isYourTurn: Bool { mode == .hotseat || state.activeSide == humanSide }

    private func showBanner(_ text: String) {
        cardBanner = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if self.cardBanner == text { self.cardBanner = nil }
        }
    }

    private func summarise(_ events: [GameEvent]) {
        var parts: [String] = []
        for e in events {
            switch e {
            case .tankBogRolled(let id, let f, let bogged):
                parts.append("Tank #\(id) bog roll: " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + (bogged ? ". Bogged down." : ". Clear."))
            case .tankConfirmRolled(let id, let f, let hits):
                parts.append("Tank #\(id), hits rolled again: " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + (hits > 0 ? ". \(hits) confirmed." : ". No damage."))
            case .tankRecoverRolled(let id, let f, let ok):
                parts.append("Tank #\(id) recovery: " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + (ok ? ". Free." : ". Still bogged."))
            case .tankDitched(let id): parts.append("Tank #\(id) ditched.")
            case .crossFire(let guns, let t, let d):
                parts.append("Cross fire on #\(t): \(guns.count) machine guns, \(d.reduce(0, +)) dice in one roll.")
            case .diceRolled(let a, let t, let f):
                lastRoll = f.map(DieFace.init(roll:))
                if let au = state.unit(a), let tu = state.unit(t) {
                    lastRollClose = au.position.distance(to: tu.position) == 1
                }
                parts.append("#\(a) → #\(t): " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + ".")
            case .unitHit(let id, let h, let r): parts.append("#\(id) loses \(h) figure(s), \(r) left.")
            case .hqGained(_, let n): parts.append("+\(n) HQ.")
            case .unitRetreated(let id, _, _): parts.append("#\(id) fell back.")
            case .unitAdvanced(let id, _, _, let fury): parts.append("#\(id) gained ground\(fury ? " and may attack again (Battle Fury)" : "").")
            case .retreatBlocked(let id): parts.append("#\(id) could not retreat (+1 casualty).")
            case .unitDestroyed(let id, let by):
                showBanner("🎖 \(sideName(by)) medal: unit #\(id) wiped out")
                parts.append("#\(id) wiped out (last figure) — \(sideName(by)) gains a medal.")
            case .objectiveTaken(let name, let side):
                showBanner("★ \(sideName(side)) medal: holding \(name)")
                parts.append("\(sideName(side)) takes \(name) — objective medal.")
            case .objectiveLost(let name, let side):
                parts.append("\(sideName(side)) loses the \(name) medal.")
            case .combatCardPlayed(let side, let name):
                showBanner("\(sideName(side)): \(name)")
                parts.append("\(sideName(side)) plays \(name).")
            case .combatCardRolled(let name, let t, let f):
                lastRoll = f.map(DieFace.init(roll:))
                lastRollClose = false
                parts.append("\(name) on #\(t): " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + ".")
            case .unitRecovered(let id, let n): parts.append("#\(id) recovers \(n) figure(s).")
            case .hexFortified(_, let id): parts.append("#\(id)'s Engineers dig a fortified position.")
            case .rangeMarked(let id): parts.append("The Spotter has the range of #\(id).")
            case .unitRemoved(let id): parts.append("#\(id) carried from the field — no medal.")
            case .hqTaken(let side, let n): parts.append("\(sideName(side)) takes \(n) HQ.")
            case .reactionOffered(let side, let d):
                if mode == .hotseat || side == humanSide { parts.append("#\(d) may answer with a combat card.") }
            case .artilleryFired(let side, _, let dice, let on):
                showBanner("\(sideName(side)) reserve artillery: \(dice.count) targeting dice")
                parts.append("Artillery: targeting \(dice.map(String.init).joined(separator: " "))\(on > 0 ? ", \(on) on target" : "").")
            case .shellsLanded(let h, let f, let on):
                lastRoll = f.map(DieFace.init(roll:))
                lastRollClose = on
                parts.append("Shells at (\(h.col),\(h.row)): " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + ".")
            case .craterCreated(let h): parts.append("A shell crater opens at (\(h.col),\(h.row)).")
            case .wireRemoved(let h): parts.append("Wire cleared at (\(h.col),\(h.row)).")
            case .medalAwarded(let side, let why):
                showBanner("🎖 \(sideName(side)) medal: \(why)")
                parts.append("\(sideName(side)) gains a medal: \(why).")
            case .unitExited(let id, _): parts.append("#\(id) breaks through.")
            case .bomberPlaced(let id): parts.append("A Bomber joins unit #\(id).")
            case .specialistPlaced(let id, let type): parts.append("\(type.displayName) joins unit #\(id).")
            case .specialistChecked(let id, let roll, let lost):
                parts.append("Unit #\(id) casualty check: \(DieFace(roll: roll).symbol). " + (lost ? "Its special personnel figure is lost." : "The figure survives."))
            case .turnEnded(let side):
                announceTurn(side.opponent)
            case .tacticRolled(let name, let f):
                lastRoll = f.map(DieFace.init(roll:))
                lastRollClose = false
                parts.append("\(name): " + f.map { DieFace(roll: $0).symbol }.joined(separator: ", ") + ".")
            case .extraMoveRolled(let id, let f, let n):
                lastRoll = f.map(DieFace.init(roll:))
                lastRollClose = false
                parts.append("#\(id) over the top: " + (n > 0 ? "\(n) extra hex\(n == 1 ? "" : "es")." : "no extra move."))
            case .cardCopied(let side, let name):
                showBanner("\(sideName(side)) counter-attack: \(name)")
                parts.append("\(sideName(side)) copies \(name).")
            case .commandCardReaction(let side, let name):
                showBanner("\(sideName(side)): \(name)!")
                parts.append("\(sideName(side)) play \(name).")
            case .ordersReduced(let side): parts.append("\(sideName(side)) may order only 1 battlefield unit (Lost Messenger).")
            case .combatCardRefunded(let side, let name): parts.append("\(name) goes back to \(sideName(side))'s hand.")
            case .flagsIgnoredForTurn(let side): parts.append("\(sideName(side)) hold at all costs: their units ignore Flags this turn.")
            case .soldierHitsCancelled(let id): parts.append("Body armour saves #\(id) from the Soldier hits.")
            case .unitReturned(let id, _, _): parts.append("#\(id) goes back to where it started.")
            case .unitRelocated(let id, _, _): parts.append("#\(id) falls back to its baseline.")
            case .cardsDiscarded(let side, let n, let cmd): parts.append("\(sideName(side)) lose \(n) \(cmd ? "Command" : "Combat") card\(n == 1 ? "" : "s").")
            case .combatCardRecovered(let side, let name): parts.append("\(sideName(side)) take \(name) back from the discard pile.")
            case .decksReshuffled: parts.append("Both decks are reshuffled.")
            case .attackCancelled(let id): parts.append("#\(id) can no longer attack.")
            case .hqSpent(let side, let n): parts.append("\(sideName(side)) spends \(n) HQ.")
            default: break
            }
        }
        if !parts.isEmpty { lastCombat = parts.joined(separator: " ") }
    }

    private func refresh() {
        if tutorialStep != nil { tutorialCheck() }
        outOfOrders = computeOutOfOrders()
        let planSectors = state.activeCard == nil ? [] : state.orderPlan.highlightSectors
        if let pc = choicePrompt, pc.kind == .shortSupply {
            moves = [:]
            attacks = []
            scene.sync(state: state, moves: Set(pc.hexes), targets: Set(pc.unitID.flatMap { state.unit($0)?.position }.map { [$0] } ?? []),
                       selected: nil, sectors: [])
            return
        }
        if replacementPool != nil {
            moves = [:]
            attacks = []
            scene.sync(state: state, moves: [], targets: Set(GameEngine.replacementTargets(in: state).map(\.position)),
                       selected: nil, sectors: [])
            return
        }
        if targetingCard != nil {
            let targets = state.units.filter { combatTargetIDs.contains($0.id) }.map(\.position)
            moves = [:]
            attacks = []
            scene.sync(state: state, moves: [], targets: Set(targets), selected: nil, sectors: planSectors)
            return
        }
        if artilleryMode {
            moves = [:]
            attacks = []
            let targets = state.map.allCoords.filter { GameEngine.canOrderArtillery(at: $0, in: state) && state.unit(at: $0)?.side != state.activeSide }
            scene.sync(state: state, moves: [], targets: Set(targets.filter { state.unit(at: $0) != nil }), selected: nil,
                       sectors: planSectors)
            return
        }
        if let id = selectedUnitID {
            moves = GameEngine.legalMoves(for: id, in: state)
            attacks = GameEngine.attackOptions(for: id, in: state, modifiers: AttackModifiers.forCard(armedCard?.effect))
            // Machine Gun Cross Fire: with other guns added, only targets every gun can hit are offered,
            // each as one combined roll.
            if crossFireLead != id { crossFireLead = id; crossFireGuns = [] }
            let able = Set(GameEngine.crossFireCandidates(for: id, in: state).map(\.id))
            crossFireGuns = crossFireGuns.filter { able.contains($0) }
            if !crossFireGuns.isEmpty {
                attacks = GameEngine.crossFireOptions(attackers: [id] + crossFireGuns, in: state)
                moves = [:]
            }
        } else {
            moves = [:]
            attacks = []
            crossFireLead = nil
            crossFireGuns = []
        }
        if let pa = advanceOffer { moves[pa.to] = 0 }
        // While a card is picked up but not played, preview its sectors and the units it could order.
        if let card = selectedCard ?? pendingPlayCard {
            let side = viewingSide
            let p = GameEngine.previewOrders(card, side: side, in: state)
            scene.sync(state: state, moves: [], targets: [], selected: nil, sectors: p.plan.highlightSectors,
                       sectorSide: side, previewUnits: Set(p.units))
            return
        }
        let wireTargets = selectedUnitID.map { GameEngine.wireTargets(for: $0, in: state) } ?? []
        scene.sync(state: state, moves: Set(moves.keys), targets: Set(attacks.map(\.target)).union(wireTargets),
                   selected: selectedUnit?.position, sectors: planSectors)
    }

    /// Nothing left to do this turn: every unit that could act has neither a move nor an attack.
    private func computeOutOfOrders() -> Bool {
        guard isHumanTurn, !handHidden, state.phase == .act, state.pendingAdvance == nil, state.pendingReaction == nil,
              state.pendingChoice == nil, state.pendingReplacements == nil, state.activeSide == viewingSide
        else { return false }
        if GameEngine.canReturnRaider(in: state) { return false }
        let mine = GameEngine.eligibleUnits(in: state).filter { $0.side == state.activeSide }
        if mine.contains(where: { u in
            !GameEngine.legalMoves(for: u.id, in: state).isEmpty || !GameEngine.attackOptions(for: u.id, in: state).isEmpty
                || GameEngine.canClearWire(u.id, in: state) || !GameEngine.wireTargets(for: u.id, in: state).isEmpty
                || !GameEngine.fortifyHexes(for: u.id, in: state).isEmpty
                || GameEngine.canExit(u.id, in: state)
        }) { return false }
        // The reserve artillery can still fire on an enemy.
        let gunsReady = state.attacked.isEmpty && state.artilleryShots < state.orderPlan.artilleryAttacks && maxArtilleryDice > 0
            && state.units.contains { $0.side != state.activeSide && GameEngine.canOrderArtillery(at: $0.position, in: state) }
        return !gunsReady
    }

    private func runAI() {
        guard !aiThinking else { return }
        aiThinking = true
        Task { @MainActor in
            while self.isAITurn {
                // Give the player a moment to choose the other retreat hex before the enemy carries on.
                var waited = 0.0
                while self.retreatOffer != nil && waited < 12 {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    waited += 0.2
                }
                if self.retreatOffer != nil { self.keepRetreat() }
                self.undoState = nil
                let snapshot = self.state
                let level = self.difficulty
                let cmd = await Task.detached(priority: .userInitiated) { SimpleAI.nextCommand(in: snapshot, difficulty: level) }.value
                // Let the player watch dice land and casualties fall before the next order.
                let base = self.animationSpeed <= 0 ? 0.05 : 0.45 / self.animationSpeed
                let pause = max(base, self.scene.busyRemaining + (self.animationSpeed > 0 ? 0.9 / self.animationSpeed : 0))
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                guard let cmd else { break }
                self.aiThinking = true
                do {
                    let events = try GameEngine.apply(cmd, to: &self.state)
                    self.scene.play(events: events)
                    self.summarise(events)
                    if cmd.endsTurn { self.save() }
                } catch {
                    self.message = "AI error: \(error.localizedDescription)"
                    break
                }
                self.refresh()
            }
            self.aiThinking = false
        }
    }
}

extension Command {
    var endsTurn: Bool {
        switch self {
        case .endTurn, .endTurnChoosing: return true
        default: return false
        }
    }
}

/// A card offered in a reaction window (a combat card, or the Strike First command card: no HQ cost).
struct ReactionCard: Identifiable {
    let id: String
    let name: String
    let cost: String
    let text: String
}
