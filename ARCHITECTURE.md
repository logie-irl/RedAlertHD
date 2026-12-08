# Architecture

> Inherited from The Great War 3.0. The module layout and the engine flow still hold; anything about trenches, soldiers, artillery or nations describes code that the conversion replaces (see ROADMAP.md).

## Principles
1. **The rules engine is the single source of truth.** `GameState` is a value type and changes only through `GameEngine.apply(_:to:)`.
2. **Commands in, events out.** Players and the AI emit `Command` values (`playCard`, `move`, `attack`, `endTurn`). The engine validates each one, throws a `RuleError` if it is illegal, and returns `[GameEvent]` for rendering and logging.
3. **Determinism.** All randomness comes from `SeededRNG` (SplitMix64), which is stored inside `GameState`. The same seed and command history always reproduce the same battle (`SaveGame.replay`). This underpins tests, replays and future lock-step multiplayer.
4. **UI cannot cheat.** Rendering reads state and plays events. The view model only calls engine queries (`legalMoves`, `attackOptions`, `canAct`) and `apply`. The AI uses the same API and sees only public state plus its own hand.

## Modules
The brief lists about 20 modules. Phase 1 folds them into three SwiftPM targets, with folders or files standing in for the logical modules until they grow:

| Logical module | Location |
|---|---|
| GameCore / RulesEngine / Combat | `GameCore/GameEngine.swift`, `GameState.swift` |
| HexGrid, Battlefield | `GameCore/Hex.swift` (offset odd-r coords, cube maths, LOS lines, sectors) |
| Terrain | `GameCore/Terrain.swift` (`TerrainRules` table: move cost, stop, cover, LOS) |
| Units, Cards | `GameCore/Model.swift` (`UnitKind.def` holds configurable stats; cards load from JSON) |
| ArtificialIntelligence | `GameCore/SimpleAI.swift` |
| Scenarios | `GameCore/Scenario.swift` (Codable `ScenarioDefinition`, character-coded map rows) |
| Persistence | `GameCore/Persistence.swift` |
| Rendering | `RedAlertApp/Rendering/` (BattleScene, UnitNode, TerrainArt, Effects) |
| UserInterface, App | `RedAlertApp/UserInterface/`, `App/`, `GameViewModel.swift` |
| Tests | `Tests/GameCoreTests` |
| Audio, Networking, ScenarioEditor, Artillery | not started (see ROADMAP) |

When a module grows beyond a file, split it into its own SwiftPM target. `GameCore` must never import SwiftUI, SpriteKit or AppKit.

## Data flow
```
click → BattleScene.onHexClick → GameViewModel.hexClicked
      → GameEngine.apply(Command, &state) → [GameEvent]
      → BattleScene.play(events)  (tracers, smoke; uses pre-update node positions)
      → BattleScene.sync(state, highlights)  (positions, casualties, eligible rings)
AI:   Task.detached { SimpleAI.nextCommand(snapshot) } → same apply() path on the main actor
```

## Decisions log
- **SwiftPM package instead of a hand-written `.xcodeproj`.** Xcode opens it natively, it diffs cleanly, and it was the only format that could be authored without Xcode. Revisit when we need entitlements, an asset catalogue or App Store bundling.
- **XCTest over Swift Testing**, so the core also builds on Linux CI toolchains.
- **The Phase 2–4 steps of a turn are interleaved per unit.** Order, move and fire are allowed in any order per unit, while the engine still enforces the card's order limit, a single move, and "moved more than 1 hex means no fire". Revisit against the reference rules.
- **Pointy-top odd-r hexes**, 12 columns × 11 rows by default. Maps of any size are supported through `ScenarioDefinition.width/height`.
- **Sectors** are computed from column thirds with a one-to-two column overlap, so hexes can belong to two sectors.
