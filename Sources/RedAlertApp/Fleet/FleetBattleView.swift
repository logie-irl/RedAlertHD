import SwiftUI
import SpriteKit
import FleetCore

/// The battle screen for fleet battles: a sidebar and the star-field.
struct FleetBattleView: View {
    @ObservedObject var vm: FleetViewModel
    var onExit: () -> Void

    static let alert = Color(red: 0.92, green: 0.22, blue: 0.20)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 320)
                .background(Color(red: 0.04, green: 0.05, blue: 0.09))
            ZStack {
                SpriteView(scene: vm.scene, preferredFramesPerSecond: 30)
                if let w = vm.state.winner { victory(w) }
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    scores
                    promptPanel
                    decisionPanel
                    handPanel
                    combatPanel
                    unitPanel
                    dicePanel
                    logPanel
                }
                .padding(14)
            }
            footer
        }
        .padding(.top, 28)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(vm.state.scenarioName.uppercased()).font(Palette.title(18)).foregroundStyle(FleetBattleView.alert)
            Text("Turn \(vm.state.turn) · \(vm.state.active.displayName)").font(Palette.body(12)).foregroundStyle(Palette.dim)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func color(_ f: Faction) -> Color {
        f == .commonwealth ? Color(red: 0.88, green: 0.27, blue: 0.32) : Color(red: 0.27, green: 0.80, blue: 0.52)
    }

    private func scoreRow(_ f: Faction) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color(f)).frame(width: 10, height: 10)
            Text(f == vm.human ? "You" : "Enemy").font(Palette.title(12)).foregroundStyle(Palette.text)
                .frame(width: 52, alignment: .leading)
            Text("\(vm.state.score(f)) / \(vm.state.victoryPoints) pts").font(Palette.body(12)).foregroundStyle(Palette.text)
            Spacer()
            Text("\(vm.state.killCount(f)) kills").font(Palette.body(11)).foregroundStyle(Palette.dim)
            Text("★ \(vm.state.starCount(f))").font(Palette.title(12)).foregroundStyle(Color.yellow)
        }
    }

    private var scores: some View {
        VStack(alignment: .leading, spacing: 6) {
            scoreRow(vm.human)
            scoreRow(vm.human.opponent)
        }
        .padding(10)
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var promptPanel: some View {
        Text(vm.prompt)
            .font(Palette.body(13))
            .foregroundStyle(Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(FleetBattleView.alert.opacity(vm.humanToAct ? 0.18 : 0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func actionButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Palette.title(12))
                .foregroundStyle(enabled ? Color.white : Palette.dim)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(enabled ? FleetBattleView.alert.opacity(0.75) : Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    @ViewBuilder private var decisionPanel: some View {
        if vm.humanToAct, let p = vm.state.pending {
            VStack(spacing: 6) {
                switch p {
                case .redAlert:
                    if let r = vm.retreat {
                        if r.canDisregard { actionButton("Disregard (flagship nearby)") { vm.send(.disregard) } }
                        if r.canEngineer { actionButton("Engineering repair (2 ★)") { vm.send(.engineer) } }
                        if r.unit.shipClass != .fighter, FleetEngine.canPlay(.superiorEngineers, vm.human, in: vm.state),
                           let card = vm.combatHand.first(where: { $0.kind == .superiorEngineers }) {
                            actionButton("Superior Engineers card (2 ★): stay put") { vm.send(.playCombat(card: card.id, unit: nil)) }
                        }
                        if r.paths == [[]] { actionButton("No way back: take the losses") { vm.send(.retire(path: [])) } }
                    }
                case .battleBack:
                    if FleetEngine.canPlay(.battleBack, vm.human, in: vm.state), vm.state.starCount(vm.human) >= 1,
                       let card = vm.combatHand.first(where: { $0.kind == .battleBack }) {
                        actionButton("Battle back with the card (1 ★, +1 die)") { vm.send(.battleBackWith(card.id)) }
                    }
                    actionButton("Battle back (2 ★)", enabled: vm.state.starCount(vm.human) >= 2) { vm.send(.battleBack(true)) }
                    actionButton("Hold fire") { vm.send(.battleBack(false)) }
                case .pursuit:
                    actionButton("Pursue and fight again") { vm.send(.pursue(true)) }
                    actionButton("Stay") { vm.send(.pursue(false)) }
                case .keepCard(let cards):
                    ForEach(cards) { card in
                        actionButton("Keep \(card.kind.title)") { vm.send(.keep(card.id)) }
                    }
                }
            }
        }
    }

    private func cardRow(_ card: CommandCard) -> some View {
        let picked = vm.selectedCard == card.id
        return Button(action: { vm.selectCard(card.id) }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.kind.title).font(Palette.title(13)).foregroundStyle(picked ? Color.white : Palette.text)
                Text(card.kind.summary).font(Palette.body(11)).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(picked ? FleetBattleView.alert.opacity(0.45) : Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(picked ? FleetBattleView.alert : Color.white.opacity(0.12), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    private var handPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("COMMAND CARDS").font(Palette.title(11)).foregroundStyle(Palette.dim)
            if let played = vm.state.played, vm.state.active == vm.human {
                Text("In play: \(played.kind.title)").font(Palette.body(12)).foregroundStyle(Palette.accent)
            }
            ForEach(vm.hand) { card in cardRow(card) }
            if vm.humanToAct && vm.state.phase == .playCard && vm.state.pending == nil {
                actionButton("Play card", enabled: vm.selectedCard != nil) { vm.playSelectedCard() }
            }
            if vm.humanToAct && vm.state.phase == .order && vm.state.pending == nil {
                actionButton("Confirm orders (\(vm.chosen.count))") { vm.confirmOrders() }
            }
        }
    }

    private func combatRow(_ card: CombatCard) -> some View {
        let picked = vm.selectedCombat == card.id
        return Button(action: { vm.selectCombat(card.id) }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(card.kind.title).font(Palette.title(12)).foregroundStyle(picked ? Color.white : Palette.text)
                    Spacer()
                    Text("★ \(card.kind.starCost)").font(Palette.title(11)).foregroundStyle(Color.yellow)
                }
                Text(card.kind.summary).font(Palette.body(11)).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(picked ? Color.yellow.opacity(0.22) : Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(picked ? Color.yellow.opacity(0.8) : Color.white.opacity(0.12), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var combatPanel: some View {
        if !vm.combatHand.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("COMBAT CARDS").font(Palette.title(11)).foregroundStyle(Palette.dim)
                ForEach(vm.combatHand) { card in combatRow(card) }
                if vm.pickedCombat != nil {
                    Text(vm.combatHint).font(Palette.body(11)).foregroundStyle(Palette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                    if vm.canPlayPickedCombat {
                        actionButton("Play combat card") { vm.playPickedCombat() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var unitPanel: some View {
        if let u = vm.selected {
            VStack(alignment: .leading, spacing: 5) {
                Text(u.name.uppercased()).font(Palette.title(12)).foregroundStyle(Palette.text)
                Text("\(u.shipClass.rawValue.capitalized) class · \(u.ships) of \(u.startingShips) ships · moves \(u.type.movement)")
                    .font(Palette.body(11)).foregroundStyle(Palette.dim)
                Text("Dice by range: " + u.type.diceByRange.map { String($0) }.joined(separator: "-")
                     + (u.type == .flagship ? "  (+\(u.capFighters) at close quarters)" : ""))
                    .font(Palette.body(11)).foregroundStyle(Palette.dim)
                if vm.humanToAct && FleetEngine.canMove(u, in: vm.state) && FleetEngine.fullImpulseUseful(u, in: vm.state) {
                    actionButton(vm.fullImpulse ? "Full impulse: ON (2 ★, +1 hex)" : "Full impulse: off",
                                 enabled: vm.state.starCount(vm.human) >= 2) { vm.toggleFullImpulse() }
                }
                if u.redAlertMarker && vm.humanToAct && vm.state.moved.isEmpty && !vm.state.battleStarted {
                    actionButton("Clear red alert (\(vm.state.ordered.contains(u.id) ? 1 : 2) ★)") { vm.clearMarker() }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.panel)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func die(_ face: DieFace) -> some View {
        let look: (String, Color) = {
            switch face {
            case .blast: return ("✸", Color.orange)
            case .fighter: return ("●", Color(red: 0.3, green: 0.8, blue: 0.4))
            case .capital: return ("■", Color(red: 0.65, green: 0.45, blue: 0.85))
            case .strike: return ("▼", Color(red: 0.3, green: 0.7, blue: 1.0))
            case .star: return ("★", Color.yellow)
            case .redAlert: return ("!", FleetBattleView.alert)
            }
        }()
        return Text(look.0)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(look.1)
            .frame(width: 30, height: 30)
            .background(Color.black)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.35), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    @ViewBuilder private var dicePanel: some View {
        if let r = vm.lastAttack {
            VStack(alignment: .leading, spacing: 6) {
                Text("LAST COMBAT").font(Palette.title(11)).foregroundStyle(Palette.dim)
                Text(vm.lastAttackTitle).font(Palette.body(11)).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    ForEach(Array(r.dice.enumerated()), id: \.offset) { item in die(item.element) }
                }
                Text(result(r)).font(Palette.body(11)).foregroundStyle(Palette.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func result(_ r: AttackReport) -> String {
        var parts = ["\(r.hits) hit\(r.hits == 1 ? "" : "s")"]
        if r.blastsIgnored > 0 { parts.append("\(r.blastsIgnored) blast\(r.blastsIgnored == 1 ? "" : "s") stopped by shields") }
        if r.stars > 0 { parts.append("\(r.stars) star\(r.stars == 1 ? "" : "s") gained") }
        if r.redAlerts > 0 { parts.append("\(r.redAlerts) red alert\(r.redAlerts == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    private var logPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("BATTLE LOG").font(Palette.title(11)).foregroundStyle(Palette.dim)
            ForEach(Array(vm.log.suffix(14).enumerated()), id: \.offset) { item in
                Text(item.element).font(Palette.body(11)).foregroundStyle(Palette.text.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        let ready = vm.humanToAct && vm.state.pending == nil
            && (vm.state.phase == .action || vm.state.phase == .order)
        return VStack(spacing: 6) {
            Text("END TURN").font(Palette.title(10)).foregroundStyle(Palette.dim)
            HStack(spacing: 6) {
                actionButton("Take 2 ★", enabled: ready) { vm.endTurn(drawCombat: false) }
                    .keyboardShortcut("e", modifiers: [])
                actionButton("1 ★ + combat card", enabled: ready) { vm.endTurn(drawCombat: true) }
            }
            Button(action: onExit) {
                Text("MAIN MENU").font(Palette.title(11)).foregroundStyle(Palette.dim)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
    }

    private func victory(_ w: Faction) -> some View {
        VStack(spacing: 14) {
            Text(w == vm.human ? "VICTORY" : "DEFEAT").font(Palette.title(44))
                .foregroundStyle(w == vm.human ? Color(red: 0.27, green: 0.80, blue: 0.52) : FleetBattleView.alert)
            Text("\(w.displayName) wins, \(vm.state.score(w)) points to \(vm.state.score(w.opponent)).")
                .font(Palette.body(15)).foregroundStyle(Palette.text)
            Button(action: onExit) {
                Text("MAIN MENU").font(Palette.title(14)).foregroundStyle(Color.white)
                    .padding(.horizontal, 22).padding(.vertical, 9)
                    .background(FleetBattleView.alert.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
        .padding(34)
        .background(Color.black.opacity(0.82))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
