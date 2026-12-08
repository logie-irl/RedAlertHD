import XCTest
@testable import GameCore

/// Plays the computer against itself at different levels and prints how each pairing went.
/// It asserts only that every game is legal: the table is for tuning `AIDifficulty.weights`.
/// Read it with: swift test --filter LevelBalance 2>&1 | grep LEVELS
final class LevelBalanceTests: XCTestCase {
    /// One game. Returns the winner (nil if nobody won in time) and the medals of each seat.
    private func play(_ scenario: ScenarioDefinition, seed: UInt64, british: AIDifficulty, german: AIDifficulty) -> (Side?, Int, Int) {
        var s = GameEngine.newGame(scenario: scenario, seed: seed)
        var steps = 0
        while s.winner == nil && steps < 4000 {
            let level = s.choosingSide == .british ? british : german
            guard let cmd = SimpleAI.nextCommand(in: s, difficulty: level) else { break }
            do { _ = try GameEngine.apply(cmd, to: &s) } catch {
                XCTFail("\(scenario.name), seed \(seed): \(cmd) refused: \(error)")
                break
            }
            steps += 1
        }
        return (s.winner, s.medalCount(.british), s.medalCount(.german))
    }

    func testReportLevelsAgainstEachOther() {
        let pairs: [(AIDifficulty, AIDifficulty)] = [
            (.veteran, .recruit), (.commander, .veteran), (.fieldMarshal, .commander), (.fieldMarshal, .recruit), (.commander, .recruit),
        ]
        var grounds: [ScenarioDefinition] = []
        for (i, ground) in SkirmishOptions.Ground.allCases.enumerated() {
            var o = SkirmishOptions()
            o.ground = ground
            o.year = 1915 + i
            grounds.append(Skirmish.make(o, seed: UInt64(300 + i)))
        }
        for (stronger, weaker) in pairs {
            var wins = 0, losses = 0, unfinished = 0, medalsFor = 0, medalsAgainst = 0
            for (g, scenario) in grounds.enumerated() {
                for round in 0..<4 {
                    let seed = UInt64(1000 + g * 10 + round)
                    // Each ground and seed is played from both seats, so the map favours neither level.
                    for strongerIsBritish in [true, false] {
                        let (winner, b, gm) = play(scenario, seed: seed, british: strongerIsBritish ? stronger : weaker,
                                                   german: strongerIsBritish ? weaker : stronger)
                        let seat: Side = strongerIsBritish ? .british : .german
                        if winner == nil { unfinished += 1 } else if winner == seat { wins += 1 } else { losses += 1 }
                        medalsFor += strongerIsBritish ? b : gm
                        medalsAgainst += strongerIsBritish ? gm : b
                    }
                }
            }
            print("LEVELS \(stronger.displayName) v \(weaker.displayName): won \(wins), lost \(losses), unfinished \(unfinished); medals \(medalsFor) to \(medalsAgainst)")
        }
    }
}

final class IdleTurnTests: XCTestCase {
    /// A cautious level must not pass turn after turn with every unit standing still.
    func testARecruitDoesNotSitOutTheOpeningTurns() throws {
        var o = SkirmishOptions()
        o.year = 1915
        var s = GameEngine.newGame(scenario: Skirmish.make(o, seed: 44), seed: 44)
        var acted = 0, turns = 0, steps = 0
        var didSomething = false
        while s.winner == nil && turns < 8 && steps < 600 {
            guard let cmd = SimpleAI.nextCommand(in: s, difficulty: .recruit) else { break }
            switch cmd {
            case .move, .attack, .attackWithCard, .crossFire, .artillery: didSomething = true
            case .endTurn, .endTurnChoosing:
                turns += 1
                if didSomething { acted += 1 }
                didSomething = false
            default: break
            }
            try GameEngine.apply(cmd, to: &s)
            steps += 1
        }
        XCTAssertGreaterThanOrEqual(acted, turns - 2, "the Recruit stood idle in \(turns - acted) of \(turns) turns")
    }
}
