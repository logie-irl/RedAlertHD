import XCTest
@testable import FleetCore

final class FleetCoreTests: XCTestCase {

    private func game(_ units: [UnitPlacement], features: [FeaturePlacement] = [],
                      first: Faction = .confederation, seed: UInt64 = 1) -> FleetState {
        let sc = FleetScenario(id: "test", name: "Test", briefing: "", victoryPoints: 99,
                               firstPlayer: first, features: features, units: units)
        return FleetEngine.newGame(scenario: sc, seed: seed)
    }

    // MARK: Board

    func testBoardIsThirteenByElevenWithShortRows() {
        let b = Board()
        XCTAssertTrue(b.contains(Hex(12, 0)))
        XCTAssertTrue(b.contains(Hex(11, 1)))
        XCTAssertFalse(b.contains(Hex(12, 1)))
        XCTAssertFalse(b.contains(Hex(0, 11)))
        XCTAssertEqual(b.allHexes.count, 6 * 13 + 5 * 12)
        XCTAssertEqual(b.baselineRow(for: .commonwealth), 0)
        XCTAssertEqual(b.baselineRow(for: .confederation), 10)
    }

    func testSectorLinesCutThroughHexesOnFullRows() {
        let b = Board()
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(4, 0)), [.left, .centre])
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(8, 10)), [.centre, .right])
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(3, 1)), [.left])
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(4, 1)), [.centre])
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(7, 1)), [.centre])
        XCTAssertEqual(b.sectorsFromBottom(of: Hex(8, 1)), [.right])
        // The player along the top edge sees the board the other way round.
        XCTAssertEqual(b.sectors(of: Hex(0, 0), for: .commonwealth), [.right])
        XCTAssertEqual(b.sectors(of: Hex(0, 0), for: .confederation), [.left])
    }

    func testDistancesAndNeighbours() {
        XCTAssertEqual(Hex(6, 8).distance(to: Hex(6, 4)), 4)
        XCTAssertEqual(Hex(6, 8).distance(to: Hex(6, 5)), 3)
        XCTAssertTrue(Hex(6, 5).neighbors().contains(Hex(6, 4)))
        XCTAssertTrue(Hex(6, 7).neighbors().contains(Hex(6, 6)))
        XCTAssertEqual(Hex(3, 3).neighbors().count, 6)
    }

    // MARK: Ships and dice

    func testShipTablesMatchTheUnitChart() {
        let cruiser = FleetUnit(id: 1, faction: .commonwealth, type: .cruiser, at: Hex(0, 0))
        XCTAssertEqual(cruiser.ships, 3)
        XCTAssertEqual(cruiser.dice(atRange: 1), 3)
        XCTAssertEqual(cruiser.dice(atRange: 3), 2)
        XCTAssertEqual(cruiser.dice(atRange: 4), 1)
        XCTAssertNil(cruiser.dice(atRange: 5))
        XCTAssertEqual(cruiser.victoryPoints, 3)
        XCTAssertEqual(cruiser.cost, 11)

        let heavy = FleetUnit(id: 2, faction: .commonwealth, type: .battleship, heavy: true, at: Hex(1, 0))
        XCTAssertEqual(heavy.ships, 4)
        XCTAssertEqual(heavy.victoryPoints, 7)
        XCTAssertEqual(heavy.cost, 23)

        let fighter = FleetUnit(id: 3, faction: .commonwealth, type: .fighter, at: Hex(2, 0))
        XCTAssertEqual(fighter.dice(atRange: 2), 1)
        XCTAssertNil(fighter.dice(atRange: 3))
        XCTAssertEqual(fighter.type.movement, 4)

        var flagship = FleetUnit(id: 4, faction: .commonwealth, type: .flagship, at: Hex(3, 0))
        XCTAssertEqual(flagship.ships, 4)
        XCTAssertEqual(flagship.capFighters, 3)
        XCTAssertEqual(flagship.dice(atRange: 1), 5, "2 dice plus one per cap fighter at close quarters")
        XCTAssertEqual(flagship.dice(atRange: 2), 3)
        flagship.ships = 2
        XCTAssertEqual(flagship.dice(atRange: 1), 3)
        XCTAssertEqual(flagship.victoryPoints, 8)
    }

    func testShieldsAndManoeuvre() {
        let a = FleetEngine.score(faces: [.blast, .blast, .capital, .star, .redAlert], attacker: .fighter, target: .capital)
        XCTAssertEqual(a.hits, 1)
        XCTAssertEqual(a.blastsIgnored, 2)
        XCTAssertEqual(a.stars, 1)
        XCTAssertEqual(a.redAlerts, 1)
        XCTAssertEqual(FleetEngine.score(faces: [.blast, .blast], attacker: .strike, target: .capital).hits, 1)
        XCTAssertEqual(FleetEngine.score(faces: [.blast, .fighter], attacker: .capital, target: .fighter).hits, 1)
        XCTAssertEqual(FleetEngine.score(faces: [.blast, .strike, .capital], attacker: .strike, target: .strike).hits, 2)
        XCTAssertEqual(FleetEngine.score(faces: [.blast], attacker: .capital, target: .capital).hits, 1)
    }

    func testDeckBuiltSoFar() {
        let deck = CommandDeck.standard()
        XCTAssertEqual(deck.count, 60)
        XCTAssertEqual(Set(deck.map { $0.id }).count, 60)
        let combat = CombatDeck.standard()
        XCTAssertEqual(combat.count, 46, "all but Phase Interception, Boarding Party and Fighter Swarm")
        XCTAssertEqual(CombatKind.ambush.starCost, 5)
        XCTAssertEqual(combat.filter { $0.kind == .battleFury }.count, 4)
        XCTAssertEqual(CombatKind.improvedLogistics.starCost, 0)
        XCTAssertEqual(CombatKind.battleFury.starCost, 3)
        XCTAssertEqual(deck.filter { $0.kind == .echelonRight }.count, 4)
        XCTAssertEqual(deck.filter { $0.kind == .echelonLeft }.count, 1)
    }

    // MARK: Line of sight

    func testLineOfSightBlockedByWhatLiesBetween() {
        let clear = game([UnitPlacement(.confederation, .cruiser, 2, 6), UnitPlacement(.commonwealth, .cruiser, 6, 6)])
        XCTAssertTrue(FleetEngine.lineOfSight(from: Hex(2, 6), to: Hex(6, 6), in: clear))
        let blocked = game([UnitPlacement(.confederation, .cruiser, 2, 6), UnitPlacement(.commonwealth, .cruiser, 6, 6),
                            UnitPlacement(.confederation, .fighter, 4, 6)])
        XCTAssertFalse(FleetEngine.lineOfSight(from: Hex(2, 6), to: Hex(6, 6), in: blocked))
    }

    func testLineAlongAnEdgeNeedsBothSidesBlocked() {
        // From (3,4) straight down to (3,6) the line runs between (2,5) and (3,5).
        let oneSide = game([UnitPlacement(.confederation, .cruiser, 0, 10)], features: [FeaturePlacement(2, 5, .asteroid)])
        XCTAssertTrue(FleetEngine.lineOfSight(from: Hex(3, 4), to: Hex(3, 6), in: oneSide))
        let otherSide = game([UnitPlacement(.confederation, .cruiser, 0, 10)], features: [FeaturePlacement(3, 5, .asteroid)])
        XCTAssertTrue(FleetEngine.lineOfSight(from: Hex(3, 4), to: Hex(3, 6), in: otherSide))
        let both = game([UnitPlacement(.confederation, .cruiser, 0, 10)],
                        features: [FeaturePlacement(2, 5, .asteroid), FeaturePlacement(3, 5, .asteroid)])
        XCTAssertFalse(FleetEngine.lineOfSight(from: Hex(3, 4), to: Hex(3, 6), in: both))
    }

    // MARK: Movement

    func testFighterMovesFourAndDestroyerWarpsOnlyIntoContact() {
        var s = game([UnitPlacement(.confederation, .fighter, 6, 8), UnitPlacement(.commonwealth, .cruiser, 0, 0)])
        let fighter = s.units[0]
        let far = FleetEngine.reach(of: fighter, fullImpulse: false, in: s)
        XCTAssertNotNil(far[Hex(6, 4)])
        XCTAssertNil(far[Hex(6, 3)])
        XCTAssertNotNil(FleetEngine.reach(of: fighter, fullImpulse: true, in: s)[Hex(6, 3)], "full impulse adds a hex")

        s = game([UnitPlacement(.confederation, .destroyer, 6, 8), UnitPlacement(.commonwealth, .cruiser, 0, 0)])
        XCTAssertNil(FleetEngine.reach(of: s.units[0], fullImpulse: false, in: s)[Hex(6, 5)], "no enemy to warp into")

        s = game([UnitPlacement(.confederation, .destroyer, 6, 8), UnitPlacement(.commonwealth, .cruiser, 6, 4)])
        let warp = FleetEngine.reach(of: s.units[0], fullImpulse: false, in: s)
        XCTAssertNotNil(warp[Hex(6, 5)], "three hexes, ending beside the enemy")
        XCTAssertNil(FleetEngine.reach(of: s.units[0], fullImpulse: true, in: s)[Hex(5, 4)], "full impulse does not add to a warp")
    }

    func testAsteroidsStopAMoveAndPlanetsAreEnteredFromNextDoor() {
        var s = game([UnitPlacement(.confederation, .fighter, 6, 8), UnitPlacement(.commonwealth, .cruiser, 0, 0)],
                     features: [FeaturePlacement(6, 7, .asteroid), FeaturePlacement(6, 6, .planet), FeaturePlacement(5, 8, .debris)])
        var r = FleetEngine.reach(of: s.units[0], fullImpulse: false, in: s)
        XCTAssertEqual(r[Hex(6, 7)]?.count, 1)
        XCTAssertNil(r[Hex(6, 6)], "a planet two hexes away cannot be entered this turn")
        XCTAssertNil(r[Hex(5, 8)], "debris is impassable")

        s = game([UnitPlacement(.confederation, .fighter, 6, 7), UnitPlacement(.commonwealth, .cruiser, 0, 0)],
                 features: [FeaturePlacement(6, 6, .planet)])
        r = FleetEngine.reach(of: s.units[0], fullImpulse: false, in: s)
        XCTAssertEqual(r[Hex(6, 6)]?.count, 1)
    }

    // MARK: Orders

    func testUnitsOnASectorLineCountForEitherSector() {
        var s = game([UnitPlacement(.confederation, .cruiser, 4, 10), UnitPlacement(.confederation, .cruiser, 5, 10),
                      UnitPlacement(.confederation, .cruiser, 6, 10), UnitPlacement(.commonwealth, .cruiser, 0, 0)])
        let ids = s.units.filter { $0.faction == .confederation }.map { $0.id }
        s.phase = .order
        s.played = CommandCard(id: "t1", kind: .probeCentre)
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1]], in: s))
        XCTAssertFalse(FleetEngine.canOrder(ids, in: s), "Probe orders two")
        s.played = CommandCard(id: "t2", kind: .echelonLeft)
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1]], in: s), "the unit on the line counts as left wing")
        XCTAssertFalse(FleetEngine.canOrder([ids[1], ids[2]], in: s), "only one centre order")
        s.played = CommandCard(id: "t3", kind: .orderFighter)
        s.orderCount = 5
        XCTAssertTrue(FleetEngine.canOrder([ids[0]], in: s), "no fighters: any one unit")
        XCTAssertFalse(FleetEngine.canOrder([ids[0], ids[1]], in: s))
        s.played = CommandCard(id: "t4", kind: .orderStrike)
        s.orderCount = 2
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1]], in: s))
        XCTAssertFalse(FleetEngine.canOrder(ids, in: s), "as many as the cards held")
    }

    // MARK: Tactic cards

    func testTacticCardsOrderTheRightGroups() {
        // Three Confederation cruisers in a row, a fourth apart, a flagship beside the row, and
        // one Commonwealth cruiser touching the end of the row.
        var s = game([UnitPlacement(.confederation, .cruiser, 4, 8), UnitPlacement(.confederation, .cruiser, 5, 8),
                      UnitPlacement(.confederation, .cruiser, 6, 8), UnitPlacement(.confederation, .cruiser, 10, 8),
                      UnitPlacement(.confederation, .flagship, 3, 8), UnitPlacement(.commonwealth, .cruiser, 7, 8)])
        let ids = s.units.map { $0.id }
        s.phase = .order
        s.played = CommandCard(id: "t1", kind: .battleLine)
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1], ids[2]], in: s))
        XCTAssertFalse(FleetEngine.canOrder([ids[0], ids[3]], in: s), "not joined")
        s.played = CommandCard(id: "t2", kind: .commandVessel)
        XCTAssertTrue(FleetEngine.canOrder([ids[4], ids[0], ids[1]], in: s))
        XCTAssertFalse(FleetEngine.canOrder([ids[4], ids[3]], in: s), "not joined to the flagship")
        s.played = CommandCard(id: "t3", kind: .pointBlank)
        XCTAssertTrue(FleetEngine.canOrder([ids[2]], in: s), "beside the enemy")
        XCTAssertFalse(FleetEngine.canOrder([ids[0]], in: s))
        s.played = CommandCard(id: "t4", kind: .lightUpTheStars)
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1], ids[3]], in: s))
        XCTAssertFalse(FleetEngine.canOrder([ids[2]], in: s), "beside the enemy")
        s.played = CommandCard(id: "t5", kind: .directFromStarBase)
        s.stars["confederation"] = 2
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[1]], in: s))
        XCTAssertFalse(FleetEngine.canOrder([ids[0], ids[1], ids[2]], in: s), "a star a unit")
        s.played = CommandCard(id: "t6", kind: .imInCommand)
        s.allowance = ["strike": 1, "any": 1]
        XCTAssertTrue(FleetEngine.canOrder([ids[0], ids[4]], in: s), "one strike order, one for any unit")
        XCTAssertFalse(FleetEngine.canOrder([ids[0], ids[1], ids[4]], in: s))
    }

    func testCardsThatChangeMovementAndCombat() {
        var s = game([UnitPlacement(.confederation, .cruiser, 6, 8), UnitPlacement(.confederation, .fighter, 6, 7),
                      UnitPlacement(.commonwealth, .cruiser, 6, 4)])
        let cruiser = s.units[0], enemy = s.units[2]
        s.phase = .action
        s.ordered = [cruiser.id]
        s.played = CommandCard(id: "t1", kind: .warpCharge)
        XCTAssertEqual(FleetEngine.rules(for: cruiser, in: s).moveSet, 3)
        XCTAssertNotNil(FleetEngine.reach(of: cruiser, fullImpulse: false, in: s)[Hex(5, 5)], "three hexes under Warp Charge")
        XCTAssertFalse(FleetEngine.fullImpulseUseful(cruiser, in: s))
        XCTAssertNil(FleetEngine.attackDice(attacker: cruiser, target: enemy, in: s), "no ranged combat under Warp Charge")
        s.played = CommandCard(id: "t2", kind: .lightSpeed)
        XCTAssertNotNil(FleetEngine.reach(of: cruiser, fullImpulse: false, in: s)[Hex(6, 6)], "through the friendly fighter")
        XCTAssertNil(FleetEngine.reach(of: cruiser, fullImpulse: false, in: s)[Hex(6, 7)], "but not onto it")
        s.played = CommandCard(id: "t3", kind: .pointBlank)
        XCTAssertTrue(FleetEngine.reach(of: cruiser, fullImpulse: false, in: s).isEmpty, "units hold position")
        s.played = CommandCard(id: "t4", kind: .probeCentre)
        XCTAssertEqual(FleetEngine.attackDice(attacker: cruiser, target: enemy, in: s), 1, "four hexes: 1 die")
        s.played = CommandCard(id: "t5", kind: .lightUpTheStars)
        XCTAssertTrue(FleetEngine.canAttack(cruiser, in: s))
        s.fought = [cruiser.id]
        XCTAssertTrue(FleetEngine.canAttack(cruiser, in: s), "a second volley")
        s.fought = [cruiser.id, cruiser.id]
        XCTAssertFalse(FleetEngine.canAttack(cruiser, in: s))
    }

    func testCounterAttackCopiesTheLastCardWithWingsSwapped() throws {
        var s = game([UnitPlacement(.confederation, .cruiser, 1, 10), UnitPlacement(.confederation, .cruiser, 11, 10),
                      UnitPlacement(.commonwealth, .cruiser, 6, 0)])
        let left = s.units[0], right = s.units[1]
        s.hands["confederation"] = [CommandCard(id: "ca", kind: .counterAttack)]
        s.lastCommand["commonwealth"] = .probeLeft
        try FleetEngine.apply(.playCard("ca"), to: &s)
        XCTAssertEqual(s.kindInPlay, .probeLeft)
        XCTAssertTrue(FleetEngine.canOrder([right.id], in: s), "their left wing card becomes a right wing card")
        XCTAssertFalse(FleetEngine.canOrder([left.id], in: s))
    }

    // MARK: Combat cards

    func testCombatCardsWithTheCommandCard() throws {
        var s = game([UnitPlacement(.confederation, .cruiser, 1, 10), UnitPlacement(.confederation, .battleship, 11, 10),
                      UnitPlacement(.commonwealth, .cruiser, 6, 0)])
        let cruiser = s.units[0], battleship = s.units[1]
        s.hands["confederation"] = [CommandCard(id: "p", kind: .probeLeft)]
        s.combatHands["confederation"] = [CombatCard(id: "ob", kind: .orderBattleship), CombatCard(id: "il", kind: .improvedLogistics)]
        try FleetEngine.apply(.playCard("p"), to: &s)
        XCTAssertFalse(FleetEngine.canOrder([cruiser.id, battleship.id], in: s), "the battleship is on the other wing")
        let before = s.starCount(.confederation)
        try FleetEngine.apply(.playCombat(card: "ob", unit: nil), to: &s)
        XCTAssertEqual(s.starCount(.confederation), before - 1)
        XCTAssertTrue(FleetEngine.canOrder([cruiser.id, battleship.id], in: s))
        XCTAssertThrowsError(try FleetEngine.apply(.playCombat(card: "il", unit: nil), to: &s), "one combat card a turn")
        try FleetEngine.apply(.order([cruiser.id, battleship.id]), to: &s)
        XCTAssertEqual(s.extraOrdered, [battleship.id])
        let stars = s.starCount(.confederation)
        try FleetEngine.apply(.endTurnWith(drawCombat: true, discard: nil), to: &s)
        XCTAssertEqual(s.starCount(.confederation), stars + 1, "one star and a combat card")
        XCTAssertEqual(s.combatHand(.confederation).count, 2)
        XCTAssertTrue(s.combatPlayed.isEmpty)
        XCTAssertEqual(s.active, .commonwealth)
    }

    func testImprovedLogisticsPaysFiveStars() throws {
        var s = game([UnitPlacement(.confederation, .cruiser, 1, 10), UnitPlacement(.commonwealth, .cruiser, 6, 0)])
        s.hands["confederation"] = [CommandCard(id: "p", kind: .probeLeft)]
        s.combatHands["confederation"] = [CombatCard(id: "il", kind: .improvedLogistics)]
        try FleetEngine.apply(.playCard("p"), to: &s)
        let before = s.starCount(.confederation)
        try FleetEngine.apply(.playCombat(card: "il", unit: nil), to: &s)
        XCTAssertEqual(s.starCount(.confederation), before + 5)
        XCTAssertEqual(s.starCount(.commonwealth) + s.starCount(.confederation) + s.pool, 36)
    }

    // MARK: Reaction cards

    /// A Confederation cruiser beside a Commonwealth cruiser, ordered and ready to attack it.
    private func duel(_ cards: [CombatCard], command: [CommandCard] = []) throws -> (FleetState, Int, Int) {
        var s = game([UnitPlacement(.confederation, .cruiser, 6, 6), UnitPlacement(.commonwealth, .cruiser, 6, 5),
                      UnitPlacement(.commonwealth, .fighter, 0, 0)])
        let mine = s.units[0].id, theirs = s.units[1].id
        s.hands["confederation"] = [CommandCard(id: "p", kind: .probeCentre)]
        s.hands["commonwealth"] = command
        s.combatHands["commonwealth"] = cards
        s.stars["commonwealth"] = 6
        s.pool = 36 - 6 - s.starCount(.confederation)
        try FleetEngine.apply(.playCard("p"), to: &s)
        if s.pending != nil { try FleetEngine.apply(.pass, to: &s) }
        try FleetEngine.apply(.order([mine]), to: &s)
        return (s, mine, theirs)
    }

    func testAmbushLetsTheTargetBattleFirst() throws {
        var (s, mine, theirs) = try duel([CombatCard(id: "amb", kind: .ambush)])
        try FleetEngine.apply(.attack(unit: mine, target: theirs), to: &s)
        guard case .declared(let e)? = s.pending else { return XCTFail("the target's owner should be asked first") }
        XCTAssertEqual(s.respondent, .commonwealth)
        XCTAssertEqual(FleetEngine.reactionCards(to: e, in: s).map { $0.id }, ["amb"])
        let events = try FleetEngine.apply(.react("amb"), to: &s)
        XCTAssertEqual(s.starCount(.commonwealth), 1, "Ambush costs 5")
        let first = events.compactMap { ev -> AttackReport? in if case .attack(let r) = ev { return r } else { return nil } }.first
        XCTAssertEqual(first?.attacker, theirs, "the ambusher rolls first")
        XCTAssertEqual(first?.dice.count, 4, "3 dice at close quarters plus 1")
        XCTAssertEqual(first?.kind, .first)
    }

    func testPassingLetsTheAttackGoAhead() throws {
        var (s, mine, theirs) = try duel([CombatCard(id: "amb", kind: .ambush)])
        try FleetEngine.apply(.attack(unit: mine, target: theirs), to: &s)
        let events = try FleetEngine.apply(.pass, to: &s)
        let first = events.compactMap { ev -> AttackReport? in if case .attack(let r) = ev { return r } else { return nil } }.first
        XCTAssertEqual(first?.attacker, mine)
        XCTAssertEqual(first?.dice.count, 3)
        XCTAssertNil(s.suspended)
    }

    func testFirstStrikeIsHeldAndReplaced() throws {
        var (s, mine, theirs) = try duel([], command: [CommandCard(id: "fs", kind: .firstStrike)])
        XCTAssertThrowsError(try FleetEngine.apply(.playCard("fs"), to: &s))
        try FleetEngine.apply(.attack(unit: mine, target: theirs), to: &s)
        guard case .declared? = s.pending else { return XCTFail("First Strike should be offered") }
        try FleetEngine.apply(.react("fs"), to: &s)
        XCTAssertTrue(s.hand(.commonwealth).isEmpty)
        XCTAssertEqual(s.replacements, ["commonwealth"])
    }

    func testWarpEscapeAndCloak() throws {
        var (s, mine, theirs) = try duel([CombatCard(id: "we", kind: .warpEscape)])
        try FleetEngine.apply(.attack(unit: mine, target: theirs), to: &s)
        guard case .declared? = s.pending, let target = s.unit(theirs) else { return XCTFail("Warp Escape should be offered") }
        let exits = FleetEngine.escapeHexes(for: target, in: s)
        XCTAssertTrue(exits.contains(Hex(6, 0)))
        XCTAssertFalse(exits.contains(Hex(0, 0)), "occupied, and on the other wing")
        try FleetEngine.apply(.escape(card: "we", to: Hex(6, 0)), to: &s)
        XCTAssertEqual(s.unit(theirs)?.position, Hex(6, 0))
        XCTAssertNil(s.pending)
        XCTAssertFalse(FleetEngine.canAttack(s.unit(mine)!, in: s), "the attacker's combat is spent")

        // A cloaked unit cannot start a combat, and an attack on it rolls one die.
        var t = game([UnitPlacement(.confederation, .cruiser, 6, 6), UnitPlacement(.commonwealth, .cruiser, 6, 5)])
        t.phase = .action
        t.ordered = [t.units[0].id]
        t.played = CommandCard(id: "p", kind: .probeCentre)
        t.units[0].cloaked = true
        XCTAssertNil(FleetEngine.attackDice(attacker: t.units[0], target: t.units[1], in: t))
        XCTAssertNotNil(FleetEngine.reach(of: t.units[0], fullImpulse: false, in: t)[Hex(6, 3)], "four hexes, through the enemy")
        t.units[0].cloaked = false
        t.units[1].cloaked = true
        let events = try FleetEngine.apply(.attack(unit: t.units[0].id, target: t.units[1].id), to: &t)
        let report = events.compactMap { ev -> AttackReport? in if case .attack(let r) = ev { return r } else { return nil } }.first
        XCTAssertEqual(report?.dice.count, 1)
    }

    // MARK: Red alerts

    func testRetirePathsRunTowardTheBaseline() {
        let s = game([UnitPlacement(.confederation, .cruiser, 6, 9), UnitPlacement(.confederation, .cruiser, 2, 10),
                      UnitPlacement(.commonwealth, .cruiser, 6, 2)])
        let nearEdge = s.units[0], onEdge = s.units[1], top = s.units[2]
        let short = FleetEngine.retirePaths(for: nearEdge, steps: 2, in: s)
        XCTAssertEqual(short.count, 2)
        XCTAssertTrue(short.allSatisfy { $0.count == 1 && $0[0].row == 10 }, "only one row left to retire onto")
        XCTAssertEqual(FleetEngine.retirePaths(for: onEdge, steps: 2, in: s), [[]], "nowhere to go from the baseline")
        let up = FleetEngine.retirePaths(for: top, steps: 2, in: s)
        XCTAssertFalse(up.isEmpty)
        XCTAssertTrue(up.allSatisfy { $0.count == 2 && $0[1].row == 0 })
    }

    func testFlagshipLosesCapFightersBeforeItCanBeDestroyed() {
        var s = game([UnitPlacement(.confederation, .flagship, 6, 10), UnitPlacement(.confederation, .cruiser, 2, 10),
                      UnitPlacement(.commonwealth, .cruiser, 6, 0)])
        let id = s.units[0].id
        var ev: [FleetEvent] = []
        var out = FleetEngine.applyHits(2, to: id, &s, &ev)
        XCTAssertEqual(out.lost, 2)
        XCTAssertFalse(out.destroyed)
        XCTAssertEqual(s.unit(id)?.capFighters, 1)
        out = FleetEngine.applyHits(1, to: id, &s, &ev)
        XCTAssertFalse(out.destroyed)
        XCTAssertEqual(s.unit(id)?.ships, 1)
        ev = []
        out = FleetEngine.applyHits(1, to: id, &s, &ev)
        let confirmed = ev.contains { if case .confirmRoll = $0 { return true } else { return false } }
        XCTAssertTrue(confirmed, "a hit on a bare flagship is rolled again")
        XCTAssertEqual(out.destroyed, s.unit(id) == nil)
        if out.destroyed {
            XCTAssertEqual(s.score(.commonwealth), 8)
            XCTAssertEqual(s.board.feature(at: Hex(6, 10)), .debris)
        }
    }

    // MARK: Whole games

    func testDemonstrationSetsUpEighteenUnits() {
        let s = FleetEngine.newGame(scenario: .demonstration, seed: 3)
        XCTAssertEqual(s.units.count, 18)
        XCTAssertEqual(s.units(of: .commonwealth).count, 9)
        XCTAssertEqual(s.hand(.commonwealth).count, 5)
        XCTAssertEqual(s.hand(.confederation).count, 5)
        XCTAssertEqual(s.starCount(.commonwealth) + s.starCount(.confederation) + s.pool, 36)
        XCTAssertTrue(s.units.allSatisfy { s.board.feature(at: $0.position) == nil })
        XCTAssertEqual(s.active, .confederation)
    }

    func testComputerPlaysWholeGamesByTheRules() {
        for seed in 1...6 {
            var s = FleetEngine.newGame(scenario: .demonstration, seed: UInt64(seed))
            var steps = 0
            while s.winner == nil && steps < 20000 {
                guard let c = FleetAI.nextCommand(in: s) else { break }
                do {
                    try FleetEngine.apply(c, to: &s)
                } catch {
                    XCTFail("seed \(seed) step \(steps): \(c) refused: \(error)")
                    return
                }
                steps += 1
                let positions = s.units.map { $0.position }
                XCTAssertEqual(Set(positions).count, positions.count, "seed \(seed): two units on one hex")
                XCTAssertTrue(s.units.allSatisfy { s.board.contains($0.position) && s.board.feature(at: $0.position) != .debris })
                XCTAssertTrue(s.units.allSatisfy { $0.ships >= 1 && $0.ships <= $0.startingShips })
                if s.winner == nil && s.pending == nil {
                    XCTAssertNil(s.suspended, "seed \(seed): an attack left waiting with nothing pending")
                }
                XCTAssertEqual(s.starCount(.commonwealth) + s.starCount(.confederation) + s.pool, 36, "seed \(seed): stars are conserved")
            }
            XCTAssertNotNil(s.winner, "seed \(seed): no winner after \(steps) commands, turn \(s.turn)")
            print("FLEET seed \(seed): \(s.winner?.rawValue ?? "none") wins on turn \(s.turn), \(s.score(.commonwealth))-\(s.score(.confederation)) points, \(steps) commands")
        }
    }

    func testReplayingTheCommandsRebuildsTheGame() throws {
        var s = FleetEngine.newGame(scenario: .demonstration, seed: 11)
        var steps = 0
        while s.winner == nil && steps < 400, let c = FleetAI.nextCommand(in: s) {
            try FleetEngine.apply(c, to: &s)
            steps += 1
        }
        var r = FleetEngine.newGame(scenario: .demonstration, seed: 11)
        for c in s.history { try FleetEngine.apply(c, to: &r) }
        XCTAssertEqual(r.units, s.units)
        XCTAssertEqual(r.turn, s.turn)
        XCTAssertEqual(r.points, s.points)
        XCTAssertEqual(r.stars, s.stars)
        XCTAssertEqual(r.hand(.commonwealth), s.hand(.commonwealth))

        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(FleetState.self, from: data)
        XCTAssertEqual(back.units, s.units)
        XCTAssertEqual(back.board, s.board)
        XCTAssertEqual(back.pending, s.pending)
        XCTAssertEqual(back.history, s.history)
    }

    func testRefusedCommandsLeaveTheGameUntouched() {
        var s = FleetEngine.newGame(scenario: .demonstration, seed: 5)
        let before = s.units
        XCTAssertThrowsError(try FleetEngine.apply(.endTurn, to: &s), "a card must be played first")
        XCTAssertThrowsError(try FleetEngine.apply(.playCard("no-such-card"), to: &s))
        XCTAssertThrowsError(try FleetEngine.apply(.battleBack(true), to: &s))
        XCTAssertEqual(s.units, before)
        XCTAssertTrue(s.history.isEmpty)
        XCTAssertEqual(s.phase, .playCard)
    }
}
