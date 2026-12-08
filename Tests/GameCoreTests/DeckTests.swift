import XCTest
@testable import GameCore

/// The two base-game decks: inventory by title and physical count, and each card's rules.
final class DeckTests: XCTestCase {

    // MARK: Helpers

    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s)
    }

    /// A deck made only of one title from the real library.
    func only(_ id: String, copies: Int = 12) -> [CardDefinition] {
        var d = CardLibrary.standard.first { $0.id == id }!
        d.copies = copies
        return [d]
    }

    func command(_ id: String) -> CommandCard {
        CardLibrary.makeDeck(from: CardLibrary.standard).first { $0.definitionID == id }!
    }

    func combat(_ id: String) -> CombatCard {
        CombatLibrary.makeDeck(from: CombatLibrary.standard).first { $0.definitionID == id }!
    }

    func game(_ u: [UnitPlacement], seed: UInt64 = 1, cards: [CardDefinition] = allSectorsCard,
              rows: [String]? = nil, edit: (inout ScenarioDefinition) -> Void = { _ in }) -> GameState {
        var sc = miniScenario(u, rows: rows)
        edit(&sc)
        return GameEngine.newGame(scenario: sc, seed: seed, cards: cards, combatCards: [])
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

    func hqGained(_ events: [GameEvent], _ side: Side) -> Int {
        events.reduce(0) { if case .hqGained(let s, let n) = $1, s == side { return $0 + n }; return $0 }
    }

    // MARK: Inventory

    func testCommandDeckInventory() {
        let expected: [String: Int] = [
            "Recon Left": 2, "Recon Centre": 2, "Recon Right": 2,
            "Probe Left": 3, "Probe Centre": 4, "Probe Right": 3,
            "Attack Left": 3, "Attack Centre": 4, "Attack Right": 3,
            "Assault Left": 2, "Assault Centre": 2, "Assault Right": 2,
            "Recon in Force": 4, "Forward": 2, "Out Flanked": 2,
            "Artillery Bombard": 2, "Big Show": 1, "Counter Attack": 2, "Direct From HQ": 3,
            "Infantry Assault": 3, "Replacements": 1, "Rush & Rotation": 1, "Storm of Fire": 3,
            "Strike First": 1, "Whistles & Bugle Calls": 1
        ]
        let deck = CardLibrary.makeDeck(from: CardLibrary.standard)
        XCTAssertEqual(deck.count, 58)
        XCTAssertEqual(Set(deck.map(\.id)).count, 58, "every physical copy has its own id")
        XCTAssertEqual(CardLibrary.standard.count, 25)
        XCTAssertEqual(Dictionary(grouping: deck, by: \.name).mapValues(\.count), expected)
        XCTAssertEqual(deck.filter { !$0.isTactic }.count, 40)
        XCTAssertEqual(Set(deck.filter { !$0.isTactic }.map(\.name)).count, 15)
        XCTAssertEqual(deck.filter(\.isTactic).count, 18)
        XCTAssertEqual(Set(deck.filter(\.isTactic).map(\.name)).count, 10)
    }

    func testCombatDeckInventory() {
        let expected: [String: Int] = [
            "Advance Over the Top": 3, "Battle Fury": 1, "Body Armour": 1, "Box Barrage": 2, "Butt & Bayonet": 5,
            "Combat Card Espionage": 1, "Counter Intelligence": 1, "Gas Attack": 1, "Hand Grenade": 1,
            "Hold at All Costs": 1, "Improved Logistics": 1, "Lice": 1, "Lost Messenger": 1,
            "Machine Gun Barrage": 3, "Mata Hari Spy": 1, "Messenger Pigeons": 1, "Mortar Barrage": 2,
            "Physician": 1, "Reposition": 1, "Return Fire": 2, "Shell Shortage": 1, "Short Supply": 1,
            "Stretcher Bearer": 1, "Surprise Ambush": 1, "Tactician": 1, "Three on a Match": 1,
            "Trench Foot": 1, "Trench Raid": 1, "Wire Cutters": 1
        ]
        let costs: [String: Int] = [
            "Advance Over the Top": 1, "Battle Fury": 1, "Body Armour": 1, "Box Barrage": 2, "Butt & Bayonet": 2,
            "Combat Card Espionage": 2, "Counter Intelligence": 3, "Gas Attack": 3, "Hand Grenade": 2,
            "Hold at All Costs": 2, "Improved Logistics": 0, "Lice": 3, "Lost Messenger": 4,
            "Machine Gun Barrage": 2, "Mata Hari Spy": 2, "Messenger Pigeons": 2, "Mortar Barrage": 2,
            "Physician": 1, "Reposition": 2, "Return Fire": 2, "Shell Shortage": 2, "Short Supply": 3,
            "Stretcher Bearer": 2, "Surprise Ambush": 2, "Tactician": 3, "Trench Foot": 3, "Trench Raid": 2,
            "Wire Cutters": 1
        ]
        let deck = CombatLibrary.makeDeck(from: CombatLibrary.standard)
        XCTAssertEqual(deck.count, 40)
        XCTAssertEqual(Set(deck.map(\.id)).count, 40)
        XCTAssertEqual(CombatLibrary.standard.count, 29)
        XCTAssertEqual(Dictionary(grouping: deck, by: \.name).mapValues(\.count), expected)
        XCTAssertEqual(Set(CombatLibrary.standard.map(\.effect)), Set(CombatEffect.allCases).subtracting(CombatLibrary.house.map(\.effect)), "one title per effect; house cards are outside the published deck")
        for d in CombatLibrary.standard {
            if let cost = costs[d.name] { XCTAssertEqual(d.hqCost, cost, d.name) }
            XCTAssertNotEqual(d.hqCostVerified, false, d.name)
            XCTAssertNotEqual(d.targetVerified, false, d.name)
        }
        // Three on a Match, read from the owner's card: 1 HQ, one enemy soldier unit.
        let match = CombatLibrary.standard.first { $0.name == "Three on a Match" }!
        XCTAssertEqual(match.hqCost, 1)
        XCTAssertEqual(CombatLibrary.standard.first { $0.name == "Physician" }?.maxHQCost, 3)
        XCTAssertEqual(CombatLibrary.standard.first { $0.name == "Combat Card Espionage" }?.aliases, ["Espionage"])
    }

    func testNewGameHoldsBothFullDecks() {
        let s = GameEngine.newGame(scenario: Scenarios.demo, seed: 7)
        XCTAssertEqual(s.hand(.british).count + s.hand(.german).count + s.commandDeck.count, 58)
        XCTAssertEqual(s.combatHand(.british).count + s.combatHand(.german).count + s.combatDeck.count, 40)
    }

    /// Cards are never created or lost: every copy is in a hand, a deck, a discard pile or in play.
    func testAIGamesKeepEveryCardAccountedFor() throws {
        for seed in UInt64(1)...6 {
            var s = GameEngine.newGame(scenario: Scenarios.demo, seed: seed)
            var steps = 0
            while s.winner == nil && steps < 3000, let c = SimpleAI.nextCommand(in: s) {
                XCTAssertNoThrow(try GameEngine.apply(c, to: &s), "seed \(seed) step \(steps): \(c)")
                let command = s.hand(.british).count + s.hand(.german).count + s.commandDeck.count + s.commandDiscard.count
                    + (s.activeCard == nil ? 0 : 1) + s.pendingReconDraw.count
                XCTAssertEqual(command, 58, "seed \(seed) step \(steps)")
                let combatCount = s.combatHand(.british).count + s.combatHand(.german).count + s.combatDeck.count + s.combatDiscard.count
                XCTAssertEqual(combatCount, 40, "seed \(seed) step \(steps)")
                XCTAssertLessThanOrEqual(s.combatHand(.british).count, s.rules.combatHandLimit)
                XCTAssertLessThanOrEqual(s.combatHand(.german).count, s.rules.combatHandLimit)
                XCTAssertGreaterThanOrEqual(s.hqCount(.british), 0)
                XCTAssertGreaterThanOrEqual(s.hqCount(.german), 0)
                steps += 1
            }
            XCTAssertGreaterThan(s.turn, 1)
        }
    }

    // MARK: Section cards

    func testUnitOnASectionLineCountsOnceAndForEitherSection() throws {
        // Recon in Force: 1 unit in each section. Unit 1 stands on the Left/Centre line.
        var s = game([inf(.british, 3, 9), inf(.british, 0, 9), inf(.british, 5, 9), inf(.german, 6, 0)],
                     cards: only("recon_in_force"))
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(3, 8)), to: &s)
        XCTAssertTrue(GameEngine.canAct(s.unit(2)!, in: s), "unit 1 can count for Centre, leaving Left free")
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(0, 8)), to: &s)
        XCTAssertFalse(GameEngine.canAct(s.unit(3)!, in: s), "unit 1 now uses the Centre order; it is not counted twice")
        XCTAssertEqual(s.ordered.count, 2)
    }

    func testReconDrawsTwoButReconInForceDoesNot() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)], cards: only("recon_in_force"))
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertTrue(s.pendingReconDraw.isEmpty)
        XCTAssertEqual(s.activeSide, .german)
    }

    // MARK: Tactic cards

    func testInfantryAssaultOrdersInfantryInOneSection() throws {
        let mg = UnitPlacement(side: .british, kind: .machineGun, col: 6, row: 9, strength: nil)
        var s = game([inf(.british, 5, 9), mg, inf(.british, 0, 9), inf(.german, 5, 0)], cards: only("infantry_assault"))
        try GameEngine.apply(.playCardWith(s.hand(.british)[0].id, CardPlayOptions(sector: .centre)), to: &s)
        XCTAssertTrue(GameEngine.canAct(s.unit(1)!, in: s))
        XCTAssertFalse(GameEngine.canAct(s.unit(2)!, in: s), "machine guns are not infantry")
        XCTAssertFalse(GameEngine.canAct(s.unit(3)!, in: s), "other section")
        XCTAssertEqual(GameEngine.legalMoves(for: 1, in: s).values.max(), 3)
        XCTAssertEqual(GameEngine.moveAndFireLimit(s.unit(1)!, in: s), 2)
    }

    func testStormOfFire() throws {
        var s = game([inf(.british, 5, 7), inf(.german, 5, 5), inf(.british, 2, 5), inf(.german, 3, 5)], cards: only("storm_of_fire"))
        try play(&s)
        XCTAssertFalse(GameEngine.canAct(s.unit(3)!, in: s), "next to an enemy")
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "stays in place")
        XCTAssertEqual(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 }?.dice, 3, "2 dice at range 2, +1")
    }

    func testRushAndRotation() throws {
        var s = game([inf(.british, 2, 9), inf(.british, 8, 9), inf(.german, 5, 0)], cards: only("rush_and_rotation"))
        try play(&s)
        let moves = GameEngine.legalMoves(for: 1, in: s)
        XCTAssertFalse(moves.isEmpty)
        XCTAssertTrue(moves.keys.allSatisfy { $0.distance(to: HexCoord(8, 9)) == 1 }, "must end next to a friendly unit")
        XCTAssertTrue(moves.values.allSatisfy { $0 <= 6 })
        try GameEngine.apply(.move(unitID: 1, to: moves.keys.first!), to: &s)
        XCTAssertFalse(GameEngine.mayBattle(s.unit(1)!, in: s))
    }

    func testWhistlesAndBugleCallsOrdersOneConnectedGroup() throws {
        var s = game([inf(.british, 4, 9), inf(.british, 5, 9), inf(.british, 9, 9), inf(.german, 5, 0)],
                     cards: only("whistles_and_bugle_calls"))
        try play(&s)
        XCTAssertTrue(GameEngine.canAct(s.unit(3)!, in: s), "any group may be chosen")
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(4, 8)), to: &s)
        XCTAssertTrue(GameEngine.canAct(s.unit(2)!, in: s), "same group")
        XCTAssertFalse(GameEngine.canAct(s.unit(3)!, in: s), "a different group")
    }

    func testDirectFromHQChargesPerUnit() throws {
        var s = game([inf(.british, 0, 9), inf(.british, 5, 9), inf(.british, 10, 9), inf(.german, 5, 0)], cards: only("direct_from_hq"))
        s.hq[.british] = 2
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(0, 8)), to: &s)
        XCTAssertEqual(s.hqCount(.british), 1)
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(5, 8)), to: &s)
        XCTAssertEqual(s.hqCount(.british), 0)
        XCTAssertFalse(GameEngine.canAct(s.unit(3)!, in: s), "no HQ left to pay for a third order")
        XCTAssertTrue(s.orderPlan.noHQFromRolls)
    }

    func testCounterAttackMirrorsTheOpponentsCard() throws {
        var s = game([inf(.british, 0, 9), inf(.german, 5, 0)])
        s.hands[.british] = [command("probe_left")]
        s.hands[.german] = [command("counter_attack"), command("attack_centre")]
        var early = s
        early.activeSide = .german
        XCTAssertThrowsError(try GameEngine.apply(.playCard(command("counter_attack").id), to: &early)) {
            XCTAssertEqual($0 as? RuleError, .nothingToCopy)
        }
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        try GameEngine.apply(.playCard(command("counter_attack").id), to: &s)
        XCTAssertEqual(s.orderPlan.card?.name, "Probe Right")
        XCTAssertEqual(s.orderPlan.card?.sectors, [.right])
        XCTAssertEqual(s.orderPlan.totalOrders, 2)
    }

    func testBigShowRollsOneDiePerCardAndReshuffles() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        s.hands[.british] = [command("big_show")] + s.hand(.british).prefix(3)
        s.commandDiscard = [command("forward")]
        let events = try GameEngine.apply(.playCard(command("big_show").id), to: &s)
        XCTAssertTrue(events.contains { if case .tacticRolled(_, let f) = $0 { return f.count == 4 }; return false })
        XCTAssertTrue(events.contains(.decksReshuffled))
        XCTAssertTrue(s.commandDiscard.isEmpty)
        XCTAssertEqual(s.orderPlan.bonusDice, 1)
        XCTAssertEqual(s.hand(.british).count, 3, "cards in hand stay there")
    }

    func testReplacementsRestoreFiguresAndOrderThoseUnits() throws {
        for seed in UInt64(1)...60 {
            var s = game([inf(.british, 5, 9, 1), inf(.british, 8, 9), inf(.german, 5, 0)], seed: seed, cards: only("replacements"))
            try play(&s)
            guard s.pendingReplacements != nil else { continue }
            XCTAssertThrowsError(try GameEngine.apply(.assignReplacement(unitID: 2), to: &s), "full-strength unit")
            var guardCount = 0
            while s.pendingReplacements != nil && guardCount < 10 {
                try GameEngine.apply(.assignReplacement(unitID: 1), to: &s)
                guardCount += 1
            }
            XCTAssertGreaterThan(s.unit(1)!.strength, 1)
            XCTAssertLessThanOrEqual(s.unit(1)!.strength, 4, "never beyond original strength")
            XCTAssertTrue(GameEngine.canAct(s.unit(1)!, in: s))
            XCTAssertFalse(GameEngine.canAct(s.unit(2)!, in: s))
            return
        }
        XCTFail("no replacement figures rolled in 60 seeds")
    }

    func testArtilleryBombardFiresTwiceForOnePayment() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 2), inf(.german, 9, 2)], cards: only("artillery_bombard")) {
            $0.british = SideAssets(commandCards: 4, combatCards: 0, hq: 5, artillery: 3)
        }
        try GameEngine.apply(.playCardWith(s.hand(.british)[0].id, CardPlayOptions(bombardMode: .artilleryTwice)), to: &s)
        XCTAssertFalse(GameEngine.canAct(s.unit(1)!, in: s), "this mode orders only the artillery")
        let first = try GameEngine.apply(.artillery(target: HexCoord(5, 2), dice: 3), to: &s)
        let afterFirst = s.hqCount(.british)
        XCTAssertEqual(afterFirst, 5 - 3 + hqGained(first, .british))
        guard s.winner == nil else { return }
        let second = try GameEngine.apply(.artillery(target: HexCoord(9, 2), dice: 3), to: &s)
        XCTAssertEqual(s.hqCount(.british), afterFirst + hqGained(second, .british), "the second attack is not paid for")
        guard s.winner == nil else { return }
        XCTAssertThrowsError(try GameEngine.apply(.artillery(target: HexCoord(5, 2), dice: 1), to: &s))
    }

    func testStrikeFirstBattlesBeforeTheAttackerAndDrawsFirst() throws {
        var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.british, 0, 9), inf(.german, 0, 0)])
        let strike = command("strike_first")
        s.hands[.german, default: []].append(strike)
        try play(&s)
        let declared = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .closeCombatDeclared)
        XCTAssertEqual(s.pendingReaction?.options, [strike.id])
        XCTAssertFalse(declared.contains { if case .diceRolled = $0 { return true }; return false }, "offered before the attacker rolls")
        let events = try GameEngine.apply(.react(cardID: strike.id), to: &s)
        let rolls = events.compactMap { e -> Int? in if case .diceRolled(let a, _, _) = e { return a }; return nil }
        XCTAssertEqual(rolls.first, 2, "the defender battles first")
        XCTAssertEqual(s.hand(.german).count, 4)
        if s.pendingReaction != nil { try GameEngine.apply(.declineReaction, to: &s) }
        guard s.winner == nil else { return }
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 5, "the Strike First player draws a replacement")
    }

    // MARK: Combat cards: reactions

    func testSurpriseAmbushIsOfferedBeforeTheRoll() throws {
        var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.british, 0, 9), inf(.german, 0, 0)])
        give(&s, .german, ["surprise_ambush", "butt_and_bayonet"], hq: 2)
        try play(&s)
        let declared = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .closeCombatDeclared, "Butt & Bayonet is not offered yet")
        XCTAssertEqual(s.pendingReaction?.options, ["surprise_ambush#1"])
        XCTAssertFalse(declared.contains { if case .diceRolled = $0 { return true }; return false })
        let events = try GameEngine.apply(.react(cardID: "surprise_ambush#1"), to: &s)
        let first = events.compactMap { e -> (Int, Int)? in if case .diceRolled(let a, _, let f) = e { return (a, f.count) }; return nil }.first
        XCTAssertEqual(first?.0, 2)
        XCTAssertEqual(first?.1, 4, "3 dice + 1")
        XCTAssertNil(s.pendingReaction, "one reaction card per turn: no Butt & Bayonet offer afterwards")
    }

    func testButtAndBayonetWaitsUntilTheAttackIsResolved() throws {
        for seed in UInt64(1)...200 {
            var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.british, 0, 9), inf(.german, 0, 0)], seed: seed)
            give(&s, .german, ["butt_and_bayonet"], hq: 2)
            try play(&s)
            let events = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            XCTAssertTrue(events.contains { if case .diceRolled(1, 2, _) = $0 { return true }; return false }, "the attack rolls first")
            if let r = s.pendingReaction {
                XCTAssertEqual(r.window, .closeCombatResolved)
                XCTAssertEqual(s.unit(2)?.position, HexCoord(5, 5), "only if it survived without retreating")
                return
            }
        }
        XCTFail("no offer in 200 seeds")
    }

    func testBodyArmourCancelsSoldierHits() throws {
        for seed in UInt64(1)...300 {
            var s = game([inf(.british, 5, 7), inf(.german, 5, 5), inf(.german, 0, 0)], seed: seed)
            give(&s, .german, ["body_armour"], hq: 1)
            try play(&s)
            let ev = try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.pendingReaction?.window == .rangedRolled else { continue }
            var bursts = 0
            for e in ev { if case .diceRolled(_, _, let f) = e { bursts = f.filter { DieFace(roll: $0) == .burst }.count } }
            XCTAssertEqual(s.unit(2)?.strength, 4, "results wait for the answer")
            let after = try GameEngine.apply(.react(cardID: "body_armour#1"), to: &s)
            XCTAssertTrue(after.contains(.soldierHitsCancelled(id: 2)))
            XCTAssertEqual(s.unit(2)?.strength, 4 - bursts, "only the Bursts hit")
            return
        }
        XCTFail("no Soldier hit rolled in 300 seeds")
    }

    func testTrenchFootSendsTheUnitBack() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .german, ["trench_foot"], hq: 3)
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 8)), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .unitMoved)
        try GameEngine.apply(.react(cardID: "trench_foot#1"), to: &s)
        XCTAssertEqual(s.unit(1)?.position, HexCoord(5, 9))
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty)
        XCTAssertFalse(GameEngine.mayBattle(s.unit(1)!, in: s))
        XCTAssertEqual(s.hqCount(.german), 0)
    }

    func testHoldAtAllCostsIgnoresEveryFlag() throws {
        var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.british, 0, 9), inf(.german, 0, 0)])
        give(&s, .german, ["hold_at_all_costs"], hq: 2)
        try play(&s)
        try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .commandPlayed, "offered in answer to the Command card")
        XCTAssertFalse(s.attacked.contains(1), "the attack waits")
        let events = try GameEngine.apply(.react(cardID: "hold_at_all_costs#1"), to: &s)
        XCTAssertEqual(s.holdAtAllCosts, .german)
        XCTAssertTrue(s.attacked.contains(1), "the waiting attack then goes ahead")
        XCTAssertFalse(events.contains { if case .unitRetreated(2, _, _) = $0 { return true }; return false })
        guard s.winner == nil, s.pendingAdvance == nil else { return }
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertNil(s.holdAtAllCosts, "lasts for that turn only")
    }

    func testLostMessengerCutsOrdersToOne() throws {
        var s = game([inf(.british, 4, 9), inf(.british, 5, 9), inf(.british, 6, 9), inf(.german, 5, 0)], cards: only("attack_centre"))
        give(&s, .german, ["lost_messenger"], hq: 4)
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(4, 8)), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .commandPlayed)
        let events = try GameEngine.apply(.react(cardID: "lost_messenger#1"), to: &s)
        XCTAssertTrue(events.contains(.ordersReduced(side: .british)))
        XCTAssertEqual(s.orderPlan.totalOrders, 1)
        XCTAssertTrue(s.ordered.contains(1), "the first order still goes through")
        XCTAssertFalse(GameEngine.canAct(s.unit(2)!, in: s))
    }

    func testLostMessengerIsNotOfferedAgainstAnAssault() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)], cards: only("assault_centre"))
        give(&s, .german, ["lost_messenger"], hq: 4)
        try play(&s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 8)), to: &s)
        XCTAssertNil(s.pendingReaction)
    }

    func testLostMessengerReturnsTheCombatCardAndItsCost() throws {
        let mg = UnitPlacement(side: .british, kind: .machineGun, col: 5, row: 9, strength: nil)
        var s = game([mg, inf(.german, 5, 0)], cards: only("probe_centre"))
        give(&s, .british, ["machine_gun_barrage"], hq: 2)
        give(&s, .german, ["lost_messenger"], hq: 4)
        try play(&s)
        try GameEngine.apply(.playCombatCard(cardID: "machine_gun_barrage#1", targetID: nil), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .commandPlayed)
        let events = try GameEngine.apply(.react(cardID: "lost_messenger#1"), to: &s)
        XCTAssertTrue(events.contains(.combatCardRefunded(side: .british, card: "Machine Gun Barrage")))
        XCTAssertEqual(s.combatHand(.british).map(\.id), ["machine_gun_barrage#1"])
        XCTAssertEqual(s.hqCount(.british), 2)
        XCTAssertTrue(s.effects.isEmpty)
    }

    func testShellShortageRemovesTwoTargetingDice() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 2)], cards: only("probe_centre")) {
            $0.british = SideAssets(commandCards: 4, combatCards: 0, hq: 5, artillery: 3)
        }
        give(&s, .german, ["shell_shortage"], hq: 2)
        try play(&s)
        let declared = try GameEngine.apply(.artillery(target: HexCoord(5, 2), dice: 3), to: &s)
        XCTAssertEqual(s.pendingReaction?.window, .artilleryDeclared)
        XCTAssertFalse(declared.contains { if case .artilleryFired = $0 { return true }; return false }, "before the roll")
        let events = try GameEngine.apply(.react(cardID: "shell_shortage#1"), to: &s)
        XCTAssertTrue(events.contains { if case .artilleryFired(_, _, let t, _) = $0 { return t.count == 1 }; return false })
    }

    // MARK: Combat cards: your own turn

    func testTacticianMovesTheSection() throws {
        var s = game([inf(.british, 10, 9), inf(.german, 5, 0)], cards: only("probe_left"))
        give(&s, .british, ["tactician"], hq: 3)
        try play(&s)
        XCTAssertFalse(GameEngine.canAct(s.unit(1)!, in: s))
        try GameEngine.apply(.playCombatCardWith(cardID: "tactician#1", choice: CardChoice(sector: .right)), to: &s)
        XCTAssertTrue(GameEngine.canAct(s.unit(1)!, in: s))
        XCTAssertEqual(s.orderPlan.totalOrders, 2, "the allowance is unchanged")
    }

    func testGasAttackForcesFlags() throws {
        let rows = (0..<11).map { $0 == 5 ? ".....t......" : "............" }
        var s = game([inf(.british, 5, 7), inf(.german, 5, 5)], rows: rows)
        give(&s, .british, ["gas_attack"], hq: 3)
        try play(&s)
        XCTAssertGreaterThan(GameEngine.preview(attacker: s.unit(1)!, target: s.unit(2)!, in: s)!.ignoreFlags, 0)
        try GameEngine.apply(.playCombatCard(cardID: "gas_attack#1", targetID: nil), to: &s)
        XCTAssertEqual(GameEngine.preview(attacker: s.unit(1)!, target: s.unit(2)!, in: s)!.ignoreFlags, 0)
    }

    func testAdvanceOverTheTopGivesBonusHexes() throws {
        for seed in UInt64(1)...100 {
            var s = game([inf(.british, 5, 9), inf(.german, 5, 0)], seed: seed)
            give(&s, .british, ["advance_over_the_top"], hq: 1)
            try play(&s)
            try GameEngine.apply(.playCombatCard(cardID: "advance_over_the_top#1", targetID: nil), to: &s)
            let events = try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 8)), to: &s)
            var bonus = -1
            for e in events { if case .extraMoveRolled(1, let f, let n) = e { XCTAssertEqual(f.count, 2); bonus = n } }
            XCTAssertGreaterThanOrEqual(bonus, 0, "two dice are rolled after the move")
            guard bonus > 0 else { XCTAssertNil(s.pendingExtraMove); continue }
            let more = GameEngine.legalMoves(for: 1, in: s)
            XCTAssertFalse(more.isEmpty)
            XCTAssertTrue(more.values.allSatisfy { $0 <= bonus })
            try GameEngine.apply(.move(unitID: 1, to: more.keys.first!), to: &s)
            XCTAssertNil(s.pendingExtraMove)
            XCTAssertEqual(s.moved[1], 1, "eligibility to battle comes from the original move")
            return
        }
        XCTFail("no Soldier rolled in 100 seeds")
    }

    func testCounterIntelligenceRecoversACardPlayableThisTurn() throws {
        var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.german, 0, 0)])
        give(&s, .british, ["counter_intelligence"], hq: 5)
        let grenade = combat("hand_grenade")
        s.combatDiscard = [grenade]
        try play(&s)
        try GameEngine.apply(.playCombatCardWith(cardID: "counter_intelligence#1", choice: CardChoice(cardID: grenade.id)), to: &s)
        XCTAssertEqual(s.combatHand(.british).map(\.id), [grenade.id])
        XCTAssertEqual(s.hqCount(.british), 2)
        XCTAssertNoThrow(try GameEngine.apply(.attackWithCard(unitID: 1, targetID: 2, cardID: grenade.id), to: &s),
                         "the recovered card may be played the same turn")
        XCTAssertTrue(s.combatHand(.british).isEmpty)
    }

    func testEspionageDiscardsAllButOneSampledCard() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .german, ["lice", "hand_grenade", "return_fire"], hq: 0)
        give(&s, .british, ["combat_card_espionage"], hq: 2)
        s.combatHands[.british]![0].id = "combat_card_espionage#9"
        try play(&s)
        try GameEngine.apply(.playCombatCard(cardID: "combat_card_espionage#9", targetID: nil), to: &s)
        let pc = try XCTUnwrap(s.pendingChoice)
        XCTAssertEqual(pc.cards.count, 3)
        XCTAssertEqual(s.choosingSide, .british)
        XCTAssertThrowsError(try GameEngine.apply(.endTurn, to: &s))
        try GameEngine.apply(.chooseCard(pc.cards[0]), to: &s)
        XCTAssertEqual(s.combatHand(.german).map(\.id), [pc.cards[0]])
        XCTAssertEqual(s.combatDiscard.count, 3)
    }

    func testMataHariHandRecoversOneExtraCardPerTurn() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["mata_hari_spy"], hq: 2)
        try play(&s)
        try GameEngine.apply(.playCombatCard(cardID: "mata_hari_spy#1", targetID: nil), to: &s)
        let pc = try XCTUnwrap(s.pendingChoice)
        XCTAssertEqual(pc.cards.count, 3)
        try GameEngine.apply(.chooseCard(pc.cards[0]), to: &s)
        XCTAssertEqual(s.hand(.german).count, 2)
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 3, "replacement plus one extra")
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 4, "back to the starting size")
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        try play(&s)
        try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.hand(.german).count, 4, "and no further")
    }

    func testShortSupplyOwnerChoosesTheBaselineHex() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 5), inf(.german, 0, 0)])
        give(&s, .british, ["short_supply"], hq: 3)
        try play(&s)
        try GameEngine.apply(.playCombatCard(cardID: "short_supply#1", targetID: 2), to: &s)
        let pc = try XCTUnwrap(s.pendingChoice)
        XCTAssertEqual(pc.side, .german, "the unit's owner chooses")
        XCTAssertEqual(s.choosingSide, .german)
        XCTAssertTrue(pc.hexes.allSatisfy { $0.row == 0 })
        try GameEngine.apply(.chooseHex(pc.hexes[0]), to: &s)
        XCTAssertEqual(s.unit(2)?.position, pc.hexes[0])
    }

    func testTrenchRaidMovesFourAndMayReturn() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["trench_raid"], hq: 2)
        try play(&s)
        try GameEngine.apply(.playCombatCard(cardID: "trench_raid#1", targetID: 1), to: &s)
        XCTAssertTrue(s.ordered.contains(1))
        XCTAssertEqual(GameEngine.legalMoves(for: 1, in: s).values.max(), 4)
        XCTAssertEqual(GameEngine.moveAndFireLimit(s.unit(1)!, in: s), 4)
        XCTAssertFalse(GameEngine.canReturnRaider(in: s), "only after its combat")
    }

    func testRepositionLetsATeamMoveThree() throws {
        let mg = UnitPlacement(side: .british, kind: .machineGun, col: 5, row: 9, strength: nil)
        var s = game([mg, inf(.german, 5, 0)])
        give(&s, .british, ["reposition"], hq: 2)
        try play(&s)
        XCTAssertEqual(GameEngine.legalMoves(for: 1, in: s).values.max(), 1)
        try GameEngine.apply(.playCombatCard(cardID: "reposition#1", targetID: nil), to: &s)
        XCTAssertEqual(GameEngine.legalMoves(for: 1, in: s).values.max(), 3)
    }

    func testWireCuttersRemoveWireAndTheUnitStillBattles() throws {
        var s = game([inf(.british, 5, 8), inf(.german, 5, 5)]) { $0.wire = [HexCoord(5, 7)] }
        give(&s, .british, ["wire_cutters"], hq: 1)
        try play(&s)
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: "wire_cutters#1", targetID: nil), to: &s), "no unit in wire yet")
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 7)), to: &s)
        XCTAssertEqual(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 }?.dice, 1, "battling from wire: 2 − 1")
        try GameEngine.apply(.playCombatCard(cardID: "wire_cutters#1", targetID: nil), to: &s)
        XCTAssertFalse(s.map.hasWire(HexCoord(5, 7)))
        XCTAssertEqual(GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 }?.dice, 2)
    }

    func testCombatHandLimitCanBeSetByTheScenario() throws {
        var sc = miniScenario([inf(.british, 5, 9), inf(.german, 5, 0)])
        sc.combatHandLimit = 3
        let s = GameEngine.newGame(scenario: sc, seed: 1, cards: allSectorsCard, combatCards: [])
        XCTAssertEqual(s.rules.combatHandLimit, 3)
    }
}
