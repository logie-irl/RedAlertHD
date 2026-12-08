import SwiftUI
import SpriteKit
import FleetCore

/// Runs one fleet battle on screen: the person plays one faction, the computer the other. Every
/// change goes through `FleetEngine.apply`.
@MainActor
final class FleetViewModel: ObservableObject {
    @Published private(set) var state: FleetState
    @Published var selectedCard: String?
    @Published var selectedCombat: String?
    /// Fighter Evade or Warp Escape, waiting for a click on where to go.
    @Published var aiming: CombatCard?
    @Published var chosen: [Int] = []
    @Published var selectedUnit: Int?
    @Published var fullImpulse = false
    @Published var log: [String] = []
    @Published var lastAttack: AttackReport?
    @Published var lastAttackTitle = ""

    let scene: FleetScene
    let human: Faction = .confederation
    private var thinking = false

    init(scenario: FleetScenario, seed: UInt64) {
        state = FleetEngine.newGame(scenario: scenario, seed: seed)
        scene = FleetScene(size: CGSize(width: 1100, height: 800))
        scene.onTap = { [weak self] hex in self?.tap(hex) }
        scene.bottomInset = 186
        log = ["\(scenario.name). \(scenario.briefing)"]
        refresh()
    }

    /// The practice battle against the computer, with a fresh shuffle each time.
    static func practice() -> FleetViewModel {
        FleetViewModel(scenario: .demonstration, seed: UInt64.random(in: 1...UInt64(UInt32.max)))
    }

    // MARK: Where things stand

    var humanToAct: Bool { state.winner == nil && state.toAct == human }

    var hand: [CommandCard] { state.hand(human) }

    var combatHand: [CombatCard] { state.combatHand(human) }

    var pickedCombat: CombatCard? { combatHand.first { $0.id == selectedCombat } }

    /// Whether the picked combat card can be played with the button right now. Cards that add
    /// dice are played by clicking the target instead.
    var canPlayPickedCombat: Bool {
        guard humanToAct, state.pending == nil, let card = pickedCombat,
              FleetEngine.canPlay(card.kind, human, in: state) else { return false }
        switch card.kind.timing {
        case .withCommand: return state.phase == .order
        case .onUnit:
            guard state.phase == .action, let u = selected else { return false }
            return state.ordered.contains(u.id) && !state.moved.contains(u.id) && !state.fought.contains(u.id)
        default: return false
        }
    }

    /// What to do with the picked combat card.
    var combatHint: String {
        guard let card = pickedCombat else { return "" }
        if !FleetEngine.canPlay(card.kind, human, in: state) {
            return state.combatPlayed.contains(human.rawValue) ? "One combat card a turn." : "Not enough stars."
        }
        switch card.kind.timing {
        case .withCommand: return "Play it after your command card, before confirming orders. Or drag it onto the star-field."
        case .onUnit: return "Drag it onto an ordered unit that has not moved, or select the unit and play it."
        case .onAttack: return "Select your unit, then drag this card onto the target (or keep it picked and click the target)."
        case .onDeclared: return "Offered when the enemy declares a combat against one of your units."
        case .afterRoll: return "Offered straight after the dice are rolled."
        case .onCommand: return "Offered when the enemy plays a command card."
        case .afterCloseQuarters: return "Offered when one of your units wins a close-quarters combat."
        case .onBattleBack: return "Offered when one of your units can battle back."
        case .onRedAlert: return "Offered when one of your units faces a red alert."
        }
    }

    var selected: FleetUnit? { selectedUnit.flatMap { state.unit($0) } }

    /// The retreat that has to be chosen, if the person owes one.
    var retreat: (unit: FleetUnit, paths: [[Hex]], canDisregard: Bool, canEngineer: Bool)? {
        guard humanToAct, case .redAlert(let e, let canDisregard, let canEngineer)? = state.pending,
              let d = state.unit(e.defender) else { return nil }
        return (d, FleetEngine.retirePaths(for: d, steps: e.redAlerts * 2, in: state), canDisregard, canEngineer)
    }

    /// The attack on one of the person's units that is waiting for their answer.
    var declared: Engagement? {
        guard humanToAct, case .declared(let e)? = state.pending else { return nil }
        return e
    }

    /// Where the card being aimed could put the unit.
    private var aimHexes: [Hex] {
        guard let card = aiming, let e = declared, let d = state.unit(e.defender) else { return [] }
        if card.kind == .warpEscape { return FleetEngine.escapeHexes(for: d, in: state) }
        return FleetEngine.evadePaths(for: d, in: state).compactMap { $0.last }
    }

    /// Plays a reaction card; the two that move the unit first ask where to.
    func answer(_ card: CombatCard) {
        if card.kind == .fighterEvade || card.kind == .warpEscape {
            aiming = card
            refresh()
        } else {
            send(.react(card.id))
        }
    }

    /// A card dragged from the hand and let go over the star-field.
    func drop(_ payload: String) -> Bool {
        guard humanToAct, state.pending == nil else { return false }
        let hex = scene.hexUnderMouse()
        if payload.hasPrefix("command:") {
            guard state.phase == .playCard else { return false }
            send(.playCard(String(payload.dropFirst("command:".count))))
            return true
        }
        guard payload.hasPrefix("combat:") else { return false }
        let id = String(payload.dropFirst("combat:".count))
        guard let card = combatHand.first(where: { $0.id == id }) else { return false }
        let over = hex.flatMap { state.unit(at: $0) }
        switch card.kind.timing {
        case .withCommand:
            guard state.phase == .order else { break }
            send(.playCombat(card: id, unit: nil))
            return true
        case .onUnit:
            guard let u = over, u.faction == human else { break }
            send(.playCombat(card: id, unit: u.id))
            return true
        case .onAttack:
            guard let d = over, d.faction != human, let mine = selected,
                  FleetEngine.targets(of: mine, in: state).contains(d.id) else { break }
            send(.attackWith(unit: mine.id, target: d.id, card: id))
            return true
        default:
            break
        }
        // Not playable there: leave it picked so its hint shows.
        selectedCombat = id
        return false
    }

    var prompt: String {
        if let w = state.winner { return "\(w.displayName) wins." }
        guard humanToAct else { return "The enemy is deciding…" }
        if aiming != nil { return "Click one of the orange hexes for your unit to go to." }
        if let p = state.pending {
            switch p {
            case .declared:
                return "The enemy is about to attack the ringed unit. Answer with a card, or let the attack come."
            case .rolled(_, _, let attackerAsks):
                return attackerAsks ? "Your dice are down. Add a card?" : "The enemy's dice are down. Answer with a card?"
            case .jam:
                return "The enemy has played a command card. Jam it?"
            case .pickCombat(_, let espionage):
                return espionage ? "Espionage: choose the card to hand back. The others are discarded." : "Counter Intelligence: choose a card from the discard pile."
            case .redAlert(let e, _, _):
                return "Red alert! Your unit must retire \(e.redAlerts * 2) hexes. Click one of the orange hexes."
            case .battleBack:
                return "Your unit was attacked and held its ground. Battle back for 2 stars?"
            case .pursuit:
                return "Your destroyers cleared the hex. Pursue for 2 stars and fight again?"
            case .keepCard:
                return "Scout: keep one of the two cards drawn."
            }
        }
        switch state.phase {
        case .playCard: return "Choose a command card and play it."
        case .order:
            var text = "Click the gold-ringed units to order them, then confirm."
            if state.kindInPlay == .imInCommand {
                let a = state.allowance
                text += " Rolled: capital \(a["capital"] ?? 0), strike \(a["strike"] ?? 0), fighter \(a["fighter"] ?? 0), any \(a["any"] ?? 0)."
            }
            return text
        case .action:
            return state.battleStarted
                ? "Combat has begun: no more moves. Select an ordered unit, then click a red target."
                : "Select an ordered unit. Blue hexes are moves, red hexes are targets. All moves come before any combat."
        case .gameOver: return ""
        }
    }

    // MARK: Commands from the screen

    func send(_ c: FleetCommand) {
        let before = state
        do {
            let events = try FleetEngine.apply(c, to: &state)
            for e in events { note(e, before: before) }
        } catch {
            log.append("Not allowed: \(error)")
        }
        if state.phase != .order { chosen = [] }
        if state.phase != .playCard { selectedCard = nil }
        if declared == nil { aiming = nil }
        if let id = selectedCombat, !combatHand.contains(where: { $0.id == id }) { selectedCombat = nil }
        if let id = selectedUnit, state.unit(id) == nil || state.active != human || state.phase != .action {
            selectedUnit = nil
        }
        if log.count > 60 { log.removeFirst(log.count - 60) }
        refresh()
    }

    func playSelectedCard() {
        guard humanToAct, state.phase == .playCard, let id = selectedCard else { return }
        send(.playCard(id))
    }

    func confirmOrders() {
        guard humanToAct, state.phase == .order else { return }
        send(.order(chosen))
    }

    /// Ends the turn taking two stars, or one star and a combat card.
    func endTurn(drawCombat: Bool) {
        guard canEndTurn else { return }
        send(.endTurnWith(drawCombat: drawCombat, discard: nil))
    }

    /// The turn can be ended once a card has been played, or at once if the hand holds
    /// nothing that can be played as the turn's card.
    var canEndTurn: Bool {
        guard humanToAct, state.pending == nil else { return false }
        if state.phase == .action || state.phase == .order { return true }
        return state.phase == .playCard && hand.allSatisfy { $0.kind.isReaction }
    }

    func selectCombat(_ id: String) {
        selectedCombat = selectedCombat == id ? nil : id
    }

    func playPickedCombat() {
        guard canPlayPickedCombat, let card = pickedCombat else { return }
        send(.playCombat(card: card.id, unit: card.kind.timing == .onUnit ? selectedUnit : nil))
    }

    func clearMarker() {
        guard humanToAct, let id = selectedUnit else { return }
        send(.clearMarker(id))
    }

    func toggleFullImpulse() {
        fullImpulse.toggle()
        refresh()
    }

    func selectCard(_ id: String) {
        guard humanToAct, state.phase == .playCard else { return }
        selectedCard = selectedCard == id ? nil : id
    }

    private func tap(_ hex: Hex) {
        guard humanToAct else { return }
        if let card = aiming, let e = declared, let d = state.unit(e.defender) {
            if card.kind == .warpEscape {
                if FleetEngine.escapeHexes(for: d, in: state).contains(hex) { send(.escape(card: card.id, to: hex)) }
            } else if let path = FleetEngine.evadePaths(for: d, in: state).first(where: { $0.last == hex }) {
                send(.evade(card: card.id, path: path))
            }
            return
        }
        if let r = retreat {
            if let path = r.paths.first(where: { $0.last == hex }) { send(.retire(path: path)) }
            return
        }
        guard state.pending == nil else { return }
        switch state.phase {
        case .order:
            guard let u = state.unit(at: hex), u.faction == human else { return }
            if let i = chosen.firstIndex(of: u.id) {
                chosen.remove(at: i)
            } else if FleetEngine.canOrder(chosen + [u.id], in: state) {
                chosen.append(u.id)
            }
            refresh()
        case .action:
            if let u = state.unit(at: hex) {
                if u.faction == human {
                    let usable = state.ordered.contains(u.id) || state.bonus == u.id
                    selectedUnit = usable && selectedUnit != u.id ? u.id : nil
                    refresh()
                } else if let mine = selected, FleetEngine.targets(of: mine, in: state).contains(u.id) {
                    // A picked card that adds dice to this attack goes with it.
                    let close = mine.position.distance(to: u.position) == 1
                    if let card = pickedCombat, card.kind.timing == .onAttack,
                       FleetEngine.canPlay(card.kind, human, in: state),
                       card.kind.attackBonus(attacker: mine, target: u, closeQuarters: close) != nil {
                        send(.attackWith(unit: mine.id, target: u.id, card: card.id))
                    } else {
                        send(.attack(unit: mine.id, target: u.id))
                    }
                }
            } else if let mine = selected, FleetEngine.canMove(mine, in: state) {
                let boost = wantsFullImpulse(mine)
                if FleetEngine.reach(of: mine, fullImpulse: boost, in: state)[hex] != nil {
                    send(.move(unit: mine.id, to: hex, fullImpulse: boost))
                }
            }
        default:
            break
        }
    }

    /// Full impulse is on, affordable, and would add a hex for this unit.
    private func wantsFullImpulse(_ u: FleetUnit) -> Bool {
        fullImpulse && state.starCount(human) >= 2 && FleetEngine.fullImpulseUseful(u, in: state)
    }

    // MARK: Drawing and the computer's turn

    private func highlights() -> FleetHighlights {
        var h = FleetHighlights()
        let s = state
        guard s.winner == nil else { return h }
        h.ordered = Set(s.ordered.compactMap { s.unit($0)?.position })
        guard s.toAct == human else { return h }
        if let e = declared, let d = s.unit(e.defender) {
            h.selected = d.position
            if let a = s.unit(e.attacker) { h.targets = [a.position] }
            h.retreat = Set(aimHexes)
            return h
        }
        if let r = retreat {
            h.selected = r.unit.position
            for path in r.paths {
                if let last = path.last { h.retreat.insert(last) }
            }
            return h
        }
        guard s.pending == nil else { return h }
        if s.phase == .order {
            h.chosen = Set(chosen.compactMap { s.unit($0)?.position })
            for u in s.units(of: human) where !chosen.contains(u.id) && FleetEngine.canOrder(chosen + [u.id], in: s) {
                h.orderable.insert(u.position)
            }
        } else if s.phase == .action, let u = selected {
            h.selected = u.position
            if FleetEngine.canMove(u, in: s) {
                h.reach = Set(FleetEngine.reach(of: u, fullImpulse: wantsFullImpulse(u), in: s).keys)
            }
            h.targets = Set(FleetEngine.targets(of: u, in: s).compactMap { s.unit($0)?.position })
        }
        return h
    }

    func refresh() {
        scene.sync(state, highlights: highlights())
        scheduleComputer()
    }

    private func scheduleComputer() {
        guard state.winner == nil, state.toAct != human, !thinking else { return }
        thinking = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            self.thinking = false
            guard self.state.winner == nil, self.state.toAct != self.human else { return }
            if let c = FleetAI.nextCommand(in: self.state) { self.send(c) }
        }
    }

    // MARK: The battle log

    private func label(_ id: Int, _ before: FleetState) -> String {
        guard let u = state.unit(id) ?? before.unit(id) else { return "A unit" }
        return label(u)
    }

    private func label(_ u: FleetUnit) -> String {
        (u.faction == .commonwealth ? "Commonwealth " : "Confederation ") + u.name.lowercased()
    }

    private func short(_ f: Faction) -> String { f == .commonwealth ? "Commonwealth" : "Confederation" }

    private func note(_ e: FleetEvent, before: FleetState) {
        switch e {
        case .cardPlayed(let f, let card):
            log.append("\(short(f)) plays \(card.kind.title).")
        case .markerCleared(let id):
            log.append("\(label(id, before)): red alert cleared.")
        case .markerPlaced(let id):
            log.append("\(label(id, before)) is under red alert.")
        case .hazardRoll(let id, _, let hits):
            if hits > 0 { log.append("\(label(id, before)) takes \(hits) hit\(hits == 1 ? "" : "s") on the way.") }
        case .attack(let r):
            lastAttack = r
            let how = r.kind == .battleBack ? "battles back at" : (r.range == 1 ? "attacks" : "fires on")
            lastAttackTitle = "\(label(r.attacker, before)) \(how) \(label(r.target, before).lowercased())"
            var line = lastAttackTitle + ": \(r.hits) hit\(r.hits == 1 ? "" : "s")"
            if r.redAlerts > 0 { line += ", \(r.redAlerts) red alert\(r.redAlerts == 1 ? "" : "s")" }
            log.append(line + ".")
            if let a = before.unit(r.attacker), let d = before.unit(r.target) {
                scene.beam(from: a.position, to: d.position, faction: a.faction)
            }
        case .confirmRoll(_, _, let destroyed):
            log.append(destroyed ? "The hit on the flagship is confirmed." : "The flagship shrugs off the hit.")
        case .unitDestroyed(let u, let victor):
            log.append("\(label(u)) destroyed: \(u.victoryPoints) point\(u.victoryPoints == 1 ? "" : "s") to the \(short(victor)).")
            scene.burst(at: u.position)
        case .commandCardLost(let f):
            log.append("\(short(f)) loses a command card with its flagship.")
        case .redAlertIgnored(let id, let engineered):
            log.append(engineered ? "Engineering repairs the alert on \(label(id, before).lowercased())."
                                  : "\(label(id, before)) disregards the red alert.")
        case .retired(let id, _, let path, let blocked):
            var line = "\(label(id, before)) retires \(path.count) hex\(path.count == 1 ? "" : "es")"
            if blocked > 0 { line += ", \(blocked) blocked" }
            log.append(line + ".")
        case .pursued(let id, _):
            log.append("\(label(id, before)) pursues.")
        case .commandRoll(let f, let faces):
            log.append("\(short(f)) rolls " + faces.map { $0.rawValue }.joined(separator: ", ") + ".")
        case .combatPlayed(let f, let card):
            log.append("\(short(f)) plays the combat card \(card.kind.title).")
        case .ceasefire(_, let held):
            log.append(held ? "Hold Your Fire: the combat is called off." : "Hold Your Fire fails; the attack goes in.")
        case .jamRoll(_, let jammed):
            log.append(jammed ? "Transmission jammed: one unit only." : "The orders get through the jamming.")
        case .cloakChanged(let id, let cloaked):
            log.append("\(label(id, before)) \(cloaked ? "cloaks" : "drops its cloak").")
        case .turnEnded(let next):
            log.append("— Turn \(state.turn): \(short(next)) —")
        case .victory(let f):
            log.append("\(f.displayName) wins the battle.")
        default:
            break
        }
    }
}
