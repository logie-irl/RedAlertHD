# Rules implementation

Sources, all supplied by the owner on 2026-12-08:
- **RB** — *Red Alert: Space Fleet Warfare, Rules of Play* (44 pages, PSC Games).
- **URC** — the full Unit Reference Chart (core units and escalation pack units).

Everything below is my own summary of what those two sources establish. It is a
build checklist, not a replacement for the rulebook. Status: ☐ not built,
◐ partly, ☑ built and tested. Nothing is built yet: version 0.1 still runs
The Great War's rules.

## Units (URC)

| Unit | Class | Figures | Move | Dice by range | Cost | VP |
|---|---|---|---|---|---|---|
| Flagship + 3 cap fighters | Capital | 4 | 1 | 2-3-3-1 | 26 | 8 |
| Heavy battleship | Capital | 4 | 2 | 3-3-3-1 | 23 | 7 |
| Battleship | Capital | 3 | 2 | 3-3-3-1 | 18 | 6 |
| Heavy cruiser | Strike | 4 | 2 | 3-3-2-1 | 16 | 4 |
| Cruiser | Strike | 3 | 2 | 3-3-2-1 | 11 | 3 |
| Heavy destroyer | Strike | 4 | 2 (warp 3) | 3-2-1 | 15 | 4 |
| Destroyer | Strike | 3 | 2 (warp 3) | 3-2-1 | 10 | 3 |
| Heavy long-range fighter | Fighter | 4 | 4 | 3-1 | 6 | 2 |
| Long-range fighter | Fighter | 3 | 4 | 3-1 | 4 | 1 |

- ☐ The first die figure is close quarters (adjacent); the rest are ranged, from two hexes out.
- ☐ Losses never reduce a unit's dice.
- ☐ Flagship: +1 close-quarters die per cap fighter still with it. Cap fighters take
  the hits first. With none left, the dice that hit are rolled again and the flagship
  is destroyed only if a capital symbol or a blast comes up.
- ☐ Flagship destroyed: its owner loses one command card chosen at random (URC).
- ☐ Destroyer warp: 3 hexes, only when the move ends next to an enemy it can fight
  at close quarters. Cannot be combined with full impulse.
- ☐ Shields and manoeuvre, blasts ignored per attack: capital ignores 1 from strike
  and 2 from fighter; strike ignores 1 from fighter; fighter ignores 1 from capital.

### Escalation pack units (URC, for later)

| Unit | Class | Figures | Move | Dice | Cost | VP | Special |
|---|---|---|---|---|---|---|---|
| Vice admiral flagship + 3 cap | Capital | 4 | 1 | 2-3-3-1 | 31 | 8 | Second command vessel; otherwise as flagship |
| Carrier + 3 fighters | Capital | 4 | 1 | 2-2-2 | 21 | 6 | Fighters may launch (move 4, 2 dice each at close quarters) when the carrier is not next to an enemy, and return after battle; +1 close-quarters die per fighter aboard |
| Dreadnought + 3 fighters | Capital | 4 | 1 | 3-3-3 | 40 | 12 | +1 die per fighter, close or ranged (not when battling back); ignores blasts: 1 capital, 2 strike, 3 fighter; confirm hits once fighters are gone |
| Logistics / transport | Strike | 2 | 2 | 2-1 | 7 | 2 | Gains 1 star at the start of its turn if not next to an enemy and not under red alert |
| Space platform | Capital | 1 | 0 (stays in a planet's orbit) | 3-3-2-2-1-1 | 12 | 4 | No line of sight needed; every hit must be confirmed; ignores 1 blast from any attacker; ignores all red alerts |
| Guard destroyer | Strike | 5 | 2 (warp 3) | 3-2-1 | 18 | 6 | Pursuit and bonus combat cost no stars; ignores 1 red alert |
| Elite long-range fighter | Fighter | 5 | 4 | 3-1 | 9 | 4 | As fighter |

## Board (RB p.6)
- ☐ 13 hexes wide, 11 deep. Side half-hexes are out of play and block line of sight.
- ☐ Left wing, centre, right wing. A hex cut by a sector line belongs to both
  (for "clearing a sector" it counts as centre only).

## Dice (RB p.9)
- ☐ Six faces, one each: blast, fighter (green circle), capital (purple square),
  strike (blue triangle), star, red alert.

## Turn (RB p.13–22)
- ☐ Play a command card, order, move, combat, end of turn.
- ☐ First turn: each side reveals a command card; the one ordering fewer units goes
  first with that card, the other then plays theirs. Cards with no fixed number
  count as 5. Ties: 5 dice each, most stars.
- ☐ No unit can be ordered by the card played: skip to end of turn.
- ☐ Movement: one unit at a time, no moving through any unit, no leaving the
  baseline unless the scenario allows it.
- ☐ Combat: one target per attack. A unit next to an enemy may only fight at close
  quarters. Ranged needs range and line of sight.
- ☐ Line of sight: centre to centre; blocked by units, asteroids, planets (from
  outside the group), debris and side half-hexes. Along a hex edge, blocked only
  if both sides are obstructed. The target's own hex never blocks.
- ☐ Attack order: range, line of sight, feature and red-alert-marker reductions,
  card bonuses, roll, hits, stars, red alerts, battle back, pursuit.
- ☐ Each star rolled against an enemy unit gives the roller one star token.
- ☐ End of turn: discard and draw a command card; then take 2 stars, or 1 star and
  a combat card. If no combat card was played this turn, one may first be
  discarded for 1 star. Empty decks are reshuffled from their discards.

## Red alert (RB p.19–20)
- ☐ Red alerts matter only if the same roll scored at least one hit (the owner may
  choose to retire anyway, taking every red alert rolled).
- ☐ Retire 2 hexes toward the baseline per red alert; never sideways.
- ☐ Retiring through a friend: owner rolls 1 die, the unit's own symbol is a hit.
  Through an enemy: the enemy rolls 2 dice, same test. May not end on a unit.
- ☐ Each hex of retreat that cannot be made costs one figure.
- ☐ One red alert may be disregarded by a flagship, or by a unit next to one.
  Never when two or more were rolled; never on an asteroid or planet hex; never by
  a unit carrying a red alert marker; not from a flagship carrying a marker.
- ☐ Two or more red alerts taken: place a red alert marker. A marked unit cannot
  move, rolls one die fewer, cannot claim a planet hex, and treats a red alert
  rolled with a hit as an extra hit.
- ☐ Remove a marker in the order phase: 1 star if the unit is ordered, 2 if not.

## Star tokens (RB p.23)
- ☐ Common pool of 36; when it is empty nothing more can be gained. Holdings are public.
- ☐ 2 stars: full impulse (+1 hex of normal movement).
- ☐ 2 stars: battle back, if the unit survived, did not retire, and (for a ranged
  attack) is not next to another enemy. No pursuit, no further reply.
- ☐ 2 stars: engineering cancels a single red alert. Not for fighters, not for two or more.
- ☐ 2 stars: destroyer pursuit into the hex it emptied at close quarters, then one
  optional bonus combat against any legal target. Once per turn.

## Combat cards (RB p.24)
- ☐ One per own turn and one per opponent's turn; cost paid in stars held beforehand.
- ☐ No hand limit unless the scenario sets one. Later card beats earlier; card beats
  basic rules; space-feature restrictions still apply unless the card says otherwise.

## Victory (RB p.25–26)
- ☐ Points per unit destroyed (table above), usually 21 points or 8 units. The game
  ends the instant a side reaches its total, even on the opponent's turn.
- ☐ Planet control: at the start of your turn, each of your units on a planet hex
  places a marker worth 1 point that stays for good, unless an enemy sits on an
  adjacent hex of the same planet group, or the unit is marked or cloaked.
- ☐ Clearing a sector: 1 point at the start of each of your turns for each sector
  with no enemy units.
- ☐ Breakthrough: a unit that starts its turn on the enemy baseline may move off
  the board (1 hex of movement) and scores its own points value. Not if cloaked.
- ☐ Time pressure: after playing Scout, the defender may take a point marker in
  place of the second card, unless that would win the battle.

## Space features (RB p.29–31)
- ☐ Asteroid field: stop on entry and roll 1 die, red alert = marker. At the start
  of each turn every unit on asteroids rolls again (a second marker result is a
  hit). Retiring onto or through: 1 die, own symbol = hit. Attacks into it roll one
  die fewer. Blocks line of sight.
- ☐ Planet group: enter only from an adjacent hex, moving 1 hex, then stop; no
  combat that turn (fighters excepted). Attacks from outside the group roll one die
  fewer. Blocks line of sight from outside; units on the same group see each other.
- ☐ Capital ship debris: left where a capital unit is destroyed. Impassable, also
  to retreats; blocks line of sight.

## Fleets (RB p.27–28)
- ☐ Task force card (about 100 points) plus, normally, 40 points of support vessels.
  Fighter units may not outnumber the other units.
- ☐ Points left over or overspent adjust starting stars (−2 to +2; at most 2 over).
- ☐ Hidden deployment: unit markers placed face down under faction markers, one at
  a time and simultaneously; leftovers go adjacent, higher card number first.

## Cards and task forces (reference site)
Read on 2026-12-08 from commandsandcolors.net/redalert, one page per card, and
stored in my own words in `Data/`:
- ☐ `Data/command-cards.json` — 30 titles, 60 cards. Copy counts total exactly 60.
- ☐ `Data/combat-cards.json` — 35 titles, 50 cards. Copy counts total exactly 50.
- ☐ `Data/task-forces.json` — 12 task forces; every total re-added from the unit
  costs on the owner's chart and all 12 agree.
- Light speed (mentioned on RB p.23) is a 5-hex move with no combat, granted by a
  command card (up to 4 units, may pass through friends) and a combat card (1 unit).

## Still needed from the owner's cards
1. **Star costs: a spot check.** The owner supplied a full table on 2026-12-08,
   read by another AI assistant from online images of the card faces; it is entered
   in `Data/combat-cards.json`. The reference site's page text has no costs, so it
   could not be checked here. A glance at a few physical cards would close this.
2. A check of the entries marked `toConfirm` in the data files: Outflanked's
   count, the fire-back in Move, Combat, Move, how long a cloak lasts, and which
   baseline Warp Escape uses.

## What the new rules module covers (version 0.2)
`Sources/FleetCore` is a new, self-contained rules engine with its own tests
(`Tests/FleetCoreTests`). The app does not use it yet. Written without a compiler
and checked only by the owner's test run.

Built (◐ until the tests have passed on the Mac):
- Board 13 by 11 with short rows, sectors with shared line hexes, baselines.
- All nine core units with class, figures, movement, dice by range, cost, points.
- The six-faced die; hits by class symbol; shields and manoeuvre.
- Play a card, order (sector lines count either way), move, combat, end turn.
- Destroyer warp, full impulse, no moving once combat has begun.
- Ranged and close-quarters combat; must fight an adjacent enemy; line of sight
  including the both-sides rule along hex edges.
- Stars from star faces; the pool of 36; end-of-turn two stars.
- Red alerts: retire two hexes each toward the baseline with a choice of path,
  dice for passing through units and asteroids, a ship lost per blocked hex,
  disregard beside a flagship, engineering repair, markers and their removal.
- Battle back; destroyer pursuit and bonus combat.
- Flagship: cap fighters, confirmation roll, command card lost when destroyed.
- Asteroid fields, planet groups, debris.
- Victory by points or by units destroyed.
- Command cards: all 30 titles, 60 cards. First Strike is held and played in the
  opponent's turn when a close-quarters combat is declared; it is replaced at the
  end of that turn.
- Combat cards: 32 of the 35 titles (46 of 50 cards), with star costs, one play per
  side per turn, the end-of-turn choice (two stars, or one star and a card) and
  turning a card in for a star.
  - With the command card: Improved Logistics, Trouble with Parasites, Full Impulse,
    Cap Fighter Second Wave, the four Order cards, Battle Plan, Combat Card
    Espionage, Counter Intelligence.
  - On a unit or an attack: Light Speed, Warp Attack, Cloaking Device, the five
    Lock On Target cards, Fire Torpedoes, Phaser Broadside, Battle Fury.
  - Answers to a declared attack: Ambush, Hold Your Fire, Simultaneous Battle,
    Fighter Evade, Warp Escape.
  - After the roll: Capital Ship Super Phaser, Evasive Manoeuvres.
  - Other answers: Battle Back, Superior Engineers, Transmission Jam.
- A plain computer opponent; whole-game self-play tests; replay from the command list.

Not built yet:
- Three combat titles (4 cards): Phase Interception, Boarding Party, Fighter Swarm.
  Until then the combat deck leaves them out.
- Choosing the first player by revealing cards (the scenario names who starts).
- Retiring by choice when red alerts are rolled without a hit.
- Scenario objectives; task forces, purchases, hidden deployment.

Readings made for the cards (to confirm):
- Battle Line and Command Vessel: "joined" means any group connected hex to hex,
  not only a straight line.
- Counter-Attack with nothing to copy orders one unit. It copies what the opponent's
  card acted as, so a Counter-Attack copies through another Counter-Attack.
- Move, Combat, Move: the enemy's fire before the second move is left as the normal
  battle back (2 stars) until the card's wording is checked.
- Light Up the Stars: a unit driven off by a battle back after its first volley is
  not yet stopped from firing its second.
- Order cards: the command card is tried on its own first; the extra unit is the one
  it could not have ordered. The flagship's extra hex applies whenever Order Flagship
  was played and the flagship is ordered.
- Point Blank and Warp Charge keep their no-ranged rule for a bonus combat too.
- Battle Plan on a Scout: one unit in each sector.
- A pause to ask the other player about a card tells the attacker that a card is
  held. The board game has the same tell (the player thinks), but here it is exact.
- First Strike: the attacker still fights afterwards if it was not destroyed or
  driven off; unlike Ambush, the first striker may then also battle back.
- Simultaneous Battle: the attacker's dice are rolled first and kept, the target
  then rolls and its result is applied, then the attacker's kept dice are applied,
  even if the attacker has since been destroyed or driven off.
- Hold Your Fire: the stars go straight to the opponent, not through the pool.
- Cloaking Device: the cloak lasts until a hit breaks it or the unit drops it in
  place of a move; while cloaked the unit moves 4 hexes through any unit whenever it
  is ordered. The reference site's cloaking FAQ has not been read yet.
- Warp Escape uses the unit's own baseline.
- Counter Intelligence does not use up the turn's combat card play, so the card
  taken can be played at once.

Readings made while building (to confirm):
- A second hit on a flagship in the same roll, after its last cap fighter goes, is
  confirmed by rolling one die per remaining hit.
- Ships lost for a blocked retreat follow the same flagship rule.
- Debris is not placed on a hex that already holds an asteroid field or planet.

## Escalation space features (reference site, for later)
- Meteor storm: tiles enter on the first player's left on a three-dice roll at the
  start of each turn and cross the board along a row at a printed speed. A meteor
  entering a unit's hex marks it with a red alert (a hit if already marked); a
  storm also rolls 2 dice against it. Impassable to units, blocks line of sight,
  can be shot down for points.
- Space rift: six numbered hexes that drift on doubles and triples at the start of
  each turn, carrying units with them; a unit on the rift may be flung to a random
  hex; a unit on one rift hex may jump to another for 1 movement. Ranged attacks
  into it roll one die fewer; blocks line of sight; no disregarding red alerts.

## Unclear in the rulebook — my reading, to confirm
1. A unit on an asteroid or planet hex can never disregard a red alert, whether by
   being a flagship or by standing next to one. The rulebook does not say whether
   the 2-star engineering repair still works there; I will allow it unless told otherwise.
2. "Usually two hexes of choice" when retiring: I read each step as one of the two
   hexes toward the baseline, as in The Great War.
3. The unofficial FAQ on the reference site (asteroids, cloaking, combat cards,
   planets, carriers) has not been read yet.
4. Team play for three to six players is left out of the first versions.
