import XCTest
@testable import GameCore

final class SkirmishAndDifficultyTests: XCTestCase {
    func testSkirmishIsTheSameForTheSameSeed() {
        var o = SkirmishOptions()
        o.ground = .village
        o.tanks = true
        o.year = 1918
        let a = Skirmish.make(o, seed: 42), b = Skirmish.make(o, seed: 42), c = Skirmish.make(o, seed: 43)
        XCTAssertEqual(a.rows, b.rows)
        XCTAssertEqual(a.units.count, b.units.count)
        XCTAssertNotEqual(a.rows, c.rows)
        XCTAssertEqual(a.rows.count, 11)
        XCTAssertTrue(a.rows.allSatisfy { $0.count == 12 })
    }

    func testEverySkirmishPlaysAtEveryLevel() {
        for (i, ground) in SkirmishOptions.Ground.allCases.enumerated() {
            for size in SkirmishOptions.Size.allCases {
                var o = SkirmishOptions()
                o.ground = ground
                o.size = size
                o.year = 1914 + (i + size.units) % 5
                o.tanks = true
                o.french = i % 2 == 1
                let sc = Skirmish.make(o, seed: UInt64(100 + i))
                XCTAssertEqual(sc.units.filter { $0.side == .british }.count, size.units, sc.name)
                XCTAssertEqual(sc.units.filter { $0.side == .german }.count, size.units, sc.name)
                XCTAssertEqual(Set(sc.units.map { HexCoord($0.col, $0.row) }).count, sc.units.count, "no two units share a hex")
                var s = GameEngine.newGame(scenario: sc, seed: 7)
                let level = AIDifficulty.allCases[(i + size.units) % AIDifficulty.allCases.count]
                var steps = 0
                // Every command the computer proposes must be legal; a cautious level may not finish in the time allowed.
                while s.winner == nil && steps < 2500 {
                    guard let cmd = SimpleAI.nextCommand(in: s, difficulty: level) else { break }
                    XCTAssertNoThrow(try GameEngine.apply(cmd, to: &s), "\(sc.name) at \(level.displayName): \(cmd)")
                    steps += 1
                }
            }
        }
    }

    func testLevelsDifferInJudgementOnly() {
        XCTAssertFalse(AIDifficulty.recruit.weights.usesCombatCards)
        XCTAssertFalse(AIDifficulty.veteran.weights.reacts)
        XCTAssertGreaterThan(AIDifficulty.recruit.weights.cardNoise, AIDifficulty.veteran.weights.cardNoise)
        XCTAssertTrue(AIDifficulty.commander.weights.reacts)
        XCTAssertGreaterThan(AIDifficulty.fieldMarshal.weights.focus, 0)
        XCTAssertEqual(AIDifficulty.allCases.count, 4)
    }
}

final class CanadianCorpsTests: XCTestCase {
    func testTheCanadiansAreTheBritishArmyUnderTheirOwnFlag() {
        var o = SkirmishOptions()
        o.canadian = true
        let def = Skirmish.make(o, seed: 9)
        XCTAssertEqual(def.nation(of: .british), .canadian)
        let s = GameEngine.newGame(scenario: def, seed: 9)
        XCTAssertEqual(s.nation(of: .british), .canadian)
        XCTAssertEqual(s.nation(of: .german), .german)
        for u in s.units where u.side == .british && u.tank == nil {
            XCTAssertTrue(UnitNames.canadianDivisions.contains { u.name.hasSuffix(", " + $0) }, u.name)
        }
        // Same personnel as the British: everything but the flame-thrower.
        XCTAssertEqual(Specialist.available(to: .canadian), Specialist.available(to: .british))
        XCTAssertEqual(Nation.canadian.parent, .british)
    }

    func testASideNamedCanadianIsTheCanadianCorps() {
        var def = Skirmish.make(SkirmishOptions(), seed: 3)
        XCTAssertEqual(def.nation(of: .british), .british)
        def.britishName = "Canadian"
        XCTAssertEqual(def.nation(of: .british), .canadian)
        def.nations = ["british": .french]
        XCTAssertEqual(def.nation(of: .british), .french, "an explicit nation wins")
    }
}

final class CampaignProgressTests: XCTestCase {
    func testTheMapOpensFromTheStartLineAndFromHeldGround() {
        // Six sectors: two lanes, three columns. 0 and 1 are the start line, 4 and 5 the objectives.
        var c = CampaignProgress(name: "Test", side: .british, length: 6)
        XCTAssertEqual(c.rows, 2)
        XCTAssertEqual(c.columns, 3)
        XCTAssertEqual(c.targets, [0, 1])
        XCTAssertFalse(c.record(sector: 2, won: true, medalsFor: 5, medalsAgainst: 0, seed: 1), "not yet in reach")
        XCTAssertTrue(c.record(sector: 0, won: true, medalsFor: 6, medalsAgainst: 2, seed: 1))
        XCTAssertEqual(c.targets, [1, 2], "the other start sector, and the one behind the sector taken")
        XCTAssertFalse(c.record(sector: 0, won: true, medalsFor: 6, medalsAgainst: 2, seed: 2), "already held")
    }

    func testALossMovesTheFrontBackButNeverEndsTheCampaign() {
        var c = CampaignProgress(name: "Test", side: .british, length: 6)
        XCTAssertTrue(c.record(sector: 0, won: true, medalsFor: 6, medalsAgainst: 2, seed: 1))
        XCTAssertTrue(c.record(sector: 2, won: false, medalsFor: 3, medalsAgainst: 6, seed: 2))
        XCTAssertEqual(c.held, [], "the counter-attack retakes the sector the attack came from")
        XCTAssertEqual(c.results.last?.lost, 0)
        XCTAssertEqual(c.targets, [0, 1], "back to the start line")
        XCTAssertTrue(c.record(sector: 1, won: false, medalsFor: 1, medalsAgainst: 6, seed: 3))
        XCTAssertNil(c.results.last?.lost, "nothing held, nothing to lose")
        XCTAssertFalse(c.isWon)
        XCTAssertEqual(c.defeats, 2)
    }

    func testReachingTheLastColumnWinsAndABattleCountsOnce() {
        var c = CampaignProgress(name: "Test", side: .german, length: 6)
        XCTAssertTrue(c.record(sector: 1, won: true, medalsFor: 5, medalsAgainst: 0, seed: 9))
        XCTAssertTrue(c.record(sector: 3, won: true, medalsFor: 5, medalsAgainst: 1, seed: 10))
        XCTAssertFalse(c.isWon)
        XCTAssertTrue(c.record(sector: 5, won: true, medalsFor: 5, medalsAgainst: 4, seed: 11))
        XCTAssertTrue(c.isWon)
        XCTAssertEqual(c.verdict, "A flawless advance")
        XCTAssertEqual(c.battlesFought, 3, "half the map was enough")
        XCTAssertFalse(c.record(sector: 0, won: true, medalsFor: 5, medalsAgainst: 4, seed: 12), "nothing after the end")
        let copy = try? JSONDecoder().decode(CampaignProgress.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(copy, c)
    }

    func testMomentumAndSupportGiveHQTokens() {
        var c = CampaignProgress(name: "Test", side: .british, length: 6)
        XCTAssertEqual(c.hqBonus(for: 0), 0)
        c.record(sector: 0, won: true, medalsFor: 6, medalsAgainst: 2, seed: 1)
        XCTAssertEqual(c.hqBonus(for: 2), 2, "coming off a victory")
        c.record(sector: 1, won: true, medalsFor: 6, medalsAgainst: 2, seed: 2)
        c.record(sector: 2, won: true, medalsFor: 6, medalsAgainst: 2, seed: 3)
        XCTAssertEqual(c.hqBonus(for: 3), 3, "momentum, and a second held sector beside it")
        c.record(sector: 4, won: false, medalsFor: 0, medalsAgainst: 6, seed: 4)
        XCTAssertEqual(c.results.last?.lost, 2)
        XCTAssertEqual(c.hqBonus(for: 2), 0, "the run of victories is broken and only one sector supports")
    }

    func testEveryCampaignSizeHasAWayThrough() {
        for length in 1...24 {
            var c = CampaignProgress(name: "Test", side: .british, length: length)
            var seed: UInt64 = 1
            while !c.isWon {
                guard let next = c.targets.last else { return XCTFail("no target at length \(length)") }
                XCTAssertTrue(c.record(sector: next, won: true, medalsFor: 1, medalsAgainst: 0, seed: seed))
                seed += 1
                if seed > 40 { return XCTFail("no end at length \(length)") }
            }
        }
    }
}

final class SkirmishExtrasTests: XCTestCase {
    func testSkirmishObjectivesAndPersonnel() {
        var o = SkirmishOptions()
        o.size = .large
        o.personnel = true
        let sc = Skirmish.make(o, seed: 21)
        XCTAssertEqual(sc.medalObjectives?.count, 3)
        XCTAssertEqual(sc.bomberPlacement?.count, 2)
        XCTAssertEqual(sc.bomberPlacement?.first?.count, 3)
        var plain = o
        plain.objectives = false
        plain.personnel = false
        let bare = Skirmish.make(plain, seed: 21)
        XCTAssertNil(bare.medalObjectives)
        XCTAssertEqual(bare.rows, sc.rows, "the ground is the same with or without objectives")
        // The computer places its personnel and both sides can play the battle through set-up.
        var s = GameEngine.newGame(scenario: sc, seed: 5)
        var steps = 0
        while s.winner == nil && steps < 600 {
            guard let cmd = SimpleAI.nextCommand(in: s, difficulty: .commander) else { break }
            XCTAssertNoThrow(try GameEngine.apply(cmd, to: &s), "\(cmd)")
            steps += 1
        }
        XCTAssertNotEqual(s.phase, .setup)
    }

    func testTheComputerKnowsEachTanksOwnDice() {
        let schneider = BattleUnit(id: 1, side: .british, kind: .tank, position: HexCoord(0, 0), strength: 2, bomber: false, fullStrength: 2)
        var tank = schneider
        tank.tank = TankState(model: .saintChamond)
        XCTAssertEqual(SimpleAI.dice(of: tank, atRange: 1), 4)
        XCTAssertEqual(SimpleAI.dice(of: tank, atRange: 5), 1)
        XCTAssertEqual(SimpleAI.dice(of: tank, atRange: 6), 0)
        tank.tank = TankState(model: .whippet)
        XCTAssertEqual(SimpleAI.dice(of: tank, atRange: 1), 3)
    }
}

final class ObjectiveBoundsTests: XCTestCase {
    func testObjectiveHexesOffTheBoardAreLeftOut() {
        var sc = Skirmish.make(SkirmishOptions(), seed: 3)
        sc.medalObjectives = [MedalObjective(name: "Rear area", hexes: [HexCoord(10, 7), HexCoord(11, 7), HexCoord(11, 8), HexCoord(12, 8)])]
        XCTAssertEqual(sc.allMedalObjectives.last?.hexes, [HexCoord(10, 7), HexCoord(11, 8)], "an offset row has one hex fewer")
    }
}

final class ScenarioEditingTests: XCTestCase {
    func testABlankScenarioCanBeBuiltUpAndPlayed() {
        var sc = ScenarioDefinition.blank(name: "Test field")
        XCTAssertEqual(sc.problems.count, 2, "no units on either side yet")
        sc.setTerrainCode("t", at: HexCoord(3, 9))
        XCTAssertEqual(sc.terrainCode(at: HexCoord(3, 9)), "t")
        XCTAssertEqual(sc.makeMap().terrain(at: HexCoord(3, 9)), .trench)
        sc.units = [UnitPlacement(side: .british, kind: .infantry, col: 3, row: 9), UnitPlacement(side: .german, kind: .infantry, col: 3, row: 1)]
        XCTAssertTrue(sc.problems.isEmpty, sc.problems.joined(separator: " "))
        sc.units.append(UnitPlacement(side: .german, kind: .machineGun, col: 3, row: 1))
        XCTAssertEqual(sc.problems.count, 1, "two units on one hex")
        sc.units.removeLast()
        // It survives a save and plays.
        let copy = try? JSONDecoder().decode(ScenarioDefinition.self, from: JSONEncoder().encode(sc))
        XCTAssertEqual(copy?.rows, sc.rows)
        var s = GameEngine.newGame(scenario: sc, seed: 2)
        var steps = 0
        while s.winner == nil && steps < 1500 {
            guard let cmd = SimpleAI.nextCommand(in: s, difficulty: .commander) else { break }
            XCTAssertNoThrow(try GameEngine.apply(cmd, to: &s))
            steps += 1
        }
    }
}

final class RoadDirectionTests: XCTestCase {
    func testRoadsAndBridgesTurnInSixSteps() {
        var sc = ScenarioDefinition.blank(name: "Roads")
        let c = HexCoord(4, 5)
        sc.turn(at: c)
        XCTAssertEqual(sc.rotation(at: c), 0, "open ground has no direction")
        sc.setTerrainCode("=", at: c)
        for expected in [1, 2, 3, 4, 5, 0] {
            sc.turn(at: c)
            XCTAssertEqual(sc.rotation(at: c), expected)
        }
        XCTAssertNil(sc.turns, "back to the default leaves nothing stored")
        sc.turn(at: c)
        sc.turn(at: c)
        XCTAssertEqual(sc.makeMap().rotation(at: c), 2)
        let copy = try? JSONDecoder().decode(BattleMap.self, from: JSONEncoder().encode(sc.makeMap()))
        XCTAssertEqual(copy?.rotation(at: c), 2, "the direction survives a saved game")
        sc.setTerrainCode("f", at: c)
        XCTAssertEqual(sc.rotation(at: c), 0, "woods painted over the road forget its direction")
    }
}
