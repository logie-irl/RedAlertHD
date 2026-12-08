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
        for f in Faction.allCases {
            let a = sc.assets(for: f)
            for _ in 0..<max(0, a.commandCards) {
                if let c = draw(&s) { s.hands[f.rawValue, default: []].append(c) }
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
            s.orderCount = hand.count
            let card = hand.remove(at: i)
            s.hands[s.active.rawValue] = hand
            s.played = card
            s.phase = .order
            ev.append(.cardPlayed(s.active, card))
            if card.kind == .scout { gain(&s, me, 2, &ev) }

        case .order(let ids):
            guard s.phase == .order else { throw FleetError.wrongPhase }
            guard canOrder(ids, in: s) else { throw FleetError.cannotOrder }
            s.ordered = ids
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
            guard s.phase == .action, !s.battleStarted else { throw FleetError.wrongPhase }
            guard let u = s.unit(id), u.faction == s.active else { throw FleetError.noSuchUnit }
            guard s.ordered.contains(id), !s.moved.contains(id), !s.fought.contains(id), !u.redAlertMarker,
                  let path = reach(of: u, fullImpulse: fullImpulse, in: s)[to] else { throw FleetError.cannotMove }
            if fullImpulse { try spend(&s, me, 2, &ev) }
            if let i = s.index(of: id) { s.units[i].position = to }
            s.moved.append(id)
            ev.append(.moved(unit: id, from: u.position, path: path))
            enter(to, unit: id, &s, &ev)

        case .attack(let id, let targetID):
            guard s.phase == .action else { throw FleetError.wrongPhase }
            guard let a = s.unit(id), a.faction == s.active,
                  let d = s.unit(targetID), d.faction != s.active else { throw FleetError.noSuchUnit }
            let isBonus = s.bonus == id
            guard isBonus || (s.ordered.contains(id) && !s.fought.contains(id)) else { throw FleetError.cannotAttack }
            guard attackDice(attacker: a, target: d, in: s) != nil else { throw FleetError.cannotAttack }
            s.battleStarted = true
            if isBonus { s.bonus = nil } else { s.fought.append(id) }
            let e = Engagement(attacker: id, defender: targetID,
                               closeQuarters: a.position.distance(to: d.position) == 1,
                               kind: isBonus ? .bonus : .ordered, defenderHex: d.position)
            resolve(e, &s, &ev)

        case .endTurn:
            let emptyHanded = s.phase == .playCard && s.hand(s.active).isEmpty
            guard s.phase == .action || s.phase == .order || emptyHanded else { throw FleetError.wrongPhase }
            let scout = s.played?.kind == .scout
            if let card = s.played { s.discard.append(card) }
            s.played = nil
            if scout {
                var two: [CommandCard] = []
                for _ in 0..<2 { if let c = draw(&s) { two.append(c) } }
                if two.count == 2 {
                    s.pending = .keepCard(two)
                    return
                }
                for c in two { s.hands[s.active.rawValue, default: []].append(c) }
            } else if let c = draw(&s) {
                s.hands[s.active.rawValue, default: []].append(c)
                ev.append(.cardDrawn(s.active))
            }
            finishTurn(&s, &ev)

        case .retire, .disregard, .engineer, .battleBack, .pursue, .keep:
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

        case (.pursuit(let e), .pursue(let yes)):
            s.pending = nil
            guard yes else { return }
            guard let a = s.unit(e.attacker), let i = s.index(of: a.id) else { throw FleetError.illegalResponse }
            try spend(&s, a.faction, 2, &ev)
            s.units[i].position = e.defenderHex
            s.pursued.append(a.id)
            ev.append(.pursued(unit: a.id, to: e.defenderHex))
            enter(e.defenderHex, unit: a.id, &s, &ev)
            // One bonus combat, unless the hex it entered forbids combat this turn.
            if s.unit(a.id) != nil && !s.enteredPlanet.contains(a.id) { s.bonus = a.id }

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
        // With no combat deck yet, the end-of-turn choice is always the two stars.
        let me = s.active
        gain(&s, me, 2, &ev)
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

    /// Whether the card in play can order exactly this set of units.
    public static func canOrder(_ ids: [Int], in s: FleetState) -> Bool {
        guard let card = s.played, Set(ids).count == ids.count else { return false }
        var units: [FleetUnit] = []
        for id in ids {
            guard let u = s.unit(id), u.faction == s.active else { return false }
            units.append(u)
        }
        switch card.kind.spec {
        case .anySector(let n):
            return units.count <= n
        case .shipClass(let cls):
            if s.units.contains(where: { $0.faction == s.active && $0.shipClass == cls }) {
                return units.count <= s.orderCount && units.allSatisfy { $0.shipClass == cls }
            }
            return units.count <= 1
        case .sectors(let l, let c, let r):
            let options = units.map { s.board.sectors(of: $0.position, for: s.active) }
            return fits(options, 0, [.left: l, .centre: c, .right: r])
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

    /// Every hex the unit could move to now, with the path that gets it there.
    public static func reach(of u: FleetUnit, fullImpulse: Bool, in s: FleetState) -> [Hex: [Hex]] {
        guard !u.redAlertMarker else { return [:] }
        let allowance = u.type.movement + (fullImpulse ? 1 : 0)
        // A destroyer may warp 3 hexes if that puts it beside an enemy it can then fight.
        let warp = u.type == .destroyer && !fullImpulse
        let limit = warp ? max(allowance, 3) : allowance
        var paths: [Hex: [Hex]] = [:]
        var frontier: [Hex] = [u.position]
        var depth = 0
        var seen: Set<Hex> = [u.position]
        while depth < limit && !frontier.isEmpty {
            depth += 1
            var next: [Hex] = []
            for h in frontier {
                let base = paths[h] ?? []
                for n in h.neighbors() where !seen.contains(n) {
                    guard s.board.contains(n), s.unit(at: n) == nil else { continue }
                    let feature = s.board.feature(at: n)
                    if feature == .debris { continue }
                    // A planet hex can only be entered as the unit's whole move, from next to it.
                    if feature == .planet && depth > 1 { continue }
                    seen.insert(n)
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
        guard a.faction != d.faction else { return nil }
        // A unit that entered a planet this turn may not combat, unless it is a fighter unit.
        if s.enteredPlanet.contains(a.id) && a.type != .fighter { return nil }
        let r = a.position.distance(to: d.position)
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
        guard s.bonus == u.id || (s.ordered.contains(u.id) && !s.fought.contains(u.id)) else { return [] }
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

    private static func resolve(_ e0: Engagement, _ s: inout FleetState, _ ev: inout [FleetEvent]) {
        var e = e0
        guard let a = s.unit(e.attacker), let d = s.unit(e.defender),
              let n = attackDice(attacker: a, target: d, in: s) else { return }
        var faces: [DieFace] = []
        for _ in 0..<n { faces.append(DieFace.face(s.rng.rollDie())) }
        let r = score(faces: faces, attacker: a.shipClass, target: d.shipClass)
        var hits = r.hits
        var alerts = r.redAlerts
        // A unit already under a red alert marker takes further red alerts as hits.
        if d.redAlertMarker && hits > 0 {
            hits += alerts
            alerts = 0
        }
        ev.append(.attack(AttackReport(attacker: a.id, target: d.id, kind: e.kind,
                                       range: a.position.distance(to: d.position), dice: faces, hits: hits,
                                       blastsIgnored: r.blastsIgnored, stars: r.stars, redAlerts: alerts)))
        gain(&s, a.faction, r.stars, &ev)
        e.redAlerts = alerts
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
        if !canDisregard && !canEngineer && paths.count == 1 {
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
        if e.kind != .battleBack, !e.vacated,
           let d = s.unit(e.defender), let a = s.unit(e.attacker),
           s.starCount(d.faction) >= 2, attackDice(attacker: d, target: a, in: s) != nil {
            s.pending = .battleBack(e)
            return
        }
        if e.kind == .ordered, e.closeQuarters, e.vacated,
           let a = s.unit(e.attacker), a.type == .destroyer, !a.redAlertMarker,
           s.starCount(a.faction) >= 2, !s.stopped.contains(a.id), !s.pursued.contains(a.id),
           s.unit(at: e.defenderHex) == nil, s.board.feature(at: e.defenderHex) != .debris {
            s.pending = .pursuit(e)
            return
        }
        s.pending = nil
    }
}
