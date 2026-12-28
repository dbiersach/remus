# Day 1: Remus1, legal chess at random

**Workshop prerequisites:** Students must be ages 10+, have some coding
experience, and know how to play chess. See the
[prerequisites for the week](../docs/workshop_syllabus.md#prerequisites).

**Goal for the day:** `Day 1 - Remus1 plays legal chess/Remus1` holds an engine that generates legal moves and chooses one at random. The student pair tests its code with `verify_remus1.py`, then plays together as a team against its Remus1 in Lucas Chess.

## The day at a glance

| Period | Time | Title |
| --- | --- | --- |
| P1 | 8:30 to 10:00 | [Set up, and the board](Day_1_Period_1_Syllabus.md) |
| | 10:00 to 10:30 | Break |
| P2 | 10:30 to 12:00 | [Moves and attacks](Day_1_Period_2_Syllabus.md) |
| | 12:00 to 1:00 | Lunch |
| P3 | 1:00 to 2:30 | [Move generation](Day_1_Period_3_Syllabus.md) |
| | 2:30 to 3:00 | Break |
| P4 | 3:00 to 4:30 | [The UCI loop, and Remus1 plays](Day_1_Period_4_Syllabus.md) |

## Period 1, 8:30 to 10:00: Set up, and the board

| Time | Activity |
| --- | --- |
| 8:30 to 9:15 | Get familiar with the laptop the instructor prepared before Day 1. Open `Remus.code-workspace` and locate the Day 1 folder. Open Lucas Chess and find Remus1 through Remus8 under External engines. The instructor installed these engines before class. You can play a Python engine once you type its modules and its verifier passes. Practice the driver and navigator roles. You need no downloads, online accounts, or installation commands in class. |
| 9:15 to 9:30 | On the teacher's laptop, the teacher demonstrates a completed Remus2 against Stockfish 1500 in Lucas Chess (Part 4 of the [Lucas Chess guide](../docs/lucas_chess_guide.md)), so the class sees the engine it will build by tomorrow afternoon. Before the game, introduce the Universal Chess Interface (UCI), the text commands and replies that let Lucas Chess play with Remus. Students return to UCI in Period 4, when they write the command loop. |
| 9:30 to 9:40 | In the open Remus workspace, each student pair expands `Day 1 - Remus1 plays legal chess/Remus1` in VS Code's Explorer. The folder holds `remus1.bat`, the one line that starts the engine, and `verify_remus1.py`, which tests the finished engine; the student pair types the engine modules from the screenshots. |
| 9:40 to 10:00 | Type `board.py` (15 code lines): the piece numbers, the starting position, and square names. The reminder before typing: row 0 is rank 8, column 0 is file a, so a8 is square 0 and h1 is square 63. |

[`Day_1_Period_1_Syllabus.md`](Day_1_Period_1_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 2, 10:30 to 12:00: Moves and attacks

| Time | Activity |
| --- | --- |
| 10:30 to 10:45 | The position tuple and copy-make: `make_move()` copies the board and returns a new position, so the engine never takes a move back. Reminder of castling rights, en passant, and promotion. |
| 10:45 to 11:15 | Type `make_move.py` (23 code lines). Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |
| 11:15 to 12:00 | Type `attacks.py` (38 code lines): the knight jumps, shared piece directions, `is_attacked()`, and `in_check()`. Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |

[`Day_1_Period_2_Syllabus.md`](Day_1_Period_2_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 3, 1:00 to 2:30: Move generation

| Time | Activity |
| --- | --- |
| 1:00 to 1:15 | One function moves every piece but the pawn: a knight or king takes one step, a bishop, rook, or queen slides. Reminder of the castling conditions. |
| 1:15 to 2:20 | Type `move_generation.py` (57 code lines): `add_pawn_move()`, `pawn_moves()`, `piece_moves()`, `castling_moves()`, and `generate_moves()`. Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |
| 2:20 to 2:30 | Catch-up. |

[`Day_1_Period_3_Syllabus.md`](Day_1_Period_3_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## Period 4, 3:00 to 4:30: The UCI loop, and Remus1 plays

| Time | Activity |
| --- | --- |
| 3:00 to 3:10 | Read [`uci.md`](../docs/uci.md) together to learn how Lucas Chess and Remus communicate. A move is legal only if your own king is not attacked after it. |
| 3:10 to 3:50 | Type `search.py` of `Day 1 - Remus1 plays legal chess/Remus1` (12 code lines), whose `think()` plays a random legal move, then `uci.py` (44 code lines). |
| 3:50 to 4:05 | Press Run Python File in `Day 1 - Remus1 plays legal chess/Remus1/verify_remus1.py` and fix any file it names until the terminal prints `Remus1 passes every test`. |
| 4:05 to 4:30 | The student pair plays together as a team in one 10+0 game against its Remus1: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). Its moves are legal but chosen at random; watch how it misses threats. |

[`Day_1_Period_4_Syllabus.md`](Day_1_Period_4_Syllabus.md) gives the goal, typing instructions, file and line references, and completion checks for this period.

## By the end of the day

**Checkpoint:** Remus1 is complete, 189 code lines, and it passes every test in `verify_remus1.py`.
