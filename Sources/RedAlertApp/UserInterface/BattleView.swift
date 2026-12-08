import SwiftUI
import AppKit
import SpriteKit
import GameCore

struct BattleView: View {
    @ObservedObject var vm: GameViewModel
    var onExit: () -> Void
    @AppStorage("panel.sidebar") private var sidebarOpen = true
    @AppStorage(Palette.saveEnergyKey) private var saveEnergy = true
    @AppStorage("debug.counters") private var showCounters = false
    @AppStorage(Wildlife.key) private var wildlifeOn = true
    @AppStorage(Bakery.key) private var bakedDrawing = true
    @Environment(\.controlActiveState) private var windowState
    @AppStorage("panel.hand") private var showHand = true
    @AppStorage("panel.combat") private var showCombat = true
    @AppStorage("panel.artillery") private var showArtillery = true
    @AppStorage("sound.enabled") private var soundOn = true
    @AppStorage("control.dragUnits") private var dragUnits = false
    @AppStorage("view.flipped") private var boardFlipped = false
    @AppStorage("sound.volume") private var soundVolume = 0.8
    @AppStorage("panel.unit") private var showUnit = true
    @AppStorage("panel.phase") private var showPhase = true
    @State private var showObjectives = false
    @AppStorage("panel.lastCombat") private var showLastCombat = true
    @State private var showLog = false
    @State private var previewCard: CommandCard?
    @State private var previewCombat: CombatCard?
    @State private var dragCard: CommandCard?
    @State private var dragLocation: CGPoint = .zero
    @State private var battlefieldFrame: CGRect = .zero
    @State private var handFrame: CGRect = .zero
    @State private var physicianAmount = 1
    @State private var showInPlay = false
    @State private var showRoll = false
    /// After the battle: the result panel is put away so the field can be looked over.
    @State private var surveying = false
    @State private var recoveryDice = 0
    @FocusState private var focusedCombat: String?
    private static let space = "battleScreen"

    private var dragOverBattlefield: Bool { dragCard != nil && battlefieldFrame.contains(dragLocation) && vm.canPlayCards }

    /// The hand slot a dragged card would drop into, if it is over the hand.
    private var insertionSlot: Int? {
        guard dragCard != nil, handFrame.insetBy(dx: -30, dy: -20).contains(dragLocation) else { return nil }
        let hand = vm.visibleHand
        let selectedIndex = hand.firstIndex { $0.id == vm.selectedCardID }
        return HandColumn.slot(atLocalY: dragLocation.y - handFrame.minY, count: hand.count, selectedIndex: selectedIndex)
    }

    /// The side panel widens a little with larger text so lines do not wrap to nothing.
    static var sidebarWidth: CGFloat { 340 * min(1.2, max(1, Palette.textScale)) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack(spacing: 0) {
                // Everything except the map lives in one column on the left.
                if sidebarOpen {
                    sidebar
                        .frame(width: Self.sidebarWidth)
                        .transition(.move(edge: .leading))
                    Rectangle().fill(Color.black.opacity(0.6)).frame(width: 1)
                }
                // The battlefield takes the full height and all remaining width.
                ZStack {
                    SpriteView(scene: vm.scene, preferredFramesPerSecond: Palette.frameRate(saving: saveEnergy, active: windowState != .inactive),
                               debugOptions: showCounters ? [.showsFPS, .showsNodeCount, .showsDrawCount] : [])
                        .accessibilityLabel("Battlefield")
                    if let c = dragCard, vm.canPlayCards, insertionSlot == nil {
                        // Drop zone feedback while a card is dragged out of the hand.
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Palette.accent.opacity(dragOverBattlefield ? 0.9 : 0.35),
                                          style: StrokeStyle(lineWidth: dragOverBattlefield ? 4 : 2, dash: dragOverBattlefield ? [] : [10, 8]))
                            .padding(6)
                            .allowsHitTesting(false)
                        VStack {
                            Text(dragOverBattlefield ? "Release to play \(c.name)" : "Drag onto the battlefield to play · or back into your hand to reorder")
                                .font(Palette.title(14)).foregroundStyle(Palette.accent)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(Capsule().fill(Color.black.opacity(0.7)))
                                .padding(.top, 14)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }
                    VStack {
                        Spacer()
                        if !vm.message.isEmpty {
                            Text(vm.message)
                                .font(Palette.body(13)).foregroundStyle(Palette.text)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(Color.red.opacity(0.45)))
                                .padding(.bottom, 12)
                        }
                    }
                    if let c = previewCard, dragCard == nil {
                        // Hovered card shown large over the middle of the map; ignores the mouse.
                        VStack(spacing: 10) {
                            CardFace(card: c, highlighted: c.id == vm.selectedCardID)
                                .scaleEffect(1.8)
                                .frame(width: CardFace.size.width * 1.8, height: CardFace.size.height * 1.8)
                                .shadow(color: .black.opacity(0.7), radius: 24, y: 10)
                            Text(vm.canPlayCards ? "Click to bring to front · drag onto the map to play"
                                                 : "Click to bring to front · not your turn to play a card")
                                .font(Palette.body(12)).foregroundStyle(Palette.text)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Color.black.opacity(0.7)))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    if let c = previewCombat, dragCard == nil {
                        CombatCardFace(card: c)
                            .scaleEffect(1.8)
                            .frame(width: CardFace.size.width * 1.8, height: CardFace.size.height * 1.8)
                            .shadow(color: .black.opacity(0.7), radius: 24, y: 10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    // Whose turn it is: a coloured frame round the map, and a large announcement at each change.
                    Rectangle()
                        .strokeBorder(Palette.side(vm.state.activeSide).opacity(0.85), lineWidth: 5)
                        .allowsHitTesting(false)
                    if let side = vm.turnBanner, !vm.handHidden, !vm.introPlaying { turnBannerView(side) }
                    VStack { HStack { Spacer(); zoomControls }; Spacer() }
                    if vm.introPlaying { bombardmentTitle }
                    if let b = vm.cardBanner { cardBannerView(b) }
                    if let pa = vm.advanceOffer { VStack { Spacer(); advancePrompt(pa) } }
                    if let r = vm.reactionOffer { VStack { Spacer(); reactionPrompt(r) } }
                    if vm.mode == .replay { VStack { Spacer(); replayBar } }
                    if vm.retreatOffer != nil && vm.reactionOffer == nil { VStack { retreatPrompt; Spacer() } }
                    if vm.canUndoMove && vm.advanceOffer == nil {
                        VStack { Spacer(); HStack { undoButton; Spacer() } }
                    }
                    if let b = vm.bomberPlacement { VStack { bomberPrompt(b); Spacer() } }
                    if !vm.reconChoice.isEmpty { reconOverlay }
                    if let c = vm.pendingPlayCard { playOptionsOverlay(c) }
                    if let c = vm.choiceCard { combatChoiceOverlay(c) }
                    if let pc = vm.choicePrompt { choiceOverlay(pc) }
                    if let pool = vm.replacementPool { VStack { replacementsBanner(pool); Spacer() } }
                    if vm.awaitingEnemyReaction {
                        VStack { Spacer(); Text("Enemy deciding whether to answer…").font(Palette.body(12)).foregroundStyle(Palette.text)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Color.black.opacity(0.7))).padding(.bottom, 52) }
                            .allowsHitTesting(false)
                    }
                    if vm.outOfOrders && !vm.endTurnChoiceOpen && vm.advanceOffer == nil {
                        VStack { Spacer(); HStack { Spacer(); outOfOrdersButton } }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if showInPlay, let c = vm.state.activeCard { inPlayOverlay(c) }
                    if vm.endTurnChoiceOpen { endTurnChoice }
                    if vm.tutorialStep != nil && vm.state.winner == nil {
                        VStack { HStack { Spacer(); TutorialPanel(vm: vm).padding(16) }; Spacer() }
                            .padding(.top, 44)
                    }
                    if let w = vm.state.winner {
                        if surveying { surveyBar(w) } else { victoryBanner(w) }
                    }
                    if showRoll, let w = vm.state.winner {
                        RollOfHonourView(fallen: vm.state.fallen ?? [], winner: w,
                                         nations: [.british: vm.state.nation(of: .british), .german: vm.state.nation(of: .german)],
                                         battle: vm.scenario.name,
                                         turns: vm.state.turn, onDone: { showRoll = false }, onExit: onExit)
                            .transition(.opacity)
                    }
                }
                .onChange(of: vm.state.winner) { _, w in
                    // The result panel waits for the player: survey the field, read the roll, or leave.
                    showRoll = false
                    surveying = false
                }
                .clipped()
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { battlefieldFrame = g.frame(in: .named(Self.space)) }
                        .onChange(of: g.frame(in: .named(Self.space))) { _, f in battlefieldFrame = f }
                })
            }
        }
        .coordinateSpace(name: Self.space)
        .overlay(alignment: .topLeading) {
            if let c = dragCard {
                // The card follows the pointer while dragged.
                CardFace(card: c, highlighted: dragOverBattlefield)
                    .scaleEffect(0.85)
                    .rotationEffect(.degrees(dragOverBattlefield ? 0 : -4))
                    .shadow(color: .black.opacity(0.6), radius: 14, y: 8)
                    .position(dragLocation)
                    .allowsHitTesting(false)
            }
        }
        .background(Color(red: 0.07, green: 0.08, blue: 0.07))
        .overlay { if vm.handHidden { handoverCurtain } }
        .sheet(isPresented: $showLog) { battleLogSheet }
        .onChange(of: vm.state.activeCard?.id) { _, _ in showInPlay = false }
        .animation(.easeInOut(duration: 0.2), value: sidebarOpen)
        .animation(.easeOut(duration: 0.12), value: previewCard?.id)
        .animation(.easeOut(duration: 0.12), value: previewCombat?.id)
        .animation(.spring(duration: 0.35), value: vm.outOfOrders)
        .animation(.easeInOut(duration: 0.25), value: vm.cardBanner)
        .animation(.easeInOut(duration: 0.5), value: vm.introPlaying)
        .animation(.easeInOut(duration: 0.3), value: vm.turnBanner)
        .animation(.easeInOut(duration: 0.3), value: vm.state.activeSide)
        .onAppear {
            MedalSlot.started = Date()
            vm.scene.setInsets(left: 0, right: 0)
            SoundFX.shared.startAmbience()
        }
        .onDisappear { SoundFX.shared.stopAmbience() }
        .onChange(of: soundOn) { _, on in
            if on { SoundFX.shared.startAmbience() } else { SoundFX.shared.stopAll(); SoundFX.shared.stopAmbience() }
        }

    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 18) {
            Button { sidebarOpen.toggle() } label: { Image(systemName: "sidebar.left") }
                .keyboardShortcut("[", modifiers: .command).help("Show or hide the side panel (⌘[)")
            Text(vm.state.scenarioName.uppercased()).font(Palette.title(15)).foregroundStyle(Palette.accent)
            Divider().frame(height: 18)
            Label("Turn \(vm.state.turn)", systemImage: "clock").help("Current turn")
            HStack(spacing: 7) {
                SideEmblem(side: vm.state.activeSide, height: 14)
                Text(vm.mode == .vsAI
                     ? (vm.isYourTurn ? "YOUR TURN · \(vm.sideName(vm.state.activeSide).uppercased())" : "ENEMY TURN · \(vm.sideName(vm.state.activeSide).uppercased())")
                     : "\(vm.sideName(vm.state.activeSide).uppercased()) TO PLAY")
                    .font(Palette.title(13)).foregroundStyle(.white)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Palette.side(vm.state.activeSide).opacity(0.9)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .help("Active player")
            if vm.aiThinking { ProgressView().controlSize(.small) }
            Divider().frame(height: 18)
            objectivesBar
            Spacer(minLength: 8)
            medalTrack(.british)
            medalTrack(.german)
            Label("HQ \(vm.state.hqCount(vm.viewingSide))", systemImage: "star.square").foregroundStyle(Palette.accent)
                .help("HQ tokens: pay for Combat Cards. Earned from HQ dice and at the end of your turn.")
            Menu {
                Toggle("Show grid (G)", isOn: $vm.showGrid)
                Toggle("Sound effects (M)", isOn: $soundOn)
                Picker("Volume", selection: $soundVolume) {
                    Text("Quiet").tag(0.35); Text("Normal").tag(0.8); Text("Loud").tag(1.0)
                }
                Picker("Combat animations", selection: $vm.animationSpeed) {
                    Text("Normal").tag(1.0); Text("Fast").tag(3.0); Text("Off").tag(0.0)
                }
                if vm.groundYearFixed {
                    Text("Ground: \(Palette.groundLabel(vm.groundYear))")
                } else {
                    Picker("Ground (year)", selection: Binding(get: { vm.groundYear }, set: { vm.setGroundYear($0) })) {
                        ForEach(1914...1918, id: \.self) { Text(Palette.groundLabel($0)).tag($0) }
                    }
                }
                Menu("Graphics") {
                    ForEach(GraphicsOptions.Feature.allCases) { f in
                        Toggle(f.title, isOn: Binding(get: { GraphicsOptions.isOn(f) }, set: { vm.setGraphics(f, $0) }))
                    }
                    Toggle("English under foreign remarks", isOn: Binding(get: { ChatterDirector.translate },
                                                                          set: { ChatterDirector.translate = $0; vm.setGraphics(.chatter, GraphicsOptions.chatter) }))
                    Divider()
                    Button("All on") { vm.setAllGraphics(true) }
                    Button("All off (as in 1.1)") { vm.setAllGraphics(false) }
                }
                Button("Zoom in (+)") { vm.scene.zoomStep(closer: true) }
                Button("Zoom out (−)") { vm.scene.zoomStep(closer: false) }
                Button("Fit whole battlefield (0)") { vm.scene.resetCamera() }
                Toggle("Drag units to move", isOn: $dragUnits)
                Toggle("Germans at the bottom", isOn: Binding(get: { boardFlipped }, set: { on in
                    boardFlipped = on
                    vm.flipBoard(on)
                }))
                TextSizePicker()
                Toggle("Save energy (30 frames a second)", isOn: $saveEnergy)
                Toggle("Fast drawing (art baked into textures)", isOn: Binding(get: { bakedDrawing }, set: { on in
                    bakedDrawing = on
                    vm.setBaked(on)
                }))
                Toggle("Wildlife", isOn: Binding(get: { wildlifeOn }, set: { on in
                    wildlifeOn = on
                    vm.scene.setWildlife(on)
                }))
                Toggle("Show performance counters", isOn: $showCounters)
                Button("Save battle") { vm.saveAs() }
                    .disabled(vm.mode == .replay)
                Divider()
                Button("Battle log…") { showLog = true }
                Button("Save & exit to menu") { vm.save(); onExit() }
            } label: { Image(systemName: "gearshape") }
                .menuIndicator(.hidden).fixedSize()
            if vm.fromEditor {
                Button { onExit() } label: { Label("Back to Editor", systemImage: "square.and.pencil") }
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                    .help("Stop the playtest and return to the scenario editor.")
            }
            Button("Toggle sound") { soundOn.toggle() }.keyboardShortcut("m", modifiers: [])
                .opacity(0).frame(width: 1, height: 1).accessibilityHidden(true)
            Button("Toggle grid") { vm.showGrid.toggle() }.keyboardShortcut("g", modifiers: [])
                .opacity(0).frame(width: 1, height: 1).accessibilityHidden(true)
            Button("Toggle hand") { showHand.toggle() }.keyboardShortcut("c", modifiers: [])
                .opacity(0).frame(width: 1, height: 1).accessibilityHidden(true)
        }
        .font(Palette.body(13))
        .foregroundStyle(Palette.text)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Palette.panel)
    }

    /// The goal and every medal objective, in the top bar: who holds each one and what it is worth.
    private var objectivesBar: some View {
        HStack(spacing: 8) {
            Button { showObjectives.toggle() } label: {
                Label("GOAL: \(vm.state.rules.medalsToWin) MEDALS", systemImage: "target")
                    .font(Palette.title(12)).foregroundStyle(Palette.accent)
            }
            .buttonStyle(.plain)
            .help("First side to \(vm.state.rules.medalsToWin) Victory Medals wins. 1 medal for each enemy unit wiped out, plus the objectives shown here. Click for the briefing and special rules.")
            .popover(isPresented: $showObjectives, arrowEdge: .bottom) { objectivesPopover }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(vm.state.objectives.enumerated()), id: \.offset) { i, o in
                        let holder = vm.state.objectiveHolders[i]
                        HStack(spacing: 5) {
                            if let h = holder { SideEmblem(side: h, height: 11) }
                            else { Image(systemName: "circle.dashed").font(.system(size: 10)).foregroundStyle(Palette.dim) }
                            Text(o.name).font(Palette.body(11)).foregroundStyle(Palette.text).lineLimit(1)
                            Text("+\(o.value)").font(Palette.title(11)).foregroundStyle(Palette.accent)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(holder.map { Palette.side($0).opacity(0.45) } ?? Color.white.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(holder.map { Palette.side($0) } ?? Palette.dim.opacity(0.4), lineWidth: 1))
                        .help(o.summary + (holder.map { " Held now by the \(vm.sideName($0))." } ?? " Not held."))
                    }
                }
            }
            .frame(maxWidth: 520)
        }
    }

    private var objectivesPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HOW TO WIN").font(Palette.title(13)).foregroundStyle(Palette.accent)
            Text("First to \(vm.state.rules.medalsToWin) Victory Medals. Each enemy unit wiped out is 1 medal.")
                .font(Palette.body(12))
            ForEach(vm.scenario.objectives, id: \.self) {
                Text("• \($0)").font(Palette.body(12)).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(vm.state.objectives.enumerated()), id: \.offset) { i, o in
                HStack(alignment: .top, spacing: 6) {
                    if let h = vm.state.objectiveHolders[i] { SideEmblem(side: h, height: 10) }
                    else { Image(systemName: "circle.dashed").font(.system(size: 10)) }
                    Text(o.summary).font(Palette.body(11)).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !(vm.scenario.specialRules ?? []).isEmpty {
                Text("SPECIAL RULES").font(Palette.title(11)).foregroundStyle(Palette.accent).padding(.top, 4)
                ForEach(vm.scenario.specialRules ?? [], id: \.self) {
                    Text("▸ \($0)").font(Palette.body(11)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
    }

    private func medalTrack(_ side: Side) -> some View {
        HStack(spacing: 3) {
            SideEmblem(side: side, height: 12)
            // Kill medals first (medal), then objective medals (star), then empty slots.
            let objectives = vm.objectiveMedals(side)
            let kills = max(0, vm.state.medalCount(side) - objectives)
            ForEach(0..<vm.state.rules.medalsToWin, id: \.self) { i in
                if i < kills {
                    MedalSlot(symbol: "medal.fill", color: Palette.accent, won: true)
                } else if i < kills + objectives {
                    MedalSlot(symbol: "star.circle.fill", color: Color(red: 0.95, green: 0.82, blue: 0.4), won: true)
                } else {
                    MedalSlot(symbol: "medal", color: Palette.dim.opacity(0.5), won: false)
                }
            }
        }
        .help("\(vm.sideName(side)): \(vm.state.medalCount(side)) of \(vm.state.rules.medalsToWin) Victory Medals — \(max(0, vm.state.medalCount(side) - vm.objectiveMedals(side))) for units wiped out (medal), \(vm.objectiveMedals(side)) for objectives held (star). A unit only gives a medal when its last figure falls.")
        .accessibilityElement(children: .combine)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    collapsible("Phase", isOpen: $showPhase) {
                        Text(vm.phaseDescription).font(Palette.title(13)).foregroundStyle(Palette.accent)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(vm.contextHelp).font(Palette.body(12)).foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    collapsible("Cards · \(vm.state.hqCount(vm.mode == .vsAI ? vm.humanSide : vm.state.activeSide)) HQ", isOpen: $showHand) { cardsSection }
                    if vm.artilleryStrength > 0 || vm.state.scenarioRules.artilleryStrength(vm.viewingSide) > 0 {
                        collapsible("Reserve artillery", isOpen: $showArtillery) { artillerySection }
                    }
                    collapsible("Unit & terrain", isOpen: $showUnit) { unitSection }
                    if !vm.lastCombat.isEmpty {
                        collapsible("Last combat", isOpen: $showLastCombat) {
                            if !vm.lastRoll.isEmpty { DiceReadout(faces: vm.lastRoll, close: vm.lastRollClose) }
                            Text(vm.lastCombat).font(Palette.body(12)).foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
            }
            actionBar
        }
        .background(Palette.panel)
    }

    /// Command cards on the left, combat cards beside them, and the card in play underneath.
    private var cardsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("COMMAND").font(Palette.title(8)).foregroundStyle(Palette.dim)
                    commandHand
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("COMBAT").font(Palette.title(8)).foregroundStyle(Palette.dim)
                    combatSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            inPlayRow
        }
    }

    /// The card in play: tap it to read the whole card.
    private var inPlayRow: some View {
        HStack(alignment: .top, spacing: 10) {
            if let c = vm.state.activeCard {
                Button { showInPlay = true } label: {
                    CardFace(card: c).scaleEffect(0.5, anchor: .topLeading)
                        .frame(width: CardFace.size.width * 0.5, height: CardFace.size.height * 0.5, alignment: .topLeading)
                }
                .buttonStyle(.plain)
                .help("Click to read \(c.name) in full")
                .accessibilityLabel("Card in play: \(c.name). Click to read it in full.")
            } else {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.dim.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(width: CardFace.size.width * 0.5, height: CardFace.size.height * 0.5)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.state.activeCard == nil ? "NO CARD IN PLAY" : "IN PLAY · CLICK TO READ")
                    .font(Palette.title(8)).foregroundStyle(Palette.dim)
                if let c = vm.state.activeCard {
                    Text(c.name).font(Palette.title(13)).foregroundStyle(Palette.text)
                    if let eff = vm.state.orderPlan.card, eff.name != c.name {
                        Text("As \(eff.name)").font(Palette.title(10)).foregroundStyle(Palette.accent)
                    }
                    Text(vm.state.orderPlan.summary).font(Palette.body(11)).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Command deck \(vm.state.commandDeck.count) · discard \(vm.state.commandDiscard.count)")
                    .font(Palette.body(10)).foregroundStyle(Palette.dim)
                Text("Combat deck \(vm.state.combatDeck.count) · discard \(vm.state.combatDiscard.count)")
                    .font(Palette.body(10)).foregroundStyle(Palette.dim)
            }
        }
        // A card the other side has played is framed in their colour with a tab, so it is never taken for yours.
        .padding(enemyCardInPlay ? 8 : 0)
        .padding(.top, enemyCardInPlay ? 6 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            if enemyCardInPlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.side(vm.state.activeSide), lineWidth: 2)
            }
        }
        .overlay(alignment: .topLeading) {
            if enemyCardInPlay {
                Text("ENEMY PLAYER")
                    .font(Palette.title(9)).tracking(1.5).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 5)
                        .fill(Palette.side(vm.state.activeSide)))
                    .offset(x: 10, y: -16)
                    .accessibilityLabel("This card was played by the enemy")
            }
        }
        .padding(.top, enemyCardInPlay ? 16 : 0)
        .animation(.easeInOut(duration: 0.2), value: enemyCardInPlay)
    }

    /// True while the card in the In Play box belongs to the other side (the AI's turn).
    private var enemyCardInPlay: Bool {
        vm.state.activeCard != nil && vm.state.activeSide != vm.viewingSide
    }

    /// The card in play shown large, with the orders it gives this turn. Click anywhere to close.
    private func inPlayOverlay(_ c: CommandCard) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 30) {
                CardFace(card: c).scaleEffect(2.0)
                    .frame(width: CardFace.size.width * 2, height: CardFace.size.height * 2)
                if let eff = vm.state.orderPlan.card, eff.name != c.name {
                    CardFace(card: eff).scaleEffect(2.0)
                        .frame(width: CardFace.size.width * 2, height: CardFace.size.height * 2)
                }
            }
            Text(c.text).font(Palette.body(15)).foregroundStyle(Palette.text)
                .multilineTextAlignment(.center).frame(maxWidth: 560)
                .fixedSize(horizontal: false, vertical: true)
            if !vm.state.orderPlan.summary.isEmpty {
                Text("This turn: \(vm.state.orderPlan.summary)").font(Palette.title(13)).foregroundStyle(Palette.accent)
            }
            Text("Click anywhere to close").font(Palette.body(11)).foregroundStyle(Palette.dim)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.8))
        .contentShape(Rectangle())
        .onTapGesture { showInPlay = false }
    }

    /// The Command hand as a cascade.
    private var commandHand: some View {
        HandColumn(cards: vm.visibleHand, enabled: vm.canPlayCards, selectedID: vm.selectedCardID,
                   draggingID: dragCard?.id, insertionIndex: insertionSlot, coordinateSpace: Self.space,
                   hovered: $previewCard,
                   onSelect: { vm.bringToFront($0) }, onPlay: { vm.playCard($0) },
                   onDragChanged: { card, location in
                       dragCard = card
                       dragLocation = location
                       // Over the map, light up its sectors and units; back off the map, put them out.
                       if battlefieldFrame.contains(location) { vm.pickUpCard(card) } else { vm.putDownCard() }
                   },
                   onDragEnded: { card, location in
                       dragLocation = location
                       let slot = insertionSlot
                       let dropped = battlefieldFrame.contains(location) && vm.canPlayCards
                       dragCard = nil
                       if let slot {
                           vm.putDownCard()
                           vm.moveCard(card, toSlot: slot)       // reorder within the hand
                       } else if dropped {
                           vm.playCard(card)                     // play onto the map
                       } else {
                           vm.putDownCard()                      // dropped elsewhere: no change
                       }
                   })
        .onPreferenceChange(HandFrameKey.self) { handFrame = $0 }
    }

    /// Combat cards in hand: hover to read, click to play, aim or arm.
    private var combatSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if vm.combatHand.isEmpty {
                Text("None. Draw one at the end of your turn.")
                    .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(vm.combatHand) { c in
                let blocker = vm.combatCardBlocker(c)
                CombatCardRow(card: c, blocker: blocker, active: c.id == vm.targetingCardID || c.id == vm.armedCardID, compact: true)
                    .onHover { inside in
                        if inside { previewCombat = c } else if previewCombat?.id == c.id { previewCombat = nil }
                    }
                    .onTapGesture { vm.useCombatCard(c) }
                    .focusable()
                    .focused($focusedCombat, equals: c.id)
                    .onKeyPress(.return) { vm.useCombatCard(c); return .handled }
                    .help(blocker ?? "Click to play \(c.name)")
            }
            Text("Hand limit \(vm.state.rules.combatHandLimit)").font(Palette.body(10)).foregroundStyle(Palette.dim)
        }
        .onChange(of: focusedCombat) { _, id in
            // Keyboard focus shows the full card, as hovering does.
            previewCombat = id.flatMap { fid in vm.combatHand.first { $0.id == fid } }
        }
    }

    /// Reserve artillery: one card and one button. Targeting happens on the map.
    private var artillerySection: some View {
        let ready = vm.artilleryBlocker == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "scope").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.45)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("RESERVE ARTILLERY").font(Palette.title(12)).foregroundStyle(Palette.text)
                    Text("Strength \(vm.artilleryStrength) · 1 HQ per targeting die")
                        .font(Palette.body(11)).foregroundStyle(Palette.dim)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.20, green: 0.18, blue: 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accent.opacity(ready || vm.artilleryMode ? 0.8 : 0.25), lineWidth: 1))
            .opacity(ready || vm.artilleryMode ? 1 : 0.6)
            if vm.artilleryMode {
                Stepper(value: $vm.artilleryDice, in: 1...max(1, vm.maxArtilleryDice)) {
                    Text("\(vm.artilleryDice) dice · \(vm.artilleryCost) HQ").font(Palette.body(12)).foregroundStyle(Palette.text)
                }
            }
            Button { vm.toggleArtillery() } label: {
                Text(vm.artilleryMode ? "Cancel" : "Fire artillery (⌘A)").frame(maxWidth: .infinity)
            }
            .keyboardShortcut("a", modifiers: [.command])
            .disabled(!ready && !vm.artilleryMode)
            .help(vm.artilleryBlocker ?? "Click, then pick the target hex on the map.")
        }
    }

    /// Always-visible actions at the foot of the sidebar.
    private var actionBar: some View {
        VStack(spacing: 6) {
            HStack {
                Button { vm.deselect() } label: { Text("Deselect").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.escape, modifiers: [])
                Button { vm.undoMove() } label: { Text("Undo Move").frame(maxWidth: .infinity) }
                    .keyboardShortcut("z", modifiers: [.command])
                    .disabled(!vm.canUndoMove)
                    .help("Take back the last move, until dice are rolled or another order is given (⌘Z)")
                Button { vm.endTurn() } label: { Text("End Turn").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(!vm.isHumanTurn || vm.state.phase != .act || vm.state.pendingReaction != nil
                              || vm.state.pendingChoice != nil || vm.state.pendingReplacements != nil
                              || vm.state.activeSide != vm.viewingSide)
                    .help("End your turn: draw a combat card or take HQ (⌘↩)")
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.35))
    }

    private var unitSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                if let u = vm.selectedUnit {
                    let def = u.kind.def
                    HStack(spacing: 8) {
                        SideEmblem(side: u.side, height: 13)
                        Text(u.name).font(Palette.title(16)).foregroundStyle(Palette.side(u.side))
                    }
                    if let tank = u.tank {
                        // A tank's strength is the confirmed hits it can still take; tokens are the same fact minus the last hit.
                        statRow("Hits left", "\(u.strength) of \(u.fullStrength) (\(u.tankTokens) token\(u.tankTokens == 1 ? "" : "s"))")
                        statRow("Movement", tank.condition == .operational ? "\(def.moveAllowance) hexes, one at a time" : "None while \(tank.condition == .boggedDown ? "bogged down" : "ditched")")
                    } else {
                        statRow("Strength", "\(u.strength) / \(u.fullStrength)")
                        statRow("Movement", "\(def.moveAllowance) hexes")
                    }
                    statRow("Range", "\(u.reach) hexes")
                    statRow("Dice", (u.tank.map { [$0.model.spec.closeDice] + $0.model.spec.rangedDice } ?? def.diceByRange)
                                .map(String.init).joined(separator: " / "))
                    statRow("Orders", vm.state.ordered.contains(u.id) ? "Ordered" : "Eligible")
                    if let tank = u.tank { tankRows(u, tank) }
                    if let sp = u.specialist {
                        statRow("Personnel", sp.displayName)
                        Text(sp.summary + " A Deadly on the casualty check, rolled whenever this unit loses figures, removes the figure.")
                            .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    sectionTitle("Actions")
                    Text(vm.moves.isEmpty ? "No moves available" : "\(vm.moves.count) hexes reachable (green)")
                        .font(Palette.body(12)).foregroundStyle(Palette.dim)
                    if !vm.crossFireCandidates.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CROSS FIRE").font(Palette.title(11)).foregroundStyle(Palette.accent)
                            Text("Add machine guns to fire at one target with a single roll. Cover then counts once, not once per gun.")
                                .font(Palette.body(11)).foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(vm.crossFireCandidates, id: \.id) { g in
                                Toggle(isOn: Binding(get: { vm.crossFireGuns.contains(g.id) }, set: { _ in vm.toggleCrossFire(g.id) })) {
                                    Text("Machine gun #\(g.id) · \(g.strength) figures").font(Palette.body(12))
                                }
                                .toggleStyle(.checkbox)
                            }
                            Text("Shift-click a machine gun on the map does the same.")
                                .font(Palette.body(10)).foregroundStyle(Palette.dim)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Palette.accent.opacity(0.10)))
                        .help("Machine Gun Cross Fire: two or more ordered machine guns may fire at the same enemy unit. Each works out its own dice and they are rolled together.")
                    }
                    ForEach(vm.attacks, id: \.self) { p in attackCard(p) }
                    if GameEngine.canClearWire(u.id, in: vm.state) {
                        Button { vm.clearWire() } label: { Label("Clear the wire (instead of battling)", systemImage: "scissors").frame(maxWidth: .infinity) }
                    }
                    if !vm.fortifyChoices.isEmpty {
                        Menu {
                            ForEach(vm.fortifyChoices, id: \.hex) { choice in
                                Button(choice.label) { vm.fortify(choice.hex) }
                            }
                        } label: {
                            Label("Fortify a hex (\(GameEngine.fortifyCost) HQ, instead of moving and battling)", systemImage: "square.stack.3d.up.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .help("Engineers: place a fortified position on this hex or one next to it. The unit may not move or battle this turn.")
                    }
                    if vm.state.isRanged(u) {
                        Text("A Spotter has the range of this unit: mortars roll 1 more die at it and Deadly sides hit, until it moves or retreats.")
                            .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    if !GameEngine.wireTargets(for: u.id, in: vm.state).isEmpty {
                        Text("Red wire hexes can be shelled: a Burst blows the wire away.").font(Palette.body(11)).foregroundStyle(Palette.dim)
                    }
                    if GameEngine.canReturnRaider(in: vm.state), vm.state.trenchRaid?.unitID == u.id {
                        Button { vm.returnRaider() } label: { Label("Trench Raid: return to the start hex", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity) }
                    }
                    if vm.state.noBattle.contains(u.id) {
                        Text("May not battle this turn.").font(Palette.body(11)).foregroundStyle(Palette.dim)
                    }
                    if GameEngine.canExit(u.id, in: vm.state) {
                        Button { vm.exitBattlefield() } label: { Label("Break through — exit for a medal", systemImage: "arrow.up.forward.circle").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                    }
                } else {
                    Text("No unit selected").foregroundStyle(Palette.dim).font(Palette.body(13))
                }
                if let h = vm.hoveredHex {
                    sectionTitle("Terrain")
                    let r = vm.state.map.rules(at: h)
                    Text(vm.state.map.describe(h)).font(Palette.title(14)).foregroundStyle(Palette.text)
                    statRow("Movement", r.stopsMovement ? "Stops on entry" : "No limit")
                    statRow("Ignores (ranged)", "\(r.ignoreSoldiersRanged) soldier · " + (r.ignoreFlagsRanged >= 9 ? "every flag" : "\(r.ignoreFlagsRanged) flag"))
                    statRow("Ignores (close)", "\(r.ignoreSoldiersClose) soldier · " + (r.ignoreFlagsClose >= 9 ? "every flag" : "\(r.ignoreFlagsClose) flag"))
                    statRow("Blocks sight", r.blocksLOS ? "Yes" : (r.elevated ? "Hill: blocks sight past it" : "No"))
                    if vm.state.map.hasWire(h) { statRow("Wire", "Stops movement · −1 die to battle from it") }
                    ForEach(vm.state.objectives.filter { $0.hexes.contains(h) }, id: \.name) { o in
                        statRow("Objective", "\(o.name) · \(o.value) medal\(o.value == 1 ? "" : "s")")
                    }
                    statRow("Your sectors", vm.state.sectors(of: h, for: vm.viewingSide).map(\.rawValue.capitalized).joined(separator: " + "))
                    if let p = vm.attackPreview(on: h) {
                        sectionTitle("Attack preview")
                        attackCard(p)
                    }
                }
            }
    }

    /// Tanks Expansion: tokens, condition, and the Recover and Ditch controls.
    @ViewBuilder
    private func tankRows(_ u: BattleUnit, _ tank: TankState) -> some View {
        if tank.condition != .operational {
            // Stuck: said loudly, in the same colours as the plate on the map.
            HStack(spacing: 8) {
                Image(systemName: tank.condition == .boggedDown ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text(tank.condition == .boggedDown ? "BOGGED DOWN" : "DITCHED").font(Palette.title(13))
                    Text(tank.condition == .boggedDown ? "Cannot move. Order it to try to recover." : "Abandoned: it cannot move, battle or recover.")
                        .font(Palette.body(11))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(tank.condition == .boggedDown ? Color.black : Color.white)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(tank.condition == .boggedDown ? Color(red: 0.95, green: 0.68, blue: 0.16) : Color(red: 0.55, green: 0.10, blue: 0.08)))
        }
        statRow("Next confirmed hit", u.tankTokens == 0 ? "Destroys it" : "Removes a token")
        statRow("Worth", "\(tank.medalValue) medal\(tank.medalValue == 1 ? "" : "s")")
        if tank.condition == .operational {
            Text(tank.model.spec.bogEveryHex
                 ? "Moves one hex at a time, up to \(tank.model.spec.moveAllowance). A bog die is rolled for every hex, and another for rough ground; a Deadly bogs it."
                 : "Moves one hex at a time, up to \(tank.model.spec.moveAllowance). A bog die is rolled for each hex after the first and for rough ground; a Deadly bogs it.")
                .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
        }
        if GameEngine.canRecoverTank(u.id, in: vm.state) {
            // Under Direct From HQ the order itself costs an HQ token, which cannot also buy a die.
            let orderCost = vm.state.ordered.contains(u.id) ? 0 : vm.state.orderPlan.hqPerUnit
            let most = max(0, min(GameEngine.maxBoughtRecoveryDice, vm.state.hqCount(u.side) - orderCost))
            Stepper("Extra recovery dice: \(min(recoveryDice, most)) (1 HQ each)", value: $recoveryDice, in: 0...max(0, most))
                .font(Palette.body(12))
            Button { vm.recoverTank(hqDice: min(recoveryDice, most)) } label: {
                let rolled = tank.model.spec.recoveryDice + min(recoveryDice, most)
                Label("Recover: roll \(rolled) \(rolled == 1 ? "die" : "dice"), an HQ face frees it", systemImage: "wrench.and.screwdriver")
                    .frame(maxWidth: .infinity)
            }
            .disabled(tank.model.spec.recoveryDice + min(recoveryDice, most) == 0)
        }
        if tank.immobile == true {
            Text("Stuck fast for the whole battle: it cannot move or be recovered, but it is ordered every turn and may battle at 1 die fewer.")
                .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
        }
        if GameEngine.canDitchTank(u.id, in: vm.state) {
            Text("Recovery failed. The tank may battle at 1 die fewer, or be ditched (it then cannot move, battle or recover, and is worth 1 medal).")
                .font(Palette.body(11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            Button(role: .destructive) { vm.ditchTank() } label: { Label("Ditch the tank", systemImage: "xmark.octagon").frame(maxWidth: .infinity) }
        }
    }

    private func attackCard(_ p: AttackPreview) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(p.isClose ? "Close combat" : "Fire") on #\(p.targetID) · range \(p.range) · \(p.dice) dice")
                .font(Palette.title(12)).foregroundStyle(Palette.text)
            Text(String(format: "Expected hits %.1f · eliminate %.0f%% · retreat %.0f%% · target %ld figs",
                        p.expectedHits, p.eliminationChance * 100, p.retreatChance * 100, p.targetStrength))
            ForEach(p.notes, id: \.self) { Text("• " + $0) }
        }
        .font(Palette.body(11)).foregroundStyle(Palette.dim)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.12)))
    }

    /// A section header that folds its content away.
    private func collapsible<Content: View>(_ title: String, isOpen: Binding<Bool>,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { isOpen.wrappedValue.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                        .font(.system(size: 9, weight: .bold))
                    Text(title.uppercased()).font(Palette.title(10))
                    Spacer()
                }
                .foregroundStyle(Palette.dim)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isOpen.wrappedValue ? "Hide \(title.lowercased())" : "Show \(title.lowercased())")
            if isOpen.wrappedValue { content() }
        }
        .animation(.easeInOut(duration: 0.15), value: isOpen.wrappedValue)
    }

    // MARK: Overlays

    /// The full battle log, newest first (opened from the gear menu).
    private var battleLogSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("BATTLE LOG").font(Palette.title(16)).foregroundStyle(Palette.accent)
                Spacer()
                Button("Close") { showLog = false }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(vm.state.log.reversed().enumerated()), id: \.offset) { _, line in
                        Text(line).font(Palette.body(12)).foregroundStyle(Palette.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 520, height: 520)
        .background(Color(red: 0.08, green: 0.08, blue: 0.07))
    }

    /// Zoom buttons in the corner of the map (also + / − / 0 on the keyboard, or pinch).
    private var zoomControls: some View {
        VStack(spacing: 0) {
            Button { vm.scene.zoomStep(closer: true) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 30, height: 28) }
                .keyboardShortcut("=", modifiers: []).help("Zoom in (+)")
            Divider().frame(width: 22)
            Button { vm.scene.zoomStep(closer: false) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 30, height: 28) }
                .keyboardShortcut("-", modifiers: []).help("Zoom out (−)")
            Divider().frame(width: 22)
            Button { vm.scene.resetCamera() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 30, height: 28) }
                .keyboardShortcut("0", modifiers: []).help("Fit the whole battlefield (0)")
        }
        .buttonStyle(.plain)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(Palette.text)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accent.opacity(0.5), lineWidth: 1))
        .padding(14)
    }

    private func turnBannerView(_ side: Side) -> some View {
        VStack(spacing: 8) {
            SideEmblem(side: side, height: 46)
            Text(vm.mode == .vsAI ? (side == vm.humanSide ? "YOUR TURN" : "ENEMY TURN") : "\(vm.sideName(side).uppercased()) TURN")
                .font(Palette.title(40)).tracking(4).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
            Text("\(vm.sideName(side)) · Turn \(vm.state.turn)").font(Palette.body(15)).foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 60).padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background(Palette.side(side).opacity(0.88))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.6)).frame(height: 2) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.6)).frame(height: 2) }
        .shadow(color: .black.opacity(0.7), radius: 16)
        .frame(maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.opacity.combined(with: .scale(scale: 1.05)))
    }

    private var bombardmentTitle: some View {
        VStack(spacing: 6) {
            Text("PREPARATORY BOMBARDMENT").font(Palette.title(26)).tracking(3).foregroundStyle(Palette.accent)
            Text(vm.state.scenarioName).font(Palette.body(14)).foregroundStyle(Palette.text.opacity(0.85))
        }
        .shadow(color: .black, radius: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    /// Controls for watching a saved battle again.
    private var replayBar: some View {
        VStack(spacing: 6) {
            if let problem = vm.replayError {
                Text(problem).font(Palette.body(12)).foregroundStyle(Palette.text)
            }
            HStack(spacing: 14) {
                Text("REPLAY").font(Palette.title(14)).foregroundStyle(Palette.accent)
                Text("Move \(vm.replayIndex) of \(vm.replayTotal)").font(Palette.body(12)).foregroundStyle(Palette.text)
                    .monospacedDigit().frame(minWidth: 120, alignment: .leading)
                Button { vm.toggleReplay() } label: {
                    Label(vm.replayPlaying ? "Pause" : "Play", systemImage: vm.replayPlaying ? "pause.fill" : "play.fill")
                }
                .keyboardShortcut(.space, modifiers: [])
                .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                .disabled(vm.replayFinished)
                Button { vm.replayStep() } label: { Label("Step", systemImage: "forward.frame.fill") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(vm.replayPlaying || vm.replayFinished)
                Picker("", selection: $vm.animationSpeed) {
                    Text("Normal").tag(1.0); Text("Fast").tag(3.0); Text("No animation").tag(0.0)
                }
                .labelsHidden().frame(width: 140)
                Button("Leave") { onExit() }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accent.opacity(0.5), lineWidth: 1))
        .padding(.bottom, 18)
    }

    /// Shown to the owner of a unit that has just retreated and had two hexes to choose from.
    private var retreatPrompt: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RETREAT").font(Palette.title(14)).foregroundStyle(Palette.accent)
                Text("Your unit fell back. It could have taken the other hex behind it.")
                    .font(Palette.body(12)).foregroundStyle(Palette.text)
            }
            Button("Take the other hex") { vm.switchRetreat() }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            Button("Stay here") { vm.keepRetreat() }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.78)))
        .padding(.top, 58)
    }

    /// On the map, bottom left: large and brass, in the same style as the End Turn button.
    private var undoButton: some View {
        Button { vm.undoMove() } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward.circle.fill").font(.system(size: 18))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Take Back Move").font(Palette.title(15))
                    Text("⌘Z").font(Palette.body(10)).foregroundStyle(Palette.dim)
                }
            }
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.45, green: 0.38, blue: 0.2)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.accent, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.6), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .help("Take back the last move. Only until dice are rolled or another order is given.")
        .padding(.leading, 18).padding(.bottom, 18)
    }

    private func advancePrompt(_ pa: PendingAdvance) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("GAIN GROUND?").font(Palette.title(14)).foregroundStyle(Palette.accent)
                Text("Advance into the green hex.")
                    .font(Palette.body(12)).foregroundStyle(Palette.text)
            }
            Button("Advance") { vm.advance() }
                .keyboardShortcut("a", modifiers: [])
                .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            if let fury = vm.furyCard {
                Button("Advance + Battle Fury (\(fury.hqCost) HQ)") { vm.advanceWithFury() }
                    .keyboardShortcut("f", modifiers: [])
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.5, green: 0.12, blue: 0.1))
                    .help("Play Battle Fury: gain ground and close combat once more.")
            }
            Button("Hold") { vm.holdGround() }
                .keyboardShortcut("h", modifiers: [])
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.78)))
        .padding(.bottom, 52)
    }

    private func cardBannerView(_ text: String) -> some View {
        VStack {
            Text(text.uppercased()).font(Palette.title(18)).tracking(2).foregroundStyle(Palette.accent)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(Capsule().fill(Color(red: 0.25, green: 0.05, blue: 0.05).opacity(0.85)))
                .overlay(Capsule().strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1))
                .padding(.top, 18)
            Spacer()
        }
        .allowsHitTesting(false)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Pops up when no unit has a move or attack left.
    private var outOfOrdersButton: some View {
        Button { vm.endTurn() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("NO ORDERS LEFT").font(Palette.title(11)).foregroundStyle(Palette.dim)
                HStack(spacing: 8) {
                    Text("End Turn").font(Palette.title(18))
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 18))
                }
                .foregroundStyle(Palette.text)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.45, green: 0.38, blue: 0.2)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.accent, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.6), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: [])
        .help("Every unit has done what it can. End your turn (↩)")
        .padding(20)
    }

    /// A reaction window: one button per card that may be played now, or let it pass.
    private func reactionPrompt(_ r: PendingReaction) -> some View {
        let cards = vm.reactionCards(r)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SideEmblem(side: r.side, height: 12)
                Text(r.window.prompt).font(Palette.title(13)).foregroundStyle(Palette.accent)
            }
            ForEach(Array(cards.enumerated()), id: \.element.id) { pair in
                let i = pair.offset, c = pair.element
                HStack(spacing: 12) {
                    if c.cost.isEmpty {
                        Image(systemName: CommandEffect.strikeFirst.symbol).font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.accent).frame(width: 34)
                    } else {
                        HQBadge(label: c.cost, size: 34)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name.uppercased()).font(Palette.title(13)).foregroundStyle(Palette.text)
                        Text(c.text).font(Palette.body(11)).foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: 360, alignment: .leading)
                    Button("Play") { vm.react(c.id) }
                        .keyboardShortcut(i == 0 ? KeyEquivalent("y") : KeyEquivalent("u"), modifiers: [])
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.5, green: 0.12, blue: 0.1))
                }
            }
            HStack {
                Spacer()
                Button("Pass") { vm.declineReaction() }
                    .keyboardShortcut("n", modifiers: [])
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.86)))
        .padding(.bottom, 52)
    }

    /// Infantry Assault: choose the section. Artillery Bombard: fire twice or order one unit.
    private func playOptionsOverlay(_ c: CommandCard) -> some View {
        VStack(spacing: 14) {
            Text(c.name.uppercased()).font(Palette.title(20)).foregroundStyle(Palette.accent)
            if c.effect == .infantryAssault {
                Text("Choose the section whose infantry you order.").font(Palette.body(13)).foregroundStyle(Palette.text)
                HStack(spacing: 10) {
                    ForEach(Sector.allCases, id: \.self) { sec in
                        Button(sec.displayName) { vm.confirmPlay(CardPlayOptions(sector: sec)) }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                    }
                }
            } else {
                Text("Choose how to use the card.").font(Palette.body(13)).foregroundStyle(Palette.text)
                HStack(spacing: 10) {
                    Button("Artillery attacks twice") { vm.confirmPlay(CardPlayOptions(bombardMode: .artilleryTwice)) }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                        .help("Your reserve artillery attacks twice. You pay HQ for the larger attack only.")
                    Button("Order any 1 unit") { vm.confirmPlay(CardPlayOptions(bombardMode: .orderOneUnit)) }
                }
            }
            Button("Cancel") { vm.pendingPlayCard = nil; vm.deselect() }.keyboardShortcut(.escape, modifiers: [])
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.88)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.3))
    }

    /// Tactician (a section), Counter Intelligence (a discarded card) or Physician (HQ to spend).
    private func combatChoiceOverlay(_ c: CombatCard) -> some View {
        VStack(spacing: 14) {
            Text(c.name.uppercased()).font(Palette.title(20)).foregroundStyle(Palette.accent)
            switch c.effect {
            case .tactician:
                Text("Move your card's orders to another section.").font(Palette.body(13)).foregroundStyle(Palette.text)
                HStack(spacing: 10) {
                    ForEach(Sector.allCases, id: \.self) { sec in
                        Button(sec.displayName) { vm.confirmChoiceCard(CardChoice(sector: sec)) }
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                            .disabled(vm.state.orderPlan.card?.sectors == [sec])
                    }
                }
            case .counterIntelligence:
                Text("Take one card from the Combat discard pile. You may also play it this turn.")
                    .font(Palette.body(13)).foregroundStyle(Palette.text)
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(vm.state.combatDiscard) { d in
                            Button { vm.confirmChoiceCard(CardChoice(cardID: d.id)) } label: { CombatCardFace(card: d) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                }
                .frame(maxWidth: 820)
            case .physician:
                let missing = vm.physicianTarget?.missing ?? 1
                let most = max(1, min(missing, c.maxHQCost ?? 3, vm.state.hqCount(vm.state.activeSide)))
                Text("Unit #\(vm.physicianTarget?.id ?? 0): 1 HQ per figure returned, up to \(most).")
                    .font(Palette.body(13)).foregroundStyle(Palette.text)
                Stepper(value: $physicianAmount, in: 1...most) {
                    Text("Return \(min(physicianAmount, most)) figure\(physicianAmount == 1 ? "" : "s") · \(min(physicianAmount, most)) HQ")
                        .font(Palette.body(13)).foregroundStyle(Palette.text)
                }
                .frame(width: 280)
                Button("Treat the wounded") { vm.confirmChoiceCard(CardChoice(amount: min(physicianAmount, most))) }
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            default:
                EmptyView()
            }
            Button("Cancel") { vm.cancelChoiceCard() }.keyboardShortcut(.escape, modifiers: [])
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.9)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.3))
    }

    /// Espionage / Mata Hari Spy: choose the card given back. Short Supply: pick a hex on the map.
    @ViewBuilder
    private func choiceOverlay(_ pc: PendingChoice) -> some View {
        switch pc.kind {
        case .espionage, .mataHari:
            VStack(spacing: 14) {
                Text(pc.kind == .espionage ? "COMBAT CARD ESPIONAGE" : "MATA HARI SPY").font(Palette.title(20)).foregroundStyle(Palette.accent)
                Text("Choose the card your opponent keeps. The others are discarded.")
                    .font(Palette.body(13)).foregroundStyle(Palette.text)
                HStack(spacing: 18) {
                    ForEach(vm.choiceCombatCards) { c in
                        Button { vm.chooseCard(c.id) } label: { CombatCardFace(card: c) }.buttonStyle(.plain)
                            .help("Give \(c.name) back")
                    }
                    ForEach(vm.choiceCommandCards) { c in
                        Button { vm.chooseCard(c.id) } label: { CardFace(card: c) }.buttonStyle(.plain)
                            .help("Give \(c.name) back")
                    }
                }
            }
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.9)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.3))
        case .shortSupply:
            VStack {
                HStack(spacing: 10) {
                    SideEmblem(side: pc.side, height: 14)
                    Text("SHORT SUPPLY").font(Palette.title(14)).foregroundStyle(Palette.accent)
                    Text("Click a green baseline hex to move unit #\(pc.unitID ?? 0) to.").font(Palette.body(12)).foregroundStyle(Palette.text)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.8)))
                .padding(.top, 16)
                Spacer()
            }
        }
    }

    private func replacementsBanner(_ pool: ReplacementPool) -> some View {
        HStack(spacing: 12) {
            Text("REPLACEMENTS").font(Palette.title(14)).foregroundStyle(Palette.accent)
            Text("\(pool.infantry) for infantry · \(pool.any) for any unit. Click a highlighted unit.")
                .font(Palette.body(12)).foregroundStyle(Palette.text)
            Button("Done") { vm.finishReplacements() }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.8)))
        .padding(.top, 16)
    }

    /// End of turn: draw a combat card or take HQ, and optionally turn a card in for 1 HQ.
    private var endTurnChoice: some View {
        EndTurnChoiceView(vm: vm)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.45))
            .transition(.opacity)
    }

    private func bomberPrompt(_ b: BomberPlacement) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                SideEmblem(side: b.side, height: 14)
                if b.choices == [.bomber] {
                    Text("SET-UP: \(vm.sideName(b.side).uppercased()) PLACE \(b.count) BOMBER\(b.count == 1 ? "" : "S")").font(Palette.title(14)).foregroundStyle(Palette.accent)
                    Text("Click an infantry unit.").font(Palette.body(12)).foregroundStyle(Palette.text)
                } else {
                    Text("SET-UP: \(vm.sideName(b.side).uppercased()) ADD \(b.count) SPECIAL PERSONNEL").font(Palette.title(14)).foregroundStyle(Palette.accent)
                }
            }
            if b.choices != [.bomber] {
                // Choose the figure, then click the unit it joins. One figure to a unit.
                let current = vm.specialistToPlace(b)
                HStack(spacing: 6) {
                    ForEach(b.choices, id: \.self) { type in
                        let hosts = GameEngine.specialistHosts(for: type, in: vm.state).count
                        Button { vm.chosenSpecialist = type } label: {
                            Text(type.displayName).font(Palette.title(11))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .foregroundStyle(type == current ? Color.black : Palette.text)
                                .background(Capsule().fill(type == current ? Palette.accent : Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .disabled(hosts == 0 || !type.implemented)
                        .opacity(hosts == 0 || !type.implemented ? 0.4 : 1)
                        .help(type.implemented ? type.summary : "\(type.displayName): not in the game yet.")
                    }
                }
                Text("\(current.displayName): \(current.summary) Click one of your \(current.hosts.map { $0.def.name.lowercased() }.joined(separator: " or ")) units.")
                    .font(Palette.body(12)).foregroundStyle(Palette.text)
                    .multilineTextAlignment(.center).frame(maxWidth: 620)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.8)))
        .padding(.top, 16)
    }

    /// Recon: keep one of the two drawn command cards (or take the Time Pressure medal).
    private var reconOverlay: some View {
        VStack(spacing: 14) {
            Text("RECON — KEEP ONE CARD").font(Palette.title(20)).foregroundStyle(Palette.accent)
            HStack(spacing: 22) {
                ForEach(vm.reconChoice) { c in
                    Button { vm.keepCommandCard(c) } label: { CardFace(card: c) }
                        .buttonStyle(.plain)
                        .help("Keep \(c.name)")
                }
            }
            if vm.canTakeTimePressureMedal {
                Button("Take a Victory Medal instead (time pressure)") { vm.takeTimePressureMedal() }
                    .buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
                    .help("You keep only the first card drawn.")
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.88)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.35))
    }

    private func victoryBanner(_ w: Side) -> some View {
        VStack(spacing: 10) {
            SideEmblem(side: w, height: 40)
            Text("VICTORY").font(Palette.title(44)).foregroundStyle(Palette.accent)
            Text("The \(vm.sideName(w)) carry the field.").font(Palette.body(16)).foregroundStyle(Palette.text)
            Text("\(vm.state.medalCount(w)) medals to \(vm.state.medalCount(w.opponent)) in \(vm.state.turn) turn\(vm.state.turn == 1 ? "" : "s")")
                .font(Palette.body(13)).foregroundStyle(Palette.dim)
            HStack(spacing: 12) {
                Button("Battle Survey") { withAnimation(.easeInOut(duration: 0.3)) { surveying = true } }
                    .buttonStyle(.bordered)
                    .help("Put this panel away and look over the battlefield as it stands.")
                Button("Roll of Honour") { withAnimation(.easeIn(duration: 0.6)) { showRoll = true } }
                    .buttonStyle(.bordered)
                Button(leaveLabel, action: onExit).buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            }
            .padding(.top, 6)
        }
        .padding(30)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.75)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Where leaving a finished battle takes the player.
    private var leaveLabel: String { vm.campaign != nil && vm.mode != .replay ? "Campaign Map" : "Main Menu" }

    /// While surveying the field: a slim bar with the result and the same three ways on.
    private func surveyBar(_ w: Side) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                SideEmblem(side: w, height: 16)
                Text("\(vm.sideName(w).uppercased()) VICTORY").font(Palette.title(14)).tracking(1.5).foregroundStyle(Palette.accent)
                Button("Result") { withAnimation(.easeInOut(duration: 0.3)) { surveying = false } }.buttonStyle(.bordered)
                Button("Roll of Honour") { withAnimation(.easeIn(duration: 0.6)) { showRoll = true } }.buttonStyle(.bordered)
                Button(leaveLabel, action: onExit).buttonStyle(.borderedProminent).tint(Color(red: 0.45, green: 0.38, blue: 0.2))
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.8)))
            .overlay(Capsule().strokeBorder(Palette.accent.opacity(0.4), lineWidth: 1))
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var handoverCurtain: some View {
        ZStack {
            Color.black.opacity(0.92)
            VStack(spacing: 14) {
                SideEmblem(side: vm.state.activeSide, height: 70)
                Text("\(vm.sideName(vm.state.activeSide).uppercased()) TURN").font(Palette.title(52)).tracking(4)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 50).padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(Palette.side(vm.state.activeSide).opacity(0.9))
                Text("Pass the Mac to the \(vm.sideName(vm.state.activeSide)) player. Turn \(vm.state.turn).")
                    .font(Palette.body(17)).foregroundStyle(Palette.text)
                Button("I'm the \(vm.sideName(vm.state.activeSide)) player — show my cards (Space)") { vm.revealHand() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.space, modifiers: [])
            }
        }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s.uppercased()).font(Palette.title(10)).foregroundStyle(Palette.dim).padding(.top, 4)
    }

    private func statRow(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(Palette.dim); Spacer(); Text(v).foregroundStyle(Palette.text) }
            .font(Palette.body(12))
    }
}

/// The end-of-turn panel. Default (Return) is to draw while there is room, else take HQ.
struct EndTurnChoiceView: View {
    @ObservedObject var vm: GameViewModel
    @State private var turnIn: String? = nil

    private var side: Side { vm.state.activeSide }
    private var logistics: CombatCard? {
        vm.state.combatHand(side).first { $0.effect == .improvedLogistics && GameEngine.ownSlotOpen($0, in: vm.state) }
    }
    private var canTurnIn: Bool { !vm.state.combatPlayedOnOwnTurn && !vm.state.combatHand(side).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("END OF TURN").font(Palette.title(20)).foregroundStyle(Palette.accent)
            Text("Replenish: draw a Combat Card, or take HQ tokens to pay for the cards you hold. You have \(vm.state.hqCount(side)) HQ.")
                .font(Palette.body(12)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { vm.confirmEndTurn(EndTurnChoice(takeHQ: false, turnInCardID: turnIn)) } label: {
                    choiceLabel("Draw a card", vm.canDrawCombatCard ? "\(vm.state.combatHand(side).count)/\(vm.state.rules.combatHandLimit) in hand" : "Hand full")
                }
                .disabled(!vm.canDrawCombatCard)
                .keyboardShortcut(vm.canDrawCombatCard ? KeyEquivalent.return : KeyEquivalent("d"), modifiers: [])
                Button { vm.confirmEndTurn(EndTurnChoice(takeHQ: true, turnInCardID: turnIn)) } label: {
                    choiceLabel("Take 2 HQ", "Bank tokens for later")
                }
                .keyboardShortcut(vm.canDrawCombatCard ? KeyEquivalent("h") : KeyEquivalent.return, modifiers: [])
                if let l = logistics, turnIn != l.id {
                    Button { vm.confirmEndTurn(EndTurnChoice(takeHQ: true, logisticsCardID: l.id)) } label: {
                        choiceLabel("Take 4 HQ", "Play Improved Logistics")
                    }
                    .disabled(turnIn != nil)
                }
            }
            .buttonStyle(.plain)
            if canTurnIn {
                Text("ALSO TURN IN A CARD FOR +1 HQ (OPTIONAL)").font(Palette.title(10)).foregroundStyle(Palette.dim)
                HStack(spacing: 6) {
                    ForEach(vm.state.combatHand(side)) { c in
                        Button { turnIn = turnIn == c.id ? nil : c.id } label: {
                            Text(c.name).font(Palette.body(11))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(turnIn == c.id ? Palette.accent.opacity(0.45) : Color.white.opacity(0.08)))
                                .foregroundStyle(Palette.text)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Keep playing (Esc)") { vm.endTurnChoiceOpen = false }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.08, green: 0.08, blue: 0.07).opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.accent.opacity(0.5), lineWidth: 1))
        .shadow(color: .black.opacity(0.7), radius: 20, y: 8)
    }

    private func choiceLabel(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Palette.title(15)).foregroundStyle(Palette.text)
            Text(sub).font(Palette.body(10)).foregroundStyle(Palette.dim)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(red: 0.45, green: 0.38, blue: 0.2).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1))
    }
}

/// One place on a medal track. A medal that has just been won spins onto the track (interface polish).
private struct MedalSlot: View {
    let symbol: String
    let color: Color
    let won: Bool
    @State private var angle = 0.0
    @State private var scale = 1.0

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(color)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0))
            .scaleEffect(scale)
            .onAppear {
                // An empty slot being replaced by a won medal appears as a new view: flip it in.
                guard won, GraphicsOptions.interface, MedalSlot.armed else { return }
                angle = -360
                scale = 1.9
                withAnimation(.easeOut(duration: 0.75)) {
                    angle = 0
                    scale = 1
                }
            }
    }

    /// Medals already on the track when a battle opens should not all spin at once.
    static var armed: Bool { Date().timeIntervalSince(started) > 2 }
    static var started = Date()
}
