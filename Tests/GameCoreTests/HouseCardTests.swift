import XCTest
@testable import GameCore

/// The game's own house cards, which join the Combat deck only when switched on.
final class HouseCardTests: XCTestCase {
    private func strafing(_ n: Int = 1) -> CombatCard {
        var c = CombatLibrary.makeDeck(from: CombatLibrary.house.filter { $0.id == "strafing_run" })[0]
        c.id = "strafing_run#\(n)"
        return c
    }

    func testHouseCardsJoinTheDeckOnlyWhenSwitchedOn() {
        let plain = GameEngine.newGame(scenario: Scenarios.demo, seed: 4)
        XCTAssertNil(plain.houseCards)
        XCTAssertFalse((plain.combatDeck + plain.combatHand(.british) + plain.combatHand(.german)).contains { $0.effect == .strafingRun })
        let house = GameEngine.newGame(scenario: Scenarios.demo, seed: 4, houseCards: true)
        XCTAssertEqual(house.houseCards, true)
        let all = house.combatDeck + house.combatHand(.british) + house.combatHand(.german)
        XCTAssertEqual(all.count, 43)
        XCTAssertEqual(all.filter { $0.effect == .strafingRun }.count, 3)
        XCTAssertEqual(all.first { $0.effect == .strafingRun }?.hqCost, 2)
    }

    func testAStrafingRunRollsFourDiceAtAnyEnemySoldierUnit() throws {
        // The target is far away and behind woods: an aircraft needs no line of sight.
        var rows = Array(repeating: String(repeating: ".", count: 12), count: 11)
        rows[5] = String(repeating: "f", count: 12)
        var s = GameEngine.newGame(scenario: miniScenario([UnitPlacement(side: .british, kind: .infantry, col: 5, row: 10),
                                                           UnitPlacement(side: .german, kind: .infantry, col: 5, row: 2)], rows: rows),
                                   seed: 3, cards: allSectorsCard, combatCards: [])   // off its baseline: a Flag is a retreat, not a loss
        s.combatHands[.british] = [strafing()]
        s.hq[.british] = 2
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let before = s.unit(2)?.strength ?? 0
        let events = try GameEngine.apply(.playCombatCard(cardID: "strafing_run#1", targetID: 2), to: &s)
        XCTAssertEqual(s.hqCount(.british) - events.reduce(0) { n, e in if case .hqGained(.british, let a) = e { return n + a }; return n }, 0, "the card costs 2 HQ")
        var faces: [Int] = []
        for e in events { if case .combatCardRolled(_, 2, let f) = e { faces = f } }
        XCTAssertEqual(faces.count, 4)
        let hits = faces.map(DieFace.init(roll:)).filter { $0 == .soldier || $0 == .burst }.count
        XCTAssertEqual(before - (s.unit(2)?.strength ?? 0), min(before, hits), "open ground: every Soldier and Burst is a hit")
    }

    func testCoverCountsAndTanksCannotBeStrafed() throws {
        var rows = Array(repeating: String(repeating: ".", count: 12), count: 11)
        rows[0] = String(repeating: "t", count: 12)
        var s = GameEngine.newGame(scenario: miniScenario([UnitPlacement(side: .british, kind: .infantry, col: 5, row: 10),
                                                           UnitPlacement(side: .german, kind: .infantry, col: 5, row: 0),
                                                           .tank(.a7v, side: .german, col: 8, row: 2)], rows: rows),
                                   seed: 9, cards: allSectorsCard, combatCards: [])
        s.combatHands[.british] = [strafing()]
        s.hq[.british] = 5
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertEqual(GameEngine.combatTargets(s.combatHand(.british)[0], in: s).map(\.id), [2], "the tank is not a target")
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: "strafing_run#1", targetID: 3), to: &s))
        let before = s.unit(2)?.strength ?? 0
        let events = try GameEngine.apply(.playCombatCard(cardID: "strafing_run#1", targetID: 2), to: &s)
        var faces: [DieFace] = []
        for e in events { if case .combatCardRolled(_, 2, let f) = e { faces = f.map(DieFace.init(roll:)) } }
        let ground = s.map.rules(at: HexCoord(5, 0))
        let expected = Dice.score(faces, close: false, ignoreSoldiers: ground.ignoreSoldiersRanged, ignoreFlags: ground.ignoreFlagsRanged).hits
        XCTAssertEqual(before - (s.unit(2)?.strength ?? 0), min(before, expected), "the trench takes Soldiers off the roll")
    }

    func testTheComputerPlaysABattleWithHouseCards() {
        var s = GameEngine.newGame(scenario: Skirmish.make(SkirmishOptions(), seed: 12), seed: 12, houseCards: true)
        var steps = 0
        while s.winner == nil && steps < 3000 {
            guard let cmd = SimpleAI.nextCommand(in: s, difficulty: .fieldMarshal) else { break }
            XCTAssertNoThrow(try GameEngine.apply(cmd, to: &s), "\(cmd)")
            steps += 1
        }
    }
}
