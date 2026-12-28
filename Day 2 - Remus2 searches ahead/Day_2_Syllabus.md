# Day 2: Remus2 searches ahead

**Workshop prerequisites:** Students must be ages 10+, have some coding
experience, and know how to play chess. See the
[prerequisites for the week](../docs/workshop_syllabus.md#prerequisites).

**Goal for the day:** the student pair builds and verifies its Remus2, then observes and plays its own engines in Lucas Chess.

## The day at a glance

| Period | Time | Title |
| --- | --- | --- |
| P1 | 8:30 to 10:00 | [The evaluation](Day_2_Period_1_Syllabus.md) |
| | 10:00 to 10:30 | Break |
| P2 | 10:30 to 12:00 | [Move ordering and quiescence](Day_2_Period_2_Syllabus.md) |
| | 12:00 to 1:00 | Lunch |
| P3 | 1:00 to 2:30 | [Alpha-beta, iterative deepening, and set-up positions](Day_2_Period_3_Syllabus.md) |
| | 2:30 to 3:00 | Break |
| P4 | 3:00 to 4:30 | [Remus2 against Remus1 and the student pair](Day_2_Period_4_Syllabus.md) |

## Period 1, 8:30 to 10:00: The evaluation

| Time | Activity |
| --- | --- |
| 8:30 to 8:35 | In File Explorer, copy only the engine `.py` modules from `Day 1 - Remus1 plays legal chess/Remus1` into `Day 2 - Remus2 searches ahead/Remus2`, excluding the verifier. Keep the destination guide, verifier, launcher, and supplied data. The rest of Day 2 edits those copies. |
| 8:35 to 8:45 | A score in centipawns: material, plus a bonus or penalty for where each piece stands. A Black piece reads each table upside down. |
| 8:45 to 9:55 | Type `evaluation.py` (30 code lines): load the supplied JSON tables, set the piece values, and define `evaluate()`. The supplied `piece_square_tables.json` stays beside the module; students type none of its values. Press Run Python File to check syntax, imports, and loading the data file. It should run cleanly with no errors or output, but this run does not test evaluation scores. |
| 9:55 to 10:00 | Swap driver and navigator. |

[`Day_2_Period_1_Syllabus.md`](Day_2_Period_1_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 2, 10:30 to 12:00: Move ordering and quiescence

| Time | Activity |
| --- | --- |
| 10:30 to 10:50 | Alpha-beta on paper: look ahead, assume both sides play their best, and skip the moves that cannot change the result. MVV-LVA: try pawn takes queen before queen takes pawn. |
| 10:50 to 11:55 | In `Day 2 - Remus2 searches ahead/Remus2`, keep the three import lines of Remus1's `search.py`, change `import random` to `import time`, delete Remus1's random-move `think()`, and type the rest of the top of Remus2's `search.py` (about 50 code lines): the imports and constants, `ordered_moves()`, `count_node()`, and `quiescence()`. |
| 11:55 to 12:00 | Swap driver and navigator. |

[`Day_2_Period_2_Syllabus.md`](Day_2_Period_2_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 3, 1:00 to 2:30: Alpha-beta, iterative deepening, and set-up positions

| Time | Activity |
| --- | --- |
| 1:00 to 1:05 | Reminder of checkmate and stalemate: a side with no legal move has lost if in check, and draws if not. |
| 1:05 to 1:55 | Type `alpha_beta()` and `think()` (about 43 code lines), which finish `search.py`. |
| 1:55 to 2:05 | FEN (Forsyth-Edwards Notation) writes a whole position as one line of text. Read the position after 1. e4 field by field: the pieces rank by rank from a8, the side to move, the castling rights, the en passant square, and two move counts. |
| 2:05 to 2:20 | Type `parse_fen()` in `board.py` (14 code lines), then the `position fen` lines and the error guard in `uci.py`. Change the name line in `uci.py` to `id name Remus2`. |
| 2:20 to 2:30 | Press Run Python File in `Day 2 - Remus2 searches ahead/Remus2/verify_remus2.py` and fix any file it names until the terminal prints `Remus2 passes every test`. |

[`Day_2_Period_3_Syllabus.md`](Day_2_Period_3_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 4, 3:00 to 4:30: Remus2 against Remus1 and the student pair

| Time | Activity |
| --- | --- |
| 3:00 to 3:25 | Start one round of the student pair's Remus2 against the student pair's Remus1, two 10-minute games played at once in two Lucas workers (Part 4 of the guide), to see what the search buys over a random choice. In each worker's move list, the number after a Remus2 move is its score in pawns, while Remus1, which picks a move at random, shows +0.00 after every move. Each student pair reads its results tab. |
| 3:25 to 4:05 | The student pair plays together as a team in one 10+0 game against its Remus2: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). |
| 4:05 to 4:30, if time remains | One round of the student pair's Remus2 against Stockfish 1500, two 10-minute games played at once in two Lucas workers. |

[`Day_2_Period_4_Syllabus.md`](Day_2_Period_4_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## By the end of the day

**Checkpoint:** Remus2 is complete, 323 code lines, and it passes every test in `verify_remus2.py`.
