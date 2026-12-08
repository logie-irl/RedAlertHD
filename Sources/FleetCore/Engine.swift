import Foundation

/// The rules. Every change to a game goes through `apply`, which either succeeds and returns
/// what happened, or throws and leaves the state untouched.
public enum FleetEngine {

    // MARK: Set-up

    public static func newGame(scenario sc: FleetScenario, seed: UInt64) -> FleetState {
        var features: [Hex: Feature] = [:]
        for f in sc.features { features[Hex(f.col, f.row)] = f.kind }
        let board = Board(features: features)
        var units: [FleetUnit] = []
        var nextID = 1
        for p in sc.units {
            let h = Hex(p.col, p.row)
            guard board.contains(h), board.feature(at: h) != .debris,
                  !units.contains(where: { $0.position == h }) else { continue }
            units.append(FleetUnit(id: nextID, faction: p.faction, type: p.type, heavy: p.heavy ?? false, at: h))
            nextID += 1
        }
        var rng = FleetRNG(seed: seed)
        var deck = CommandDeck.standard()
        rng.shuffle(&deck)
        var s = FleetState(scenarioName: sc.name, board: board, units: units, active: sc.firstPlayer, rng: rng,
                           seed: seed, deck: deck, victoryPoints: sc.victoryPoints, unitLimit: sc.unitLimit)
        var ignored: [FleetEvent] = []
        s.combatDeck = CombatDeck.standard()
        s.rng.shuffle(&s.combatDeck)
        for f in Faction.allCases {
            let a = sc.assets(for: f)
            for _ in 0..<max(0, a.commandCards) {
                if let c = draw(&s) { s.hands[f.rawValue, default: []].append(c) }
            }
            for _ in 0..<max(0, a.combatCards) {
                if let c = drawCombat(&s) { s.combatHands[f.rawValue, default: []].append(c) }
            }
            gain(&s, f, a.stars, &ignored)
        }
        startTurn(&s, &ignored)
        return s
    }

    // MARK: Commands

    @discardableResult
    public static func apply(_ c: FleetCommand, to s: inout FleetState) throws -> [FleetEvent] {
        guard s.winner == nil else { throw FleetError.gameOver }
        var t = s
        var ev: [FleetEvent] = []
        try run(c, &t, &ev)
        t.history.append(c)
        s = t
        return ev
    }

    private static func run(_ c: FleetCommand, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        if let p = s.pending {
            try respond(c, to: p, &s, &ev)
            return
        }
        let me = s.active
        switch c {
        case .playCard(let id):
            guard s.phase == .playCard else { throw FleetError.wrongPhase }
            var hand = s.hand(s.active)
            guard let i = hand.firstIndex(where: { $0.id == id }) else { throw FleetError.noSuchCard }
            guard !hand[i].kind.isReaction else { throw FleetError.cannotPlayCard }
            s.orderCount = hand.count
            let card = hand.remove(at: i)
            s.hands[s.active.rawValue] = hand
            s.played = card
            // Counter-Attack acts as the opponent's last card, with the wings swapped.
            s.effective = nil
            s.mirrored = false
            if card.kind == .counterAttack, let copied = s.lastCommand[me.opponent.rawValue] {
                s.effective = copied
                s.mirrored = true
            }
            let kind = s.kindInPlay ?? card.kind
            s.lastCommand[me.rawValue] = kind
            s.phase = .order
            ev.append(.cardPlayed(me, card))
            if kind == .scout { gain(&s, me, 2, &ev) }
            if kind == .imInCommand {
                // One die per command card held: class symbols order units, blasts order any
                // unit, stars pay two stars each.
                var faces: [DieFace] = []
                for _ in 0..<s.orderCount { faces.append(DieFace.face(s.rng.rollDie())) }
                var allow: [String: Int] = [:]
                for face in faces {
                    switch face {
                    case .capital, .strike, .fighter: allow[face.rawValue, default: 0] += 1
                    case .blast: allow["any", default: 0] += 1
                    default: break
                    }
                }
                s.allowance = allow
                ev.append(.commandRoll(me, faces))
                gain(&s, me, 2 * faces.filter { $0 == .star }.count, &ev)
            }
            // The other side may jam the card.
            if canPlay(.transmissionJam, me.opponent, in: s) { s.pending = .jam }

        case .order(let ids):
            guard s.phase == .order else { throw FleetError.wrongPhase }
            guard let extras = orderPlan(ids, in: s) else { throw FleetError.cannotOrder }
            if s.kindInPlay == .directFromStarBase {
                let cost = ids.count - extras.count
                if cost > 0 { try spend(&s, me, cost, &ev) }
                s.noStarGain = true
            }
            s.ordered = ids
            s.extraOrdered = extras
            if s.extraOrderTypes.contains(.flagship) {
                s.flagshipBoost = ids.first { s.unit($0)?.type == .flagship }
            }
            s.phase = .action
            ev.append(.unitsOrdered(ids))

        case .clearMarker(let id):
            guard s.phase == .action, s.moved.isEmpty, !s.battleStarted else { throw FleetError.wrongPhase }
            guard let i = s.index(of: id), s.units[i].faction == s.active, s.units[i].redAlertMarker else {
                throw FleetError.noSuchUnit
            }
            let cost = s.ordered.contains(id) ? 1 : 2
            try spend(&s, me, cost, &ev)
            s.units[i].redAlertMarker = false
            ev.append(.markerCleared(id))

        case .move(let id, let to, let fullImpulse):
            guard s.phase == .action else { throw FleetError.wrongPhase }
            guard let u = s.unit(id), u.faction == s.active else { throw FleetError.noSuchUnit }
            guard canMove(u, in: s), !(fullImpulse && !fullImpulseUseful(u, in: s)),
                  let path = reach(of: u, fullImpulse: fullImpulse, in: s)[to] else { throw FleetError.cannotMove }
            if fullImpulse { try spend(&s, me, 2, &ev) }
            if let i = s.index(of: id) { s.units[i].position = to }
            if s.fought.contains(id) { s.secondMoves.append(id) } else { s.moved.append(id) }
            ev.append(.moved(unit: id, from: u.position, path: path))
            enter(to, unit: id, &s, &ev)

        case .attack(let id, let targetID):
            try beginAttack(id, targetID, card: nil, &s, &ev)

        case .attackWith(let id, let targetID, let cardID):
            try beginAttack(id, targetID, card: cardID, &s, &ev)

        case .endTurn:
            try endTurn(drawCombat: false, discard: nil, &s, &ev)

        case .endTurnWith(let drawCombat, let discard):
            try endTurn(drawCombat: drawCombat, discard: discard, &s, &ev)

        case .playCombat(let cardID, let unitID):
            try playCombat(cardID, unit: unitID, &s, &ev)

        case .uncloak(let id):
            guard let u = s.unit(id), u.cloaked, canMove(u, in: s), let i = s.index(of: id) else { throw FleetError.cannotMove }
            s.units[i].cloaked = false
            s.moved.append(id)
            ev.append(.cloakChanged(unit: id, cloaked: false))

        case .retire, .disregard, .engineer, .battleBack, .pursue, .keep, .battleBackWith, .pass, .react, .evade, .escape:
            throw FleetError.nothingPending
        }
    }

    private static func respond(_ c: FleetCommand, to p: Pending, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        switch (p, c) {
        case (.redAlert(let e, let canDisregard, _), .disregard):
            guard canDisregard else { throw FleetError.illegalResponse }
            s.pending = nil
            ev.append(.redAlertIgnored(unit: e.defender, engineered: false))
            afterDefence(e, &s, &ev)

        case (.redAlert(let e, _, let canEngineer), .engineer):
            guard canEngineer, let d = s.unit(e.defender) else { throw FleetError.illegalResponse }
            try spend(&s, d.faction, 2, &ev)
            s.pending = nil
            ev.append(.redAlertIgnored(unit: e.defender, engineered: true))
            afterDefence(e, &s, &ev)

        case (.redAlert(let e, _, _), .retire(let path)):
            guard let d = s.unit(e.defender) else { throw FleetError.illegalResponse }
            guard retirePaths(for: d, steps: e.redAlerts * 2, in: s).contains(path) else { throw FleetError.illegalRetreat }
            s.pending = nil
            retire(e, along: path, &s, &ev)

        case (.redAlert(let e, _, _), .playCombat(let cardID, _)):
            // Superior Engineers: every red alert is resolved and the unit stays where it is.
            guard let d = s.unit(e.defender), d.shipClass != .fighter,
                  let card = s.combatHand(d.faction).first(where: { $0.id == cardID }),
                  card.kind == .superiorEngineers else { throw FleetError.cannotPlayCard }
            try payCombat(card, d.faction, &s, &ev)
            s.pending = nil
            ev.append(.redAlertIgnored(unit: e.defender, engineered: true))
            afterDefence(e, &s, &ev)

        case (.battleBack(let e), .battleBack(let yes)):
            if yes {
                guard let d = s.unit(e.defender), let a = s.unit(e.attacker) else { throw FleetError.illegalResponse }
                try spend(&s, d.faction, 2, &ev)
                s.pending = nil
                let reply = Engagement(attacker: d.id, defender: a.id, closeQuarters: e.closeQuarters,
                                       kind: .battleBack, defenderHex: a.position)
                resolve(reply, &s, &ev)
            } else {
                s.pending = nil
            }

        case (.battleBack(let e), .battleBackWith(let cardID)):
            // The Battle Back card: one star in place of two, and an extra die.
            guard let d = s.unit(e.defender), let a = s.unit(e.attacker),
                  let card = s.combatHand(d.faction).first(where: { $0.id == cardID }),
                  card.kind == .battleBack, s.starCount(d.faction) >= 1 else { throw FleetError.cannotPlayCard }
            try payCombat(card, d.faction, &s, &ev)
            try spend(&s, d.faction, 1, &ev)
            s.pending = nil
            var reply = Engagement(attacker: d.id, defender: a.id, closeQuarters: e.closeQuarters,
                                   kind: .battleBack, defenderHex: a.position)
            reply.extraDice = 1
            resolve(reply, &s, &ev)

        case (.pursuit(let e), .pursue(let yes)):
            s.pending = nil
            guard yes else { return }
            guard let a = s.unit(e.attacker), let i = s.index(of: a.id) else { throw FleetError.illegalResponse }
            if a.type == .destroyer && s.starCount(a.faction) >= 2 {
                try spend(&s, a.faction, 2, &ev)
            } else if let card = s.combatHand(a.faction).first(where: { $0.kind == .battleFury }) {
                // Battle Fury lets any unit pursue.
                try payCombat(card, a.faction, &s, &ev)
            } else {
                throw FleetError.notEnoughStars
            }
            s.units[i].position = e.defenderHex
            s.pursued.append(a.id)
            ev.append(.pursued(unit: a.id, to: e.defenderHex))
            enter(e.defenderHex, unit: a.id, &s, &ev)
            // One bonus combat, unless the hex it entered forbids combat this turn.
            if s.unit(a.id) != nil && !s.enteredPlanet.contains(a.id) { s.bonus = a.id }

        case (.declared(let e), .pass):
            s.pending = nil
            resolve(e, &s, &ev)

        case (.declared(let e), .react(let cardID)):
            try answerDeclared(e, cardID, &s, &ev)

        case (.declared(let e), .evade(let cardID, let path)):
            guard let d = s.unit(e.defender), d.type == .fighter, let i = s.index(of: d.id),
                  let card = s.combatHand(d.faction).first(where: { $0.id == cardID }), card.kind == .fighterEvade,
                  evadePaths(for: d, in: s).contains(path), let last = path.last else { throw FleetError.cannotPlayCard }
            try payCombat(card, d.faction, &s, &ev)
            s.pending = nil
            s.units[i].position = last
            ev.append(.retired(unit: d.id, from: d.position, path: path, blocked: 0))
            close(e, &s, &ev)

        case (.declared(let e), .escape(let cardID, let hex)):
            guard let d = s.unit(e.defender), e.closeQuarters, let i = s.index(of: d.id),
                  let card = s.combatHand(d.faction).first(where: { $0.id == cardID }), card.kind == .warpEscape,
                  escapeHexes(for: d, in: s).contains(hex) else { throw FleetError.cannotPlayCard }
            try payCombat(card, d.faction, &s, &ev)
            s.pending = nil
            s.units[i].position = hex
            ev.append(.retired(unit: d.id, from: d.position, path: [hex], blocked: 0))
            close(e, &s, &ev)

        case (.rolled(let e0, let faces, let attackerAsks), .pass):
            s.pending = nil
            afterRoll(e0, faces, step: attackerAsks ? 1 : 2, &s, &ev)

        case (.rolled(let e0, let faces, let attackerAsks), .react(let cardID)):
            var e = e0
            let wanted: CombatKind = attackerAsks ? .capitalShipSuperPhaser : .evasiveManoeuvres
            guard let asker = s.unit(attackerAsks ? e.attacker : e.defender),
                  let card = s.combatHand(asker.faction).first(where: { $0.id == cardID }), card.kind == wanted else {
                throw FleetError.cannotPlayCard
            }
            try payCombat(card, asker.faction, &s, &ev)
            s.pending = nil
            if attackerAsks { e.superPhaser = true } else { e.evasive = true }
            afterRoll(e, faces, step: attackerAsks ? 1 : 2, &s, &ev)

        case (.jam, .pass):
            s.pending = nil

        case (.jam, .react(let cardID)):
            let them = s.active.opponent
            guard let card = s.combatHand(them).first(where: { $0.id == cardID }), card.kind == .transmissionJam else {
                throw FleetError.cannotPlayCard
            }
            try payCombat(card, them, &s, &ev)
            s.pending = nil
            // One die: a star gets the orders through.
            let face = DieFace.face(s.rng.rollDie())
            s.jammed = face != .star
            ev.append(.jamRoll(face: face, jammed: s.jammed))

        case (.pickCombat(let cards, let espionage), .keep(let id)):
            guard let picked = cards.first(where: { $0.id == id }) else { throw FleetError.noSuchCard }
            let me = s.active
            s.pending = nil
            if espionage {
                // The chosen card goes back to its owner; the rest are discarded.
                s.combatHands[me.opponent.rawValue, default: []].append(picked)
                s.combatDiscard.append(contentsOf: cards.filter { $0.id != id })
            } else {
                // Counter Intelligence: the chosen card comes out of the discard pile, and may
                // still be played this turn.
                s.combatDiscard.removeAll { $0.id == id }
                s.combatHands[me.rawValue, default: []].append(picked)
                s.combatPlayed.removeAll { $0 == me.rawValue }
            }

        case (.keepCard(let cards), .keep(let id)):
            guard cards.contains(where: { $0.id == id }) else { throw FleetError.noSuchCard }
            s.pending = nil
            for card in cards {
                if card.id == id {
                    s.hands[s.active.rawValue, default: []].append(card)
                } else {
                    s.discard.append(card)
                }
            }
            ev.append(.cardDrawn(s.active))
            finishTurn(&s, &ev)

        default:
            throw FleetError.decisionPending
        }
    }

    // MARK: Turn sequence

    private static func finishTurn(_ s: inout FleetState, _ ev: inout [FleetEvent]) {
        // Two stars, or one star and a combat card.
        let me = s.active
        if s.drawCombatAtEnd, let c = drawCombat(&s) {
            gain(&s, me, 1, &ev)
            s.combatHands[me.rawValue, default: []].append(c)
            ev.append(.combatDrawn(me))
        } else {
            gain(&s, me, 2, &ev)
        }
        // A First Strike played this turn is replaced now.
        for raw in s.replacements {
            if let c = draw(&s) { s.hands[raw, default: []].append(c) }
        }
        s.replacements = []
        s.suspended = nil
        s.jammed = false
        s.effective = nil
        s.mirrored = false
        s.allowance = [:]
        s.noStarGain = false
        s.secondMoves = []
        s.combatPlayed = []
        s.extraOrderTypes = []
        s.extraOrdered = []
        s.flagshipBoost = nil
        s.battlePlan = false
        s.fullImpulseAll = false
        s.lightSpeedUnits = []
        s.warpAttackUnits = []
        s.drawCombatAtEnd = false
        s.active = me.opponent
        s.turn += 1
        s.phase = .playCard
        s.orderCount = 0
        s.ordered = []
        s.moved = []
        s.stopped = []
        s.enteredPlanet = []
        s.fought = []
        s.pursued = []
        s.bonus = nil
        s.battleStarted = false
        ev.append(.turnEnded(next: s.active))
        startTurn(&s, &ev)
    }

    /// Start of a turn: every unit of the active player in an asteroid field rolls a die. A red
    /// alert marks the unit, or costs it a ship if it is already marked.
    private static func startTurn(_ s: inout FleetState, _ ev: inout [FleetEvent]) {
        let ids = s.units.filter { $0.faction == s.active && s.board.feature(at: $0.position) == .asteroid }.map { $0.id }
        for id in ids {
            guard s.winner == nil, let u = s.unit(id) else { continue }
            let face = DieFace.face(s.rng.rollDie())
            guard face == .redAlert else {
                ev.append(.hazardRoll(unit: id, faces: [face], hits: 0))
                continue
            }
            if u.redAlertMarker {
                ev.append(.hazardRoll(unit: id, faces: [face], hits: 1))
                applyHits(1, to: id, &s, &ev)
            } else if let i = s.index(of: id) {
                ev.append(.hazardRoll(unit: id, faces: [face], hits: 0))
                s.units[i].redAlertMarker = true
                ev.append(.markerPlaced(id))
            }
        }
    }

    static func draw(_ s: inout FleetState) -> CommandCard? {
        if s.deck.isEmpty {
            s.deck = s.discard
            s.discard = []
            s.rng.shuffle(&s.deck)
        }
        return s.deck.isEmpty ? nil : s.deck.removeLast()
    }

    static func drawCombat(_ s: inout FleetState) -> CombatCard? {
        if s.combatDeck.isEmpty {
            s.combatDeck = s.combatDiscard
            s.combatDiscard = []
            s.rng.shuffle(&s.combatDeck)
        }
        return s.combatDeck.isEmpty ? nil : s.combatDeck.removeLast()
    }

    /// Whether this side could play a combat card of this kind now: it holds one, can pay for
    /// it, and has not already played a combat card this turn.
    public static func canPlay(_ kind: CombatKind, _ f: Faction, in s: FleetState) -> Bool {
        !s.combatPlayed.contains(f.rawValue) && s.starCount(f) >= kind.starCost
            && s.combatHand(f).contains { $0.kind == kind }
    }

    /// Pays for a combat card and discards it. One per side per turn.
    static func payCombat(_ card: CombatCard, _ f: Faction, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        guard !s.combatPlayed.contains(f.rawValue) else { throw FleetError.cannotPlayCard }
        var hand = s.combatHand(f)
        guard let i = hand.firstIndex(of: card) else { throw FleetError.noSuchCard }
        if card.kind.starCost > 0 { try spend(&s, f, card.kind.starCost, &ev) }
        hand.remove(at: i)
        s.combatHands[f.rawValue] = hand
        s.combatDiscard.append(card)
        s.combatPlayed.append(f.rawValue)
        ev.append(.combatPlayed(f, card))
    }

    private static func playCombat(_ cardID: String, unit unitID: Int?, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        let me = s.active
        guard let card = s.combatHand(me).first(where: { $0.id == cardID }) else { throw FleetError.noSuchCard }
        switch card.kind.timing {
        case .withCommand:
            guard s.phase == .order else { throw FleetError.cannotPlayCard }
            if card.kind == .battlePlan {
                guard let kind = s.kindInPlay, kind.acceptsBattlePlan else { throw FleetError.cannotPlayCard }
            }
            if card.kind == .counterIntelligence && s.combatDiscard.isEmpty { throw FleetError.cannotPlayCard }
            if card.kind == .combatCardEspionage && s.combatHand(me.opponent).isEmpty { throw FleetError.cannotPlayCard }
            try payCombat(card, me, &s, &ev)
            switch card.kind {
            case .improvedLogistics:
                gain(&s, me, 5, &ev)
            case .troubleWithParasites:
                let over = s.starCount(me.opponent) - 2
                if over > 0 {
                    s.stars[me.opponent.rawValue, default: 0] -= over
                    s.pool += over
                    ev.append(.starsSpent(me.opponent, over))
                }
            case .fullImpulse:
                s.fullImpulseAll = true
            case .capFighterSecondWave:
                if let i = s.units.firstIndex(where: { $0.faction == me && $0.type == .flagship }) {
                    s.units[i].ships = min(s.units[i].startingShips, s.units[i].ships + 3)
                }
            case .battlePlan:
                s.battlePlan = true
            case .counterIntelligence:
                s.pending = .pickCombat(s.combatDiscard.filter { $0.id != card.id }, espionage: false)
                if case .pickCombat(let options, _)? = s.pending, options.isEmpty {
                    s.pending = nil
                    s.combatPlayed.removeAll { $0 == me.rawValue }
                }
            case .combatCardEspionage:
                var theirs = s.combatHand(me.opponent)
                s.rng.shuffle(&theirs)
                let taken = Array(theirs.prefix(3))
                s.combatHands[me.opponent.rawValue] = Array(theirs.dropFirst(3))
                if taken.count == 1 {
                    s.combatHands[me.opponent.rawValue, default: []].append(taken[0])
                } else {
                    s.pending = .pickCombat(taken, espionage: true)
                }
            default:
                if let type = card.kind.ordersType { s.extraOrderTypes.append(type) }
            }
        case .onUnit:
            guard s.phase == .action, let id = unitID, let u = s.unit(id), u.faction == me,
                  s.ordered.contains(id), !s.moved.contains(id), !s.fought.contains(id) else { throw FleetError.cannotPlayCard }
            try payCombat(card, me, &s, &ev)
            if card.kind == .cloakingDevice {
                if let i = s.index(of: id) { s.units[i].cloaked = true }
                ev.append(.cloakChanged(unit: id, cloaked: true))
            } else if card.kind == .lightSpeed {
                s.lightSpeedUnits.append(id)
            } else {
                s.warpAttackUnits.append(id)
            }
        default:
            throw FleetError.cannotPlayCard
        }
    }

    private static func beginAttack(_ id: Int, _ targetID: Int, card cardID: String?, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        let me = s.active
        guard s.phase == .action else { throw FleetError.wrongPhase }
        guard let a = s.unit(id), a.faction == me,
              let d = s.unit(targetID), d.faction != me else { throw FleetError.noSuchUnit }
        let isBonus = s.bonus == id
        guard isBonus || canAttack(a, in: s) else { throw FleetError.cannotAttack }
        guard attackDice(attacker: a, target: d, in: s) != nil else { throw FleetError.cannotAttack }
        let close = a.position.distance(to: d.position) == 1
        var extra = 0
        if let cardID = cardID {
            guard let card = s.combatHand(me).first(where: { $0.id == cardID }),
                  let bonus = card.kind.attackBonus(attacker: a, target: d, closeQuarters: close) else { throw FleetError.cannotPlayCard }
            try payCombat(card, me, &s, &ev)
            extra = bonus
        }
        s.battleStarted = true
        if isBonus { s.bonus = nil } else { s.fought.append(id) }
        var e = Engagement(attacker: id, defender: targetID, closeQuarters: close,
                           kind: isBonus ? .bonus : .ordered, defenderHex: d.position)
        e.extraDice = extra
        resolve(e, &s, &ev)
    }

    private static func endTurn(drawCombat: Bool, discard: String?, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        let me = s.active
        let emptyHanded = s.phase == .playCard && s.hand(me).allSatisfy { $0.kind.isReaction }
        guard s.phase == .action || s.phase == .order || emptyHanded else { throw FleetError.wrongPhase }
        if let id = discard {
            // A combat card may be turned in for a star if none was played this turn.
            var hand = s.combatHand(me)
            guard !s.combatPlayed.contains(me.rawValue), let i = hand.firstIndex(where: { $0.id == id }) else {
                throw FleetError.cannotPlayCard
            }
            s.combatDiscard.append(hand.remove(at: i))
            s.combatHands[me.rawValue] = hand
            gain(&s, me, 1, &ev)
        }
        s.drawCombatAtEnd = drawCombat
        let kind = s.kindInPlay
        if let card = s.played { s.discard.append(card) }
        s.played = nil
        if kind == .imInCommand {
            // Both decks are shuffled back together with their discards before the draw.
            s.deck += s.discard
            s.discard = []
            s.rng.shuffle(&s.deck)
            s.combatDeck += s.combatDiscard
            s.combatDiscard = []
            s.rng.shuffle(&s.combatDeck)
        }
        if kind == .scout {
            var two: [CommandCard] = []
            for _ in 0..<2 { if let c = draw(&s) { two.append(c) } }
            if two.count == 2 {
                s.pending = .keepCard(two)
                return
            }
            for c in two { s.hands[me.rawValue, default: []].append(c) }
        } else if let c = draw(&s) {
            s.hands[me.rawValue, default: []].append(c)
            ev.append(.cardDrawn(me))
        }
        finishTurn(&s, &ev)
    }

    static func gain(_ s: inout FleetState, _ f: Faction, _ n: Int, _ ev: inout [FleetEvent]) {
        let g = max(0, min(n, s.pool))
        guard g > 0 else { return }
        s.pool -= g
        s.stars[f.rawValue, default: 0] += g
        ev.append(.starsGained(f, g))
    }

    static func spend(_ s: inout FleetState, _ f: Faction, _ n: Int, _ ev: inout [FleetEvent]) throws {
        guard s.starCount(f) >= n else { throw FleetError.notEnoughStars }
        s.stars[f.rawValue, default: 0] -= n
        s.pool += n
        ev.append(.starsSpent(f, n))
    }

    // MARK: Ordering

    /// Whether the card in play (with any Order combat cards) can order exactly this set of units.
    public static func canOrder(_ ids: [Int], in s: FleetState) -> Bool {
        orderPlan(ids, in: s) != nil
    }

    /// If the set can be ordered: the units among them that an Order combat card accounts for.
    static func orderPlan(_ ids: [Int], in s: FleetState) -> [Int]? {
        guard s.played != nil, Set(ids).count == ids.count else { return nil }
        if s.jammed && ids.count > 1 { return nil }
        var units: [FleetUnit] = []
        for id in ids {
            guard let u = s.unit(id), u.faction == s.active else { return nil }
            units.append(u)
        }
        return peel(s.extraOrderTypes, units, [], in: s)
    }

    /// Tries the command card on its own first, then with each Order card taking one unit.
    private static func peel(_ types: [ShipType], _ units: [FleetUnit], _ extras: [Int], in s: FleetState) -> [Int]? {
        guard let type = types.first else { return coreFits(units, in: s) ? extras : nil }
        let rest = Array(types.dropFirst())
        if let found = peel(rest, units, extras, in: s) { return found }
        for u in units where u.type == type {
            if let found = peel(rest, units.filter { $0.id != u.id }, extras + [u.id], in: s) { return found }
        }
        return nil
    }

    private static func connected(_ hexes: [Hex]) -> Bool {
        guard let first = hexes.first else { return true }
        let all = Set(hexes)
        var seen: Set<Hex> = [first]
        var frontier = [first]
        while let h = frontier.popLast() {
            for n in h.neighbors() where all.contains(n) && !seen.contains(n) {
                seen.insert(n)
                frontier.append(n)
            }
        }
        return seen.count == all.count
    }

    private static func coreFits(_ units: [FleetUnit], in s: FleetState) -> Bool {
        guard let kind = s.kindInPlay else { return false }
        let me = s.active
        func engaged(_ u: FleetUnit) -> Bool {
            s.units.contains { $0.faction != me && $0.position.distance(to: u.position) == 1 }
        }
        func has(_ cls: ShipClass) -> Bool {
            s.units.contains { $0.faction == me && $0.shipClass == cls }
        }
        let options = units.map { s.board.sectors(of: $0.position, for: me) }
        switch kind.spec {
        case .anySector(let n):
            // Battle Plan on a Scout: one unit in each sector.
            if s.battlePlan && kind.acceptsBattlePlan { return fits(options, 0, [.left: 1, .centre: 1, .right: 1]) }
            return units.count <= n
        case .shipClass(let cls):
            if has(cls) { return units.count <= s.orderCount && units.allSatisfy { $0.shipClass == cls } }
            return units.count <= 1
        case .sectors(let l0, let c, let r0):
            var room: [Sector: Int] = [.left: s.mirrored ? r0 : l0, .centre: c, .right: s.mirrored ? l0 : r0]
            if s.battlePlan && kind.acceptsBattlePlan {
                for sector in Sector.allCases where (room[sector] ?? 0) == 0 { room[sector] = 1 }
            }
            return fits(options, 0, room)
        case .line:
            return connected(units.map { $0.position })
        case .flagshipGroup(let n):
            guard let flag = s.units.first(where: { $0.faction == me && $0.type == .flagship }) else { return units.count <= 1 }
            let others = units.filter { $0.id != flag.id }
            return others.count <= n && connected(others.map { $0.position } + [flag.position])
        case .perStar:
            return units.count <= s.starCount(me)
        case .rolled:
            var spare = s.allowance["any"] ?? 0
            for cls in ShipClass.allCases {
                let need = units.filter { $0.shipClass == cls }.count
                spare -= max(0, need - (s.allowance[cls.rawValue] ?? 0))
            }
            return spare >= 0
        case .apart(let n):
            return units.count <= n && !units.contains(where: engaged)
        case .engaged:
            return units.allSatisfy(engaged)
        case .classOrOne(let cls, let n):
            if has(cls) { return units.count <= n && units.allSatisfy { $0.shipClass == cls } }
            return units.count <= 1
        }
    }

    /// Units on a sector line may count for either sector: try each assignment.
    private static func fits(_ options: [[Sector]], _ i: Int, _ room: [Sector: Int]) -> Bool {
        guard i < options.count else { return true }
        for sector in options[i] where (room[sector] ?? 0) > 0 {
            var left = room
            left[sector] = (room[sector] ?? 0) - 1
            if fits(options, i + 1, left) { return true }
        }
        return false
    }

    /// Units that the card in play could order on their own.
    public static func orderable(in s: FleetState) -> [Int] {
        s.units.filter { $0.faction == s.active }.map { $0.id }.filter { canOrder([$0], in: s) }
    }

    // MARK: Movement

    /// The rules the card in play sets for this unit. Units of the other side, and units ordered
    /// by an Order combat card, act under the plain rules.
    public static func rules(for u: FleetUnit, in s: FleetState) -> TurnRules {
        guard u.faction == s.active, !s.extraOrdered.contains(u.id), let kind = s.kindInPlay else { return TurnRules() }
        return kind.turnRules
    }

    /// Whether the unit may make a move now.
    public static func canMove(_ u: FleetUnit, in s: FleetState) -> Bool {
        guard s.phase == .action, s.pending == nil, u.faction == s.active,
              s.ordered.contains(u.id), !u.redAlertMarker else { return false }
        if rules(for: u, in: s).secondMove {
            // Move, combat, move: one move before the unit's combat and one after it.
            if s.fought.contains(u.id) { return !s.secondMoves.contains(u.id) }
            return !s.moved.contains(u.id)
        }
        return !s.battleStarted && !s.moved.contains(u.id) && !s.fought.contains(u.id)
    }

    /// Whether the unit may still start a combat this turn.
    public static func canAttack(_ u: FleetUnit, in s: FleetState) -> Bool {
        guard s.phase == .action, u.faction == s.active, s.ordered.contains(u.id) else { return false }
        let done = s.fought.filter { $0 == u.id }.count
        return done < (rules(for: u, in: s).twoVolleys ? 2 : 1)
    }

    /// A set movement (light speed, warp) for this unit, if a card gives it one.
    private static func setMove(_ u: FleetUnit, in s: FleetState) -> Int? {
        guard u.faction == s.active else { return nil }
        if u.cloaked { return 4 }
        if s.lightSpeedUnits.contains(u.id) { return 5 }
        if s.warpAttackUnits.contains(u.id) { return 3 }
        return rules(for: u, in: s).moveSet
    }

    /// Whether paying for full impulse would add a hex: not on top of a card's set movement, a
    /// held position, or the Full Impulse card.
    public static func fullImpulseUseful(_ u: FleetUnit, in s: FleetState) -> Bool {
        setMove(u, in: s) == nil && rules(for: u, in: s).moveCap == nil && !(s.fullImpulseAll && u.faction == s.active)
    }

    /// Every hex the unit could move to now, with the path that gets it there.
    public static func reach(of u: FleetUnit, fullImpulse: Bool, in s: FleetState) -> [Hex: [Hex]] {
        guard !u.redAlertMarker else { return [:] }
        let r = rules(for: u, in: s)
        let special = setMove(u, in: s)
        var allowance = special ?? u.type.movement
        if special == nil && (fullImpulse || (s.fullImpulseAll && u.faction == s.active)) { allowance += 1 }
        if s.flagshipBoost == u.id && u.faction == s.active { allowance += 1 }
        if let cap = r.moveCap { allowance = min(allowance, cap) }
        // A destroyer may warp 3 hexes if that puts it beside an enemy it can then fight.
        let warp = u.type == .destroyer && !fullImpulse && special == nil && r.moveCap == nil
        let limit = warp ? max(allowance, 3) : allowance
        var paths: [Hex: [Hex]] = [:]
        var routes: [Hex: [Hex]] = [:]
        var frontier: [Hex] = [u.position]
        var depth = 0
        var seen: Set<Hex> = [u.position]
        while depth < limit && !frontier.isEmpty {
            depth += 1
            var next: [Hex] = []
            for h in frontier {
                let base = routes[h] ?? []
                for n in h.neighbors() where !seen.contains(n) {
                    guard s.board.contains(n) else { continue }
                    let feature = s.board.feature(at: n)
                    if let other = s.unit(at: n) {
                        // Light speed may pass through friendly units, but not stop on them.
                        if (u.cloaked || (r.passFriends && other.faction == u.faction)) && feature == nil {
                            seen.insert(n)
                            routes[n] = base + [n]
                            next.append(n)
                        }
                        continue
                    }
                    if feature == .debris { continue }
                    // A planet hex can only be entered as the unit's whole move, from next to it.
                    if feature == .planet && depth > 1 { continue }
                    seen.insert(n)
                    routes[n] = base + [n]
                    paths[n] = base + [n]
                    // Asteroid fields and planets end the move.
                    if feature == nil { next.append(n) }
                }
            }
            frontier = next
        }
        guard warp, limit > allowance else { return paths }
        return paths.filter { hex, path in
            if path.count <= allowance { return true }
            return s.board.feature(at: hex) != .planet
                && s.units.contains { $0.faction != u.faction && $0.position.distance(to: hex) == 1 }
        }
    }

    /// What happens to a unit that has just been ordered onto a hex.
    private static func enter(_ h: Hex, unit id: Int, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        guard let feature = s.board.feature(at: h) else { return }
        if feature == .planet {
            s.stopped.append(id)
            s.enteredPlanet.append(id)
        } else if feature == .asteroid {
            s.stopped.append(id)
            let face = DieFace.face(s.rng.rollDie())
            ev.append(.hazardRoll(unit: id, faces: [face], hits: 0))
            if face == .redAlert, let i = s.index(of: id), !s.units[i].redAlertMarker {
                s.units[i].redAlertMarker = true
                ev.append(.markerPlaced(id))
            }
        }
    }

    // MARK: Combat

    /// Line of sight for ranged combat (rulebook p.17). Units, asteroid fields, debris, planets
    /// and the side half-hexes block. Where the line runs along hex edges it is blocked only if
    /// there is something on both sides. Units on the same planet group see across it.
    public static func lineOfSight(from a: Hex, to b: Hex, in s: FleetState) -> Bool {
        let shared = s.board.samePlanet(a, b)
        func blocked(_ h: Hex) -> Bool {
            if !s.board.contains(h) || s.unit(at: h) != nil { return true }
            switch s.board.feature(at: h) {
            case .asteroid?, .debris?: return true
            case .planet?: return !shared
            case nil: return false
            }
        }
        let one = a.between(b, nudge: 1e-6).contains(where: blocked)
        let other = a.between(b, nudge: -1e-6).contains(where: blocked)
        return !(one && other)
    }

    /// Dice the attacker would roll at this target now, or nil if the attack is not allowed.
    public static func attackDice(attacker a: FleetUnit, target d: FleetUnit, in s: FleetState) -> Int? {
        guard a.faction != d.faction, !a.cloaked else { return nil }
        // A unit that entered a planet this turn may not combat, unless it is a fighter unit.
        if s.enteredPlanet.contains(a.id) && a.type != .fighter { return nil }
        let r = a.position.distance(to: d.position)
        // Limits set by the card in play, or by a combat card played on the unit.
        if a.faction == s.active {
            if s.lightSpeedUnits.contains(a.id) { return nil }
            let limits = rules(for: a, in: s)
            if limits.noCombat { return nil }
            if r > 1 && (limits.noRanged || s.warpAttackUnits.contains(a.id)) { return nil }
            if r == 1 && limits.rangedOnly { return nil }
        }
        guard var n = a.dice(atRange: r) else { return nil }
        if r > 1 {
            // Beside an enemy, a unit may only fight at close quarters.
            if s.units.contains(where: { $0.faction != a.faction && $0.position.distance(to: a.position) == 1 }) { return nil }
            guard lineOfSight(from: a.position, to: d.position, in: s) else { return nil }
        }
        if a.redAlertMarker { n -= 1 }
        switch s.board.feature(at: d.position) {
        case .asteroid?: n -= 1
        case .planet?: if !s.board.samePlanet(a.position, d.position) { n -= 1 }
        default: break
        }
        return n > 0 ? n : nil
    }

    /// Enemy units this unit could attack now.
    public static func targets(of u: FleetUnit, in s: FleetState) -> [Int] {
        guard s.phase == .action, s.pending == nil, u.faction == s.active else { return [] }
        guard s.bonus == u.id || canAttack(u, in: s) else { return [] }
        return s.units.filter { attackDice(attacker: u, target: $0, in: s) != nil }.map { $0.id }
    }

    /// Blasts a target ignores, by the classes involved (shields and manoeuvre).
    public static func blastsIgnored(attacker: ShipClass, target: ShipClass) -> Int {
        switch (target, attacker) {
        case (.capital, .strike): return 1
        case (.capital, .fighter): return 2
        case (.strike, .fighter): return 1
        case (.fighter, .capital): return 1
        default: return 0
        }
    }

    /// Reads a roll: hits from the target's own symbol and from blasts its shields let through.
    public static func score(faces: [DieFace], attacker: ShipClass, target: ShipClass)
        -> (hits: Int, blastsIgnored: Int, stars: Int, redAlerts: Int) {
        let symbol = DieFace.symbol(for: target)
        let symbols = faces.filter { $0 == symbol }.count
        let blasts = faces.filter { $0 == .blast }.count
        let ignored = min(blasts, blastsIgnored(attacker: attacker, target: target))
        return (symbols + blasts - ignored, ignored,
                faces.filter { $0 == .star }.count, faces.filter { $0 == .redAlert }.count)
    }

    /// Dice for this attack with the card bonuses, or nil if it cannot be made.
    private static func diceCount(_ e: Engagement, in s: FleetState) -> Int? {
        guard let a = s.unit(e.attacker), let d = s.unit(e.defender),
              let base = attackDice(attacker: a, target: d, in: s) else { return nil }
        // An attack on a cloaked unit rolls a single die.
        if d.cloaked { return 1 }
        var n = base + e.extraDice
        if e.kind != .battleBack && e.kind != .first && a.faction == s.active {
            let r = rules(for: a, in: s)
            n += r.allBonus
            if e.kind == .ordered && e.closeQuarters && !(r.closeBonusSkipsFighters && a.type == .fighter) {
                n += r.closeBonus
            }
        }
        return n
    }

    /// The end of an attack. If it was a defender battling first, the attack it interrupted goes on.
    private static func close(_ e: Engagement, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        s.pending = nil
        guard e.kind == .first, let waiting = s.suspended else { return }
        s.suspended = nil
        guard s.winner == nil else { return }
        if let faces = waiting.preRolled {
            // Simultaneous Battle: the attacker's dice were rolled at the same moment and stand.
            applyRoll(waiting, faces, &s, &ev)
            return
        }
        // Otherwise the attacker fights only if it is still there and was not driven off.
        guard let a = s.unit(waiting.attacker), a.position == waiting.attackerHex,
              let d = s.unit(waiting.defender), d.position == waiting.defenderHex else { return }
        resolve(waiting, &s, &ev)
    }

    /// Combat cards the target's owner could play against this declared attack.
    public static func reactionCards(to e: Engagement, in s: FleetState) -> [CombatCard] {
        guard e.kind == .ordered || e.kind == .bonus, let a = s.unit(e.attacker), let d = s.unit(e.defender) else { return [] }
        let canReply = attackDice(attacker: d, target: a, in: s) != nil
        return s.combatHand(d.faction).filter { card in
            guard card.kind.timing == .onDeclared, canPlay(card.kind, d.faction, in: s) else { return false }
            switch card.kind {
            case .ambush: return e.closeQuarters && canReply
            case .simultaneousBattle: return canReply
            case .fighterEvade: return d.type == .fighter && !evadePaths(for: d, in: s).isEmpty
            case .warpEscape: return e.closeQuarters && !escapeHexes(for: d, in: s).isEmpty
            default: return true
            }
        }
    }

    /// A First Strike command card the target's owner could play against this attack.
    public static func firstStrike(against e: Engagement, in s: FleetState) -> CommandCard? {
        guard e.kind == .ordered || e.kind == .bonus, e.closeQuarters,
              let a = s.unit(e.attacker), let d = s.unit(e.defender),
              attackDice(attacker: d, target: a, in: s) != nil else { return nil }
        return s.hand(d.faction).first { $0.kind == .firstStrike }
    }

    /// Where fighters may go with Fighter Evade: up to 3 hexes back, through friends.
    public static func evadePaths(for u: FleetUnit, in s: FleetState) -> [[Hex]] {
        let dir = u.faction.baselineAtTop ? -1 : 1
        var found: [[Hex]] = []
        func walk(_ path: [Hex], _ at: Hex) {
            if let last = path.last, s.unit(at: last) == nil { found.append(path) }
            guard path.count < 3 else { return }
            for n in at.neighbors() where n.row == at.row + dir {
                guard s.board.contains(n), s.board.feature(at: n) != .debris else { continue }
                if let other = s.unit(at: n), other.faction != u.faction { continue }
                walk(path + [n], n)
            }
        }
        walk([], u.position)
        return found
    }

    /// Where Warp Escape may put a unit: an empty hex of its own baseline, in its own sector.
    public static func escapeHexes(for u: FleetUnit, in s: FleetState) -> [Hex] {
        let row = s.board.baselineRow(for: u.faction)
        let mine = s.board.sectors(of: u.position, for: u.faction)
        var out: [Hex] = []
        for col in 0..<s.board.rowWidth(row) {
            let h = Hex(col, row)
            guard s.unit(at: h) == nil, s.board.feature(at: h) != .debris else { continue }
            if s.board.sectors(of: h, for: u.faction).contains(where: { mine.contains($0) }) { out.append(h) }
        }
        return out
    }

    /// Ambush, First Strike, Simultaneous Battle and Hold Your Fire, by card id.
    private static func answerDeclared(_ e: Engagement, _ cardID: String, _ s: inout FleetState, _ ev: inout [FleetEvent]) throws {
        guard let d = s.unit(e.defender), let a = s.unit(e.attacker) else { throw FleetError.illegalResponse }
        var extra = 0
        var waiting = e
        if let strike = firstStrike(against: e, in: s), strike.id == cardID {
            // A command card: out of the hand now, replaced at the end of the turn.
            s.hands[d.faction.rawValue]?.removeAll { $0.id == cardID }
            s.discard.append(strike)
            s.replacements.append(d.faction.rawValue)
            ev.append(.cardPlayed(d.faction, strike))
        } else {
            guard let card = reactionCards(to: e, in: s).first(where: { $0.id == cardID }) else { throw FleetError.cannotPlayCard }
            switch card.kind {
            case .ambush:
                try payCombat(card, d.faction, &s, &ev)
                extra = 1
                waiting.noBattleBack = true
            case .simultaneousBattle:
                guard let n = diceCount(e, in: s) else { throw FleetError.cannotPlayCard }
                try payCombat(card, d.faction, &s, &ev)
                var faces: [DieFace] = []
                for _ in 0..<n { faces.append(DieFace.face(s.rng.rollDie())) }
                waiting.preRolled = faces
                waiting.noBattleBack = true
            case .holdYourFire:
                try payCombat(card, d.faction, &s, &ev)
                var faces: [DieFace] = []
                for _ in 0..<3 { faces.append(DieFace.face(s.rng.rollDie())) }
                let stars = faces.filter { $0 == .star }.count
                let held = stars > 0 && s.starCount(d.faction) >= stars
                ev.append(.ceasefire(faces: faces, held: held))
                s.pending = nil
                if held {
                    // The stars go across the table and the combat does not happen.
                    s.stars[d.faction.rawValue, default: 0] -= stars
                    s.stars[a.faction.rawValue, default: 0] += stars
                    close(e, &s, &ev)
                } else {
                    resolve(e, &s, &ev)
                }
                return
            default:
                throw FleetError.cannotPlayCard
            }
        }
        // The target battles first; the attack waits.
        s.pending = nil
        s.suspended = waiting
        var reply = Engagement(attacker: d.id, defender: a.id, closeQuarters: e.closeQuarters, kind: .first, defenderHex: a.position)
        reply.extraDice = extra
        reply.declaredDone = true
        resolve(reply, &s, &ev)
    }

    private static func resolve(_ e0: Engagement, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        var e = e0
        guard let a = s.unit(e.attacker), s.unit(e.defender) != nil, let n = diceCount(e, in: s) else {
            close(e, &s, &ev)
            return
        }
        e.attackerHex = a.position
        e.attackerFaction = a.faction
        e.attackerClass = a.shipClass
        // The target's owner may answer a declared attack before the dice are rolled.
        if !e.declaredDone {
            e.declaredDone = true
            if !reactionCards(to: e, in: s).isEmpty || firstStrike(against: e, in: s) != nil {
                s.pending = .declared(e)
                return
            }
        }
        var faces: [DieFace] = []
        for _ in 0..<n { faces.append(DieFace.face(s.rng.rollDie())) }
        afterRoll(e, faces, step: 0, &s, &ev)
    }

    /// After the roll: the attacker may add Super Phaser (step 0), then the target's owner may
    /// play Evasive Manoeuvres (step 1), then the dice are read.
    private static func afterRoll(_ e: Engagement, _ faces: [DieFace], step: Int, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        if step <= 0, let a = s.unit(e.attacker), a.shipClass == .capital, faces.contains(.redAlert),
           canPlay(.capitalShipSuperPhaser, a.faction, in: s) {
            s.pending = .rolled(e, faces: faces, attackerAsks: true)
            return
        }
        if step <= 1, let d = s.unit(e.defender), faces.contains(.blast),
           canPlay(.evasiveManoeuvres, d.faction, in: s) {
            s.pending = .rolled(e, faces: faces, attackerAsks: false)
            return
        }
        applyRoll(e, faces, &s, &ev)
    }

    private static func applyRoll(_ e0: Engagement, _ faces: [DieFace], _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        var e = e0
        guard let d = s.unit(e.defender) else {
            close(e, &s, &ev)
            return
        }
        let attacker = s.unit(e.attacker)
        let aClass = attacker?.shipClass ?? e.attackerClass ?? .strike
        let aFaction = attacker?.faction ?? e.attackerFaction ?? d.faction.opponent
        let r = score(faces: faces, attacker: aClass, target: d.shipClass)
        var hits = r.hits
        var ignored = r.blastsIgnored
        if e.evasive {
            // Evasive Manoeuvres: no blast counts.
            ignored = faces.filter { $0 == .blast }.count
            hits = faces.filter { $0 == DieFace.symbol(for: d.shipClass) }.count
        }
        var alerts = r.redAlerts
        // Super Phaser: each red alert also scores a hit.
        if e.superPhaser { hits += alerts }
        // A unit already under a red alert marker takes further red alerts as hits.
        if d.redAlertMarker && hits > 0 {
            if !e.superPhaser { hits += alerts }
            alerts = 0
        }
        let from = attacker?.position ?? e.attackerHex ?? d.position
        ev.append(.attack(AttackReport(attacker: e.attacker, target: d.id, kind: e.kind,
                                       range: from.distance(to: d.position), dice: faces, hits: hits,
                                       blastsIgnored: ignored, stars: r.stars, redAlerts: alerts)))
        if !(s.noStarGain && aFaction == s.active) { gain(&s, aFaction, r.stars, &ev) }
        e.redAlerts = alerts
        // A hit breaks a cloak, and the unit may not battle back against that attack.
        if d.cloaked && hits > 0, let i = s.index(of: d.id) {
            s.units[i].cloaked = false
            e.noBattleBack = true
            ev.append(.cloakChanged(unit: d.id, cloaked: false))
        }
        let outcome = applyHits(hits, to: d.id, &s, &ev)
        if outcome.destroyed {
            e.vacated = true
            afterDefence(e, &s, &ev)
        } else if alerts > 0 && hits > 0 {
            offerRedAlert(e, &s, &ev)
        } else {
            afterDefence(e, &s, &ev)
        }
    }

    /// Removes ships. A flagship loses its cap fighters first; after that each hit has to be
    /// confirmed by rolling again for a capital symbol or a blast.
    @discardableResult
    static func applyHits(_ hits: Int, to id: Int, _ s: inout FleetState, _ ev: inout [FleetEvent]) -> (lost: Int, destroyed: Bool) {
        guard hits > 0, let i = s.index(of: id) else { return (0, false) }
        var u = s.units[i]
        var lost = 0
        var destroyed = false
        if u.type == .flagship {
            lost = min(hits, u.capFighters)
            u.ships -= lost
            let rest = hits - lost
            if rest > 0 {
                var faces: [DieFace] = []
                for _ in 0..<rest { faces.append(DieFace.face(s.rng.rollDie())) }
                destroyed = faces.contains(.capital) || faces.contains(.blast)
                ev.append(.confirmRoll(unit: id, faces: faces, destroyed: destroyed))
                if destroyed {
                    lost += 1
                    u.ships = 0
                }
            }
        } else {
            lost = min(hits, u.ships)
            u.ships -= lost
            destroyed = u.ships == 0
        }
        s.units[i] = u
        if lost > 0 { ev.append(.shipsLost(unit: id, count: lost)) }
        if destroyed { destroy(at: i, &s, &ev) }
        return (lost, destroyed)
    }

    private static func destroy(at i: Int, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        let u = s.units.remove(at: i)
        let victor = u.faction.opponent
        s.points[victor.rawValue, default: 0] += u.victoryPoints
        s.kills[victor.rawValue, default: 0] += 1
        ev.append(.unitDestroyed(u, by: victor))
        // A destroyed capital unit leaves debris (kept off hexes that already hold a feature).
        if u.shipClass == .capital && s.board.features[u.position] == nil {
            s.board.features[u.position] = .debris
            ev.append(.debris(u.position))
        }
        // Losing the flagship costs its owner a command card picked at random.
        if u.type == .flagship {
            var hand = s.hand(u.faction)
            if !hand.isEmpty {
                let k = Int(s.rng.next() % UInt64(hand.count))
                s.discard.append(hand.remove(at: k))
                s.hands[u.faction.rawValue] = hand
                ev.append(.commandCardLost(u.faction))
            }
        }
        var won = s.score(victor) >= s.victoryPoints || !s.units.contains { $0.faction == u.faction }
        if let limit = s.unitLimit, s.killCount(victor) >= limit { won = true }
        if won && s.winner == nil {
            s.winner = victor
            s.phase = .gameOver
            s.pending = nil
            ev.append(.victory(victor))
        }
    }

    // MARK: Red alerts

    private static func offerRedAlert(_ e: Engagement, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        guard s.winner == nil, let d = s.unit(e.defender) else { return }
        let single = e.redAlerts == 1
        let feature = s.board.feature(at: d.position)
        let exposed = feature == .asteroid || feature == .planet
        let covered = d.type == .flagship || s.units.contains {
            $0.faction == d.faction && $0.type == .flagship && $0.id != d.id && !$0.redAlertMarker
                && $0.position.distance(to: d.position) == 1
        }
        let canDisregard = single && !exposed && !d.redAlertMarker && covered
        let canEngineer = single && d.shipClass != .fighter && s.starCount(d.faction) >= 2
        let paths = retirePaths(for: d, steps: e.redAlerts * 2, in: s)
        let engineers = d.shipClass != .fighter && canPlay(.superiorEngineers, d.faction, in: s)
        if !canDisregard && !canEngineer && !engineers && paths.count == 1 {
            retire(e, along: paths[0], &s, &ev)
        } else {
            s.pending = .redAlert(e, canDisregard: canDisregard, canEngineer: canEngineer)
        }
    }

    /// The ways a unit can retire. Each step goes to one of the two hexes toward its own
    /// baseline. It may pass through units but not stop on one, and never enters debris. It must
    /// go as far as it can; an empty path means it cannot leave its hex at all.
    public static func retirePaths(for u: FleetUnit, steps: Int, in s: FleetState) -> [[Hex]] {
        let dir = u.faction.baselineAtTop ? -1 : 1
        var found: [[Hex]] = []
        func walk(_ path: [Hex], _ at: Hex) {
            if let last = path.last, s.unit(at: last) == nil { found.append(path) }
            guard path.count < steps else { return }
            for n in at.neighbors() where n.row == at.row + dir {
                guard s.board.contains(n), s.board.feature(at: n) != .debris else { continue }
                walk(path + [n], n)
            }
        }
        walk([], u.position)
        let longest = found.map { $0.count }.max() ?? 0
        guard longest > 0 else { return [[]] }
        return found.filter { $0.count == longest }
    }

    private static func retire(_ e0: Engagement, along path: [Hex], _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        var e = e0
        let steps = e.redAlerts * 2
        guard let start = s.unit(e.defender) else {
            afterDefence(e, &s, &ev)
            return
        }
        let symbol = DieFace.symbol(for: start.shipClass)
        var alive = true
        for h in path where alive {
            // Passing a friendly unit: 1 die. Passing an enemy: 2 dice. Asteroids: 1 die.
            var dice = 0
            if let other = s.unit(at: h) { dice += other.faction == start.faction ? 1 : 2 }
            if s.board.feature(at: h) == .asteroid { dice += 1 }
            guard dice > 0 else { continue }
            var faces: [DieFace] = []
            for _ in 0..<dice { faces.append(DieFace.face(s.rng.rollDie())) }
            let hits = faces.filter { $0 == symbol }.count
            ev.append(.hazardRoll(unit: start.id, faces: faces, hits: hits))
            if hits > 0 { alive = !applyHits(hits, to: start.id, &s, &ev).destroyed }
        }
        if alive, let i = s.index(of: start.id) {
            if let last = path.last {
                s.units[i].position = last
                e.vacated = true
            }
            let blocked = steps - path.count
            ev.append(.retired(unit: start.id, from: start.position, path: path, blocked: blocked))
            // Each hex of retreat that cannot be made costs a ship.
            if blocked > 0 { alive = !applyHits(blocked, to: start.id, &s, &ev).destroyed }
            if alive && e.redAlerts >= 2, let j = s.index(of: start.id), !s.units[j].redAlertMarker {
                s.units[j].redAlertMarker = true
                ev.append(.markerPlaced(start.id))
            }
        }
        if !alive { e.vacated = true }
        afterDefence(e, &s, &ev)
    }

    // MARK: After the roll

    /// Once hits and red alerts are settled: the target may battle back, or the attacker pursue.
    private static func afterDefence(_ e: Engagement, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        guard s.winner == nil else {
            s.pending = nil
            return
        }
        if e.kind == .ordered || e.kind == .bonus, !e.noBattleBack, !e.vacated,
           let d = s.unit(e.defender), let a = s.unit(e.attacker),
           s.starCount(d.faction) >= 2 || (s.starCount(d.faction) >= 1 && canPlay(.battleBack, d.faction, in: s)),
           attackDice(attacker: d, target: a, in: s) != nil {
            s.pending = .battleBack(e)
            return
        }
        if e.kind == .ordered, e.closeQuarters, e.vacated,
           let a = s.unit(e.attacker), !a.redAlertMarker,
           (a.type == .destroyer && s.starCount(a.faction) >= 2) || canPlay(.battleFury, a.faction, in: s),
           !s.stopped.contains(a.id), !s.pursued.contains(a.id),
           s.unit(at: e.defenderHex) == nil, s.board.feature(at: e.defenderHex) != .debris {
            s.pending = .pursuit(e)
            return
        }
        close(e, &s, &ev)
    }
}
