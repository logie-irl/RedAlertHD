# Engine simulator (Python)

A Python mirror of `GameCore`'s rules and AI, so balance and AI changes can be tested without a Mac.
It must be kept in sync with the Swift engine by hand.

```sh
python3 sim.py 300   # 300 games, Phase-1 greedy AI vs itself
python3 exp2.py      # new planning AI (ai2.py) vs itself and vs the greedy AI
```

Latest (2026-11-29): adds machine guns, mortars, Gaining Ground and Battle Fury, and three contestable objectives in no-man's land. 120 games per row:

| Matchup | Germans | British | Median turns |
|---|---|---|---|
| Planning vs planning | 53% | 47% | 15 |
| Planning (British) vs greedy | 39% | 61% | 20 |
| Greedy (British) vs planning | 82% | 18% | 28 |

Finding: without objectives, cautious AIs on both sides produced 79 stalemates in 80 games, as both armies stayed in their trenches. Contestable objectives in no-man's land fixed that. Objectives deep in the German line made the attack hopeless (Germans won about 75%). The order-slot opportunity cost tested was dropped (`SLOT_W = 0`) because it made the AI weaker.

Previous (top/bottom board, section cards, movement before battle; infantry only):

| Matchup | Germans | British | Median turns |
|---|---|---|---|
| Planning vs planning | 43% | 57% | 27 |
| Planning (British) vs greedy | 28% | 72% | 36 |
| Greedy (British) vs planning | 69% | 31% | 34 |

Earlier results (old left/right map, placeholder deck, 120 games per row):

| Matchup | Germans | British | Median turns |
|---|---|---|---|
| Greedy vs greedy (300 games) | 69% | 31% | 36 |
| Planning vs planning | 54% | 46% | 37 |
| Planning (British) vs greedy | 46% | 54% | 35 |
| Greedy (British) vs planning | 78% | 22% | 36 |
