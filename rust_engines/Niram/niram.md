# Niram

[Why the name Niram](#why-the-name-niram) |
[Overview](#overview) |
[Differences from Remus6](#differences-from-remus6) |
[Source files and lines of code](#source-files-and-lines-of-code) |
[Running and configuring](#running-and-configuring) |
[Architecture and call diagrams](#architecture-and-call-diagrams) |
[How a turn is played](#how-a-turn-is-played) |
[The ten plans](#the-ten-plans) |
[Search, evaluation, and memory](#search-evaluation-and-memory) |
[Time management and pondering](#time-management-and-pondering) |
[Diagnostics and playing strength](#diagnostics-and-playing-strength) |
[Verification and limitations](#verification-and-limitations) |
[Further reading](#further-reading)

## Why the name Niram

Remus echoes Rimush, the son of Sargon of Akkad. Niram shortens Naram-Sin, Sargon's
grandson, the next heir in the family line. Rimush (about 2279 to 2270 BC) ruled
first after Sargon, and his brother Manishtushu (about 2270 to 2255 BC) followed
him. Naram-Sin was Manishtushu's son, and he brought the Akkadian Empire to its
height.

The engine family follows the same line. Sargon, the 1978 chess program by Dan and
Kathe Spracklen, gave its name to the first generation, and
[Remus](../../README.md) is its heir. Niram is built from Remus6, written in Rust,
so it takes the name of the generation after Remus.

## Overview

Niram is [Remus6](../Remus6/remus6.md) made to play like a club player. It
searches as deep as Remus6 and then gives some of that strength away on purpose:
on about one turn in three it thinks for a long time and plays the third best
move or a lower one. The moves it plays in a row follow one of ten plans, such as
developing the pieces or pushing the queenside pawns, and the time it takes
varies with the kind of turn. Students do not type its Rust source.

Three rules keep the weaker moves from looking like a machine's mistakes:

1. A lesser move never loses material to the opponent's next move and never
   passes up a capture that wins material at once. A knight can still be lost to
   a fork or a trap two moves later.
2. A lesser move scores within 400 centipawns of the best move, so the engine can
   give up a knight or bishop (300) and never a rook (500).
3. A best move that takes back on the square where the opponent just captured is
   played at once.

## Differences from Remus6

Remus6 returns the best move its search finds. Niram ranks five root moves
at every depth, the best move and up to four lesser candidates, and then chooses
among them. The choice depends on the kind of turn, which the engine draws at
random, and on the plan in hand.

| Topic | Remus6 | Niram |
| --- | --- | --- |
| Move played | The best move of the search | The best move on most turns; the third best move or a lower candidate on about one turn in three |
| Plans | None | One of ten plans, held for 6 to 12 turns |
| Thinking time | Until the first depth completed past half the planned time, longer when the best move changes | At most 1.5 seconds, 10% to 50%, or 80% to 110% of the planned time, by the kind of turn |
| Opening book | Embedded book | The same embedded book, off by default: a book move is a best move. The `OpeningBook` option turns it on |
| Tablebase | Optional root advice from Lichess | None, and no network code |
| Random numbers | None | Started from the clock and the process number, or from the `Seed` option |
| Search, evaluation, table, pondering | As described in the Remus6 guide | The same code |

Ten of the fourteen source files are identical to the Remus6 files of the same
name. `search.rs`, `main.rs`, and `search_control.rs` hold the changes, and
`plans.rs` is new.

## Source files and lines of code

Comparison baseline: [Remus6](../Remus6/remus6.md).

Lines of code counts nonblank runtime source lines, excluding standalone comments and Rust
documentation comments. Change is the net difference, not lines edited or typed. A zero
means that file is absent from that version. Supporting files and external checks are
excluded.

| File | Niram lines of code | Remus6 lines of code | Change | Responsibility |
| --- | ---: | ---: | ---: | --- |
| `src/board.rs` | 204 | 204 | 0 | Native position, bitboards, keys, and UCI move text |
| `src/make_move.rs` | 78 | 78 | 0 | Copy-make moves and halfmove counter |
| `src/attacks.rs` | 147 | 147 | 0 | Attacks and king safety |
| `src/move_generation.rs` | 166 | 166 | 0 | Pseudo-legal moves and special moves |
| `src/evaluation.rs` | 460 | 460 | 0 | Material, positional weaknesses, outposts, and king cover, with a cache of pawn-structure scores |
| `src/exchange.rs` | 99 | 99 | 0 | Static exchange evaluation |
| `src/opening_book.rs` | 48 | 48 | 0 | Embedded opening lines |
| `src/transposition_table.rs` | 171 | 171 | 0 | Fixed 512 MiB search table, multiply-shift indexing, and Windows allocation |
| `src/search.rs` | 900 | 520 | +380 | Alpha-beta search, ranking of five root moves, the one-move check, turn kinds, and the choice among candidates |
| `src/plans.rs` | 405 | 0 | +405 | The ten plans: a weight for each position and a score for each move |
| `src/search_control.rs` | 328 | 325 | +3 | Input queue, cancellation, the ponder clock, and the hard limit of a turn |
| `src/table_metrics.rs` | 34 | 34 | 0 | Transposition-table probes, hits, cutoffs, stores, and replacements |
| `src/diagnostics.rs` | 61 | 61 | 0 | Independent persistent search and ponder log writers |
| `src/tablebase.rs` | 0 | 253 | -253 | FEN, HTTPS, JSON validation, cache, cooldown, and bounded wait |
| `src/main.rs` | 425 | 350 | +75 | UCI options, legal predictions, pondering before the reply, the `planscores` command, and search control |
| **Total** | **3,526** | **2,916** | **+610** | |

### Supporting files

| File | Responsibility |
| --- | --- |
| `Cargo.toml`, `Cargo.lock` | Build settings; the engine depends on no external crate |
| `rust-toolchain.toml`, `.cargo/config.toml` | Compiler selection and CPU target |
| `opening_book.txt` | The opening lines of Remus6, embedded in the executable at build time |
| `niram.exe` | Executable selected by the GUI |

## Running and configuring

Select [`niram.exe`](niram.exe) as an external UCI engine. Its identity is
`Niram`. Set the GUI opening book to `<None>`, including in each tournament
entry, so every move comes from the engine. The Lucas Chess installer of the
workshop registers Remus1 through Remus8 only; add Niram by hand.

Launching the engine alone opens no chess board and normally waits silently for
UCI input. A GUI sends the commands and displays the returned moves; adding the
engine to its list confirms configuration, not chess correctness.

### UCI options

| Option | Type | Default | Allowed values | Purpose |
| --- | --- | --- | --- | --- |
| `LesserPercent` | spin | 33 | 0 to 100 | The share of turns that play a lesser move. 0 plays no lesser move; 100 plays one on every turn that offers a choice |
| `LesserRank` | spin | 3 | 2 to 3 | The rank a lesser turn starts from: 3 looks at the third best move and the candidates after it, 2 at the second best move and the candidates after it |
| `LesserMargin` | spin | 400 | 0 to 200000 | A lesser candidate scores within this many centipawns of the best move. 200000 accepts any move, however bad |
| `OneMoveCheck` | check | true | true, false | Require every lesser candidate to pass the one-move check |
| `UsePlans` | check | true | true, false | Hold plans, draw the kind of each turn, and vary the thinking time. False plays a [fixed rule](#fixed-rules) |
| `OpeningBook` | check | false | true, false | Play the moves of the embedded [opening book](#the-opening-book) while the game follows one of its lines |
| `Seed` | spin | 0 | 0 to 1000000000 | A value above 0 starts the random numbers from that value, so a check can repeat its draws. 0 keeps the start taken from the clock |
| `Plan` | combo | Auto | Auto or one of the ten plan names | Hold one plan in place for a check. Auto lets the engine draw its plans |
| `Ponder` | check | false | true, false | Enable predictions and GUI-controlled pondering |
| `ChoiceDiagnostics` | check | false | true, false | Report the plan, the kind of turn, the moves that fail the one-move check, and the candidates as `info string` lines |
| `SearchDiagnostics` | check | false | true, false | Append search timing, nodes/sec, and cache measurements to `logs/search_<pid>_<session>.txt` |
| `PonderDiagnostics` | check | false | true, false | Report ponder timing through UCI stdout and append `logs/ponder_<pid>_<session>.txt` |

`LesserPercent` is the strength dial. Raising it makes the engine weaker, and the
plans and the varied thinking time stay the same. `LesserRank`, `LesserMargin`,
`OneMoveCheck`, and `UsePlans` select the other rules measured in the
[Elo estimate](#elo-estimate) table, and their defaults give the rules this guide
describes.

### Requirements and build

The supplied executable runs on Windows 11 without Python or Rust installed. Maintaining
source requires the stable toolchain selected by `rust-toolchain.toml`. From the engine
folder, build with `cargo build --release --locked --offline`; the result is
`target/release/niram.exe`. Copy it over `niram.exe` in the engine folder
while no GUI is running the engine. The engine uses no external crate, so the build
needs no network. The supplied executable is a plain release build, without the
profile-guided optimization of Remus5 through Remus8.

`cargo fmt --check` reports formatting differences without editing, and `cargo clippy`
reports compiler and lint diagnostics. Successful formatting or lint checks do not
exercise move generation, evaluation, search, or the choice of a move.

### Supported commands

The engine accepts `position startpos moves ...`, `position fen ...`, timed `go`,
`go depth N`, `go perft N`, `eval`, and `planscores`, in addition to the UCI handshake
and options. It also supports `go infinite`, `go ponder`, `ponderhit`, and live `stop`;
`isready` remains responsive during search. A FEN-only position has no repetition
history before that FEN, and no record of a capture to take back. Wait for `bestmove`
before starting another search or sending `quit`.

Lucas Chess sends `position fen` for a game that starts from a set-up position. If
the engine panics, a panic hook prints `info string error ...` and `bestmove 0000`
before the process ends, so Lucas Chess is not left waiting for a move.

`go depth N` ranks the candidates to depth N and applies no time limit. The engine
still draws the kind of turn at depth 6, so two runs of the same fixed-depth search
can return different moves unless `Seed` is set and each run starts a new process.

`planscores` prints one line per plan for the current position: the plan's weight
and its score for every legal move that scores above 0. It ends with
`planscores done` and returns no `bestmove`. For example, after `position startpos`
the line for Center reads
`planscores Center weight 2 c2c4=15 d2d4=30 e2e4=30 f2f4=15 b1c3=15 g1f3=15`.

## Architecture and call diagrams

### Module overview

These diagrams describe the Rust source of Niram. A module arrow records
an explicit reference to another engine module, including imported functions,
types, and constants. It is a dependency view, not a complete function call graph.
Every runtime Rust module appears, including modules used only for data types.
Colors identify the same modules across Python and Rust: `main.rs` shares the blue
of `uci.py`, the search module uses orange, and `plans.rs` uses lime. Conceptual
nodes use the color of the module they represent. Labels identify the module even
when colors are difficult to distinguish.

![Niram module references](../../utils/mermaid/Niram/modules.svg)

`plans.rs` and `search.rs` name each other. The search calls `plan_weight()` and
`plan_score()`, and the plans read two helpers of the search: `captured_kind()`
names the piece a move takes, and `material()` counts the material balance.

### One turn

The turn view follows one `go` command. The arrows can collapse intermediate
helpers; they are conceptual flow, not execution frequency or a complete call
graph. Named functions are checked against source definitions. The manifest
records source hashes to detect drift.

![Niram turn flow](../../utils/mermaid/Niram/turn.svg)

The same turn in words:

1. `main.rs` reads the clock, plans the time, and records the square where the
   opponent just captured, if it captured.
2. `Search::think()` lists the legal moves. With one legal move it searches and
   plays that move.
3. `Search::one_move_failures()` finds the moves that lose material to one reply
   or pass up a capture that wins material at once.
4. `Search::update_plan()` keeps the plan in hand or draws another, reading
   `plan_weight()` for each plan.
5. At each depth the search ranks the best move and up to four lesser candidates
   with `alpha_beta()`. The fourth and fifth ranks search only the moves with a
   `plan_score()` above 0.
6. At depth 6 `Search::draw_kind()` draws the kind of turn: Obvious, Sound, or
   Lesser. The kind sets a time target, and `SearchControl::shorten()` makes that
   target the hard limit of the turn.
7. After each depth `Search::choose()` selects a candidate by the kind and the
   plan, reading `plan_score()` for each candidate it considers.
8. When the time target passes or the depth limit is reached, `main.rs` prints
   `bestmove` with the choice of the last completed depth.

| View | Boxes | Arrows | Editable source |
| --- | ---: | ---: | --- |
| [Modules](../../utils/mermaid/Niram/modules.svg) | 13 | 35 | [Mermaid](../../utils/mermaid/Niram/modules.mmd) |
| [Turn](../../utils/mermaid/Niram/turn.svg) | 15 | 17 | [Mermaid](../../utils/mermaid/Niram/turn.mmd) |

Open SVGs in a browser to zoom without losing text clarity. Matching `.mmd` files are editable Mermaid sources; render with Mermaid CLI 12.2.0 and the supplied ELK layout settings.

## How a turn is played

### Ranking five candidates

At every depth the engine searches the root position up to five times. The first
search finds the best move. Each later search skips the moves already ranked and
finds the best of the rest, so the second search returns the second best move and
the third search the third best. The fourth and fifth searches look only at moves
that serve the plan in hand, which puts plan moves among the candidates even when
they are not among the three best.

A lesser candidate must pass the one-move check and score within 400 centipawns of
the best move. The ranking stops at the first candidate that scores further below,
because every later one scores lower still. The best move itself is exempt from
the one-move check: a deep search can find a sound sacrifice.

Each rank comes from its own search with its own pruning, so a later candidate can
score a few centipawns above an earlier one. The choice reads the scores, not the
order, when two candidates fit the plan equally.

### The one-move check

Before the deep search, every legal move gets a one-move score: the lowest
material balance that any single reply leaves, once the captures after that reply
have played out. The check counts material alone, in the piece values of
`evaluation.rs`: pawn 100, knight and bishop 300, rook 500, queen 900.

A move fails when its one-move score stands a pawn or more below the best one-move
score. That happens in two ways:

- One reply to the move wins material or gives checkmate at once.
- Another move wins material or gives checkmate at once, and this move passes it up.

For example, with a black bishop on b4 that the pawn on a3 can take for nothing,
25 of White's 26 moves fail the check and only axb4 passes. A quiet reply that wins
material a move later, such as a fork, leaves the one-move score alone. In the
Noah's Ark trap, Qxd4 takes a pawn back and passes the check, and Black's ...c5
and ...c4 then trap the bishop on b3: the kind of loss this engine accepts in a
lesser candidate.

In the Kiwipete test position, where 46 of 48 moves fail, the check visits about
97,000 positions and takes under 0.03 seconds.

### The kind of turn

The engine draws the kind of each turn once the search completes depth 6, a few
milliseconds after it starts.

| Kind | When | Move played | Thinking time |
| --- | --- | --- | --- |
| Obvious | No lesser candidate exists: one legal move, a best move that takes back a captured piece, or no other move that passes the one-move check within 400 centipawns | The best move | At most 1.5 seconds |
| Sound | Drawn on about two turns in three | The best move, or a candidate within 30 centipawns of it that fits the plan better | 10% to 50% of the planned time |
| Lesser | Drawn on about one turn in three | The third best move or a later candidate, whichever fits the plan best | 80% to 110% of the planned time |

A position counts as hard when three candidates score within 50 centipawns of the
best move, or when the best move changed between depth 5 and depth 6. With
`LesserPercent` at its default of 33, a hard position draws a lesser turn 36 times
in 100 and an easy one 16 times in 100, as a player goes wrong more often where the
right move is hard to see. Most positions with a choice count as hard.

A search that finds a forced checkmate for either side before depth 6 stops there
and plays its best move without drawing a kind.

### Choosing the move

On a sound turn the engine looks at the best move and at the candidates that score
within 30 centipawns of it, and plays the one with the highest plan score. On a
lesser turn it looks at the third best move and the candidates after it, and plays
the one with the highest plan score. With only two candidates, a lesser turn plays
the second best move. Of two candidates with equal plan scores, the one with the
higher search score is played.

For example, in the starting position with the Development plan, a search to
depth 8 ranks e2e4 first, b1c3 second, and d2d4 third, and the two plan slots hold g1f3 and e2e3.
A sound turn plays b1c3: it scores within 30 centipawns of e2e4 and Development
gives a knight move 30 against 15 for a center pawn. A lesser turn looks at d2d4,
g1f3, and e2e3 and plays g1f3 for the same reason.

With `LesserRank` at 2, a lesser turn looks at the second best move as well. In
the example it looks at b1c3, d2d4, g1f3, and e2e3 and plays b1c3: b1c3 and g1f3
both score 30 for the plan, and b1c3 has the higher search score.

### Fixed rules

With `UsePlans` false the engine holds no plan, draws no kind, and thinks for the
time Remus6 would take. Every turn follows one rule: rank the best move and the
moves below it down to `LesserRank`, and play the lowest of them that scores within
`LesserMargin` of the best move. `LesserPercent` and `Plan` have no effect.

For example, with `LesserRank` at 3 and `LesserMargin` at 100, a search that scores
its three best moves 23, 13, and -90 plays the second: the third stands 113
centipawns below the best. With `OneMoveCheck` true, only moves that pass the
one-move check are ranked below the best move. A best move that takes back on the
square where the opponent just captured is played under every rule.

A fixed rule searches the root two or three times at each depth, where a turn with
plans searches the root up to five times.

### The opening book

With `OpeningBook` false, the default, the engine chooses every move of the game
by the rules above. With `OpeningBook` true it plays from the book of Remus6 while
the game follows one of the book's lines: after 1. e4 e5 2. Nf3, for example, it
answers at once with Nc6, Nf6, or d6. A book move skips the search, the plan, and
the kind of turn, and every book move is checked with the engine's own move
generator. When the game leaves the book, the rules above choose the move. The
[Remus6 guide](../Remus6/remus6.md) describes the book and its lines.

The book applies only to a game sent as `position startpos moves ...`, and never to
`go depth` or `go infinite`.

## The ten plans

A plan gives two numbers. Its weight says how well the plan suits the side to move,
with 0 for a plan that does not apply. Its score says how well a move serves the
plan, with 0 for a move the plan has no use for.

| Plan | Applies when (weight) | Moves it scores |
| --- | --- | --- |
| `KingAttack` | The side has a queen and at most one piece left to develop (2) | A piece moving nearer the enemy king: 10 per king step, 15 more for arriving within two steps, 15 more for a check. A pawn moving on the king's file or beside it: 10 |
| `PawnStorm` | The kings stand on opposite wings, one on files a to c and the other on files f to h, and the side has a queen or rook (5) | A pawn moving on the enemy king's file or beside it: 20 plus 5 per rank reached. A rook moving to such a file that holds no own pawn: 15 |
| `PassedPawn` | The side has a passed pawn (4) | Promotion: 90. A pawn move that leaves the pawn passed: 30 plus 5 per rank reached. A rook moving behind a passed pawn on its file: 25. The king stepping nearer a passed pawn: 10 |
| `OpenFile` | The side has a rook, and some file holds no own pawn and no own rook (3) | A rook moving to a file with no own pawn: 30 for an open file, 20 for a half-open one, 15 more when another own rook or queen stands on that file. A rook reaching the seventh rank: 20. A queen scores half |
| `Simplify` | The side is ahead in material by 100 (3) or by 200 or more (5) | An even trade of pieces: 30 plus a twentieth of the piece value. A piece taking a more valuable piece: 20 |
| `KnightOutpost` | The side has a knight and an outpost square exists (3) | A knight landing on an outpost: 40. A knight moving to within one jump of an outpost: 15 |
| `Center` | At least ten knights, bishops, rooks, and queens remain on the board (2) | A pawn to d4, e4, d5, or e5: 30. A pawn to c4, f4, c5, or f5: 15. A knight or bishop into the four center squares: 20, or into the sixteen central squares: 15. A rook to the d-file or e-file: 10. A queen into the central squares: 5 |
| `Development` | Pieces remain to develop: one (2), or two or more (6) | Castling: 40. A knight or bishop leaving the back rank: 30. A d-pawn or e-pawn leaving its starting square: 15. A back-rank rook moving to the d-file or e-file: 10 |
| `QueensidePush` | The king stands on files e to h, at most one piece is left to develop, at least six knights, bishops, rooks, and queens remain on the board, and the side has a pawn on files a to c (2) | A pawn moving on files a to c: 20 plus 5 per rank reached. A rook moving to those files: 10 |
| `KingActivity` | No queens and at most four knights, bishops, and rooks remain on the board (6) | The king stepping nearer the center: 20 per step. The king stepping nearer the nearest pawn: 10 more |

The pieces left to develop are the knights and bishops on the side's back rank,
plus one while the side keeps a castling right. An outpost is a square on the
side's ranks 4 to 6 that one of its pawns guards, that holds none of its own
pieces, and that no enemy pawn can attack. Ranks count from the side's own back
rank, so rank 4 is the fifth row from the top for White and the fourth for Black.

### Holding and changing a plan

At the start of each turn with a choice, the engine keeps the plan in hand or
draws another. A plan lasts 6 to 12 turns and ends sooner when its weight falls to
0. The draw favors the plans with larger weights: in the starting position
Development has weight 6 and Center has weight 2, so Development is drawn three
times in four. When no plan applies, every plan score is 0 and the search scores
alone decide. `ucinewgame` drops the plan in hand.

A plan favors moves that match a pattern. The engine does not judge whether the
plan is working, so it can keep a plan for a few turns after a player would have
dropped it.

## Search, evaluation, and memory

The alpha-beta search, quiescence, move ordering, evaluation, and the fixed 512 MiB
transposition table are those of Remus6, and the
[Remus6 guide](../Remus6/remus6.md#search-and-evaluation) describes them. Two root
additions support the ranking: the root skips the moves already ranked, and it
tries first the move that held the same rank one depth earlier.

The one-move check reuses the quiescence search with one switch: while the check
runs, quiescence scores a position by its material alone and not by the full
evaluation.

Ranking five moves costs time at every depth: the engine searches the root up to
five times where Remus6 searches it once, so it completes fewer depths in the
same time.

## Time management and pondering

For each move the engine plans a thirtieth of its clock plus half the increment,
with a hard limit of three times that plan or a fifth of the clock, whichever is
less. `go movetime` sets both the plan and the hard limit. These rules match
Remus6.

The kind of turn then sets a target inside that plan. In a 15+0 game the first
move plans 30 seconds, so an obvious move takes at most 1.5 seconds, a sound move
3 to 15 seconds, and a lesser move 24 to 33 seconds. The search ends after the
first depth it completes past 80% of the target, and it stops in the middle of a
depth at the target itself. In that case the engine plays the choice of the last
completed depth.

The engine supports standard UCI pondering with the `Ponder` option, as Remus6
does: it searches the position before the predicted reply on the opponent's time,
and `ponderhit` ends that search and starts the engine's own clock. The search on
the opponent's time ranks one move only, an ordinary best-move search that fills
the table. After a hit the engine searches the reached position, draws the kind of
turn, and applies the target to its own clock. See
[Time management and pondering](../Remus6/remus6.md#time-management-and-pondering)
in the Remus6 guide for the hit rules, which are unchanged. The book rules of that
section apply with `OpeningBook` true.

## Diagnostics and playing strength

`ChoiceDiagnostics` defaults to false. When enabled, each turn with a choice adds
four `info string` lines to UCI stdout:

| Line | Content |
| --- | --- |
| `info string one-move failures: ...` | The moves that fail the one-move check |
| `info string plan Development` | The plan in hand, or `None` |
| `info string kind Lesser hard` | The kind of turn and whether the position counted as hard |
| `info string choice kind=... plan=... played=... candidates=...` | Each candidate as `move/search score/plan score`, best first, and the move played |

With `UsePlans` false a turn reports the choice line alone, with the kind `Fixed`
and the plan `None`, after the one-move failures when `OneMoveCheck` is true.

`SearchDiagnostics` and `PonderDiagnostics` write the same files as in Remus6, in a
`logs` folder beside the executable. See
[Search logs and measurements](../../docs/search_logging.md) for the fields.

### Elo estimate

Niram rates 1990 Elo with a 95% margin of 230, the top of the Class A range
in the [ratings guide](../../docs/fide_titles_and_elo_ratings.md). The estimate
comes from 16 games against Stockfish limited to 1500, 1800, 2100, and 2400 Elo,
four games at each level with two as White and two as Black, at 15 minutes a side
with no increment and pondering on.

| Stockfish level | Niram score in 4 games |
| ---: | ---: |
| 1500 | 4 |
| 1800 | 2.5 |
| 2100 | 1.5 |
| 2400 | 0.5 |

A full-strength Stockfish judges each game. It ends a game when one side stays
ten pawns ahead for three looks in a row or the score stays level late in the
game. The limited Stockfish players use a 200 ms Move Overhead. No game in the
run ended on time. In those games the opponent played the reply the engine
predicted 30 times in 100.

The table below gives the measurements that led to these rules. The first row is
the Remus6 rating from the [version guide](../../docs/remus_versions.md). Each
other row is Remus6 with one rule for choosing the move, rated in 16 games under
the conditions above. With 16 games the 95% margins are wide, 220 to 320 Elo, so
the rows show an order of strength and not exact values.

| Rule for choosing the move | Elo estimate | `LesserPercent` | `LesserRank` | `LesserMargin` | `OneMoveCheck` | `UsePlans` | `OpeningBook` | `Seed` | `Plan` |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- | ---: | --- |
| The best move (Remus6) | 2824 | Play Remus6 | | | | | | | |
| A plan-fitting lesser move within 400 centipawns on about one turn in three | 2151 | 33 | 2 | 400 | true | true | false | 0 | Auto |
| The second best move on every turn, within 100 centipawns of the best | 2065 | 33 | 2 | 100 | false | false | false | 0 | Auto |
| The third best move or a lower candidate, by the plan, on about one turn in three (Niram) | 1990 | 33 | 3 | 400 | true | true | false | 0 | Auto |
| The third best move on every turn, within 100 centipawns of the best | 1746 | 33 | 3 | 100 | false | false | false | 0 | Auto |
| The third best move on every turn, within 400 centipawns, with the one-move check | 1351 | 33 | 3 | 400 | true | false | false | 0 | Auto |
| The second best move on every turn, however bad | 1176 | 33 | 2 | 200000 | false | false | false | 0 | Auto |

The option columns stand in the order of the Lucas Chess engine configuration list
and give the value to enter for each rule. The Niram row holds the defaults.
`LesserPercent`, `OpeningBook`, `Seed`, and `Plan` keep their defaults in every
row: no measured build played from a book. A row with
`UsePlans` false reads neither `LesserPercent` nor `Plan`. `Ponder` and the three
diagnostics options select no rule. For the 1351 row, for example, a GUI sends:

```text
setoption name LesserPercent value 33
setoption name LesserRank value 3
setoption name LesserMargin value 400
setoption name OneMoveCheck value true
setoption name UsePlans value false
setoption name OpeningBook value false
setoption name Seed value 0
setoption name Plan value Auto
```

Each estimate other than Niram's was measured in a separate build with its rule
fixed in the source. At a fixed depth of 8 the four `UsePlans` false settings
return the same moves as their builds in five test positions. No games have been
played with the settings themselves, so an estimate is a guide to a setting's
strength and not a measurement of it.

## Verification and limitations

The designer's check for this engine covers seven things, the first six at a fixed
depth of 8:

- Each plan has a position built for it, with the expected weight, top score, and
  top moves written down before the run.
- In thirteen positions the engine's list of moves that fail the one-move check
  equals a material count written independently in Python with python-chess.
- With one plan held in place and `LesserPercent` at 0 and then at 100, 220 choices
  follow the rules of [Choosing the move](#choosing-the-move), every lesser
  candidate passes the one-move check and scores within 400 centipawns of the best,
  and the fourth and fifth candidates have plan scores above 0.
- With `LesserRank` at 2 and `LesserPercent` at 100, 110 choices play the best plan
  score among the second best move and the candidates after it.
- With `UsePlans` false, the four fixed rules of the [Elo estimate](#elo-estimate)
  table each make 11 choices: the engine ranks no more moves than `LesserRank`,
  plays the last of them, and keeps every one within `LesserMargin` and, with
  `OneMoveCheck` true, clear of the one-move failures.
- Two runs with the same `Seed` in new processes report the same draws.
- In 0.2-second searches, `OpeningBook` true answers with a move of the book from
  the starting position and after 1. e4 e5 2. Nf3. `OpeningBook` false, and a
  position sent as FEN, search and report a choice.

These checks cover those positions at that depth. They do not exercise the clock,
and they do not measure playing strength. The move generator, search, and
evaluation are the Remus6 files, which the workshop's perft, mate, and fixed-depth
checks cover in Remus6; those checks do not run against this engine.

The plans are patterns, not understanding: a plan can be pursued after it stops
helping. The random draws mean no two games repeat, so a single game says little
about the engine's level. The one-move check sees one reply deep and counts
material only, so the engine can still walk into a mate in two or lose material to
any two-move tactic within the 400 centipawn margin. The repetition model and the
other search limits described in the Remus6 guide apply here too.

## Further reading

- [Line-by-line source reference](Niram_details.md): annotated source and exact file identity.

- [Remus6 guide](../Remus6/remus6.md): the search, evaluation, table, and pondering this engine shares.
- [Version guide](../../docs/remus_versions.md): feature progression and comparisons of Remus1 through Remus8.
- [Lucas Chess guide](../../docs/lucas_chess_guide.md): workshop setup and play.
- [UCI protocol introduction](../../docs/uci.md): engine and GUI communication.
- [FIDE titles and Elo ratings](../../docs/fide_titles_and_elo_ratings.md): what an Elo number means for a player.
