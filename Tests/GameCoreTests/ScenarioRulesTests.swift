import XCTest
@testable import GameCore

/// Rulebook features used by the published scenarios: tokens, terrain, Bombers, medal objectives,
/// breakthrough, Recon, Time Pressure, reserve artillery, No-Man's-Land shelling and set-up.
final class ScenarioRulesTests: XCTestCase {
    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil, bomber: Bool = false) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s, bomber: bomber)
    }
    func unit(_ k: UnitKind, _ side: Side, _ c: Int, _ r: Int) -> UnitPlacement {
        UnitPlacement(side: side, kind: k, col: c, row: r)
    }
    func game(_ sc: ScenarioDefinition, seed: UInt64 = 1, cards: [CardDefinition] = allSectorsCard) -> GameState {
        GameEngine.newGame(scenario: sc, seed: seed, cards: cards, combatCards: [])
    }
    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    // MARK: Board and terrain

    func testUnitsOnHalfHexesAreNotPlaced() {
        let s = game(miniScenario([inf(.british, 11, 9), inf(.british, 10, 9), inf(.german, 5, 0)]))
        XCTAssertEqual(s.units.count, 2)
    }

    func testWireStopsMovementRemovesProtectionAndCostsADie() throws {
        var sc = miniScenario([inf(.british, 2, 6), inf(.german, 2, 3), inf(.german, 9, 0)],
                              rows: (0..<11).map { $0 == 3 ? "..t........." : "............" })
        sc.wire = [HexCoord(1, 5), HexCoord(2, 5), HexCoord(2, 3)]
        var s = game(sc)
        try play(&s)
        let moves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertEqual(moves[HexCoord(2, 5)], 1)
        XCTAssertNil(moves[HexCoord(2, 4)], "wire stops the unit: it cannot pass through to (2,4)")
        // The German on trench + wire has no protection.
        XCTAssertEqual(s.map.rules(at: HexCoord(2, 3)).ignoreSoldiersRanged, 0)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(2, 5)), to: &s)
        let p = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 })
        XCTAssertEqual(p.dice, 1, "range 2 = 2 dice, −1 for battling from wire")
        XCTAssertEqual(p.ignoreSoldiers, 0)
    }

    func testInfantryClearsWireInsteadOfBattling() throws {
        var sc = miniScenario([inf(.british, 4, 5), inf(.german, 9, 0)])
        sc.wire = [HexCoord(4, 5)]
        var s = game(sc)
        try play(&s)
        XCTAssertTrue(GameEngine.canClearWire(1, in: s))
        try GameEngine.apply(.clearWire(unitID: 1), to: &s)
        XCTAssertFalse(s.map.wire.contains(HexCoord(4, 5)))
        XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty, "clearing wire is the unit's battle")
    }

    func testMortarShellsEmptyWire() throws {
        var sc = miniScenario([unit(.mortar, .british, 4, 8), inf(.german, 11, 0)])
        sc.wire = [HexCoord(4, 5)]
        var cleared = false
        for seed in UInt64(1)...60 {
            var s = game(sc, seed: seed)
            try play(&s)
            XCTAssertEqual(GameEngine.wireTargets(for: 1, in: s), [HexCoord(4, 5)])
            let ev = try GameEngine.apply(.shellWire(unitID: 1, hex: HexCoord(4, 5)), to: &s)
            XCTAssertFalse(ev.contains { if case .hqGained = $0 { return true }; return false }, "no HQ against wire")
            if !s.map.wire.contains(HexCoord(4, 5)) { cleared = true; break }
        }
        XCTAssertTrue(cleared)
    }

    func testCraterTokenGivesCraterProtection() {
        var sc = miniScenario([inf(.british, 0, 10), inf(.german, 9, 0)], rows: (0..<11).map { $0 == 4 ? "....f......." : "............" })
        sc.craters = [HexCoord(4, 4)]
        let s = game(sc)
        let r = s.map.rules(at: HexCoord(4, 4))
        XCTAssertEqual(r.ignoreSoldiersRanged, 1)
        XCTAssertEqual(r.ignoreFlagsRanged, 1)
        XCTAssertTrue(r.stopsMovement, "still a forest for movement")
    }

    func testLeavingAMineCraterStopsOnTheNextHex() throws {
        var s = game(miniScenario([inf(.british, 4, 6), inf(.german, 9, 0)], rows: (0..<11).map { $0 == 6 ? "....m......." : "............" }))
        try play(&s)
        let moves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertFalse(moves.isEmpty)
        XCTAssertTrue(moves.values.allSatisfy { $0 == 1 })
    }

    func testHillBlocksSightUnlessBothAreOnHills() {
        let rows = (0..<11).map { $0 == 4 ? "..hhh......." : "............" }
        let s = game(miniScenario([inf(.british, 0, 4), inf(.german, 6, 4), inf(.german, 11, 0)], rows: rows))
        XCTAssertFalse(GameEngine.lineOfSight(from: HexCoord(0, 4), to: HexCoord(6, 4), in: s), "hill hexes between")
        XCTAssertTrue(GameEngine.lineOfSight(from: HexCoord(1, 4), to: HexCoord(2, 4), in: s), "onto the first hill")
        XCTAssertFalse(GameEngine.lineOfSight(from: HexCoord(1, 4), to: HexCoord(3, 4), in: s), "not through one hill onto a second")
        XCTAssertTrue(GameEngine.lineOfSight(from: HexCoord(2, 4), to: HexCoord(4, 4), in: s), "across a plateau")
    }

    func testFortifiedBuildingAndSunkenLane() {
        XCTAssertEqual(Terrain.fortifiedBuilding.rules.ignoreSoldiersRanged, 2)
        XCTAssertEqual(Terrain.fortifiedBuilding.rules.ignoreFlagsClose, 2)
        XCTAssertEqual(Terrain.sunkenLane.rules.ignoreSoldiersRanged, 1)
        XCTAssertEqual(Terrain.sunkenLane.rules.ignoreFlagsRanged, 1)
    }

    // MARK: Bombers

    func testBomberAddsCloseDieAndDeadlyAtRangeTwo() throws {
        var s = game(miniScenario([inf(.british, 5, 6, bomber: true), inf(.german, 5, 5), inf(.german, 5, 3)]))
        try play(&s)
        let close = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first)
        XCTAssertEqual(close.dice, 4)
        var far = s
        far.units.removeAll { $0.id == 2 }
        let ranged = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: far).first)
        XCTAssertEqual(ranged.range, 3)
        XCTAssertFalse(ranged.deadlyHits)
        far.units[far.units.firstIndex { $0.id == 1 }!].position = HexCoord(5, 5)
        let two = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: far).first)
        XCTAssertEqual(two.range, 2)
        XCTAssertTrue(two.deadlyHits)
    }

    func testBomberPlacementSetUp() throws {
        var sc = miniScenario([inf(.british, 2, 9), inf(.german, 2, 0), inf(.german, 6, 0)])
        sc.bomberPlacement = [BomberPlacement(side: .british, count: 1), BomberPlacement(side: .german, count: 2)]
        var s = game(sc)
        XCTAssertEqual(s.phase, .setup)
        XCTAssertThrowsError(try play(&s))
        XCTAssertThrowsError(try GameEngine.apply(.placeBomber(unitID: 2), to: &s), "British place first")
        try GameEngine.apply(.placeBomber(unitID: 1), to: &s)
        try GameEngine.apply(.placeBomber(unitID: 2), to: &s)
        try GameEngine.apply(.placeBomber(unitID: 3), to: &s)
        XCTAssertEqual(s.phase, .playCard)
        XCTAssertTrue(s.units.allSatisfy(\.bomber))
    }

    // MARK: Medal objectives

    func testStartOfTurnObjectiveAndChain() throws {
        var sc = miniScenario([inf(.british, 5, 5), inf(.british, 5, 7), inf(.german, 11, 0)])
        sc.medalsToWin = 9
        sc.medalObjectives = [
            MedalObjective(name: "Front", hexes: [HexCoord(5, 4)], side: .british, timing: .startOfTurn),
            MedalObjective(name: "Second", hexes: [HexCoord(5, 2)], side: .british, timing: .startOfTurn, requires: "Front"),
        ]
        var s = game(sc)
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 4)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 0, "not until the start of the British turn")
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.medalCount(.british), 1)
        // Leaving loses it at once.
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 3)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 0)
    }

    func testSecondLineNeedsTheFirst() {
        var sc = miniScenario([inf(.british, 5, 2), inf(.german, 11, 0)])
        sc.medalsToWin = 9
        sc.medalObjectives = [
            MedalObjective(name: "Front", hexes: [HexCoord(5, 4)], side: .british, timing: .startOfTurn),
            MedalObjective(name: "Second", hexes: [HexCoord(5, 2)], side: .british, timing: .startOfTurn, requires: "Front"),
        ]
        let s = game(sc)
        XCTAssertEqual(s.medalCount(.british), 0, "second line alone does not count")
    }

    func testMajorityObjectiveWithInitialHolder() throws {
        var sc = miniScenario([inf(.british, 3, 6), inf(.british, 4, 6), inf(.german, 3, 4), inf(.german, 11, 0)])
        sc.medalsToWin = 9
        sc.medalObjectives = [MedalObjective(name: "Hill", hexes: [HexCoord(3, 4), HexCoord(4, 4), HexCoord(5, 4)],
                                             kind: .majority, timing: .startOfTurn, value: 2, initialHolder: .german)]
        var s = game(sc)
        XCTAssertEqual(s.medalCount(.german), 2)
        try play(&s)
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(4, 5)), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(3, 5)), to: &s)
        XCTAssertEqual(s.medalCount(.german), 2)
        // Majority means strictly more hexes: tie it, and the Germans lose it at once.
        var t = s
        t.units[t.units.firstIndex { $0.id == 2 }!].position = HexCoord(4, 4)
        GameEngine.updateObjectives(&t, &dummy)
        XCTAssertEqual(t.medalCount(.german), 0)
    }
    var dummy: [GameEvent] = []

    func testPermanentStartOfTurnObjectiveIsKept() throws {
        var sc = miniScenario([inf(.british, 5, 2), inf(.german, 11, 0)])
        sc.medalsToWin = 9
        sc.medalObjectives = [MedalObjective(name: "Pimple", hexes: [HexCoord(5, 2)], side: .british, kind: .permanent, timing: .startOfTurn)]
        var s = game(sc)
        XCTAssertEqual(s.medalCount(.british), 1, "held at the start of the first British turn")
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 3)), to: &s)
        XCTAssertEqual(s.medalCount(.british), 1)
    }

    // MARK: Breakthrough, Recon, Time Pressure

    func testBreakthroughExitScoresAMedal() throws {
        var sc = miniScenario([inf(.british, 5, 1), inf(.german, 11, 10)])
        sc.breakthroughSide = .british
        var s = game(sc)
        try play(&s)
        XCTAssertFalse(GameEngine.canExit(1, in: s), "not on the German baseline yet")
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 0)), to: &s)
        XCTAssertTrue(GameEngine.canExit(1, in: s))
        try GameEngine.apply(.exitBattlefield(unitID: 1), to: &s)
        XCTAssertNil(s.unit(1))
        XCTAssertEqual(s.medalCount(.british), 1)
    }

    func testReconDrawsTwoAndKeepsOne() throws {
        let recon = [CardDefinition(id: "recon_centre", name: "Recon Centre", text: "", sectors: [.centre], count: 1, copies: 20)]
        var s = game(miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)]), cards: recon)
        let handBefore = s.hand(.british).count
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.pendingReconDraw.count, 2)
        XCTAssertEqual(s.activeSide, .british, "the turn passes after the choice")
        XCTAssertThrowsError(try GameEngine.apply(.endTurn, to: &s))
        let keep = s.pendingReconDraw[1]
        try GameEngine.apply(.keepCommandCard(keep.id), to: &s)
        XCTAssertEqual(s.hand(.british).count, handBefore)
        XCTAssertTrue(s.hand(.british).contains { $0.id == keep.id })
        XCTAssertEqual(s.activeSide, .german)
    }

    func testTimePressureMedalInsteadOfSecondCard() throws {
        let recon = [CardDefinition(id: "recon_left", name: "Recon Left", text: "", sectors: [.left], count: 1, copies: 20)]
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)])
        sc.firstSide = .german
        sc.timePressureSide = .german
        sc.medalsToWin = 3
        var s = game(sc, cards: recon)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        try GameEngine.apply(.takeTimePressureMedal, to: &s)
        XCTAssertEqual(s.medalCount(.german), 1)
        XCTAssertEqual(s.hand(.german).count, 4)
    }

    // MARK: Reserve artillery

    func testArtilleryUsesAnOrderSpendsHQAndFiresFirst() throws {
        let probe = [CardDefinition(id: "probe_centre", name: "Probe Centre", text: "", sectors: [.centre], count: 2, copies: 20)]
        var sc = miniScenario([inf(.british, 5, 9), inf(.british, 6, 9), inf(.german, 5, 2), inf(.german, 6, 2)])
        sc.british = SideAssets(commandCards: 4, combatCards: 0, hq: 5, artillery: 3)
        var s = game(sc, cards: probe)
        try play(&s)
        XCTAssertFalse(GameEngine.canOrderArtillery(at: HexCoord(0, 2), in: s), "left section: not ordered by this card")
        XCTAssertTrue(GameEngine.canOrderArtillery(at: HexCoord(5, 2), in: s))
        XCTAssertEqual(GameEngine.maxTargetingDice(for: .british, in: s), 3)
        let ev = try GameEngine.apply(.artillery(target: HexCoord(5, 2), dice: 3), to: &s)
        XCTAssertEqual(s.hqCount(.british) - ev.reduce(0) { if case .hqGained(_, let n) = $1 { return $0 + n }; return $0 }, 2)
        XCTAssertThrowsError(try GameEngine.apply(.artillery(target: HexCoord(5, 2), dice: 1), to: &s))
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "battle has begun: no more movement")
        // The artillery used one of the Probe card's two orders, in the centre section.
        XCTAssertEqual(s.orderEntries.map(\.id), [GameEngine.artilleryOrderID])
        XCTAssertTrue(GameEngine.canAct(s.unit(2)!, in: s))
        var t = s
        t.ordered.insert(1)
        t.orderEntries.append(OrderEntry(id: 1, hex: HexCoord(5, 9), kind: .infantry))
        XCTAssertFalse(GameEngine.canAct(t.unit(2)!, in: t), "no order left for a second unit")
    }

    func testAssaultCannotOrderArtillery() throws {
        let assault = [CardDefinition(id: "assault_centre", name: "Assault Centre", text: "", sectors: [.centre], count: 99, copies: 20)]
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 2)])
        sc.british = SideAssets(commandCards: 4, combatCards: 0, hq: 5, artillery: 3)
        var s = game(sc, cards: assault)
        try play(&s)
        XCTAssertFalse(GameEngine.canOrderArtillery(at: HexCoord(5, 2), in: s))
    }

    func testObservationAdvantageGivesAFreeDie() {
        var sc = miniScenario([inf(.british, 9, 1), inf(.british, 10, 2), inf(.german, 2, 0)])
        sc.british = SideAssets(commandCards: 4, combatCards: 0, hq: 0, artillery: 4)
        sc.observation = ObservationRule(name: "Dump", hexes: [HexCoord(9, 0), HexCoord(10, 0)], includeAdjacent: true)
        let s = game(sc)
        XCTAssertEqual(GameEngine.observationAdvantage(in: s), .british)
        XCTAssertEqual(GameEngine.maxTargetingDice(for: .british, in: s), 1, "no HQ, but the first die is free")
    }

    func testTemplateNumbersAreClockwiseFromTheFiringSide() {
        let t = HexCoord(5, 5)
        let b = GameEngine.templateHexes(around: t, firedBy: .british)
        XCTAssertEqual(b[0].row, 4)     // 1: up-right (towards the Germans)
        XCTAssertEqual(b[1], HexCoord(6, 5))
        XCTAssertEqual(b[4], HexCoord(4, 5))
        let g = GameEngine.templateHexes(around: t, firedBy: .german)
        XCTAssertEqual(g[0].row, 6)     // 1: towards the British, on the German's right
        XCTAssertEqual(Set(b), Set(g))
    }

    func testDevastatingHitLeavesACrater() throws {
        var found = false
        for seed in UInt64(1)...400 {
            var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 4), inf(.german, 11, 0)])
            sc.british = SideAssets(commandCards: 4, combatCards: 0, hq: 6, artillery: 6)
            var s = game(sc, seed: seed)
            try play(&s)
            let ev = try GameEngine.apply(.artillery(target: HexCoord(5, 4), dice: 6), to: &s)
            guard case .artilleryFired(_, _, let dice, _)? = ev.first(where: { if case .artilleryFired = $0 { return true }; return false }) else { continue }
            let counts = Dictionary(grouping: dice, by: { $0 }).mapValues(\.count)
            if counts.values.contains(where: { $0 >= 3 }) {
                XCTAssertTrue(s.map.craters.contains(HexCoord(5, 4)))
                found = true
                break
            } else {
                XCTAssertFalse(s.map.craters.contains(HexCoord(5, 4)))
            }
        }
        XCTAssertTrue(found)
    }

    // MARK: No-Man's-Land, first player, deck

    func testNoMansLandShellingOnlyCratersCountryside() {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)], rows: (0..<11).map { $0 == 5 ? "f.f.f.f.f.f." : "............" })
        sc.wire = [HexCoord(1, 4)]
        sc.noMansLandRows = [4, 5, 6]
        sc.shellingSide = .british
        for seed in UInt64(1)...30 {
            let s = game(sc, seed: seed)
            XCTAssertFalse(s.map.craters.isEmpty)
            for c in s.map.craters {
                XCTAssertTrue([4, 5, 6].contains(c.row))
                XCTAssertEqual(s.map.terrain(at: c), .open)
            }
            if s.map.craters.contains(HexCoord(1, 4)) { XCTAssertFalse(s.map.wire.contains(HexCoord(1, 4))) }
        }
    }

    func testRollForFirstPlayer() {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)])
        sc.rollForFirstPlayer = true
        var firsts = Set<Side>()
        for seed in UInt64(1)...40 { firsts.insert(game(sc, seed: seed).activeSide) }
        XCTAssertEqual(firsts, [.british, .german])
    }

    func testCommandDeckIsShared() {
        let s = GameEngine.newGame(scenario: Scenarios.demo, seed: 5)
        let ids = s.hand(.british).map(\.id) + s.hand(.german).map(\.id) + s.commandDeck.map(\.id)
        XCTAssertEqual(ids.count, 58)
        XCTAssertEqual(Set(ids).count, 58, "one deck: no card is in two places")
    }

    func testPerSideAssets() {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)])
        sc.british = SideAssets(commandCards: 6, combatCards: 0, hq: 10, artillery: 4)
        sc.german = SideAssets(commandCards: 5, combatCards: 0, hq: 7, artillery: 5)
        let s = game(sc, cards: CardLibrary.standard)
        XCTAssertEqual(s.hand(.british).count, 6)
        XCTAssertEqual(s.hand(.german).count, 5)
        XCTAssertEqual(s.hqCount(.british), 10)
        XCTAssertEqual(s.scenarioRules.artilleryStrength(.german), 5)
    }

    // MARK: The rulebook scenarios on this Mac (skipped where they are not installed)

    func testInstalledScenariosLoadAndPlay() throws {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("RedAlertHD/LocalContent/Scenarios")
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
              !files.isEmpty else { throw XCTSkip("No local scenario files") }
        for url in files.filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let sc = try JSONDecoder().decode(ScenarioDefinition.self, from: Data(contentsOf: url))
            XCTAssertEqual(sc.rows.count, sc.height, url.lastPathComponent)
            var s = GameEngine.newGame(scenario: sc, seed: 7)
            XCTAssertEqual(s.units.count, sc.units.count, "\(url.lastPathComponent): every unit on a playable hex")
            XCTAssertEqual(Set(s.units.map(\.position)).count, s.units.count, "\(url.lastPathComponent): no stacking")
            var steps = 0
            while s.winner == nil && steps < 4000, let c = SimpleAI.nextCommand(in: s) {
                XCTAssertNoThrow(try GameEngine.apply(c, to: &s), "\(url.lastPathComponent) step \(steps): \(c)")
                steps += 1
            }
            XCTAssertGreaterThan(s.turn, 1, url.lastPathComponent)
        }
    }
}
