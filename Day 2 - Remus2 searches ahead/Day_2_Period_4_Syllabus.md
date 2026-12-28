# Day 2, Period 4: Remus2 against Remus1 and the student pair

3:00 to 4:30. Part of [Day 2: Remus2 searches ahead](Day_2_Syllabus.md).

## Goal

The student pair's Remus2 plays its Remus1 and then the student pair, so the class can observe search against random move selection.

## The big picture

The student pair types no code this period. Remus2 is finished in `Day 2 - Remus2 searches ahead/Remus2`, and it passed its tests in Period 3. The student pair's Remus2 plays its Remus1, then the student pair plays together as a team against its Remus2, and then, if time remains, Remus2 plays Stockfish 1500. Tomorrow morning the student pair copies only the engine `.py` modules, without the verifier, from `Day 2 - Remus2 searches ahead/Remus2` into `Day 3 - Remus3 adds the biggest gains/Remus3` and starts Remus3 from those copies, so a student pair that did not finish Remus2 finishes it first.

Lucas Chess runs the student pair's own engines from the day folders. Run `verify_remus2.py` first. Record wins, draws, losses, or unfinished games. A short round shows how the engines play, but it does not give a reliable Elo rating or a controlled speed comparison.

## The period step by step

| Time | Activity |
| --- | --- |
| 3:00 to 3:25 | Start one round of the student pair's Remus2 against the student pair's Remus1, two 10-minute games played at once in two Lucas workers (Part 4 of the guide), to see what the search buys over a random choice. In each worker's move list, the number after a Remus2 move is its score in pawns, while Remus1, which picks a move at random, shows +0.00 after every move. Each student pair reads its results tab. |
| 3:25 to 4:05 | The student pair plays together as a team in one 10+0 game against its Remus2: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). |
| 4:05 to 4:30, if time remains | One round of the student pair's Remus2 against Stockfish 1500, two 10-minute games played at once in two Lucas workers. |

## What changes this period

| File | New or edited | What the student pair does | Lines in your file |
| --- | --- | --- | --- |
| None | | No edits this period | |

## Done when

The student pair's Remus2 passes the verifier's reference tests. In Lucas Chess, the student pair has observed its Remus2 against the student pair's Remus1, and the student pair has played together as a team against its Remus2. A round against Stockfish 1500 follows if time remains.
