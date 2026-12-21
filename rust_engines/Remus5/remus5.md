# Remus5

[Overview](#overview) |
[Enhancements over the previous version](#enhancements-over-the-previous-version) |
[Source files and lines of code](#source-files-and-lines-of-code) |
[Python versus Rust code size](#python-remus4-versus-rust-remus5-code-size) |
[Running and configuring](#running-and-configuring) |
[Architecture and call diagrams](#architecture-and-call-diagrams) |
[Search and evaluation](#search-and-evaluation) |
[Memory and transposition table](#memory-and-transposition-table) |
[Opening book and tablebases](#opening-book-and-tablebases) |
[Time management and pondering](#time-management-and-pondering) |
[Diagnostics and performance](#diagnostics-and-performance) |
[Verification and limitations](#verification-and-limitations) |
[Further reading](#further-reading)

## Overview

Remus5 is the instructor's Remus4 written in Rust, with a larger table. It has the
same rules, the same evaluation, the same search, and the same opening book. It shows
the class that speed matters in a chess engine, not just the algorithms. No student pair
types it or edits it, and it lives only in
[`rust_engines/Remus5`](.) . It
includes a real program, `remus5.exe` , so a laptop needs no Rust installed. Only a
rebuild of the program needs Rust: `rust-toolchain.toml` names the stable compiler and
its parts, and rustup installs them the first time `cargo` runs in the folder.

## Enhancements over the previous version

There is no preceding Rust edition. Compared with its Python Remus4 counterpart, this
engine uses compiled native code, bitboards, stack move lists, incremental position
keys, a fixed 512 MiB bucket table, and persistent search diagnostics. It retains the
workshop rules, evaluation, and search design.

## Source files and lines of code

There is no Remus3-Rust. Previous-version Lines of code is not applicable; the Python counterpart
is [Remus4](../../Day%204%20-%20Remus4%20adds%20everything%20else/Remus4/Remus4.md) .

Lines of code counts nonblank runtime source lines, excluding standalone comments and Rust
documentation comments. Change is the net difference, not lines edited or typed. A zero
means that file is absent from that version. Supporting files and external checks are
excluded.

| File | Remus5 lines of code | Previous version lines of code | Change | Responsibility |
| --- | ---: | ---: | ---: | --- |
| `src/board.rs` | 204 | Not applicable | Not applicable | Piece constants, position representation, position keys, and UCI move text |
| `src/make_move.rs` | 75 | Not applicable | Not applicable | Copy-make moves, castling rights, en passant, and the halfmove counter where supported |
| `src/attacks.rs` | 140 | Not applicable | Not applicable | Attack detection and king-safety checks |
| `src/move_generation.rs` | 162 | Not applicable | Not applicable | Pseudo-legal moves, castling, promotions, and en passant |
| `src/evaluation.rs` | 311 | Not applicable | Not applicable | Material, piece-square tables, and the positional and endgame terms supported by this engine |
| `src/exchange.rs` | 95 | Not applicable | Not applicable | Static exchange evaluation |
| `src/opening_book.rs` | 48 | Not applicable | Not applicable | Opening-line loading and candidate book moves |
| `src/transposition_table.rs` | 130 | Not applicable | Not applicable | Search depths, scores, bounds, and best moves |
| `src/search.rs` | 387 | Not applicable | Not applicable | Move selection, search, ordering, and evaluation integration |
| `src/table_metrics.rs` | 34 | Not applicable | Not applicable | Transposition-table probes, hits, cutoffs, stores, and replacements |
| `src/diagnostics.rs` | 72 | Not applicable | Not applicable | Persistent search diagnostics and timing |
| `src/main.rs` | 199 | Not applicable | Not applicable | UCI commands, configuration, root selection, and engine orchestration |
| **Total** | **1,857** | Not applicable | Not applicable | |

### Supporting files

| File | Responsibility |
| --- | --- |
| `Cargo.toml`, `Cargo.lock` | Build settings and locked dependency versions |
| `rust-toolchain.toml`, `.cargo/config.toml` | Compiler selection and CPU target |
| `remus5.exe` | Executable selected by the GUI |
| `opening_book.txt` | Opening lines in UCI move notation |

## Python Remus4 versus Rust Remus5 code size

Remus5 has 1,857 Total Lines of Code (TLOC), compared with 654 for
[Python Remus4](../../Day%204%20-%20Remus4%20adds%20everything%20else/Remus4/Remus4.md).
It is nearly three times as long because it makes performance-related machinery
explicit, adds diagnostic features, and uses more verbose syntax. It preserves
Remus4's core search and evaluation design; the additional 1,203 lines do not
represent three times as much chess knowledge.

The module comparison shows where those lines go. These totals exclude supplied
verifiers and external checking tools.

| Responsibility | Remus4 Python TLOC | Remus5 Rust TLOC | Increase |
| --- | ---: | ---: | ---: |
| Board representation | 37 | 204 | 167 |
| Applying moves, attacks, move generation | 119 | 377 | 258 |
| Evaluation | 135 | 311 | 176 |
| Search | 212 | 387 | 175 |
| Transposition table | 22 | 130 | 108 |
| Exchange evaluation and opening book | 57 | 143 | 86 |
| UCI interface | 72 | 199 | 127 |
| Diagnostic logging and table metrics | 0 | 106 | 106 |
| **Total** | **654** | **1,857** | **1,203** |

### Python supplies machinery in very little code

Remus4 stores searched positions in a dictionary. Python handles allocation,
hashing, lookup, and resizing. Remus5 implements a specialized transposition
table with fixed-size buckets, entry replacement, memory allocation, and
allocation-failure handling. That accounts for much of the increase from 22 to
130 lines. A Python dictionary is backed by substantial runtime code, but that
implementation is not part of the student's engine source. Rust also uses a
standard library; the distinction here is the specialized storage Remus5 chooses
to implement itself.

### Rust maintains additional representations for speed

Remus4 principally stores a board list. Remus5 also maintains bitboards and an
incremental position key, packs moves into integers, and uses fixed-capacity
move buffers. A bitboard can answer where all the White knights are without
scanning every board square. An incremental key updates the position's
fingerprint from the pieces and rule fields that change during a move.

These choices need construction and maintenance code. Every capture, promotion,
and special move must keep the board, bitboards, and key synchronized. They
make frequent search operations cheaper, at the cost of more source code.

### The totals include different amounts of supplied data

Python's piece-square values live in the supplied `piece_square_tables.json`,
outside its 654-line count. Rust declares the corresponding values inside
`evaluation.rs`, so those source lines count toward 1,857. Students type neither
set of values. This difference makes the totals an imperfect measure of the
relative amount of engine logic.

### Remus5 includes additional supporting features

Persistent diagnostic logging and table metrics occupy 106 lines in their own
modules, plus integration elsewhere. Rust's UCI interface also supports designer
checks, including FEN positions, move-count checks, and direct evaluation. These
features help inspect and measure the engine but do not add evaluation terms or
new search strategies.

### The counting convention magnifies Rust's verbosity

The count excludes blank lines and standalone comments, but includes 330 Rust
lines containing only punctuation, such as closing braces, and 48 attribute
lines, such as compiler inlining annotations. Explicit types, struct definitions,
initialization, and error handling also occupy source lines. These are already
included in the module totals above, not additional lines to add to them.

Python minimizes the code needed to express this teaching engine. This Rust
implementation spends more code on controlling execution and storage. A more
literal Rust translation could be shorter than Remus5, but retaining its speed
would require measurement. The larger source does not establish that equivalent
chess reasoning inherently requires three times as much code.

## Running and configuring

Day 1 setup registers
[`remus5.exe`](remus5.exe) as an
external UCI engine. Select that existing entry for the Day 4 comparison; students
do not register or build it manually in class. Its identity is `Remus5` . Set the GUI opening book to
`<None>` , including in each tournament entry.

Launching the engine alone opens no chess board and normally waits silently for
UCI input. A GUI sends the commands and displays the returned moves; adding the
engine to its list confirms configuration, not chess correctness. In a game,
expect moves on the board and clocks changing sides. A successful exchange exercises
that position; it is not a comprehensive engine test.

### UCI options

| Option | Type | Default | Allowed values | Purpose |
| --- | --- | --- | --- | --- |
| `SearchDiagnostics` | check | false | true, false | Write persistent search and cache measurements |

### Requirements and build

The supplied executable runs on Windows 11 without Python or Rust installed. Maintaining
source requires the stable toolchain selected by `rust-toolchain.toml` . From the engine
folder, build with `cargo build --release --locked` ; the result is in `target/release/`
. Formatting and lint commands are described below. Changing
`opening_book.txt` requires a rebuild because its text is embedded at compile time. A
normal Cargo build does not itself perform profile-guided training.

Native chess uses the Rust standard library with no external chess implementation.

For maintainers, a successful build ends with Cargo's `Finished` message and
produces the executable under `target/release/`. It does not replace the executable
selected by Lucas Chess or run chess tests. `cargo fmt` rewrites source formatting;
`cargo fmt --check` reports formatting differences without editing. `cargo clippy`
reports compiler and lint diagnostics. Successful formatting or lint checks do not
exercise move generation, evaluation, or search. These are maintenance commands,
not student workshop steps.

### Supported commands

The engine accepts `position startpos moves ...` , `position fen ...` , timed `go` ,
`go depth N` , `go perft N` , and `eval` , in addition to the UCI handshake and options.
Fixed-depth and perft commands bypass book and tablebase selection. A FEN-only position
has no repetition history before that FEN. Wait for `bestmove` before starting another
search or sending `quit` .

Lucas Chess sends `position fen` for a game that starts from a set-up position. If
the engine panics, a panic hook prints `info string error ...` and `bestmove 0000`
before the process ends, so Lucas Chess is not left waiting for a move.

For maintainer analysis, `uci` returns identity/options and ends with `uciok`;
`isready` returns `readyok`. Neither command searches a position. `position` normally
has no reply. `go depth N` reports completed search iterations and ends with
`bestmove`; compare its move, score, and nodes with a reference if testing a change.
`go perft N` prints `perft <count>` and `eval` prints `eval <score>`; neither returns
`bestmove`, and neither automatically checks its number against an expected value.
For example, `go perft 1` after `position startpos` should report `perft 20`, checking
only the starting position's one-ply move count. `quit` ends the engine process.

## Architecture and call diagrams

### Module overview

These diagrams describe the Rust source of Remus5. A module arrow records
an explicit reference to another engine module, including imported functions,
types, and constants. It is a dependency view, not a complete function call graph.
Every runtime Rust module appears, including modules used only for data types.
Colors identify the same modules across Python and Rust: `main.rs` shares the blue
of `uci.py`, and both search modules use orange. Conceptual nodes use the color of
the module they represent; external files and programs use gray. Labels identify
the module even when colors are difficult to distinguish.

![Remus5 module references](../../utils/mermaid/Remus5/modules.svg)

### Search and control views

The search view summarizes selected calls and scheduling responsibilities. The
arrows can collapse intermediate helpers; they are conceptual flow, not execution
frequency or a complete compiler-derived call graph. Named functions are checked
against source definitions. The manifest records source hashes to detect drift.

![Remus5 search structure](../../utils/mermaid/Remus5/search.svg)

| View | Boxes | Arrows | Editable source |
| --- | ---: | ---: | --- |
| [Modules](../../utils/mermaid/Remus5/modules.svg) | 12 | 27 | [Mermaid](../../utils/mermaid/Remus5/modules.mmd) |
| [Search](../../utils/mermaid/Remus5/search.svg) | 10 | 11 | [Mermaid](../../utils/mermaid/Remus5/search.mmd) |

Open SVGs in a browser to zoom without losing text clarity. Matching `.mmd` files are editable Mermaid sources; render with Mermaid CLI 12.2.0 and the supplied ELK layout settings.

## Search and evaluation

### Native implementation

CPython executes Remus4 bytecode through its interpreter, and every number and list in
it is a separate object in memory. Rust compiles to machine instructions ahead of time,
and Remus5 uses three more tricks:

- **Bitboards.** A 64-bit number holds one yes-or-no per square, so a single instruction
  counts the squares a rook reaches.
- **No allocation in the search.** Copying a position is a copy of one small block of
  memory, and move lists live on the stack.
- **A running position key.** `make_move()` updates the key with a few exclusive-or
  steps instead of reading all 64 squares.

None of these changes which positions the search visits, so they change only the time.

## Memory and transposition table

At millions of positions per second, Remus4's table of 2 million entries fills within
seconds. Remus5 allocates a fixed 512 MiB for 33,554,432 entries, and a full bucket
of four entries replaces its oldest and shallowest entry instead of starting the whole
table over.

The table belongs to this single-threaded engine process and has a fixed 512 MiB
capacity, like Remus6. There is no `Hash` option or runtime resizing. Stale `Hash`
commands from saved GUI settings are ignored and leave the cache intact. Allocation
failure disables caching; native search remains available. Python Remus4 retains its
fixed two-million-entry dictionary and has no Hash option.

Buckets use low key bits for indexing. Replacement chooses the lowest depth minus eight
times search age, with ages wrapping after 64 searches. Individual bucket replacement
preserves the rest of the table; entries persist between moves.

## Opening book and tablebases

### Opening book

The supplied `opening_book.txt` contains 43 openings and 13 trap defenses in UCI move
notation, with 17 openings restricted to White. Every selected move is checked with the
native generator and king-safety test. Without a legal continuation, the engine uses
native move selection. Set Lucas Chess's external book to `<None>` , including in
tournament entries, so a GUI book cannot override the engine's book.

Rust embeds the text at build time. Editing the external file does not change a running
or already compiled engine; rebuild and restart to use revised lines. Timed moves use
the book automatically. Fixed-depth analysis bypasses it.

This engine has no tablebase support.

## Time management and pondering

### Move budgets

With a supplied clock, the initial plan is one thirtieth of the remaining time plus half
the increment. The hard budget is the smaller of three plans and one fifth of the
remaining time. Without clock information the default is two seconds. `movetime`
supplies both budgets explicitly. Iterative deepening can enlarge the plan when the
preferred move changes, within the hard budget. The soft stopping target at a completed
iteration is half the adjusted plan; an unfinished iteration can continue toward the
hard budget. Periodic clock checks and the time to finish work can cause small timing
overshoots.

This engine does not support pondering or a Ponder option.

## Diagnostics and performance

Each process writes its own files in `rust_engines/Remus5/logs/`,
relative to the repository root. When the executable is installed elsewhere, the
`logs` folder stays beside that executable, regardless of Lucas Chess's working folder.
The filename is `search_<pid>_<session>.txt`. This engine does not ponder and
does not create a ponder log.

`pid` is the Windows process ID; `session` is a Unix timestamp in nanoseconds
captured at the first enabled log write. A new launch gets a new session, so
concurrent games and reused process IDs keep separate records. One process can
play several games in the same session; use `ucinewgame`, position commands, and
search IDs to separate them.

Files are created only when the corresponding option is enabled. Disabling an option stops further writes without erasing its
file; re-enabling it resumes the same file. Logs are not automatically rotated or
deleted. Archive completed sessions when their processes have exited. Existing
`search_log.txt` files are retained but receive no new records.

`SearchDiagnostics` defaults to false. When enabled, it appends
`logs/search_<pid>_<session>.txt` beside the executable.
It records timing, nodes per second, and transposition-table counters. Diagnostic output
does not change native search selection. A timed move may use a provisional root choice
from an interrupted iteration, so the result need not match the last completed PV.

### Measured examples

Each search below started from the same position, 1. a3, for 5 seconds:

| Engine | Depth reached | Positions searched |
| --- | ---: | ---: |
| Remus4 | 7 | 44,625 |
| Remus5 | 14 | 21,885,237 |

Searched to the same depth, the two engines report the same score, visit the same number
of positions, and pick the same move, until the larger table starts to matter on long
searches. Kiwipete, a busy test position, to depth 7: both visit 292,713 positions,
Remus4 in 18.25 seconds and Remus5 in 0.12 seconds. In the first table each engine
stops at the last depth it finished, so those two counts are not a pure speed ratio.

These times come from one computer, and another laptop gives other times.

### Cache-size example

On four test positions, 20 seconds of thinking reached one ply deeper than the same
engine with Remus4's table. Kiwipete to depth 13 took 13.9 seconds, against 32.9.

See [Search logs and table experiments](../../docs/search_logging.md) for field definitions.
Compare aggregate nodes divided by aggregate native seconds, not the arithmetic mean of
per-move rates. NPS, hit percentage, and fill percentage alone do not establish stronger
play; compare completed depth, time to depth, useful cutoffs, replacement pressure, and
controlled playing results.

## Verification and limitations

Perft checks compare legal move sequence counts with published values for specific
positions and depths. Fixed-depth search and tactical checks exercise their supplied
positions; a UCI exchange checks only the commands and responses it includes. None
runs automatically when the engine starts. Matching these reference cases provides
evidence about those cases, not every position or code branch. Perft does not measure
playing strength; node counts and search depth alone do not establish an Elo gain.

The larger table can change collisions and search order relative to the Python
counterpart; identical fixed-depth results are expected only when these differences do
not affect the search.

## Further reading

- [Line-by-line source reference](Remus5_details.md): annotated source and exact file identity.

- [Version guide](../../docs/remus_versions.md): feature progression and comparisons.
- [Lucas Chess guide](../../docs/lucas_chess_guide.md): workshop setup and play.
- [UCI protocol introduction](../../docs/uci.md): engine and GUI communication.
