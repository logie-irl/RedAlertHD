import XCTest
@testable import GameCore

/// Machine Gun Cross Fire: two or more ordered machine guns fire at one enemy unit with a single roll.
final class CrossFireTests: XCTestCase {
    func combat(_ id: String) -> CombatCard {
        CombatLibrary.makeDeck(from: CombatLibrary.standard).first { $0.definitionID == id }!
    }

    func mg(_ side: Side, _ c: Int, _ r: Int) -> UnitPlacement {
        UnitPlacement(side: side, kind: .machineGun, col: c, row: r, strength: nil)
    }

    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s)
    }

    /// Two British guns (#1, #2), a German infantry unit (#3) in front of them, and a spare German (#4)
    /// far away so a kill does not end the battle.
    func game(seed: UInt64 = 1, extra: [UnitPlacement] = []) -> GameState {
        let units = [mg(.british, 4, 8), mg(.british, 6, 8), inf(.german, 5, 5), inf(.german, 0, 0)] + extra
        return GameEngine.newGame(scenario: miniScenario(units), seed: seed, cards: allSectorsCard, combatCards: [])
    }

    func give(_ s: inout GameState, _ side: Side, _ ids: [String], hq: Int) {
        s.combatHands[side] = ids.enumerated().map { i, id in
            var c = combat(id)
            c.id = "\(id)#\(i + 1)"
            return c
        }
        s.hq[side] = hq
    }

    func play(_ s: inout GameState) throws {
        try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
    }

    func rolled(_ events: [GameEvent]) -> [[Int]] {
        events.compactMap { e -> [Int]? in
            if case .diceRolled(_, _, let f) = e { return f }
            return nil
        }
    }

    func testDiceAreAddedAndRolledOnce() throws {
        var s = game()
        try play(&s)
        let a = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 3 })
        let b = try XCTUnwrap(GameEngine.attackOptions(for: 2, in: s).first { $0.targetID == 3 })
        let both = try XCTUnwrap(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s))
        XCTAssertEqual(both.dice, a.dice + b.dice)
        XCTAssertFalse(both.isClose)
        XCTAssertEqual(Set(GameEngine.crossFireCandidates(for: 1, in: s).map(\.id)), [2])

        let ev = try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s)
        XCTAssertTrue(ev.contains(.crossFire(attackers: [1, 2], target: 3, dice: [a.dice, b.dice])))
        XCTAssertEqual(rolled(ev).count, 1, "one roll for both guns")
        XCTAssertEqual(rolled(ev).first?.count, a.dice + b.dice)
        XCTAssertTrue(s.attacked.contains(1) && s.attacked.contains(2), "both guns have battled")
        XCTAssertTrue(s.ordered.contains(1) && s.ordered.contains(2))
        XCTAssertNil(s.attackInProgress)
        XCTAssertThrowsError(try GameEngine.apply(.attack(unitID: 2, targetID: 3), to: &s))
        XCTAssertTrue(GameEngine.crossFireCandidates(for: 1, in: s).isEmpty)
    }

    /// Cover counts once against the whole roll, not once per gun.
    func testCoverAppliesOnceToTheCombinedRoll() throws {
        var sawTwoFlags = false
        for seed in UInt64(1)...120 {
            var s = game(seed: seed)
            s.map.setTerrain(.trench, at: HexCoord(5, 5))
            try play(&s)
            let single = try XCTUnwrap(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 3 })
            let both = try XCTUnwrap(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s))
            XCTAssertEqual(both.ignoreFlags, single.ignoreFlags)
            XCTAssertEqual(both.ignoreSoldiers, single.ignoreSoldiers)
            XCTAssertTrue(single.ignoreFlags > 0 || single.ignoreSoldiers > 0, "a trench protects its occupant")

            let ev = try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s)
            let faces = try XCTUnwrap(rolled(ev).first).map(DieFace.init(roll:))
            let o = Dice.score(faces, close: false, ignoreSoldiers: both.ignoreSoldiers, ignoreFlags: both.ignoreFlags)
            guard o.hits < 4 else {
                XCTAssertNil(s.unit(3), "four hits wipe the unit out")
                continue
            }
            XCTAssertEqual(s.unit(3)?.strength, 4 - o.hits)
            let retreats = ev.filter { if case .unitRetreated(3, _, _) = $0 { return true } else { return false } }.count
            XCTAssertEqual(retreats, o.flags, "flags beyond the one the trench ignores each force a retreat")
            if faces.filter({ $0 == .flag }).count >= 2 { sawTwoFlags = true }
        }
        XCTAssertTrue(sawTwoFlags, "no roll with two flags in 120 seeds")
    }

    func testBodyArmourAnswersTheWholeRoll() throws {
        for seed in UInt64(1)...300 {
            var s = game(seed: seed)
            give(&s, .german, ["body_armour"], hq: 1)
            try play(&s)
            let ev = try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s)
            guard s.pendingReaction?.window == .rangedRolled else { continue }
            let bursts = rolled(ev).first?.filter { DieFace(roll: $0) == .burst }.count ?? 0
            XCTAssertEqual(s.unit(3)?.strength, 4, "results wait for the answer")
            XCTAssertEqual(s.attackInProgress?.partnerIDs, [2])
            // A save taken in the middle of the window keeps the cross fire.
            let back = try SaveGame.decode(try SaveGame.encode(s))
            XCTAssertEqual(back.attackInProgress?.attackerIDs, [1, 2])

            let after = try GameEngine.apply(.react(cardID: "body_armour#1"), to: &s)
            XCTAssertTrue(after.contains(.soldierHitsCancelled(id: 3)))
            XCTAssertEqual(s.unit(3)?.strength ?? 0, max(0, 4 - bursts), "only the Bursts hit, from either gun")
            XCTAssertNil(s.pendingReaction)
            return
        }
        XCTFail("no Soldier hit rolled in 300 seeds")
    }

    func testReturnFireIsOfferedOnceAgainstOneOfTheGuns() throws {
        for seed in UInt64(1)...300 {
            var s = game(seed: seed)
            give(&s, .german, ["return_fire"], hq: 2)
            try play(&s)
            try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s)
            guard let r = s.pendingReaction, r.window == .rangedResolved else { continue }
            XCTAssertTrue([1, 2].contains(r.attackerID ?? 0))
            XCTAssertEqual(r.defenderID, 3)
            let ev = try GameEngine.apply(.react(cardID: "return_fire#1"), to: &s)
            XCTAssertEqual(rolled(ev).count, 1, "one answering roll")
            XCTAssertNil(s.pendingReaction)
            return
        }
        XCTFail("no return-fire offer in 300 seeds")
    }

    func testWhoMayJoin() throws {
        // A single gun, the same gun twice, infantry, or a gun out of range: refused, nothing changes.
        var s = game(extra: [inf(.british, 5, 9), mg(.british, 0, 10)])     // #5 infantry, #6 a distant gun
        try play(&s)
        for ids in [[1], [1, 1], [1, 5], [1, 6]] {
            XCTAssertThrowsError(try GameEngine.apply(.crossFire(unitIDs: ids, targetID: 3), to: &s), "\(ids)")
            XCTAssertTrue(s.attacked.isEmpty)
            XCTAssertTrue(s.ordered.isEmpty)
            XCTAssertNil(s.attackInProgress)
        }
        XCTAssertNil(GameEngine.crossFirePreview(attackers: [1, 5], target: 3, in: s))
        XCTAssertNil(GameEngine.crossFirePreview(attackers: [1, 6], target: 3, in: s))

        // A gun that has moved may not fire, so it cannot join.
        var moved = game()
        try play(&moved)
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(6, 7)), to: &moved)
        XCTAssertThrowsError(try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &moved))
        XCTAssertFalse(moved.attacked.contains(1), "the lead gun is not used up by a refused cross fire")

        // A gun with an enemy beside it must fight that enemy in close combat.
        var pinned = game(extra: [inf(.german, 6, 7)])                        // #5 beside gun #2
        try play(&pinned)
        XCTAssertEqual(pinned.unit(2)?.position.distance(to: HexCoord(6, 7)), 1)
        XCTAssertThrowsError(try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &pinned))
        XCTAssertFalse(GameEngine.crossFireCandidates(for: 1, in: pinned).contains { $0.id == 2 })

        // A target one of the guns cannot see (a friend in the way) is not offered.
        XCTAssertTrue(GameEngine.crossFireOptions(attackers: [1, 2], in: s).allSatisfy { $0.targetID == 3 || $0.targetID == 4 })
    }

    func testOnlyAsManyGunsAsTheCardOrders() throws {
        // A card that orders one unit cannot put two guns into a cross fire.
        let one = [CardDefinition(id: "one", name: "One", text: "", sectors: [.centre], count: 1, copies: 8)]
        let units = [mg(.british, 5, 8), mg(.british, 6, 8), inf(.german, 5, 5), inf(.german, 0, 0)]
        var s = GameEngine.newGame(scenario: miniScenario(units), seed: 1, cards: one, combatCards: [])
        try play(&s)
        XCTAssertThrowsError(try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s))
        XCTAssertTrue(s.ordered.isEmpty, "the first gun's order is not spent")
        XCTAssertNil(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s), "not offered to the player")
        XCTAssertNil(SimpleAI.crossFireChoice(in: s), "nor proposed by the AI")
        try GameEngine.apply(.attack(unitID: 1, targetID: 3), to: &s)
    }

    func testMachineGunBarrageAddsADiePerGunAndASecondAttack() throws {
        var s = game()
        give(&s, .british, ["machine_gun_barrage"], hq: 2)
        try play(&s)
        let plain = try XCTUnwrap(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s)).dice
        try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: nil), to: &s)
        let barrage = try XCTUnwrap(GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s)).dice
        XCTAssertEqual(barrage, plain + 2, "one extra die for each gun")
        try GameEngine.apply(.crossFire(unitIDs: [1, 2], targetID: 3), to: &s)
        guard s.winner == nil, s.pendingReaction == nil, s.unit(3) != nil,
              GameEngine.crossFirePreview(attackers: [1, 2], target: 3, in: s) != nil else { return }
        // Each gun still has its second attack, together or apart.
        try GameEngine.apply(.crossFire(unitIDs: [2, 1], targetID: 3), to: &s)
        XCTAssertTrue(GameEngine.crossFireCandidates(for: 1, in: s).isEmpty, "only two attacks each")
    }

    func testSameSeedSameResult() throws {
        func run() throws -> ([GameEvent], Int?) {
            var s = game(seed: 77)
            try play(&s)
            let ev = try GameEngine.apply(.crossFire(unitIDs: [2, 1], targetID: 3), to: &s)
            return (ev, s.unit(3)?.strength)
        }
        let a = try run(), b = try run()
        XCTAssertEqual(a.0, b.0)
        XCTAssertEqual(a.1, b.1)
    }

    func testAICrossesFireOnAnEntrenchedUnit() throws {
        var s = game()
        s.map.setTerrain(.trench, at: HexCoord(5, 5))
        try play(&s)
        let choice = try XCTUnwrap(SimpleAI.crossFireChoice(in: s))
        guard case .crossFire(let ids, let target) = choice.command else { return XCTFail("not a cross fire") }
        XCTAssertEqual(Set(ids), [1, 2])
        XCTAssertEqual(target, 3)
        // The command the AI proposes is legal.
        try GameEngine.apply(choice.command, to: &s)
    }
}

/// Unit names and the roll of honour.
final class UnitNameTests: XCTestCase {
    func testEveryUnitHasItsOwnNameFromARealDivision() {
        var units: [UnitPlacement] = []
        for c in 0..<10 { units.append(UnitPlacement(side: .british, kind: c % 4 == 3 ? .machineGun : .infantry, col: c, row: 9)) }
        for c in 0..<10 { units.append(UnitPlacement(side: .german, kind: c % 5 == 4 ? .mortar : .infantry, col: c, row: 1)) }
        let s = GameEngine.newGame(scenario: miniScenario(units), seed: 9, cards: allSectorsCard, combatCards: [])
        let names = s.units.map(\.name)
        XCTAssertEqual(Set(names).count, names.count, "no two units share a name")
        for u in s.units {
            let pool = UnitNames.divisions(of: s.nation(of: u.side))
            XCTAssertTrue(pool.contains { u.name.hasSuffix(", " + $0) }, u.name)
            XCTAssertTrue(u.label.hasSuffix("#\(u.id)"))
        }
        // Same seed, same names; and naming draws nothing from the battle's dice.
        let again = GameEngine.newGame(scenario: miniScenario(units), seed: 9, cards: allSectorsCard, combatCards: [])
        XCTAssertEqual(again.units.map(\.name), names)
        var a = s.rng, b = again.rng
        XCTAssertEqual(a.rollDie(), b.rollDie())
    }

    func testTheFallenAreRecorded() throws {
        for seed in UInt64(1)...200 {
            let units = [UnitPlacement(side: .british, kind: .infantry, col: 5, row: 7),
                         UnitPlacement(side: .german, kind: .infantry, col: 5, row: 6, strength: 1),
                         UnitPlacement(side: .german, kind: .infantry, col: 0, row: 0)]
            var s = GameEngine.newGame(scenario: miniScenario(units), seed: seed, cards: allSectorsCard, combatCards: [])
            let victim = try XCTUnwrap(s.unit(2)?.name)
            XCTAssertNil(s.fallen)
            try GameEngine.apply(.playCard(s.hand(s.activeSide)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.unit(2) == nil else { continue }
            XCTAssertEqual(s.fallen?.map(\.name), [victim])
            XCTAssertEqual(s.fallen?.first?.side, .german)
            XCTAssertEqual(s.fallen?.first?.turn, s.turn)
            let back = try SaveGame.decode(try SaveGame.encode(s))
            XCTAssertEqual(back.fallen, s.fallen)
            return
        }
        XCTFail("the unit was never wiped out")
    }
}
