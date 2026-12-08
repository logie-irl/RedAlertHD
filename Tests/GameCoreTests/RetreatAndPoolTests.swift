import XCTest
@testable import GameCore

/// The owner's choice between two retreat hexes, and the 30-token HQ pool.
final class RetreatAndPoolTests: XCTestCase {
    func inf(_ side: Side, _ c: Int, _ r: Int) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r)
    }

    func game(_ units: [UnitPlacement]) -> GameState {
        GameEngine.newGame(scenario: miniScenario(units), seed: 1, cards: allSectorsCard, combatCards: [])
    }

    func testOwnerMayTakeTheOtherRetreatHex() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 4)])
        var events: [GameEvent] = []
        GameEngine.applyRetreats(2, flags: 1, by: .british, &s, &events)
        let first = try XCTUnwrap(s.unit(2)).position
        XCTAssertNotEqual(first, HexCoord(5, 4), "it fell back one hex")
        let choice = try XCTUnwrap(s.retreatChoice, "two hexes were open behind it")
        XCTAssertEqual(choice.unitID, 2)
        XCTAssertNotEqual(choice.to, first)
        XCTAssertEqual(choice.to.row, first.row)
        try GameEngine.apply(.switchRetreat, to: &s)
        XCTAssertEqual(s.unit(2)?.position, choice.to)
        XCTAssertNil(s.retreatChoice)
        XCTAssertThrowsError(try GameEngine.apply(.switchRetreat, to: &s), "only once")
    }

    func testRetreatChoiceLapsesWithTheNextCommand() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 4)])
        var events: [GameEvent] = []
        GameEngine.applyRetreats(2, flags: 1, by: .british, &s, &events)
        XCTAssertNotNil(s.retreatChoice)
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
        XCTAssertNil(s.retreatChoice)
    }

    func testNoChoiceWhenOnlyOneHexIsOpen() {
        // A second German unit stands on one of the two hexes behind the first.
        var s = game([inf(.british, 5, 9), inf(.german, 5, 4), inf(.german, 5, 3)])
        var events: [GameEvent] = []
        GameEngine.applyRetreats(2, flags: 1, by: .british, &s, &events)
        XCTAssertNil(s.retreatChoice)
    }

    func testTheHQPoolHoldsThirtyTokens() {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 1)])
        s.hq = [.british: 20, .german: 8]
        XCTAssertEqual(GameEngine.gainHQ(.german, 4, &s), 2, "only two tokens were left in the pool")
        XCTAssertEqual(s.hqCount(.german), 10)
        XCTAssertEqual(GameEngine.gainHQ(.british, 3, &s), 0, "the pool is empty")
        XCTAssertEqual(s.hqCount(.british), 20)
    }

    func testABarragingGunDrivenBackMayNotBattleAgain() throws {
        var s = game([UnitPlacement(side: .british, kind: .machineGun, col: 5, row: 7), inf(.german, 5, 4)])
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
        s.effects.insert(.machineGunBarrage)
        XCTAssertTrue(GameEngine.mayBattle(try XCTUnwrap(s.unit(1)), in: s))
        var events: [GameEvent] = []
        GameEngine.applyRetreats(1, flags: 1, by: .german, &s, &events)
        XCTAssertFalse(GameEngine.mayBattle(try XCTUnwrap(s.unit(1)), in: s), "forced back by the unit it fired at")
    }
}
