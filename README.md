# Red Alert

A native macOS game (Swift, SwiftUI, SpriteKit) of Richard Borg's board game
*Red Alert: Space Fleet Warfare* (PSC Games, 2019): two fleets, a hex star-field,
command cards, combat cards, star tokens and battle dice.

**Personal use only. Not for sale or distribution.** Red Alert: Space Fleet Warfare
belongs to PSC Games and Richard Borg. This project contains no publisher artwork,
no card wording, no rulebook text and no published scenario layouts. All art is
drawn in code; rules are implemented from the owner's own copy of the game.

## Status

Version 0.1: the project is a renamed copy of *The Great War* 3.0 and still plays
that game's rules. The conversion to Red Alert's rules is described in
[ROADMAP.md](ROADMAP.md); what the rulebook requires, and how much of it is built,
is tracked in [RULES_IMPLEMENTATION.md](RULES_IMPLEMENTATION.md).

## Build

```sh
cd ~/RedAlertHD
swift build 2>&1 | grep -E "error|Build" | tail -40
swift test 2>&1 | grep -E "error|failed|Executed" | tail -20
VERSION=0.1 bash Tools/make-app.sh 2>&1 | grep -E "error|Build|Installed"
```

The last command installs `Red Alert.app`. It is a separate app from The Great War,
with its own saves and settings.

## Layout

- `Sources/GameCore` — rules engine, computer opponent, scenarios. Foundation only.
- `Sources/RedAlertApp` — the app: menus, battle screen, drawing, sound.
- `Tests/GameCoreTests` — rules tests.
- `LocalContent/` — the owner's transcribed scenarios. Git-ignored, never committed.
