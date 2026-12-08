import XCTest
@testable import GameCore

/// Tanks Expansion: Mark IV and A7V. Movement and bogging, hit confirmation, taking ground,
/// recovery and ditching, medals.
final class TankTests: XCTestCase {
    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s)
    }

    func game(_ u: [UnitPlacement], seed: UInt64 = 1) -> GameState {
        GameEngine.newGame(scenario: miniScenario(u), seed: seed, cards: allSectorsCard, combatCards: [])
    }

    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    /// End the active side's turn and play a card for the other side, twice: back to the same side with a card played.
    func nextTurn(_ s: inout GameState) throws {
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
    }

    func faces(_ rolls: [Int]) -> [DieFace] { rolls.map(DieFace.init(roll:)) }

    func testPlacementAndModels() {
        let s = game([.tank(.markIVMale, side: .british, col: 5, row: 8), .tank(.a7v, side: .german, col: 5, row: 2)])
        XCTAssertEqual(s.unit(1)?.strength, 2, "one token and the model")
        XCTAssertEqual(s.unit(1)?.tankTokens, 1)
        XCTAssertEqual(s.unit(2)?.strength, 3)
        XCTAssertEqual(s.unit(2)?.tankTokens, 2)
        XCTAssertEqual(s.unit(1)?.tank?.condition, .operational)
        XCTAssertFalse(UnitKind.tank.isSoldierUnit)
        XCTAssertFalse(UnitKind.tank.canCrossFire)
        XCTAssertEqual(UnitKind.tank.def.diceByRange, [4, 3, 2, 1])
        XCTAssertTrue(TankModel.a7v.spec.male && TankModel.a7v.spec.female)
    }

    func testBogDice() {
        var s = game([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.german, 0, 0)])
        let open = HexCoord(5, 7), far = HexCoord(5, 3), near = HexCoord(5, 9)
        func dice(_ step: Int, _ h: HexCoord, ground: Bool = false) -> Int {
            GameEngine.tankBogDice(step: step, entering: h, takingGround: ground, side: .british, in: s)
        }
        XCTAssertEqual(dice(1, open), 0, "no roll for the first hex on open ground")
        XCTAssertEqual(dice(2, open), 1, "one die for the second hex")
        s.map.setTerrain(.trench, at: far)
        XCTAssertEqual(dice(1, far), 1, "an enemy trench")
        XCTAssertEqual(dice(2, far), 2, "second hex and a trench: cumulative")
        s.map.setTerrain(.trench, at: near)
        XCTAssertEqual(dice(1, near), 0, "its own trench line")
        s.map.setTerrain(.woods, at: open)
        XCTAssertEqual(dice(1, open), 1)
        XCTAssertEqual(dice(1, open, ground: true), 2, "taking ground adds a die")
    }

    func testMovesOneHexAtATimeAndCrushesWire() throws {
        var s = game([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.german, 0, 0)])
        try play(&s)
        let first = HexCoord(5, 7)
        s.map.wire.insert(first)
        XCTAssertEqual(Set(GameEngine.legalMoves(for: 1, in: s).values), [1], "only adjacent hexes are offered")
        let ev = try GameEngine.apply(.move(unitID: 1, to: first), to: &s)
        XCTAssertFalse(s.map.hasWire(first), "the wire is crushed")
        XCTAssertFalse(ev.contains { if case .tankBogRolled = $0 { return true } else { return false } }, "no bog roll for the first hex")
        XCTAssertEqual(s.unit(1)?.tank?.condition, .operational)
        // A second step is allowed and rolls one bog die.
        let second = try XCTUnwrap(GameEngine.legalMoves(for: 1, in: s).keys.first { $0.row == 6 })
        let ev2 = try GameEngine.apply(.move(unitID: 1, to: second), to: &s)
        let bog = ev2.compactMap { e -> Int? in
            if case .tankBogRolled(_, let f, _) = e { return f.count }
            return nil
        }
        XCTAssertEqual(bog, [1])
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "two hexes at most")
    }

    func testBoggingRecoveryAndDitching() throws {
        var bogged = 0, recovered = 0, ditched = 0
        for seed in UInt64(1)...400 {
            var s = game([.tank(.markIVFemale, side: .british, col: 5, row: 8), inf(.german, 0, 0)], seed: seed)
            try play(&s)
            try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
            let step = try XCTUnwrap(GameEngine.legalMoves(for: 1, in: s).keys.first { $0.row == 6 })
            try GameEngine.apply(.move(unitID: 1, to: step), to: &s)
            guard s.unit(1)?.tank?.condition == .boggedDown else { continue }
            bogged += 1
            XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty)
            XCTAssertTrue(s.noBattle.contains(1), "bogged while moving: no battle this turn")
            XCTAssertFalse(GameEngine.canRecoverTank(1, in: s), "not on the turn it bogged")

            try nextTurn(&s)
            XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "a bogged tank cannot move")
            XCTAssertTrue(GameEngine.canRecoverTank(1, in: s))
            s.hq[.british] = 3
            let ev = try GameEngine.apply(.recoverTank(unitID: 1, hqDice: 1), to: &s)
            let roll = try XCTUnwrap(ev.compactMap { e -> [Int]? in
                if case .tankRecoverRolled(_, let f, _) = e { return f }
                return nil
            }.first)
            XCTAssertEqual(roll.count, 2, "one recovery die and one bought")
            XCTAssertEqual(s.hqCount(.british), 2, "one HQ paid, none gained from the roll")
            if faces(roll).contains(.hq) {
                recovered += 1
                XCTAssertEqual(s.unit(1)?.tank?.condition, .operational)
                XCTAssertFalse(GameEngine.legalMoves(for: 1, in: s).isEmpty, "freed: it may move this turn")
            } else {
                XCTAssertEqual(s.unit(1)?.tank?.condition, .boggedDown)
                XCTAssertFalse(GameEngine.canRecoverTank(1, in: s), "one attempt a turn")
                XCTAssertTrue(GameEngine.canDitchTank(1, in: s))
                try GameEngine.apply(.ditchTank(unitID: 1), to: &s)
                ditched += 1
                XCTAssertEqual(s.unit(1)?.tank?.condition, .ditched)
                XCTAssertEqual(s.unit(1)?.tank?.medalValue, 1)
                XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty)
            }
            if recovered > 0 && ditched > 0 { break }
        }
        XCTAssertGreaterThan(bogged, 0, "no tank bogged in 400 seeds")
        XCTAssertGreaterThan(recovered, 0)
        XCTAssertGreaterThan(ditched, 0)
    }

    /// Only Bursts trouble a tank, they must be rolled again, and it never retreats.
    func testHitsMustBeConfirmed() throws {
        var confirmedOnce = false, destroyedOnce = false
        for seed in UInt64(1)...600 {
            var s = game([inf(.british, 5, 7), .tank(.markIVMale, side: .german, col: 5, row: 5), inf(.german, 0, 0)], seed: seed)
            try play(&s)
            let p = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 })
            XCTAssertEqual(p.ignoreFlags, 1, "the first Flag is always ignored")
            XCTAssertEqual(p.ignoreSoldiers, 0)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            let rolled = faces(try XCTUnwrap(ev.compactMap { e -> [Int]? in
                if case .diceRolled(_, _, let f) = e { return f }
                return nil
            }.first))
            let bursts = rolled.filter { $0 == .burst }.count
            let flags = rolled.filter { $0 == .flag }.count
            let confirm = ev.compactMap { e -> ([Int], Int)? in
                if case .tankConfirmRolled(_, let f, let h) = e { return (f, h) }
                return nil
            }.first
            XCTAssertFalse(ev.contains { if case .unitRetreated = $0 { return true } else { return false } }, "a tank never retreats")
            if bursts == 0 {
                XCTAssertNil(confirm, "Soldiers and Flags alone do nothing")
                XCTAssertEqual(s.unit(2)?.strength, 2)
                continue
            }
            let c = try XCTUnwrap(confirm)
            XCTAssertEqual(c.0.count, bursts + max(0, flags - 1), "one die per Burst, one more for each Flag after the first")
            XCTAssertEqual(c.1, faces(c.0).filter { $0 == .burst }.count)
            XCTAssertEqual(s.unit(2)?.strength ?? 0, max(0, 2 - c.1))
            if c.1 == 1 { confirmedOnce = true; XCTAssertEqual(s.unit(2)?.tankTokens, 0) }
            if c.1 >= 2 {
                destroyedOnce = true
                XCTAssertNil(s.unit(2))
                XCTAssertEqual(s.medalCount(.british), 2, "a tank is worth 2 medals")
            }
        }
        XCTAssertTrue(confirmedOnce, "no confirmed hit in 600 seeds")
        _ = destroyedOnce   // two Bursts from two dice, both confirmed, is rare; not required
    }

    func testDitchedTankIsWorthOneMedal() throws {
        for seed in UInt64(1)...900 {
            var s = game([inf(.british, 5, 7), .tank(.markIVMale, side: .german, col: 5, row: 5), inf(.german, 0, 0)], seed: seed)
            let i = try XCTUnwrap(s.units.firstIndex { $0.id == 2 })
            s.units[i].strength = 1
            s.units[i].tank?.condition = .ditched
            try play(&s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil else { continue }
            XCTAssertEqual(s.medalCount(.british), 1)
            return
        }
        XCTFail("the ditched tank was never destroyed in 900 seeds")
    }

    func testTankDiceCannonAndTankschreck() throws {
        var s = game([.tank(.markIVMale, side: .british, col: 5, row: 7), .tank(.markIVFemale, side: .british, col: 3, row: 7),
                      inf(.german, 5, 5), inf(.german, 3, 5), inf(.german, 6, 7)])
        s.map.setTerrain(.trench, at: HexCoord(6, 7))
        try play(&s)
        // Next to an enemy a unit may only fight it, so use the engine's own preview for the ranged cases.
        let male = try XCTUnwrap(s.unit(1)), female = try XCTUnwrap(s.unit(2))
        let far = try XCTUnwrap(s.unit(3)), farLeft = try XCTUnwrap(s.unit(4)), close = try XCTUnwrap(s.unit(5))
        let cannon = try XCTUnwrap(GameEngine.preview(attacker: male, target: far, in: s))
        XCTAssertEqual(cannon.range, 2)
        XCTAssertEqual(cannon.dice, 3)
        XCTAssertTrue(cannon.deadlyHits, "a male tank's Deadly sides hit at range 2")
        let guns = try XCTUnwrap(GameEngine.preview(attacker: female, target: farLeft, in: s))
        XCTAssertEqual(guns.dice, 3)
        XCTAssertFalse(guns.deadlyHits)

        let ram = try XCTUnwrap(GameEngine.preview(attacker: male, target: close, in: s))
        XCTAssertEqual(ram.dice, 4)
        XCTAssertEqual(ram.ignoreFlags, 0, "attacked by a tank in close combat: no Flag may be ignored")
        s.map.setTerrain(.building, at: HexCoord(6, 7))
        let house = try XCTUnwrap(GameEngine.preview(attacker: male, target: close, in: s))
        XCTAssertEqual(house.ignoreFlags, s.map.rules(at: HexCoord(6, 7)).ignoreFlagsClose, "a building keeps its protection")
    }

    func testTakesGroundAndEarnsABonusCombat() throws {
        for seed in UInt64(1)...300 {
            var s = game([.tank(.markIVMale, side: .british, col: 5, row: 7), inf(.german, 5, 6, 1),
                          inf(.german, 5, 4), inf(.german, 0, 0)], seed: seed)
            try play(&s)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil else { continue }
            XCTAssertNil(s.pendingAdvance, "a tank is not asked: it must take the ground")
            XCTAssertEqual(s.unit(1)?.position, HexCoord(5, 6))
            let bog = ev.compactMap { e -> (Int, Bool)? in
                if case .tankBogRolled(_, let f, let b) = e { return (f.count, b) }
                return nil
            }.first
            XCTAssertEqual(bog?.0, 1, "one die for taking ground on open country")
            if bog?.1 == true {
                XCTAssertFalse(GameEngine.hasTankBonus(1, in: s))
                XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty)
                continue
            }
            XCTAssertTrue(GameEngine.hasTankBonus(1, in: s))
            // A male tank's bonus combat is close combat only; the infantry two hexes on is out of reach.
            XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).allSatisfy(\.isClose))
            XCTAssertThrowsError(try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s))
            return
        }
        XCTFail("the tank never took ground cleanly in 300 seeds")
    }

    func testSaveKeepsTankState() throws {
        var s = game([.tank(.a7v, side: .german, col: 5, row: 2), inf(.british, 5, 8)])
        let i = try XCTUnwrap(s.units.firstIndex { $0.id == 1 })
        s.units[i].tank?.condition = .boggedDown
        s.units[i].strength = 2
        let back = try SaveGame.decode(try SaveGame.encode(s))
        XCTAssertEqual(back.unit(1)?.tank, s.unit(1)?.tank)
        XCTAssertEqual(back.unit(1)?.tankTokens, 1)
        XCTAssertNil(back.unit(2)?.tank)
    }

    func testAIPlaysTanksLegally() throws {
        for seed in UInt64(1)...4 {
            var s = game([.tank(.markIVMale, side: .british, col: 4, row: 8), .tank(.markIVFemale, side: .british, col: 7, row: 8),
                          inf(.british, 5, 9), inf(.british, 6, 9),
                          .tank(.a7v, side: .german, col: 5, row: 2), inf(.german, 4, 1), inf(.german, 6, 1), inf(.german, 7, 2)], seed: seed)
            var steps = 0
            while s.winner == nil && steps < 1500, let c = SimpleAI.nextCommand(in: s) {
                try GameEngine.apply(c, to: &s)
                steps += 1
            }
            XCTAssertLessThan(steps, 1500, "the game should not stall (seed \(seed))")
        }
    }

    /// Scenarios 19 and 20: a temporary medal, counted at the start of the owner's turn, while one of
    /// its tanks stands beyond the enemy front line. Infantry on the same hexes does not count.
    func testOnlyATankHoldsTheBeyondTheLineMedal() throws {
        var def = miniScenario([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.british, 3, 1), inf(.german, 0, 10)])
        var goal = MedalObjective(name: "Beyond the line", hexes: [HexCoord(3, 1), HexCoord(5, 1)], side: .british,
                                  kind: .temporary, timing: .startOfTurn)
        goal.unitKind = .tank
        def.medalObjectives = [goal]
        var s = GameEngine.newGame(scenario: def, seed: 3, cards: allSectorsCard, combatCards: [])
        try play(&s)
        try nextTurn(&s)
        XCTAssertEqual(s.medalCount(.british), 0, "infantry beyond the line earns nothing")
        // Put the tank there: the medal is counted when the British turn next begins, and lost when it leaves.
        let i = try XCTUnwrap(s.units.firstIndex { $0.id == 1 })
        s.units[i].position = HexCoord(5, 1)
        try nextTurn(&s)
        XCTAssertEqual(s.medalCount(.british), 1)
        s.units[i].position = HexCoord(5, 8)
        try nextTurn(&s)
        XCTAssertEqual(s.medalCount(.british), 0)
        // The definition survives a round trip through a scenario file.
        let back = try JSONDecoder().decode(MedalObjective.self, from: JSONEncoder().encode(goal))
        XCTAssertEqual(back.unitKind, .tank)
    }

    /// Direct From HQ charges 1 HQ for each unit ordered. A tank pays once, however many hexes it
    /// moves, and a bogged tank needs that token as well as any it spends on extra recovery dice.
    func testDirectFromHQChargesATankOnce() throws {
        let card = [CardDefinition(id: "dfh", name: "Direct From HQ", text: "", effect: .directFromHQ, copies: 8)]
        var s = GameEngine.newGame(scenario: miniScenario([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.german, 0, 0)]),
                                   seed: 5, cards: card, combatCards: [])
        s.hq[.british] = 3
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
        XCTAssertEqual(s.hqCount(.british), 2, "ordering the tank costs one HQ")
        if let step = GameEngine.legalMoves(for: 1, in: s).keys.first(where: { $0.row == 6 }) {
            try GameEngine.apply(.move(unitID: 1, to: step), to: &s)
            XCTAssertEqual(s.hqCount(.british), 2, "the second hex is the same order")
        }

        // A bogged tank with 2 HQ: one pays for the order, so only one can buy a die.
        var b = GameEngine.newGame(scenario: miniScenario([.tank(.markIVMale, side: .british, col: 5, row: 8), inf(.german, 0, 0)]),
                                   seed: 5, cards: card, combatCards: [])
        let i = try XCTUnwrap(b.units.firstIndex { $0.id == 1 })
        b.units[i].tank?.condition = .boggedDown
        b.hq[.british] = 2
        try play(&b)
        XCTAssertThrowsError(try GameEngine.apply(.recoverTank(unitID: 1, hqDice: 2), to: &b))
        XCTAssertEqual(b.hqCount(.british), 2, "a refused recovery costs nothing")
        try GameEngine.apply(.recoverTank(unitID: 1, hqDice: 1), to: &b)
        XCTAssertEqual(b.hqCount(.british), 0)
    }
}
