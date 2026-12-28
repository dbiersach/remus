# Day 2, Period 3: Alpha-beta, iterative deepening, and set-up positions

1:00 to 2:30. Part of [Day 2: Remus2 searches ahead](Day_2_Syllabus.md).

## Goal

Remus2 looks ahead with alpha-beta, one move deeper at a time, and can start from any position written in FEN.

## The big picture

The student pair keeps working in `Day 2 - Remus2 searches ahead/Remus2`. This period finishes `search.py`, adds a function to `board.py` that reads a set-up position, and gives the engine its new name in `uci.py`. No file is added.

`alpha_beta()` is the search itself. It tries every legal move, then every answer to each move, and so on to a fixed depth, assuming each side picks the move best for itself. Alpha and beta are the scores each side is already sure of; once a move proves worse for one side than a move already found, the rest of its answers cannot change the result, and alpha-beta skips them. At the end of the depth it calls `quiescence()` from Period 2 to play out the captures. A side with no legal move has lost if it is in check, and the game is drawn if it is not.

`think()` replaces the random `think()` deleted in Period 2. It searches to depth 1, then depth 2, then depth 3, and so on, a method called iterative deepening, and stops when time runs short. Each finished depth prints an `info` line, and each new depth tries the last depth's best move first.

`parse_fen()` lets Remus2 start from any position, not only the normal start. Remus1 can begin only at the normal start and reaches any other position by playing moves from it. A chess problem, an endgame to practice, or a game that a PGN file picks up in the middle has no such list of moves. Lucas Chess describes such a position in FEN (Forsyth-Edwards Notation), one line of text that holds everything the engine needs. It sends `position fen` followed by the six FEN fields, and `uci.py` passes those fields to `parse_fen()`.

### Reading a FEN

After 1. e4, the position is

```text
rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1
```

The six fields, separated by spaces, are:

| Field | In this example | What it means |
| --- | --- | --- |
| Pieces | `rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR` | The ranks from 8 down to 1, each read from file a to file h, with `/` between ranks. A letter is a piece, using the same letters as Remus: `p n b r q k`, upper case for White and lower case for Black. A digit counts empty squares, so `8` is an empty rank and `4P3` is four empty squares, a White pawn on e4, and three more empty squares. |
| Side to move | `b` | `w` for White, `b` for Black. |
| Castling rights | `KQkq` | `K` and `Q` for White's kingside and queenside castling, `k` and `q` for Black's, or `-` when neither side can castle. |
| En passant square | `e3` | The square a pawn just skipped over with a two-square move, or `-`. A Black pawn on d4 or f4 could capture on e3 now. |
| Halfmove clock | `0` | Moves by both sides since the last capture or pawn move, for the 50-move rule. |
| Move number | `1` | The full move number, which goes up by one after each Black move. |

The FEN reads the board in the same order as Remus numbers its squares: a8 first, as square 0, and h1 last, as square 63. So `parse_fen()` builds the board list by appending squares one after another. A shorter FEN, `8/8/8/4k3/8/8/4P3/4K3 w - - 0 1`, describes a king and pawn ending: a Black king on e5, a White pawn on e2, and a White king on e1, with White to move and no castling.

## The period step by step

| Time | Activity |
| --- | --- |
| 1:00 to 1:05 | Reminder of checkmate and stalemate: a side with no legal move has lost if in check, and draws if not. |
| 1:05 to 1:55 | Type `alpha_beta()` and `think()` (about 43 code lines), which finish `search.py`. |
| 1:55 to 2:05 | FEN (Forsyth-Edwards Notation) writes a whole position as one line of text. Read the position after 1. e4 field by field: the pieces rank by rank from a8, the side to move, the castling rights, the en passant square, and two move counts. |
| 2:05 to 2:20 | Type `parse_fen()` in `board.py` (14 code lines), then the `position fen` lines and the error guard in `uci.py`. Change the name line in `uci.py` to `id name Remus2`. |
| 2:20 to 2:30 | Press Run Python File in `Day 2 - Remus2 searches ahead/Remus2/verify_remus2.py` and fix any file it names until the terminal prints `Remus2 passes every test`. |

## What changes this period

| File | New or edited | What the student pair does | Lines in your file |
| --- | --- | --- | --- |
| `search.py` | Edited (begun in Period 2) | Type `alpha_beta()` and `think()` at the end of the file | 64 to 110 |
| `board.py` | Copied from `Day 1 - Remus1 plays legal chess/Remus1`, edited | Type `parse_fen()` at the end of the file | 24 to 37 |
| `uci.py` | Copied from `Day 1 - Remus1 plays legal chess/Remus1`, edited | Import `parse_fen`, change the engine's name to Remus2, read `position fen`, and answer after an error | 3, 21, 27 to 31, 55 to 60 |

Type the code shown in the screenshots. The line numbers refer to your own file at this point in the lesson. Work from the top down and preserve the displayed spacing.

## The edits, file by file

### `search.py`

![search.py, lines 64 to 110](../utils/images/Day2/period3_search_lines_64_to_110.png)

Open `search.py` in `Day 2 - Remus2 searches ahead/Remus2`. It ends at line 63, `return alpha`, the last line of `quiescence()`. Leave two blank lines and type the rest; the file has 110 lines when it is done.

`def alpha_beta(position, depth, ply, alpha, beta):` (line 66) is the search. `ply` counts the moves from the root, the position on the board, so `ply == 0` means the root. Lines 69 to 71 search one move deeper when the side to move is in check, so the engine never stops in the middle of a check. `return quiescence(position, alpha, beta)` (line 73) hands over to the captures when the depth runs out. The loop on lines 75 to 86 plays each move, skips it when it leaves your own king in check (lines 77 and 78), and searches the answers with `score = -alpha_beta(child, depth - 1, ply + 1, -beta, -alpha)` (line 80), a recursive call. A score of beta or more is a cutoff: the opponent will never allow this position, so line 82 returns at once. At the root, a new best score also records the move in `best_move` (lines 85 and 86). `return -(MATE_SCORE - ply) if check else 0` (line 88) scores checkmate and stalemate; subtracting `ply` makes a quicker mate score higher.

`def think(position, seconds):` (line 92) replaces Remus1's `think()` and keeps its name and its two inputs, so `uci.py` calls it the same way. It sets the deadline and clears the count (lines 94 to 96). The loop `for depth in range(1, 65):` (line 97) is iterative deepening. The `try` and `except SearchTimeout:` lines (98 to 101) catch the exception that `count_node()` throws when time runs out, just as `try` and `catch` do in Java. Line 104 prints the `info` line, and lines 105 to 109 stop when the engine has found a mate or has used half its time, since the next depth would take longer than all the depths before it.

### `board.py`

![board.py, lines 24 to 37](../utils/images/Day2/period3_board_lines_24_to_37.png)

Open the copied `board.py`. It ends at line 21, the last line of `square_name()`. Leave two blank lines and type `def parse_fen(fields):` (line 24) and its body; the file has 37 lines when it is done. `fields` holds the six FEN fields: the pieces, the side to move, the castling rights, the en passant square, and two move counts.

The loop on lines 26 to 31 reads the pieces from a8 to h1, the same order as squares 0 to 63. A digit counts empty squares, so `"8"` adds a whole empty rank with `board += [EMPTY] * int(letter)` (line 28), and `/` ends a rank. Any other letter is a piece: its place in `".pnbrqk"` is its kind (line 30), and an upper-case letter is a White piece, so `"N"` becomes `WHITE + KNIGHT`, 10 (line 31). Lines 32 to 35 turn the castling field, such as `KQkq`, into the four bits: a letter's place in `"KQkq"` picks the bit, so `"K"` adds `2 ** 0`, 1, and `"q"` adds `2 ** 3`, 8. A `-` adds nothing. Line 36 reads the en passant square, or -1 for `-`, and line 37 returns the position, with White to move when the second field is `"w"`.

### `uci.py`

![uci.py, line 3](../utils/images/Day2/period3_uci_line_3.png)

![uci.py, line 21](../utils/images/Day2/period3_uci_line_21.png)

![uci.py, lines 27 to 31](../utils/images/Day2/period3_uci_lines_27_to_31.png)

![uci.py, lines 55 to 60](../utils/images/Day2/period3_uci_lines_55_to_60.png)

`uci.py` grows from 51 lines to 60. The edits, from the top down:

1. Add `parse_fen` to the board import: `from board import START_POSITION, parse_fen, parse_square, square_name` (line 3).
2. Change `print("id name Remus1")` to `print("id name Remus2")` (line 21), the name Lucas Chess shows.
3. In the `position` branch, replace `for text in words[3:]:` with the five lines from `played = words[3:]` to `for text in played:` (lines 27 to 31). For `position startpos moves e2e4`, the moves start at `words[3]`. For `position fen` the six FEN fields are `words[2:8]`, the word `moves` is `words[8]`, and the moves start at `words[9]`. Either way the loop then plays the moves on the position.
4. At the end of the file, replace the one line `main()` under `if __name__ == "__main__":` with the six lines from `try:` to `raise` (lines 55 to 60). Lucas Chess waits for `bestmove` after every `go` and never notices an engine that has stopped, so a mistake such as an unreadable FEN would freeze the game. The `try` and `except` lines work like `try` and `catch` in Java: when `main()` throws an error, the engine prints the error as an `info string` line, answers `bestmove 0000` so Lucas stops waiting, and `raise` lets the error stop the engine as before.

The verifier prints each actual result beside its `(expected ...)` reference. If it prints a `PROBLEM:` message or a traceback, fix the reported problem and rerun. Continue only after it prints the final success line named in the schedule. These checks cover the listed reference cases, not every position or code branch.

## Done when

The student pair's Remus2 passes every test in `verify_remus2.py`.
