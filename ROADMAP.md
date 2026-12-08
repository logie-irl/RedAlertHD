# Roadmap

The project starts as a copy of The Great War 3.0. Each step ends with a build
that compiles, passes its tests and can be played.

## 0.1 — Renamed copy (built on the Mac: 199 tests, installed)
- Package, app, bundle id, data folders and titles renamed to Red Alert.
- Still The Great War's rules and art underneath.

## 0.2 — The rules as a new module (built: 216 tests green)
- `FleetCore`: board, ships, dice, combat, red alerts, stars, space features, sector
  cards, a plain computer opponent. Tested on its own; the app still shows the old game.

## 0.3 — The battle screen (built and installed; awaiting the first look)
- Also: red alert main menu with a star-field backdrop, and a new app icon.
- A new star-field screen that plays `FleetCore`, with placeholder ships drawn in code.
- Remove `GameCore` and the WWI screens once it works.

## 0.4 — The decks, first part (written, awaiting the first build)
- 59 of 60 command cards; 32 of 50 combat cards with star costs; end-of-turn choice.
- Next: First Strike and the 14 reaction and choice combat cards.

## 0.5 — The decks, second part, and cards you can drag (written, awaiting the first build)
- All 60 command cards; 46 of 50 combat cards; card tiles along the bottom, drag to play.
- Next: Phase Interception, Boarding Party, Fighter Swarm; then objectives and fleet building.

## Original outline (kept for reference)
### The board and the ships
- Board 13 wide by 11 deep; side half-hexes out of play; three sectors.
- Unit types: flagship (with cap fighters), battleship, cruiser, destroyer,
  long-range fighter, each standard or heavy. Three classes: capital, strike, fighter.
- Dice: blast, fighter, capital, strike, star, red alert.
- Hits by class symbol; blasts reduced by shields and manoeuvre.
- Ranged and close-quarters combat with each ship's dice by range.
- Remove: trenches and all ground terrain, wire, craters, soldiers, machine guns,
  mortars, tanks, reserve artillery, no-man's-land shelling, special personnel, nations.
- Placeholder ship art drawn in code. One original test battle.

## 0.3 — Red alerts and star tokens
- Retire two hexes per red alert, with the rules for retiring through units.
- Red alert markers and their removal.
- Flagship: cap fighters absorb hits; a hit on a bare flagship must be confirmed;
  nearby units may disregard one red alert.
- Star tokens replace HQ tokens. Star actions: full impulse, battle back,
  engineering repair, destroyer pursuit and bonus combat.
- End of turn: draw a command card, then two stars or one star and a combat card.
- Victory by points per unit destroyed, or by eight units destroyed.

## 0.4 — Space features and objectives
- Asteroid fields, planet groups, capital ship debris.
- Objectives: planet control, clearing a sector, breakthrough, time pressure.

## 0.5 — The decks
- Command deck (60) and combat deck (50) as data files, effects in my own words.
- Card data is in `Data/`. Needs the star cost of each combat card from the owner's cards.

## 0.6 — Fleets
- Task force cards, buying support vessels, hidden deployment.
- Choosing who goes first by revealing a command card each.
- The rulebook's ten scenarios transcribed into local files (not committed).

## 0.7 — The computer opponent
- Re-tune for ships: class match-ups, star spending, red alert risk, fleet buying
  and deployment.

## 1.0 — Space
- Star-field, ship art, weapons fire, explosions, debris; campaign, skirmish,
  editor and tutorial reworked for fleets.

## Later
- Escalation packs (dreadnought, carrier, vice admiral, platforms, space rift,
  meteor storm, quartermaster).
- Team play for up to six.
