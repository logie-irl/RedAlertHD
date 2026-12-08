import SwiftUI
import SpriteKit
import FleetCore

/// Runs one fleet battle on screen: the person plays one faction, the computer the other. Every
/// change goes through `FleetEngine.apply`.
@MainActor
final class FleetViewModel: ObservableObject {
    @Published private(set) var state: FleetState
    @Published var selectedCard: String?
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

    var selected: FleetUnit? { selectedUnit.flatMap { state.unit($0) } }

    /// The retreat that has to be chosen, if the person owes one.
    var retreat: (unit: FleetUnit, paths: [[Hex]], canDisregard: Bool, canEngineer: Bool)? {
        guard humanToAct, case .redAlert(let e, let canDisregard, let canEngineer)? = state.pending,
              let d = state.unit(e.defender) else { return nil }
        return (d, FleetEngine.retirePaths(for: d, steps: e.redAlerts * 2, in: state), canDisregard, canEngineer)
    }

    var prompt: String {
        if let w = state.winner { return "\(w.displayName) wins." }
        guard humanToAct else { return "The enemy is deciding…" }
        if let p = state.pending {
            switch p {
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
        case .order: return "Click the gold-ringed units to order them, then confirm."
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

    func endTurn() {
        guard humanToAct, state.pending == nil, state.phase == .action || state.phase == .order else { return }
        send(.endTurn)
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
                    send(.attack(unit: mine.id, target: u.id))
                }
            } else if let mine = selected, !state.battleStarted {
                let boost = fullImpulse && state.starCount(human) >= 2
                if FleetEngine.reach(of: mine, fullImpulse: boost, in: state)[hex] != nil,
                   state.ordered.contains(mine.id), !state.moved.contains(mine.id), !state.fought.contains(mine.id) {
                    send(.move(unit: mine.id, to: hex, fullImpulse: boost))
                }
            }
        default:
            break
        }
    }

    // MARK: Drawing and the computer's turn

    private func highlights() -> FleetHighlights {
        var h = FleetHighlights()
        let s = state
        guard s.winner == nil else { return h }
        h.ordered = Set(s.ordered.compactMap { s.unit($0)?.position })
        guard s.toAct == human else { return h }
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
            if !s.battleStarted && s.ordered.contains(u.id) && !s.moved.contains(u.id) && !s.fought.contains(u.id) {
                let boost = fullImpulse && s.starCount(human) >= 2
                h.reach = Set(FleetEngine.reach(of: u, fullImpulse: boost, in: s).keys)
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
        case .turnEnded(let next):
            log.append("— Turn \(state.turn): \(short(next)) —")
        case .victory(let f):
            log.append("\(f.displayName) wins the battle.")
        default:
            break
        }
    }
}
