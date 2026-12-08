import XCTest
@testable import GameCore

/// Tanks Expansion, the rest of the book: Mark I and Whippet tanks, field artillery, waterways,
/// and the scenario rules its battles use (vacant and retained objectives, sudden death,
/// tank token medals, a stuck tank ordered every turn, a short opening hand, concealed tanks).
final class TankScenarioTests: XCTestCase {
    func inf(_ side: Side, _ c: Int, _ r: Int) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r)
    }

    func game(_ sc: ScenarioDefinition, seed: UInt64 = 1) -> GameState {
        GameEngine.newGame(scenario: sc, seed: seed, cards: allSectorsCard, combatCards: [])
    }

    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    func testEarlyAndLightTankSpecifications() {
        XCTAssertTrue(TankModel.markIMale.spec.bogEveryHex)
        XCTAssertEqual(TankModel.markIFemale.spec.recoveryDice, 0)
        XCTAssertEqual(TankModel.whippet.spec.moveAllowance, 3)
        XCTAssertEqual(TankModel.whippet.spec.closeDice, 3)
        XCTAssertEqual(TankModel.whippet.spec.recoveryDice, 2)
        XCTAssertFalse(TankModel.whippet.spec.male)
        XCTAssertEqual(TankModel.markIVMale.spec.moveAllowance, 2)
        XCTAssertEqual(TankModel.markIVMale.spec.closeDice, 4)
    }

    func testMarkOneRollsToBogOnItsFirstHex() {
        let s = game(miniScenario([.tank(.markIMale, side: .british, col: 5, row: 8), inf(.german, 0, 0)]))
        let open = HexCoord(5, 7)
        XCTAssertEqual(GameEngine.tankBogDice(step: 1, entering: open, takingGround: false, side: .british, in: s), 0)
        XCTAssertEqual(GameEngine.tankBogDice(step: 1, entering: open, takingGround: false, side: .british, in: s, everyHex: true), 1)
    }

    func testWhippetRollsThreeDiceInCloseCombat() throws {
        var s = game(miniScenario([.tank(.whippet, side: .british, col: 5, row: 8), inf(.german, 5, 7)]))
        try play(&s)
        let u = try XCTUnwrap(s.unit(1)), t = try XCTUnwrap(s.unit(2))
        XCTAssertEqual(GameEngine.preview(attacker: u, target: t, in: s)?.dice, 3)
    }

    func testFieldArtilleryNeedsNoLineOfSightAndReachesSevenHexes() throws {
        var gun = UnitPlacement(side: .british, kind: .fieldArtillery, col: 5, row: 9)
        gun.strength = nil
        var rows = Array(repeating: "............", count: 11)
        rows[6] = "ffffffffffff"
        var s = game(miniScenario([gun, inf(.german, 5, 2)], rows: rows))
        try play(&s)
        let u = try XCTUnwrap(s.unit(1)), t = try XCTUnwrap(s.unit(2))
        XCTAssertEqual(u.strength, 4)
        XCTAssertTrue(UnitKind.fieldArtillery.isSoldierUnit)
        XCTAssertEqual(u.position.distance(to: t.position), 7)
        XCTAssertEqual(GameEngine.preview(attacker: u, target: t, in: s)?.dice, 1, "over the wood, at its longest range")
    }

    func testTanksCannotFordButSoldiersCan() throws {
        var rows = Array(repeating: "............", count: 11)
        rows[7] = "~~~~~~+~~~~~"
        var s = game(miniScenario([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.british, 2, 8), inf(.german, 0, 0)], rows: rows))
        try play(&s)
        let tankMoves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertFalse(tankMoves.keys.contains { s.map.terrain(at: $0) == .waterway }, "a tank may not enter a ford")
        let footMoves = GameEngine.legalMoves(for: 2, in: s)
        XCTAssertTrue(footMoves.keys.contains { s.map.terrain(at: $0) == .waterway }, "infantry may ford")
        XCTAssertFalse(footMoves.keys.contains { $0.row < 7 }, "and must stop in the water")
        XCTAssertTrue(Terrain.footbridge.isImpassable(for: .tank))
        XCTAssertFalse(Terrain.bridge.isImpassable(for: .tank))
        XCTAssertTrue(Terrain.river.isImpassable(for: .infantry))
    }

    func testVacantObjectiveAndSuddenDeath() {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 1)])
        sc.medalsToWin = 6
        var wood = MedalObjective(name: "Wood", hexes: [HexCoord(5, 1), HexCoord(6, 1)], side: .british, kind: .vacant, timing: .startOfTurn, value: 0)
        wood.suddenDeath = true
        sc.medalObjectives = [wood]
        let held = game(sc)
        XCTAssertNil(held.winner, "a German unit is still in the wood")
        sc.units = [inf(.british, 5, 9), inf(.german, 0, 0)]
        let empty = game(sc)
        XCTAssertEqual(empty.winner, .british, "nobody left in the wood at the start of the British turn")
    }

    func testRetainedMedalStaysAfterTheUnitLeaves() throws {
        var sc = miniScenario([inf(.british, 5, 5), inf(.german, 0, 0)])
        sc.medalsToWin = 6
        sc.medalObjectives = [MedalObjective(name: "House", hexes: [HexCoord(5, 5)], side: .british, kind: .retained, timing: .startOfTurn)]
        var s = game(sc)
        XCTAssertEqual(s.medalCount(.british), 1, "taken at the start of the British turn")
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 6)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 1, "kept after leaving")
        // A German unit moving in takes it away.
        if let i = s.units.firstIndex(where: { $0.id == 2 }) { s.units[i].position = HexCoord(5, 5) }
        var events: [GameEvent] = []
        GameEngine.updateObjectives(&s, &events)
        XCTAssertEqual(s.medalCount(.british), 0)
    }

    func testTankTokenMedalsAndStuckTank() throws {
        var fray = UnitPlacement.tank(.markIVMale, side: .british, col: 5, row: 5)
        fray.tokens = 3
        fray.immobile = true
        fray.alwaysOrdered = true
        fray.tokenMedals = true
        var sc = miniScenario([fray, inf(.british, 0, 9), inf(.german, 5, 3)])
        sc.medalsToWin = 6
        var s = game(sc)
        XCTAssertEqual(s.unit(1)?.strength, 4, "three tokens and the model")
        XCTAssertEqual(s.unit(1)?.tank?.condition, .boggedDown)
        try play(&s)
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "it cannot move")
        XCTAssertFalse(GameEngine.canRecoverTank(1, in: s), "or be recovered")
        let u = try XCTUnwrap(s.unit(1)), t = try XCTUnwrap(s.unit(3))
        XCTAssertEqual(GameEngine.preview(attacker: u, target: t, in: s)?.dice, 2, "range 2 is 3 dice, less 1 for being bogged")
        var events: [GameEvent] = []
        GameEngine.inflict(1, 2, by: .german, &s, &events)
        XCTAssertEqual(s.medalCount(.german), 2, "a medal for each token")
    }

    func testOpeningHandBuildsUpToTheFullHand() throws {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 1)])
        sc.british = SideAssets(commandCards: 4, combatCards: 0, hq: 0, artillery: 0)
        var german = SideAssets(commandCards: 4, combatCards: 0, hq: 0, artillery: 0)
        german.openingHand = 2
        sc.german = german
        var s = game(sc)
        XCTAssertEqual(s.hand(.german).count, 2)
        XCTAssertEqual(s.hand(.british).count, 4)
        try play(&s); try GameEngine.apply(.endTurn, to: &s)
        try play(&s); try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 3, "two drawn after the first turn")
        try play(&s); try GameEngine.apply(.endTurn, to: &s)
        try play(&s); try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 4)
    }

    func testConcealedTanksCannotBeTargetedUntilSpotted() throws {
        var sc = miniScenario([inf(.british, 5, 6), .tank(.markIVMale, side: .german, col: 5, row: 3)])
        sc.concealedTanks = .german
        var s = game(sc)
        try play(&s)
        var u = try XCTUnwrap(s.unit(1))
        let t = try XCTUnwrap(s.unit(2))
        XCTAssertNil(GameEngine.preview(attacker: u, target: t, in: s), "hidden at range 3")
        if let i = s.units.firstIndex(where: { $0.id == 1 }) { s.units[i].position = HexCoord(5, 4) }
        u = try XCTUnwrap(s.unit(1))
        XCTAssertNotNil(GameEngine.preview(attacker: u, target: t, in: s), "a British unit beside it gives it away")
    }
}
