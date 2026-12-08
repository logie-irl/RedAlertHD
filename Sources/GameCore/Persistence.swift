import Foundation

public enum SaveGame {
    public static func encode(_ s: GameState) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(s)
    }

    public static func decode(_ d: Data) throws -> GameState {
        try JSONDecoder().decode(GameState.self, from: d)
    }

    /// Rebuild a battle from its seed and command history (replays / desync checks).
    public static func replay(scenario: ScenarioDefinition, seed: UInt64, commands: [Command],
                              cards: [CardDefinition] = CardLibrary.standard,
                              combatCards: [CombatCardDefinition] = CombatLibrary.standard) throws -> GameState {
        var s = GameEngine.newGame(scenario: scenario, seed: seed, cards: cards, combatCards: combatCards)
        for c in commands { try GameEngine.apply(c, to: &s) }
        return s
    }
}
