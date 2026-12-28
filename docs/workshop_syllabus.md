# Workshop syllabus

Each day also has its own top folder, such as `Day 1 - Remus1 plays legal
chess`, with a page for the day and a page for each period.

## Prerequisites

The workshop is for students ages 10+ who have some coding experience and know
how to play chess. Before attending, students should understand functions, loops,
and lists in a language such as Java or Scratch. They should know the rules of
chess and recognize notation such as e4 and Nf3.

In the workshop, students use these skills to build chess engines and apply the
engines' ideas to science.

## The week at a glance

Each day has four 90-minute periods: P1 8:30 to 10:00, P2 10:30 to 12:00,
P3 1:00 to 2:30, and P4 3:00 to 4:30.

| Day | What the student pairs build | Code lines typed | Ends with |
| --- | --- | ---: | --- |
| 1 | Remus1: the board, moves, attacks, move generation, a random mover, and the UCI loop | 189 | Remus1 plays legal chess in Lucas Chess |
| 2 | Remus2: the evaluation, the search, and set-up positions | 146 | Remus2 plays Remus1 and the student pair in Lucas Chess |
| 3 | Remus3: pawn structure, the table, killers, the null move, the book, the clock | 185 | Remus3 plays Remus2 and the student pair |
| 4 | Remus4: draw sense, pruning, exchanges, the full evaluation | 146 | Remus4 plays Remus3 and Remus5 |
| 5 | The science project: where to measure, and which crystals | 57 | Science results and the take-home copy |

Student pairs type the code shown in the screenshots, including any `# fmt: skip`
formatting directives, but no explanatory comments or docstrings. The code lines
count what they type, the same count as the engine READMEs, and no day has more
than about 200. The totals leave out the supplied verifier, because students never type it.

The games use the student pair's completed engines. Run the corresponding verifier first.

## How a student pair works

- **Type the screenshots.** The driver types while the navigator reads the period
  screenshot and checks each line. Swap roles every period. The line references
  count the student's file, including spacing shown in the screenshots.
- **Build in the day folder.** Remus1 lives in Day 1's `Remus1` folder. On Days 2
  to 4 copy only the previous engine's runtime Python modules into the next day's
  engine folder, excluding its verifier. Keep the destination's launcher, guide,
  version verifier, and supplied data. Type the new or changed lines shown.
- **Check before playing.** A helper module that exits silently checks syntax and
  imports only. At scheduled checkpoints run that engine's `verify_remusN.py`.
  Expect the version's success line and elapsed time; if it
  prints `PROBLEM:` or a traceback, fix the problem and rerun. The reference checks
  cover specific positions and legal UCI replies. They do not cover every chess
  position or measure Elo.
- **Play your own engine.** After its verifier passes, play the Python engine in the
  student pair's day folder. Lucas Chess starts that engine through its launcher and
  displays the moves and clocks. Short rounds show how the engine plays but do not
  give a reliable rating. Remus5 through Remus8 are supplied Rust engines.
- **Use the prepared laptop.** The instructor completes the
  [laptop preparation guide](instructor_laptop_setup.md) before Day 1. Students
  receive the guides, verifiers, data, and launchers, then create their own engine
  modules. No student types Git or uv commands in class; launchers invoke uv
  automatically.

## Day 1: Remus1, legal chess at random

**Goal for the day:** `Day 1 - Remus1 plays legal chess/Remus1` holds an engine that generates legal moves and chooses one at random. The student pair tests its code with `verify_remusN.py` (with your version number in place of N), then plays together as a team against its Remus1 in Lucas Chess.

### P1, 8:30 to 10:00: Set up, and the board

| Time | Activity |
| --- | --- |
| 8:30 to 9:15 | Get familiar with the laptop the instructor prepared before Day 1. Open `Remus.code-workspace` and locate the Day 1 folder. Open Lucas Chess and find Remus1 through Remus8 under External engines. The instructor installed these engines before class. You can play a Python engine once you type its modules and its verifier passes. Practice the driver and navigator roles. You need no downloads, online accounts, or installation commands in class. |
| 9:15 to 9:30 | On the teacher's laptop, the teacher demonstrates a completed Remus2 against Stockfish 1500 in Lucas Chess (Part 4 of the [Lucas Chess guide](lucas_chess_guide.md)), so the class sees the engine it will build by tomorrow afternoon. Before the game, introduce the Universal Chess Interface (UCI), the text commands and replies that let Lucas Chess play with Remus. Students return to UCI in Period 4, when they write the command loop. |
| 9:30 to 9:40 | In the open Remus workspace, each student pair expands `Day 1 - Remus1 plays legal chess/Remus1` in VS Code's Explorer. The folder holds `remusN.bat`, the one line that starts the engine, and `verify_remusN.py` (with your version number in place of N), which tests the finished engine; the student pair types the engine modules from the screenshots. |
| 9:40 to 10:00 | Type `board.py` (15 code lines): the piece numbers, the starting position, and square names. The reminder before typing: row 0 is rank 8, column 0 is file a, so a8 is square 0 and h1 is square 63. |

### P2, 10:30 to 12:00: Moves and attacks

| Time | Activity |
| --- | --- |
| 10:30 to 10:45 | The position tuple and copy-make: `make_move()` copies the board and returns a new position, so the engine never takes a move back. Reminder of castling rights, en passant, and promotion. |
| 10:45 to 11:15 | Type `make_move.py` (23 code lines). Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |
| 11:15 to 12:00 | Type `attacks.py` (38 code lines): the knight jumps, shared piece directions, `is_attacked()`, and `in_check()`. Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |

### P3, 1:00 to 2:30: Move generation

| Time | Activity |
| --- | --- |
| 1:00 to 1:15 | One function moves every piece but the pawn: a knight or king takes one step, a bishop, rook, or queen slides. Reminder of the castling conditions. |
| 1:15 to 2:20 | Type `move_generation.py` (57 code lines): `add_pawn_move()`, `pawn_moves()`, `piece_moves()`, `castling_moves()`, and `generate_moves()`. Press Run Python File to check for syntax and import errors. It should run cleanly with no errors or output, but this run does not test the functions' behavior. |
| 2:20 to 2:30 | Catch-up. |

### P4, 3:00 to 4:30: The UCI loop, and Remus1 plays

| Time | Activity |
| --- | --- |
| 3:00 to 3:10 | Read [`uci.md`](uci.md) together to learn how Lucas Chess and Remus communicate. A move is legal only if your own king is not attacked after it. |
| 3:10 to 3:50 | Type `search.py` of `Day 1 - Remus1 plays legal chess/Remus1` (12 code lines), whose `think()` plays a random legal move, then `uci.py` (44 code lines). |
| 3:50 to 4:05 | Press Run Python File in `Day 1 - Remus1 plays legal chess/Remus1/verify_remus1.py` and fix any file it names until the terminal prints `Remus1 passes every test`. |
| 4:05 to 4:30 | The student pair plays together as a team in one 10+0 game against its Remus1: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). Its moves are legal but chosen at random; watch how it misses threats. |

**Checkpoint:** Remus1 is complete, 189 code lines, and it passes every test in `verify_remusN.py` (with your version number in place of N).

## Day 2: Remus2 searches ahead

**Goal for the day:** the student pair builds and verifies its Remus2, then observes and plays its own engines in Lucas Chess.

### P1, 8:30 to 10:00: The evaluation

| Time | Activity |
| --- | --- |
| 8:30 to 8:35 | In File Explorer, copy only the engine `.py` modules from `Day 1 - Remus1 plays legal chess/Remus1` into `Day 2 - Remus2 searches ahead/Remus2`, excluding the verifier. Keep the destination guide, verifier, launcher, and supplied data. The rest of Day 2 edits those copies. |
| 8:35 to 8:45 | A score in centipawns: material, plus a bonus or penalty for where each piece stands. A Black piece reads each table upside down. |
| 8:45 to 9:55 | Type `evaluation.py` (30 code lines): load the supplied JSON tables, set the piece values, and define `evaluate()`. The supplied `piece_square_tables.json` stays beside the module; students type none of its values. Press Run Python File to check syntax, imports, and loading the data file. It should run cleanly with no errors or output, but this run does not test evaluation scores. |
| 9:55 to 10:00 | Swap driver and navigator. |

### P2, 10:30 to 12:00: Move ordering and quiescence

| Time | Activity |
| --- | --- |
| 10:30 to 10:50 | Alpha-beta on paper: look ahead, assume both sides play their best, and skip the moves that cannot change the result. MVV-LVA: try pawn takes queen before queen takes pawn. |
| 10:50 to 11:55 | In `Day 2 - Remus2 searches ahead/Remus2`, keep the three import lines of Remus1's `search.py`, change `import random` to `import time`, delete Remus1's random-move `think()`, and type the rest of the top of Remus2's `search.py` (about 50 code lines): the imports and constants, `ordered_moves()`, `count_node()`, and `quiescence()`. |
| 11:55 to 12:00 | Swap driver and navigator. |

### P3, 1:00 to 2:30: Alpha-beta, iterative deepening, and set-up positions

| Time | Activity |
| --- | --- |
| 1:00 to 1:05 | Reminder of checkmate and stalemate: a side with no legal move has lost if in check, and draws if not. |
| 1:05 to 1:55 | Type `alpha_beta()` and `think()` (about 43 code lines), which finish `search.py`. |
| 1:55 to 2:05 | FEN (Forsyth-Edwards Notation) writes a whole position as one line of text. Read the position after 1. e4 field by field: the pieces rank by rank from a8, the side to move, the castling rights, the en passant square, and two move counts. |
| 2:05 to 2:20 | Type `parse_fen()` in `board.py` (14 code lines), then the `position fen` lines and the error guard in `uci.py`. Change the name line in `uci.py` to `id name Remus2`. |
| 2:20 to 2:30 | Press Run Python File in `Day 2 - Remus2 searches ahead/Remus2/verify_remus2.py` and fix any file it names until the terminal prints `Remus2 passes every test`. |

### P4, 3:00 to 4:30: Remus2 against Remus1 and the student pair

| Time | Activity |
| --- | --- |
| 3:00 to 3:25 | Start one round of the student pair's Remus2 against the student pair's Remus1, two 10-minute games played at once in two Lucas workers (Part 4 of the guide), to see what the search buys over a random choice. In each worker's move list, the number after a Remus2 move is its score in pawns, while Remus1, which picks a move at random, shows +0.00 after every move. Each student pair reads its results tab. |
| 3:25 to 4:05 | The student pair plays together as a team in one 10+0 game against its Remus2: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). |
| 4:05 to 4:30, if time remains | One round of the student pair's Remus2 against Stockfish 1500, two 10-minute games played at once in two Lucas workers. |

**Checkpoint:** Remus2 is complete, 323 code lines, and it passes every test in `verify_remusN.py` (with your version number in place of N).

## Day 3: Remus3

**Goal for the day:** the student pair turns its Remus2 into Remus3 by typing the 185
new lines, then tests it in P4. The code at each checkpoint includes the functions needed to start the engine. Successful startup alone does not test chess behavior.

### P1, 8:30 to 10:00: Pawn structure, the bishop pair, and the rook table

| Time | Activity |
| --- | --- |
| 8:30 to 8:35 | In File Explorer, copy only the engine `.py` modules from `Day 2 - Remus2 searches ahead/Remus2` into `Day 3 - Remus3 adds the biggest gains/Remus3`, excluding the verifier. Keep the destination guide, verifier, launcher, and supplied data. |
| 8:35 to 8:45 | Doubled, isolated, and passed pawns, on a position the teacher shows in Lucas Chess. Why two bishops together are worth more than a bishop and a knight. |
| 8:45 to 9:00 | Move `MATE_SCORE` from `search.py` to `board.py`, and add `position_key()` and `move_text()` (8 code lines in `board.py`). |
| 9:00 to 9:55 | In `evaluation.py`, load the supplied rook table, add `pawn_terms()`, the bishop pair, and the lines of `evaluate()` that collect the pawns (38 code lines). Press Run Python File in `uci.py` to check for syntax and import errors. It prints nothing while it waits for UCI commands, and starting it does not test the engine's chess functions. Close that run's terminal before continuing. |
| 9:55 to 10:00 | Swap driver and navigator. |

### P2, 10:30 to 12:00: The table, killer moves, and the null move

| Time | Activity |
| --- | --- |
| 10:30 to 10:45 | Why move order matters to alpha-beta, and why the same position appears by many move orders: e4 e5 Nf3 and Nf3 e5 e4 reach one position. The null move: let the opponent move twice; if the side to move still stands above beta, cut off. |
| 10:45 to 11:00 | Type `transposition_table.py` (22 code lines): `store()` and `probe()`. |
| 11:00 to 11:55 | In `search.py`, add the killer moves and the table probe and store, then `has_pieces()` and null-move pruning in `alpha_beta()` (about 46 code lines). Press Run Python File in `uci.py` to check for syntax and import errors. It prints nothing while it waits for UCI commands, and starting it does not test the engine's chess functions. Close that run's terminal before continuing. |
| 11:55 to 12:00 | Swap driver and navigator. |

### P3, 1:00 to 2:30: The opening book and the clock

| Time | Activity |
| --- | --- |
| 1:00 to 1:10 | An opening book is a list of good first moves in UCI text. In File Explorer, confirm that `opening_book.txt` is already in `Day 3 - Remus3 adds the biggest gains/Remus3`. You do not type the supplied data files, and they do not count as code. |
| 1:10 to 1:35 | Type `opening_book.py` (21 code lines): `load_book()` and `book_moves()`. |
| 1:35 to 2:25 | In `think()`, add the aspiration window and the time that grows when the best move changes; in `uci.py`, add `legal_book_move()`, the game's moves, and the hard time limit (about 30 code lines). |
| 2:25 to 2:30 | Change the name line in `uci.py` to `id name Remus3`. |

### P4, 3:00 to 4:30: The principal variation, then test Remus3

| Time | Activity |
| --- | --- |
| 3:00 to 3:20 | Add `principal_variation()` and the `pv` of the `info` line (about 10 code lines). |
| 3:20 to 4:30 | Press Run Python File in `Day 3 - Remus3 adds the biggest gains/Remus3/verify_remus3.py` until the terminal prints `Remus3 passes every test`. Then play one round of the student pair's Remus3 against the student pair's Remus2, two 10-minute games played at once in two Lucas workers. Once Remus3 leaves the book, its predicted line appears in the box at the bottom right of its worker window; Remus2 does not report a principal variation. Each student pair compares an opening sequence with `Day 3 - Remus3 adds the biggest gains/Remus3/opening_book.txt`. Matching a listed move alone does not prove it came from the book. |
| If time remains | The student pair plays together as a team in one 10+0 game against its Remus3: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). |
| If more time remains | One round of the student pair's Remus3 against Stockfish 1500, two 10-minute games played at once in two Lucas workers. A student pair that also played Stockfish 1500 on Day 2 compares the results. |

Play stops at 4:30, the end of the period, even in the middle of a game.

**Checkpoint:** Remus3 is complete, 508 code lines, and it passes every test in `verify_remusN.py` (with your version number in place of N).

## Day 4: Remus4

**Goal for the day:** the student pair types the 146 new lines of Remus4 and runs the verifier at the end of each period.

### P1, 8:30 to 10:00: Draw sense and searching less

| Time | Activity |
| --- | --- |
| 8:30 to 8:35 | In File Explorer, copy only the engine `.py` modules from `Day 3 - Remus3 adds the biggest gains/Remus3` into `Day 4 - Remus4 adds everything else/Remus4`, excluding the verifier. Keep the destination guide, verifier, launcher, and supplied data. |
| 8:35 to 8:45 | Reminder of threefold repetition and the fifty-move rule. Late move reductions, principal variation search, and futility pruning: three ways to spend less time on moves that are probably bad. |
| 8:45 to 9:55 | Add the halfmove clock to `board.py` and `make_move.py` and the game history to `uci.py`, then add `is_draw()`, the history list, futility pruning, late move reductions, and PVS in `search.py` (about 34 code lines). Press Run Python File in `Day 4 - Remus4 adds everything else/Remus4/verify_remus4.py` until the terminal prints `Remus4 after Period 1 passes every test`. |
| 9:55 to 10:00 | Swap driver and navigator. |

### P2, 10:30 to 12:00: Static exchange evaluation

| Time | Activity |
| --- | --- |
| 10:30 to 10:45 | A capture is good only if the whole exchange on its square wins material: play it out on paper, cheapest attacker first. |
| 10:45 to 11:50 | Type `exchange.py` (36 code lines): `cheapest_attacker()` and `exchange_score()`. In `quiescence()`, add delta pruning and skip the captures that lose material (about 9 code lines). |
| 11:50 to 12:00 | Press Run Python File in `Day 4 - Remus4 adds everything else/Remus4/verify_remus4.py` until the terminal prints `Remus4 after Period 2 passes every test`. |

### P3, 1:00 to 2:30: The endgame evaluation

| Time | Activity |
| --- | --- |
| 1:00 to 1:15 | Reminder of insufficient material. In the endgame the king comes to the center, and the side that is ahead drives the lone king to the edge. |
| 1:15 to 2:25 | In `evaluation.py`, load the supplied endgame king table and add the taper that blends the two king tables, mobility, `mating_bonus()`, and insufficient material (about 35 code lines). Press Run Python File in `Day 4 - Remus4 adds everything else/Remus4/verify_remus4.py` until the terminal prints `Remus4 after Period 3 passes every test`. |
| 2:25 to 2:30 | Swap driver and navigator. |

### P4, 3:00 to 4:30: The pawn terms, then test Remus4

| Time | Activity |
| --- | --- |
| 3:00 to 3:30 | Reminder of the rule of the square. In `pawn_terms()`, add the pawn race, rooks on open files, and `king_safety()` (about 32 code lines). Change the name line to `id name Remus4`. |
| 3:30 to 4:00 | Press Run Python File in `Day 4 - Remus4 adds everything else/Remus4/verify_remus4.py` until the terminal prints `Remus4 passes every test`. Then play one round of the student pair's Remus4 against the student pair's Remus3, two 10-minute games played at once in two Lucas workers. |
| 4:00 to 4:30 | One round of the student pair's Remus4 against Remus5, two 10-minute games played at once in two Lucas workers. Remus5 is the student pair's Remus4 written in Rust, with the same evaluation and search and a larger table, so compare the game results. This round does not isolate speed from table size or prove a playing-strength difference. |
| If time remains | The student pair plays together as a team in one 10+0 game against its Remus4: 10 minutes per side, with no increment. The student pair chooses White or Black and agrees on each move (Part 3 of the guide). |

Play stops at 4:30, the end of the period, even in the middle of a game.

**Checkpoint:** Remus4 is complete, 654 code lines, and it passes every test in `verify_remusN.py` (with your version number in place of N).

## Day 5: The science project

**Goal for the day:** the student pairs aim the engine's ideas at two problems from a
synchrotron beamline, report what their science SI found, and take their code home.

The project uses two programs, `hidden_peak.py` and `phase_hunt.py`. The student pair
works in the Day 5 folder. Each program supplies the graphing and measurement code; student pairs type the function bodies shown in the period screenshots. Both use common Python modules. Neither imports the engine:
they reuse the engine's ideas, not its code.

| Chess engine | Hidden peak | Phase hunt |
| --- | --- | --- |
| Legal moves | Squares not yet measured | Library phases not yet in the set |
| `make_move()` | Add a reading | Add a phase to the set |
| Evaluation | Predicted value plus distance to the nearest reading | Peaks explained, minus peaks left over, missing, and phases used |
| Search | Choose the best-scoring square | Score every set of up to three phases |
| Several moves with the best score | | Several sets tie: the pattern cannot decide |
| Reference checks with `verify_remusN.py` (with your version number in place of N) | Manually compare the averages over 100 generated samples | Manually compare the verdict counts on 200 generated powders |

The science programs call the student pair's functions and print benchmark results, but their "expected" messages are fixed reference text, not automatic pass/fail checks. Compare the actual numbers with the supplied-setting references before tuning parameters. Close each graph window to continue. In Period 2, `NotImplementedError: Write search()` after the greedy results and graph is expected; Period 3 supplies that function.

### P1, 8:30 to 10:00: Where to measure next

| Time | Activity |
| --- | --- |
| 8:30 to 8:45 | A 10 by 10 sample hides a hot spot, and every measurement costs beam time. Choosing the next square is choosing a move: list the candidates, score each one, keep the best. |
| 8:45 to 9:30 | Write `candidate_squares()`, `score_candidate()`, and `choose_next_measurement()` in `hidden_peak.py` (19 code lines). Press Run Python File in `Day 5 - Solve a science problem with chess SI/hidden_peak.py`. With `EXPLORE_WEIGHT = 8`, compare the printed averages: random 54.3; greedy weights 0, 8, and 40: 17.5, 9.4, and 19.4. Close each of the two graph windows to finish. |
| 9:30 to 10:00 | After matching the default results, change `EXPLORE_WEIGHT`, save, and rerun `Day 5 - Solve a science problem with chess SI/hidden_peak.py`. The program compares weights 0, the chosen value, and 40 over 100 generated samples. It also prints a 24.7 average for expectimax, from a separate lookahead demonstration over only 10 samples. That average is not part of the 100-sample comparison. Record the chosen weight and measured averages; the printed expectation text is a fixed reference. |

### P2, 10:30 to 12:00: Name the crystals, the greedy way

| Time | Activity |
| --- | --- |
| 10:30 to 10:45 | The PDF beamline at Brookhaven's NSLS-II and its daily question: which crystal phases are in this powder? Each phase makes its own fingerprint of X-ray peaks. |
| 10:45 to 11:15 | Write `score()` in `phase_hunt.py` (11 code lines): a point for each explained peak, and a point lost for each left-over peak, missing peak, and phase used. |
| 11:15 to 12:00 | Write `greedy_phases()` (15 code lines), then press Run Python File in `Day 5 - Solve a science problem with chess SI/phase_hunt.py`. With the supplied settings, compare the printed counts: 166 right, 0 "can't tell", and 34 wrong over 200 generated powders. The program reports powder 12 as anatase and gold instead of anatase and silver. Close its graph; `NotImplementedError: Write search()` is expected until Period 3. |

### P3, 1:00 to 2:30: Search every set, and verify

| Time | Activity |
| --- | --- |
| 1:00 to 1:15 | The tree of phase sets beside Remus's game tree: a set is a position and adding a phase is a move. Quartz then rutile is the same set as rutile then quartz, the same idea as the transposition table. |
| 1:15 to 1:50 | Write `search()` (12 code lines), which scores every set of up to three phases and keeps every set that ties for the best score. |
| 1:50 to 2:15 | Press Run Python File in `Day 5 - Solve a science problem with chess SI/phase_hunt.py` with the supplied settings (`PHASE_COST = 1`, `MISSING = 1`). Close the first graph to reach the search results. Manually compare 139 right, 52 "can't tell", and 9 wrong with greedy's 166 right and 34 wrong; expect 176 sets in library order and 821 in every order. Close the second graph to finish. Then change `PHASE_COST` and `MISSING`, save, and rerun; record the new counts, which can differ from the default counts. |
| 2:15 to 2:30 | The programs that search the same tree on real synchrotron data, and the agent that steers measurements at a beamline. |

### P4, 3:00 to 4:30: Science results and take-home

| Time | Activity |
| --- | --- |
| 3:00 to 3:10 | Each student copies the Remus folder to a USB drive in File Explorer, leaving out `.venv`, then opens the copied folder in VS Code and opens an engine file and both science files. This checks that those files are present and readable; it does not test execution on another computer. The destination computer needs the setup in `README.md`. |
| 3:10 to 3:30 | Reopen `Remus.code-workspace` in the original folder on the class laptop, where `.venv` is installed. Each student pair uses Run Python File on `Day 5 - Solve a science problem with chess SI/hidden_peak.py` and `Day 5 - Solve a science problem with chess SI/phase_hunt.py`, closing each graph window to continue. Record the measured averages and right, wrong, and "can't tell" counts, together with `EXPLORE_WEIGHT`, `PHASE_COST`, and `MISSING`. Changed settings can produce different results from the printed references. The class collects the settings and results on the board. |
| 3:30 to 3:45 | Compare these supplied examples for the default settings: powder 0 is correctly identified as silicon and zincite; powder 12 ties between anatase with gold and anatase with silver. The normal program run displays powder 12, not powder 0. At the default settings, 50 of the 52 "can't tell" answers involve this gold/silver tie. Their library peaks differ by less than `TOLERANCE = 0.3`; discuss what additional measurement could distinguish them. Results with tuned settings can differ. |
| 3:45 to 4:20 | Each student pair presents its results, its parameter values, and its answer for powder 12 in three minutes. |
| 4:20 to 4:30 | What comes next: SI agents that steer real experiments at light sources such as NSLS-II. |

**Checkpoint:** every student pair has compared its default benchmark results with the references, recorded the effects of its chosen parameters, and presented its findings. Every student leaves with a readable copy of the code on a USB drive.
