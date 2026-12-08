import XCTest
@testable import GameCore

/// Combat Cards and the HQ economy.
final class CombatCardTests: XCTestCase {
    func card(_ id: String) -> CombatCard {
        CombatLibrary.makeDeck(from: CombatLibrary.standard.filter { $0.id == id })[0]
    }

    func inf(_ side: Side, _ c: Int, _ r: Int, _ s: Int? = nil) -> UnitPlacement {
        UnitPlacement(side: side, kind: .infantry, col: c, row: r, strength: s)
    }

    /// A mini game with no random combat cards dealt; tests hand out exactly what they need.
    func game(_ u: [UnitPlacement], seed: UInt64 = 1, cards: [CardDefinition] = allSectorsCard) -> GameState {
        GameEngine.newGame(scenario: miniScenario(u), seed: seed, cards: cards, combatCards: [])
    }

    /// Hand out cards with distinct instance ids (two copies of a card are two different cards).
    func give(_ s: inout GameState, _ side: Side, _ ids: [String], hq: Int) {
        s.combatHands[side] = ids.enumerated().map { i, id in
            var c = card(id)
            c.id = "\(id)#\(i + 1)"
            return c
        }
        s.hq[side] = hq
    }

    func testLibraryDecodesAndDeals() {
        XCTAssertEqual(CombatLibrary.standard.reduce(0) { $0 + $1.copies }, 40)
        let s = GameEngine.newGame(scenario: Scenarios.demo, seed: 4)
        XCTAssertEqual(s.combatHand(.british).count, 2)
        XCTAssertEqual(s.combatHand(.german).count, 2)
        XCTAssertEqual(s.combatDeck.count, 36)
    }

    func testDefaultEndTurnDrawsACard() throws {
        var s = GameEngine.newGame(scenario: Scenarios.demo, seed: 4)
        let hq = s.hqCount(.british)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let events = try GameEngine.apply(.endTurn, to: &s)
        XCTAssertEqual(s.combatHand(.british).count, 3)
        XCTAssertEqual(s.hqCount(.british), hq)
        XCTAssertTrue(events.contains(.combatCardDrawn(side: .british)))
    }

    func testTakeHQAndImprovedLogistics() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["improved_logistics"], hq: 0)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: true, logisticsCardID: s.combatHand(.british)[0].id)), to: &s)
        XCTAssertEqual(s.hqCount(.british), 4)
        XCTAssertTrue(s.combatHand(.british).isEmpty)
        XCTAssertEqual(s.combatDiscard.count, 1)
        // Plain take-HQ.
        try GameEngine.apply(.playCard(s.hand(.german)[0].id), to: &s)
        try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: true)), to: &s)
        XCTAssertEqual(s.hqCount(.german), 2)
    }

    func testTurnInCardForHQ() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["lice", "three_on_a_match"], hq: 1)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let lice = s.combatHand(.british)[0].id
        try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: true, turnInCardID: lice)), to: &s)
        XCTAssertEqual(s.hqCount(.british), 1 + 1 + 2)
        XCTAssertEqual(s.combatHand(.british).count, 1)
    }

    func testCannotTurnInAfterPlayingACard() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["three_on_a_match", "lice"], hq: 3)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: 2), to: &s)
        let lice = s.combatHand(.british)[0].id
        XCTAssertThrowsError(try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: true, turnInCardID: lice)), to: &s))
    }

    func testHandLimit() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["lice", "lice", "lice", "lice", "lice"], hq: 0)
        s.combatDeck = [card("hand_grenade")]
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: false)), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .handFull)
        }
        try GameEngine.apply(.endTurn, to: &s)       // default falls back to taking HQ
        XCTAssertEqual(s.hqCount(.british), 2)
        XCTAssertEqual(s.combatHand(.british).count, 5)
    }

    func testDiscardsReshuffleWhenDeckRunsOut() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        s.combatDeck = []
        s.combatDiscard = [card("lice")]
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.endTurnChoosing(EndTurnChoice(takeHQ: false)), to: &s)
        XCTAssertEqual(s.combatHand(.british).map(\.definitionID), ["lice"])
        XCTAssertTrue(s.combatDiscard.isEmpty)
    }

    func testOneCombatCardPerOwnTurnAndCostIsPaid() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0), inf(.german, 8, 0)])
        give(&s, .british, ["three_on_a_match", "three_on_a_match"], hq: 1)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let events = try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: 2), to: &s)
        XCTAssertEqual(s.hqCount(.british), 0)
        XCTAssertTrue(events.contains { if case .combatCardRolled = $0 { return true }; return false })
        s.hq[.british] = 5
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: 3), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .combatCardAlreadyPlayed)
        }
    }

    func testCannotAffordCard() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0, 1)])
        give(&s, .british, ["stretcher_bearer"], hq: 1)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: 2), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .notEnoughHQ)
        }
        XCTAssertEqual(s.combatHand(.british).count, 1, "a refused card stays in hand")
    }

    func testWithCommandCardsOnlyBeforeOrders() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0)])
        give(&s, .british, ["three_on_a_match"], hq: 3)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(5, 8)), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: 2), to: &s))
    }

    func testPhysicianRestoresFigures() throws {
        var s = game([inf(.british, 5, 9, 1), inf(.german, 5, 0)])
        give(&s, .british, ["physician"], hq: 5)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let events = try GameEngine.apply(.playCombatCardWith(cardID: s.combatHand(.british)[0].id,
                                                              choice: CardChoice(unitID: 1, amount: 3)), to: &s)
        XCTAssertEqual(s.unit(1)?.strength, 4)
        XCTAssertEqual(s.hqCount(.british), 2, "1 HQ per figure")
        XCTAssertTrue(events.contains(.unitRecovered(id: 1, figures: 3)))
        XCTAssertTrue(s.ordered.contains(1), "the treated unit is an ordered unit")
    }

    func testStretcherBearerRemovesWithoutMedal() throws {
        var s = game([inf(.british, 5, 9), inf(.german, 5, 0, 1), inf(.german, 8, 0)])
        give(&s, .british, ["stretcher_bearer"], hq: 3)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let id = s.combatHand(.british)[0].id
        XCTAssertThrowsError(try GameEngine.apply(.playCombatCard(cardID: id, targetID: 3), to: &s), "only a unit on its last figure")
        try GameEngine.apply(.playCombatCard(cardID: id, targetID: 2), to: &s)
        XCTAssertNil(s.unit(2))
        XCTAssertEqual(s.medalCount(.british), 0)
        XCTAssertEqual(s.hqCount(.british), 1)
    }

    func testMachineGunBarrageAddsDieAndSecondAttack() throws {
        let mg = UnitPlacement(side: .british, kind: .machineGun, col: 5, row: 7, strength: nil)
        var s = game([mg, inf(.german, 5, 4), inf(.german, 0, 0)])
        give(&s, .british, ["machine_gun_barrage"], hq: 2)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        let before = GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 }!.dice
        try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: nil), to: &s)
        let after = GameEngine.attackOptions(for: 1, in: s).first { $0.targetID == 2 }!
        XCTAssertEqual(after.dice, before + 1)
        XCTAssertTrue(GameEngine.legalMoves(for: 1, in: s).isEmpty, "barraging machine guns do not move")
        try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
        if s.unit(2) != nil, GameEngine.attackOptions(for: 1, in: s).contains(where: { $0.targetID == 2 }) {
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            XCTAssertTrue(GameEngine.attackOptions(for: 1, in: s).isEmpty, "only two attacks")
        }
    }

    func testMessengerPigeonsOrdersOtherSections() throws {
        let left = [CardDefinition(id: "probe_left", name: "Probe Left", text: "", sectors: [.left], count: 2, copies: 8)]
        var s = game([inf(.british, 0, 9), inf(.british, 5, 9), inf(.german, 6, 0)], cards: left)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        var plain = s
        XCTAssertThrowsError(try GameEngine.apply(.move(unitID: 2, to: HexCoord(5, 8)), to: &plain))
        give(&s, .british, ["messenger_pigeons"], hq: 2)
        try GameEngine.apply(.playCombatCard(cardID: s.combatHand(.british)[0].id, targetID: nil), to: &s)
        try GameEngine.apply(.move(unitID: 2, to: HexCoord(5, 8)), to: &s)
        try GameEngine.apply(.move(unitID: 1, to: HexCoord(0, 8)), to: &s)
    }

    func testHandGrenadeOnlyInCloseCombat() throws {
        var s = game([inf(.british, 5, 7), inf(.german, 5, 5), inf(.german, 0, 0)])
        give(&s, .british, ["hand_grenade"], hq: 2)
        try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
        XCTAssertThrowsError(try GameEngine.apply(.attackWithCard(unitID: 1, targetID: 2, cardID: s.combatHand(.british)[0].id), to: &s)) {
            XCTAssertEqual($0 as? RuleError, .wrongTiming)
        }
        XCTAssertEqual(s.combatHand(.british).count, 1)
        // Close: +2 dice.
        let t = s.unit(2)!
        var adj = s
        adj.units[adj.units.firstIndex { $0.id == 1 }!].position = HexCoord(5, 6)
        let base = GameEngine.preview(attacker: adj.unit(1)!, target: t, in: adj)!.dice
        let boosted = GameEngine.preview(attacker: adj.unit(1)!, target: t, in: adj, modifiers: .forCard(.handGrenade))!.dice
        XCTAssertEqual(boosted, base + 2)
    }

    func testButtAndBayonetReaction() throws {
        var reacted = false
        for seed in UInt64(1)...300 {
            var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.german, 0, 0)], seed: seed)
            give(&s, .german, ["butt_and_bayonet"], hq: 2)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard let r = s.pendingReaction else { continue }
            XCTAssertEqual(r.side, .german)
            XCTAssertEqual(s.unit(2)?.position, HexCoord(5, 5))
            XCTAssertThrowsError(try GameEngine.apply(.endTurn, to: &s)) { XCTAssertEqual($0 as? RuleError, .reactionPending) }
            let events = try GameEngine.apply(.react(cardID: r.cardID), to: &s)
            XCTAssertTrue(events.contains { if case .diceRolled(let a, let t, let f) = $0 { return a == 2 && t == 1 && f.count == 4 }; return false },
                          "battle back with 3 + 1 dice")
            let gained = events.reduce(0) { if case .hqGained(.german, let n) = $1 { return $0 + n }; return $0 }
            XCTAssertEqual(s.hqCount(.german), gained, "2 HQ paid")
            XCTAssertTrue(s.combatPlayedOnEnemyTurn)
            reacted = true
            break
        }
        XCTAssertTrue(reacted)
    }

    func testNoReactionWithoutHQ() throws {
        for seed in UInt64(1)...100 {
            var s = game([inf(.british, 5, 6), inf(.german, 5, 5), inf(.german, 0, 0)], seed: seed)
            give(&s, .german, ["butt_and_bayonet"], hq: 0)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            XCTAssertNil(s.pendingReaction)
        }
    }

    func testDeclineReaction() throws {
        for seed in UInt64(1)...300 {
            var s = game([inf(.british, 5, 7), inf(.german, 5, 5), inf(.german, 0, 0)], seed: seed)
            give(&s, .german, ["return_fire"], hq: 2)
            try GameEngine.apply(.playCard(s.hand(.british)[0].id), to: &s)
            try GameEngine.apply(.attack(unitID: 1, targetID: 2), to: &s)
            guard s.pendingReaction != nil else { continue }
            try GameEngine.apply(.declineReaction, to: &s)
            XCTAssertNil(s.pendingReaction)
            XCTAssertEqual(s.combatHand(.german).count, 1)
            try GameEngine.apply(.endTurn, to: &s)
            return
        }
        XCTFail("no return-fire offer in 300 seeds")
    }

    func testAIGameWithCombatCardsReplays() throws {
        var s = GameEngine.newGame(scenario: Scenarios.demo, seed: 21)
        var steps = 0
        var played = 0
        while s.winner == nil && steps < 3000, let c = SimpleAI.nextCommand(in: s) {
            if case .playCombatCard = c { played += 1 }
            if case .attackWithCard = c { played += 1 }
            if case .react = c { played += 1 }
            try GameEngine.apply(c, to: &s)
            steps += 1
        }
        XCTAssertGreaterThan(played, 0, "the AI should use combat cards")
        let replayed = try SaveGame.replay(scenario: Scenarios.demo, seed: 21, commands: s.history)
        XCTAssertEqual(replayed.log, s.log)
    }
}

/// Victory medals: only a unit's last figure or an objective changes the count.
final class MedalTests: XCTestCase {
    func testMedalsOnlyForEliminationsAndObjectives() throws {
        for seed in UInt64(1)...4 {
            var s = GameEngine.newGame(scenario: Scenarios.demo, seed: seed)
            var steps = 0
            while s.winner == nil && steps < 2500, let c = SimpleAI.nextCommand(in: s) {
                let before = Dictionary(uniqueKeysWithValues: Side.allCases.map { ($0, s.medalCount($0)) })
                let events = try GameEngine.apply(c, to: &s)
                for side in Side.allCases {
                    var expected = before[side]!
                    func worth(_ name: String) -> Int { s.objectives.first { $0.name == name }?.value ?? 1 }
                    for e in events {
                        switch e {
                        case .unitDestroyed(_, let by) where by == side: expected += 1
                        case .objectiveTaken(let n, let t) where t == side: expected += worth(n)
                        case .objectiveLost(let n, let t) where t == side: expected -= worth(n)
                        case .medalAwarded(let t, _) where t == side: expected += 1
                        default: break
                        }
                    }
                    XCTAssertEqual(s.medalCount(side), expected, "seed \(seed) step \(steps): \(events)")
                }
                // A hit that leaves figures standing never awards a medal by itself.
                for e in events { if case .unitHit(let id, _, let remaining) = e, remaining > 0 { XCTAssertNotNil(s.unit(id)) } }
                steps += 1
            }
        }
    }
}
