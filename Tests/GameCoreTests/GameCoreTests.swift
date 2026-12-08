import XCTest
@testable import GameCore

final class HexTests: XCTestCase {
    func testDistanceAndNeighbours() {
        let a = HexCoord(3, 4)
        XCTAssertEqual(a.neighbors().count, 6)
        for n in a.neighbors() { XCTAssertEqual(a.distance(to: n), 1) }
        XCTAssertEqual(HexCoord(0, 0).distance(to: HexCoord(3, 0)), 3)
        XCTAssertEqual(HexCoord(0, 0).distance(to: HexCoord(0, 2)), 2)
    }

    func testLineEndpointsAndLength() {
        let a = HexCoord(1, 1), b = HexCoord(6, 5)
        let l = a.line(to: b)
        XCTAssertEqual(l.first, a)
        XCTAssertEqual(l.last, b)
        XCTAssertEqual(l.count, a.distance(to: b) + 1)
        for (p, q) in zip(l, l.dropFirst()) { XCTAssertEqual(p.distance(to: q), 1) }
    }

    func testSectionsFollowTheBoardLines() {
        // Full rows split 0-3 | 4-7 | 8-11; offset rows share hexes 3 and 7.
        XCTAssertTrue(Sector.left.contains(HexCoord(3, 0), mapWidth: 12))
        XCTAssertFalse(Sector.centre.contains(HexCoord(3, 0), mapWidth: 12))
        XCTAssertTrue(Sector.centre.contains(HexCoord(4, 0), mapWidth: 12))
        XCTAssertTrue(Sector.right.contains(HexCoord(8, 0), mapWidth: 12))
        XCTAssertTrue(Sector.left.contains(HexCoord(3, 1), mapWidth: 12))
        XCTAssertTrue(Sector.centre.contains(HexCoord(3, 1), mapWidth: 12))
        XCTAssertTrue(Sector.centre.contains(HexCoord(7, 1), mapWidth: 12))
        XCTAssertTrue(Sector.right.contains(HexCoord(7, 1), mapWidth: 12))
        XCTAssertFalse(Sector.right.contains(HexCoord(6, 1), mapWidth: 12))
        // The top player's left section is the bottom player's right section.
        XCTAssertTrue(Sector.left.contains(HexCoord(11, 0), mapWidth: 12, for: .german))
        XCTAssertFalse(Sector.left.contains(HexCoord(0, 0), mapWidth: 12, for: .german))
        XCTAssertTrue(Sector.left.contains(HexCoord(0, 0), mapWidth: 12, for: .british))
    }

    func testOddRowsHaveElevenHexes() {
        let m = BattleMap(width: 12, height: 11, cells: Array(repeating: .open, count: 132))
        XCTAssertTrue(m.contains(HexCoord(11, 0)))
        XCTAssertFalse(m.contains(HexCoord(11, 1)), "the right half-hex of an offset row is not playable")
        XCTAssertTrue(m.contains(HexCoord(10, 1)))
        XCTAssertEqual(m.allCoords.count, 6 * 12 + 5 * 11)
    }
}

final class RNGTests: XCTestCase {
    func testDeterministic() {
        var a = SeededRNG(seed: 42), b = SeededRNG(seed: 42)
        for _ in 0..<100 { XCTAssertEqual(a.rollDie(), b.rollDie()) }
    }

    func testDieRange() {
        var r = SeededRNG(seed: 7)
        var seen = Set<Int>()
        for _ in 0..<600 { let f = r.rollDie(); XCTAssert((1...6).contains(f)); seen.insert(f) }
        XCTAssertEqual(seen.count, 6)
    }
}

/// Builds a tiny open-ground scenario for precise rules tests.
func miniScenario(_ units: [UnitPlacement], rows: [String]? = nil) -> ScenarioDefinition {
    ScenarioDefinition(name: "Test", introduction: "", objectives: [], width: 12, height: 11,
                       rows: rows ?? Array(repeating: "............", count: 11),
                       units: units, handSize: 4, medalsToWin: 2, firstSide: .british)
}

let allSectorsCard = [CardDefinition(id: "all", name: "All", text: "", sectors: [.left, .centre, .right], count: 3, copies: 8)]

final class EngineTests: XCTestCase {

    func newGame(_ u: [UnitPlacement], rows: [String]? = nil, seed: UInt64 = 1) -> GameState {
        GameEngine.newGame(scenario: miniScenario(u, rows: rows), seed: seed, cards: allSectorsCard, combatCards: [])
    }

    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s)
    }

    func unit(_ k: UnitKind, _ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: k, col: c, row: r, strength: s)
    }

    func testMustPlayCardFirst() {
        var s = newGame([inf(.british, 2, 2), inf(.german, 8, 2)])
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 1, to: HexCoord(3, 2)), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .mustPlayCard)
        }
        XCTAssertThrowsError(try GameEngine.apply(.endTurn, to: &s))
    }

    func testMoveRangeAndOccupancy() throws {
        var s = newGame([inf(.british, 2, 2), inf(.british, 3, 2), inf(.german, 9, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let moves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertNil(moves[HexCoord(3, 2)], "occupied hex")
        XCTAssertEqual(moves[HexCoord(1, 2)], 1)
        XCTAssertEqual(moves[HexCoord(0, 2)], 2)
        XCTAssertNil(moves[HexCoord(5, 2)], "beyond allowance")
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 2)), to: &s))
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(0, 2)), to: &s)
        XCTAssertEqual(s.unit(1)?.position, HexCoord(0, 2))
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 1, to: HexCoord(1, 2)), to: &s))
    }

    func testWoodsStopMovement() throws {
        var rows = Array(repeating: "............", count: 11)
        rows[2] = "...f........"
        var s = newGame([inf(.british, 2, 2), inf(.german, 10, 8)], rows: rows)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let moves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertEqual(moves[HexCoord(3, 2)], 1)
        XCTAssertNil(moves[HexCoord(4, 2)], "cannot move through woods")
    }

    func testCannotAttackAfterMovingTwo() throws {
        var s = newGame([inf(.british, 2, 2), inf(.german, 6, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(4, 2)), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .movedTooFar)
        }
    }

    func testOrderLimit() throws {
        var s = newGame([inf(.british, 0, 0), inf(.british, 0, 2), inf(.british, 0, 4), inf(.british, 0, 6),
                         inf(.german, 11, 10)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)   // count 3
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(1, 0)), to: &s)
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(1, 2)), to: &s)
        try GameEngine.apply(.move(unitID: 3, to: HexCoord(1, 4)), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 4, to: HexCoord(1, 6)), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .cannotOrder)
        }
    }

    func testLineOfSightBlockedByUnit() throws {
        var s = newGame([inf(.british, 2, 2), inf(.british, 3, 2), inf(.german, 4, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertFalse(GameEngine.lineOfSight(from: HexCoord(2, 2), to: HexCoord(4, 2), in: s))
        XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty)
        XCTAssertEqual(GameEngine.attackOptions(for: 2, in: s).count, 1)
    }

    func testTrenchProtectsAgainstRangedFire() throws {
        var rows = Array(repeating: "............", count: 11)
        rows[2] = ".....t......"
        var s = newGame([inf(.british, 2, 2), inf(.german, 5, 2)], rows: rows)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let p = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first)
        XCTAssertFalse(p.isClose)
        XCTAssertEqual(p.range, 3)
        XCTAssertEqual(p.dice, 1)
        XCTAssertEqual(p.ignoreSoldiers, 2)
        XCTAssertEqual(p.ignoreFlags, 2)
        // With 2 soldiers ignored and 1 die, only a Burst can hit: 1/6.
        XCTAssertEqual(p.expectedHits, 1.0 / 6.0, accuracy: 1e-9)
        XCTAssertEqual(p.retreatChance, 0, accuracy: 1e-9)
    }

    func testCloseCombatUsesThreeDiceAndDeadlyHits() throws {
        var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let p = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first)
        XCTAssertTrue(p.isClose)
        XCTAssertEqual(p.dice, 3)
        // Close combat hits on Soldier x2, Burst, Deadly = 4/6 per die.
        XCTAssertEqual(p.expectedHits, 2.0, accuracy: 1e-9)
    }

    func testAdjacentUnitMustCloseCombat() throws {
        var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2), inf(.german, 5, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let opts = GameEngine.attackOptions(for: 1, in: s)
        XCTAssertEqual(opts.map(\.targetID), [2])
        XCTAssertThrowsError(try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .mustCloseCombat)
        }
    }

    func testForestEntryCostsADie() throws {
        var rows = Array(repeating: "............", count: 11)
        rows[2] = "...f........"
        var s = newGame([inf(.british, 2, 2), inf(.german, 5, 2)], rows: rows)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(3, 2)), to: &s)
        let p = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first)
        XCTAssertEqual(p.baseDice, 2)          // range 2
        XCTAssertEqual(p.attackerPenalty, 1)
        XCTAssertEqual(p.dice, 1)
    }

    func testOddsMatchBruteForce() {
        for n in 1...3 {
            for close in [false, true] {
                var eh = 0.0, total = 0.0
                var rolls = Array(repeating: 1, count: n)
                outer: while true {
                    eh += Double(Dice.score(rolls.map(DieFace.init(roll:)), close: close, ignoreSoldiers: 1, ignoreFlags: 0).hits)
                    total += 1
                    var i = 0
                    while i < n && rolls[i] == 6 { rolls[i] = 1; i += 1 }
                    if i == n { break outer }
                    rolls[i] += 1
                }
                let o = Dice.odds(dice: n, close: close, ignoreSoldiers: 1, ignoreFlags: 0, strength: 4)
                XCTAssertEqual(o.0, eh / total, accuracy: 1e-9)
            }
        }
    }

    func testCustomDeckLoadsAndKeepsDefinitionIDs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("deck-\(UUID().uuidString).json")
        let json = #"[{"id":"my_card","name":"Mine","text":"t","sectors":["left"],"count":2,"copies":3}]"#
        try json.data(using: .utf8)!.write(to: url)
        let defs = try CardLibrary.load(from: url)
        let deck = CardLibrary.makeDeck(from: defs)
        XCTAssertEqual(deck.count, 3)
        XCTAssertEqual(Set(deck.map(\.definitionID)), ["my_card"])
        let s = GameEngine.newGame(scenario: Scenarios.demo, seed: 3, cards: defs)
        XCTAssertEqual(s.hand(.british).count, 3)   // only 3 cards exist
    }

    func testRetreatIsTowardsOwnBaseline() throws {
        var checked = 0
        for seed in UInt64(1)...300 {
            // British fire on a German unit in mid-board; Germans retreat towards row 0.
            var s = newGame([inf(.british, 5, 8), inf(.german, 5, 6)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            for e in ev {
                if case .unitRetreated(_, let from, let to) = e {
                    XCTAssertEqual(to.row, from.row - 1)
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testNoMovementAfterBattleBegins() throws {
        var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2), inf(.british, 6, 6), inf(.german, 11, 10)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
        XCTAssertTrue(GameEngine.legalMoves(for: 3, in: s).isEmpty)
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 3, to: HexCoord(6, 5)), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .battleStarted)
        }
    }

    func testPerSectorCardOrdersOneUnitInEachSector() throws {
        let rif = [CardDefinition(id: "rif", name: "RiF", text: "", sectors: [.left, .centre, .right],
                                  count: 1, copies: 6, perSector: true)]
        var s = GameEngine.newGame(scenario: miniScenario([
            inf(.british, 0, 9), inf(.british, 1, 9),      // left only
            inf(.british, 5, 9), inf(.british, 10, 9),     // centre only, right only
            inf(.german, 6, 0)]), seed: 1, cards: rif, combatCards: [])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(0, 8)), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 2, to: HexCoord(1, 8)), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .cannotOrder, "left already used")
        }
        try GameEngine.apply(.move(unitID: 3, to: HexCoord(5, 8)), to: &s)
        try GameEngine.apply(.move(unitID: 4, to: HexCoord(10, 8)), to: &s)
        XCTAssertEqual(s.ordered.count, 3)
    }

    func testBaseDeckHasFortySectionAndEighteenTacticCards() {
        let deck = CardLibrary.makeDeck(from: CardLibrary.standard)
        XCTAssertEqual(deck.count, 58)
        XCTAssertEqual(deck.filter { !$0.isTactic }.count, 40)
        XCTAssertEqual(deck.filter(\.isTactic).count, 18)
    }

    func testGainingGroundWithoutCardGivesNoBonusAttack() throws {
        for seed in UInt64(1)...200 {
            var s = newGame([inf(.british, 5, 5), inf(.german, 5, 4, 1), inf(.german, 5, 3)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil else { continue }
            XCTAssertEqual(s.pendingAdvance, PendingAdvance(unitID: 1, to: HexCoord(5, 4), battleFury: true))
            XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty, "no attacks while the offer is open")
            try GameEngine.apply(.advance(unitID: 1), to: &s)
            XCTAssertEqual(s.unit(1)?.position, HexCoord(5, 4))
            XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty, "a bonus close combat needs the Battle Fury card")
            return
        }
        XCTFail("no elimination in 200 seeds")
    }

    func testBattleFuryCardGivesOneBonusCloseCombat() throws {
        let fury = CombatLibrary.makeDeck(from: CombatLibrary.standard.filter { $0.id == "battle_fury" })[0]
        for seed in UInt64(1)...200 {
            var s = newGame([inf(.british, 5, 5), inf(.german, 5, 4, 1), inf(.german, 5, 3)], seed: seed)
            s.combatHands[.british] = [fury]
            s.hq[.british] = 1
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil else { continue }
            let hqBefore = s.hqCount(.british)      // the attack may have rolled HQ symbols
            try GameEngine.apply(.advanceWithFury(unitID: 1, cardID: fury.id), to: &s)
            XCTAssertEqual(s.hqCount(.british), hqBefore - fury.hqCost)
            let bonus = GameEngine.attackOptions(for: 1, in: s)
            XCTAssertEqual(bonus.map(\.targetID), [3])
            XCTAssertTrue(bonus.allSatisfy(\.isClose))
            try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s)
            if let pa = s.pendingAdvance {
                XCTAssertFalse(pa.battleFury, "only one Battle Fury")
                try GameEngine.apply(.holdGround, to: &s)
            }
            XCTAssertThrowsError(try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s))
            return
        }
        XCTFail("no elimination in 200 seeds")
    }

    func testAdvanceOfferLapsesOnOtherCommand() throws {
        for seed in UInt64(1)...200 {
            var s = newGame([inf(.british, 5, 5), inf(.german, 5, 4, 1), inf(.german, 0, 0)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.pendingAdvance != nil else { continue }
            try GameEngine.apply(.endTurn, to: &s)
            XCTAssertNil(s.pendingAdvance)
            XCTAssertThrowsError(try GameEngine.apply(.advance(unitID: 1), to: &s))
            return
        }
        XCTFail("no advance offered in 200 seeds")
    }

    func testMachineGunsAndMortarsCannotGainGroundOrFireAfterMoving() throws {
        for seed in UInt64(1)...200 {
            var s = newGame([unit(.machineGun, .british, 5, 5), inf(.german, 5, 4, 1)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            XCTAssertNil(s.pendingAdvance)
        }
        var s = newGame([unit(.machineGun, .british, 5, 8), inf(.german, 5, 4)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertEqual(Set(GameEngine.legalMoves(for: 1, in: s).values), [1], "machine guns move 1")
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
        XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty)
    }

    func testMachineGunDiceAndMortarIgnoresLineOfSight() throws {
        var s = newGame([unit(.machineGun, .british, 5, 8), unit(.mortar, .british, 3, 8),
                         inf(.british, 3, 6), inf(.german, 5, 5), inf(.german, 3, 3)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let mg = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 4 })
        XCTAssertEqual(mg.range, 3)
        XCTAssertEqual(mg.dice, 3)
        // Mortar fires over the friendly unit standing in between: range 5, 1 die.
        XCTAssertFalse(GameEngine.lineOfSight(from: HexCoord(3, 8), to: HexCoord(3, 3), in: s))
        let mortar = try XCTUnwrap(GameEngine.attackOptions(for: 2, in: s).first { $0.targetID == 5 })
        XCTAssertEqual(mortar.range, 5)
        XCTAssertEqual(mortar.dice, 1)
    }

    func testTemporaryObjectiveFollowsOccupant() throws {
        var sc = miniScenario([inf(.british, 5, 6), inf(.german, 0, 0)])
        sc.objectiveHexes = [ObjectiveHex(name: "Ruins", col: 5, row: 5, side: nil, permanent: false)]
        var s = GameEngine.newGame(scenario: sc, seed: 1, cards: allSectorsCard, combatCards: [])
        XCTAssertEqual(s.medalCount(.british), 0)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 5)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 1)
        try GameEngine.apply(.endTurn, to: &s)
        try GameEngine.apply(.playCard(s.hand(.german)[0].id), to: &s)
        try GameEngine.apply(.endTurn, to: &s)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 0, "temporary medal lost when the hex is vacated")
    }

    func testPermanentObjectiveAndObjectiveVictory() throws {
        var sc = miniScenario([inf(.british, 5, 6), inf(.german, 0, 0)])
        sc.medalsToWin = 1
        sc.objectiveHexes = [ObjectiveHex(name: "Hill", col: 5, row: 5, side: .british, permanent: true)]
        var s = GameEngine.newGame(scenario: sc, seed: 1, cards: allSectorsCard, combatCards: [])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 5)), to: &s)
        XCTAssertEqual(s.winner, .british)
    }

    func testObjectiveForOtherSideGivesNoMedal() throws {
        var sc = miniScenario([inf(.german, 5, 4), inf(.british, 0, 10)])
        sc.firstSide = .german
        sc.objectiveHexes = [ObjectiveHex(name: "Trench", col: 5, row: 5, side: .british, permanent: false)]
        var s = GameEngine.newGame(scenario: sc, seed: 1, cards: allSectorsCard, combatCards: [])
        try GameEngine.apply(.playCard(s.hand(.german)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 5)), to: &s)
        XCTAssertEqual(s.medalCount(.german), 0)
    }

    func testDieFaceDistribution() {
        let faces = (1...6).map(DieFace.init(roll:))
        XCTAssertEqual(faces.filter { $0 == .soldier }.count, 2)
        for f in [DieFace.burst, .hq, .flag, .deadly] { XCTAssertEqual(faces.filter { $0 == f }.count, 1) }
    }

    func testHQTokensFromDice() throws {
        var gained = false
        for seed in UInt64(1)...60 {
            var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            let before = s.hqCount(.british)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard case .diceRolled(_, _, let rolls)? = ev.first(where: { if case .diceRolled = $0 { return true }; return false })
            else { return XCTFail("no roll") }
            let hqFaces = rolls.filter { DieFace(roll: $0) == .hq }.count
            XCTAssertEqual(s.hqCount(.british) - before, hqFaces)
            if hqFaces > 0 { gained = true }
        }
        XCTAssertTrue(gained)
    }

    func testCombatIsDeterministicAndConsistent() throws {
        func run(seed: UInt64) throws -> GameState {
            var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2)], seed: seed)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            return s
        }
        for seed in UInt64(1)...30 {
            let a = try run(seed: seed), b = try run(seed: seed)
            XCTAssertEqual(a.log, b.log)
            XCTAssertEqual(a.unit(2)?.strength, b.unit(2)?.strength)
            XCTAssertEqual(a.unit(2)?.position, b.unit(2)?.position)
            if let t = a.unit(2) { XCTAssert(t.strength >= 1 && t.strength <= 4) }
        }
    }

    func testDestroyAwardsMedalAndWins() throws {
        // Find a seed where three dice remove a 1-strength target.
        var won = false
        for seed in UInt64(1)...200 {
            var s = newGame([inf(.british, 2, 2), inf(.german, 3, 2, 1), inf(.german, 9, 9)], seed: seed)
            s.rules.medalsToWin = 1
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            if ev.contains(where: { if case .unitDestroyed = $0 { return true }; return false }) {
                XCTAssertNil(s.unit(2))
                XCTAssertEqual(s.medalCount(.british), 1)
                XCTAssertEqual(s.winner, .british)
                XCTAssertThrowsError(try GameEngine.apply(.endTurn, to: &s))
                won = true
                break
            }
        }
        XCTAssertTrue(won)
    }

    func testEndTurnRefillsHandAndSwitchesSide() throws {
        var s = newGame([inf(.british, 2, 2), inf(.german, 9, 2)])
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertEqual(s.hand(.british).count, 3)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.british).count, 4)
        XCTAssertEqual(s.activeSide, .german)
        XCTAssertEqual(s.phase, .playCard)
        XCTAssertEqual(s.hand(.british).count + s.hand(.german).count + s.commandDeck.count + s.commandDiscard.count, 8,
                       "one shared deck: every card is in a hand, the deck or the discard pile")
        try GameEngine.apply(.playCard(s.hand(.german)[0].id), to: &s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.turn, 2)
    }

    func testSaveRoundTripAndReplay() throws {
        var s = GameEngine.newGame(scenario: Scenarios.demo, seed: 99)
        var steps = 0
        while s.winner == nil && steps < 400, let c = SimpleAI.nextCommand(in: s) {
            try GameEngine.apply(c, to: &s)
            steps += 1
        }
        let decoded = try SaveGame.decode(try SaveGame.encode(s))
        XCTAssertEqual(decoded.log, s.log)
        let replayed = try SaveGame.replay(scenario: Scenarios.demo, seed: 99, commands: s.history)
        XCTAssertEqual(replayed.log, s.log)
    }

    func testAIOnlyIssuesLegalCommandsAndGameProgresses() throws {
        for seed in UInt64(1)...5 {
            var s = GameEngine.newGame(scenario: Scenarios.demo, seed: seed)
            var steps = 0
            while s.winner == nil && steps < 3000, let c = SimpleAI.nextCommand(in: s) {
                XCTAssertNoThrow(try GameEngine.apply(c, to: &s), "seed \(seed) step \(steps)")
                steps += 1
            }
            XCTAssertGreaterThan(s.turn, 1)
        }
    }

    func testDemoScenarioIsValid() {
        let d = Scenarios.demo
        XCTAssertEqual(d.rows.count, d.height)
        for r in d.rows { XCTAssertEqual(r.count, d.width) }
        let s = GameEngine.newGame(scenario: d, seed: 1)
        XCTAssertEqual(Set(s.units.map(\.position)).count, s.units.count, "no stacked units")
        for u in s.units { XCTAssertTrue(s.map.contains(u.position)) }
        XCTAssertEqual(s.hand(.british).count, 4)
        XCTAssertEqual(s.hqCount(.german), 2)
        XCTAssertFalse(CardLibrary.standard.isEmpty, "card JSON must decode")
    }
}
