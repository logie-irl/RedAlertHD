import XCTest
@testable import GameCore

/// French Army Expansion: special personnel, nations, fortified positions.
final class FrenchArmyTests: XCTestCase {
    func unit(_ side: Side, _ kind: UnitKind, _ c: Int, _ r: Int, _ sp: Specialist? = nil, strength: Int? = nil) -> UnitPlacement {
        var p = UnitPlacement(side: side, kind: kind, col: c, row: r, strength: strength)
        p.specialist = sp
        return p
    }

    func game(_ u: [UnitPlacement], seed: UInt64 = 1) -> GameState {
        GameEngine.newGame(scenario: miniScenario(u), seed: seed, cards: allSectorsCard, combatCards: [])
    }

    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    func testABomberIsASpecialistAndOldSavesStillLoad() throws {
        let s = game([UnitPlacement(side: .british, kind: .infantry, col: 5, row: 8, bomber: true),
                      unit(.british, .infantry, 6, 8, .officer), unit(.german, .infantry, 0, 0)])
        XCTAssertEqual(s.unit(1)?.specialist, .bomber)
        XCTAssertTrue(s.unit(1)?.bomber == true)
        XCTAssertEqual(s.unit(2)?.specialist, .officer)
        XCTAssertFalse(s.unit(2)?.bomber == true)
        let back = try SaveGame.decode(try SaveGame.encode(s))
        XCTAssertEqual(back.unit(1)?.specialist, .bomber)
        XCTAssertEqual(back.unit(2)?.specialist, .officer)
        // A unit saved by an older build, with the Bomber as a flag.
        let old = #"{"id":7,"side":"british","kind":"infantry","position":{"col":1,"row":2},"strength":3,"bomber":true,"fullStrength":4}"#
        let u = try JSONDecoder().decode(BattleUnit.self, from: Data(old.utf8))
        XCTAssertEqual(u.specialist, .bomber)
        // A figure only joins the kind of unit it belongs with.
        let wrong = game([unit(.british, .machineGun, 5, 8, .officer), unit(.british, .infantry, 6, 8, .heavyWeapons), unit(.german, .infantry, 0, 0)])
        XCTAssertNil(wrong.unit(1)?.specialist)
        XCTAssertNil(wrong.unit(2)?.specialist)
    }

    func testLightMachineGunMarksmanAndLoaderDice() throws {
        var s = game([unit(.british, .infantry, 5, 7, .lightMachineGun), unit(.british, .infantry, 3, 7),
                      unit(.british, .infantry, 7, 7, .marksman), unit(.british, .machineGun, 9, 7, .heavyWeapons),
                      unit(.german, .infantry, 5, 5), unit(.german, .infantry, 3, 5), unit(.german, .infantry, 7, 5),
                      unit(.german, .infantry, 9, 5), unit(.german, .infantry, 5, 6)])
        try play(&s)
        func dice(_ a: Int, _ t: Int) throws -> Int {
            try XCTUnwrap(GameEngine.preview(attacker: XCTUnwrap(s.unit(a)), target: XCTUnwrap(s.unit(t)), in: s)).dice
        }
        XCTAssertEqual(try dice(1, 9), 4, "Light Machine Gun: 4 dice in close combat")
        XCTAssertEqual(try dice(2, 6), 2, "plain infantry at range 2")
        XCTAssertEqual(try dice(3, 7), 3, "Marksman: one more die when the unit has not moved")
        XCTAssertEqual(try dice(4, 8), 4, "Loader: a machine gun rolls 4 at range 2")
        // The Light Machine Gun's range-2 shot, taken from its own column where nothing is in the way.
        var open = game([unit(.british, .infantry, 5, 7, .lightMachineGun), unit(.british, .machineGun, 7, 7), unit(.german, .infantry, 6, 5)])
        try play(&open)
        let lmg = try XCTUnwrap(GameEngine.preview(attacker: XCTUnwrap(open.unit(1)), target: XCTUnwrap(open.unit(3)), in: open))
        XCTAssertEqual(lmg.dice, 3)
        // It may cross fire with a machine gun unit.
        XCTAssertTrue(try XCTUnwrap(open.unit(1)).canCrossFire)
        XCTAssertNotNil(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: open))
    }

    func testEliteMovesTwoAndBattles() throws {
        for elite in [true, false] {
            var s = game([unit(.british, .infantry, 5, 9, elite ? .elite : nil), unit(.german, .infantry, 5, 5)])
            try play(&s)
            let two = try XCTUnwrap(GameEngine.legalMoves(for: 1, in: s).first { $0.value == 2 && $0.key.row == 7 }).key
            try GameEngine.apply(.move(unitID: 1, to: two), to: &s)
            XCTAssertEqual(GameEngine.attackOptions(for: 1, in: s).isEmpty, !elite)
        }
    }

    func testOfficerMovesThreeAndFightsTwice() throws {
        var mover = game([unit(.british, .infantry, 5, 9, .officer), unit(.british, .infantry, 2, 9), unit(.german, .infantry, 0, 0)])
        try play(&mover)
        XCTAssertEqual(GameEngine.legalMoves(for: 1, in: mover).values.max(), 3)
        XCTAssertEqual(GameEngine.legalMoves(for: 2, in: mover).values.max(), 2)

        for seed in UInt64(1)...300 {
            var s = game([unit(.british, .infantry, 5, 7, .officer), unit(.german, .infantry, 5, 6, strength: 1),
                          unit(.german, .infantry, 5, 5), unit(.german, .infantry, 0, 0), unit(.german, .infantry, 11, 0)], seed: seed)
            try play(&s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil, let offer = s.pendingAdvance else { continue }
            XCTAssertTrue(offer.furyContinues, "the Officer earns a second close combat")
            try GameEngine.apply(.advance(unitID: 1), to: &s)
            let again = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 3 })
            XCTAssertTrue(again.isClose)
            XCTAssertEqual(again.dice, 3, "an ordinary close combat: no Battle Fury die")
            try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s)
            XCTAssertFalse(s.pendingAdvance?.furyContinues ?? false, "only one extra combat")
            return
        }
        XCTFail("the first close combat never cleared the hex")
    }

    func testFlameThrowerTargetsMayNotIgnoreFlags() throws {
        var s = game([unit(.british, .infantry, 5, 7, .flamethrower), unit(.british, .infantry, 3, 7),
                      unit(.german, .infantry, 5, 6), unit(.german, .infantry, 3, 6)])
        s.map.setTerrain(.trench, at: HexCoord(5, 6))
        s.map.setTerrain(.trench, at: HexCoord(3, 6))
        try play(&s)
        let plain = try XCTUnwrap(GameEngine.preview(attacker: XCTUnwrap(s.unit(2)), target: XCTUnwrap(s.unit(4)), in: s))
        let flame = try XCTUnwrap(GameEngine.preview(attacker: XCTUnwrap(s.unit(1)), target: XCTUnwrap(s.unit(3)), in: s))
        XCTAssertGreaterThan(plain.ignoreFlags, 0)
        XCTAssertEqual(flame.ignoreFlags, 0)
    }

    func testCasualtyCheckRollsOnceAndADeadlyRemovesTheFigure() throws {
        var kept = false, lost = false
        for seed in UInt64(1)...500 where !(kept && lost) {
            var s = game([unit(.british, .infantry, 5, 7), unit(.german, .infantry, 5, 5, .elite), unit(.german, .infantry, 0, 0)], seed: seed)
            try play(&s)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            let checks = ev.compactMap { e -> (Int, Bool)? in
                if case .specialistChecked(_, let roll, let gone) = e { return (roll, gone) }
                return nil
            }
            let hit = ev.contains { if case .unitHit = $0 { return true } else { return false } }
            guard let u = s.unit(2) else { XCTAssertTrue(checks.isEmpty, "no check when the unit is wiped out"); continue }
            guard hit else { XCTAssertTrue(checks.isEmpty, "no loss, no check"); continue }
            XCTAssertEqual(checks.count, 1, "one die, however many figures fell")
            XCTAssertEqual(checks[0].1, DieFace(roll: checks[0].0) == .deadly)
            XCTAssertEqual(u.specialist == nil, checks[0].1)
            XCTAssertEqual(s.medalCount(.british), 0, "no medal for the figure")
            if checks[0].1 {
                lost = true
                XCTAssertEqual(GameEngine.moveAndFireLimit(u, in: s), 1, "the unit is plain infantry again at once")
            } else {
                kept = true
            }
        }
        XCTAssertTrue(kept && lost, "both outcomes should turn up in 500 seeds")
    }

    func testChoosingAdditionalPersonnelAtSetUp() throws {
        var def = miniScenario([unit(.british, .infantry, 5, 8), unit(.british, .machineGun, 6, 8), unit(.british, .infantry, 7, 8, .bomber),
                                unit(.german, .infantry, 5, 2)])
        def.bomberPlacement = [BomberPlacement(side: .british, count: 2, allowed: [.officer, .heavyWeapons])]
        var s = GameEngine.newGame(scenario: def, seed: 1, cards: allSectorsCard, combatCards: [])
        XCTAssertEqual(s.phase, .setup)
        XCTAssertEqual(GameEngine.specialistHosts(for: .officer, in: s).map(\.id), [1], "infantry without a figure")
        XCTAssertEqual(GameEngine.specialistHosts(for: .heavyWeapons, in: s).map(\.id), [2])
        XCTAssertTrue(GameEngine.specialistHosts(for: .elite, in: s).isEmpty, "not on this side's list")
        XCTAssertThrowsError(try GameEngine.apply(.placeSpecialist(unitID: 2, type: .officer), to: &s), "wrong kind of unit")
        XCTAssertThrowsError(try GameEngine.apply(.placeSpecialist(unitID: 3, type: .officer), to: &s), "already has a figure")
        XCTAssertThrowsError(try GameEngine.apply(.placeSpecialist(unitID: 4, type: .officer), to: &s), "the other side's unit")
        // The AI makes a legal choice, and the save taken during set-up keeps what is still to place.
        let pick = try XCTUnwrap(SimpleAI.nextCommand(in: s))
        try GameEngine.apply(pick, to: &s)
        XCTAssertEqual(s.unit(1)?.specialist, .officer)
        let back = try SaveGame.decode(try SaveGame.encode(s))
        XCTAssertEqual(back.pendingBombers, s.pendingBombers)
        XCTAssertEqual(back.phase, .setup)
        try GameEngine.apply(.placeSpecialist(unitID: 2, type: .heavyWeapons), to: &s)
        XCTAssertEqual(s.phase, .playCard)
        XCTAssertEqual(s.unit(2)?.specialist, .heavyWeapons)
    }

    func testFortifiedPositionAddsToTheTerrain() {
        var s = game([unit(.british, .infantry, 5, 8), unit(.german, .infantry, 5, 2)])
        let trench = HexCoord(5, 2), field = HexCoord(7, 2)
        s.map.setTerrain(.trench, at: trench)
        let before = s.map.rules(at: trench), open = s.map.rules(at: field)
        s.map.fortified = [trench, field]
        let after = s.map.rules(at: trench), dug = s.map.rules(at: field)
        XCTAssertEqual(after.ignoreSoldiersRanged, before.ignoreSoldiersRanged + 1)
        XCTAssertEqual(after.ignoreSoldiersClose, before.ignoreSoldiersClose + 1)
        XCTAssertEqual(dug.ignoreSoldiersRanged, open.ignoreSoldiersRanged + 1)
        XCTAssertEqual(dug.ignoreFlagsRanged, open.ignoreFlagsRanged + 1)
        XCTAssertTrue(s.map.describe(trench).contains("fortified"))
    }

    func testAFrenchSideIsNamedAndSuppliedAsFrench() {
        var def = miniScenario([unit(.british, .infantry, 5, 8), unit(.british, .machineGun, 6, 8), unit(.german, .infantry, 5, 2)])
        def.nations = ["british": .french]
        let s = GameEngine.newGame(scenario: def, seed: 4, cards: allSectorsCard, combatCards: [])
        XCTAssertEqual(s.nation(of: .british), .french)
        XCTAssertEqual(s.nation(of: .german), .german)
        for u in s.units where u.side == .british {
            XCTAssertTrue(UnitNames.frenchDivisions.contains { u.name.hasSuffix(", " + $0) }, u.name)
        }
        XCTAssertTrue(Specialist.available(to: .french).contains(.flamethrower))
        XCTAssertFalse(Specialist.available(to: .british).contains(.flamethrower), "the British have no flame-thrower")
    }
}
