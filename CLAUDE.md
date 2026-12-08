# CLAUDE.md: working notes for future sessions

Red Alert is a separate game from The Great War (`~/TheGreatWar`, GitHub
`logie-irl/TheGreatWar`, frozen at 3.0). It started on 2026-12-08 as a copy of that
code. Read `ROADMAP.md` for the conversion order and `RULES_IMPLEMENTATION.md` for
what the rulebook requires.

Hard rules:
- Personal use only. No publisher artwork, card wording, rulebook text or published
  scenario layouts in the repository. Rulebook scenarios go in `LocalContent/Scenarios`
  (git-ignored). All art is drawn in code.
- `GameCore` stays Foundation-only. All state changes go through `GameEngine.apply`.
- Never consume randomness outside `state.rng`. The computer opponent never reads
  the other side's hand, hidden deployment or the RNG.
- Every engine change needs a test in `Tests/GameCoreTests`.
- Verify each rule against the owner's rulebook or unit chart before building it;
  list anything unverified in `RULES_IMPLEMENTATION.md`.

## Workflow
- No Swift toolchain in the cloud. Edit here, commit, push to `origin main`; the
  owner then runs `git pull` in `~/RedAlertHD` and builds (commands in README.md).
  The Mac clone tracks `origin/main`. (Writing files over the bridge also works:
  use a **fresh** staging directory and compare checksums on both sides.)
- Never hand over a tag or `reset --hard` command before the push it depends on.
- From the cloud only `git push origin HEAD:main` is allowed; tags are made on the Mac.

## Sources supplied by the owner
- Rules of Play PDF (44 pages) — read in full on 2026-12-08, including the dice
  picture, the unit summary sheet and the first three scenario maps.
- Full Unit Reference Chart image (core and escalation units) — transcribed into
  `RULES_IMPLEMENTATION.md`.
- Card effects are not in either. Reference site: commandsandcolors.net/redalert
  (command cards, combat cards, task force cards, unofficial FAQ). Copy counts per
  card must come from the owner's decks.

## Session log
### 2026-12-08: session 1
- The owner first asked for a Memoir '44 variant, then chose Red Alert instead.
  Nothing was built for Memoir '44.
- Step 0.1: copied The Great War 3.0, renamed package (`RedAlert`), app target
  (`RedAlertApp`), bundle id (`com.logie-irl.RedAlert`), Application Support folder,
  window and menu titles. **Not yet compiled.** Rules and art underneath are still
  The Great War's; `Tools/sim` and the poppy app icon are leftovers to replace.
- Read every command card (30 pages), combat card (35) and task force card (12) on
  the reference site, plus its space feature pages, at the owner's request. Stored
  as `Data/*.json` in the project's own words. Copy counts were the unlabelled bold
  figure on each page: they total 60 and 50 exactly, which is how they were
  identified. **Combat card star costs are not on the site** (all `null`).
- The site's fetch limit allows about three pages at a time.
- GitHub repository: https://github.com/logie-irl/RedAlertHD (created by the owner).
  Mac folder: `~/RedAlertHD` (connected to the session; first delivery made, awaiting the first build).

### 2026-12-08: session 1, continued
- First Mac build of the renamed copy: clean, 199 tests, installed as Red Alert 0.1.
- Decision: write Red Alert's rules as a new module, `FleetCore`, beside the old
  `GameCore`, so the app keeps building while the rules are tested. Next step is a
  new battle screen on `FleetCore`; then `GameCore` and the WWI screens are deleted.
  Type names differ on purpose (`Hex`, `FleetState`, `FleetEngine`, `FleetUnit`) so
  both modules can be imported side by side during the change-over.
- `FleetCore` 0.2 written blind (about 1,400 lines plus tests): see the "What the
  new rules module covers" section of RULES_IMPLEMENTATION.md. **Uncompiled.**
- The owner supplied combat card star costs, read by another AI assistant from online
  images of the card faces. The site's page text has no costs (only the card image
  does), so they could not be checked here; awaiting a spot check on physical cards.

### 2026-12-08: session 1, continued (first fleet screen)
- `FleetCore` compiled first time on the Mac: 216 tests green, six computer-v-computer
  games finished in 13 to 16 turns.
- Version 0.3 (built clean first time, 216 tests, installed; **not yet seen on screen
  by Claude**): `Sources/RedAlertApp/Fleet/` holds the new battle
  screen (`FleetScene` star-field in SpriteKit, `FleetViewModel`, `FleetBattleView`)
  and `StarfieldBackdrop` for the menu. These files import `FleetCore` only; never
  import `GameCore` and `FleetCore` in the same file (type names would clash).
- Main menu restyled: red title, star-field backdrop, one large entry "Fleet Battle"
  (practice battle, person plays the Confederation along the bottom). The Great War
  screens are reachable from a small dim row until they are replaced.
- New app icon drawn by `Tools/app/make_icon.py` (original: a ship in a red hexagon).
- Not on the fleet screen yet: zoom and pan, hover information, sound, saving,
  hotseat, choice of side, the old Settings switches.

### 2026-12-08: session 1, continued (cards)
- Version 0.4, **uncompiled**: the tactic command cards (all but First Strike) and
  the first 21 combat card titles, in `FleetCore` (`Cards.swift`, `CombatCards.swift`,
  `Engine.swift`), with the computer opponent and the battle screen updated.
- How the card rules are wired: `CommandKind.turnRules` (a `TurnRules` value) bends
  movement and combat for the units a card orders; `FleetEngine.rules(for:in:)`,
  `canMove`, `canAttack`, `fullImpulseUseful` are the single places to ask.
  `kindInPlay` is what the card acts as (Counter-Attack copies). Combat cards go
  through `payCombat` (cost, discard, one per side per turn).
- Still to do in the decks: First Strike and the 14 reaction / choice combat cards
  (they need a decision window before and after the roll).

### 2026-12-08: session 1, continued (reaction cards, cards as tiles)
- Version 0.5, **uncompiled, and 0.4 was never reported built**: First Strike and 11
  more combat titles (see RULES_IMPLEMENTATION.md); only Phase Interception, Boarding
  Party and Fighter Swarm remain.
- An attack now runs in stages in `Engine.swift`: `resolve` (declare: the target's
  owner may answer, `Pending.declared`) → roll → `afterRoll` (`Pending.rolled`:
  attacker first, then the target's owner) → `applyRoll` → red alert → `afterDefence`
  → `close`. A defender battling first is an engagement of kind `.first`; the attack
  it interrupts waits in `state.suspended` and `close` resumes it.
- Battle screen: the hand is a strip of card tiles along the bottom of the star-field
  (`FleetCardTile`): hover lifts a card, click picks it, drag onto the field plays it
  (`FleetViewModel.drop`, which asks the scene for the hex under the pointer). The
  scene fits the board above the strip (`FleetScene.bottomInset`).

## Known leftovers from The Great War
- Every rules file in `GameCore`, all tests, the demonstration scenario, How to Play
  text, campaign catalogue, tutorial, skirmish and editor.
- App icon, sound effects, unit and terrain art, wildlife.
