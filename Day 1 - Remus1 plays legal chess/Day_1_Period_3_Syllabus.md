# Day 1, Period 3: Move generation

1:00 to 2:30. Part of [Day 1: Remus1, legal chess at random](Day_1_Syllabus.md).

## Goal

Remus1 can list every move of a position, castling, en passant, and promotion included.

## The big picture

The student pair keeps building Remus1 from nothing in `Day 1 - Remus1 plays legal chess/Remus1`, and this period's one file is new there. `move_generation.py` lists every move the side to move can make. It is Remus1's longest file. Together with `make_move()` and `in_check()`, it determines which moves are legal. Later workshop versions reuse these movement rules.

The file lists the moves a piece could make before it checks whether the move leaves its own king in check. That check comes in Period 4, where `search.py` plays each move with `make_move()` and throws away the moves after which `in_check()` finds that king attacked. Listing first and checking after catches pins, discovered checks, and en passant captures that expose the king, with no extra code.

## The period step by step

| Time | Activity |
| --- | --- |
| 1:00 to 1:15 | One function moves every piece but the pawn: a knight or king takes one step, a bishop, rook, or queen slides. Reminder of the castling conditions. |
| 1:15 to 2:20 | Type `move_generation.py` (57 code lines): `add_pawn_move()`, `pawn_moves()`, `piece_moves()`, `castling_moves()`, and `generate_moves()`. Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |
| 2:20 to 2:30 | Catch-up. |

## What the student pair types this period

| File | New or edited | What it holds | Lines in your file |
| --- | --- | --- | --- |
| `move_generation.py` | New | `add_pawn_move()`, `pawn_moves()`, `piece_moves()`, `castling_moves()`, and `generate_moves()` | 1 to 67 |

Type the code shown in the screenshots. The line numbers refer to your own file at this point in the lesson. Work from the top down and preserve the displayed spacing.

## The file, line by line

### `move_generation.py`

![move_generation.py, lines 1 to 67](../utils/images/Day1/period3_move_generation_lines_1_to_67.png)

Create `move_generation.py` in `Day 1 - Remus1 plays legal chess/Remus1`. It has 67 lines when it is done. Lines 1 and 2 import `PIECE_STEPS` and `is_attacked()` from `attacks.py` and the piece numbers from `board.py`.

`def add_pawn_move(moves, start, target):` (line 5) adds a pawn move to the list. A pawn that reaches the last rank, a square below 8 or from 56 up, adds four moves, one for each piece it can become; any other pawn move adds one move with promotion 0.

`def pawn_moves(board, white, en_passant, start, moves):` (line 11) lists one pawn's moves. A White pawn moves toward row 0, so `forward` is -8 for White and 8 for Black (line 12). Lines 14 to 18 push the pawn one square, and two squares from its first row. Lines 19 to 24 try the two diagonal captures, an enemy piece or the en passant square, and skip a side that would fall off the board.

`def piece_moves(board, white, start, steps, slides, moves):` (line 27) moves every other piece. A knight or king takes one step in each direction it has, and a bishop, rook, or queen slides on while the squares are empty. The `while` loop on lines 31 to 34 is the slide, and lines 35 and 36 add the last square if it is empty or holds an enemy piece.

`def castling_moves(board, white, castling, moves):` (line 39) adds castling when the right is still there, the squares between king and rook are empty, and the king does not start on, cross, or finish on an attacked square. Line 45 stops early when neither side is open or the king is in check, and lines 47 and 49 test the square the king crosses. The destination square is tested later with every other move, when `search.py` checks the king after the move.

`def generate_moves(position):` (line 53) walks through the board with `enumerate(board)`, which supplies the square number and the piece together (line 56). It skips the other side's pieces, sends pawns to `pawn_moves()`, and uses `PIECE_STEPS[kind]` to select every other piece's directions and sliding flag. Bishops, rooks, and queens slide; knights and kings do not. Lines 65 and 66 add castling, and line 67 returns the list.

## Done when

Press Run Python File in `move_generation.py`. The file loads without an error and prints nothing. This checks syntax and imports, not whether the move-generation functions produce the right moves. You test the finished Remus1 with `verify_remus1.py` in Period 4.
