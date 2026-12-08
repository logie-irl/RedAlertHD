import XCTest
@testable import GameCore

/// French Army Expansion, the scenario book: church, bunker and stream terrain, medals counted
/// per unit, and the French tanks.
final class FrenchScenarioTests: XCTestCase {
    func inf(_ side: Side, _ c: Int, _ r: Int) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r)
    }

    func game(_ sc: ScenarioDefinition) -> GameState {
        GameEngine.newGame(scenario: sc, seed: 1, cards: allSectorsCard, combatCards: [])
    }

    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    func testChurchAndBunkerProtection() {
        let church = Terrain.church.rules
        XCTAssertEqual(church.ignoreSoldiersRanged, 1)
        XCTAssertEqual(church.ignoreFlagsRanged, 2)
        XCTAssertTrue(church.stopsMovement && church.blocksLOS)
        let bunker = Terrain.bunker.rules
        XCTAssertEqual(bunker.ignoreSoldiersRanged, 2)
        XCTAssertEqual(bunker.ignoreSoldiersClose, 1)
        XCTAssertGreaterThan(bunker.ignoreFlagsClose, 10, "every Flag")
        XCTAssertTrue(bunker.blocksLOS)
        XCTAssertEqual(ScenarioDefinition.legend["C"], .church)
        XCTAssertEqual(ScenarioDefinition.legend["S"], .stream)
    }

    func testAUnitInAStreamMayBattleButNotInACanal() throws {
        var rows = Array(repeating: "............", count: 11)
        rows[6] = "SSSSSS~~~~~~"
        var s = game(miniScenario([inf(.british, 2, 6), inf(.british, 8, 6), inf(.german, 2, 4), inf(.german, 8, 4)], rows: rows))
        try play(&s)
        let inStream = try XCTUnwrap(s.unit(1)), inCanal = try XCTUnwrap(s.unit(2))
        let a = try XCTUnwrap(s.unit(3)), b = try XCTUnwrap(s.unit(4))
        XCTAssertNotNil(GameEngine.preview(attacker: inStream, target: a, in: s), "a stream does not stop a unit battling")
        XCTAssertNil(GameEngine.preview(attacker: inCanal, target: b, in: s), "a canal does")
        XCTAssertTrue(Terrain.stream.isImpassable(for: .tank))
        XCTAssertFalse(Terrain.stream.isImpassable(for: .infantry))
    }

    func testMedalsCountedPerUnitInATrenchLine() throws {
        var sc = miniScenario([inf(.british, 2, 2), inf(.british, 5, 2), inf(.british, 8, 8), inf(.german, 0, 0)])
        sc.medalsToWin = 9
        let line = (0..<12).map { HexCoord($0, 2) }
        sc.medalObjectives = [MedalObjective(name: "Trench", hexes: line, side: .british, kind: .perUnit, timing: .startOfTurn)]
        var s = game(sc)
        XCTAssertEqual(s.medalCount(.british), 2, "two units in the line at the start of the turn")
        XCTAssertEqual(s.objectiveMedals(.british), 2)
        // One of them leaves: its medal goes at once.
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(2, 3)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 1)
        // A third unit that arrives only counts from the start of the next French turn.
        if let i = s.units.firstIndex(where: { $0.id == 3 }) { s.units[i].position = HexCoord(9, 2) }
        var events: [GameEvent] = []
        GameEngine.updateObjectives(&s, &events)
        XCTAssertEqual(s.medalCount(.british), 1)
        GameEngine.startOfTurn(&s, &events)
        XCTAssertEqual(s.medalCount(.british), 2)
        XCTAssertEqual(s.objectiveMedals(.british), 2)
    }

    func testFrenchTankSpecifications() throws {
        let schneider = TankModel.schneider.spec, chamond = TankModel.saintChamond.spec
        XCTAssertEqual([schneider.closeDice] + schneider.rangedDice, [3, 3, 2, 1])
        XCTAssertEqual([chamond.closeDice] + chamond.rangedDice, [4, 3, 2, 1, 1])
        for spec in [schneider, chamond] {
            XCTAssertEqual(spec.tokens, 1)
            XCTAssertTrue(spec.bogEveryHex)
            XCTAssertEqual(spec.recoveryDice, 0)
            XCTAssertTrue(spec.female, "may join a Machine Gun Barrage")
        }
        XCTAssertEqual(schneider.deadlyReach, 2)
        XCTAssertEqual(chamond.deadlyReach, 3)
        XCTAssertFalse(TankModel.schneider.isRhomboid)

        // A Saint-Chamond reaches 5 hexes; Deadly sides count at 2 and 3 only.
        var s = game(miniScenario([.tank(.saintChamond, side: .british, col: 5, row: 9), inf(.german, 5, 4), inf(.german, 7, 7), inf(.german, 0, 0)]))
        try play(&s)
        let tank = try XCTUnwrap(s.unit(1))
        XCTAssertEqual(tank.reach, 5)
        let far = try XCTUnwrap(GameEngine.preview(attacker: tank, target: try XCTUnwrap(s.unit(2)), in: s))
        XCTAssertEqual(far.dice, 1)
        XCTAssertFalse(far.deadlyHits)
        let near = try XCTUnwrap(GameEngine.preview(attacker: tank, target: try XCTUnwrap(s.unit(3)), in: s))
        XCTAssertEqual(near.dice, 2)
        XCTAssertTrue(near.deadlyHits)
    }

    // MARK: Engineer, Spotter and Forward Observer

    func testEngineersCutWireAsTheyEnterIt() throws {
        var sappers = inf(.british, 5, 8)
        sappers.specialist = .engineer
        var rows = Array(repeating: "............", count: 11)
        rows[7] = "wwwwwwwwwww."
        var s = game(miniScenario([sappers, inf(.german, 0, 0)], rows: rows))
        try play(&s)
        XCTAssertTrue(s.map.hasWire(HexCoord(5, 7)))
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
        XCTAssertFalse(s.map.hasWire(HexCoord(5, 7)), "the wire is gone, so the unit battles at full effect")
    }

    func testEngineersFortifyAHexForTwoHQ() throws {
        var sappers = inf(.british, 5, 8)
        sappers.specialist = .engineer
        var s = game(miniScenario([sappers, inf(.german, 0, 0)]))
        s.hq[.british] = 5
        try play(&s)
        let here = HexCoord(5, 8)
        XCTAssertTrue(GameEngine.fortifyHexes(for: 1, in: s).contains(here))
        XCTAssertGreaterThan(GameEngine.fortifyHexes(for: 1, in: s).count, 1, "adjacent hexes too")
        try GameEngine.apply(.fortify(unitID: 1, hex: here), to: &s)
        XCTAssertTrue(s.map.isFortified(here))
        XCTAssertEqual(s.hqCount(.british), 3)
        XCTAssertTrue(GameEngine.fortifyHexes(for: 1, in: s).isEmpty, "once a turn, in place of moving and battling")
        XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty)
    }

    func testEngineersDoNotDigNextToTheEnemy() throws {
        var sappers = inf(.british, 5, 8)
        sappers.specialist = .engineer
        var s = game(miniScenario([sappers, inf(.german, 5, 7)]))
        s.hq[.british] = 5
        try play(&s)
        XCTAssertTrue(GameEngine.fortifyHexes(for: 1, in: s).isEmpty)
    }

    func testSpotterRangeMarkerHelpsTheMortars() throws {
        var mortar = UnitPlacement(side: .british, kind: .mortar, col: 5, row: 9)
        mortar.specialist = .spotter
        var s = game(miniScenario([mortar, inf(.german, 5, 6)]))
        try play(&s)
        let m = try XCTUnwrap(s.unit(1)), t = try XCTUnwrap(s.unit(2))
        let plain = try XCTUnwrap(GameEngine.preview(attacker: m, target: t, in: s))
        XCTAssertFalse(plain.deadlyHits)
        s.rangeMarks = [2: t.position]
        let ranged = try XCTUnwrap(GameEngine.preview(attacker: m, target: t, in: s))
        XCTAssertEqual(ranged.dice, plain.dice + 1)
        XCTAssertTrue(ranged.deadlyHits)
        // The marker goes when the unit leaves the hex.
        if let i = s.units.firstIndex(where: { $0.id == 2 }) { s.units[i].position = HexCoord(5, 5) }
        XCTAssertFalse(s.isRanged(try XCTUnwrap(s.unit(2))))
    }

    func testForwardObserverSeesWithinFiveHexes() {
        var observer = inf(.british, 5, 8)
        observer.specialist = .spotter
        let s = game(miniScenario([observer, inf(.german, 5, 4), inf(.german, 5, 0)]))
        XCTAssertEqual(s.unit(1)?.specialist, .spotter, "a Spotter with infantry makes a Forward Observer")
        XCTAssertTrue(GameEngine.forwardObserverSees(HexCoord(5, 4), for: .british, in: s))
        XCTAssertFalse(GameEngine.forwardObserverSees(HexCoord(5, 0), for: .british, in: s), "too far")
        XCTAssertFalse(GameEngine.forwardObserverSees(HexCoord(4, 4), for: .british, in: s), "no enemy unit there")
    }

    func testEngineersJoinTanks() {
        XCTAssertTrue(Specialist.engineer.canJoin(.tank))
        XCTAssertTrue(Specialist.spotter.canJoin(.infantry))
        XCTAssertTrue(Specialist.spotter.canJoin(.mortar))
    }
}
