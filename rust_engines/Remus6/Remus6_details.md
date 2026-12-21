# Remus6: instructor guide and source reference

## Instructor overview and learning goals

Teach Remus6 as three separate changes to [Remus5](../Remus5/Remus5_details.md):
more complete tactical boundary handling, less work per searched position, and
a responsive boundary between search and the outside world. These are different
reasons for adding code. A faster loop should preserve its intended result; a
new evaluation term deliberately changes the score; a tablebase query supplies
external advice that must be validated.

The position struct, packed move, bitboards, incremental key, and copy-make
contract remain the foundation. Students do not type this supplied Rust engine.
Use the progression below after explaining Remus5, rather than inserting these
topics into the Python workshop periods. The [engine overview](remus6.md) contains
the operational settings and measurements.

## Recommended teaching sequence

| Step | Introduce in this order | Why this order works | Ask the student to explain |
| --- | --- | --- | --- |
| 1. Revisit tactical stopping | Contrast an ordinary quiet leaf, checkmate, stalemate, and a leaf where the king is checked. Trace en passant as a real capture. | Terminal and legality semantics must precede shortcuts that omit work. | Why is standing pat invalid as a way to escape check? |
| 2. Improve ordering and evaluation | Explain quiet-move history, backward pawns, central holes, knight outposts, and king cover. | These are deliberate chess-model changes, distinct from faster implementation. | How does search history differ from the list used for repetition? |
| 3. Avoid repeated work | Introduce pawn caching, conditional evaluation, early move selection, ray lookups, legal-move existence, and prefetch. Then show the single position copy, checkmate found by the evasion loop, and the exchange shortcut. | Students can identify the result that each optimization must preserve. | Which terms can be reused when only a king moves? Why can knight-takes-rook skip the single-square exchange calculation, yet still be a bad chess move? |
| 4. Explain bounded storage | Compare multiply-shift indexing and Windows-backed table allocation with Remus5's table. | Fixed capacity and allocation ownership are concrete before concurrency appears. | Does zero-filled allocation mean the whole table has been physically touched? |
| 5. Keep input responsive | Follow the input channel, command queue, `SearchControl`, deadlines, and cancellation. | Input can arrive while a recursive search is active without letting two threads mutate chess state. | Which thread may change the current position? |
| 6. Add root services | Explain tablebase eligibility and fallback, then normal, infinite, and ponder modes. | External advice and time control are understandable once the native search is independent. | What happens when the network fails or a predicted reply is wrong? |

Do not teach all the speed techniques as one unexplained block. For each, first
show the repeated operation, then the condition permitting less work, and finally
the check that its result remains acceptable.

Before introducing [Remus7](../Remus7/Remus7_details.md), separate the input thread
from the single chess-search worker. Have the student label the board, path
history, heuristics, cache, and controller by owner. Only then choose which
objects independent search workers may share. Extra input or network threads
alone do not constitute parallel chess search.

## Data structures and invariants

| Structure | Representation and ownership | Rationale and invariant |
| --- | --- | --- |
| `Position` and `Move` | Remus5's value struct (152 bytes in the current Windows build) and packed `u16`; row 0 is rank 8 and column 0 is file a. | The square array, kind/side masks, and incremental key must remain synchronized. A move loop copies the parent once and plays the move on that copy with `play_move()`; the parent is never changed. |
| `Search` | Owns history, killers, quiet history, table, counters, and `SearchControl`. | There is one native search worker; input and network helper threads do not search chess trees. |
| Quiet history | `[[[i32; 64]; 64]; 2]`, indexed by side, start, and target. | A bounded ordering hint for quiet cutoffs, separate from repetition history and from evaluation. Scores remain below killer priorities. |
| Pawn cache | Thread-local `RefCell<Vec<PawnEntry>>`, with 8,192 entries. | Each entry stores exact White/Black pawn masks, structure score, passed masks, attacks, and file counts. A matching hash index alone is insufficient. |
| Dynamic evaluation inputs | Current kings, rooks, other pieces, phase, and side to move. | King cover, rook files, pawn races, and other position-dependent terms must use current state rather than a pawn-only cached final score. |
| `SearchControl` | Input receiver, pending `VecDeque<String>`, mode enum, timestamps, and ponder-credit fields. | One controller consumes commands and owns timing decisions. The queue preserves commands that must be handled after cancellation. |
| `Tablebase` | Response cache keyed by complete API FEN, at most one pending receiver, and a cooldown timestamp. | A late response belongs to its original FEN, not whichever root is current when it arrives. |
| Table | Four 16-byte entries per aligned 64-byte bucket, fixed at 512 MiB. | Multiply-shift indexing uses the 64-bit key range. A failed allocation disables caching; no smaller table is silently selected. |

The pawn cache is an example of choosing the correct dependency boundary. Moving
a knight often leaves pawn structure unchanged. Moving a king can also leave
that cached structure unchanged, but the king's exposure and a passed pawn's
race against it must be recalculated.

## State ownership, classes, and Rust scope

The hot move loops use `let mut child = *position` followed by
`play_move(&mut child, mv)`. Rust permits mutation of the exclusively borrowed
child; the caller's contract is that it copied the parent first. The type
`&mut Position` alone cannot distinguish a speculative child from the live game.
`make_move()` remains a convenience wrapper that copies, calls `play_move()`,
and returns the child. Both interfaces preserve copy-make when used as intended;
this is not a change to make-and-unmake search.

The `Search` struct still owns mutable chess-search state. `SearchControl::new()`
starts an input thread that sends command strings over a channel; it does not
borrow the live board and alter it. The search thread polls the receiver during
search. This keeps a single owner of the position while allowing `stop` and
`isready` to be noticed without finishing a whole search first.

`Mode` makes normal search, pondering, and infinite analysis explicit enum
variants. `Option` represents absent cache results or pending requests.
`Result` carries timeout/cancellation through recursive calls. State restoration
must happen before propagating an error wherever a caller intends to keep using
that state; the operator `?` does not automatically pop a history vector.

The pawn cache uses interior mutability: `RefCell` permits a temporary mutable
borrow through the thread-local container and checks borrow discipline at
runtime. It is not a lock for sharing between threads. In this version the
search uses its own cache; the same declaration gives each search thread an
independent cache in later parallel engines.

The table's raw pointer and `Drop` implementation form a small explicit resource
boundary around Windows allocation and release. `unsafe` does not disable chess
checks elsewhere. Its obligations include valid alignment, initialized entry
representation, bounded indexing, and releasing the allocation only after use.

## Control flow and function call tree

![Remus6 module dependencies](../../utils/mermaid/Remus6/modules.svg)

See the [search and control diagrams](remus6.md#architecture-and-call-diagrams)
for the same responsibilities drawn as separate views.

```text
main() -> run()
  SearchControl::new() -> input thread -> channel of command strings
  position command -> Position construction and game-history replay
  go command -> SearchControl::begin()
    eligible normal timed root -> Tablebase::lookup()
      eligible(), position_fen(), response cache or bounded fetch
      response_move() -> native legal-move validation
    if no tablebase move -> legal_book_move() when eligible
    if no selected move -> Search::think()
      alpha_beta()
        count_node(), check and non-root draw handling
        maximum-ply or depth boundary -> quiescence()
          outside check: has_legal_move() detects stalemate
          draw or maximum-ply return: check for mate first if checked
          otherwise: legal evasions when checked; selected captures otherwise
          copy child, play_move(), king-safety filter
          outside check, non-promotions: delta test
            exchange_score() only if attacker value exceeds victim value
          recursive quiescence(); checked node with no legal evasion -> mate
        otherwise: table probe, conditional evaluation, optional null search
        place_next() -> copy child, play_move(), king-safety filter, recursion
        Table::store()
      count_node() -> SearchControl::poll()
  legal_choice(); wait if needed; emit bestmove and optional predicted reply
```

For eligible roots, tablebase advice is attempted before the book, then native
search is the fallback. Fixed-depth checks bypass both root shortcuts. Network
requests never occur inside recursive search and are not used while pondering.
The lookup waits at most one second and one quarter of the move budget; elapsed
lookup time reduces the remaining native-search allowance.

Pondering is computation on the opponent's time, requested by the GUI with
`go ponder`, not merely an enabled checkbox. For a replayed predicted reply,
this implementation prepares the position before that reply, covering other
replies too. On a hit it ends that search and searches the reached position on
its own clock using the prepared table. Depth credit is reduced by one and must
be recovered. A book answer waits for hit or stop without doing native ponder work.
See [time management](remus6.md#time-management-and-pondering) for the timing rules.

## Design rationale and tradeoffs

| Choice | What it saves or makes clear | Cost or boundary to explain |
| --- | --- | --- |
| Check-aware quiescence and legal-move existence | Prevents standing pat or pruning from replacing a required check response or hiding a terminal result. | Terminal checks add work; the fast existence path must satisfy its non-check and pawn-line conditions. |
| Checkmate from the evasion loop | A checked quiescence position generates and makes its moves once. The loop that searches the evasions also records whether one was legal. | The draw return and the 128-ply return come before the loop, so each asks `has_legal_move()` first to keep checkmate ahead of a draw or static score. |
| Explicit child storage in move loops | The caller copies into its child slot and `play_move()` mutates that child. This avoids the return-value transfer observed with `make_move()` in the measured build. | The source does not guarantee a fixed machine-level copy count across compilers. `make_move()` remains available elsewhere; passing a parent directly to `play_move()` would break the ownership contract. |
| Exchange evaluation only when the capturing piece is worth more | Outside check, after legality and delta tests, a non-promotion capture with attacker value no greater than victim value skips SEE. Even an immediate recapture cannot make that isolated exchange negative. | This is a statement about the single-square exchange model, not every tactic or the whole position. King value is 0 in `PIECE_VALUES`; prior king-safety filtering makes legal king captures safe to skip. |
| Explicit en passant victim detection | Gives capture ordering and material accounting the actual captured pawn. | An empty destination cannot be used as the sole capture test. |
| Lazy ordering of the first three entries | Avoids sorting the remaining candidates when an early cutoff ends the node. | If search continues, the remainder is sorted. The intended order matches the complete entry sort. |
| Evaluate only where a pruning test needs it | Skips unused static evaluations in internal nodes. | Quiescence and applicable null/futility tests still need their values. This does not remove evaluation from search. |
| Pawn-only cache | Reuses structure work across positions with the same pawns. | The cache consumes about 1 MiB per thread and must not retain king-dependent scores as pawn-only facts. |
| Branch-free ray arithmetic, masks, and prefetch | Uses machine operations to reduce branches and overlap potential table access latency. | Performance depends on hardware and access patterns. Prefetch does not guarantee a hit or change a result. |
| Channel-based input | Separates blocking input from the search's recursive work. | Commands are noticed at polling points, not at every CPU instruction. A separate input thread is not parallel chess search. |
| Root-only tablebase adapter | Keeps HTTP/JSON and failure handling outside the native chess recursion. | Eligibility, response category, legal moves, repetition, and remaining time still need native checks. |

The board and native search remain usable without the optional service. The
`reqwest`, `serde_json`, and `httpdate` dependencies serve the network boundary;
they are not hidden move generators. HTTP 429 creates a cooldown of at least
60 seconds, honoring a longer Retry-After value. Failed or uncertain advice
falls back to native selection.

## Worked example to teach at the board

Consider a checked king at the nominal depth boundary. Ask whether a favorable
material score permits "do nothing." It does not. In check, `quiescence()`
generates evasion candidates, filters king safety, and searches legal ones until
a cutoff or interruption, returning mate if none is legal. Before an early draw
or 128-ply return, it still checks for mate explicitly. Out of check, it first
asks `has_legal_move()` and scores stalemate as zero. Its ordinary
standing-pat and capture-pruning shortcuts apply only outside check.

On the ordinary checked path that reaches the move loop, one evasion-generation
pass is enough: the loop sets `has_evasion` when a move leaves the king safe.
The early-return paths above need their separate legal-move query. Follow one move through that loop to show the single copy:
`let mut child = *position;` copies the parent, and `play_move(&mut child, mv)`
plays the move on the copy.

Next leave both pawn masks fixed and move a rook from a closed file to an open
file. The pawn cache can return the same counts and structure score; the rook's
file bonus must use its new square. Move a king and ask which additional terms
must change. This is the same dependency reasoning students use when deciding
whether a function can safely reuse a prior result.

For the exchange shortcut, use knight-takes-rook: the victim is worth 500 and
the attacker 300. If the knight is immediately recaptured, the isolated material
balance is still +200, so a negative SEE result need not be computed. Contrast
queen-takes-pawn: 100 gained and 900 exposed can produce -800, so the exchange
calculation is relevant. Neither example rules out mate threats or losses
elsewhere on the board.

Finally give a normal root a two-second maximum budget. The tablebase wait cap
is `min(1 second, 2 seconds / 4) = 0.5 seconds`. If no valid answer arrives, native
search receives the reduced remaining allowance. A late response is cached under
its own FEN. It is never applied blindly to the next position.

## Verification, misconceptions, and limits

Compare legal move counts first, then boundary cases: checked leaves, mate before
draw scoring, stalemate, en passant, and timeout behavior. For speed-only changes,
compare deterministic fixed-depth results using one worker, matched cache state,
and external root services disabled. Expected moves, scores, and node counts
should match the chosen baseline; timing fields are measurements, not equality
targets. The [recorded 37-search comparison](../../docs/remus_versions.md#checking-that-the-search-is-the-same)
covers T8 through T10 with one worker, not all possible positions or parallel
schedules. New evaluation terms need their own expected scores; they are not
expected to preserve Remus5's scores. The
[verification guide](remus6.md#verification-and-limitations) separates native checks from optional network checks.

A successful fallback is evidence of offline operation, not evidence that the
remote tablebase was queried successfully. A legal returned move alone does not
identify whether it came from the book, service, or native search; use the source
reporting and diagnostics when investigating that distinction.

The repetition model remains a search shortcut rather than complete tournament
adjudication, and the table key does not encode all history context. Quiescence
still selects its tactical candidates rather than exploring every legal
continuation outside check. Pondering, extra evaluation, and caching can change
work and timing; none guarantees a fixed Elo gain on every machine.

The exact source listing preserves comments verbatim. References there to
`evaluation.py` in Remus5 use the retired Python version label; the active
Remus5 is Rust. The version progression above describes the current engines,
including the evaluation terms shared by Remus6 through Remus8.

## Line-by-line source reference

### attacks.rs

Bitboard rays, piece attacks, and king-safety queries.

[Open source](src/attacks.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Find out what each piece reaches and whether a square is attacked.</code> | Source explanation: Find out what each piece reaches and whether a square is attacked. |
| 2 | <code>//!</code> | Source explanation: |
| 3 | <code>//! The tables hold, for each square, a bitboard of what a knight, king, or pawn on that</code> | Source explanation: The tables hold, for each square, a bitboard of what a knight, king, or pawn on that |
| 4 | <code>//! square reaches, and the squares along each of the eight rays. The compiler fills them</code> | Source explanation: square reaches, and the squares along each of the eight rays. The compiler fills them |
| 5 | <code>//! in while it builds the program, so they cost nothing when the program runs.</code> | Source explanation: in while it builds the program, so they cost nothing when the program runs. |
| 6 | <code></code> | Blank line separating related declarations or steps. |
| 7 | <code>use crate::board::{BISHOP, KING, KNIGHT, PAWN, Position, QUEEN, ROOK};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>const KNIGHT&#95;JUMPS: &#91;(i32, i32); 8&#93; = &#91;</code> | Define KNIGHT&#95;JUMPS, including its explicit type and initial value. |
| 10 | <code>    (-2, -1),</code> | Continue the enclosing declaration or initialization expression. |
| 11 | <code>    (-2, 1),</code> | Continue the enclosing declaration or initialization expression. |
| 12 | <code>    (-1, -2),</code> | Continue the enclosing declaration or initialization expression. |
| 13 | <code>    (-1, 2),</code> | Continue the enclosing declaration or initialization expression. |
| 14 | <code>    (1, -2),</code> | Continue the enclosing declaration or initialization expression. |
| 15 | <code>    (1, 2),</code> | Continue the enclosing declaration or initialization expression. |
| 16 | <code>    (2, -1),</code> | Continue the enclosing declaration or initialization expression. |
| 17 | <code>    (2, 1),</code> | Continue the enclosing declaration or initialization expression. |
| 18 | <code>&#93;;</code> | Close the preceding block, expression, call, or collection. |
| 19 | <code></code> | Blank line separating related declarations or steps. |
| 20 | <code>// The rays: the first four raise the square number and the last four lower it.</code> | Source explanation: The rays: the first four raise the square number and the last four lower it. |
| 21 | <code>// Rooks use rays 0, 1, 4, and 5, and bishops use rays 2, 3, 6, and 7.</code> | Source explanation: Rooks use rays 0, 1, 4, and 5, and bishops use rays 2, 3, 6, and 7. |
| 22 | <code>const DIRECTIONS: &#91;(i32, i32); 8&#93; = &#91;</code> | Define DIRECTIONS, including its explicit type and initial value. |
| 23 | <code>    (1, 0),</code> | Continue the enclosing declaration or initialization expression. |
| 24 | <code>    (0, 1),</code> | Continue the enclosing declaration or initialization expression. |
| 25 | <code>    (1, -1),</code> | Continue the enclosing declaration or initialization expression. |
| 26 | <code>    (1, 1),</code> | Continue the enclosing declaration or initialization expression. |
| 27 | <code>    (-1, 0),</code> | Continue the enclosing declaration or initialization expression. |
| 28 | <code>    (0, -1),</code> | Continue the enclosing declaration or initialization expression. |
| 29 | <code>    (-1, -1),</code> | Continue the enclosing declaration or initialization expression. |
| 30 | <code>    (-1, 1),</code> | Continue the enclosing declaration or initialization expression. |
| 31 | <code>&#93;;</code> | Close the preceding block, expression, call, or collection. |
| 32 | <code></code> | Blank line separating related declarations or steps. |
| 33 | <code>const fn bit&#95;if&#95;on&#95;board(row: i32, col: i32) -&gt; u64 {</code> | Declare bit&#95;if&#95;on&#95;board(); its parameters and return type define the interface. |
| 34 | <code>    if row &gt;= 0 &amp;&amp; row &lt; 8 &amp;&amp; col &gt;= 0 &amp;&amp; col &lt; 8 {</code> | Test the condition and execute this branch only when it matches. |
| 35 | <code>        1&#95;u64 &lt;&lt; (row &#42; 8 + col)</code> | Evaluate or continue this expression in bit&#95;if&#95;on&#95;board(); a final expression without a semicolon supplies its block&#x27;s value. |
| 36 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 37 | <code>        0</code> | Evaluate or continue this expression in bit&#95;if&#95;on&#95;board(); a final expression without a semicolon supplies its block&#x27;s value. |
| 38 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 39 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 40 | <code></code> | Blank line separating related declarations or steps. |
| 41 | <code>const fn build&#95;steps(steps: &amp;&#91;(i32, i32); 8&#93;) -&gt; &#91;u64; 64&#93; {</code> | Declare build&#95;steps(); its parameters and return type define the interface. |
| 42 | <code>    let mut table = &#91;0; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 43 | <code>    let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 44 | <code>    while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 45 | <code>        let row = (square / 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 46 | <code>        let col = (square % 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 47 | <code>        let mut i = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 48 | <code>        while i &lt; 8 {</code> | Repeat this block while its condition remains true. |
| 49 | <code>            table&#91;square&#93; &#124;= bit&#95;if&#95;on&#95;board(row + steps&#91;i&#93;.0, col + steps&#91;i&#93;.1);</code> | Update the named state using the expression and assignment operator shown. |
| 50 | <code>            i += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 51 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>        square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 53 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 54 | <code>    table</code> | Evaluate or continue this expression in build&#95;steps(); a final expression without a semicolon supplies its block&#x27;s value. |
| 55 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 56 | <code></code> | Blank line separating related declarations or steps. |
| 57 | <code>const fn build&#95;rays() -&gt; &#91;&#91;u64; 64&#93;; 8&#93; {</code> | Declare build&#95;rays(); its parameters and return type define the interface. |
| 58 | <code>    let mut table = &#91;&#91;0; 64&#93;; 8&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 59 | <code>    let mut direction = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 60 | <code>    while direction &lt; 8 {</code> | Repeat this block while its condition remains true. |
| 61 | <code>        let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 62 | <code>        while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 63 | <code>            let mut row = (square / 8) as i32 + DIRECTIONS&#91;direction&#93;.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 64 | <code>            let mut col = (square % 8) as i32 + DIRECTIONS&#91;direction&#93;.1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 65 | <code>            while bit&#95;if&#95;on&#95;board(row, col) != 0 {</code> | Repeat this block while its condition remains true. |
| 66 | <code>                table&#91;direction&#93;&#91;square&#93; &#124;= bit&#95;if&#95;on&#95;board(row, col);</code> | Update the named state using the expression and assignment operator shown. |
| 67 | <code>                row += DIRECTIONS&#91;direction&#93;.0;</code> | Update the named state using the expression and assignment operator shown. |
| 68 | <code>                col += DIRECTIONS&#91;direction&#93;.1;</code> | Update the named state using the expression and assignment operator shown. |
| 69 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 70 | <code>            square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 71 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 72 | <code>        direction += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 73 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code>    table</code> | Evaluate or continue this expression in build&#95;rays(); a final expression without a semicolon supplies its block&#x27;s value. |
| 75 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 76 | <code></code> | Blank line separating related declarations or steps. |
| 77 | <code>const fn build&#95;pawn&#95;attacks() -&gt; &#91;&#91;u64; 64&#93;; 2&#93; {</code> | Declare build&#95;pawn&#95;attacks(); its parameters and return type define the interface. |
| 78 | <code>    let mut table = &#91;&#91;0; 64&#93;; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 79 | <code>    let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 80 | <code>    while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 81 | <code>        let row = (square / 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 82 | <code>        let col = (square % 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 83 | <code>        // Row 0 is rank 8, so a White pawn attacks toward row 0</code> | Source explanation: Row 0 is rank 8, so a White pawn attacks toward row 0 |
| 84 | <code>        table&#91;0&#93;&#91;square&#93; = bit&#95;if&#95;on&#95;board(row - 1, col - 1) &#124; bit&#95;if&#95;on&#95;board(row - 1, col + 1);</code> | Update the named state using the expression and assignment operator shown. |
| 85 | <code>        table&#91;1&#93;&#91;square&#93; = bit&#95;if&#95;on&#95;board(row + 1, col - 1) &#124; bit&#95;if&#95;on&#95;board(row + 1, col + 1);</code> | Update the named state using the expression and assignment operator shown. |
| 86 | <code>        square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 87 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 88 | <code>    table</code> | Evaluate or continue this expression in build&#95;pawn&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 89 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 90 | <code></code> | Blank line separating related declarations or steps. |
| 91 | <code>pub static KNIGHT&#95;ATTACKS: &#91;u64; 64&#93; = build&#95;steps(&amp;KNIGHT&#95;JUMPS);</code> | Define KNIGHT&#95;ATTACKS, including its explicit type and initial value. |
| 92 | <code>pub static KING&#95;ATTACKS: &#91;u64; 64&#93; = build&#95;steps(&amp;DIRECTIONS);</code> | Define KING&#95;ATTACKS, including its explicit type and initial value. |
| 93 | <code>pub static PAWN&#95;ATTACKS: &#91;&#91;u64; 64&#93;; 2&#93; = build&#95;pawn&#95;attacks();</code> | Define PAWN&#95;ATTACKS, including its explicit type and initial value. |
| 94 | <code>static RAYS: &#91;&#91;u64; 64&#93;; 8&#93; = build&#95;rays();</code> | Define RAYS, including its explicit type and initial value. |
| 95 | <code></code> | Blank line separating related declarations or steps. |
| 96 | <code>const fn build&#95;queen&#95;lines() -&gt; &#91;u64; 64&#93; {</code> | Declare build&#95;queen&#95;lines(); its parameters and return type define the interface. |
| 97 | <code>    let rays = build&#95;rays();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 98 | <code>    let mut table = &#91;0; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 99 | <code>    let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 100 | <code>    while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 101 | <code>        let mut direction = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 102 | <code>        while direction &lt; 8 {</code> | Repeat this block while its condition remains true. |
| 103 | <code>            table&#91;square&#93; &#124;= rays&#91;direction&#93;&#91;square&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 104 | <code>            direction += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 105 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 106 | <code>        square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 107 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 108 | <code>    table</code> | Evaluate or continue this expression in build&#95;queen&#95;lines(); a final expression without a semicolon supplies its block&#x27;s value. |
| 109 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 110 | <code></code> | Blank line separating related declarations or steps. |
| 111 | <code>/// For each square, the squares on its rank, file, and two diagonals. A piece that</code> | Source explanation: For each square, the squares on its rank, file, and two diagonals. A piece that |
| 112 | <code>/// stands off the lines of its own king cannot uncover that king by moving.</code> | Source explanation: stands off the lines of its own king cannot uncover that king by moving. |
| 113 | <code>pub static QUEEN&#95;LINES: &#91;u64; 64&#93; = build&#95;queen&#95;lines();</code> | Define QUEEN&#95;LINES, including its explicit type and initial value. |
| 114 | <code></code> | Blank line separating related declarations or steps. |
| 115 | <code>/// The squares along a ray that raises the square number, up to the first piece.</code> | Source explanation: The squares along a ray that raises the square number, up to the first piece. |
| 116 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 117 | <code>fn rising&#95;ray(direction: usize, square: usize, occupied: u64) -&gt; u64 {</code> | Declare rising&#95;ray(); its parameters and return type define the interface. |
| 118 | <code>    let ray = RAYS&#91;direction&#93;&#91;square&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 119 | <code>    // The top bit stands in for a piece on h1, square 63. No rising ray goes past h1,</code> | Source explanation: The top bit stands in for a piece on h1, square 63. No rising ray goes past h1, |
| 120 | <code>    // so its table entry is empty and an open ray keeps all of its squares. The</code> | Source explanation: so its table entry is empty and an open ray keeps all of its squares. The |
| 121 | <code>    // lookup then needs no test for &quot;no piece on the ray&quot;, a test the processor</code> | Source explanation: lookup then needs no test for &quot;no piece on the ray&quot;, a test the processor |
| 122 | <code>    // predicts badly.</code> | Source explanation: predicts badly. |
| 123 | <code>    let first = ((ray &amp; occupied) &#124; (1 &lt;&lt; 63)).trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 124 | <code>    ray ^ RAYS&#91;direction&#93;&#91;first&#93;</code> | Evaluate or continue this expression in rising&#95;ray(); a final expression without a semicolon supplies its block&#x27;s value. |
| 125 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 126 | <code></code> | Blank line separating related declarations or steps. |
| 127 | <code>/// The squares along a ray that lowers the square number, up to the first piece.</code> | Source explanation: The squares along a ray that lowers the square number, up to the first piece. |
| 128 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 129 | <code>fn falling&#95;ray(direction: usize, square: usize, occupied: u64) -&gt; u64 {</code> | Declare falling&#95;ray(); its parameters and return type define the interface. |
| 130 | <code>    let ray = RAYS&#91;direction&#93;&#91;square&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 131 | <code>    // The low bit stands in for a piece on a8, square 0: no falling ray goes past a8</code> | Source explanation: The low bit stands in for a piece on a8, square 0: no falling ray goes past a8 |
| 132 | <code>    let last = 63 - ((ray &amp; occupied) &#124; 1).leading&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>    ray ^ RAYS&#91;direction&#93;&#91;last&#93;</code> | Evaluate or continue this expression in falling&#95;ray(); a final expression without a semicolon supplies its block&#x27;s value. |
| 134 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 135 | <code></code> | Blank line separating related declarations or steps. |
| 136 | <code>/// The squares a rook on the square reaches, including the first piece on each line.</code> | Source explanation: The squares a rook on the square reaches, including the first piece on each line. |
| 137 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 138 | <code>pub fn rook&#95;attacks(square: usize, occupied: u64) -&gt; u64 {</code> | Declare rook&#95;attacks(); its parameters and return type define the interface. |
| 139 | <code>    rising&#95;ray(0, square, occupied)</code> | Evaluate or continue this expression in rook&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 140 | <code>        &#124; rising&#95;ray(1, square, occupied)</code> | Evaluate or continue this expression in rook&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 141 | <code>        &#124; falling&#95;ray(4, square, occupied)</code> | Evaluate or continue this expression in rook&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 142 | <code>        &#124; falling&#95;ray(5, square, occupied)</code> | Evaluate or continue this expression in rook&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 143 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 144 | <code></code> | Blank line separating related declarations or steps. |
| 145 | <code>/// The squares a bishop on the square reaches, including the first piece on each line.</code> | Source explanation: The squares a bishop on the square reaches, including the first piece on each line. |
| 146 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 147 | <code>pub fn bishop&#95;attacks(square: usize, occupied: u64) -&gt; u64 {</code> | Declare bishop&#95;attacks(); its parameters and return type define the interface. |
| 148 | <code>    rising&#95;ray(2, square, occupied)</code> | Evaluate or continue this expression in bishop&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 149 | <code>        &#124; rising&#95;ray(3, square, occupied)</code> | Evaluate or continue this expression in bishop&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>        &#124; falling&#95;ray(6, square, occupied)</code> | Evaluate or continue this expression in bishop&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>        &#124; falling&#95;ray(7, square, occupied)</code> | Evaluate or continue this expression in bishop&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 153 | <code></code> | Blank line separating related declarations or steps. |
| 154 | <code>/// Return true if a piece of the given color attacks the square.</code> | Source explanation: Return true if a piece of the given color attacks the square. |
| 155 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 156 | <code>pub fn is&#95;attacked(position: &amp;Position, square: usize, by&#95;white: bool) -&gt; bool {</code> | Declare is&#95;attacked(); its parameters and return type define the interface. |
| 157 | <code>    let side = usize::from(!by&#95;white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 158 | <code>    let attackers = position.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 159 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 160 | <code>    // Look out from the square: a pawn of the other color on the square would attack</code> | Source explanation: Look out from the square: a pawn of the other color on the square would attack |
| 161 | <code>    // exactly the squares where a pawn of this color attacks it</code> | Source explanation: exactly the squares where a pawn of this color attacks it |
| 162 | <code>    if PAWN&#95;ATTACKS&#91;1 - side&#93;&#91;square&#93; &amp; attackers &amp; kinds&#91;PAWN as usize&#93; != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 163 | <code>        return true;</code> | Leave the current function with the displayed result. |
| 164 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 165 | <code>    if KNIGHT&#95;ATTACKS&#91;square&#93; &amp; attackers &amp; kinds&#91;KNIGHT as usize&#93; != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 166 | <code>        return true;</code> | Leave the current function with the displayed result. |
| 167 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 168 | <code>    if KING&#95;ATTACKS&#91;square&#93; &amp; attackers &amp; kinds&#91;KING as usize&#93; != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 169 | <code>        return true;</code> | Leave the current function with the displayed result. |
| 170 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 171 | <code>    let queens = kinds&#91;QUEEN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 172 | <code>    let occupied = position.occupied();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 173 | <code>    let straight = attackers &amp; (kinds&#91;ROOK as usize&#93; &#124; queens);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 174 | <code>    if straight != 0 &amp;&amp; rook&#95;attacks(square, occupied) &amp; straight != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 175 | <code>        return true;</code> | Leave the current function with the displayed result. |
| 176 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 177 | <code>    let diagonal = attackers &amp; (kinds&#91;BISHOP as usize&#93; &#124; queens);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 178 | <code>    diagonal != 0 &amp;&amp; bishop&#95;attacks(square, occupied) &amp; diagonal != 0</code> | Evaluate or continue this expression in is&#95;attacked(); a final expression without a semicolon supplies its block&#x27;s value. |
| 179 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 180 | <code></code> | Blank line separating related declarations or steps. |
| 181 | <code>/// Return true if the king of the given color is attacked.</code> | Source explanation: Return true if the king of the given color is attacked. |
| 182 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 183 | <code>pub fn in&#95;check(position: &amp;Position, white: bool) -&gt; bool {</code> | Declare in&#95;check(); its parameters and return type define the interface. |
| 184 | <code>    let kings = position.by&#95;side&#91;usize::from(!white)&#93; &amp; position.by&#95;kind&#91;KING as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 185 | <code>    is&#95;attacked(position, kings.trailing&#95;zeros() as usize, !white)</code> | Evaluate or continue this expression in in&#95;check(); a final expression without a semicolon supplies its block&#x27;s value. |
| 186 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### board.rs

Position and move representation, square coordinates, and position keys.

[Open source](src/board.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! The position, the starting position, and the names of squares and moves.</code> | Source explanation: The position, the starting position, and the names of squares and moves. |
| 2 | <code>//!</code> | Source explanation: |
| 3 | <code>//! Square numbers match Remus5: row 0 is rank 8 and column 0 is file a, so a8 is 0,</code> | Source explanation: Square numbers match Remus5: row 0 is rank 8 and column 0 is file a, so a8 is 0, |
| 4 | <code>//! h8 is 7, a1 is 56, and h1 is 63. A piece is its kind, from 1 for a pawn to 6 for a</code> | Source explanation: h8 is 7, a1 is 56, and h1 is 63. A piece is its kind, from 1 for a pawn to 6 for a |
| 5 | <code>//! king, plus 8 if it is White.</code> | Source explanation: king, plus 8 if it is White. |
| 6 | <code>//!</code> | Source explanation: |
| 7 | <code>//! The position also holds bitboards: one 64-bit number per kind of piece and per side,</code> | Source explanation: The position also holds bitboards: one 64-bit number per kind of piece and per side, |
| 8 | <code>//! where bit n is set when square n holds such a piece. Bitboards answer &quot;where are the</code> | Source explanation: where bit n is set when square n holds such a piece. Bitboards answer &quot;where are the |
| 9 | <code>//! rooks?&quot; and &quot;what does this rook reach?&quot; in a few machine instructions.</code> | Source explanation: rooks?&quot; and &quot;what does this rook reach?&quot; in a few machine instructions. |
| 10 | <code></code> | Blank line separating related declarations or steps. |
| 11 | <code>pub const EMPTY: u8 = 0;</code> | Define EMPTY, including its explicit type and initial value. |
| 12 | <code>pub const PAWN: u8 = 1;</code> | Define PAWN, including its explicit type and initial value. |
| 13 | <code>pub const KNIGHT: u8 = 2;</code> | Define KNIGHT, including its explicit type and initial value. |
| 14 | <code>pub const BISHOP: u8 = 3;</code> | Define BISHOP, including its explicit type and initial value. |
| 15 | <code>pub const ROOK: u8 = 4;</code> | Define ROOK, including its explicit type and initial value. |
| 16 | <code>pub const QUEEN: u8 = 5;</code> | Define QUEEN, including its explicit type and initial value. |
| 17 | <code>pub const KING: u8 = 6;</code> | Define KING, including its explicit type and initial value. |
| 18 | <code>pub const WHITE: u8 = 8; // Added to the kind of a White piece</code> | Define WHITE, including its explicit type and initial value. |
| 19 | <code>pub const MATE&#95;SCORE: i32 = 100&#95;000; // Larger than any material count</code> | Define MATE&#95;SCORE, including its explicit type and initial value. |
| 20 | <code></code> | Blank line separating related declarations or steps. |
| 21 | <code>/// A move packed as from &#42; 512 + to &#42; 8 + promotion. Comparing two packed moves gives</code> | Source explanation: A move packed as from &#42; 512 + to &#42; 8 + promotion. Comparing two packed moves gives |
| 22 | <code>/// the same order as comparing the tuples (from, to, promotion) in Remus5. The number 0</code> | Source explanation: the same order as comparing the tuples (from, to, promotion) in Remus5. The number 0 |
| 23 | <code>/// means &quot;no move&quot;: a8 to a8 is never played.</code> | Source explanation: means &quot;no move&quot;: a8 to a8 is never played. |
| 24 | <code>pub type Move = u16;</code> | Declare the type Move used by this module. |
| 25 | <code></code> | Blank line separating related declarations or steps. |
| 26 | <code>pub const NO&#95;MOVE: Move = 0;</code> | Define NO&#95;MOVE, including its explicit type and initial value. |
| 27 | <code></code> | Blank line separating related declarations or steps. |
| 28 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 29 | <code>pub const fn new&#95;move(start: usize, target: usize, promotion: u8) -&gt; Move {</code> | Declare new&#95;move(); its parameters and return type define the interface. |
| 30 | <code>    ((start &lt;&lt; 9) &#124; (target &lt;&lt; 3) &#124; promotion as usize) as Move</code> | Evaluate or continue this expression in new&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 31 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 32 | <code></code> | Blank line separating related declarations or steps. |
| 33 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 34 | <code>pub const fn move&#95;start(mv: Move) -&gt; usize {</code> | Declare move&#95;start(); its parameters and return type define the interface. |
| 35 | <code>    (mv &gt;&gt; 9) as usize</code> | Evaluate or continue this expression in move&#95;start(); a final expression without a semicolon supplies its block&#x27;s value. |
| 36 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 37 | <code></code> | Blank line separating related declarations or steps. |
| 38 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 39 | <code>pub const fn move&#95;target(mv: Move) -&gt; usize {</code> | Declare move&#95;target(); its parameters and return type define the interface. |
| 40 | <code>    ((mv &gt;&gt; 3) &amp; 63) as usize</code> | Evaluate or continue this expression in move&#95;target(); a final expression without a semicolon supplies its block&#x27;s value. |
| 41 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code></code> | Blank line separating related declarations or steps. |
| 43 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 44 | <code>pub const fn move&#95;promotion(mv: Move) -&gt; u8 {</code> | Declare move&#95;promotion(); its parameters and return type define the interface. |
| 45 | <code>    (mv &amp; 7) as u8</code> | Evaluate or continue this expression in move&#95;promotion(); a final expression without a semicolon supplies its block&#x27;s value. |
| 46 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 47 | <code></code> | Blank line separating related declarations or steps. |
| 48 | <code>/// One step of the SplitMix64 random number generator, usable at compile time.</code> | Source explanation: One step of the SplitMix64 random number generator, usable at compile time. |
| 49 | <code>const fn next&#95;random(state: u64) -&gt; (u64, u64) {</code> | Declare next&#95;random(); its parameters and return type define the interface. |
| 50 | <code>    let state = state.wrapping&#95;add(0x9E37&#95;79B9&#95;7F4A&#95;7C15);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 51 | <code>    let mut z = state;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 52 | <code>    z = (z ^ (z &gt;&gt; 30)).wrapping&#95;mul(0xBF58&#95;476D&#95;1CE4&#95;E5B9);</code> | Update the named state using the expression and assignment operator shown. |
| 53 | <code>    z = (z ^ (z &gt;&gt; 27)).wrapping&#95;mul(0x94D0&#95;49BB&#95;1331&#95;11EB);</code> | Update the named state using the expression and assignment operator shown. |
| 54 | <code>    (state, z ^ (z &gt;&gt; 31))</code> | Evaluate or continue this expression in next&#95;random(); a final expression without a semicolon supplies its block&#x27;s value. |
| 55 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 56 | <code></code> | Blank line separating related declarations or steps. |
| 57 | <code>/// A random number for every piece on every square, for each en passant square, for</code> | Source explanation: A random number for every piece on every square, for each en passant square, for |
| 58 | <code>/// each set of castling rights, and for Black to move. The key of a position is the</code> | Source explanation: each set of castling rights, and for Black to move. The key of a position is the |
| 59 | <code>/// exclusive-or of the numbers that describe it, which make&#95;move() updates in a few</code> | Source explanation: exclusive-or of the numbers that describe it, which make&#95;move() updates in a few |
| 60 | <code>/// steps instead of reading all 64 squares.</code> | Source explanation: steps instead of reading all 64 squares. |
| 61 | <code>pub struct KeyTable {</code> | Declare the struct KeyTable used by this module. |
| 62 | <code>    pub piece: &#91;&#91;u64; 64&#93;; 15&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 63 | <code>    pub en&#95;passant: &#91;u64; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 64 | <code>    pub castling: &#91;u64; 16&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 65 | <code>    pub black: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 66 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 67 | <code></code> | Blank line separating related declarations or steps. |
| 68 | <code>const fn build&#95;keys() -&gt; KeyTable {</code> | Declare build&#95;keys(); its parameters and return type define the interface. |
| 69 | <code>    let mut table = KeyTable {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 70 | <code>        piece: &#91;&#91;0; 64&#93;; 15&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 71 | <code>        en&#95;passant: &#91;0; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 72 | <code>        castling: &#91;0; 16&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 73 | <code>        black: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 74 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 75 | <code>    let mut state = 2016&#95;u64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 76 | <code>    let mut piece = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 77 | <code>    while piece &lt; 15 {</code> | Repeat this block while its condition remains true. |
| 78 | <code>        let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 79 | <code>        while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 80 | <code>            let (next, value) = next&#95;random(state);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 81 | <code>            state = next;</code> | Update the named state using the expression and assignment operator shown. |
| 82 | <code>            table.piece&#91;piece&#93;&#91;square&#93; = value;</code> | Update the named state using the expression and assignment operator shown. |
| 83 | <code>            square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 84 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 85 | <code>        piece += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 86 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 87 | <code>    let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 88 | <code>    while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 89 | <code>        let (next, value) = next&#95;random(state);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 90 | <code>        state = next;</code> | Update the named state using the expression and assignment operator shown. |
| 91 | <code>        table.en&#95;passant&#91;square&#93; = value;</code> | Update the named state using the expression and assignment operator shown. |
| 92 | <code>        square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 93 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 94 | <code>    let mut rights = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 95 | <code>    while rights &lt; 16 {</code> | Repeat this block while its condition remains true. |
| 96 | <code>        let (next, value) = next&#95;random(state);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 97 | <code>        state = next;</code> | Update the named state using the expression and assignment operator shown. |
| 98 | <code>        table.castling&#91;rights&#93; = value;</code> | Update the named state using the expression and assignment operator shown. |
| 99 | <code>        rights += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 100 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 101 | <code>    let (&#95;, value) = next&#95;random(state);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 102 | <code>    table.black = value;</code> | Update the named state using the expression and assignment operator shown. |
| 103 | <code>    table</code> | Evaluate or continue this expression in build&#95;keys(); a final expression without a semicolon supplies its block&#x27;s value. |
| 104 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 105 | <code></code> | Blank line separating related declarations or steps. |
| 106 | <code>pub static KEYS: KeyTable = build&#95;keys();</code> | Define KEYS, including its explicit type and initial value. |
| 107 | <code></code> | Blank line separating related declarations or steps. |
| 108 | <code>/// The position. Copying this small struct is the copy of copy-make.</code> | Source explanation: The position. Copying this small struct is the copy of copy-make. |
| 109 | <code>#&#91;derive(Clone, Copy)&#93;</code> | Compiler attribute controlling the following declaration. |
| 110 | <code>pub struct Position {</code> | Declare the struct Position used by this module. |
| 111 | <code>    pub board: &#91;u8; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 112 | <code>    pub by&#95;kind: &#91;u64; 7&#93;, // The squares of each kind of piece, of either side</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 113 | <code>    pub by&#95;side: &#91;u64; 2&#93;, // The squares of White&#x27;s pieces, then Black&#x27;s</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 114 | <code>    pub key: u64,          // The number that names the position</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 115 | <code>    pub white: bool,       // True when White is to move</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 116 | <code>    pub castling: u8,      // 1, 2 for White&#x27;s rights, 4, 8 for Black&#x27;s</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 117 | <code>    pub en&#95;passant: i8,    // The square a pawn just skipped over, or -1</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 118 | <code>    pub halfmove: i32,     // The moves since the last capture or pawn move</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 119 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 120 | <code></code> | Blank line separating related declarations or steps. |
| 121 | <code>impl Position {</code> | Begin the implementation of methods or a trait for the named type. |
| 122 | <code>    /// Build a position from its plain parts.</code> | Source explanation: Build a position from its plain parts. |
| 123 | <code>    pub fn new(</code> | Declare new(); its parameters and return type define the interface. |
| 124 | <code>        board: &#91;u8; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 125 | <code>        white: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 126 | <code>        castling: u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 127 | <code>        en&#95;passant: i8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 128 | <code>        halfmove: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 129 | <code>    ) -&gt; Position {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 130 | <code>        let mut position = Position {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 131 | <code>            board: &#91;EMPTY; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 132 | <code>            by&#95;kind: &#91;0; 7&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 133 | <code>            by&#95;side: &#91;0; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 134 | <code>            key: KEYS.castling&#91;castling as usize&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 135 | <code>            white,</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 136 | <code>            castling,</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 137 | <code>            en&#95;passant,</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 138 | <code>            halfmove,</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 139 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 140 | <code>        for (square, &amp;piece) in board.iter().enumerate() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 141 | <code>            if piece != EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 142 | <code>                position.put&#95;piece(square, piece);</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 143 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 144 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 145 | <code>        if !white {</code> | Test the condition and execute this branch only when it matches. |
| 146 | <code>            position.key ^= KEYS.black;</code> | Update the named state using the expression and assignment operator shown. |
| 147 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 148 | <code>        if en&#95;passant &gt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 149 | <code>            position.key ^= KEYS.en&#95;passant&#91;en&#95;passant as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 150 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 151 | <code>        position</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 153 | <code></code> | Blank line separating related declarations or steps. |
| 154 | <code>    /// The starting position.</code> | Source explanation: The starting position. |
| 155 | <code>    pub fn start() -&gt; Position {</code> | Declare start(); its parameters and return type define the interface. |
| 156 | <code>        let back&#95;rank = &#91;ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 157 | <code>        let mut board = &#91;EMPTY; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 158 | <code>        for col in 0..8 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 159 | <code>            board&#91;col&#93; = back&#95;rank&#91;col&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 160 | <code>            board&#91;8 + col&#93; = PAWN;</code> | Evaluate or continue this expression in start(); a final expression without a semicolon supplies its block&#x27;s value. |
| 161 | <code>            board&#91;48 + col&#93; = WHITE + PAWN;</code> | Evaluate or continue this expression in start(); a final expression without a semicolon supplies its block&#x27;s value. |
| 162 | <code>            board&#91;56 + col&#93; = WHITE + back&#95;rank&#91;col&#93;;</code> | Evaluate or continue this expression in start(); a final expression without a semicolon supplies its block&#x27;s value. |
| 163 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 164 | <code>        Position::new(board, true, 15, -1, 0)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 165 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 166 | <code></code> | Blank line separating related declarations or steps. |
| 167 | <code>    /// Build a position from FEN text, for the workshop designer&#x27;s checks.</code> | Source explanation: Build a position from FEN text, for the workshop designer&#x27;s checks. |
| 168 | <code>    pub fn from&#95;fen(words: &amp;&#91;&amp;str&#93;) -&gt; Position {</code> | Declare from&#95;fen(); its parameters and return type define the interface. |
| 169 | <code>        let mut board = &#91;EMPTY; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 170 | <code>        let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 171 | <code>        for letter in words&#91;0&#93;.chars() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 172 | <code>            if let Some(gap) = letter.to&#95;digit(10) {</code> | Test the condition and execute this branch only when it matches. |
| 173 | <code>                square += gap as usize;</code> | Update the named state using the expression and assignment operator shown. |
| 174 | <code>            } else if letter != &#x27;/&#x27; {</code> | Test the condition and execute this branch only when it matches. |
| 175 | <code>                let kind = &quot;.pnbrqk&quot;.find(letter.to&#95;ascii&#95;lowercase()).unwrap&#95;or(0) as u8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 176 | <code>                board&#91;square&#93; = kind</code> | Update the named state using the expression and assignment operator shown. |
| 177 | <code>                    + if letter.is&#95;ascii&#95;uppercase() {</code> | Evaluate or continue this expression in from&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 178 | <code>                        WHITE</code> | Evaluate or continue this expression in from&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 179 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 180 | <code>                        0</code> | Evaluate or continue this expression in from&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 181 | <code>                    };</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>                square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 183 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 184 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 185 | <code>        let mut castling = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 186 | <code>        for (letter, bit) in &#91;(&#x27;K&#x27;, 1), (&#x27;Q&#x27;, 2), (&#x27;k&#x27;, 4), (&#x27;q&#x27;, 8)&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 187 | <code>            if words&#91;2&#93;.contains(letter) {</code> | Test the condition and execute this branch only when it matches. |
| 188 | <code>                castling += bit;</code> | Update the named state using the expression and assignment operator shown. |
| 189 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 190 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 191 | <code>        let en&#95;passant = if words&#91;3&#93; == &quot;-&quot; {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 192 | <code>            -1</code> | Evaluate or continue this expression in from&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 193 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 194 | <code>            parse&#95;square(words&#91;3&#93;) as i8</code> | Evaluate or continue this expression in from&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 195 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 196 | <code>        let halfmove = words.get(4).and&#95;then(&#124;text&#124; text.parse().ok()).unwrap&#95;or(0);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 197 | <code>        Position::new(board, words&#91;1&#93; == &quot;w&quot;, castling, en&#95;passant, halfmove)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 198 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 199 | <code></code> | Blank line separating related declarations or steps. |
| 200 | <code>    /// Place a piece on an empty square.</code> | Source explanation: Place a piece on an empty square. |
| 201 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 202 | <code>    pub fn put&#95;piece(&amp;mut self, square: usize, piece: u8) {</code> | Declare put&#95;piece(); its parameters and return type define the interface. |
| 203 | <code>        let bit = 1&#95;u64 &lt;&lt; square;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 204 | <code>        self.board&#91;square&#93; = piece;</code> | Update the named state using the expression and assignment operator shown. |
| 205 | <code>        self.by&#95;kind&#91;(piece &amp; 7) as usize&#93; &#124;= bit;</code> | Evaluate or continue this expression in put&#95;piece(); a final expression without a semicolon supplies its block&#x27;s value. |
| 206 | <code>        self.by&#95;side&#91;usize::from(piece &lt; WHITE)&#93; &#124;= bit;</code> | Evaluate or continue this expression in put&#95;piece(); a final expression without a semicolon supplies its block&#x27;s value. |
| 207 | <code>        self.key ^= KEYS.piece&#91;piece as usize&#93;&#91;square&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 208 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 209 | <code></code> | Blank line separating related declarations or steps. |
| 210 | <code>    /// Lift the piece off a square.</code> | Source explanation: Lift the piece off a square. |
| 211 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 212 | <code>    pub fn remove&#95;piece(&amp;mut self, square: usize) {</code> | Declare remove&#95;piece(); its parameters and return type define the interface. |
| 213 | <code>        let piece = self.board&#91;square&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 214 | <code>        let bit = 1&#95;u64 &lt;&lt; square;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 215 | <code>        self.board&#91;square&#93; = EMPTY;</code> | Update the named state using the expression and assignment operator shown. |
| 216 | <code>        self.by&#95;kind&#91;(piece &amp; 7) as usize&#93; &amp;= !bit;</code> | Evaluate or continue this expression in remove&#95;piece(); a final expression without a semicolon supplies its block&#x27;s value. |
| 217 | <code>        self.by&#95;side&#91;usize::from(piece &lt; WHITE)&#93; &amp;= !bit;</code> | Evaluate or continue this expression in remove&#95;piece(); a final expression without a semicolon supplies its block&#x27;s value. |
| 218 | <code>        self.key ^= KEYS.piece&#91;piece as usize&#93;&#91;square&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 219 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 220 | <code></code> | Blank line separating related declarations or steps. |
| 221 | <code>    /// The squares of every piece on the board.</code> | Source explanation: The squares of every piece on the board. |
| 222 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 223 | <code>    pub fn occupied(&amp;self) -&gt; u64 {</code> | Declare occupied(); its parameters and return type define the interface. |
| 224 | <code>        self.by&#95;side&#91;0&#93; &#124; self.by&#95;side&#91;1&#93;</code> | Evaluate or continue this expression in occupied(); a final expression without a semicolon supplies its block&#x27;s value. |
| 225 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 226 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 227 | <code></code> | Blank line separating related declarations or steps. |
| 228 | <code>/// Return the square that text such as &quot;e2&quot; names.</code> | Source explanation: Return the square that text such as &quot;e2&quot; names. |
| 229 | <code>pub fn parse&#95;square(text: &amp;str) -&gt; usize {</code> | Declare parse&#95;square(); its parameters and return type define the interface. |
| 230 | <code>    let bytes = text.as&#95;bytes();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 231 | <code>    let row = b&#x27;8&#x27;.wrapping&#95;sub(bytes&#91;1&#93;) as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 232 | <code>    let col = bytes&#91;0&#93;.wrapping&#95;sub(b&#x27;a&#x27;) as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 233 | <code>    (row &#42; 8 + col) &amp; 63</code> | Evaluate or continue this expression in parse&#95;square(); a final expression without a semicolon supplies its block&#x27;s value. |
| 234 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 235 | <code></code> | Blank line separating related declarations or steps. |
| 236 | <code>/// Add the name of a square, such as &quot;e2&quot;, to the text.</code> | Source explanation: Add the name of a square, such as &quot;e2&quot;, to the text. |
| 237 | <code>fn push&#95;square(text: &amp;mut String, square: usize) {</code> | Declare push&#95;square(); its parameters and return type define the interface. |
| 238 | <code>    text.push((b&#x27;a&#x27; + (square % 8) as u8) as char);</code> | Evaluate or continue this expression in push&#95;square(); a final expression without a semicolon supplies its block&#x27;s value. |
| 239 | <code>    text.push((b&#x27;8&#x27; - (square / 8) as u8) as char);</code> | Evaluate or continue this expression in push&#95;square(); a final expression without a semicolon supplies its block&#x27;s value. |
| 240 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 241 | <code></code> | Blank line separating related declarations or steps. |
| 242 | <code>/// Return the UCI text of a move, such as &quot;e7e8q&quot;.</code> | Source explanation: Return the UCI text of a move, such as &quot;e7e8q&quot;. |
| 243 | <code>pub fn move&#95;text(mv: Move) -&gt; String {</code> | Declare move&#95;text(); its parameters and return type define the interface. |
| 244 | <code>    let mut text = String::with&#95;capacity(5);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 245 | <code>    push&#95;square(&amp;mut text, move&#95;start(mv));</code> | Evaluate or continue this expression in move&#95;text(); a final expression without a semicolon supplies its block&#x27;s value. |
| 246 | <code>    push&#95;square(&amp;mut text, move&#95;target(mv));</code> | Evaluate or continue this expression in move&#95;text(); a final expression without a semicolon supplies its block&#x27;s value. |
| 247 | <code>    let promotion = move&#95;promotion(mv) as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 248 | <code>    if promotion != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 249 | <code>        text.push(b&quot;.pnbrqk&quot;&#91;promotion&#93; as char);</code> | Evaluate or continue this expression in move&#95;text(); a final expression without a semicolon supplies its block&#x27;s value. |
| 250 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 251 | <code>    text</code> | Evaluate or continue this expression in move&#95;text(); a final expression without a semicolon supplies its block&#x27;s value. |
| 252 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### diagnostics.rs

Write optional per-process diagnostic records without changing normal UCI output.

[Open source](src/diagnostics.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Append search and ponder measurements beside the executable, outside the node loop.</code> | Source explanation: Append search and ponder measurements beside the executable, outside the node loop. |
| 2 | <code></code> | Blank line separating related declarations or steps. |
| 3 | <code>use std::io::Write;</code> | Bring the named items into scope; no chess search runs here. |
| 4 | <code>use std::sync::OnceLock;</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code>use std::sync::atomic::{AtomicBool, Ordering::Relaxed};</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code>use std::time::{Instant, SystemTime, UNIX&#95;EPOCH};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code></code> | Blank line separating related declarations or steps. |
| 8 | <code>pub static SEARCH&#95;ENABLED: AtomicBool = AtomicBool::new(false);</code> | Define SEARCH&#95;ENABLED, including its explicit type and initial value. |
| 9 | <code>pub static PONDER&#95;ENABLED: AtomicBool = AtomicBool::new(false);</code> | Define PONDER&#95;ENABLED, including its explicit type and initial value. |
| 10 | <code>static STARTED: OnceLock&lt;Instant&gt; = OnceLock::new();</code> | Define STARTED, including its explicit type and initial value. |
| 11 | <code></code> | Blank line separating related declarations or steps. |
| 12 | <code>pub fn initialize() {</code> | Declare initialize(); its parameters and return type define the interface. |
| 13 | <code>    STARTED.get&#95;or&#95;init(Instant::now);</code> | Evaluate or continue this expression in initialize(); a final expression without a semicolon supplies its block&#x27;s value. |
| 14 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 15 | <code></code> | Blank line separating related declarations or steps. |
| 16 | <code>/// Keep both diagnostic streams in one process session, independent of the GUI&#x27;s folder.</code> | Source explanation: Keep both diagnostic streams in one process session, independent of the GUI&#x27;s folder. |
| 17 | <code>fn log&#95;path(kind: &amp;str) -&gt; std::io::Result&lt;std::path::PathBuf&gt; {</code> | Declare log&#95;path(); its parameters and return type define the interface. |
| 18 | <code>    static SESSION: OnceLock&lt;u128&gt; = OnceLock::new();</code> | Define SESSION, including its explicit type and initial value. |
| 19 | <code>    let session = SESSION.get&#95;or&#95;init(&#124;&#124; {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 20 | <code>        SystemTime::now()</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 21 | <code>            .duration&#95;since(UNIX&#95;EPOCH)</code> | Evaluate or continue this expression in log&#95;path(); a final expression without a semicolon supplies its block&#x27;s value. |
| 22 | <code>            .unwrap&#95;or&#95;default()</code> | Evaluate or continue this expression in log&#95;path(); a final expression without a semicolon supplies its block&#x27;s value. |
| 23 | <code>            .as&#95;nanos()</code> | Evaluate or continue this expression in log&#95;path(); a final expression without a semicolon supplies its block&#x27;s value. |
| 24 | <code>    });</code> | Evaluate or continue this expression in log&#95;path(); a final expression without a semicolon supplies its block&#x27;s value. |
| 25 | <code>    let folder = std::env::current&#95;exe()?.with&#95;file&#95;name(&quot;logs&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 26 | <code>    std::fs::create&#95;dir&#95;all(&amp;folder)?;</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 27 | <code>    Ok(folder.join(format!(&quot;{kind}&#95;{}&#95;{session}.txt&quot;, std::process::id())))</code> | Evaluate or continue this expression in log&#95;path(); a final expression without a semicolon supplies its block&#x27;s value. |
| 28 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 29 | <code></code> | Blank line separating related declarations or steps. |
| 30 | <code>/// The search thread alone writes logs; unavailable files never stop native play.</code> | Source explanation: The search thread alone writes logs; unavailable files never stop native play. |
| 31 | <code>fn append(kind: &amp;str, text: &amp;str) {</code> | Declare append(); its parameters and return type define the interface. |
| 32 | <code>    let started = &#42;STARTED.get&#95;or&#95;init(Instant::now);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 33 | <code>    let Ok(path) = log&#95;path(kind) else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 34 | <code>        return;</code> | Leave the current function with the displayed result. |
| 35 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 36 | <code>    if let Ok(mut file) = std::fs::OpenOptions::new()</code> | Test the condition and execute this branch only when it matches. |
| 37 | <code>        .create(true)</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 38 | <code>        .append(true)</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 39 | <code>        .open(path)</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 40 | <code>    {</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 41 | <code>        let unix&#95;ms = SystemTime::now()</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 42 | <code>            .duration&#95;since(UNIX&#95;EPOCH)</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 43 | <code>            .unwrap&#95;or&#95;default()</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 44 | <code>            .as&#95;millis();</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 45 | <code>        let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 46 | <code>            file,</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 47 | <code>            &quot;{} {:&gt;11.1} unix&#95;ms={unix&#95;ms} {text}&quot;,</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 48 | <code>            std::process::id(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 49 | <code>            started.elapsed().as&#95;secs&#95;f64() &#42; 1000.0</code> | Evaluate or continue this expression in append(); a final expression without a semicolon supplies its block&#x27;s value. |
| 50 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 51 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 53 | <code></code> | Blank line separating related declarations or steps. |
| 54 | <code>pub fn search&#95;log(text: &amp;str) {</code> | Declare search&#95;log(); its parameters and return type define the interface. |
| 55 | <code>    if SEARCH&#95;ENABLED.load(Relaxed) {</code> | Test the condition and execute this branch only when it matches. |
| 56 | <code>        append(&quot;search&quot;, text);</code> | Evaluate or continue this expression in search&#95;log(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 58 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 59 | <code></code> | Blank line separating related declarations or steps. |
| 60 | <code>pub fn ponder&#95;log(text: &amp;str) {</code> | Declare ponder&#95;log(); its parameters and return type define the interface. |
| 61 | <code>    if PONDER&#95;ENABLED.load(Relaxed) {</code> | Test the condition and execute this branch only when it matches. |
| 62 | <code>        append(&quot;ponder&quot;, text);</code> | Evaluate or continue this expression in ponder&#95;log(); a final expression without a semicolon supplies its block&#x27;s value. |
| 63 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 64 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 65 | <code></code> | Blank line separating related declarations or steps. |
| 66 | <code>pub fn command(text: &amp;str) {</code> | Declare command(); its parameters and return type define the interface. |
| 67 | <code>    if SEARCH&#95;ENABLED.load(Relaxed) &#124;&#124; PONDER&#95;ENABLED.load(Relaxed) {</code> | Test the condition and execute this branch only when it matches. |
| 68 | <code>        let line = format!(&quot;&lt; {text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 69 | <code>        search&#95;log(&amp;line);</code> | Evaluate or continue this expression in command(); a final expression without a semicolon supplies its block&#x27;s value. |
| 70 | <code>        ponder&#95;log(&amp;line);</code> | Evaluate or continue this expression in command(); a final expression without a semicolon supplies its block&#x27;s value. |
| 71 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 72 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### evaluation.rs

Score material, piece placement, pawn structure, and king/endgame terms.

[Open source](src/evaluation.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Score a position in centipawns for the side to move. Every table and term matches</code> | Source explanation: Score a position in centipawns for the side to move. Every table and term matches |
| 2 | <code>//! evaluation.py in Remus5, and every division rounds down as Python&#x27;s // does.</code> | Source explanation: evaluation.py in Remus5, and every division rounds down as Python&#x27;s // does. |
| 3 | <code></code> | Blank line separating related declarations or steps. |
| 4 | <code>use std::cell::RefCell;</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>use crate::attacks::{KNIGHT&#95;ATTACKS, PAWN&#95;ATTACKS, bishop&#95;attacks, rook&#95;attacks};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use crate::board::{BISHOP, KING, KNIGHT, PAWN, Position, QUEEN, ROOK};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>/// Return a 64-square table built from files a to d of every rank.</code> | Source explanation: Return a 64-square table built from files a to d of every rank. |
| 10 | <code>const fn mirrored&#95;table(left&#95;half: &#91;i32; 32&#93;) -&gt; &#91;i32; 64&#93; {</code> | Declare mirrored&#95;table(); its parameters and return type define the interface. |
| 11 | <code>    let columns = &#91;0, 1, 2, 3, 3, 2, 1, 0&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 12 | <code>    let mut table = &#91;0; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 13 | <code>    let mut row = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 14 | <code>    while row &lt; 8 {</code> | Repeat this block while its condition remains true. |
| 15 | <code>        let mut col = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 16 | <code>        while col &lt; 8 {</code> | Repeat this block while its condition remains true. |
| 17 | <code>            table&#91;row &#42; 8 + col&#93; = left&#95;half&#91;row &#42; 4 + columns&#91;col&#93;&#93;;</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 18 | <code>            col += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 19 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 20 | <code>        row += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 21 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 22 | <code>    table</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 23 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 24 | <code></code> | Blank line separating related declarations or steps. |
| 25 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 26 | <code>static PAWN&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define PAWN&#95;TABLE, including its explicit type and initial value. |
| 27 | <code>      0,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 28 | <code>     50,  50,  50,  50,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 29 | <code>     10,  10,  20,  30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 30 | <code>      5,   5,  10,  25,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 31 | <code>      0,   0,   0,  20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 32 | <code>      5,  -5, -10,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 33 | <code>      5,  10,  10, -20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 34 | <code>      0,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 35 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 36 | <code></code> | Blank line separating related declarations or steps. |
| 37 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 38 | <code>static KNIGHT&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define KNIGHT&#95;TABLE, including its explicit type and initial value. |
| 39 | <code>    -50, -40, -30, -30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 40 | <code>    -40, -20,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 41 | <code>    -30,   0,  10,  15,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 42 | <code>    -30,   5,  15,  20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 43 | <code>    -30,   0,  15,  20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 44 | <code>    -30,   5,  10,  15,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 45 | <code>    -40, -20,   0,   5,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 46 | <code>    -50, -40, -30, -30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 47 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 48 | <code></code> | Blank line separating related declarations or steps. |
| 49 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 50 | <code>static BISHOP&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define BISHOP&#95;TABLE, including its explicit type and initial value. |
| 51 | <code>    -20, -10, -10, -10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 52 | <code>    -10,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 53 | <code>    -10,   0,   5,  10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 54 | <code>    -10,   5,   5,  10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 55 | <code>    -10,   0,  10,  10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 56 | <code>    -10,  10,  10,  10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>    -10,   5,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>    -20, -10, -10, -10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 59 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 60 | <code></code> | Blank line separating related declarations or steps. |
| 61 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 62 | <code>static KING&#95;MIDDLE&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define KING&#95;MIDDLE&#95;TABLE, including its explicit type and initial value. |
| 63 | <code>    -30, -40, -40, -50,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 64 | <code>    -30, -40, -40, -50,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 65 | <code>    -30, -40, -40, -50,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 66 | <code>    -30, -40, -40, -50,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 67 | <code>    -20, -30, -30, -40,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 68 | <code>    -10, -20, -20, -20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 69 | <code>     20,  20,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 70 | <code>     20,  30,  10,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 71 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 72 | <code></code> | Blank line separating related declarations or steps. |
| 73 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 74 | <code>static ROOK&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define ROOK&#95;TABLE, including its explicit type and initial value. |
| 75 | <code>      0,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 76 | <code>      5,  10,  10,  10,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 77 | <code>     -5,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 78 | <code>     -5,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 79 | <code>     -5,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 80 | <code>     -5,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 81 | <code>     -5,   0,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 82 | <code>      0,   0,   0,   5,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 83 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 84 | <code></code> | Blank line separating related declarations or steps. |
| 85 | <code>#&#91;rustfmt::skip&#93;</code> | Compiler attribute controlling the following declaration. |
| 86 | <code>static KING&#95;END&#95;TABLE: &#91;i32; 64&#93; = mirrored&#95;table(&#91;</code> | Define KING&#95;END&#95;TABLE, including its explicit type and initial value. |
| 87 | <code>    -50, -40, -30, -20,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 88 | <code>    -30, -20, -10,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 89 | <code>    -30, -10,  20,  30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 90 | <code>    -30, -10,  30,  40,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 91 | <code>    -30, -10,  30,  40,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 92 | <code>    -30, -10,  20,  30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 93 | <code>    -30, -30,   0,   0,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 94 | <code>    -50, -30, -30, -30,</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 95 | <code>&#93;);</code> | Evaluate or continue this expression in mirrored&#95;table(); a final expression without a semicolon supplies its block&#x27;s value. |
| 96 | <code></code> | Blank line separating related declarations or steps. |
| 97 | <code>// What each kind of piece is worth, from empty (0) to king (6)</code> | Source explanation: What each kind of piece is worth, from empty (0) to king (6) |
| 98 | <code>pub const PIECE&#95;VALUES: &#91;i32; 7&#93; = &#91;0, 100, 300, 300, 500, 900, 0&#93;;</code> | Define PIECE&#95;VALUES, including its explicit type and initial value. |
| 99 | <code></code> | Blank line separating related declarations or steps. |
| 100 | <code>// The bonus of a passed pawn by the moves it needs to promote</code> | Source explanation: The bonus of a passed pawn by the moves it needs to promote |
| 101 | <code>const PASSED&#95;BONUS: &#91;i32; 7&#93; = &#91;0, 120, 80, 50, 30, 15, 10&#93;;</code> | Define PASSED&#95;BONUS, including its explicit type and initial value. |
| 102 | <code>const MOBILITY&#95;BONUS: i32 = 2; // Per square a knight, bishop, rook, or queen reaches</code> | Define MOBILITY&#95;BONUS, including its explicit type and initial value. |
| 103 | <code>const BISHOP&#95;PAIR: i32 = 30;</code> | Define BISHOP&#95;PAIR, including its explicit type and initial value. |
| 104 | <code>const ROOK&#95;OPEN&#95;FILE: i32 = 20; // A file with no pawns</code> | Define ROOK&#95;OPEN&#95;FILE, including its explicit type and initial value. |
| 105 | <code>const ROOK&#95;HALF&#95;OPEN&#95;FILE: i32 = 10; // A file with only enemy pawns</code> | Define ROOK&#95;HALF&#95;OPEN&#95;FILE, including its explicit type and initial value. |
| 106 | <code>const DOUBLED&#95;PAWN: i32 = 15; // For each extra pawn on a file</code> | Define DOUBLED&#95;PAWN, including its explicit type and initial value. |
| 107 | <code>const ISOLATED&#95;PAWN: i32 = 15; // No friendly pawn on a file beside it</code> | Define ISOLATED&#95;PAWN, including its explicit type and initial value. |
| 108 | <code>const BACKWARD&#95;PAWN: i32 = 18; // Unsupported pawn whose advance meets an enemy pawn attack</code> | Define BACKWARD&#95;PAWN, including its explicit type and initial value. |
| 109 | <code>const BACKWARD&#95;OPEN&#95;FILE: i32 = 8; // No enemy pawn screens the backward pawn&#x27;s file</code> | Define BACKWARD&#95;OPEN&#95;FILE, including its explicit type and initial value. |
| 110 | <code>const CENTRAL&#95;HOLE: i32 = 12; // Empty central square an enemy knight can use</code> | Define CENTRAL&#95;HOLE, including its explicit type and initial value. |
| 111 | <code>const KNIGHT&#95;OUTPOST: i32 = 15; // Advanced knight that enemy pawns cannot challenge</code> | Define KNIGHT&#95;OUTPOST, including its explicit type and initial value. |
| 112 | <code>const SUPPORTED&#95;OUTPOST: i32 = 15; // Extra bonus for friendly pawn protection</code> | Define SUPPORTED&#95;OUTPOST, including its explicit type and initial value. |
| 113 | <code>const UNSTOPPABLE&#95;PAWN: i32 = 500; // A passed pawn the enemy king cannot catch</code> | Define UNSTOPPABLE&#95;PAWN, including its explicit type and initial value. |
| 114 | <code>const SHIELD&#95;PAWN: i32 = 10; // For each pawn in front of a king on its back rank</code> | Define SHIELD&#95;PAWN, including its explicit type and initial value. |
| 115 | <code>const OPEN&#95;KING&#95;FILE: i32 = 15; // For each file at the king with no friendly pawn</code> | Define OPEN&#95;KING&#95;FILE, including its explicit type and initial value. |
| 116 | <code></code> | Blank line separating related declarations or steps. |
| 117 | <code>const fn file&#95;mask(col: i32) -&gt; u64 {</code> | Declare file&#95;mask(); its parameters and return type define the interface. |
| 118 | <code>    if col &lt; 0 &#124;&#124; col &gt; 7 {</code> | Test the condition and execute this branch only when it matches. |
| 119 | <code>        0</code> | Evaluate or continue this expression in file&#95;mask(); a final expression without a semicolon supplies its block&#x27;s value. |
| 120 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 121 | <code>        0x0101&#95;0101&#95;0101&#95;0101&#95;u64 &lt;&lt; col</code> | Evaluate or continue this expression in file&#95;mask(); a final expression without a semicolon supplies its block&#x27;s value. |
| 122 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 123 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 124 | <code></code> | Blank line separating related declarations or steps. |
| 125 | <code>/// For each side and square, the squares where an enemy pawn can stop a pawn on that</code> | Source explanation: For each side and square, the squares where an enemy pawn can stop a pawn on that |
| 126 | <code>/// square: ahead of it, on its own file or a file beside it.</code> | Source explanation: square: ahead of it, on its own file or a file beside it. |
| 127 | <code>const fn build&#95;passed&#95;masks() -&gt; &#91;&#91;u64; 64&#93;; 2&#93; {</code> | Declare build&#95;passed&#95;masks(); its parameters and return type define the interface. |
| 128 | <code>    let mut table = &#91;&#91;0; 64&#93;; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 129 | <code>    let mut square = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 130 | <code>    while square &lt; 64 {</code> | Repeat this block while its condition remains true. |
| 131 | <code>        let row = (square / 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 132 | <code>        let col = (square % 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>        let files = file&#95;mask(col - 1) &#124; file&#95;mask(col) &#124; file&#95;mask(col + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 134 | <code>        // Row 0 is rank 8, so the rows ahead of a White pawn have smaller numbers</code> | Source explanation: Row 0 is rank 8, so the rows ahead of a White pawn have smaller numbers |
| 135 | <code>        let rows&#95;above = if row == 0 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 136 | <code>            0</code> | Evaluate or continue this expression in build&#95;passed&#95;masks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 137 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 138 | <code>            u64::MAX &gt;&gt; (64 - 8 &#42; row)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 139 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 140 | <code>        let rows&#95;below = if row == 7 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 141 | <code>            0</code> | Evaluate or continue this expression in build&#95;passed&#95;masks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 142 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 143 | <code>            u64::MAX &lt;&lt; (8 &#42; (row + 1))</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 144 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 145 | <code>        table&#91;0&#93;&#91;square&#93; = files &amp; rows&#95;above;</code> | Update the named state using the expression and assignment operator shown. |
| 146 | <code>        table&#91;1&#93;&#91;square&#93; = files &amp; rows&#95;below;</code> | Update the named state using the expression and assignment operator shown. |
| 147 | <code>        square += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 148 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 149 | <code>    table</code> | Evaluate or continue this expression in build&#95;passed&#95;masks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 151 | <code></code> | Blank line separating related declarations or steps. |
| 152 | <code>static PASSED&#95;MASKS: &#91;&#91;u64; 64&#93;; 2&#93; = build&#95;passed&#95;masks();</code> | Define PASSED&#95;MASKS, including its explicit type and initial value. |
| 153 | <code></code> | Blank line separating related declarations or steps. |
| 154 | <code>const SIGNS: &#91;i32; 2&#93; = &#91;1, -1&#93;;</code> | Define SIGNS, including its explicit type and initial value. |
| 155 | <code></code> | Blank line separating related declarations or steps. |
| 156 | <code>/// Mark pawn-controlled squares, including squares occupied by friendly pieces.</code> | Source explanation: Mark pawn-controlled squares, including squares occupied by friendly pieces. |
| 157 | <code>fn pawn&#95;attacks(pawns: &amp;&#91;u64; 2&#93;) -&gt; &#91;u64; 2&#93; {</code> | Declare pawn&#95;attacks(); its parameters and return type define the interface. |
| 158 | <code>    let mut attacks = &#91;0; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 159 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 160 | <code>        let mut left = pawns&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 161 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 162 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 163 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 164 | <code>            attacks&#91;side&#93; &#124;= PAWN&#95;ATTACKS&#91;side&#93;&#91;square&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 165 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 166 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 167 | <code>    attacks</code> | Evaluate or continue this expression in pawn&#95;attacks(); a final expression without a semicolon supplies its block&#x27;s value. |
| 168 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 169 | <code></code> | Blank line separating related declarations or steps. |
| 170 | <code>/// Can an adjacent-file pawn attack this square, directly or after advancing?</code> | Source explanation: Can an adjacent-file pawn attack this square, directly or after advancing? |
| 171 | <code>fn pawn&#95;can&#95;challenge(pawns: u64, side: usize, square: usize) -&gt; bool {</code> | Declare pawn&#95;can&#95;challenge(); its parameters and return type define the interface. |
| 172 | <code>    let col = (square % 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 173 | <code>    let adjacent = file&#95;mask(col - 1) &#124; file&#95;mask(col + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 174 | <code>    pawns &amp; adjacent &amp; PASSED&#95;MASKS&#91;1 - side&#93;&#91;square&#93; != 0</code> | Evaluate or continue this expression in pawn&#95;can&#95;challenge(); a final expression without a semicolon supplies its block&#x27;s value. |
| 175 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 176 | <code></code> | Blank line separating related declarations or steps. |
| 177 | <code>/// The part of the evaluation that depends on the pawns alone. Most moves leave the</code> | Source explanation: The part of the evaluation that depends on the pawns alone. Most moves leave the |
| 178 | <code>/// pawns where they stand, so thousands of positions in one search share an entry.</code> | Source explanation: pawns where they stand, so thousands of positions in one search share an entry. |
| 179 | <code>#&#91;derive(Clone, Copy)&#93;</code> | Compiler attribute controlling the following declaration. |
| 180 | <code>struct PawnEntry {</code> | Declare the struct PawnEntry used by this module. |
| 181 | <code>    pawns: &#91;u64; 2&#93;,        // White&#x27;s pawns, then Black&#x27;s: the entry&#x27;s exact identity</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 182 | <code>    score: i32,             // Doubled, isolated, passed, and backward pawns, White&#x27;s side</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 183 | <code>    passed: &#91;u64; 2&#93;,       // The passed pawns of each side</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 184 | <code>    attacks: &#91;u64; 2&#93;,      // The squares each side&#x27;s pawns attack</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 185 | <code>    counts: &#91;&#91;i32; 10&#93;; 2&#93;, // Entry col + 1 counts the pawns on file col</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 186 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 187 | <code></code> | Blank line separating related declarations or steps. |
| 188 | <code>const PAWN&#95;CACHE&#95;BITS: u32 = 13; // 8,192 entries, about 1 MiB</code> | Define PAWN&#95;CACHE&#95;BITS, including its explicit type and initial value. |
| 189 | <code>// No position has a pawn on every square, so this entry never matches a real one</code> | Source explanation: No position has a pawn on every square, so this entry never matches a real one |
| 190 | <code>const EMPTY&#95;PAWN&#95;ENTRY: PawnEntry = PawnEntry {</code> | Define EMPTY&#95;PAWN&#95;ENTRY, including its explicit type and initial value. |
| 191 | <code>    pawns: &#91;u64::MAX; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 192 | <code>    score: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 193 | <code>    passed: &#91;0; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 194 | <code>    attacks: &#91;0; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 195 | <code>    counts: &#91;&#91;0; 10&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 196 | <code>};</code> | Close the preceding block, expression, call, or collection. |
| 197 | <code></code> | Blank line separating related declarations or steps. |
| 198 | <code>thread&#95;local! {</code> | Evaluate or continue this expression in pawn&#95;can&#95;challenge(); a final expression without a semicolon supplies its block&#x27;s value. |
| 199 | <code>    // Each search thread keeps its own table, so no thread waits for another</code> | Source explanation: Each search thread keeps its own table, so no thread waits for another |
| 200 | <code>    static PAWN&#95;CACHE: RefCell&lt;Vec&lt;PawnEntry&gt;&gt; =</code> | Define PAWN&#95;CACHE, including its explicit type and initial value. |
| 201 | <code>        RefCell::new(vec!&#91;EMPTY&#95;PAWN&#95;ENTRY; 1 &lt;&lt; PAWN&#95;CACHE&#95;BITS&#93;);</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 202 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 203 | <code></code> | Blank line separating related declarations or steps. |
| 204 | <code>/// Score the pawn structure from White&#x27;s side: doubled, isolated, passed, and</code> | Source explanation: Score the pawn structure from White&#x27;s side: doubled, isolated, passed, and |
| 205 | <code>/// backward pawns. Every term depends on the pawns alone.</code> | Source explanation: backward pawns. Every term depends on the pawns alone. |
| 206 | <code>fn pawn&#95;structure(pawns: &amp;&#91;u64; 2&#93;) -&gt; PawnEntry {</code> | Declare pawn&#95;structure(); its parameters and return type define the interface. |
| 207 | <code>    let attacks = pawn&#95;attacks(pawns);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 208 | <code>    let mut entry = PawnEntry {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 209 | <code>        pawns: &#42;pawns,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 210 | <code>        score: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 211 | <code>        passed: &#91;0; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 212 | <code>        attacks,</code> | Evaluate or continue this expression in pawn&#95;structure(); a final expression without a semicolon supplies its block&#x27;s value. |
| 213 | <code>        counts: &#91;&#91;0; 10&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 214 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 215 | <code>    // Entry col + 1 counts file col, so the a and h files have an empty file on each side</code> | Source explanation: Entry col + 1 counts file col, so the a and h files have an empty file on each side |
| 216 | <code>    for (side, &amp;own) in pawns.iter().enumerate() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 217 | <code>        let mut left = own;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 218 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 219 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 220 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 221 | <code>            entry.counts&#91;side&#93;&#91;square % 8 + 1&#93; += 1;</code> | Evaluate or continue this expression in pawn&#95;structure(); a final expression without a semicolon supplies its block&#x27;s value. |
| 222 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 223 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 225 | <code>        let sign = SIGNS&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 226 | <code>        let enemy = 1 - side;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 227 | <code>        let step = if side == 0 { -8 } else { 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 228 | <code>        for count in entry.counts&#91;side&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 229 | <code>            entry.score -= sign &#42; DOUBLED&#95;PAWN &#42; (count - 1).max(0);</code> | Update the named state using the expression and assignment operator shown. |
| 230 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 231 | <code>        let mut left = pawns&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 232 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 233 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 234 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 235 | <code>            let row = (square / 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 236 | <code>            let col = square % 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 237 | <code>            if entry.counts&#91;side&#93;&#91;col&#93; == 0 &amp;&amp; entry.counts&#91;side&#93;&#91;col + 2&#93; == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 238 | <code>                entry.score -= sign &#42; ISOLATED&#95;PAWN;</code> | Update the named state using the expression and assignment operator shown. |
| 239 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 240 | <code>            if PASSED&#95;MASKS&#91;side&#93;&#91;square&#93; &amp; pawns&#91;enemy&#93; == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 241 | <code>                entry.passed&#91;side&#93; &#124;= 1&#95;u64 &lt;&lt; square;</code> | Update the named state using the expression and assignment operator shown. |
| 242 | <code>                let steps = if side == 0 { row } else { 7 - row }; // Moves to promotion</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 243 | <code>                entry.score += sign &#42; PASSED&#95;BONUS&#91;steps as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 244 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 245 | <code>            // A backward pawn cannot advance safely and has no pawn beside or behind it</code> | Source explanation: A backward pawn cannot advance safely and has no pawn beside or behind it |
| 246 | <code>            let target = square as i32 + step;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 247 | <code>            if !(0..64).contains(&amp;target) &#124;&#124; attacks&#91;enemy&#93; &amp; (1&#95;u64 &lt;&lt; target) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 248 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 249 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 250 | <code>            if attacks&#91;side&#93; &amp; (1&#95;u64 &lt;&lt; square) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 251 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 252 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 253 | <code>            let file = col as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 254 | <code>            let adjacent = file&#95;mask(file - 1) &#124; file&#95;mask(file + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 255 | <code>            let support&#95;rows = PASSED&#95;MASKS&#91;1 - side&#93;&#91;square&#93; &#124; (0xff&#95;u64 &lt;&lt; (8 &#42; (square / 8)));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 256 | <code>            // Isolated pawns have their own penalty. Support can come from an</code> | Source explanation: Isolated pawns have their own penalty. Support can come from an |
| 257 | <code>            // adjacent-file pawn on this rank or behind it.</code> | Source explanation: adjacent-file pawn on this rank or behind it. |
| 258 | <code>            if pawns&#91;side&#93; &amp; adjacent != 0 &amp;&amp; pawns&#91;side&#93; &amp; adjacent &amp; support&#95;rows == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 259 | <code>                let mut penalty = BACKWARD&#95;PAWN;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 260 | <code>                if pawns&#91;enemy&#93; &amp; file&#95;mask(file) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 261 | <code>                    penalty += BACKWARD&#95;OPEN&#95;FILE;</code> | Update the named state using the expression and assignment operator shown. |
| 262 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 263 | <code>                entry.score -= sign &#42; penalty;</code> | Update the named state using the expression and assignment operator shown. |
| 264 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 265 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 266 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 267 | <code>    entry</code> | Evaluate or continue this expression in pawn&#95;structure(); a final expression without a semicolon supplies its block&#x27;s value. |
| 268 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 269 | <code></code> | Blank line separating related declarations or steps. |
| 270 | <code>/// Return the pawn-structure entry for these pawns, scoring them only on a miss.</code> | Source explanation: Return the pawn-structure entry for these pawns, scoring them only on a miss. |
| 271 | <code>fn probe&#95;pawns(pawns: &amp;&#91;u64; 2&#93;) -&gt; PawnEntry {</code> | Declare probe&#95;pawns(); its parameters and return type define the interface. |
| 272 | <code>    let mixed =</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 273 | <code>        pawns&#91;0&#93;.wrapping&#95;mul(0x9E37&#95;79B9&#95;7F4A&#95;7C15) ^ pawns&#91;1&#93;.wrapping&#95;mul(0xC2B2&#95;AE3D&#95;27D4&#95;EB4F);</code> | Evaluate or continue this expression in probe&#95;pawns(); a final expression without a semicolon supplies its block&#x27;s value. |
| 274 | <code>    let index = (mixed &gt;&gt; (64 - PAWN&#95;CACHE&#95;BITS)) as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 275 | <code>    PAWN&#95;CACHE.with(&#124;table&#124; {</code> | Evaluate or continue this expression in probe&#95;pawns(); a final expression without a semicolon supplies its block&#x27;s value. |
| 276 | <code>        let mut table = table.borrow&#95;mut();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 277 | <code>        if table&#91;index&#93;.pawns != &#42;pawns {</code> | Test the condition and execute this branch only when it matches. |
| 278 | <code>            table&#91;index&#93; = pawn&#95;structure(pawns);</code> | Update the named state using the expression and assignment operator shown. |
| 279 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 280 | <code>        table&#91;index&#93;</code> | Evaluate or continue this expression in probe&#95;pawns(); a final expression without a semicolon supplies its block&#x27;s value. |
| 281 | <code>    })</code> | Evaluate or continue this expression in probe&#95;pawns(); a final expression without a semicolon supplies its block&#x27;s value. |
| 282 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 283 | <code></code> | Blank line separating related declarations or steps. |
| 284 | <code>/// Score central holes and knight outposts from White&#x27;s side.</code> | Source explanation: Score central holes and knight outposts from White&#x27;s side. |
| 285 | <code>fn positional&#95;terms(position: &amp;Position, pawns: &amp;&#91;u64; 2&#93;, attacks: &amp;&#91;u64; 2&#93;) -&gt; i32 {</code> | Declare positional&#95;terms(); its parameters and return type define the interface. |
| 286 | <code>    let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 287 | <code>    let knights = position.by&#95;kind&#91;KNIGHT as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 288 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 289 | <code>        let enemy = 1 - side;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 290 | <code>        let sign = SIGNS&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 291 | <code>        if knights &amp; position.by&#95;side&#91;enemy&#93; != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 292 | <code>            // Files c to f of this side&#x27;s third and fourth ranks: rows 5 and 4 for</code> | Source explanation: Files c to f of this side&#x27;s third and fourth ranks: rows 5 and 4 for |
| 293 | <code>            // White, rows 2 and 3 for Black. One mask keeps the empty squares there</code> | Source explanation: White, rows 2 and 3 for Black. One mask keeps the empty squares there |
| 294 | <code>            // that an enemy pawn attacks, so the loop visits only those.</code> | Source explanation: that an enemy pawn attacks, so the loop visits only those. |
| 295 | <code>            let zone: u64 = if side == 0 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 296 | <code>                0x0000&#95;3C3C&#95;0000&#95;0000</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 297 | <code>            } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 298 | <code>                0x0000&#95;0000&#95;3C3C&#95;0000</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 299 | <code>            };</code> | Close the preceding block, expression, call, or collection. |
| 300 | <code>            let mut holes = zone &amp; !position.occupied() &amp; attacks&#91;enemy&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 301 | <code>            while holes != 0 {</code> | Repeat this block while its condition remains true. |
| 302 | <code>                let square = holes.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 303 | <code>                holes &amp;= holes - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 304 | <code>                if !pawn&#95;can&#95;challenge(pawns&#91;side&#93;, side, square) {</code> | Test the condition and execute this branch only when it matches. |
| 305 | <code>                    score -= sign &#42; CENTRAL&#95;HOLE;</code> | Update the named state using the expression and assignment operator shown. |
| 306 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 307 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 308 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 309 | <code>        let mut left = knights &amp; position.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 310 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 311 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 312 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 313 | <code>            let view&#95;row = if side == 0 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 314 | <code>                square / 8</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 315 | <code>            } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 316 | <code>                7 - square / 8</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 317 | <code>            };</code> | Close the preceding block, expression, call, or collection. |
| 318 | <code>            if (2..=4).contains(&amp;view&#95;row)</code> | Test the condition and execute this branch only when it matches. |
| 319 | <code>                &amp;&amp; (1..=6).contains(&amp;(square % 8))</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 320 | <code>                &amp;&amp; !pawn&#95;can&#95;challenge(pawns&#91;enemy&#93;, enemy, square)</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 321 | <code>            {</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 322 | <code>                let mut bonus = KNIGHT&#95;OUTPOST;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 323 | <code>                if attacks&#91;side&#93; &amp; (1&#95;u64 &lt;&lt; square) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 324 | <code>                    bonus += SUPPORTED&#95;OUTPOST;</code> | Update the named state using the expression and assignment operator shown. |
| 325 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 326 | <code>                score += sign &#42; bonus;</code> | Update the named state using the expression and assignment operator shown. |
| 327 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 328 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 329 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 330 | <code>    score</code> | Evaluate or continue this expression in positional&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 331 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 332 | <code></code> | Blank line separating related declarations or steps. |
| 333 | <code>/// Score nearby pawn cover, tapering its value as pieces leave the board.</code> | Source explanation: Score nearby pawn cover, tapering its value as pieces leave the board. |
| 334 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 335 | <code>fn king&#95;safety(own&#95;pawns: u64, counts: &amp;&#91;i32; 10&#93;, king: i32, side: usize, phase: i32) -&gt; i32 {</code> | Declare king&#95;safety(); its parameters and return type define the interface. |
| 336 | <code>    let row = king / 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 337 | <code>    let view&#95;row = if side == 0 { row } else { 7 - row };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 338 | <code>    if view&#95;row &lt; 5 {</code> | Test the condition and execute this branch only when it matches. |
| 339 | <code>        return 0; // An advanced king uses its piece-square table</code> | Leave the current function with the displayed result. |
| 340 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 341 | <code>    let col = king % 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 342 | <code>    let forward = if side == 0 { -8 } else { 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 343 | <code>    let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 344 | <code>    for c in (col - 1).max(0)..(col + 2).min(8) {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 345 | <code>        if own&#95;pawns &amp; (1&#95;u64 &lt;&lt; (king + forward + c - col)) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 346 | <code>            score += SHIELD&#95;PAWN;</code> | Update the named state using the expression and assignment operator shown. |
| 347 | <code>        } else if own&#95;pawns &amp; (1&#95;u64 &lt;&lt; (king + 2 &#42; forward + c - col)) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 348 | <code>            score += SHIELD&#95;PAWN / 2;</code> | Update the named state using the expression and assignment operator shown. |
| 349 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 350 | <code>        if counts&#91;(c + 1) as usize&#93; == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 351 | <code>            score -= OPEN&#95;KING&#95;FILE;</code> | Update the named state using the expression and assignment operator shown. |
| 352 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 353 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 354 | <code>    (score &#42; phase).div&#95;euclid(24)</code> | Evaluate or continue this expression in king&#95;safety(); a final expression without a semicolon supplies its block&#x27;s value. |
| 355 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 356 | <code></code> | Blank line separating related declarations or steps. |
| 357 | <code>/// Score the pawn race, the rooks that use the pawns&#x27; files, and the pawn shield of</code> | Source explanation: Score the pawn race, the rooks that use the pawns&#x27; files, and the pawn shield of |
| 358 | <code>/// each king, from White&#x27;s side. These terms add the kings, rooks, phase, and side to</code> | Source explanation: each king, from White&#x27;s side. These terms add the kings, rooks, phase, and side to |
| 359 | <code>/// move to the cached pawn structure.</code> | Source explanation: move to the cached pawn structure. |
| 360 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 361 | <code>fn pawn&#95;terms(</code> | Declare pawn&#95;terms(); its parameters and return type define the interface. |
| 362 | <code>    entry: &amp;PawnEntry,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 363 | <code>    rooks: &amp;&#91;u64; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 364 | <code>    kings: &amp;&#91;i32; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 365 | <code>    phase: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 366 | <code>    white: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 367 | <code>) -&gt; i32 {</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 368 | <code>    let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 369 | <code>    let counts = &amp;entry.counts;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 370 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 371 | <code>        let sign = SIGNS&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 372 | <code>        let enemy = 1 - side;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 373 | <code>        // The pawn race: with no pieces left, a passed pawn whose promotion square the</code> | Source explanation: The pawn race: with no pieces left, a passed pawn whose promotion square the |
| 374 | <code>        // enemy king cannot reach (the rule of the square) becomes a queen</code> | Source explanation: enemy king cannot reach (the rule of the square) becomes a queen |
| 375 | <code>        let mut left = if phase == 0 { entry.passed&#91;side&#93; } else { 0 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 376 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 377 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 378 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 379 | <code>            let row = (square / 8) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 380 | <code>            let col = square % 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 381 | <code>            let steps = if side == 0 { row } else { 7 - row }; // Moves to promotion</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 382 | <code>            let king = kings&#91;enemy&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 383 | <code>            let mut king&#95;steps = (king / 8 - 7 &#42; side as i32)</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 384 | <code>                .abs()</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 385 | <code>                .max((king % 8 - col as i32).abs());</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 386 | <code>            if white != (side == 0) {</code> | Test the condition and execute this branch only when it matches. |
| 387 | <code>                king&#95;steps -= 1; // The enemy king moves first</code> | Update the named state using the expression and assignment operator shown. |
| 388 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 389 | <code>            if king&#95;steps &gt; steps.min(5) {</code> | Test the condition and execute this branch only when it matches. |
| 390 | <code>                score += sign &#42; UNSTOPPABLE&#95;PAWN;</code> | Update the named state using the expression and assignment operator shown. |
| 391 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 392 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 393 | <code>        let mut left = rooks&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 394 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 395 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 396 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 397 | <code>            let entry&#95;col = square % 8 + 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 398 | <code>            if counts&#91;side&#93;&#91;entry&#95;col&#93; == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 399 | <code>                let open&#95;file = counts&#91;enemy&#93;&#91;entry&#95;col&#93; == 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 400 | <code>                score += sign</code> | Update the named state using the expression and assignment operator shown. |
| 401 | <code>                    &#42; if open&#95;file {</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 402 | <code>                        ROOK&#95;OPEN&#95;FILE</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 403 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 404 | <code>                        ROOK&#95;HALF&#95;OPEN&#95;FILE</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 405 | <code>                    };</code> | Close the preceding block, expression, call, or collection. |
| 406 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 407 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 408 | <code>        score += sign &#42; king&#95;safety(entry.pawns&#91;side&#93;, &amp;counts&#91;side&#93;, kings&#91;side&#93;, side, phase);</code> | Update the named state using the expression and assignment operator shown. |
| 409 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 410 | <code>    score</code> | Evaluate or continue this expression in pawn&#95;terms(); a final expression without a semicolon supplies its block&#x27;s value. |
| 411 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 412 | <code></code> | Blank line separating related declarations or steps. |
| 413 | <code>/// In an endgame where one side is ahead, reward pushing the losing king to the edge and</code> | Source explanation: In an endgame where one side is ahead, reward pushing the losing king to the edge and |
| 414 | <code>/// bringing the winning king close, from White&#x27;s side.</code> | Source explanation: bringing the winning king close, from White&#x27;s side. |
| 415 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 416 | <code>fn mating&#95;bonus(material: i32, kings: &amp;&#91;i32; 2&#93;, phase: i32) -&gt; i32 {</code> | Declare mating&#95;bonus(); its parameters and return type define the interface. |
| 417 | <code>    if phase &gt; 8 &#124;&#124; material.abs() &lt; 400 {</code> | Test the condition and execute this branch only when it matches. |
| 418 | <code>        return 0;</code> | Leave the current function with the displayed result. |
| 419 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 420 | <code>    let winner = if material &gt; 0 { 0 } else { 1 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 421 | <code>    let loser&#95;row = kings&#91;1 - winner&#93; / 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 422 | <code>    let loser&#95;col = kings&#91;1 - winner&#93; % 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 423 | <code>    // 0 in the center, 6 in a corner</code> | Source explanation: 0 in the center, 6 in a corner |
| 424 | <code>    let edge = (3 - loser&#95;row).max(loser&#95;row - 4) + (3 - loser&#95;col).max(loser&#95;col - 4);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 425 | <code>    let distance = (kings&#91;0&#93; / 8 - kings&#91;1&#93; / 8)</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 426 | <code>        .abs()</code> | Evaluate or continue this expression in mating&#95;bonus(); a final expression without a semicolon supplies its block&#x27;s value. |
| 427 | <code>        .max((kings&#91;0&#93; % 8 - kings&#91;1&#93; % 8).abs());</code> | Evaluate or continue this expression in mating&#95;bonus(); a final expression without a semicolon supplies its block&#x27;s value. |
| 428 | <code>    let bonus = 10 &#42; edge + 5 &#42; (7 - distance);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 429 | <code>    if winner == 0 { bonus } else { -bonus }</code> | Test the condition and execute this branch only when it matches. |
| 430 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 431 | <code></code> | Blank line separating related declarations or steps. |
| 432 | <code>/// Return the score for the side to move: positive when it is ahead.</code> | Source explanation: Return the score for the side to move: positive when it is ahead. |
| 433 | <code>pub fn evaluate(position: &amp;Position) -&gt; i32 {</code> | Declare evaluate(); its parameters and return type define the interface. |
| 434 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 435 | <code>    let occupied = position.occupied();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 436 | <code>    let mut score = 0; // From White&#x27;s side</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 437 | <code>    let mut material = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 438 | <code>    let mut phase = 0; // 24 with every piece on the board, 0 with none left</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 439 | <code>    let mut kings = &#91;0&#95;i32; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 440 | <code>    let pawns = &#91;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 441 | <code>        position.by&#95;side&#91;0&#93; &amp; kinds&#91;PAWN as usize&#93;,</code> | Evaluate or continue this expression in evaluate(); a final expression without a semicolon supplies its block&#x27;s value. |
| 442 | <code>        position.by&#95;side&#91;1&#93; &amp; kinds&#91;PAWN as usize&#93;,</code> | Evaluate or continue this expression in evaluate(); a final expression without a semicolon supplies its block&#x27;s value. |
| 443 | <code>    &#93;;</code> | Close the preceding block, expression, call, or collection. |
| 444 | <code>    let entry = probe&#95;pawns(&amp;pawns);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 445 | <code>    let mut rooks = &#91;0&#95;u64; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 446 | <code>    let mut bishop&#95;count = &#91;0&#95;u32; 2&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 447 | <code></code> | Blank line separating related declarations or steps. |
| 448 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 449 | <code>        let sign = SIGNS&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 450 | <code>        let own = position.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 451 | <code>        // Flip the row for Black: Black&#x27;s a8 is White&#x27;s a1</code> | Source explanation: Flip the row for Black: Black&#x27;s a8 is White&#x27;s a1 |
| 452 | <code>        let flip = if side == 0 { 0 } else { 56 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 453 | <code>        let mut side&#95;score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 454 | <code>        let mut reach&#95;count = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 455 | <code></code> | Blank line separating related declarations or steps. |
| 456 | <code>        rooks&#91;side&#93; = own &amp; kinds&#91;ROOK as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 457 | <code>        kings&#91;side&#93; = (own &amp; kinds&#91;KING as usize&#93;).trailing&#95;zeros() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 458 | <code></code> | Blank line separating related declarations or steps. |
| 459 | <code>        let mut left = pawns&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 460 | <code>        material += sign &#42; 100 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 461 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 462 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 463 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 464 | <code>            side&#95;score += PAWN&#95;TABLE&#91;square ^ flip&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 465 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 466 | <code>        let mut left = own &amp; kinds&#91;KNIGHT as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 467 | <code>        phase += left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 468 | <code>        material += sign &#42; 300 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 469 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 470 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 471 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 472 | <code>            side&#95;score += KNIGHT&#95;TABLE&#91;square ^ flip&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 473 | <code>            reach&#95;count += (KNIGHT&#95;ATTACKS&#91;square&#93; &amp; !own).count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 474 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 475 | <code>        let mut left = own &amp; kinds&#91;BISHOP as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 476 | <code>        bishop&#95;count&#91;side&#93; = left.count&#95;ones();</code> | Update the named state using the expression and assignment operator shown. |
| 477 | <code>        phase += left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 478 | <code>        material += sign &#42; 300 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 479 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 480 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 481 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 482 | <code>            side&#95;score += BISHOP&#95;TABLE&#91;square ^ flip&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 483 | <code>            reach&#95;count += (bishop&#95;attacks(square, occupied) &amp; !own).count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 484 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 485 | <code>        let mut left = rooks&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 486 | <code>        phase += 2 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 487 | <code>        material += sign &#42; 500 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 488 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 489 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 490 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 491 | <code>            side&#95;score += ROOK&#95;TABLE&#91;square ^ flip&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 492 | <code>            reach&#95;count += (rook&#95;attacks(square, occupied) &amp; !own).count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 493 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 494 | <code>        let mut left = own &amp; kinds&#91;QUEEN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 495 | <code>        phase += 4 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 496 | <code>        material += sign &#42; 900 &#42; left.count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 497 | <code>        while left != 0 {</code> | Repeat this block while its condition remains true. |
| 498 | <code>            let square = left.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 499 | <code>            left &amp;= left - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 500 | <code>            let reach = rook&#95;attacks(square, occupied) &#124; bishop&#95;attacks(square, occupied);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 501 | <code>            reach&#95;count += (reach &amp; !own).count&#95;ones() as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 502 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 503 | <code>        score += sign &#42; (side&#95;score + MOBILITY&#95;BONUS &#42; reach&#95;count);</code> | Update the named state using the expression and assignment operator shown. |
| 504 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 505 | <code></code> | Blank line separating related declarations or steps. |
| 506 | <code>    // Insufficient material: a lone knight or bishop cannot mate</code> | Source explanation: Insufficient material: a lone knight or bishop cannot mate |
| 507 | <code>    if phase &lt;= 1 &amp;&amp; pawns&#91;0&#93; == 0 &amp;&amp; pawns&#91;1&#93; == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 508 | <code>        return 0;</code> | Leave the current function with the displayed result. |
| 509 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 510 | <code>    let phase = phase.min(24);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 511 | <code>    for side in 0..2 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 512 | <code>        let flip = if side == 0 { 0 } else { 56 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 513 | <code>        let view = kings&#91;side&#93; as usize ^ flip;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 514 | <code>        let taper = KING&#95;MIDDLE&#95;TABLE&#91;view&#93; &#42; phase + KING&#95;END&#95;TABLE&#91;view&#93; &#42; (24 - phase);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 515 | <code>        score += (SIGNS&#91;side&#93; &#42; taper).div&#95;euclid(24);</code> | Update the named state using the expression and assignment operator shown. |
| 516 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 517 | <code>    if bishop&#95;count&#91;0&#93; &gt;= 2 {</code> | Test the condition and execute this branch only when it matches. |
| 518 | <code>        score += BISHOP&#95;PAIR;</code> | Update the named state using the expression and assignment operator shown. |
| 519 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 520 | <code>    if bishop&#95;count&#91;1&#93; &gt;= 2 {</code> | Test the condition and execute this branch only when it matches. |
| 521 | <code>        score -= BISHOP&#95;PAIR;</code> | Update the named state using the expression and assignment operator shown. |
| 522 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 523 | <code>    score += material + entry.score;</code> | Update the named state using the expression and assignment operator shown. |
| 524 | <code>    score += pawn&#95;terms(&amp;entry, &amp;rooks, &amp;kings, phase, position.white);</code> | Update the named state using the expression and assignment operator shown. |
| 525 | <code>    score += mating&#95;bonus(material, &amp;kings, phase);</code> | Update the named state using the expression and assignment operator shown. |
| 526 | <code>    score += positional&#95;terms(position, &amp;pawns, &amp;entry.attacks);</code> | Update the named state using the expression and assignment operator shown. |
| 527 | <code>    if position.white { score } else { -score }</code> | Test the condition and execute this branch only when it matches. |
| 528 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### exchange.rs

Estimate a sequence of captures on one square for move ordering and pruning.

[Open source](src/exchange.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Static exchange evaluation (SEE): play out every capture on one square, cheapest</code> | Source explanation: Static exchange evaluation (SEE): play out every capture on one square, cheapest |
| 2 | <code>//! attacker first, and return what the first capture wins or loses.</code> | Source explanation: attacker first, and return what the first capture wins or loses. |
| 3 | <code></code> | Blank line separating related declarations or steps. |
| 4 | <code>use crate::attacks::{KING&#95;ATTACKS, KNIGHT&#95;ATTACKS, PAWN&#95;ATTACKS, bishop&#95;attacks, rook&#95;attacks};</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code>use crate::board::{BISHOP, EMPTY, KING, KNIGHT, Move, PAWN, QUEEN, ROOK, WHITE};</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code>use crate::board::{move&#95;start, move&#95;target};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use crate::evaluation::PIECE&#95;VALUES;</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>/// The board during the exchange, with only what the exchange needs.</code> | Source explanation: The board during the exchange, with only what the exchange needs. |
| 10 | <code>struct ExchangeBoard {</code> | Declare the struct ExchangeBoard used by this module. |
| 11 | <code>    board: &#91;u8; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 12 | <code>    by&#95;kind: &#91;u64; 7&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 13 | <code>    by&#95;side: &#91;u64; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 14 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 15 | <code></code> | Blank line separating related declarations or steps. |
| 16 | <code>impl ExchangeBoard {</code> | Begin the implementation of methods or a trait for the named type. |
| 17 | <code>    /// Lift the piece off the square.</code> | Source explanation: Lift the piece off the square. |
| 18 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 19 | <code>    fn remove(&amp;mut self, square: usize) {</code> | Declare remove(); its parameters and return type define the interface. |
| 20 | <code>        let piece = self.board&#91;square&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 21 | <code>        let bit = 1&#95;u64 &lt;&lt; square;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 22 | <code>        self.board&#91;square&#93; = EMPTY;</code> | Update the named state using the expression and assignment operator shown. |
| 23 | <code>        self.by&#95;kind&#91;(piece &amp; 7) as usize&#93; &amp;= !bit;</code> | Evaluate or continue this expression in remove(); a final expression without a semicolon supplies its block&#x27;s value. |
| 24 | <code>        self.by&#95;side&#91;usize::from(piece &lt; WHITE)&#93; &amp;= !bit;</code> | Evaluate or continue this expression in remove(); a final expression without a semicolon supplies its block&#x27;s value. |
| 25 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 26 | <code></code> | Blank line separating related declarations or steps. |
| 27 | <code>    /// Move the piece on start to the target square, capturing what stands there.</code> | Source explanation: Move the piece on start to the target square, capturing what stands there. |
| 28 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 29 | <code>    fn capture(&amp;mut self, start: usize, target: usize) {</code> | Declare capture(); its parameters and return type define the interface. |
| 30 | <code>        let piece = self.board&#91;start&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 31 | <code>        let bit = 1&#95;u64 &lt;&lt; target;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 32 | <code>        self.remove(target);</code> | Evaluate or continue this expression in capture(); a final expression without a semicolon supplies its block&#x27;s value. |
| 33 | <code>        self.remove(start);</code> | Evaluate or continue this expression in capture(); a final expression without a semicolon supplies its block&#x27;s value. |
| 34 | <code>        self.board&#91;target&#93; = piece;</code> | Update the named state using the expression and assignment operator shown. |
| 35 | <code>        self.by&#95;kind&#91;(piece &amp; 7) as usize&#93; &#124;= bit;</code> | Evaluate or continue this expression in capture(); a final expression without a semicolon supplies its block&#x27;s value. |
| 36 | <code>        self.by&#95;side&#91;usize::from(piece &lt; WHITE)&#93; &#124;= bit;</code> | Evaluate or continue this expression in capture(); a final expression without a semicolon supplies its block&#x27;s value. |
| 37 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 38 | <code></code> | Blank line separating related declarations or steps. |
| 39 | <code>    /// Return the square of the cheapest piece that attacks the square, or None. A</code> | Source explanation: Return the square of the cheapest piece that attacks the square, or None. A |
| 40 | <code>    /// knight and a bishop are worth the same, and the lower square number goes first.</code> | Source explanation: knight and a bishop are worth the same, and the lower square number goes first. |
| 41 | <code>    #&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 42 | <code>    fn cheapest&#95;attacker(&amp;self, square: usize, by&#95;white: bool) -&gt; Option&lt;usize&gt; {</code> | Declare cheapest&#95;attacker(); its parameters and return type define the interface. |
| 43 | <code>        let side = usize::from(!by&#95;white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 44 | <code>        let own = self.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 45 | <code>        let kinds = &amp;self.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 46 | <code>        let occupied = self.by&#95;side&#91;0&#93; &#124; self.by&#95;side&#91;1&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 47 | <code>        let found = PAWN&#95;ATTACKS&#91;1 - side&#93;&#91;square&#93; &amp; own &amp; kinds&#91;PAWN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 48 | <code>        if found != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 49 | <code>            return Some(found.trailing&#95;zeros() as usize);</code> | Leave the current function with the displayed result. |
| 50 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 51 | <code>        let bishop&#95;lines = bishop&#95;attacks(square, occupied);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 52 | <code>        let found = own</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 53 | <code>            &amp; ((KNIGHT&#95;ATTACKS&#91;square&#93; &amp; kinds&#91;KNIGHT as usize&#93;)</code> | Evaluate or continue this expression in cheapest&#95;attacker(); a final expression without a semicolon supplies its block&#x27;s value. |
| 54 | <code>                &#124; (bishop&#95;lines &amp; kinds&#91;BISHOP as usize&#93;));</code> | Evaluate or continue this expression in cheapest&#95;attacker(); a final expression without a semicolon supplies its block&#x27;s value. |
| 55 | <code>        if found != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 56 | <code>            return Some(found.trailing&#95;zeros() as usize);</code> | Leave the current function with the displayed result. |
| 57 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 58 | <code>        let rook&#95;lines = rook&#95;attacks(square, occupied);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 59 | <code>        let found = own &amp; rook&#95;lines &amp; kinds&#91;ROOK as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 60 | <code>        if found != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 61 | <code>            return Some(found.trailing&#95;zeros() as usize);</code> | Leave the current function with the displayed result. |
| 62 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 63 | <code>        let found = own &amp; (rook&#95;lines &#124; bishop&#95;lines) &amp; kinds&#91;QUEEN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 64 | <code>        if found != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 65 | <code>            return Some(found.trailing&#95;zeros() as usize);</code> | Leave the current function with the displayed result. |
| 66 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 67 | <code>        let found = own &amp; KING&#95;ATTACKS&#91;square&#93; &amp; kinds&#91;KING as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 68 | <code>        if found != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 69 | <code>            return Some(found.trailing&#95;zeros() as usize);</code> | Leave the current function with the displayed result. |
| 70 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 71 | <code>        None</code> | Evaluate or continue this expression in cheapest&#95;attacker(); a final expression without a semicolon supplies its block&#x27;s value. |
| 72 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 73 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code></code> | Blank line separating related declarations or steps. |
| 75 | <code>const KING&#95;VALUE: i32 = 2000; // The king captures last: losing it ends the game</code> | Define KING&#95;VALUE, including its explicit type and initial value. |
| 76 | <code></code> | Blank line separating related declarations or steps. |
| 77 | <code>/// Return the material the capture wins when both sides keep recapturing.</code> | Source explanation: Return the material the capture wins when both sides keep recapturing. |
| 78 | <code>pub fn exchange&#95;score(board: &amp;&#91;u8; 64&#93;, by&#95;kind: &amp;&#91;u64; 7&#93;, by&#95;side: &amp;&#91;u64; 2&#93;, mv: Move) -&gt; i32 {</code> | Declare exchange&#95;score(); its parameters and return type define the interface. |
| 79 | <code>    let start = move&#95;start(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 80 | <code>    let target = move&#95;target(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 81 | <code>    let mut exchange = ExchangeBoard {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 82 | <code>        board: &#42;board,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 83 | <code>        by&#95;kind: &#42;by&#95;kind,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 84 | <code>        by&#95;side: &#42;by&#95;side,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 85 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 86 | <code>    // gains&#91;i&#93; is what the side making capture i has won after it</code> | Source explanation: gains&#91;i&#93; is what the side making capture i has won after it |
| 87 | <code>    let mut gains = &#91;0&#95;i32; 40&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 88 | <code>    let mut count = 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 89 | <code>    gains&#91;0&#93; = PIECE&#95;VALUES&#91;(exchange.board&#91;target&#93; &amp; 7) as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 90 | <code>    let mut white = exchange.board&#91;start&#93; &gt; WHITE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 91 | <code>    if exchange.board&#91;start&#93; &amp; 7 == PAWN &amp;&amp; exchange.board&#91;target&#93; == EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 92 | <code>        // En passant removes the pawn behind the empty destination.</code> | Source explanation: En passant removes the pawn behind the empty destination. |
| 93 | <code>        gains&#91;0&#93; = PIECE&#95;VALUES&#91;PAWN as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 94 | <code>        exchange.remove(if white { target + 8 } else { target - 8 });</code> | Evaluate or continue this expression in exchange&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 95 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code>    exchange.capture(start, target);</code> | Evaluate or continue this expression in exchange&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 97 | <code>    let mut attacker = exchange.cheapest&#95;attacker(target, !white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 98 | <code>    while let Some(from) = attacker {</code> | Repeat this block while its condition remains true. |
| 99 | <code>        // The king may not capture onto a defended square</code> | Source explanation: The king may not capture onto a defended square |
| 100 | <code>        if exchange.board&#91;target&#93; &amp; 7 == KING {</code> | Test the condition and execute this branch only when it matches. |
| 101 | <code>            if count == 1 {</code> | Test the condition and execute this branch only when it matches. |
| 102 | <code>                return -KING&#95;VALUE;</code> | Leave the current function with the displayed result. |
| 103 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 104 | <code>            count -= 1;</code> | Update the named state using the expression and assignment operator shown. |
| 105 | <code>            break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 106 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 107 | <code>        gains&#91;count&#93; = PIECE&#95;VALUES&#91;(exchange.board&#91;target&#93; &amp; 7) as usize&#93; - gains&#91;count - 1&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 108 | <code>        count += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 109 | <code>        exchange.capture(from, target);</code> | Evaluate or continue this expression in exchange&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 110 | <code>        white = !white;</code> | Update the named state using the expression and assignment operator shown. |
| 111 | <code>        attacker = exchange.cheapest&#95;attacker(target, !white);</code> | Update the named state using the expression and assignment operator shown. |
| 112 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 113 | <code>    // Work back from the last capture: each side may stop capturing</code> | Source explanation: Work back from the last capture: each side may stop capturing |
| 114 | <code>    for i in (1..count).rev() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 115 | <code>        gains&#91;i - 1&#93; = -(-gains&#91;i - 1&#93;).max(gains&#91;i&#93;);</code> | Evaluate or continue this expression in exchange&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 116 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 117 | <code>    gains&#91;0&#93;</code> | Evaluate or continue this expression in exchange&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 118 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### main.rs

Read UCI commands, maintain game state, choose legal root moves, and report results.

[Open source](src/main.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Talk to a chess GUI such as Lucas Chess through the Universal Chess Interface (UCI).</code> | Source explanation: Talk to a chess GUI such as Lucas Chess through the Universal Chess Interface (UCI). |
| 2 | <code>//! The GUI sends one command per line, and the engine answers each one. Besides what</code> | Source explanation: The GUI sends one command per line, and the engine answers each one. Besides what |
| 3 | <code>//! Lucas Chess sends, &quot;position fen&quot;, &quot;go depth&quot;, &quot;go perft&quot;, and &quot;eval&quot; serve the</code> | Source explanation: Lucas Chess sends, &quot;position fen&quot;, &quot;go depth&quot;, &quot;go perft&quot;, and &quot;eval&quot; serve the |
| 4 | <code>//! workshop designer&#x27;s check that this engine matches Remus5.</code> | Source explanation: workshop designer&#x27;s check that this engine matches Remus5. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>mod attacks;</code> | Include a sibling Rust module in this program. |
| 7 | <code>mod board;</code> | Include a sibling Rust module in this program. |
| 8 | <code>mod diagnostics;</code> | Include a sibling Rust module in this program. |
| 9 | <code>mod evaluation;</code> | Include a sibling Rust module in this program. |
| 10 | <code>mod exchange;</code> | Include a sibling Rust module in this program. |
| 11 | <code>mod make&#95;move;</code> | Include a sibling Rust module in this program. |
| 12 | <code>mod move&#95;generation;</code> | Include a sibling Rust module in this program. |
| 13 | <code>mod opening&#95;book;</code> | Include a sibling Rust module in this program. |
| 14 | <code>mod search;</code> | Include a sibling Rust module in this program. |
| 15 | <code>mod search&#95;control;</code> | Include a sibling Rust module in this program. |
| 16 | <code>mod table&#95;metrics;</code> | Include a sibling Rust module in this program. |
| 17 | <code>mod tablebase;</code> | Include a sibling Rust module in this program. |
| 18 | <code>mod transposition&#95;table;</code> | Include a sibling Rust module in this program. |
| 19 | <code></code> | Blank line separating related declarations or steps. |
| 20 | <code>use std::io::Write;</code> | Bring the named items into scope; no chess search runs here. |
| 21 | <code>use std::time::Instant;</code> | Bring the named items into scope; no chess search runs here. |
| 22 | <code></code> | Blank line separating related declarations or steps. |
| 23 | <code>use attacks::in&#95;check;</code> | Bring the named items into scope; no chess search runs here. |
| 24 | <code>use board::{Move, NO&#95;MOVE, Position, move&#95;text, new&#95;move, parse&#95;square};</code> | Bring the named items into scope; no chess search runs here. |
| 25 | <code>use evaluation::evaluate;</code> | Bring the named items into scope; no chess search runs here. |
| 26 | <code>use make&#95;move::make&#95;move;</code> | Bring the named items into scope; no chess search runs here. |
| 27 | <code>use move&#95;generation::{MoveList, generate&#95;moves};</code> | Bring the named items into scope; no chess search runs here. |
| 28 | <code>use opening&#95;book::{BookLine, book&#95;moves, load&#95;book};</code> | Bring the named items into scope; no chess search runs here. |
| 29 | <code>use search::Search;</code> | Bring the named items into scope; no chess search runs here. |
| 30 | <code>use search&#95;control::{Mode, PonderCredit};</code> | Bring the named items into scope; no chess search runs here. |
| 31 | <code></code> | Blank line separating related declarations or steps. |
| 32 | <code>const HIT&#95;GAP: f64 = 2.0; // Maximum seconds between a stopped ponder and its matching go</code> | Define HIT&#95;GAP, including its explicit type and initial value. |
| 33 | <code></code> | Blank line separating related declarations or steps. |
| 34 | <code>struct Pondered {</code> | Declare the struct Pondered used by this module. |
| 35 | <code>    position&#95;words: Vec&lt;String&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 36 | <code>    credit: PonderCredit,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 37 | <code>    ended: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 38 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 39 | <code></code> | Blank line separating related declarations or steps. |
| 40 | <code>const STACK&#95;BYTES: usize = 64 &#42; 1024 &#42; 1024; // Room for the deepest search</code> | Define STACK&#95;BYTES, including its explicit type and initial value. |
| 41 | <code></code> | Blank line separating related declarations or steps. |
| 42 | <code>/// Return the number after a word of &quot;go&quot;, such as wtime, or 0.</code> | Source explanation: Return the number after a word of &quot;go&quot;, such as wtime, or 0. |
| 43 | <code>fn read&#95;number(words: &amp;&#91;&amp;str&#93;, name: &amp;str) -&gt; i64 {</code> | Declare read&#95;number(); its parameters and return type define the interface. |
| 44 | <code>    for i in 0..words.len().saturating&#95;sub(1) {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 45 | <code>        if words&#91;i&#93; == name {</code> | Test the condition and execute this branch only when it matches. |
| 46 | <code>            return words&#91;i + 1&#93;.parse().unwrap&#95;or(0);</code> | Leave the current function with the displayed result. |
| 47 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 48 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 49 | <code>    0</code> | Evaluate or continue this expression in read&#95;number(); a final expression without a semicolon supplies its block&#x27;s value. |
| 50 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 51 | <code></code> | Blank line separating related declarations or steps. |
| 52 | <code>/// Return the move that UCI text such as &quot;e7e8q&quot; names.</code> | Source explanation: Return the move that UCI text such as &quot;e7e8q&quot; names. |
| 53 | <code>fn parse&#95;move(text: &amp;str) -&gt; Move {</code> | Declare parse&#95;move(); its parameters and return type define the interface. |
| 54 | <code>    let promotion = text</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 55 | <code>        .chars()</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 56 | <code>        .nth(4)</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>        .and&#95;then(&#124;letter&#124; &quot;.pnbrqk&quot;.find(letter))</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>        .unwrap&#95;or(0) as u8;</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 59 | <code>    new&#95;move(</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 60 | <code>        parse&#95;square(&amp;text&#91;0..2&#93;),</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 61 | <code>        parse&#95;square(&amp;text&#91;2..4&#93;),</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 62 | <code>        promotion,</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 63 | <code>    )</code> | Close the preceding block, expression, call, or collection. |
| 64 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 65 | <code></code> | Blank line separating related declarations or steps. |
| 66 | <code>/// Return a legal move from the opening book, or NO&#95;MOVE.</code> | Source explanation: Return a legal move from the opening book, or NO&#95;MOVE. |
| 67 | <code>fn legal&#95;book&#95;move(book: &amp;&#91;BookLine&#93;, position: &amp;Position, played: &amp;&#91;&amp;str&#93;) -&gt; Move {</code> | Declare legal&#95;book&#95;move(); its parameters and return type define the interface. |
| 68 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 69 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in legal&#95;book&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 70 | <code>    for text in book&#95;moves(book, played, position.white) {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 71 | <code>        for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 72 | <code>            if move&#95;text(mv) == text &amp;&amp; !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 73 | <code>                return mv;</code> | Leave the current function with the displayed result. |
| 74 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 75 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 76 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 77 | <code>    NO&#95;MOVE</code> | Evaluate or continue this expression in legal&#95;book&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 78 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 79 | <code></code> | Blank line separating related declarations or steps. |
| 80 | <code>/// Count the leaf positions of the legal move tree.</code> | Source explanation: Count the leaf positions of the legal move tree. |
| 81 | <code>fn perft(position: &amp;Position, depth: u32) -&gt; u64 {</code> | Declare perft(); its parameters and return type define the interface. |
| 82 | <code>    if depth == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 83 | <code>        return 1;</code> | Leave the current function with the displayed result. |
| 84 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 85 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 86 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in perft(); a final expression without a semicolon supplies its block&#x27;s value. |
| 87 | <code>    let mut count = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 88 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 89 | <code>        let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 90 | <code>        if !in&#95;check(&amp;child, position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 91 | <code>            count += perft(&amp;child, depth - 1);</code> | Update the named state using the expression and assignment operator shown. |
| 92 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 93 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 94 | <code>    count</code> | Evaluate or continue this expression in perft(); a final expression without a semicolon supplies its block&#x27;s value. |
| 95 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code></code> | Blank line separating related declarations or steps. |
| 97 | <code>/// Return the preferred legal move, or a legal fallback after an immediate stop.</code> | Source explanation: Return the preferred legal move, or a legal fallback after an immediate stop. |
| 98 | <code>fn legal&#95;choice(position: &amp;Position, preferred: Move) -&gt; Move {</code> | Declare legal&#95;choice(); its parameters and return type define the interface. |
| 99 | <code>    let mut first = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 100 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 101 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in legal&#95;choice(); a final expression without a semicolon supplies its block&#x27;s value. |
| 102 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 103 | <code>        if !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 104 | <code>            if mv == preferred {</code> | Test the condition and execute this branch only when it matches. |
| 105 | <code>                return mv;</code> | Leave the current function with the displayed result. |
| 106 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 107 | <code>            if first == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 108 | <code>                first = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 109 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 110 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 111 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 112 | <code>    first</code> | Evaluate or continue this expression in legal&#95;choice(); a final expression without a semicolon supplies its block&#x27;s value. |
| 113 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 114 | <code></code> | Blank line separating related declarations or steps. |
| 115 | <code>fn run() {</code> | Declare run(); its parameters and return type define the interface. |
| 116 | <code>    let book = load&#95;book();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 117 | <code>    let mut tablebase = tablebase::Tablebase::new(tablebase::ENDPOINT);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 118 | <code>    let mut use&#95;tablebase = true;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 119 | <code>    let mut use&#95;ponder = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 120 | <code>    let mut ponder&#95;diagnostics = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 121 | <code>    let mut pondered: Option&lt;Pondered&gt; = None;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 122 | <code>    let mut position&#95;words = vec!&#91;&quot;position&quot;.to&#95;string(), &quot;startpos&quot;.to&#95;string()&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 123 | <code>    let mut search = Search::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 124 | <code>    let mut position = Position::start();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 125 | <code>    let mut played: Vec&lt;String&gt; = Vec::new(); // The moves of a game from the start</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 126 | <code>    let mut use&#95;book = true;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 127 | <code>    let mut game&#95;history: Vec&lt;u64&gt; = Vec::new(); // The keys of the positions before this one</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 128 | <code>    // The position before the last move, its history, and the last move: a ponder</code> | Source explanation: The position before the last move, its history, and the last move: a ponder |
| 129 | <code>    // request searches there, so every reply the opponent can choose is prepared</code> | Source explanation: request searches there, so every reply the opponent can choose is prepared |
| 130 | <code>    let mut before&#95;reply: Option&lt;(Position, Vec&lt;u64&gt;, Move)&gt; = None;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 131 | <code>    let mut out = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 132 | <code></code> | Blank line separating related declarations or steps. |
| 133 | <code>    loop {</code> | Repeat until an explicit break, return, or other control transfer ends the loop. |
| 134 | <code>        let line = search.control.next&#95;command();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 135 | <code>        let words: Vec&lt;&amp;str&gt; = line.split&#95;whitespace().collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 136 | <code>        if words.is&#95;empty() {</code> | Test the condition and execute this branch only when it matches. |
| 137 | <code>            continue;</code> | Skip the rest of this iteration and advance the loop. |
| 138 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 139 | <code>        match words&#91;0&#93; {</code> | Select an arm by matching the expression against the listed patterns. |
| 140 | <code>            &quot;uci&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 141 | <code>                let &#95; = writeln!(out, &quot;id name Remus6&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 142 | <code>                let &#95; = writeln!(out, &quot;option name LichessTablebase type check default true&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 143 | <code>                let &#95; = writeln!(out, &quot;option name Ponder type check default false&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 144 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 145 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 146 | <code>                    &quot;option name SearchDiagnostics type check default false&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 147 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 148 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 149 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>                    &quot;option name PonderDiagnostics type check default false&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 152 | <code>                let &#95; = writeln!(out, &quot;uciok&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 153 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 154 | <code>            &quot;setoption&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 155 | <code>                pondered = None;</code> | Update the named state using the expression and assignment operator shown. |
| 156 | <code>                if words.len() == 5 &amp;&amp; words&#91;1&#93; == &quot;name&quot; &amp;&amp; words&#91;3&#93; == &quot;value&quot; {</code> | Test the condition and execute this branch only when it matches. |
| 157 | <code>                    let enabled = words&#91;4&#93;.eq&#95;ignore&#95;ascii&#95;case(&quot;true&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 158 | <code>                    match words&#91;2&#93;.to&#95;ascii&#95;lowercase().as&#95;str() {</code> | Select an arm by matching the expression against the listed patterns. |
| 159 | <code>                        &quot;lichesstablebase&quot; =&gt; use&#95;tablebase = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 160 | <code>                        &quot;ponder&quot; =&gt; use&#95;ponder = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 161 | <code>                        &quot;ponderdiagnostics&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 162 | <code>                            ponder&#95;diagnostics = enabled;</code> | Update the named state using the expression and assignment operator shown. |
| 163 | <code>                            diagnostics::PONDER&#95;ENABLED</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 164 | <code>                                .store(enabled, std::sync::atomic::Ordering::Relaxed);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 165 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 166 | <code>                        &quot;searchdiagnostics&quot; =&gt; diagnostics::SEARCH&#95;ENABLED</code> | Handle this matching pattern with the expression or block on its right. |
| 167 | <code>                            .store(enabled, std::sync::atomic::Ordering::Relaxed),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 168 | <code>                        &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 169 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 170 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 171 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 172 | <code>            &quot;ucinewgame&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 173 | <code>                pondered = None;</code> | Update the named state using the expression and assignment operator shown. |
| 174 | <code>                position&#95;words = vec!&#91;&quot;position&quot;.to&#95;string(), &quot;startpos&quot;.to&#95;string()&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 175 | <code>                position = Position::start();</code> | Update the named state using the expression and assignment operator shown. |
| 176 | <code>                played.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 177 | <code>                game&#95;history.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 178 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 179 | <code>            &quot;isready&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 180 | <code>                let &#95; = writeln!(out, &quot;readyok&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 181 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>            &quot;position&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 183 | <code>                position&#95;words = words.iter().map(&#124;word&#124; (&#42;word).to&#95;string()).collect();</code> | Update the named state using the expression and assignment operator shown. |
| 184 | <code>                // &quot;position startpos moves e2e4 e7e5&quot; or &quot;position fen ... moves e2e4&quot;</code> | Source explanation: &quot;position startpos moves e2e4 e7e5&quot; or &quot;position fen ... moves e2e4&quot; |
| 185 | <code>                let moves&#95;at = words.iter().position(&#124;word&#124; &#42;word == &quot;moves&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 186 | <code>                use&#95;book = words.get(1) == Some(&amp;&quot;startpos&quot;);</code> | Update the named state using the expression and assignment operator shown. |
| 187 | <code>                position = if use&#95;book {</code> | Update the named state using the expression and assignment operator shown. |
| 188 | <code>                    Position::start()</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 189 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 190 | <code>                    Position::from&#95;fen(&amp;words&#91;2..moves&#95;at.unwrap&#95;or(words.len())&#93;)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 191 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 192 | <code>                played.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 193 | <code>                game&#95;history.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 194 | <code>                before&#95;reply = None;</code> | Update the named state using the expression and assignment operator shown. |
| 195 | <code>                if let Some(at) = moves&#95;at {</code> | Test the condition and execute this branch only when it matches. |
| 196 | <code>                    for text in &amp;words&#91;at + 1..&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 197 | <code>                        before&#95;reply = Some((position, game&#95;history.clone(), parse&#95;move(text)));</code> | Update the named state using the expression and assignment operator shown. |
| 198 | <code>                        game&#95;history.push(position.key);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 199 | <code>                        played.push((&#42;text).to&#95;string());</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 200 | <code>                        position = make&#95;move(&amp;position, parse&#95;move(text));</code> | Update the named state using the expression and assignment operator shown. |
| 201 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 202 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 203 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 204 | <code>            &quot;go&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 205 | <code>                let previous&#95;ponder = pondered.take();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 206 | <code>                if words.contains(&amp;&quot;perft&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 207 | <code>                    let count = perft(&amp;position, read&#95;number(&amp;words, &quot;perft&quot;) as u32);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 208 | <code>                    let &#95; = writeln!(out, &quot;perft {count}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 209 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 210 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 211 | <code>                let depth&#95;limit = if words.contains(&amp;&quot;depth&quot;) {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 212 | <code>                    Some(read&#95;number(&amp;words, &quot;depth&quot;) as i32)</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 213 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 214 | <code>                    None</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 215 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 216 | <code>                let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 217 | <code>                let clock&#95;left = read&#95;number(&amp;words, if white { &quot;wtime&quot; } else { &quot;btime&quot; }) as f64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 218 | <code>                let increment = read&#95;number(&amp;words, if white { &quot;winc&quot; } else { &quot;binc&quot; }) as f64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 219 | <code>                // Plan a thirtieth of the clock plus half the increment, and never more</code> | Source explanation: Plan a thirtieth of the clock plus half the increment, and never more |
| 220 | <code>                // than three times that or a fifth of the clock</code> | Source explanation: than three times that or a fifth of the clock |
| 221 | <code>                let mut seconds = 2.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 222 | <code>                let mut longest = 2.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 223 | <code>                if clock&#95;left &gt; 0.0 {</code> | Test the condition and execute this branch only when it matches. |
| 224 | <code>                    seconds = (clock&#95;left / 30.0 + increment / 2.0) / 1000.0;</code> | Update the named state using the expression and assignment operator shown. |
| 225 | <code>                    longest = (3.0 &#42; seconds).min(clock&#95;left / 5000.0);</code> | Update the named state using the expression and assignment operator shown. |
| 226 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 227 | <code>                if words.contains(&amp;&quot;movetime&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 228 | <code>                    seconds = read&#95;number(&amp;words, &quot;movetime&quot;) as f64 / 1000.0;</code> | Update the named state using the expression and assignment operator shown. |
| 229 | <code>                    longest = seconds;</code> | Update the named state using the expression and assignment operator shown. |
| 230 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 231 | <code>                let mode = if words.contains(&amp;&quot;ponder&quot;) {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 232 | <code>                    Mode::Ponder</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 233 | <code>                } else if words.contains(&amp;&quot;infinite&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 234 | <code>                    Mode::Infinite</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 235 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 236 | <code>                    Mode::Normal</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 237 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 238 | <code>                search.control.begin(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 239 | <code>                    mode,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 240 | <code>                    if depth&#95;limit.is&#95;some() {</code> | Test the condition and execute this branch only when it matches. |
| 241 | <code>                        f64::INFINITY</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 242 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 243 | <code>                        longest</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 244 | <code>                    },</code> | Close the preceding block, expression, call, or collection. |
| 245 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 246 | <code>                // A hit may spend extra time only from a clock with a minute in hand</code> | Source explanation: A hit may spend extra time only from a clock with a minute in hand |
| 247 | <code>                search.control.can&#95;reinvest =</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 248 | <code>                    clock&#95;left &gt;= 60&#95;000.0 &amp;&amp; !words.contains(&amp;&quot;movetime&quot;);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 249 | <code>                if let Some(last) = previous&#95;ponder</code> | Test the condition and execute this branch only when it matches. |
| 250 | <code>                    &amp;&amp; mode == Mode::Normal</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 251 | <code>                    &amp;&amp; depth&#95;limit.is&#95;none()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 252 | <code>                    &amp;&amp; last.position&#95;words == position&#95;words</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 253 | <code>                    &amp;&amp; last.ended.elapsed().as&#95;secs&#95;f64() &lt; HIT&#95;GAP</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 254 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 255 | <code>                    search.control.credit&#95;ponder(last.credit);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 256 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 257 | <code>                search.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 258 | <code>                    &quot;begin key={:016x} side={} history&#95;len={} planned&#95;ms={:.1} hard&#95;ms={:.1} command={line}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 259 | <code>                    position.key, if white { &quot;white&quot; } else { &quot;black&quot; },</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 260 | <code>                    game&#95;history.len(), seconds &#42; 1000.0, longest &#42; 1000.0</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 261 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 262 | <code>                let started = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 263 | <code>                let mut mv = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 264 | <code>                if use&#95;tablebase</code> | Test the condition and execute this branch only when it matches. |
| 265 | <code>                    &amp;&amp; depth&#95;limit.is&#95;none()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 266 | <code>                    &amp;&amp; mode == Mode::Normal</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 267 | <code>                    &amp;&amp; !search.control.was&#95;ponder</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 268 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 269 | <code>                    mv = tablebase.lookup(&amp;position, &amp;game&#95;history, longest);</code> | Update the named state using the expression and assignment operator shown. |
| 270 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 271 | <code>                if mv != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 272 | <code>                    let &#95; = writeln!(out, &quot;info string Lichess tablebase&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 273 | <code>                    search.control.source = &quot;tablebase&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 274 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 275 | <code>                // A book move also answers a ponder request and a hit: the engine</code> | Source explanation: A book move also answers a ponder request and a hit: the engine |
| 276 | <code>                // then waits for the hit or stop without searching</code> | Source explanation: then waits for the hit or stop without searching |
| 277 | <code>                if mv == NO&#95;MOVE &amp;&amp; use&#95;book &amp;&amp; depth&#95;limit.is&#95;none() &amp;&amp; mode != Mode::Infinite {</code> | Test the condition and execute this branch only when it matches. |
| 278 | <code>                    let texts: Vec&lt;&amp;str&gt; = played.iter().map(String::as&#95;str).collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 279 | <code>                    mv = legal&#95;book&#95;move(&amp;book, &amp;position, &amp;texts);</code> | Update the named state using the expression and assignment operator shown. |
| 280 | <code>                    if mv != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 281 | <code>                        search.control.source = &quot;book&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 282 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 283 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 284 | <code>                let mut premove = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 285 | <code>                if mv == NO&#95;MOVE</code> | Test the condition and execute this branch only when it matches. |
| 286 | <code>                    &amp;&amp; mode == Mode::Ponder</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 287 | <code>                    &amp;&amp; depth&#95;limit.is&#95;none()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 288 | <code>                    &amp;&amp; let Some((before, before&#95;history, reply)) = &amp;before&#95;reply</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 289 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 290 | <code>                    // Ponder on the position before the predicted reply. The table</code> | Source explanation: Ponder on the position before the predicted reply. The table |
| 291 | <code>                    // then holds a search of every reply, not just the predicted one.</code> | Source explanation: then holds a search of every reply, not just the predicted one. |
| 292 | <code>                    premove = true;</code> | Update the named state using the expression and assignment operator shown. |
| 293 | <code>                    search.control.stop&#95;on&#95;hit = true;</code> | Update the named state using the expression and assignment operator shown. |
| 294 | <code>                    search.think(before, before&#95;history, seconds, longest, None);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 295 | <code>                    search.control.wait();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 296 | <code>                    if search.control.mode == Mode::Normal {</code> | Test the condition and execute this branch only when it matches. |
| 297 | <code>                        // A hit: search the position the reply reached on our own</code> | Source explanation: A hit: search the position the reply reached on our own |
| 298 | <code>                        // clock, starting from the prepared table</code> | Source explanation: clock, starting from the prepared table |
| 299 | <code>                        search.control.continue&#95;after&#95;hit();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 300 | <code>                        mv = search.think(&amp;position, &amp;game&#95;history, seconds, longest, None);</code> | Update the named state using the expression and assignment operator shown. |
| 301 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 302 | <code>                        mv = search.ponder&#95;reply(before, &#42;reply);</code> | Update the named state using the expression and assignment operator shown. |
| 303 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 304 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 305 | <code>                if mv == NO&#95;MOVE &amp;&amp; !premove {</code> | Test the condition and execute this branch only when it matches. |
| 306 | <code>                    let elapsed = started.elapsed().as&#95;secs&#95;f64();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 307 | <code>                    mv = search.think(</code> | Update the named state using the expression and assignment operator shown. |
| 308 | <code>                        &amp;position,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 309 | <code>                        &amp;game&#95;history,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 310 | <code>                        (seconds - elapsed).max(0.0),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 311 | <code>                        (longest - elapsed).max(0.0),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 312 | <code>                        depth&#95;limit,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 313 | <code>                    );</code> | Close the preceding block, expression, call, or collection. |
| 314 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 315 | <code>                mv = legal&#95;choice(&amp;position, mv);</code> | Update the named state using the expression and assignment operator shown. |
| 316 | <code>                search.control.wait();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 317 | <code>                if let Some(mut credit) = search.control.ponder&#95;credit() {</code> | Test the condition and execute this branch only when it matches. |
| 318 | <code>                    // The position before the reply searched one ply more than its</code> | Source explanation: The position before the reply searched one ply more than its |
| 319 | <code>                    // children, so a matching go recovers one depth less</code> | Source explanation: children, so a matching go recovers one depth less |
| 320 | <code>                    if premove {</code> | Test the condition and execute this branch only when it matches. |
| 321 | <code>                        credit.depth = (credit.depth - 1).max(1);</code> | Update the named state using the expression and assignment operator shown. |
| 322 | <code>                        credit.score = None;</code> | Update the named state using the expression and assignment operator shown. |
| 323 | <code>                        credit.deteriorating = false;</code> | Update the named state using the expression and assignment operator shown. |
| 324 | <code>                        credit.unstable = false;</code> | Update the named state using the expression and assignment operator shown. |
| 325 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 326 | <code>                    pondered = Some(Pondered {</code> | Update the named state using the expression and assignment operator shown. |
| 327 | <code>                        position&#95;words: position&#95;words.clone(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 328 | <code>                        credit,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 329 | <code>                        ended: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 330 | <code>                    });</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 331 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 332 | <code>                if ponder&#95;diagnostics {</code> | Test the condition and execute this branch only when it matches. |
| 333 | <code>                    search.control.report();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 334 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 335 | <code>                // With no legal move (checkmate or stalemate) UCI says &quot;0000&quot;</code> | Source explanation: With no legal move (checkmate or stalemate) UCI says &quot;0000&quot; |
| 336 | <code>                let mut text = if mv == NO&#95;MOVE {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 337 | <code>                    &quot;0000&quot;.to&#95;string()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 338 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 339 | <code>                    move&#95;text(mv)</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 340 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 341 | <code>                if use&#95;ponder &amp;&amp; mv != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 342 | <code>                    let mut reply = search.ponder&#95;reply(&amp;position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 343 | <code>                    let child = make&#95;move(&amp;position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 344 | <code>                    if reply == NO&#95;MOVE &amp;&amp; use&#95;book {</code> | Test the condition and execute this branch only when it matches. |
| 345 | <code>                        let mut continuation = played.clone();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 346 | <code>                        continuation.push(move&#95;text(mv));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 347 | <code>                        let texts: Vec&lt;&amp;str&gt; = continuation.iter().map(String::as&#95;str).collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 348 | <code>                        reply = legal&#95;book&#95;move(&amp;book, &amp;child, &amp;texts);</code> | Update the named state using the expression and assignment operator shown. |
| 349 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 350 | <code>                    reply = legal&#95;choice(&amp;child, reply);</code> | Update the named state using the expression and assignment operator shown. |
| 351 | <code>                    if reply != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 352 | <code>                        text.push&#95;str(&amp;format!(&quot; ponder {}&quot;, move&#95;text(reply)));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 353 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 354 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 355 | <code>                search.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 356 | <code>                    &quot;&gt; bestmove {text} source={}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 357 | <code>                    search.control.source</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 358 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 359 | <code>                diagnostics::ponder&#95;log(&amp;format!(</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 360 | <code>                    &quot;&gt; bestmove {text} source={}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 361 | <code>                    search.control.source</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 362 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 363 | <code>                let &#95; = writeln!(out, &quot;bestmove {text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 364 | <code>                let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 365 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 366 | <code>            &quot;eval&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 367 | <code>                let &#95; = writeln!(out, &quot;eval {}&quot;, evaluate(&amp;position));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 368 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 369 | <code>            &quot;quit&quot; =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 370 | <code>            &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 371 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 372 | <code>        let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 373 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 374 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 375 | <code></code> | Blank line separating related declarations or steps. |
| 376 | <code>fn main() {</code> | Declare main(); its parameters and return type define the interface. |
| 377 | <code>    // A panic must not leave the GUI waiting for a move forever: report the</code> | Source explanation: A panic must not leave the GUI waiting for a move forever: report the |
| 378 | <code>    // error, answer the pending &quot;go&quot;, and end the process. Only the first</code> | Source explanation: error, answer the pending &quot;go&quot;, and end the process. Only the first |
| 379 | <code>    // panicking thread answers; any other waits in call&#95;once until the process</code> | Source explanation: panicking thread answers; any other waits in call&#95;once until the process |
| 380 | <code>    // ends, so the GUI sees one bestmove</code> | Source explanation: ends, so the GUI sees one bestmove |
| 381 | <code>    std::panic::set&#95;hook(Box::new(&#124;info&#124; {</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 382 | <code>        static ANSWER: std::sync::Once = std::sync::Once::new();</code> | Define ANSWER, including its explicit type and initial value. |
| 383 | <code>        ANSWER.call&#95;once(&#124;&#124; {</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 384 | <code>            println!(&quot;info string error {info}&quot;);</code> | Format and send text to the output destination shown. |
| 385 | <code>            println!(&quot;bestmove 0000&quot;);</code> | Format and send text to the output destination shown. |
| 386 | <code>            std::process::exit(1);</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 387 | <code>        });</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 388 | <code>    }));</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 389 | <code>    // The search calls itself once per ply, so it runs on a thread with a large stack</code> | Source explanation: The search calls itself once per ply, so it runs on a thread with a large stack |
| 390 | <code>    let worker = std::thread::Builder::new()</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 391 | <code>        .stack&#95;size(STACK&#95;BYTES)</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 392 | <code>        .spawn(run);</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 393 | <code>    if let Ok(handle) = worker {</code> | Test the condition and execute this branch only when it matches. |
| 394 | <code>        let &#95; = handle.join();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 395 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 396 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### make_move.rs

Copy a position and apply captures, castling, promotion, and state changes.

[Open source](src/make_move.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Play a move. As in Remus5, make&#95;move() copies the position, plays the move on the</code> | Source explanation: Play a move. As in Remus5, make&#95;move() copies the position, plays the move on the |
| 2 | <code>//! copy, and returns the new position. The move loops of the search make the copy</code> | Source explanation: copy, and returns the new position. The move loops of the search make the copy |
| 3 | <code>//! themselves and call play&#95;move() on it, which saves a second copy. Either way the</code> | Source explanation: themselves and call play&#95;move() on it, which saves a second copy. Either way the |
| 4 | <code>//! parent position stays as it was, so the search never takes a move back.</code> | Source explanation: parent position stays as it was, so the search never takes a move back. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>use crate::board::{EMPTY, KEYS, KING, Move, PAWN, Position, WHITE};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use crate::board::{move&#95;promotion, move&#95;start, move&#95;target};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>// The castling rights that a move from or to each square turns off for good</code> | Source explanation: The castling rights that a move from or to each square turns off for good |
| 10 | <code>const fn build&#95;rights() -&gt; &#91;u8; 64&#93; {</code> | Declare build&#95;rights(); its parameters and return type define the interface. |
| 11 | <code>    let mut table = &#91;0; 64&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 12 | <code>    table&#91;60&#93; = 3; // e1</code> | Update the named state using the expression and assignment operator shown. |
| 13 | <code>    table&#91;63&#93; = 1; // h1</code> | Update the named state using the expression and assignment operator shown. |
| 14 | <code>    table&#91;56&#93; = 2; // a1</code> | Update the named state using the expression and assignment operator shown. |
| 15 | <code>    table&#91;4&#93; = 12; // e8</code> | Update the named state using the expression and assignment operator shown. |
| 16 | <code>    table&#91;7&#93; = 4; // h8</code> | Update the named state using the expression and assignment operator shown. |
| 17 | <code>    table&#91;0&#93; = 8; // a8</code> | Update the named state using the expression and assignment operator shown. |
| 18 | <code>    table</code> | Evaluate or continue this expression in build&#95;rights(); a final expression without a semicolon supplies its block&#x27;s value. |
| 19 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 20 | <code></code> | Blank line separating related declarations or steps. |
| 21 | <code>static RIGHTS&#95;OF&#95;SQUARE: &#91;u8; 64&#93; = build&#95;rights();</code> | Define RIGHTS&#95;OF&#95;SQUARE, including its explicit type and initial value. |
| 22 | <code></code> | Blank line separating related declarations or steps. |
| 23 | <code>/// Return the position after the move, including the special moves.</code> | Source explanation: Return the position after the move, including the special moves. |
| 24 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 25 | <code>pub fn make&#95;move(position: &amp;Position, mv: Move) -&gt; Position {</code> | Declare make&#95;move(); its parameters and return type define the interface. |
| 26 | <code>    let mut next = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 27 | <code>    play&#95;move(&amp;mut next, mv);</code> | Evaluate or continue this expression in make&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 28 | <code>    next</code> | Evaluate or continue this expression in make&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 29 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 30 | <code></code> | Blank line separating related declarations or steps. |
| 31 | <code>/// Play the move, including the special moves, on the position itself. The caller</code> | Source explanation: Play the move, including the special moves, on the position itself. The caller |
| 32 | <code>/// passes a fresh copy of the parent position, never the parent.</code> | Source explanation: passes a fresh copy of the parent position, never the parent. |
| 33 | <code>pub fn play&#95;move(next: &amp;mut Position, mv: Move) {</code> | Declare play&#95;move(); its parameters and return type define the interface. |
| 34 | <code>    let start = move&#95;start(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 35 | <code>    let target = move&#95;target(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 36 | <code>    let promotion = move&#95;promotion(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 37 | <code>    let mut piece = next.board&#91;start&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 38 | <code>    let kind = piece &amp; 7;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 39 | <code>    let is&#95;pawn = kind == PAWN;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 40 | <code>    let distance = start.abs&#95;diff(target);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 41 | <code></code> | Blank line separating related declarations or steps. |
| 42 | <code>    // A capture or pawn move restarts the fifty-move count</code> | Source explanation: A capture or pawn move restarts the fifty-move count |
| 43 | <code>    if is&#95;pawn &#124;&#124; next.board&#91;target&#93; != EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 44 | <code>        next.halfmove = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 45 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 46 | <code>        next.halfmove += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 47 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 48 | <code>    // En passant: the captured pawn stands beside the pawn that moves</code> | Source explanation: En passant: the captured pawn stands beside the pawn that moves |
| 49 | <code>    if is&#95;pawn &amp;&amp; target as i8 == next.en&#95;passant {</code> | Test the condition and execute this branch only when it matches. |
| 50 | <code>        next.remove&#95;piece(start / 8 &#42; 8 + target % 8);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 51 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>    // Castling: the king moves two squares, and the rook jumps to the square it crossed</code> | Source explanation: Castling: the king moves two squares, and the rook jumps to the square it crossed |
| 53 | <code>    if kind == KING &amp;&amp; distance == 2 {</code> | Test the condition and execute this branch only when it matches. |
| 54 | <code>        let rook = if target &gt; start { start + 3 } else { start - 4 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 55 | <code>        let rook&#95;piece = next.board&#91;rook&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 56 | <code>        next.remove&#95;piece(rook);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>        next.put&#95;piece((start + target) / 2, rook&#95;piece);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 59 | <code>    // A two-square pawn move lets an enemy pawn capture it en passant on the next move</code> | Source explanation: A two-square pawn move lets an enemy pawn capture it en passant on the next move |
| 60 | <code>    if next.en&#95;passant &gt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 61 | <code>        next.key ^= KEYS.en&#95;passant&#91;next.en&#95;passant as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 62 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 63 | <code>    next.en&#95;passant = -1;</code> | Update the named state using the expression and assignment operator shown. |
| 64 | <code>    if is&#95;pawn &amp;&amp; distance == 16 {</code> | Test the condition and execute this branch only when it matches. |
| 65 | <code>        let skipped = (start + target) / 2;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 66 | <code>        next.en&#95;passant = skipped as i8;</code> | Update the named state using the expression and assignment operator shown. |
| 67 | <code>        next.key ^= KEYS.en&#95;passant&#91;skipped&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 68 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 69 | <code>    if promotion != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 70 | <code>        piece = promotion + (piece &amp; WHITE);</code> | Update the named state using the expression and assignment operator shown. |
| 71 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 72 | <code>    if next.board&#91;target&#93; != EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 73 | <code>        next.remove&#95;piece(target);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 74 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 75 | <code>    next.remove&#95;piece(start);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 76 | <code>    next.put&#95;piece(target, piece);</code> | Evaluate or continue this expression in play&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 77 | <code></code> | Blank line separating related declarations or steps. |
| 78 | <code>    let rights = next.castling &amp; !(RIGHTS&#95;OF&#95;SQUARE&#91;start&#93; &#124; RIGHTS&#95;OF&#95;SQUARE&#91;target&#93;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 79 | <code>    if rights != next.castling {</code> | Test the condition and execute this branch only when it matches. |
| 80 | <code>        next.key ^= KEYS.castling&#91;next.castling as usize&#93; ^ KEYS.castling&#91;rights as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 81 | <code>        next.castling = rights;</code> | Update the named state using the expression and assignment operator shown. |
| 82 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 83 | <code>    next.white = !next.white;</code> | Update the named state using the expression and assignment operator shown. |
| 84 | <code>    next.key ^= KEYS.black;</code> | Update the named state using the expression and assignment operator shown. |
| 85 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 86 | <code></code> | Blank line separating related declarations or steps. |
| 87 | <code>/// Return the position with the other side to move and no en passant square.</code> | Source explanation: Return the position with the other side to move and no en passant square. |
| 88 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 89 | <code>pub fn make&#95;null&#95;move(position: &amp;Position) -&gt; Position {</code> | Declare make&#95;null&#95;move(); its parameters and return type define the interface. |
| 90 | <code>    let mut next = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 91 | <code>    if next.en&#95;passant &gt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 92 | <code>        next.key ^= KEYS.en&#95;passant&#91;next.en&#95;passant as usize&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 93 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 94 | <code>    next.en&#95;passant = -1;</code> | Update the named state using the expression and assignment operator shown. |
| 95 | <code>    next.halfmove += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 96 | <code>    next.white = !next.white;</code> | Update the named state using the expression and assignment operator shown. |
| 97 | <code>    next.key ^= KEYS.black;</code> | Update the named state using the expression and assignment operator shown. |
| 98 | <code>    next</code> | Evaluate or continue this expression in make&#95;null&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 99 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### move_generation.rs

Generate candidate moves before the native king-safety filter.

[Open source](src/move_generation.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! List the moves of the side to move. As in Remus5 the list holds pseudo-legal moves:</code> | Source explanation: List the moves of the side to move. As in Remus5 the list holds pseudo-legal moves: |
| 2 | <code>//! some may leave the mover&#x27;s own king in check, and the search skips those after it</code> | Source explanation: some may leave the mover&#x27;s own king in check, and the search skips those after it |
| 3 | <code>//! makes them. The search sorts each list, so the order of generation does not matter.</code> | Source explanation: makes them. The search sorts each list, so the order of generation does not matter. |
| 4 | <code></code> | Blank line separating related declarations or steps. |
| 5 | <code>use std::mem::MaybeUninit;</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code></code> | Blank line separating related declarations or steps. |
| 7 | <code>use crate::attacks::{</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code>    KING&#95;ATTACKS, KNIGHT&#95;ATTACKS, PAWN&#95;ATTACKS, bishop&#95;attacks, is&#95;attacked, rook&#95;attacks,</code> | Continue the enclosing declaration or initialization expression. |
| 9 | <code>};</code> | Close the preceding block, expression, call, or collection. |
| 10 | <code>use crate::board::{BISHOP, EMPTY, KING, KNIGHT, Move, PAWN, Position, QUEEN, ROOK, new&#95;move};</code> | Bring the named items into scope; no chess search runs here. |
| 11 | <code></code> | Blank line separating related declarations or steps. |
| 12 | <code>/// A fixed-size list on the stack whose unused slots stay unwritten. The search makes</code> | Source explanation: A fixed-size list on the stack whose unused slots stay unwritten. The search makes |
| 13 | <code>/// two of these at every position, and most positions use only a few slots, so filling</code> | Source explanation: two of these at every position, and most positions use only a few slots, so filling |
| 14 | <code>/// them with zeros first would cost more than the moves themselves.</code> | Source explanation: them with zeros first would cost more than the moves themselves. |
| 15 | <code>pub struct StackList&lt;T: Copy, const SIZE: usize&gt; {</code> | Declare the struct StackList used by this module. |
| 16 | <code>    items: &#91;MaybeUninit&lt;T&gt;; SIZE&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 17 | <code>    count: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 18 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 19 | <code></code> | Blank line separating related declarations or steps. |
| 20 | <code>impl&lt;T: Copy, const SIZE: usize&gt; StackList&lt;T, SIZE&gt; {</code> | Begin the implementation of methods or a trait for the named type. |
| 21 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 22 | <code>    pub fn new() -&gt; Self {</code> | Declare new(); its parameters and return type define the interface. |
| 23 | <code>        StackList {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 24 | <code>            items: &#91;MaybeUninit::uninit(); SIZE&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 25 | <code>            count: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 26 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 27 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 28 | <code></code> | Blank line separating related declarations or steps. |
| 29 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 30 | <code>    pub fn add(&amp;mut self, item: T) {</code> | Declare add(); its parameters and return type define the interface. |
| 31 | <code>        self.items&#91;self.count&#93; = MaybeUninit::new(item);</code> | Update the named state using the expression and assignment operator shown. |
| 32 | <code>        self.count += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 33 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 34 | <code></code> | Blank line separating related declarations or steps. |
| 35 | <code>    /// The items added so far, ready to read or sort.</code> | Source explanation: The items added so far, ready to read or sort. |
| 36 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 37 | <code>    pub fn as&#95;mut&#95;slice(&amp;mut self) -&gt; &amp;mut &#91;T&#93; {</code> | Declare as&#95;mut&#95;slice(); its parameters and return type define the interface. |
| 38 | <code>        // Slots 0 up to count hold items that add() wrote</code> | Source explanation: Slots 0 up to count hold items that add() wrote |
| 39 | <code>        unsafe { std::slice::from&#95;raw&#95;parts&#95;mut(self.items.as&#95;mut&#95;ptr().cast::&lt;T&gt;(), self.count) }</code> | Enter operations whose memory-safety preconditions the surrounding code must uphold. |
| 40 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 41 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code></code> | Blank line separating related declarations or steps. |
| 43 | <code>/// A list of moves, room for more than the 218 any chess position allows.</code> | Source explanation: A list of moves, room for more than the 218 any chess position allows. |
| 44 | <code>pub type MoveList = StackList&lt;Move, 256&gt;;</code> | Declare the type MoveList used by this module. |
| 45 | <code></code> | Blank line separating related declarations or steps. |
| 46 | <code>impl MoveList {</code> | Begin the implementation of methods or a trait for the named type. |
| 47 | <code>    /// Add one move for each bit of the targets.</code> | Source explanation: Add one move for each bit of the targets. |
| 48 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 49 | <code>    fn add&#95;targets(&amp;mut self, start: usize, mut targets: u64) {</code> | Declare add&#95;targets(); its parameters and return type define the interface. |
| 50 | <code>        while targets != 0 {</code> | Repeat this block while its condition remains true. |
| 51 | <code>            let target = targets.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 52 | <code>            targets &amp;= targets - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 53 | <code>            self.add(new&#95;move(start, target, 0));</code> | Evaluate or continue this expression in add&#95;targets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 54 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 55 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 56 | <code></code> | Blank line separating related declarations or steps. |
| 57 | <code>    /// Add a pawn move, or its four promotions on the last rank.</code> | Source explanation: Add a pawn move, or its four promotions on the last rank. |
| 58 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 59 | <code>    fn add&#95;pawn&#95;move(&amp;mut self, start: usize, target: usize) {</code> | Declare add&#95;pawn&#95;move(); its parameters and return type define the interface. |
| 60 | <code>        if !(8..56).contains(&amp;target) {</code> | Test the condition and execute this branch only when it matches. |
| 61 | <code>            self.add(new&#95;move(start, target, QUEEN));</code> | Evaluate or continue this expression in add&#95;pawn&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 62 | <code>            self.add(new&#95;move(start, target, ROOK));</code> | Evaluate or continue this expression in add&#95;pawn&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 63 | <code>            self.add(new&#95;move(start, target, BISHOP));</code> | Evaluate or continue this expression in add&#95;pawn&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 64 | <code>            self.add(new&#95;move(start, target, KNIGHT));</code> | Evaluate or continue this expression in add&#95;pawn&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 65 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 66 | <code>            self.add(new&#95;move(start, target, 0));</code> | Evaluate or continue this expression in add&#95;pawn&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 67 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 68 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 69 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 70 | <code></code> | Blank line separating related declarations or steps. |
| 71 | <code>/// Add the moves of the side&#x27;s knights, bishops, rooks, queens, and king onto the</code> | Source explanation: Add the moves of the side&#x27;s knights, bishops, rooks, queens, and king onto the |
| 72 | <code>/// squares in the mask.</code> | Source explanation: squares in the mask. |
| 73 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 74 | <code>fn add&#95;piece&#95;moves(position: &amp;Position, own: u64, occupied: u64, mask: u64, list: &amp;mut MoveList) {</code> | Declare add&#95;piece&#95;moves(); its parameters and return type define the interface. |
| 75 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 76 | <code>    let mut pieces = own &amp; kinds&#91;KNIGHT as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 77 | <code>    while pieces != 0 {</code> | Repeat this block while its condition remains true. |
| 78 | <code>        let start = pieces.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 79 | <code>        pieces &amp;= pieces - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 80 | <code>        list.add&#95;targets(start, KNIGHT&#95;ATTACKS&#91;start&#93; &amp; mask);</code> | Evaluate or continue this expression in add&#95;piece&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 81 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 82 | <code>    let mut pieces = own &amp; kinds&#91;BISHOP as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 83 | <code>    while pieces != 0 {</code> | Repeat this block while its condition remains true. |
| 84 | <code>        let start = pieces.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 85 | <code>        pieces &amp;= pieces - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 86 | <code>        list.add&#95;targets(start, bishop&#95;attacks(start, occupied) &amp; mask);</code> | Evaluate or continue this expression in add&#95;piece&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 87 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 88 | <code>    let mut pieces = own &amp; kinds&#91;ROOK as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 89 | <code>    while pieces != 0 {</code> | Repeat this block while its condition remains true. |
| 90 | <code>        let start = pieces.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 91 | <code>        pieces &amp;= pieces - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 92 | <code>        list.add&#95;targets(start, rook&#95;attacks(start, occupied) &amp; mask);</code> | Evaluate or continue this expression in add&#95;piece&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 93 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 94 | <code>    let mut pieces = own &amp; kinds&#91;QUEEN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 95 | <code>    while pieces != 0 {</code> | Repeat this block while its condition remains true. |
| 96 | <code>        let start = pieces.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 97 | <code>        pieces &amp;= pieces - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 98 | <code>        let reach = rook&#95;attacks(start, occupied) &#124; bishop&#95;attacks(start, occupied);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 99 | <code>        list.add&#95;targets(start, reach &amp; mask);</code> | Evaluate or continue this expression in add&#95;piece&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 100 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 101 | <code>    let king = (own &amp; kinds&#91;KING as usize&#93;).trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 102 | <code>    list.add&#95;targets(king, KING&#95;ATTACKS&#91;king&#93; &amp; mask);</code> | Evaluate or continue this expression in add&#95;piece&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 103 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 104 | <code></code> | Blank line separating related declarations or steps. |
| 105 | <code>/// Add the castling moves. The search checks the square where the king finishes its move.</code> | Source explanation: Add the castling moves. The search checks the square where the king finishes its move. |
| 106 | <code>fn add&#95;castling&#95;moves(position: &amp;Position, list: &amp;mut MoveList) {</code> | Declare add&#95;castling&#95;moves(); its parameters and return type define the interface. |
| 107 | <code>    let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 108 | <code>    let board = &amp;position.board;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 109 | <code>    let king: usize = if white { 60 } else { 4 }; // e1 or e8</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 110 | <code>    let kingside: u8 = if white { 1 } else { 4 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 111 | <code>    let queenside = kingside &#42; 2;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 112 | <code>    let kingside&#95;open =</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 113 | <code>        position.castling &amp; kingside != 0 &amp;&amp; board&#91;king + 1&#93; == EMPTY &amp;&amp; board&#91;king + 2&#93; == EMPTY;</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 114 | <code>    let queenside&#95;open = position.castling &amp; queenside != 0</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 115 | <code>        &amp;&amp; board&#91;king - 3&#93; == EMPTY</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 116 | <code>        &amp;&amp; board&#91;king - 2&#93; == EMPTY</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 117 | <code>        &amp;&amp; board&#91;king - 1&#93; == EMPTY;</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 118 | <code>    if !(kingside&#95;open &#124;&#124; queenside&#95;open) &#124;&#124; is&#95;attacked(position, king, !white) {</code> | Test the condition and execute this branch only when it matches. |
| 119 | <code>        return;</code> | Leave the current function with the displayed result. |
| 120 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 121 | <code>    if kingside&#95;open &amp;&amp; !is&#95;attacked(position, king + 1, !white) {</code> | Test the condition and execute this branch only when it matches. |
| 122 | <code>        list.add(new&#95;move(king, king + 2, 0));</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 123 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 124 | <code>    if queenside&#95;open &amp;&amp; !is&#95;attacked(position, king - 1, !white) {</code> | Test the condition and execute this branch only when it matches. |
| 125 | <code>        list.add(new&#95;move(king, king - 2, 0));</code> | Evaluate or continue this expression in add&#95;castling&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 126 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 127 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 128 | <code></code> | Blank line separating related declarations or steps. |
| 129 | <code>/// List the pseudo-legal moves of the side to move.</code> | Source explanation: List the pseudo-legal moves of the side to move. |
| 130 | <code>pub fn generate&#95;moves(position: &amp;Position, list: &amp;mut MoveList) {</code> | Declare generate&#95;moves(); its parameters and return type define the interface. |
| 131 | <code>    let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 132 | <code>    let side = usize::from(!white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>    let own = position.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 134 | <code>    let enemy = position.by&#95;side&#91;1 - side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 135 | <code>    let occupied = own &#124; enemy;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 136 | <code>    let mut pawns = own &amp; position.by&#95;kind&#91;PAWN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 137 | <code>    // A pawn may capture on the en passant square as well as onto an enemy piece</code> | Source explanation: A pawn may capture on the en passant square as well as onto an enemy piece |
| 138 | <code>    let mut pawn&#95;targets = enemy;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 139 | <code>    if position.en&#95;passant &gt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 140 | <code>        pawn&#95;targets &#124;= 1&#95;u64 &lt;&lt; position.en&#95;passant;</code> | Update the named state using the expression and assignment operator shown. |
| 141 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 142 | <code>    let first&#95;row = if white { 6 } else { 1 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 143 | <code>    while pawns != 0 {</code> | Repeat this block while its condition remains true. |
| 144 | <code>        let start = pawns.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 145 | <code>        pawns &amp;= pawns - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 146 | <code>        // White pawns move toward row 0, and one row is 8 squares</code> | Source explanation: White pawns move toward row 0, and one row is 8 squares |
| 147 | <code>        let ahead = if white { start - 8 } else { start + 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 148 | <code>        if position.board&#91;ahead&#93; == EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 149 | <code>            list.add&#95;pawn&#95;move(start, ahead);</code> | Evaluate or continue this expression in generate&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>            if start / 8 == first&#95;row {</code> | Test the condition and execute this branch only when it matches. |
| 151 | <code>                let two&#95;ahead = if white { ahead - 8 } else { ahead + 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 152 | <code>                if position.board&#91;two&#95;ahead&#93; == EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 153 | <code>                    list.add(new&#95;move(start, two&#95;ahead, 0));</code> | Evaluate or continue this expression in generate&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 154 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 155 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 156 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 157 | <code>        let mut captures = PAWN&#95;ATTACKS&#91;side&#93;&#91;start&#93; &amp; pawn&#95;targets;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 158 | <code>        while captures != 0 {</code> | Repeat this block while its condition remains true. |
| 159 | <code>            let target = captures.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 160 | <code>            captures &amp;= captures - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 161 | <code>            list.add&#95;pawn&#95;move(start, target);</code> | Evaluate or continue this expression in generate&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 162 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 163 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 164 | <code>    add&#95;piece&#95;moves(position, own, occupied, !own, list);</code> | Evaluate or continue this expression in generate&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 165 | <code>    if position.castling != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 166 | <code>        add&#95;castling&#95;moves(position, list);</code> | Evaluate or continue this expression in generate&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 167 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 168 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 169 | <code></code> | Blank line separating related declarations or steps. |
| 170 | <code>/// List only the moves quiescence can search: captures and queen promotions. Remus5</code> | Source explanation: List only the moves quiescence can search: captures and queen promotions. Remus5 |
| 171 | <code>/// sorts every move and stops at the first quiet one, which tries these same moves.</code> | Source explanation: sorts every move and stops at the first quiet one, which tries these same moves. |
| 172 | <code>pub fn generate&#95;captures(position: &amp;Position, list: &amp;mut MoveList) {</code> | Declare generate&#95;captures(); its parameters and return type define the interface. |
| 173 | <code>    let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 174 | <code>    let side = usize::from(!white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 175 | <code>    let own = position.by&#95;side&#91;side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 176 | <code>    let enemy = position.by&#95;side&#91;1 - side&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 177 | <code>    let occupied = own &#124; enemy;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 178 | <code>    let mut pawn&#95;targets = enemy;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 179 | <code>    if position.en&#95;passant &gt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 180 | <code>        pawn&#95;targets &#124;= 1&#95;u64 &lt;&lt; position.en&#95;passant;</code> | Update the named state using the expression and assignment operator shown. |
| 181 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>    let mut pawns = own &amp; position.by&#95;kind&#91;PAWN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 183 | <code>    while pawns != 0 {</code> | Repeat this block while its condition remains true. |
| 184 | <code>        let start = pawns.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 185 | <code>        pawns &amp;= pawns - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 186 | <code>        let ahead = if white { start - 8 } else { start + 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 187 | <code>        if !(8..56).contains(&amp;ahead) &amp;&amp; position.board&#91;ahead&#93; == EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 188 | <code>            list.add(new&#95;move(start, ahead, QUEEN));</code> | Evaluate or continue this expression in generate&#95;captures(); a final expression without a semicolon supplies its block&#x27;s value. |
| 189 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 190 | <code>        let mut captures = PAWN&#95;ATTACKS&#91;side&#93;&#91;start&#93; &amp; pawn&#95;targets;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 191 | <code>        while captures != 0 {</code> | Repeat this block while its condition remains true. |
| 192 | <code>            let target = captures.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 193 | <code>            captures &amp;= captures - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 194 | <code>            list.add&#95;pawn&#95;move(start, target);</code> | Evaluate or continue this expression in generate&#95;captures(); a final expression without a semicolon supplies its block&#x27;s value. |
| 195 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 196 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 197 | <code>    add&#95;piece&#95;moves(position, own, occupied, enemy, list);</code> | Evaluate or continue this expression in generate&#95;captures(); a final expression without a semicolon supplies its block&#x27;s value. |
| 198 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### opening_book.rs

Load embedded opening continuations for validation at the UCI boundary.

[Open source](src/opening_book.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Play a stored opening line while the game follows one. The compiler copies</code> | Source explanation: Play a stored opening line while the game follows one. The compiler copies |
| 2 | <code>//! opening&#95;book.txt into the program, so the book cannot go missing.</code> | Source explanation: opening&#95;book.txt into the program, so the book cannot go missing. |
| 3 | <code></code> | Blank line separating related declarations or steps. |
| 4 | <code>use std::time::{SystemTime, UNIX&#95;EPOCH};</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>const BOOK&#95;TEXT: &amp;str = include&#95;str!(&quot;../opening&#95;book.txt&quot;);</code> | Define BOOK&#95;TEXT, including its explicit type and initial value. |
| 7 | <code></code> | Blank line separating related declarations or steps. |
| 8 | <code>/// One line of the book: the side it defends (&quot;&quot; for both) and its moves.</code> | Source explanation: One line of the book: the side it defends (&quot;&quot; for both) and its moves. |
| 9 | <code>pub struct BookLine {</code> | Declare the struct BookLine used by this module. |
| 10 | <code>    side: &amp;&#x27;static str,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 11 | <code>    moves: Vec&lt;&amp;&#x27;static str&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 12 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 13 | <code></code> | Blank line separating related declarations or steps. |
| 14 | <code>/// Read the book.</code> | Source explanation: Read the book. |
| 15 | <code>pub fn load&#95;book() -&gt; Vec&lt;BookLine&gt; {</code> | Declare load&#95;book(); its parameters and return type define the interface. |
| 16 | <code>    let mut book = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 17 | <code>    for text in BOOK&#95;TEXT.lines() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 18 | <code>        let mut side = &quot;&quot;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 19 | <code>        let mut line = text;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 20 | <code>        if let Some(rest) = text.strip&#95;prefix(&quot;White:&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 21 | <code>            side = &quot;White&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 22 | <code>            line = rest;</code> | Update the named state using the expression and assignment operator shown. |
| 23 | <code>        } else if let Some(rest) = text.strip&#95;prefix(&quot;Black:&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 24 | <code>            side = &quot;Black&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 25 | <code>            line = rest;</code> | Update the named state using the expression and assignment operator shown. |
| 26 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 27 | <code>        if !line.trim().is&#95;empty() &amp;&amp; !line.starts&#95;with(&#x27;#&#x27;) {</code> | Test the condition and execute this branch only when it matches. |
| 28 | <code>            book.push(BookLine {</code> | Evaluate or continue this expression in load&#95;book(); a final expression without a semicolon supplies its block&#x27;s value. |
| 29 | <code>                side,</code> | Evaluate or continue this expression in load&#95;book(); a final expression without a semicolon supplies its block&#x27;s value. |
| 30 | <code>                moves: line.split&#95;whitespace().collect(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 31 | <code>            });</code> | Evaluate or continue this expression in load&#95;book(); a final expression without a semicolon supplies its block&#x27;s value. |
| 32 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 33 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 34 | <code>    book</code> | Evaluate or continue this expression in load&#95;book(); a final expression without a semicolon supplies its block&#x27;s value. |
| 35 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 36 | <code></code> | Blank line separating related declarations or steps. |
| 37 | <code>/// Return a number that differs from one call to the next.</code> | Source explanation: Return a number that differs from one call to the next. |
| 38 | <code>fn clock&#95;seed() -&gt; u64 {</code> | Declare clock&#95;seed(); its parameters and return type define the interface. |
| 39 | <code>    let since = SystemTime::now().duration&#95;since(UNIX&#95;EPOCH);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 40 | <code>    since.map&#95;or(2016, &#124;time&#124; time.as&#95;nanos() as u64) &#124; 1</code> | Evaluate or continue this expression in clock&#95;seed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 41 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code></code> | Blank line separating related declarations or steps. |
| 43 | <code>/// Return the book&#x27;s next moves after the moves played, in random order.</code> | Source explanation: Return the book&#x27;s next moves after the moves played, in random order. |
| 44 | <code>pub fn book&#95;moves(book: &amp;&#91;BookLine&#93;, played: &amp;&#91;&amp;str&#93;, white: bool) -&gt; Vec&lt;&amp;&#x27;static str&gt; {</code> | Declare book&#95;moves(); its parameters and return type define the interface. |
| 45 | <code>    let mut moves = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 46 | <code>    for line in book {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 47 | <code>        let defends = line.side.is&#95;empty() &#124;&#124; (line.side == &quot;White&quot;) == white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 48 | <code>        if defends &amp;&amp; line.moves.len() &gt; played.len() &amp;&amp; line.moves&#91;..played.len()&#93; == &#42;played {</code> | Test the condition and execute this branch only when it matches. |
| 49 | <code>            moves.push(line.moves&#91;played.len()&#93;);</code> | Evaluate or continue this expression in book&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 50 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 51 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>    // Shuffle with a small xorshift generator seeded from the clock</code> | Source explanation: Shuffle with a small xorshift generator seeded from the clock |
| 53 | <code>    let mut state = clock&#95;seed();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 54 | <code>    for i in (1..moves.len()).rev() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 55 | <code>        state ^= state &lt;&lt; 13;</code> | Update the named state using the expression and assignment operator shown. |
| 56 | <code>        state ^= state &gt;&gt; 7;</code> | Update the named state using the expression and assignment operator shown. |
| 57 | <code>        state ^= state &lt;&lt; 17;</code> | Update the named state using the expression and assignment operator shown. |
| 58 | <code>        moves.swap(i, (state % (i as u64 + 1)) as usize);</code> | Evaluate or continue this expression in book&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 59 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 60 | <code>    moves</code> | Evaluate or continue this expression in book&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 61 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### search.rs

Native move selection, iterative deepening, alpha-beta, quiescence, and ordering.

[Open source](src/search.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Choose a move by alpha-beta search. Every step matches search.py in Remus5, so a</code> | Source explanation: Choose a move by alpha-beta search. Every step matches search.py in Remus5, so a |
| 2 | <code>//! search to a fixed depth matches when table replacement does not intervene.</code> | Source explanation: search to a fixed depth matches when table replacement does not intervene. |
| 3 | <code></code> | Blank line separating related declarations or steps. |
| 4 | <code>use std::io::Write;</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code>use std::time::Instant;</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code></code> | Blank line separating related declarations or steps. |
| 7 | <code>use crate::attacks::{QUEEN&#95;LINES, in&#95;check};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code>use crate::board::{BISHOP, KING, KNIGHT, ROOK};</code> | Bring the named items into scope; no chess search runs here. |
| 9 | <code>use crate::board::{</code> | Bring the named items into scope; no chess search runs here. |
| 10 | <code>    EMPTY, MATE&#95;SCORE, Move, NO&#95;MOVE, PAWN, Position, QUEEN, move&#95;promotion, move&#95;start,</code> | Continue the enclosing declaration or initialization expression. |
| 11 | <code>    move&#95;target, move&#95;text,</code> | Continue the enclosing declaration or initialization expression. |
| 12 | <code>};</code> | Close the preceding block, expression, call, or collection. |
| 13 | <code>use crate::evaluation::{PIECE&#95;VALUES, evaluate};</code> | Bring the named items into scope; no chess search runs here. |
| 14 | <code>use crate::exchange::exchange&#95;score;</code> | Bring the named items into scope; no chess search runs here. |
| 15 | <code>use crate::make&#95;move::{make&#95;move, make&#95;null&#95;move, play&#95;move};</code> | Bring the named items into scope; no chess search runs here. |
| 16 | <code>use crate::move&#95;generation::{MoveList, StackList, generate&#95;captures, generate&#95;moves};</code> | Bring the named items into scope; no chess search runs here. |
| 17 | <code>use crate::search&#95;control::SearchControl;</code> | Bring the named items into scope; no chess search runs here. |
| 18 | <code>use crate::table&#95;metrics::TableMetrics;</code> | Bring the named items into scope; no chess search runs here. |
| 19 | <code>use crate::transposition&#95;table::{EXACT, LOWER, Table, UPPER};</code> | Bring the named items into scope; no chess search runs here. |
| 20 | <code></code> | Blank line separating related declarations or steps. |
| 21 | <code>const FUTILITY&#95;MARGIN: i32 = 200; // A quiet move seldom gains more than this</code> | Define FUTILITY&#95;MARGIN, including its explicit type and initial value. |
| 22 | <code>const DELTA&#95;MARGIN: i32 = 200; // A capture seldom gains more than its victim plus this</code> | Define DELTA&#95;MARGIN, including its explicit type and initial value. |
| 23 | <code>const ASPIRATION&#95;WINDOW: i32 = 50; // The first window around the last score</code> | Define ASPIRATION&#95;WINDOW, including its explicit type and initial value. |
| 24 | <code>const CAPTURE: i32 = 10&#95;000; // Every capture and queen promotion scores above this</code> | Define CAPTURE, including its explicit type and initial value. |
| 25 | <code>const HISTORY&#95;LIMIT: i32 = 3999; // Quiet history stays below both killer moves</code> | Define HISTORY&#95;LIMIT, including its explicit type and initial value. |
| 26 | <code>const MAX&#95;PLY: usize = 128; // Killer moves are kept for this many plies</code> | Define MAX&#95;PLY, including its explicit type and initial value. |
| 27 | <code>const MAX&#95;DEPTH: i32 = 64; // Iterative deepening stops here</code> | Define MAX&#95;DEPTH, including its explicit type and initial value. |
| 28 | <code>const EARLY&#95;PICKS: usize = 3; // Moves chosen one at a time before the rest are sorted</code> | Define EARLY&#95;PICKS, including its explicit type and initial value. |
| 29 | <code></code> | Blank line separating related declarations or steps. |
| 30 | <code>/// The sort entries of one position&#x27;s moves.</code> | Source explanation: The sort entries of one position&#x27;s moves. |
| 31 | <code>type EntryList = StackList&lt;u64, 256&gt;;</code> | Declare the type EntryList used by this module. |
| 32 | <code></code> | Blank line separating related declarations or steps. |
| 33 | <code>/// The search stops by returning this error up through every call.</code> | Source explanation: The search stops by returning this error up through every call. |
| 34 | <code>struct SearchTimeout;</code> | Declare the struct SearchTimeout used by this module. |
| 35 | <code></code> | Blank line separating related declarations or steps. |
| 36 | <code>/// Everything the search keeps from one position to the next.</code> | Source explanation: Everything the search keeps from one position to the next. |
| 37 | <code>pub struct Search {</code> | Declare the struct Search used by this module. |
| 38 | <code>    nodes: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 39 | <code>    pub control: SearchControl,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 40 | <code>    best&#95;move: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 41 | <code>    history: Vec&lt;u64&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 42 | <code>    killers: &#91;&#91;Move; 2&#93;; MAX&#95;PLY&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 43 | <code>    quiet&#95;history: &#91;&#91;&#91;i32; 64&#93;; 64&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 44 | <code>    table: Table,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 45 | <code>    metrics: TableMetrics,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 46 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 47 | <code></code> | Blank line separating related declarations or steps. |
| 48 | <code>/// Return a list entry that sorts by priority and then by move, as Remus5 sorts the</code> | Source explanation: Return a list entry that sorts by priority and then by move, as Remus5 sorts the |
| 49 | <code>/// pairs (priority, move).</code> | Source explanation: pairs (priority, move). |
| 50 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 51 | <code>fn sort&#95;entry(priority: i32, mv: Move) -&gt; u64 {</code> | Declare sort&#95;entry(); its parameters and return type define the interface. |
| 52 | <code>    (u64::from(priority as u32) &lt;&lt; 16) &#124; u64::from(mv)</code> | Evaluate or continue this expression in sort&#95;entry(); a final expression without a semicolon supplies its block&#x27;s value. |
| 53 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 54 | <code></code> | Blank line separating related declarations or steps. |
| 55 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 56 | <code>fn entry&#95;move(entry: u64) -&gt; Move {</code> | Declare entry&#95;move(); its parameters and return type define the interface. |
| 57 | <code>    entry as Move</code> | Evaluate or continue this expression in entry&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 59 | <code></code> | Blank line separating related declarations or steps. |
| 60 | <code>/// Return the captured kind, including a pawn taken en passant, or EMPTY.</code> | Source explanation: Return the captured kind, including a pawn taken en passant, or EMPTY. |
| 61 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 62 | <code>fn captured&#95;kind(position: &amp;Position, mv: Move) -&gt; u8 {</code> | Declare captured&#95;kind(); its parameters and return type define the interface. |
| 63 | <code>    if position.board&#91;move&#95;start(mv)&#93; &amp; 7 == PAWN &amp;&amp; move&#95;target(mv) as i8 == position.en&#95;passant {</code> | Test the condition and execute this branch only when it matches. |
| 64 | <code>        return PAWN;</code> | Leave the current function with the displayed result. |
| 65 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 66 | <code>    position.board&#91;move&#95;target(mv)&#93; &amp; 7</code> | Evaluate or continue this expression in captured&#95;kind(); a final expression without a semicolon supplies its block&#x27;s value. |
| 67 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 68 | <code></code> | Blank line separating related declarations or steps. |
| 69 | <code>/// The priority of a move before the table, killers, and history have their say.</code> | Source explanation: The priority of a move before the table, killers, and history have their say. |
| 70 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 71 | <code>fn capture&#95;priority(position: &amp;Position, mv: Move) -&gt; i32 {</code> | Declare capture&#95;priority(); its parameters and return type define the interface. |
| 72 | <code>    let mut priority = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 73 | <code>    let victim = captured&#95;kind(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 74 | <code>    if victim != EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 75 | <code>        let attacker = PIECE&#95;VALUES&#91;(position.board&#91;move&#95;start(mv)&#93; &amp; 7) as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 76 | <code>        priority = CAPTURE + 10 &#42; PIECE&#95;VALUES&#91;victim as usize&#93; - attacker;</code> | Update the named state using the expression and assignment operator shown. |
| 77 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 78 | <code>    if move&#95;promotion(mv) == QUEEN {</code> | Test the condition and execute this branch only when it matches. |
| 79 | <code>        priority += CAPTURE + 9000;</code> | Update the named state using the expression and assignment operator shown. |
| 80 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 81 | <code>    priority</code> | Evaluate or continue this expression in capture&#95;priority(); a final expression without a semicolon supplies its block&#x27;s value. |
| 82 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 83 | <code></code> | Blank line separating related declarations or steps. |
| 84 | <code>/// Fill the entries with the moves of the position and their priorities. The entries</code> | Source explanation: Fill the entries with the moves of the position and their priorities. The entries |
| 85 | <code>/// stand in the order of generation: place&#95;next() or a sort puts the likely best first.</code> | Source explanation: stand in the order of generation: place&#95;next() or a sort puts the likely best first. |
| 86 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 87 | <code>fn ordered&#95;moves(</code> | Declare ordered&#95;moves(); its parameters and return type define the interface. |
| 88 | <code>    position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 89 | <code>    first: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 90 | <code>    killers: &#91;Move; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 91 | <code>    quiet&#95;history: &amp;&#91;&#91;i32; 64&#93;; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 92 | <code>    entries: &amp;mut EntryList,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 93 | <code>) {</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 94 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 95 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 96 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 97 | <code>        let mut priority = capture&#95;priority(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 98 | <code>        if captured&#95;kind(position, mv) == EMPTY &amp;&amp; move&#95;promotion(mv) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 99 | <code>            priority = quiet&#95;history&#91;move&#95;start(mv)&#93;&#91;move&#95;target(mv)&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 100 | <code>            if mv == killers&#91;0&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 101 | <code>                priority = 5000;</code> | Update the named state using the expression and assignment operator shown. |
| 102 | <code>            } else if mv == killers&#91;1&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 103 | <code>                priority = 4000;</code> | Update the named state using the expression and assignment operator shown. |
| 104 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 105 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 106 | <code>        if mv == first {</code> | Test the condition and execute this branch only when it matches. |
| 107 | <code>            priority = 1&#95;000&#95;000;</code> | Update the named state using the expression and assignment operator shown. |
| 108 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 109 | <code>        entries.add(sort&#95;entry(priority, mv));</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 110 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 111 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 112 | <code></code> | Blank line separating related declarations or steps. |
| 113 | <code>/// Put the entry that belongs at this index in its place, so the moves come out in</code> | Source explanation: Put the entry that belongs at this index in its place, so the moves come out in |
| 114 | <code>/// the order a full sort gives. Each of the first few indexes takes the largest entry</code> | Source explanation: the order a full sort gives. Each of the first few indexes takes the largest entry |
| 115 | <code>/// left, which costs one pass over the list. The index after those sorts the rest.</code> | Source explanation: left, which costs one pass over the list. The index after those sorts the rest. |
| 116 | <code>/// Most cutoffs come from the first few moves, and then the sort never runs.</code> | Source explanation: Most cutoffs come from the first few moves, and then the sort never runs. |
| 117 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 118 | <code>fn place&#95;next(entries: &amp;mut &#91;u64&#93;, index: usize) {</code> | Declare place&#95;next(); its parameters and return type define the interface. |
| 119 | <code>    if index &lt; EARLY&#95;PICKS {</code> | Test the condition and execute this branch only when it matches. |
| 120 | <code>        let mut best = index;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 121 | <code>        for other in index + 1..entries.len() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 122 | <code>            if entries&#91;other&#93; &gt; entries&#91;best&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 123 | <code>                best = other;</code> | Update the named state using the expression and assignment operator shown. |
| 124 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 125 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 126 | <code>        entries.swap(index, best);</code> | Evaluate or continue this expression in place&#95;next(); a final expression without a semicolon supplies its block&#x27;s value. |
| 127 | <code>    } else if index == EARLY&#95;PICKS {</code> | Test the condition and execute this branch only when it matches. |
| 128 | <code>        entries&#91;index..&#93;.sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in place&#95;next(); a final expression without a semicolon supplies its block&#x27;s value. |
| 129 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 130 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 131 | <code></code> | Blank line separating related declarations or steps. |
| 132 | <code>/// Return true if the side to move has a legal move. The caller says whether that</code> | Source explanation: Return true if the side to move has a legal move. The caller says whether that |
| 133 | <code>/// side is in check.</code> | Source explanation: side is in check. |
| 134 | <code>fn has&#95;legal&#95;move(position: &amp;Position, check: bool) -&gt; bool {</code> | Declare has&#95;legal&#95;move(); its parameters and return type define the interface. |
| 135 | <code>    if !check {</code> | Test the condition and execute this branch only when it matches. |
| 136 | <code>        // Out of check, a move can leave its own king attacked only by moving the</code> | Source explanation: Out of check, a move can leave its own king attacked only by moving the |
| 137 | <code>        // king, by capturing en passant, or by leaving a line through the king. A</code> | Source explanation: king, by capturing en passant, or by leaving a line through the king. A |
| 138 | <code>        // pawn off those lines with an empty square ahead has a legal step, and three</code> | Source explanation: pawn off those lines with an empty square ahead has a legal step, and three |
| 139 | <code>        // bitboard operations find one without generating a move.</code> | Source explanation: bitboard operations find one without generating a move. |
| 140 | <code>        let own = position.by&#95;side&#91;usize::from(!position.white)&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 141 | <code>        let king = (own &amp; position.by&#95;kind&#91;KING as usize&#93;).trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 142 | <code>        let free = own &amp; position.by&#95;kind&#91;PAWN as usize&#93; &amp; !QUEEN&#95;LINES&#91;king &amp; 63&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 143 | <code>        let ahead = if position.white { free &gt;&gt; 8 } else { free &lt;&lt; 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 144 | <code>        if ahead &amp; !position.occupied() != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 145 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 146 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 147 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 148 | <code>    // Stop at the first move that leaves the moving side&#x27;s king safe</code> | Source explanation: Stop at the first move that leaves the moving side&#x27;s king safe |
| 149 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 150 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in has&#95;legal&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 152 | <code>        if !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 153 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 154 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 155 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 156 | <code>    false</code> | Evaluate or continue this expression in has&#95;legal&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 157 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 158 | <code></code> | Blank line separating related declarations or steps. |
| 159 | <code>/// Return true if the side has a piece other than its king and pawns.</code> | Source explanation: Return true if the side has a piece other than its king and pawns. |
| 160 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 161 | <code>fn has&#95;pieces(position: &amp;Position) -&gt; bool {</code> | Declare has&#95;pieces(); its parameters and return type define the interface. |
| 162 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 163 | <code>    let pieces = kinds&#91;KNIGHT as usize&#93;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 164 | <code>        &#124; kinds&#91;BISHOP as usize&#93;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 165 | <code>        &#124; kinds&#91;ROOK as usize&#93;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 166 | <code>        &#124; kinds&#91;QUEEN as usize&#93;;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 167 | <code>    pieces &amp; position.by&#95;side&#91;usize::from(!position.white)&#93; != 0</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 168 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 169 | <code></code> | Blank line separating related declarations or steps. |
| 170 | <code>impl Search {</code> | Begin the implementation of methods or a trait for the named type. |
| 171 | <code>    pub fn new() -&gt; Search {</code> | Declare new(); its parameters and return type define the interface. |
| 172 | <code>        Search {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 173 | <code>            nodes: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 174 | <code>            control: SearchControl::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 175 | <code>            best&#95;move: NO&#95;MOVE,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 176 | <code>            history: Vec::with&#95;capacity(1024),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 177 | <code>            killers: &#91;&#91;NO&#95;MOVE; 2&#93;; MAX&#95;PLY&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 178 | <code>            quiet&#95;history: &#91;&#91;&#91;0; 64&#93;; 64&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 179 | <code>            table: Table::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 180 | <code>            metrics: TableMetrics::default(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 181 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 183 | <code></code> | Blank line separating related declarations or steps. |
| 184 | <code>    /// Count one more position, and look at the clock every 1,024.</code> | Source explanation: Count one more position, and look at the clock every 1,024. |
| 185 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 186 | <code>    fn count&#95;node(&amp;mut self) -&gt; Result&lt;(), SearchTimeout&gt; {</code> | Declare count&#95;node(); its parameters and return type define the interface. |
| 187 | <code>        self.nodes += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 188 | <code>        if self.nodes.is&#95;multiple&#95;of(1024) &amp;&amp; self.control.poll(self.nodes) {</code> | Test the condition and execute this branch only when it matches. |
| 189 | <code>            return Err(SearchTimeout);</code> | Leave the current function with the displayed result. |
| 190 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 191 | <code>        Ok(())</code> | Evaluate or continue this expression in count&#95;node(); a final expression without a semicolon supplies its block&#x27;s value. |
| 192 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 193 | <code></code> | Blank line separating related declarations or steps. |
| 194 | <code>    /// Search captures and queen promotions, or every legal evasion in check.</code> | Source explanation: Search captures and queen promotions, or every legal evasion in check. |
| 195 | <code>    /// Checkmate and stalemate take precedence over standing pat or pruning.</code> | Source explanation: Checkmate and stalemate take precedence over standing pat or pruning. |
| 196 | <code>    fn quiescence(</code> | Declare quiescence(); its parameters and return type define the interface. |
| 197 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 198 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 199 | <code>        mut alpha: i32,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 200 | <code>        beta: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 201 | <code>        ply: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 202 | <code>    ) -&gt; Result&lt;i32, SearchTimeout&gt; {</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 203 | <code>        self.count&#95;node()?;</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 204 | <code>        let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 205 | <code>        let check = in&#95;check(position, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 206 | <code>        let mated = -(MATE&#95;SCORE - ply as i32);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 207 | <code>        // Out of check, a position with no legal move is stalemate. In check the loop</code> | Source explanation: Out of check, a position with no legal move is stalemate. In check the loop |
| 208 | <code>        // below tries every evasion, so it finds checkmate itself; only the two early</code> | Source explanation: below tries every evasion, so it finds checkmate itself; only the two early |
| 209 | <code>        // returns ask first, because checkmate comes before a draw or a stand pat.</code> | Source explanation: returns ask first, because checkmate comes before a draw or a stand pat. |
| 210 | <code>        if !check &amp;&amp; !has&#95;legal&#95;move(position, false) {</code> | Test the condition and execute this branch only when it matches. |
| 211 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 212 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 213 | <code>        if self.is&#95;draw(position) {</code> | Test the condition and execute this branch only when it matches. |
| 214 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 215 | <code>                return Ok(mated);</code> | Leave the current function with the displayed result. |
| 216 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 217 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 218 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 219 | <code>        let stand&#95;pat = evaluate(position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 220 | <code>        if ply &gt;= MAX&#95;PLY {</code> | Test the condition and execute this branch only when it matches. |
| 221 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 222 | <code>                return Ok(mated);</code> | Leave the current function with the displayed result. |
| 223 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code>            return Ok(stand&#95;pat); // Bound the stack during long checking sequences</code> | Leave the current function with the displayed result. |
| 225 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 226 | <code>        if !check {</code> | Test the condition and execute this branch only when it matches. |
| 227 | <code>            if stand&#95;pat &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 228 | <code>                return Ok(stand&#95;pat);</code> | Leave the current function with the displayed result. |
| 229 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 230 | <code>            alpha = alpha.max(stand&#95;pat);</code> | Update the named state using the expression and assignment operator shown. |
| 231 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 232 | <code></code> | Blank line separating related declarations or steps. |
| 233 | <code>        let mut entries = EntryList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 234 | <code>        if check {</code> | Test the condition and execute this branch only when it matches. |
| 235 | <code>            ordered&#95;moves(</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 236 | <code>                position,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 237 | <code>                NO&#95;MOVE,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 238 | <code>                &#91;NO&#95;MOVE; 2&#93;,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 239 | <code>                &amp;self.quiet&#95;history&#91;usize::from(!white)&#93;,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 240 | <code>                &amp;mut entries,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 241 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 242 | <code>            entries.as&#95;mut&#95;slice().sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 243 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 244 | <code>            let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 245 | <code>            generate&#95;captures(position, &amp;mut list);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 246 | <code>            for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 247 | <code>                let priority = capture&#95;priority(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 248 | <code>                if priority &gt;= CAPTURE {</code> | Test the condition and execute this branch only when it matches. |
| 249 | <code>                    entries.add(sort&#95;entry(priority, mv));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 250 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 251 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 252 | <code>            entries.as&#95;mut&#95;slice().sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 253 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 254 | <code>        let mut has&#95;evasion = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 255 | <code>        for &amp;mut entry in entries.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 256 | <code>            let mv = entry&#95;move(entry);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 257 | <code>            let mut child = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 258 | <code>            play&#95;move(&amp;mut child, mv);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 259 | <code>            if in&#95;check(&amp;child, white) {</code> | Test the condition and execute this branch only when it matches. |
| 260 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 261 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 262 | <code>            has&#95;evasion = true;</code> | Update the named state using the expression and assignment operator shown. |
| 263 | <code>            if !check &amp;&amp; move&#95;promotion(mv) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 264 | <code>                let victim = PIECE&#95;VALUES&#91;captured&#95;kind(position, mv) as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 265 | <code>                if stand&#95;pat + victim + DELTA&#95;MARGIN &lt; alpha {</code> | Test the condition and execute this branch only when it matches. |
| 266 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 267 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 268 | <code>                // A piece that takes one worth at least as much cannot lose material,</code> | Source explanation: A piece that takes one worth at least as much cannot lose material, |
| 269 | <code>                // so only the other captures play out the exchange. A king, worth 0</code> | Source explanation: so only the other captures play out the exchange. A king, worth 0 |
| 270 | <code>                // in PIECE&#95;VALUES, never plays it out: its legal captures land on</code> | Source explanation: in PIECE&#95;VALUES, never plays it out: its legal captures land on |
| 271 | <code>                // squares that no enemy piece attacks.</code> | Source explanation: squares that no enemy piece attacks. |
| 272 | <code>                let attacker = position.board&#91;move&#95;start(mv)&#93; &amp; 7;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 273 | <code>                if PIECE&#95;VALUES&#91;attacker as usize&#93; &gt; victim</code> | Test the condition and execute this branch only when it matches. |
| 274 | <code>                    &amp;&amp; exchange&#95;score(&amp;position.board, &amp;position.by&#95;kind, &amp;position.by&#95;side, mv) &lt; 0</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 275 | <code>                {</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 276 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 277 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 278 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 279 | <code>            // Evasions can repeat a position, so quiescence keeps the path too.</code> | Source explanation: Evasions can repeat a position, so quiescence keeps the path too. |
| 280 | <code>            self.history.push(position.key);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 281 | <code>            let result = self.quiescence(&amp;child, -beta, -alpha, ply + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 282 | <code>            self.history.pop();</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 283 | <code>            let score = -result?;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 284 | <code>            if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 285 | <code>                return Ok(score);</code> | Leave the current function with the displayed result. |
| 286 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 287 | <code>            alpha = alpha.max(score);</code> | Update the named state using the expression and assignment operator shown. |
| 288 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 289 | <code>        if check &amp;&amp; !has&#95;evasion {</code> | Test the condition and execute this branch only when it matches. |
| 290 | <code>            return Ok(mated); // Checkmate: no evasion is legal</code> | Leave the current function with the displayed result. |
| 291 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 292 | <code>        Ok(alpha)</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 293 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 294 | <code></code> | Blank line separating related declarations or steps. |
| 295 | <code>    /// Return true for the fifty-move rule or a repeated position.</code> | Source explanation: Return true for the fifty-move rule or a repeated position. |
| 296 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 297 | <code>    fn is&#95;draw(&amp;self, position: &amp;Position) -&gt; bool {</code> | Declare is&#95;draw(); its parameters and return type define the interface. |
| 298 | <code>        if position.halfmove &gt;= 100 {</code> | Test the condition and execute this branch only when it matches. |
| 299 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 300 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 301 | <code>        // The slice history&#91;len - halfmove:&#93; of Remus5, where a negative start counts</code> | Source explanation: The slice history&#91;len - halfmove:&#93; of Remus5, where a negative start counts |
| 302 | <code>        // back from the end of the list</code> | Source explanation: back from the end of the list |
| 303 | <code>        let length = self.history.len() as i64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 304 | <code>        let mut start = length - i64::from(position.halfmove);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 305 | <code>        if start &lt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 306 | <code>            start = (length + start).max(0);</code> | Update the named state using the expression and assignment operator shown. |
| 307 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 308 | <code>        self.history&#91;start as usize..&#93;.contains(&amp;position.key)</code> | Evaluate or continue this expression in is&#95;draw(); a final expression without a semicolon supplies its block&#x27;s value. |
| 309 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 310 | <code></code> | Blank line separating related declarations or steps. |
| 311 | <code>    /// Return the score for the side to move, searching depth moves ahead.</code> | Source explanation: Return the score for the side to move, searching depth moves ahead. |
| 312 | <code>    fn alpha&#95;beta(</code> | Declare alpha&#95;beta(); its parameters and return type define the interface. |
| 313 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 314 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 315 | <code>        mut depth: i32,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 316 | <code>        ply: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 317 | <code>        mut alpha: i32,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 318 | <code>        beta: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 319 | <code>        can&#95;null: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 320 | <code>    ) -&gt; Result&lt;i32, SearchTimeout&gt; {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 321 | <code>        self.count&#95;node()?;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 322 | <code>        let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 323 | <code>        let key = position.key;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 324 | <code>        let check = in&#95;check(position, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 325 | <code>        if ply &gt; 0 &amp;&amp; self.is&#95;draw(position) {</code> | Test the condition and execute this branch only when it matches. |
| 326 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 327 | <code>                return Ok(-(MATE&#95;SCORE - ply as i32));</code> | Leave the current function with the displayed result. |
| 328 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 329 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 330 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 331 | <code>        if ply &gt;= MAX&#95;PLY {</code> | Test the condition and execute this branch only when it matches. |
| 332 | <code>            return self.quiescence(position, alpha, beta, ply);</code> | Leave the current function with the displayed result. |
| 333 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 334 | <code>        if check {</code> | Test the condition and execute this branch only when it matches. |
| 335 | <code>            depth += 1; // Never stop the search in check</code> | Update the named state using the expression and assignment operator shown. |
| 336 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 337 | <code>        if depth &lt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 338 | <code>            return self.quiescence(position, alpha, beta, ply);</code> | Leave the current function with the displayed result. |
| 339 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 340 | <code>        let mut first = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 341 | <code>        self.metrics.probes += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 342 | <code>        if let Some(stored) = self.table.probe(key, ply as i32) {</code> | Test the condition and execute this branch only when it matches. |
| 343 | <code>            self.metrics.hits += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 344 | <code>            first = stored.mv;</code> | Update the named state using the expression and assignment operator shown. |
| 345 | <code>            if ply &gt; 0</code> | Test the condition and execute this branch only when it matches. |
| 346 | <code>                &amp;&amp; stored.depth &gt;= depth</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 347 | <code>                &amp;&amp; (stored.bound == EXACT</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 348 | <code>                    &#124;&#124; (stored.bound == LOWER &amp;&amp; stored.score &gt;= beta)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 349 | <code>                    &#124;&#124; (stored.bound == UPPER &amp;&amp; stored.score &lt;= alpha))</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 350 | <code>            {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 351 | <code>                self.metrics.cutoffs += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 352 | <code>                return Ok(stored.score);</code> | Leave the current function with the displayed result. |
| 353 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 354 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 355 | <code>        // Only two tests read the score, both out of check: null move at depth 3 and</code> | Source explanation: Only two tests read the score, both out of check: null move at depth 3 and |
| 356 | <code>        // up, and futility at depth 1. Every other node skips the evaluation.</code> | Source explanation: up, and futility at depth 1. Every other node skips the evaluation. |
| 357 | <code>        let needs&#95;score = !check &amp;&amp; (depth == 1 &#124;&#124; (depth &gt;= 3 &amp;&amp; can&#95;null &amp;&amp; ply &gt; 0));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 358 | <code>        let static&#95;score = if needs&#95;score { evaluate(position) } else { 0 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 359 | <code>        // Null move: let the opponent move twice. If the side to move still stands above</code> | Source explanation: Null move: let the opponent move twice. If the side to move still stands above |
| 360 | <code>        // beta with a shallower search, its real moves will too.</code> | Source explanation: beta with a shallower search, its real moves will too. |
| 361 | <code>        if can&#95;null</code> | Test the condition and execute this branch only when it matches. |
| 362 | <code>            &amp;&amp; !check</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 363 | <code>            &amp;&amp; ply &gt; 0</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 364 | <code>            &amp;&amp; depth &gt;= 3</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 365 | <code>            &amp;&amp; static&#95;score &gt;= beta</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 366 | <code>            &amp;&amp; has&#95;pieces(position)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 367 | <code>            &amp;&amp; has&#95;legal&#95;move(position, false)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 368 | <code>        {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 369 | <code>            let null = make&#95;null&#95;move(position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 370 | <code>            self.table.prefetch(null.key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 371 | <code>            self.history.push(key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 372 | <code>            let result = self.alpha&#95;beta(&amp;null, depth - 3, ply + 1, -beta, -beta + 1, false);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 373 | <code>            self.history.pop();</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 374 | <code>            if -result? &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 375 | <code>                return Ok(beta);</code> | Leave the current function with the displayed result. |
| 376 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 377 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 378 | <code>        self.history.push(key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 379 | <code>        let original&#95;alpha = alpha;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 380 | <code>        let mut best&#95;score = -MATE&#95;SCORE - 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 381 | <code>        let mut best = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 382 | <code>        let mut legal&#95;count = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 383 | <code>        let mut entries = EntryList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 384 | <code>        ordered&#95;moves(</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 385 | <code>            position,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 386 | <code>            first,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 387 | <code>            self.killers&#91;ply&#93;,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 388 | <code>            &amp;self.quiet&#95;history&#91;usize::from(!white)&#93;,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 389 | <code>            &amp;mut entries,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 390 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 391 | <code>        let moves = entries.as&#95;mut&#95;slice();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 392 | <code>        for index in 0..moves.len() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 393 | <code>            place&#95;next(moves, index);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 394 | <code>            let mv = entry&#95;move(moves&#91;index&#93;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 395 | <code>            let mut child = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 396 | <code>            play&#95;move(&amp;mut child, mv);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 397 | <code>            if depth &gt; 1 {</code> | Test the condition and execute this branch only when it matches. |
| 398 | <code>                // The child looks itself up in the table; at depth 1 it goes straight</code> | Source explanation: The child looks itself up in the table; at depth 1 it goes straight |
| 399 | <code>                // to quiescence, which does not</code> | Source explanation: to quiescence, which does not |
| 400 | <code>                self.table.prefetch(child.key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 401 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 402 | <code>            if in&#95;check(&amp;child, white) {</code> | Test the condition and execute this branch only when it matches. |
| 403 | <code>                continue; // Illegal: it leaves the king attacked</code> | Skip the rest of this iteration and advance the loop. |
| 404 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 405 | <code>            legal&#95;count += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 406 | <code>            let quiet = captured&#95;kind(position, mv) == EMPTY &amp;&amp; move&#95;promotion(mv) == 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 407 | <code>            let calm = quiet &amp;&amp; !check &amp;&amp; !in&#95;check(&amp;child, !white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 408 | <code>            // Futility: one move from the leaves, a quiet move cannot lift a position far</code> | Source explanation: Futility: one move from the leaves, a quiet move cannot lift a position far |
| 409 | <code>            // below alpha</code> | Source explanation: below alpha |
| 410 | <code>            if depth == 1 &amp;&amp; calm &amp;&amp; legal&#95;count &gt; 1 &amp;&amp; static&#95;score + FUTILITY&#95;MARGIN &lt;= alpha {</code> | Test the condition and execute this branch only when it matches. |
| 411 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 412 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 413 | <code>            let mut score;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 414 | <code>            if legal&#95;count == 1 {</code> | Test the condition and execute this branch only when it matches. |
| 415 | <code>                score = -self.alpha&#95;beta(&amp;child, depth - 1, ply + 1, -beta, -alpha, true)?;</code> | Update the named state using the expression and assignment operator shown. |
| 416 | <code>            } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 417 | <code>                // Late move reduction: a late quiet move gets one ply less</code> | Source explanation: Late move reduction: a late quiet move gets one ply less |
| 418 | <code>                let reduce = depth &gt;= 3</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 419 | <code>                    &amp;&amp; legal&#95;count &gt; 3</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 420 | <code>                    &amp;&amp; calm</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 421 | <code>                    &amp;&amp; mv != self.killers&#91;ply&#93;&#91;0&#93;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 422 | <code>                    &amp;&amp; mv != self.killers&#91;ply&#93;&#91;1&#93;;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 423 | <code>                // Principal variation search: prove the move is no better than alpha with</code> | Source explanation: Principal variation search: prove the move is no better than alpha with |
| 424 | <code>                // a null window, and search again if it is</code> | Source explanation: a null window, and search again if it is |
| 425 | <code>                let reduced&#95;depth = depth - 1 - i32::from(reduce);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 426 | <code>                score =</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 427 | <code>                    -self.alpha&#95;beta(&amp;child, reduced&#95;depth, ply + 1, -alpha - 1, -alpha, true)?;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 428 | <code>                if score &gt; alpha &amp;&amp; (reduce &#124;&#124; score &lt; beta) {</code> | Test the condition and execute this branch only when it matches. |
| 429 | <code>                    score = -self.alpha&#95;beta(&amp;child, depth - 1, ply + 1, -beta, -alpha, true)?;</code> | Update the named state using the expression and assignment operator shown. |
| 430 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 431 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 432 | <code>            if score &gt; best&#95;score {</code> | Test the condition and execute this branch only when it matches. |
| 433 | <code>                best&#95;score = score;</code> | Update the named state using the expression and assignment operator shown. |
| 434 | <code>                best = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 435 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 436 | <code>            if score &gt; alpha {</code> | Test the condition and execute this branch only when it matches. |
| 437 | <code>                alpha = score;</code> | Update the named state using the expression and assignment operator shown. |
| 438 | <code>                if ply == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 439 | <code>                    self.best&#95;move = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 440 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 441 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 442 | <code>            if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 443 | <code>                if quiet {</code> | Test the condition and execute this branch only when it matches. |
| 444 | <code>                    let entry = &amp;mut self.quiet&#95;history&#91;usize::from(!white)&#93;&#91;move&#95;start(mv)&#93;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 445 | <code>                        &#91;move&#95;target(mv)&#93;;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 446 | <code>                    &#42;entry = HISTORY&#95;LIMIT.min(&#42;entry + depth &#42; depth);</code> | Update the named state using the expression and assignment operator shown. |
| 447 | <code>                    if self.killers&#91;ply&#93;&#91;0&#93; != mv {</code> | Test the condition and execute this branch only when it matches. |
| 448 | <code>                        self.killers&#91;ply&#93; = &#91;mv, self.killers&#91;ply&#93;&#91;0&#93;&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 449 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 450 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 451 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 452 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 453 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 454 | <code>        self.history.pop();</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 455 | <code>        if legal&#95;count == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 456 | <code>            // Checkmate, worse the sooner it comes, or stalemate</code> | Source explanation: Checkmate, worse the sooner it comes, or stalemate |
| 457 | <code>            return Ok(if check { -(MATE&#95;SCORE - ply as i32) } else { 0 });</code> | Leave the current function with the displayed result. |
| 458 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 459 | <code>        let mut bound = EXACT;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 460 | <code>        if best&#95;score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 461 | <code>            bound = LOWER;</code> | Update the named state using the expression and assignment operator shown. |
| 462 | <code>        } else if best&#95;score &lt;= original&#95;alpha {</code> | Test the condition and execute this branch only when it matches. |
| 463 | <code>            bound = UPPER;</code> | Update the named state using the expression and assignment operator shown. |
| 464 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 465 | <code>        self.metrics.stores += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 466 | <code>        self.metrics.replacements += u64::from(</code> | Update the named state using the expression and assignment operator shown. |
| 467 | <code>            self.table</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 468 | <code>                .store(key, depth, best&#95;score, bound, best, ply as i32),</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 469 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 470 | <code>        Ok(best&#95;score)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 471 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 472 | <code></code> | Blank line separating related declarations or steps. |
| 473 | <code>    /// Return the line of best play that the table holds, as UCI text.</code> | Source explanation: Return the line of best play that the table holds, as UCI text. |
| 474 | <code>    fn principal&#95;variation(&amp;self, position: &amp;Position, depth: i32) -&gt; String {</code> | Declare principal&#95;variation(); its parameters and return type define the interface. |
| 475 | <code>        let mut line = String::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 476 | <code>        let mut current = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 477 | <code>        for &#95; in 0..depth {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 478 | <code>            let Some(stored) = self.table.probe(current.key, 0) else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 479 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 480 | <code>            };</code> | Close the preceding block, expression, call, or collection. |
| 481 | <code>            if stored.mv == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 482 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 483 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 484 | <code>            line.push(&#x27; &#x27;);</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 485 | <code>            line.push&#95;str(&amp;move&#95;text(stored.mv));</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 486 | <code>            current = make&#95;move(&amp;current, stored.mv);</code> | Update the named state using the expression and assignment operator shown. |
| 487 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 488 | <code>        line</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 489 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 490 | <code></code> | Blank line separating related declarations or steps. |
| 491 | <code>    /// Return a legal cached reply after the selected move.</code> | Source explanation: Return a legal cached reply after the selected move. |
| 492 | <code>    pub fn ponder&#95;reply(&amp;self, position: &amp;Position, mv: Move) -&gt; Move {</code> | Declare ponder&#95;reply(); its parameters and return type define the interface. |
| 493 | <code>        let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 494 | <code>        if let Some(stored) = self.table.probe(child.key, 0) {</code> | Test the condition and execute this branch only when it matches. |
| 495 | <code>            let mut moves = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 496 | <code>            generate&#95;moves(&amp;child, &amp;mut moves);</code> | Evaluate or continue this expression in ponder&#95;reply(); a final expression without a semicolon supplies its block&#x27;s value. |
| 497 | <code>            for &amp;mut reply in moves.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 498 | <code>                if reply == stored.mv &amp;&amp; !in&#95;check(&amp;make&#95;move(&amp;child, reply), child.white) {</code> | Test the condition and execute this branch only when it matches. |
| 499 | <code>                    return reply;</code> | Leave the current function with the displayed result. |
| 500 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 501 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 502 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 503 | <code>        NO&#95;MOVE</code> | Evaluate or continue this expression in ponder&#95;reply(); a final expression without a semicolon supplies its block&#x27;s value. |
| 504 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 505 | <code></code> | Blank line separating related declarations or steps. |
| 506 | <code>    /// Search one move deeper at a time and return the best move, or NO&#95;MOVE when there</code> | Source explanation: Search one move deeper at a time and return the best move, or NO&#95;MOVE when there |
| 507 | <code>    /// is no legal move. The search plans to use seconds, takes longer when the best</code> | Source explanation: is no legal move. The search plans to use seconds, takes longer when the best |
| 508 | <code>    /// move keeps changing, and never runs past longest. A depth limit replaces the</code> | Source explanation: move keeps changing, and never runs past longest. A depth limit replaces the |
| 509 | <code>    /// clock, for the workshop designer&#x27;s checks.</code> | Source explanation: clock, for the workshop designer&#x27;s checks. |
| 510 | <code>    pub fn think(</code> | Declare think(); its parameters and return type define the interface. |
| 511 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 512 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 513 | <code>        game&#95;history: &amp;&#91;u64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 514 | <code>        mut seconds: f64,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 515 | <code>        longest: f64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 516 | <code>        depth&#95;limit: Option&lt;i32&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 517 | <code>    ) -&gt; Move {</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 518 | <code>        let native&#95;started = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 519 | <code>        self.metrics = TableMetrics::default();</code> | Update the named state using the expression and assignment operator shown. |
| 520 | <code>        self.nodes = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 521 | <code>        self.best&#95;move = NO&#95;MOVE;</code> | Update the named state using the expression and assignment operator shown. |
| 522 | <code>        // Recent cutoffs matter more than those from earlier moves of the game.</code> | Source explanation: Recent cutoffs matter more than those from earlier moves of the game. |
| 523 | <code>        for side in &amp;mut self.quiet&#95;history {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 524 | <code>            for row in side {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 525 | <code>                for entry in row {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 526 | <code>                    &#42;entry /= 2;</code> | Update the named state using the expression and assignment operator shown. |
| 527 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 528 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 529 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 530 | <code>        self.table.new&#95;search();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 531 | <code>        let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 532 | <code>        let mut completed&#95;move = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 533 | <code>        let mut stdout = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 534 | <code>        &#x27;deepening: for depth in 1..=MAX&#95;DEPTH {</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 535 | <code>            if self.control.poll(self.nodes) {</code> | Test the condition and execute this branch only when it matches. |
| 536 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 537 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 538 | <code>            let previous = self.best&#95;move;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 539 | <code>            let (mut alpha, mut beta) = (-MATE&#95;SCORE - 1, MATE&#95;SCORE + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 540 | <code>            if depth &gt;= 4 {</code> | Test the condition and execute this branch only when it matches. |
| 541 | <code>                alpha = score - ASPIRATION&#95;WINDOW;</code> | Update the named state using the expression and assignment operator shown. |
| 542 | <code>                beta = score + ASPIRATION&#95;WINDOW;</code> | Update the named state using the expression and assignment operator shown. |
| 543 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 544 | <code>            loop {</code> | Repeat until an explicit break, return, or other control transfer ends the loop. |
| 545 | <code>                self.history.clear();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 546 | <code>                self.history.extend&#95;from&#95;slice(game&#95;history);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 547 | <code>                match self.alpha&#95;beta(position, depth, 0, alpha, beta, true) {</code> | Select an arm by matching the expression against the listed patterns. |
| 548 | <code>                    Ok(found) =&gt; score = found,</code> | Handle this matching pattern with the expression or block on its right. |
| 549 | <code>                    Err(SearchTimeout) =&gt; break &#x27;deepening,</code> | Handle this matching pattern with the expression or block on its right. |
| 550 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 551 | <code>                // Outside the window: search again with that side open</code> | Source explanation: Outside the window: search again with that side open |
| 552 | <code>                if score &lt;= alpha {</code> | Test the condition and execute this branch only when it matches. |
| 553 | <code>                    alpha = -MATE&#95;SCORE - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 554 | <code>                } else if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 555 | <code>                    beta = MATE&#95;SCORE + 1;</code> | Update the named state using the expression and assignment operator shown. |
| 556 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 557 | <code>                    break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 558 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 559 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 560 | <code>            if self.best&#95;move == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 561 | <code>                break; // No legal move</code> | Leave the selected loop, with a value where the expression supplies one. |
| 562 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 563 | <code>            completed&#95;move = self.best&#95;move;</code> | Update the named state using the expression and assignment operator shown. |
| 564 | <code>            let line = self.principal&#95;variation(position, depth);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 565 | <code>            let info = format!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 566 | <code>                &quot;info depth {depth} score cp {score} nodes {} pv{line}&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 567 | <code>                self.nodes</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 568 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 569 | <code>            let &#95; = writeln!(stdout, &quot;{info}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 570 | <code>            let &#95; = stdout.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 571 | <code>            // A best move that changes needs more time to settle</code> | Source explanation: A best move that changes needs more time to settle |
| 572 | <code>            let changed = previous != NO&#95;MOVE &amp;&amp; self.best&#95;move != previous;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 573 | <code>            if changed {</code> | Test the condition and execute this branch only when it matches. |
| 574 | <code>                seconds = (seconds &#42; 1.5).min(longest);</code> | Update the named state using the expression and assignment operator shown. |
| 575 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 576 | <code>            self.control.completed(depth, seconds / 2.0, score, changed);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 577 | <code>            self.control.log&#95;search(&amp;info);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 578 | <code>            if score.abs() &gt; MATE&#95;SCORE - 100 {</code> | Test the condition and execute this branch only when it matches. |
| 579 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 580 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 581 | <code>            match depth&#95;limit {</code> | Select an arm by matching the expression against the listed patterns. |
| 582 | <code>                Some(limit) if depth &gt;= limit =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 583 | <code>                None if self.control.soft&#95;finished(seconds / 2.0) =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 584 | <code>                &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 585 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 586 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 587 | <code>        let native&#95;seconds = native&#95;started.elapsed().as&#95;secs&#95;f64();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 588 | <code>        self.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 589 | <code>            &quot;info string serial workers=1 nodes={} native&#95;ms={:.1} nps={:.0} hash&#95;mib={} {}&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 590 | <code>            self.nodes,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 591 | <code>            native&#95;seconds &#42; 1000.0,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 592 | <code>            self.nodes as f64 / native&#95;seconds.max(0.000&#95;001),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 593 | <code>            self.table.size&#95;mib(),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 594 | <code>            self.metrics</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 595 | <code>        ));</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 596 | <code>        self.control.nodes = self.nodes;</code> | Update the named state using the expression and assignment operator shown. |
| 597 | <code>        if self.control.was&#95;ponder &amp;&amp; completed&#95;move != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 598 | <code>            self.best&#95;move = completed&#95;move;</code> | Update the named state using the expression and assignment operator shown. |
| 599 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 600 | <code>        self.best&#95;move</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 601 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 602 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### search_control.rs

Search cancellation, time budgets, ponder handoffs, and command coordination.

[Open source](src/search_control.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Read UCI commands during search; only the search thread owns chess state.</code> | Source explanation: Read UCI commands during search; only the search thread owns chess state. |
| 2 | <code></code> | Blank line separating related declarations or steps. |
| 3 | <code>use std::collections::VecDeque;</code> | Bring the named items into scope; no chess search runs here. |
| 4 | <code>use std::io::{BufRead, Write};</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code>use std::sync::atomic::Ordering::Relaxed;</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code>use std::sync::mpsc::{self, Receiver};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use std::time::{Duration, Instant};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>use crate::diagnostics;</code> | Bring the named items into scope; no chess search runs here. |
| 10 | <code></code> | Blank line separating related declarations or steps. |
| 11 | <code>const SHALLOW&#95;DEPTH: i32 = 8; // Below this completed depth, a hit deserves another look</code> | Define SHALLOW&#95;DEPTH, including its explicit type and initial value. |
| 12 | <code>const SCORE&#95;DROP: i32 = 35; // Centipawns lost between mature completed iterations</code> | Define SCORE&#95;DROP, including its explicit type and initial value. |
| 13 | <code>const MATURE&#95;DEPTH: i32 = 4; // Scores of shallower iterations swing too much to judge</code> | Define MATURE&#95;DEPTH, including its explicit type and initial value. |
| 14 | <code></code> | Blank line separating related declarations or steps. |
| 15 | <code>#&#91;derive(Clone, Copy, PartialEq)&#93;</code> | Compiler attribute controlling the following declaration. |
| 16 | <code>pub enum Mode {</code> | Declare the enum Mode used by this module. |
| 17 | <code>    Normal,</code> | Continue the enclosing declaration or initialization expression. |
| 18 | <code>    Ponder,</code> | Continue the enclosing declaration or initialization expression. |
| 19 | <code>    Infinite,</code> | Continue the enclosing declaration or initialization expression. |
| 20 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 21 | <code></code> | Blank line separating related declarations or steps. |
| 22 | <code>/// What a stopped ponder search hands to a matching go: the time it pondered, the</code> | Source explanation: What a stopped ponder search hands to a matching go: the time it pondered, the |
| 23 | <code>/// depth it completed, its last mature score, and its two signs of doubt.</code> | Source explanation: depth it completed, its last mature score, and its two signs of doubt. |
| 24 | <code>#&#91;derive(Clone, Copy)&#93;</code> | Compiler attribute controlling the following declaration. |
| 25 | <code>pub struct PonderCredit {</code> | Declare the struct PonderCredit used by this module. |
| 26 | <code>    pub seconds: Duration,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 27 | <code>    pub depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 28 | <code>    pub score: Option&lt;i32&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 29 | <code>    pub deteriorating: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 30 | <code>    pub unstable: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 31 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 32 | <code></code> | Blank line separating related declarations or steps. |
| 33 | <code>pub struct SearchControl {</code> | Declare the struct SearchControl used by this module. |
| 34 | <code>    stop&#95;received: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 35 | <code>    credit&#95;depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 36 | <code>    hit&#95;kind: &amp;&#x27;static str,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 37 | <code>    commands: Receiver&lt;String&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 38 | <code>    pending: VecDeque&lt;String&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 39 | <code>    pub mode: Mode,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 40 | <code>    pub stopped: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 41 | <code>    started: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 42 | <code>    search&#95;id: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 43 | <code>    diagnostics&#95;started: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 44 | <code>    longest: f64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 45 | <code>    search&#95;started: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 46 | <code>    pub was&#95;ponder: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 47 | <code>    pub stop&#95;on&#95;hit: bool, // The ponder search has the wrong root for a hit</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 48 | <code>    hit&#95;time: Option&lt;Instant&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 49 | <code>    pub nodes: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 50 | <code>    completed&#95;depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 51 | <code>    hit&#95;nodes: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 52 | <code>    hit&#95;depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 53 | <code>    soft&#95;limit: f64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 54 | <code>    pub can&#95;reinvest: bool, // The clock holds a reserve for extra time after a hit</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 55 | <code>    pub source: &amp;&#x27;static str, // &quot;native&quot;, &quot;book&quot;, or &quot;tablebase&quot;</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 56 | <code>    score: Option&lt;i32&gt;,     // The score of the deepest mature iteration</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 57 | <code>    score&#95;depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 58 | <code>    deteriorating: bool, // The score fell by SCORE&#95;DROP between mature iterations</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 59 | <code>    unstable: bool,      // The best move changed in the latest mature iteration</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 60 | <code>    uncertain&#95;hit: bool, // The hit came on a shallow, falling, or changing result</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 61 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 62 | <code></code> | Blank line separating related declarations or steps. |
| 63 | <code>impl SearchControl {</code> | Begin the implementation of methods or a trait for the named type. |
| 64 | <code>    pub fn new() -&gt; Self {</code> | Declare new(); its parameters and return type define the interface. |
| 65 | <code>        diagnostics::initialize();</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 66 | <code>        let (sender, commands) = mpsc::channel();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 67 | <code>        std::thread::spawn(move &#124;&#124; {</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 68 | <code>            for line in std::io::stdin().lock().lines() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 69 | <code>                let Ok(line) = line else { break };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 70 | <code>                if sender.send(line).is&#95;err() {</code> | Test the condition and execute this branch only when it matches. |
| 71 | <code>                    return;</code> | Leave the current function with the displayed result. |
| 72 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 73 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code>            let &#95; = sender.send(&quot;quit&quot;.to&#95;string());</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 75 | <code>        });</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 76 | <code>        Self {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 77 | <code>            stop&#95;received: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 78 | <code>            credit&#95;depth: 1,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 79 | <code>            hit&#95;kind: &quot;none&quot;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 80 | <code>            commands,</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 81 | <code>            pending: VecDeque::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 82 | <code>            mode: Mode::Normal,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 83 | <code>            stopped: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 84 | <code>            started: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 85 | <code>            search&#95;id: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 86 | <code>            diagnostics&#95;started: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 87 | <code>            longest: f64::INFINITY,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 88 | <code>            search&#95;started: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 89 | <code>            was&#95;ponder: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 90 | <code>            stop&#95;on&#95;hit: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 91 | <code>            hit&#95;time: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 92 | <code>            nodes: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 93 | <code>            completed&#95;depth: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 94 | <code>            hit&#95;nodes: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 95 | <code>            hit&#95;depth: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 96 | <code>            soft&#95;limit: f64::INFINITY,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 97 | <code>            can&#95;reinvest: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 98 | <code>            source: &quot;native&quot;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 99 | <code>            score: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 100 | <code>            score&#95;depth: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 101 | <code>            deteriorating: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 102 | <code>            unstable: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 103 | <code>            uncertain&#95;hit: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 104 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 105 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 106 | <code></code> | Blank line separating related declarations or steps. |
| 107 | <code>    pub fn next&#95;command(&amp;mut self) -&gt; String {</code> | Declare next&#95;command(); its parameters and return type define the interface. |
| 108 | <code>        if let Some(line) = self.pending.pop&#95;front() {</code> | Test the condition and execute this branch only when it matches. |
| 109 | <code>            return line;</code> | Leave the current function with the displayed result. |
| 110 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 111 | <code>        let line = self.commands.recv().unwrap&#95;or&#95;else(&#124;&#95;&#124; &quot;quit&quot;.to&#95;string());</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 112 | <code>        diagnostics::command(&amp;line);</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 113 | <code>        line</code> | Evaluate or continue this expression in next&#95;command(); a final expression without a semicolon supplies its block&#x27;s value. |
| 114 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 115 | <code></code> | Blank line separating related declarations or steps. |
| 116 | <code>    pub fn log&#95;search(&amp;self, text: &amp;str) {</code> | Declare log&#95;search(); its parameters and return type define the interface. |
| 117 | <code>        if diagnostics::SEARCH&#95;ENABLED.load(Relaxed) {</code> | Test the condition and execute this branch only when it matches. |
| 118 | <code>            diagnostics::search&#95;log(&amp;format!(</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 119 | <code>                &quot;search={} wall&#95;ms={:.1} own&#95;ms={:.1} completed&#95;depth={} hit&#95;kind={} {text}&quot;,</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 120 | <code>                self.search&#95;id,</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 121 | <code>                self.diagnostics&#95;started.elapsed().as&#95;secs&#95;f64() &#42; 1000.0,</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 122 | <code>                self.elapsed() &#42; 1000.0,</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 123 | <code>                self.completed&#95;depth,</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 124 | <code>                self.hit&#95;kind</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 125 | <code>            ));</code> | Evaluate or continue this expression in log&#95;search(); a final expression without a semicolon supplies its block&#x27;s value. |
| 126 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 127 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 128 | <code></code> | Blank line separating related declarations or steps. |
| 129 | <code>    pub fn begin(&amp;mut self, mode: Mode, longest: f64) {</code> | Declare begin(); its parameters and return type define the interface. |
| 130 | <code>        self.mode = mode;</code> | Update the named state using the expression and assignment operator shown. |
| 131 | <code>        self.stopped = false;</code> | Update the named state using the expression and assignment operator shown. |
| 132 | <code>        self.stop&#95;received = false;</code> | Update the named state using the expression and assignment operator shown. |
| 133 | <code>        self.credit&#95;depth = 1;</code> | Update the named state using the expression and assignment operator shown. |
| 134 | <code>        self.hit&#95;kind = &quot;none&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 135 | <code>        self.started = Instant::now();</code> | Update the named state using the expression and assignment operator shown. |
| 136 | <code>        self.search&#95;id += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 137 | <code>        self.diagnostics&#95;started = self.started;</code> | Update the named state using the expression and assignment operator shown. |
| 138 | <code>        self.longest = longest;</code> | Update the named state using the expression and assignment operator shown. |
| 139 | <code>        self.search&#95;started = self.started;</code> | Update the named state using the expression and assignment operator shown. |
| 140 | <code>        self.was&#95;ponder = mode == Mode::Ponder;</code> | Update the named state using the expression and assignment operator shown. |
| 141 | <code>        self.stop&#95;on&#95;hit = false;</code> | Update the named state using the expression and assignment operator shown. |
| 142 | <code>        self.hit&#95;time = None;</code> | Update the named state using the expression and assignment operator shown. |
| 143 | <code>        self.nodes = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 144 | <code>        self.completed&#95;depth = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 145 | <code>        self.hit&#95;nodes = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 146 | <code>        self.hit&#95;depth = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 147 | <code>        self.soft&#95;limit = f64::INFINITY;</code> | Update the named state using the expression and assignment operator shown. |
| 148 | <code>        self.can&#95;reinvest = false;</code> | Update the named state using the expression and assignment operator shown. |
| 149 | <code>        self.source = &quot;native&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 150 | <code>        self.score = None;</code> | Update the named state using the expression and assignment operator shown. |
| 151 | <code>        self.score&#95;depth = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 152 | <code>        self.deteriorating = false;</code> | Update the named state using the expression and assignment operator shown. |
| 153 | <code>        self.unstable = false;</code> | Update the named state using the expression and assignment operator shown. |
| 154 | <code>        self.uncertain&#95;hit = false;</code> | Update the named state using the expression and assignment operator shown. |
| 155 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 156 | <code></code> | Blank line separating related declarations or steps. |
| 157 | <code>    fn handle(&amp;mut self, line: String) {</code> | Declare handle(); its parameters and return type define the interface. |
| 158 | <code>        diagnostics::command(&amp;line);</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 159 | <code>        match line.split&#95;whitespace().next() {</code> | Select an arm by matching the expression against the listed patterns. |
| 160 | <code>            Some(&quot;isready&quot;) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 161 | <code>                let mut out = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 162 | <code>                let &#95; = writeln!(out, &quot;readyok&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 163 | <code>                let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 164 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 165 | <code>            Some(&quot;ponderhit&quot;) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 166 | <code>                if self.mode == Mode::Ponder {</code> | Test the condition and execute this branch only when it matches. |
| 167 | <code>                    self.mode = Mode::Normal;</code> | Update the named state using the expression and assignment operator shown. |
| 168 | <code>                    self.started = Instant::now();</code> | Update the named state using the expression and assignment operator shown. |
| 169 | <code>                    self.hit&#95;time = Some(self.started);</code> | Update the named state using the expression and assignment operator shown. |
| 170 | <code>                    self.hit&#95;kind = &quot;uci&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 171 | <code>                    self.hit&#95;nodes = self.nodes;</code> | Update the named state using the expression and assignment operator shown. |
| 172 | <code>                    self.hit&#95;depth = self.completed&#95;depth;</code> | Update the named state using the expression and assignment operator shown. |
| 173 | <code>                    self.uncertain&#95;hit =</code> | Evaluate or continue this expression in handle(); a final expression without a semicolon supplies its block&#x27;s value. |
| 174 | <code>                        self.hit&#95;depth &lt; SHALLOW&#95;DEPTH &#124;&#124; self.deteriorating &#124;&#124; self.unstable;</code> | Evaluate or continue this expression in handle(); a final expression without a semicolon supplies its block&#x27;s value. |
| 175 | <code>                    self.log&#95;search(&amp;format!(&quot;ponderhit hit&#95;nodes={}&quot;, self.hit&#95;nodes));</code> | Evaluate or continue this expression in handle(); a final expression without a semicolon supplies its block&#x27;s value. |
| 176 | <code>                    // A search of the position before the reply ends at the hit, and</code> | Source explanation: A search of the position before the reply ends at the hit, and |
| 177 | <code>                    // the engine then searches the position the reply reached</code> | Source explanation: the engine then searches the position the reply reached |
| 178 | <code>                    if self.stop&#95;on&#95;hit {</code> | Test the condition and execute this branch only when it matches. |
| 179 | <code>                        self.stopped = true;</code> | Update the named state using the expression and assignment operator shown. |
| 180 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 181 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 183 | <code>            Some(&quot;stop&quot;) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 184 | <code>                self.stopped = true;</code> | Update the named state using the expression and assignment operator shown. |
| 185 | <code>                self.stop&#95;received = true;</code> | Update the named state using the expression and assignment operator shown. |
| 186 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 187 | <code>            Some(&quot;position&quot; &#124; &quot;go&quot; &#124; &quot;setoption&quot; &#124; &quot;ucinewgame&quot; &#124; &quot;quit&quot;) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 188 | <code>                self.pending.push&#95;back(line);</code> | Evaluate or continue this expression in handle(); a final expression without a semicolon supplies its block&#x27;s value. |
| 189 | <code>                self.stopped = true;</code> | Update the named state using the expression and assignment operator shown. |
| 190 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 191 | <code>            &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 192 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 193 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 194 | <code></code> | Blank line separating related declarations or steps. |
| 195 | <code>    pub fn poll(&amp;mut self, nodes: u64) -&gt; bool {</code> | Declare poll(); its parameters and return type define the interface. |
| 196 | <code>        self.nodes = nodes;</code> | Update the named state using the expression and assignment operator shown. |
| 197 | <code>        while !self.stopped {</code> | Repeat this block while its condition remains true. |
| 198 | <code>            let Ok(line) = self.commands.try&#95;recv() else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 199 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 200 | <code>            };</code> | Close the preceding block, expression, call, or collection. |
| 201 | <code>            self.handle(line);</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 202 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 203 | <code>        // A hit can use a completed iteration without waiting for a deeper one</code> | Source explanation: A hit can use a completed iteration without waiting for a deeper one |
| 204 | <code>        self.stopped</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 205 | <code>            &#124;&#124; (self.mode == Mode::Normal</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 206 | <code>                &amp;&amp; (self.elapsed() &gt;= self.longest</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 207 | <code>                    &#124;&#124; (self.was&#95;ponder</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 208 | <code>                        &amp;&amp; self.completed&#95;depth &gt;= self.credit&#95;depth</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 209 | <code>                        &amp;&amp; self.search&#95;started.elapsed().as&#95;secs&#95;f64() &gt;= self.soft&#95;limit</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 210 | <code>                        &amp;&amp; self.hit&#95;finished())))</code> | Evaluate or continue this expression in poll(); a final expression without a semicolon supplies its block&#x27;s value. |
| 211 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 212 | <code></code> | Blank line separating related declarations or steps. |
| 213 | <code>    /// Reserve a quarter of the adjusted plan after a hit, within the hard limit.</code> | Source explanation: Reserve a quarter of the adjusted plan after a hit, within the hard limit. |
| 214 | <code>    fn hit&#95;minimum(&amp;self) -&gt; f64 {</code> | Declare hit&#95;minimum(); its parameters and return type define the interface. |
| 215 | <code>        (self.soft&#95;limit / 2.0).min(self.longest / 4.0)</code> | Evaluate or continue this expression in hit&#95;minimum(); a final expression without a semicolon supplies its block&#x27;s value. |
| 216 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 217 | <code></code> | Blank line separating related declarations or steps. |
| 218 | <code>    /// Return true when a hit earns extra time: the clock holds a reserve and the</code> | Source explanation: Return true when a hit earns extra time: the clock holds a reserve and the |
| 219 | <code>    /// result is shallow, falling, or changing.</code> | Source explanation: result is shallow, falling, or changing. |
| 220 | <code>    fn reinvest(&amp;self) -&gt; bool {</code> | Declare reinvest(); its parameters and return type define the interface. |
| 221 | <code>        self.can&#95;reinvest &amp;&amp; (self.uncertain&#95;hit &#124;&#124; self.deteriorating &#124;&#124; self.unstable)</code> | Evaluate or continue this expression in reinvest(); a final expression without a semicolon supplies its block&#x27;s value. |
| 222 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 223 | <code></code> | Blank line separating related declarations or steps. |
| 224 | <code>    /// Return true when the search has spent enough of its own clock after a hit. A</code> | Source explanation: Return true when the search has spent enough of its own clock after a hit. A |
| 225 | <code>    /// stable hit needs the quarter-plan reserve. An uncertain hit reserves half the</code> | Source explanation: stable hit needs the quarter-plan reserve. An uncertain hit reserves half the |
| 226 | <code>    /// plan and aims for one more completed depth, within one full plan and half the</code> | Source explanation: plan and aims for one more completed depth, within one full plan and half the |
| 227 | <code>    /// hard budget.</code> | Source explanation: hard budget. |
| 228 | <code>    fn hit&#95;finished(&amp;self) -&gt; bool {</code> | Declare hit&#95;finished(); its parameters and return type define the interface. |
| 229 | <code>        if !self.reinvest() {</code> | Test the condition and execute this branch only when it matches. |
| 230 | <code>            return self.elapsed() &gt;= self.hit&#95;minimum();</code> | Leave the current function with the displayed result. |
| 231 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 232 | <code>        let minimum = self.soft&#95;limit.min(self.longest / 2.0);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 233 | <code>        let limit = (2.0 &#42; self.soft&#95;limit).min(self.longest / 2.0);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 234 | <code>        self.elapsed() &gt;= minimum</code> | Evaluate or continue this expression in hit&#95;finished(); a final expression without a semicolon supplies its block&#x27;s value. |
| 235 | <code>            &amp;&amp; (self.completed&#95;depth &gt; self.hit&#95;depth &#124;&#124; self.elapsed() &gt;= limit)</code> | Evaluate or continue this expression in hit&#95;finished(); a final expression without a semicolon supplies its block&#x27;s value. |
| 236 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 237 | <code></code> | Blank line separating related declarations or steps. |
| 238 | <code>    /// Apply the soft limit without bypassing the thinking time a hit reserves.</code> | Source explanation: Apply the soft limit without bypassing the thinking time a hit reserves. |
| 239 | <code>    pub fn soft&#95;finished(&amp;self, target: f64) -&gt; bool {</code> | Declare soft&#95;finished(); its parameters and return type define the interface. |
| 240 | <code>        self.elapsed() &gt; target</code> | Evaluate or continue this expression in soft&#95;finished(); a final expression without a semicolon supplies its block&#x27;s value. |
| 241 | <code>            &amp;&amp; (!self.was&#95;ponder</code> | Evaluate or continue this expression in soft&#95;finished(); a final expression without a semicolon supplies its block&#x27;s value. |
| 242 | <code>                &#124;&#124; (self.completed&#95;depth &gt;= self.credit&#95;depth &amp;&amp; self.hit&#95;finished()))</code> | Evaluate or continue this expression in soft&#95;finished(); a final expression without a semicolon supplies its block&#x27;s value. |
| 243 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 244 | <code></code> | Blank line separating related declarations or steps. |
| 245 | <code>    /// Remember completed ponder work only after an explicit stop without a hit, and</code> | Source explanation: Remember completed ponder work only after an explicit stop without a hit, and |
| 246 | <code>    /// only for a native search: a book move took no thinking.</code> | Source explanation: only for a native search: a book move took no thinking. |
| 247 | <code>    pub fn ponder&#95;credit(&amp;self) -&gt; Option&lt;PonderCredit&gt; {</code> | Declare ponder&#95;credit(); its parameters and return type define the interface. |
| 248 | <code>        if self.was&#95;ponder</code> | Test the condition and execute this branch only when it matches. |
| 249 | <code>            &amp;&amp; self.hit&#95;time.is&#95;none()</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 250 | <code>            &amp;&amp; self.stop&#95;received</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 251 | <code>            &amp;&amp; self.source == &quot;native&quot;</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 252 | <code>        {</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 253 | <code>            Some(PonderCredit {</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 254 | <code>                seconds: self.search&#95;started.elapsed(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 255 | <code>                depth: self.completed&#95;depth,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 256 | <code>                score: self.score,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 257 | <code>                deteriorating: self.deteriorating,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 258 | <code>                unstable: self.unstable,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 259 | <code>            })</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 260 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 261 | <code>            None</code> | Evaluate or continue this expression in ponder&#95;credit(); a final expression without a semicolon supplies its block&#x27;s value. |
| 262 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 263 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 264 | <code></code> | Blank line separating related declarations or steps. |
| 265 | <code>    /// Credit a matching stopped search after recovering its completed depth. The</code> | Source explanation: Credit a matching stopped search after recovering its completed depth. The |
| 266 | <code>    /// score and the signs of doubt of that search carry over.</code> | Source explanation: score and the signs of doubt of that search carry over. |
| 267 | <code>    pub fn credit&#95;ponder(&amp;mut self, credit: PonderCredit) {</code> | Declare credit&#95;ponder(); its parameters and return type define the interface. |
| 268 | <code>        self.was&#95;ponder = true;</code> | Update the named state using the expression and assignment operator shown. |
| 269 | <code>        self.credit&#95;depth = credit.depth.max(1);</code> | Update the named state using the expression and assignment operator shown. |
| 270 | <code>        self.search&#95;started = self.started - credit.seconds;</code> | Update the named state using the expression and assignment operator shown. |
| 271 | <code>        self.hit&#95;time = Some(self.started);</code> | Update the named state using the expression and assignment operator shown. |
| 272 | <code>        self.hit&#95;depth = credit.depth;</code> | Update the named state using the expression and assignment operator shown. |
| 273 | <code>        self.hit&#95;kind = &quot;stop&#95;go&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 274 | <code>        self.score = credit.score;</code> | Update the named state using the expression and assignment operator shown. |
| 275 | <code>        self.score&#95;depth = credit.depth;</code> | Update the named state using the expression and assignment operator shown. |
| 276 | <code>        self.deteriorating = credit.deteriorating;</code> | Update the named state using the expression and assignment operator shown. |
| 277 | <code>        self.unstable = credit.unstable;</code> | Update the named state using the expression and assignment operator shown. |
| 278 | <code>        self.uncertain&#95;hit =</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 279 | <code>            credit.depth &lt; SHALLOW&#95;DEPTH &#124;&#124; credit.deteriorating &#124;&#124; credit.unstable;</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 280 | <code>        self.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 281 | <code>            &quot;ponder&#95;credit credited&#95;ms={:.1} hit&#95;depth={}&quot;,</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 282 | <code>            credit.seconds.as&#95;secs&#95;f64() &#42; 1000.0,</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 283 | <code>            credit.depth</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 284 | <code>        ));</code> | Evaluate or continue this expression in credit&#95;ponder(); a final expression without a semicolon supplies its block&#x27;s value. |
| 285 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 286 | <code></code> | Blank line separating related declarations or steps. |
| 287 | <code>    /// Search the position a predicted reply reached, after a hit ended the ponder</code> | Source explanation: Search the position a predicted reply reached, after a hit ended the ponder |
| 288 | <code>    /// search of the position before it. The new search first recovers one depth less</code> | Source explanation: search of the position before it. The new search first recovers one depth less |
| 289 | <code>    /// than the ponder search completed, and the ponder time still counts toward the</code> | Source explanation: than the ponder search completed, and the ponder time still counts toward the |
| 290 | <code>    /// soft target. Scores of the earlier root belong to the other side, so the</code> | Source explanation: soft target. Scores of the earlier root belong to the other side, so the |
| 291 | <code>    /// signs of doubt start fresh.</code> | Source explanation: signs of doubt start fresh. |
| 292 | <code>    pub fn continue&#95;after&#95;hit(&amp;mut self) {</code> | Declare continue&#95;after&#95;hit(); its parameters and return type define the interface. |
| 293 | <code>        self.stopped = false;</code> | Update the named state using the expression and assignment operator shown. |
| 294 | <code>        self.stop&#95;on&#95;hit = false;</code> | Update the named state using the expression and assignment operator shown. |
| 295 | <code>        self.credit&#95;depth = (self.hit&#95;depth - 1).max(1);</code> | Update the named state using the expression and assignment operator shown. |
| 296 | <code>        self.hit&#95;depth = self.credit&#95;depth;</code> | Update the named state using the expression and assignment operator shown. |
| 297 | <code>        self.completed&#95;depth = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 298 | <code>        self.score = None;</code> | Update the named state using the expression and assignment operator shown. |
| 299 | <code>        self.score&#95;depth = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 300 | <code>        self.deteriorating = false;</code> | Update the named state using the expression and assignment operator shown. |
| 301 | <code>        self.unstable = false;</code> | Update the named state using the expression and assignment operator shown. |
| 302 | <code>        self.uncertain&#95;hit = self.hit&#95;depth &lt; SHALLOW&#95;DEPTH;</code> | Update the named state using the expression and assignment operator shown. |
| 303 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 304 | <code></code> | Blank line separating related declarations or steps. |
| 305 | <code>    pub fn wait(&amp;mut self) {</code> | Declare wait(); its parameters and return type define the interface. |
| 306 | <code>        while self.mode != Mode::Normal &amp;&amp; !self.stopped {</code> | Repeat this block while its condition remains true. |
| 307 | <code>            let line = self.commands.recv().unwrap&#95;or&#95;else(&#124;&#95;&#124; &quot;quit&quot;.to&#95;string());</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 308 | <code>            self.handle(line);</code> | Evaluate or continue this expression in wait(); a final expression without a semicolon supplies its block&#x27;s value. |
| 309 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 310 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 311 | <code></code> | Blank line separating related declarations or steps. |
| 312 | <code>    pub fn elapsed(&amp;self) -&gt; f64 {</code> | Declare elapsed(); its parameters and return type define the interface. |
| 313 | <code>        if self.mode == Mode::Normal {</code> | Test the condition and execute this branch only when it matches. |
| 314 | <code>            self.started.elapsed().as&#95;secs&#95;f64()</code> | Evaluate or continue this expression in elapsed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 315 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 316 | <code>            0.0</code> | Evaluate or continue this expression in elapsed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 317 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 318 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 319 | <code></code> | Blank line separating related declarations or steps. |
| 320 | <code>    /// Record a completed depth, the soft target, the score, and whether the best</code> | Source explanation: Record a completed depth, the soft target, the score, and whether the best |
| 321 | <code>    /// move changed in this iteration.</code> | Source explanation: move changed in this iteration. |
| 322 | <code>    pub fn completed(&amp;mut self, depth: i32, soft&#95;limit: f64, score: i32, changed: bool) {</code> | Declare completed(); its parameters and return type define the interface. |
| 323 | <code>        self.completed&#95;depth = depth;</code> | Update the named state using the expression and assignment operator shown. |
| 324 | <code>        self.soft&#95;limit = soft&#95;limit;</code> | Update the named state using the expression and assignment operator shown. |
| 325 | <code>        // The shallow iterations a Lucas restart replays keep the deeper score</code> | Source explanation: The shallow iterations a Lucas restart replays keep the deeper score |
| 326 | <code>        if depth &gt;= MATURE&#95;DEPTH.max(self.score&#95;depth) {</code> | Test the condition and execute this branch only when it matches. |
| 327 | <code>            if let Some(last) = self.score</code> | Test the condition and execute this branch only when it matches. |
| 328 | <code>                &amp;&amp; last - score &gt;= SCORE&#95;DROP</code> | Evaluate or continue this expression in completed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 329 | <code>            {</code> | Evaluate or continue this expression in completed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 330 | <code>                self.deteriorating = true;</code> | Update the named state using the expression and assignment operator shown. |
| 331 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 332 | <code>            self.unstable = changed;</code> | Update the named state using the expression and assignment operator shown. |
| 333 | <code>            self.score = Some(score);</code> | Update the named state using the expression and assignment operator shown. |
| 334 | <code>            self.score&#95;depth = depth;</code> | Update the named state using the expression and assignment operator shown. |
| 335 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 336 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 337 | <code></code> | Blank line separating related declarations or steps. |
| 338 | <code>    /// Report ponder work separately from time spent on our own clock.</code> | Source explanation: Report ponder work separately from time spent on our own clock. |
| 339 | <code>    pub fn report(&amp;self) {</code> | Declare report(); its parameters and return type define the interface. |
| 340 | <code>        if !self.was&#95;ponder {</code> | Test the condition and execute this branch only when it matches. |
| 341 | <code>            return;</code> | Leave the current function with the displayed result. |
| 342 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 343 | <code>        let end = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 344 | <code>        let ponder&#95;end = self.hit&#95;time.unwrap&#95;or(end);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 345 | <code>        let outcome = if self.hit&#95;time.is&#95;some() {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 346 | <code>            &quot;hit&quot;</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 347 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 348 | <code>            &quot;stopped&quot;</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 349 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 350 | <code>        let own&#95;seconds = self.hit&#95;time.map&#95;or(0.0, &#124;hit&#124; (end - hit).as&#95;secs&#95;f64());</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 351 | <code>        let ponder&#95;ms = (ponder&#95;end - self.search&#95;started).as&#95;secs&#95;f64() &#42; 1000.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 352 | <code>        let hit&#95;cap&#95;ms = if self.soft&#95;limit.is&#95;finite() {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 353 | <code>            (2.0 &#42; self.soft&#95;limit).min(self.longest / 2.0) &#42; 1000.0</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 354 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 355 | <code>            0.0</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 356 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 357 | <code>        let text = format!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 358 | <code>            &quot;info string ponder outcome={outcome} ponder&#95;ms={ponder&#95;ms:.1} hit&#95;depth={} hit&#95;nodes={} final&#95;depth={} final&#95;nodes={} own&#95;ms={:.1} hit&#95;kind={} reinvest={} shallow&#95;hit={} deteriorating={} unstable={} hit&#95;cap&#95;ms={hit&#95;cap&#95;ms:.1}&quot;,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 359 | <code>            self.hit&#95;depth,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 360 | <code>            self.hit&#95;nodes,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 361 | <code>            self.completed&#95;depth,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 362 | <code>            self.nodes,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 363 | <code>            own&#95;seconds &#42; 1000.0,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 364 | <code>            self.hit&#95;kind,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 365 | <code>            u8::from(self.source == &quot;native&quot; &amp;&amp; self.reinvest()),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 366 | <code>            u8::from(self.hit&#95;depth &lt; SHALLOW&#95;DEPTH),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 367 | <code>            u8::from(self.deteriorating),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 368 | <code>            u8::from(self.unstable)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 369 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 370 | <code>        let mut out = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 371 | <code>        let &#95; = writeln!(out, &quot;{text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 372 | <code>        let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 373 | <code>        diagnostics::ponder&#95;log(&amp;format!(&quot;search={} {text}&quot;, self.search&#95;id));</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 374 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 375 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### table_metrics.rs

Collect transposition-table usage and replacement measurements.

[Open source](src/table_metrics.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Worker-local table counters; no shared writes in the recursive search.</code> | Source explanation: Worker-local table counters; no shared writes in the recursive search. |
| 2 | <code></code> | Blank line separating related declarations or steps. |
| 3 | <code>#&#91;derive(Clone, Copy, Default)&#93;</code> | Compiler attribute controlling the following declaration. |
| 4 | <code>pub struct TableMetrics {</code> | Declare the struct TableMetrics used by this module. |
| 5 | <code>    pub probes: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 6 | <code>    pub hits: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 7 | <code>    pub cutoffs: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 8 | <code>    pub stores: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 9 | <code>    pub replacements: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 10 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 11 | <code></code> | Blank line separating related declarations or steps. |
| 12 | <code>#&#91;allow(dead&#95;code)&#93;</code> | Compiler attribute controlling the following declaration. |
| 13 | <code>impl TableMetrics {</code> | Begin the implementation of methods or a trait for the named type. |
| 14 | <code>    pub fn add(&amp;mut self, other: Self) {</code> | Declare add(); its parameters and return type define the interface. |
| 15 | <code>        self.probes += other.probes;</code> | Update the named state using the expression and assignment operator shown. |
| 16 | <code>        self.hits += other.hits;</code> | Update the named state using the expression and assignment operator shown. |
| 17 | <code>        self.cutoffs += other.cutoffs;</code> | Update the named state using the expression and assignment operator shown. |
| 18 | <code>        self.stores += other.stores;</code> | Update the named state using the expression and assignment operator shown. |
| 19 | <code>        self.replacements += other.replacements;</code> | Update the named state using the expression and assignment operator shown. |
| 20 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 21 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 22 | <code></code> | Blank line separating related declarations or steps. |
| 23 | <code>impl std::fmt::Display for TableMetrics {</code> | Begin the implementation of methods or a trait for the named type. |
| 24 | <code>    fn fmt(&amp;self, out: &amp;mut std::fmt::Formatter&lt;&#x27;&#95;&gt;) -&gt; std::fmt::Result {</code> | Declare fmt(); its parameters and return type define the interface. |
| 25 | <code>        write!(</code> | Format and send text to the output destination shown. |
| 26 | <code>            out,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 27 | <code>            &quot;tt&#95;probes={} tt&#95;hits={} tt&#95;cutoffs={} tt&#95;stores={} tt&#95;replacements={} tt&#95;hit&#95;pct={:.2} tt&#95;cutoff&#95;pct={:.2} tt&#95;replacement&#95;pct={:.2}&quot;,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 28 | <code>            self.probes,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 29 | <code>            self.hits,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 30 | <code>            self.cutoffs,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 31 | <code>            self.stores,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 32 | <code>            self.replacements,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 33 | <code>            100.0 &#42; self.hits as f64 / self.probes.max(1) as f64,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 34 | <code>            100.0 &#42; self.cutoffs as f64 / self.probes.max(1) as f64,</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 35 | <code>            100.0 &#42; self.replacements as f64 / self.stores.max(1) as f64</code> | Evaluate or continue this expression in fmt(); a final expression without a semicolon supplies its block&#x27;s value. |
| 36 | <code>        )</code> | Close the preceding block, expression, call, or collection. |
| 37 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 38 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### tablebase.rs

Bounded root-only HTTPS advice, response validation, caching, and fallback.

[Open source](src/tablebase.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Query Lichess only at the root, keeping FEN, HTTPS, and JSON at the boundary.</code> | Source explanation: Query Lichess only at the root, keeping FEN, HTTPS, and JSON at the boundary. |
| 2 | <code></code> | Blank line separating related declarations or steps. |
| 3 | <code>use std::collections::{HashMap, HashSet};</code> | Bring the named items into scope; no chess search runs here. |
| 4 | <code>use std::io::Read;</code> | Bring the named items into scope; no chess search runs here. |
| 5 | <code>use std::sync::mpsc::{self, Receiver};</code> | Bring the named items into scope; no chess search runs here. |
| 6 | <code>use std::time::{Duration, Instant, SystemTime};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code></code> | Blank line separating related declarations or steps. |
| 8 | <code>use serde&#95;json::Value;</code> | Bring the named items into scope; no chess search runs here. |
| 9 | <code></code> | Blank line separating related declarations or steps. |
| 10 | <code>use crate::attacks::in&#95;check;</code> | Bring the named items into scope; no chess search runs here. |
| 11 | <code>use crate::board::{Move, NO&#95;MOVE, Position, WHITE, move&#95;text};</code> | Bring the named items into scope; no chess search runs here. |
| 12 | <code>use crate::make&#95;move::make&#95;move;</code> | Bring the named items into scope; no chess search runs here. |
| 13 | <code>use crate::move&#95;generation::{MoveList, generate&#95;moves};</code> | Bring the named items into scope; no chess search runs here. |
| 14 | <code></code> | Blank line separating related declarations or steps. |
| 15 | <code>pub const ENDPOINT: &amp;str = &quot;https://tablebase.lichess.org/standard&quot;;</code> | Define ENDPOINT, including its explicit type and initial value. |
| 16 | <code>const MAX&#95;BYTES: u64 = 65&#95;536; // Bound the JSON response held in memory</code> | Define MAX&#95;BYTES, including its explicit type and initial value. |
| 17 | <code>const CACHE&#95;SIZE: usize = 256; // Positions retained in this engine process</code> | Define CACHE&#95;SIZE, including its explicit type and initial value. |
| 18 | <code>const MAX&#95;WAIT: f64 = 1.0; // At most one second and one quarter of the move budget</code> | Define MAX&#95;WAIT, including its explicit type and initial value. |
| 19 | <code>const MIN&#95;WAIT: f64 = 0.02; // Very short moves use native search immediately</code> | Define MIN&#95;WAIT, including its explicit type and initial value. |
| 20 | <code></code> | Blank line separating related declarations or steps. |
| 21 | <code>type Response = (Option&lt;Value&gt;, Instant);</code> | Declare the type Response used by this module. |
| 22 | <code></code> | Blank line separating related declarations or steps. |
| 23 | <code>/// Serialize the native board and actual halfmove counter for one API request.</code> | Source explanation: Serialize the native board and actual halfmove counter for one API request. |
| 24 | <code>pub fn position&#95;fen(position: &amp;Position) -&gt; String {</code> | Declare position&#95;fen(); its parameters and return type define the interface. |
| 25 | <code>    let mut text = String::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 26 | <code>    // Row 0 is rank 8 and column 0 is file a, exactly the order FEN uses.</code> | Source explanation: Row 0 is rank 8 and column 0 is file a, exactly the order FEN uses. |
| 27 | <code>    for row in 0..8 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 28 | <code>        if row &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 29 | <code>            text.push(&#x27;/&#x27;);</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 30 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 31 | <code>        let mut gap = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 32 | <code>        for col in 0..8 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 33 | <code>            let piece = position.board&#91;row &#42; 8 + col&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 34 | <code>            if piece == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 35 | <code>                gap += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 36 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 37 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 38 | <code>            if gap &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 39 | <code>                text.push&#95;str(&amp;gap.to&#95;string());</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 40 | <code>                gap = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 41 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code>            let letter = b&quot;.pnbrqk&quot;&#91;(piece &amp; 7) as usize&#93; as char;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 43 | <code>            text.push(if piece &amp; WHITE != 0 {</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 44 | <code>                letter.to&#95;ascii&#95;uppercase()</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 45 | <code>            } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 46 | <code>                letter</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 47 | <code>            });</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 48 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 49 | <code>        if gap &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 50 | <code>            text.push&#95;str(&amp;gap.to&#95;string());</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 51 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 53 | <code>    let mut rights = String::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 54 | <code>    for (letter, bit) in &#91;(&#x27;K&#x27;, 1), (&#x27;Q&#x27;, 2), (&#x27;k&#x27;, 4), (&#x27;q&#x27;, 8)&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 55 | <code>        if position.castling &amp; bit != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 56 | <code>            rights.push(letter);</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 58 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 59 | <code>    if rights.is&#95;empty() {</code> | Test the condition and execute this branch only when it matches. |
| 60 | <code>        rights.push(&#x27;-&#x27;);</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 61 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 62 | <code>    let target = if position.en&#95;passant &lt; 0 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 63 | <code>        &quot;-&quot;.to&#95;string()</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 64 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 65 | <code>        let square = position.en&#95;passant as u8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 66 | <code>        format!(</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 67 | <code>            &quot;{}{}&quot;,</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 68 | <code>            (b&#x27;a&#x27; + square % 8) as char,</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 69 | <code>            (b&#x27;8&#x27; - square / 8) as char</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 70 | <code>        )</code> | Close the preceding block, expression, call, or collection. |
| 71 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 72 | <code>    // Fullmove number does not affect a probe. The engine does not store it.</code> | Source explanation: Fullmove number does not affect a probe. The engine does not store it. |
| 73 | <code>    format!(</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 74 | <code>        &quot;{text} {} {rights} {target} {} 1&quot;,</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 75 | <code>        if position.white { &quot;w&quot; } else { &quot;b&quot; },</code> | Test the condition and execute this branch only when it matches. |
| 76 | <code>        position.halfmove</code> | Evaluate or continue this expression in position&#95;fen(); a final expression without a semicolon supplies its block&#x27;s value. |
| 77 | <code>    )</code> | Close the preceding block, expression, call, or collection. |
| 78 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 79 | <code></code> | Blank line separating related declarations or steps. |
| 80 | <code>/// Probe only small positions without castling rights or repeated history.</code> | Source explanation: Probe only small positions without castling rights or repeated history. |
| 81 | <code>pub fn eligible(position: &amp;Position, history: &amp;&#91;u64&#93;) -&gt; bool {</code> | Declare eligible(); its parameters and return type define the interface. |
| 82 | <code>    if position.castling != 0 &#124;&#124; position.halfmove &gt;= 100 &#124;&#124; position.occupied().count&#95;ones() &gt; 7 {</code> | Test the condition and execute this branch only when it matches. |
| 83 | <code>        return false;</code> | Leave the current function with the displayed result. |
| 84 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 85 | <code>    let mut seen = HashSet::from(&#91;position.key&#93;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 86 | <code>    let start = history</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 87 | <code>        .len()</code> | Evaluate or continue this expression in eligible(); a final expression without a semicolon supplies its block&#x27;s value. |
| 88 | <code>        .saturating&#95;sub(position.halfmove.max(0) as usize);</code> | Evaluate or continue this expression in eligible(); a final expression without a semicolon supplies its block&#x27;s value. |
| 89 | <code>    for key in &amp;history&#91;start..&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 90 | <code>        if !seen.insert(&#42;key) {</code> | Test the condition and execute this branch only when it matches. |
| 91 | <code>            return false;</code> | Leave the current function with the displayed result. |
| 92 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 93 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 94 | <code>    true</code> | Evaluate or continue this expression in eligible(); a final expression without a semicolon supplies its block&#x27;s value. |
| 95 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code></code> | Blank line separating related declarations or steps. |
| 97 | <code>/// Map only definite API categories to the outcome under the fifty-move rule.</code> | Source explanation: Map only definite API categories to the outcome under the fifty-move rule. |
| 98 | <code>fn outcome(category: &amp;Value) -&gt; Option&lt;i32&gt; {</code> | Declare outcome(); its parameters and return type define the interface. |
| 99 | <code>    match category.as&#95;str()? {</code> | Select an arm by matching the expression against the listed patterns. |
| 100 | <code>        &quot;win&quot; =&gt; Some(1),</code> | Handle this matching pattern with the expression or block on its right. |
| 101 | <code>        &quot;loss&quot; =&gt; Some(-1),</code> | Handle this matching pattern with the expression or block on its right. |
| 102 | <code>        &quot;draw&quot; &#124; &quot;cursed-win&quot; &#124; &quot;blessed-loss&quot; =&gt; Some(0),</code> | Handle this matching pattern with the expression or block on its right. |
| 103 | <code>        &#95; =&gt; None,</code> | Handle this matching pattern with the expression or block on its right. |
| 104 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 105 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 106 | <code></code> | Blank line separating related declarations or steps. |
| 107 | <code>/// Accept the first ranked move only when its result and native legality agree.</code> | Source explanation: Accept the first ranked move only when its result and native legality agree. |
| 108 | <code>pub fn response&#95;move(position: &amp;Position, history: &amp;&#91;u64&#93;, data: &amp;Value) -&gt; Move {</code> | Declare response&#95;move(); its parameters and return type define the interface. |
| 109 | <code>    let Some(root&#95;outcome) = outcome(&amp;data&#91;&quot;category&quot;&#93;) else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 110 | <code>        return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 111 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 112 | <code>    let Some(first) = data&#91;&quot;moves&quot;&#93;.as&#95;array().and&#95;then(&#124;moves&#124; moves.first()) else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 113 | <code>        return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 114 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 115 | <code>    if outcome(&amp;first&#91;&quot;category&quot;&#93;) != Some(-root&#95;outcome) {</code> | Test the condition and execute this branch only when it matches. |
| 116 | <code>        return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 117 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 118 | <code>    let Some(text) = first&#91;&quot;uci&quot;&#93;.as&#95;str() else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 119 | <code>        return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 120 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 121 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 122 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in response&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 123 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 124 | <code>        if move&#95;text(mv) != text {</code> | Test the condition and execute this branch only when it matches. |
| 125 | <code>            continue;</code> | Skip the rest of this iteration and advance the loop. |
| 126 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 127 | <code>        let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 128 | <code>        if in&#95;check(&amp;child, position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 129 | <code>            return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 130 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 131 | <code>        let start = history</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 132 | <code>            .len()</code> | Evaluate or continue this expression in response&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 133 | <code>            .saturating&#95;sub(position.halfmove.max(0) as usize);</code> | Evaluate or continue this expression in response&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 134 | <code>        if child.halfmove &gt; 0 &amp;&amp; history&#91;start..&#93;.contains(&amp;child.key) {</code> | Test the condition and execute this branch only when it matches. |
| 135 | <code>            return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 136 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 137 | <code>        return mv;</code> | Leave the current function with the displayed result. |
| 138 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 139 | <code>    NO&#95;MOVE</code> | Evaluate or continue this expression in response&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 140 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 141 | <code></code> | Blank line separating related declarations or steps. |
| 142 | <code>/// Respect Retry-After seconds or an HTTP date, with at least a minute off.</code> | Source explanation: Respect Retry-After seconds or an HTTP date, with at least a minute off. |
| 143 | <code>pub fn retry&#95;delay(value: Option&lt;&amp;str&gt;) -&gt; Duration {</code> | Declare retry&#95;delay(); its parameters and return type define the interface. |
| 144 | <code>    let delay = value</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 145 | <code>        .and&#95;then(&#124;text&#124; {</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 146 | <code>            text.parse::&lt;u64&gt;()</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 147 | <code>                .ok()</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 148 | <code>                .map(Duration::from&#95;secs)</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 149 | <code>                .or&#95;else(&#124;&#124; {</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>                    httpdate::parse&#95;http&#95;date(text)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 151 | <code>                        .ok()?</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>                        .duration&#95;since(SystemTime::now())</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 153 | <code>                        .ok()</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 154 | <code>                })</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 155 | <code>        })</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 156 | <code>        .unwrap&#95;or(Duration::from&#95;secs(60));</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 157 | <code>    delay.max(Duration::from&#95;secs(60))</code> | Evaluate or continue this expression in retry&#95;delay(); a final expression without a semicolon supplies its block&#x27;s value. |
| 158 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 159 | <code></code> | Blank line separating related declarations or steps. |
| 160 | <code>/// Fetch one bounded response. TLS certificate validation stays enabled.</code> | Source explanation: Fetch one bounded response. TLS certificate validation stays enabled. |
| 161 | <code>fn fetch(fen: &amp;str, seconds: f64, endpoint: &amp;str) -&gt; Response {</code> | Declare fetch(); its parameters and return type define the interface. |
| 162 | <code>    let mut data = None;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 163 | <code>    let mut delay = Duration::from&#95;secs(5);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 164 | <code>    let result = (&#124;&#124; -&gt; Result&lt;(), Box&lt;dyn std::error::Error&gt;&gt; {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 165 | <code>        let client = reqwest::blocking::Client::builder()</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 166 | <code>            .timeout(Duration::from&#95;secs&#95;f64(seconds))</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 167 | <code>            .redirect(reqwest::redirect::Policy::none())</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 168 | <code>            .user&#95;agent(&quot;Remus6/1.0&quot;)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 169 | <code>            .build()?;</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 170 | <code>        let response = client</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 171 | <code>            .get(endpoint)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 172 | <code>            .query(&amp;&#91;(&quot;fen&quot;, fen)&#93;)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 173 | <code>            .header(&quot;Accept&quot;, &quot;application/json&quot;)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 174 | <code>            .send()?;</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 175 | <code>        if response.status().as&#95;u16() == 429 {</code> | Test the condition and execute this branch only when it matches. |
| 176 | <code>            delay = retry&#95;delay(</code> | Update the named state using the expression and assignment operator shown. |
| 177 | <code>                response</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 178 | <code>                    .headers()</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 179 | <code>                    .get(&quot;Retry-After&quot;)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 180 | <code>                    .and&#95;then(&#124;v&#124; v.to&#95;str().ok()),</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 181 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 182 | <code>            return Ok(());</code> | Leave the current function with the displayed result. |
| 183 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 184 | <code>        let mut body = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 185 | <code>        response</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 186 | <code>            .error&#95;for&#95;status()?</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 187 | <code>            .take(MAX&#95;BYTES + 1)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 188 | <code>            .read&#95;to&#95;end(&amp;mut body)?;</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 189 | <code>        if body.len() as u64 &lt;= MAX&#95;BYTES {</code> | Test the condition and execute this branch only when it matches. |
| 190 | <code>            let parsed: Value = serde&#95;json::from&#95;slice(&amp;body)?;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 191 | <code>            if parsed.is&#95;object() {</code> | Test the condition and execute this branch only when it matches. |
| 192 | <code>                data = Some(parsed);</code> | Update the named state using the expression and assignment operator shown. |
| 193 | <code>                delay = Duration::from&#95;secs(1);</code> | Update the named state using the expression and assignment operator shown. |
| 194 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 195 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 196 | <code>        Ok(())</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 197 | <code>    })();</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 198 | <code>    let &#95; = result; // A transport or JSON error selects native search.</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 199 | <code>    let now = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 200 | <code>    (</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 201 | <code>        data,</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 202 | <code>        now.checked&#95;add(delay)</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 203 | <code>            .unwrap&#95;or&#95;else(&#124;&#124; now + Duration::from&#95;secs(31&#95;536&#95;000)),</code> | Evaluate or continue this expression in fetch(); a final expression without a semicolon supplies its block&#x27;s value. |
| 204 | <code>    )</code> | Close the preceding block, expression, call, or collection. |
| 205 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 206 | <code></code> | Blank line separating related declarations or steps. |
| 207 | <code>/// One request at a time, a small cache, and a process-wide request cooldown.</code> | Source explanation: One request at a time, a small cache, and a process-wide request cooldown. |
| 208 | <code>pub struct Tablebase {</code> | Declare the struct Tablebase used by this module. |
| 209 | <code>    endpoint: String,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 210 | <code>    cache: HashMap&lt;String, Value&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 211 | <code>    pending: Option&lt;(String, Receiver&lt;Response&gt;)&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 212 | <code>    next&#95;request: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 213 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 214 | <code></code> | Blank line separating related declarations or steps. |
| 215 | <code>impl Tablebase {</code> | Begin the implementation of methods or a trait for the named type. |
| 216 | <code>    pub fn new(endpoint: &amp;str) -&gt; Self {</code> | Declare new(); its parameters and return type define the interface. |
| 217 | <code>        Self {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 218 | <code>            endpoint: endpoint.to&#95;string(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 219 | <code>            cache: HashMap::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 220 | <code>            pending: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 221 | <code>            next&#95;request: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 222 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 223 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code></code> | Blank line separating related declarations or steps. |
| 225 | <code>    /// Collect a late result by its own FEN, never by the current root position.</code> | Source explanation: Collect a late result by its own FEN, never by the current root position. |
| 226 | <code>    fn collect(&amp;mut self, seconds: f64) {</code> | Declare collect(); its parameters and return type define the interface. |
| 227 | <code>        let Some((fen, receiver)) = &amp;self.pending else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 228 | <code>            return;</code> | Leave the current function with the displayed result. |
| 229 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 230 | <code>        match receiver.recv&#95;timeout(Duration::from&#95;secs&#95;f64(seconds.max(0.0))) {</code> | Select an arm by matching the expression against the listed patterns. |
| 231 | <code>            Ok((data, next&#95;request)) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 232 | <code>                self.next&#95;request = next&#95;request;</code> | Update the named state using the expression and assignment operator shown. |
| 233 | <code>                if let Some(data) = data {</code> | Test the condition and execute this branch only when it matches. |
| 234 | <code>                    if self.cache.len() &gt;= CACHE&#95;SIZE {</code> | Test the condition and execute this branch only when it matches. |
| 235 | <code>                        self.cache.clear();</code> | Evaluate or continue this expression in collect(); a final expression without a semicolon supplies its block&#x27;s value. |
| 236 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 237 | <code>                    self.cache.insert(fen.clone(), data);</code> | Evaluate or continue this expression in collect(); a final expression without a semicolon supplies its block&#x27;s value. |
| 238 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 239 | <code>                self.pending = None;</code> | Update the named state using the expression and assignment operator shown. |
| 240 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 241 | <code>            Err(mpsc::RecvTimeoutError::Disconnected) =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 242 | <code>                self.pending = None;</code> | Update the named state using the expression and assignment operator shown. |
| 243 | <code>                self.next&#95;request = Instant::now() + Duration::from&#95;secs(5);</code> | Update the named state using the expression and assignment operator shown. |
| 244 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 245 | <code>            Err(mpsc::RecvTimeoutError::Timeout) =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 246 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 247 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 248 | <code></code> | Blank line separating related declarations or steps. |
| 249 | <code>    /// Wait at most a quarter of the move budget, then let native search continue.</code> | Source explanation: Wait at most a quarter of the move budget, then let native search continue. |
| 250 | <code>    pub fn lookup(&amp;mut self, position: &amp;Position, history: &amp;&#91;u64&#93;, longest: f64) -&gt; Move {</code> | Declare lookup(); its parameters and return type define the interface. |
| 251 | <code>        self.collect(0.0);</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 252 | <code>        if !eligible(position, history) {</code> | Test the condition and execute this branch only when it matches. |
| 253 | <code>            return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 254 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 255 | <code>        let fen = position&#95;fen(position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 256 | <code>        if let Some(data) = self.cache.get(&amp;fen) {</code> | Test the condition and execute this branch only when it matches. |
| 257 | <code>            return response&#95;move(position, history, data);</code> | Leave the current function with the displayed result. |
| 258 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 259 | <code>        let seconds = MAX&#95;WAIT.min(longest.max(0.0) / 4.0);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 260 | <code>        if self.pending.is&#95;some() &#124;&#124; Instant::now() &lt; self.next&#95;request &#124;&#124; seconds &lt; MIN&#95;WAIT {</code> | Test the condition and execute this branch only when it matches. |
| 261 | <code>            return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 262 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 263 | <code>        let (sender, receiver) = mpsc::channel();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 264 | <code>        let request&#95;fen = fen.clone();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 265 | <code>        let endpoint = self.endpoint.clone();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 266 | <code>        if std::thread::Builder::new()</code> | Test the condition and execute this branch only when it matches. |
| 267 | <code>            .spawn(move &#124;&#124; {</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 268 | <code>                let &#95; = sender.send(fetch(&amp;request&#95;fen, seconds, &amp;endpoint));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 269 | <code>            })</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 270 | <code>            .is&#95;err()</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 271 | <code>        {</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 272 | <code>            return NO&#95;MOVE;</code> | Leave the current function with the displayed result. |
| 273 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 274 | <code>        self.pending = Some((fen.clone(), receiver));</code> | Update the named state using the expression and assignment operator shown. |
| 275 | <code>        self.collect(seconds);</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 276 | <code>        self.cache</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 277 | <code>            .get(&amp;fen)</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 278 | <code>            .map&#95;or(NO&#95;MOVE, &#124;data&#124; response&#95;move(position, history, data))</code> | Evaluate or continue this expression in lookup(); a final expression without a semicolon supplies its block&#x27;s value. |
| 279 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 280 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### transposition_table.rs

Store and retrieve bounded search results using position keys.

[Open source](src/transposition_table.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Remember searched positions in four-entry, 64-byte buckets.</code> | Source explanation: Remember searched positions in four-entry, 64-byte buckets. |
| 2 | <code>//!</code> | Source explanation: |
| 3 | <code>//! The table holds 512 MiB of buckets, indexed with multiply-shift hashing. A full bucket replaces its</code> | Source explanation: The table holds 512 MiB of buckets, indexed with multiply-shift hashing. A full bucket replaces its |
| 4 | <code>//! least useful entry according to search age and depth.</code> | Source explanation: least useful entry according to search age and depth. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>use std::arch::x86&#95;64::{&#95;MM&#95;HINT&#95;T0, &#95;mm&#95;prefetch};</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use std::ffi::c&#95;void;</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code>use std::ptr;</code> | Bring the named items into scope; no chess search runs here. |
| 9 | <code></code> | Blank line separating related declarations or steps. |
| 10 | <code>use crate::board::{MATE&#95;SCORE, Move};</code> | Bring the named items into scope; no chess search runs here. |
| 11 | <code></code> | Blank line separating related declarations or steps. |
| 12 | <code>pub const EXACT: u8 = 0;</code> | Define EXACT, including its explicit type and initial value. |
| 13 | <code>pub const LOWER: u8 = 1;</code> | Define LOWER, including its explicit type and initial value. |
| 14 | <code>pub const UPPER: u8 = 2;</code> | Define UPPER, including its explicit type and initial value. |
| 15 | <code></code> | Blank line separating related declarations or steps. |
| 16 | <code>const TABLE&#95;BYTES: usize = 536&#95;870&#95;912; // Fixed 512 MiB cache</code> | Define TABLE&#95;BYTES, including its explicit type and initial value. |
| 17 | <code>const BUCKET&#95;COUNT: usize = TABLE&#95;BYTES / size&#95;of::&lt;Bucket&gt;();</code> | Define BUCKET&#95;COUNT, including its explicit type and initial value. |
| 18 | <code>const MEM&#95;COMMIT: u32 = 0x1000; // Back the region with Windows commit capacity</code> | Define MEM&#95;COMMIT, including its explicit type and initial value. |
| 19 | <code>const MEM&#95;RESERVE: u32 = 0x2000; // Reserve addresses for the table</code> | Define MEM&#95;RESERVE, including its explicit type and initial value. |
| 20 | <code>const MEM&#95;RELEASE: u32 = 0x8000; // Release the whole allocation on drop</code> | Define MEM&#95;RELEASE, including its explicit type and initial value. |
| 21 | <code>const PAGE&#95;READWRITE: u32 = 0x04; // Ordinary writable, nonexecutable pages</code> | Define PAGE&#95;READWRITE, including its explicit type and initial value. |
| 22 | <code></code> | Blank line separating related declarations or steps. |
| 23 | <code>#&#91;link(name = &quot;kernel32&quot;)&#93;</code> | Compiler attribute controlling the following declaration. |
| 24 | <code>unsafe extern &quot;system&quot; {</code> | Enter operations whose memory-safety preconditions the surrounding code must uphold. |
| 25 | <code>    fn VirtualAlloc(</code> | Declare VirtualAlloc(); its parameters and return type define the interface. |
| 26 | <code>        address: &#42;mut c&#95;void,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 27 | <code>        bytes: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 28 | <code>        allocation: u32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 29 | <code>        protect: u32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 30 | <code>    ) -&gt; &#42;mut c&#95;void;</code> | Evaluate or continue this expression in VirtualAlloc(); a final expression without a semicolon supplies its block&#x27;s value. |
| 31 | <code>    fn VirtualFree(address: &#42;mut c&#95;void, bytes: usize, free&#95;type: u32) -&gt; i32;</code> | Declare VirtualFree(); its parameters and return type define the interface. |
| 32 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 33 | <code>const ENTRIES&#95;PER&#95;BUCKET: usize = 4;</code> | Define ENTRIES&#95;PER&#95;BUCKET, including its explicit type and initial value. |
| 34 | <code>const AGE&#95;LIMIT: u8 = 64; // Ages wrap around at this count of searches</code> | Define AGE&#95;LIMIT, including its explicit type and initial value. |
| 35 | <code>const AGE&#95;WEIGHT: i32 = 8; // One search of age counts as much as this many plies</code> | Define AGE&#95;WEIGHT, including its explicit type and initial value. |
| 36 | <code></code> | Blank line separating related declarations or steps. |
| 37 | <code>#&#91;derive(Clone, Copy)&#93;</code> | Compiler attribute controlling the following declaration. |
| 38 | <code>struct Entry {</code> | Declare the struct Entry used by this module. |
| 39 | <code>    key: u64, // 0 marks an empty entry</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 40 | <code>    score: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 41 | <code>    mv: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 42 | <code>    depth: u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 43 | <code>    bound&#95;and&#95;age: u8, // The bound in the low 2 bits and the age above them</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 44 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 45 | <code></code> | Blank line separating related declarations or steps. |
| 46 | <code>const &#95;: () = assert!(size&#95;of::&lt;Entry&gt;() == 16 &amp;&amp; size&#95;of::&lt;Bucket&gt;() == 64);</code> | Define &#95;, including its explicit type and initial value. |
| 47 | <code></code> | Blank line separating related declarations or steps. |
| 48 | <code>#&#91;repr(align(64))&#93;</code> | Compiler attribute controlling the following declaration. |
| 49 | <code>#&#91;derive(Clone, Copy)&#93;</code> | Compiler attribute controlling the following declaration. |
| 50 | <code>struct Bucket {</code> | Declare the struct Bucket used by this module. |
| 51 | <code>    entries: &#91;Entry; ENTRIES&#95;PER&#95;BUCKET&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 52 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 53 | <code></code> | Blank line separating related declarations or steps. |
| 54 | <code>/// Map the whole 64-bit key range onto the fixed table.</code> | Source explanation: Map the whole 64-bit key range onto the fixed table. |
| 55 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 56 | <code>fn bucket&#95;index(key: u64) -&gt; usize {</code> | Declare bucket&#95;index(); its parameters and return type define the interface. |
| 57 | <code>    ((u128::from(key) &#42; BUCKET&#95;COUNT as u128) &gt;&gt; 64) as usize</code> | Evaluate or continue this expression in bucket&#95;index(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 59 | <code></code> | Blank line separating related declarations or steps. |
| 60 | <code>/// Obtain aligned zero-filled pages without touching the whole table at startup.</code> | Source explanation: Obtain aligned zero-filled pages without touching the whole table at startup. |
| 61 | <code>fn allocate&#95;buckets() -&gt; &#42;mut Bucket {</code> | Declare allocate&#95;buckets(); its parameters and return type define the interface. |
| 62 | <code>    // Windows aligns the base to at least a page boundary, exceeding Bucket&#x27;s 64</code> | Source explanation: Windows aligns the base to at least a page boundary, exceeding Bucket&#x27;s 64 |
| 63 | <code>    // bytes. Integer-only entries accept zero bits. Pages are supplied on access.</code> | Source explanation: bytes. Integer-only entries accept zero bits. Pages are supplied on access. |
| 64 | <code>    unsafe {</code> | Enter operations whose memory-safety preconditions the surrounding code must uphold. |
| 65 | <code>        VirtualAlloc(</code> | Evaluate or continue this expression in allocate&#95;buckets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 66 | <code>            ptr::null&#95;mut(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 67 | <code>            TABLE&#95;BYTES,</code> | Evaluate or continue this expression in allocate&#95;buckets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 68 | <code>            MEM&#95;RESERVE &#124; MEM&#95;COMMIT,</code> | Evaluate or continue this expression in allocate&#95;buckets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 69 | <code>            PAGE&#95;READWRITE,</code> | Evaluate or continue this expression in allocate&#95;buckets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 70 | <code>        )</code> | Close the preceding block, expression, call, or collection. |
| 71 | <code>        .cast()</code> | Evaluate or continue this expression in allocate&#95;buckets(); a final expression without a semicolon supplies its block&#x27;s value. |
| 72 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 73 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code></code> | Blank line separating related declarations or steps. |
| 75 | <code>/// What probe() found: the depth, score, bound, and best move of a position.</code> | Source explanation: What probe() found: the depth, score, bound, and best move of a position. |
| 76 | <code>pub struct Stored {</code> | Declare the struct Stored used by this module. |
| 77 | <code>    pub depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 78 | <code>    pub score: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 79 | <code>    pub bound: u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 80 | <code>    pub mv: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 81 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 82 | <code></code> | Blank line separating related declarations or steps. |
| 83 | <code>pub struct Table {</code> | Declare the struct Table used by this module. |
| 84 | <code>    buckets: &#42;mut Bucket,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 85 | <code>    age: u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 86 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 87 | <code></code> | Blank line separating related declarations or steps. |
| 88 | <code>impl Table {</code> | Begin the implementation of methods or a trait for the named type. |
| 89 | <code>    pub fn new() -&gt; Table {</code> | Declare new(); its parameters and return type define the interface. |
| 90 | <code>        // A null allocation disables caching while leaving native search available.</code> | Source explanation: A null allocation disables caching while leaving native search available. |
| 91 | <code>        Table {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 92 | <code>            buckets: allocate&#95;buckets(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 93 | <code>            age: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 94 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 95 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code></code> | Blank line separating related declarations or steps. |
| 97 | <code>    pub fn size&#95;mib(&amp;self) -&gt; usize {</code> | Declare size&#95;mib(); its parameters and return type define the interface. |
| 98 | <code>        if self.buckets.is&#95;null() {</code> | Test the condition and execute this branch only when it matches. |
| 99 | <code>            0</code> | Evaluate or continue this expression in size&#95;mib(); a final expression without a semicolon supplies its block&#x27;s value. |
| 100 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 101 | <code>            TABLE&#95;BYTES / (1024 &#42; 1024)</code> | Evaluate or continue this expression in size&#95;mib(); a final expression without a semicolon supplies its block&#x27;s value. |
| 102 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 103 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 104 | <code></code> | Blank line separating related declarations or steps. |
| 105 | <code>    /// Mark the start of a new search, so older entries give way first.</code> | Source explanation: Mark the start of a new search, so older entries give way first. |
| 106 | <code>    pub fn new&#95;search(&amp;mut self) {</code> | Declare new&#95;search(); its parameters and return type define the interface. |
| 107 | <code>        self.age = (self.age + 1) % AGE&#95;LIMIT;</code> | Update the named state using the expression and assignment operator shown. |
| 108 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 109 | <code></code> | Blank line separating related declarations or steps. |
| 110 | <code>    /// Save one search result. A mate score is stored as mate from here.</code> | Source explanation: Save one search result. A mate score is stored as mate from here. |
| 111 | <code>    #&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 112 | <code>    pub fn store(</code> | Declare store(); its parameters and return type define the interface. |
| 113 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 114 | <code>        key: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 115 | <code>        depth: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 116 | <code>        mut score: i32,</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 117 | <code>        bound: u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 118 | <code>        mv: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 119 | <code>        ply: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 120 | <code>    ) -&gt; bool {</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 121 | <code>        if score &gt; MATE&#95;SCORE - 1000 {</code> | Test the condition and execute this branch only when it matches. |
| 122 | <code>            score += ply;</code> | Update the named state using the expression and assignment operator shown. |
| 123 | <code>        } else if score &lt; -MATE&#95;SCORE + 1000 {</code> | Test the condition and execute this branch only when it matches. |
| 124 | <code>            score -= ply;</code> | Update the named state using the expression and assignment operator shown. |
| 125 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 126 | <code>        if self.buckets.is&#95;null() &#124;&#124; key == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 127 | <code>            return false; // Zero marks an empty entry, so this key is not cached.</code> | Leave the current function with the displayed result. |
| 128 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 129 | <code>        let age = self.age;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 130 | <code>        let index = bucket&#95;index(key);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 131 | <code>        // The index is inside the owned allocation; &amp;mut self excludes other borrows.</code> | Source explanation: The index is inside the owned allocation; &amp;mut self excludes other borrows. |
| 132 | <code>        let entries = unsafe { &amp;mut (&#42;self.buckets.add(index)).entries };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>        let mut chosen = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 134 | <code>        let mut lowest&#95;value = i32::MAX;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 135 | <code>        for (i, entry) in entries.iter().enumerate() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 136 | <code>            if entry.key == key &#124;&#124; entry.key == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 137 | <code>                chosen = i;</code> | Update the named state using the expression and assignment operator shown. |
| 138 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 139 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 140 | <code>            let searches&#95;ago = i32::from(age.wrapping&#95;sub(entry.bound&#95;and&#95;age &gt;&gt; 2) % AGE&#95;LIMIT);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 141 | <code>            let value = i32::from(entry.depth) - AGE&#95;WEIGHT &#42; searches&#95;ago;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 142 | <code>            if value &lt; lowest&#95;value {</code> | Test the condition and execute this branch only when it matches. |
| 143 | <code>                lowest&#95;value = value;</code> | Update the named state using the expression and assignment operator shown. |
| 144 | <code>                chosen = i;</code> | Update the named state using the expression and assignment operator shown. |
| 145 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 146 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 147 | <code>        let replacement = entries&#91;chosen&#93;.key != 0 &amp;&amp; entries&#91;chosen&#93;.key != key;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 148 | <code>        entries&#91;chosen&#93; = Entry {</code> | Update the named state using the expression and assignment operator shown. |
| 149 | <code>            key,</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 150 | <code>            score,</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>            mv,</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>            depth: depth as u8,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 153 | <code>            bound&#95;and&#95;age: bound &#124; (age &lt;&lt; 2),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 154 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 155 | <code>        replacement</code> | Evaluate or continue this expression in store(); a final expression without a semicolon supplies its block&#x27;s value. |
| 156 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 157 | <code></code> | Blank line separating related declarations or steps. |
| 158 | <code>    /// Ask the processor to start loading the bucket of a position. The table is far</code> | Source explanation: Ask the processor to start loading the bucket of a position. The table is far |
| 159 | <code>    /// larger than the processor&#x27;s cache, so a bucket takes about as long to arrive</code> | Source explanation: larger than the processor&#x27;s cache, so a bucket takes about as long to arrive |
| 160 | <code>    /// from memory as a whole position takes to search; asking as soon as the key is</code> | Source explanation: from memory as a whole position takes to search; asking as soon as the key is |
| 161 | <code>    /// known lets the search work during that wait.</code> | Source explanation: known lets the search work during that wait. |
| 162 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 163 | <code>    pub fn prefetch(&amp;self, key: u64) {</code> | Declare prefetch(); its parameters and return type define the interface. |
| 164 | <code>        if !self.buckets.is&#95;null() {</code> | Test the condition and execute this branch only when it matches. |
| 165 | <code>            let bucket = self.buckets.wrapping&#95;add(bucket&#95;index(key));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 166 | <code>            // A prefetch reads nothing and cannot fault, whatever the address.</code> | Source explanation: A prefetch reads nothing and cannot fault, whatever the address. |
| 167 | <code>            unsafe {</code> | Enter operations whose memory-safety preconditions the surrounding code must uphold. |
| 168 | <code>                &#95;mm&#95;prefetch::&lt;&#95;MM&#95;HINT&#95;T0&gt;(bucket.cast::&lt;i8&gt;());</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 169 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 170 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 171 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 172 | <code></code> | Blank line separating related declarations or steps. |
| 173 | <code>    /// Return what the table holds for the position, or None.</code> | Source explanation: Return what the table holds for the position, or None. |
| 174 | <code>    #&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 175 | <code>    pub fn probe(&amp;self, key: u64, ply: i32) -&gt; Option&lt;Stored&gt; {</code> | Declare probe(); its parameters and return type define the interface. |
| 176 | <code>        if self.buckets.is&#95;null() &#124;&#124; key == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 177 | <code>            return None;</code> | Leave the current function with the displayed result. |
| 178 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 179 | <code>        let index = bucket&#95;index(key);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 180 | <code>        // The allocation stays live while self is borrowed, and index is in bounds.</code> | Source explanation: The allocation stays live while self is borrowed, and index is in bounds. |
| 181 | <code>        let entries = unsafe { &amp;(&#42;self.buckets.add(index)).entries };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 182 | <code>        for entry in entries {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 183 | <code>            if entry.key == key {</code> | Test the condition and execute this branch only when it matches. |
| 184 | <code>                let mut score = entry.score;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 185 | <code>                if score &gt; MATE&#95;SCORE - 1000 {</code> | Test the condition and execute this branch only when it matches. |
| 186 | <code>                    score -= ply;</code> | Update the named state using the expression and assignment operator shown. |
| 187 | <code>                } else if score &lt; -MATE&#95;SCORE + 1000 {</code> | Test the condition and execute this branch only when it matches. |
| 188 | <code>                    score += ply;</code> | Update the named state using the expression and assignment operator shown. |
| 189 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 190 | <code>                return Some(Stored {</code> | Leave the current function with the displayed result. |
| 191 | <code>                    depth: i32::from(entry.depth),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 192 | <code>                    score,</code> | Evaluate or continue this expression in probe(); a final expression without a semicolon supplies its block&#x27;s value. |
| 193 | <code>                    bound: entry.bound&#95;and&#95;age &amp; 3,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 194 | <code>                    mv: entry.mv,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 195 | <code>                });</code> | Evaluate or continue this expression in probe(); a final expression without a semicolon supplies its block&#x27;s value. |
| 196 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 197 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 198 | <code>        None</code> | Evaluate or continue this expression in probe(); a final expression without a semicolon supplies its block&#x27;s value. |
| 199 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 200 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 201 | <code></code> | Blank line separating related declarations or steps. |
| 202 | <code>impl Drop for Table {</code> | Begin the implementation of methods or a trait for the named type. |
| 203 | <code>    fn drop(&amp;mut self) {</code> | Declare drop(); its parameters and return type define the interface. |
| 204 | <code>        if !self.buckets.is&#95;null() {</code> | Test the condition and execute this branch only when it matches. |
| 205 | <code>            // This base belongs to VirtualAlloc, not the Rust heap allocator.</code> | Source explanation: This base belongs to VirtualAlloc, not the Rust heap allocator. |
| 206 | <code>            unsafe {</code> | Enter operations whose memory-safety preconditions the surrounding code must uphold. |
| 207 | <code>                VirtualFree(self.buckets.cast(), 0, MEM&#95;RELEASE);</code> | Evaluate or continue this expression in drop(); a final expression without a semicolon supplies its block&#x27;s value. |
| 208 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 209 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 210 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 211 | <code>}</code> | Close the preceding block, expression, call, or collection. |

## Source coverage and identity

The reference covers all 14 runtime Rust modules and all 3,416 physical source lines. These are source-reference line numbers, not student typing totals. The overview's Lines of code count excludes blank and comment lines. SHA-256 identifies exact source bytes, including line endings.

| Source | SHA-256 |
| --- | --- |
| [src/attacks.rs](src/attacks.rs) | `a603a0e200d148fe4f24c53173ae0059ec52fc4080f05789fc6714355d287965` |
| [src/board.rs](src/board.rs) | `f270d32c8b7f79bc95d1487a35d6996936ee6f461f375036a5cbdcee0751f537` |
| [src/diagnostics.rs](src/diagnostics.rs) | `3e31666228aa6dd233fb48d1f1bd3ef9914a6da81892115b1951a310de949e08` |
| [src/evaluation.rs](src/evaluation.rs) | `f17631363f0026923bf69659a0d722c3a1d2accda5f30a0894cbd5406ac5905a` |
| [src/exchange.rs](src/exchange.rs) | `c1b1fe90c897dccafcf28744abb1b2d127397f0c073ea0051bf75cf76b50e892` |
| [src/main.rs](src/main.rs) | `6d8b36ca37c7771985907c1ed98be8c7448027b239f35f9896726dd6ef85e37e` |
| [src/make_move.rs](src/make_move.rs) | `4938de91a0a73b973c936fe698821881b85f50b11e0475eecff0668379bf9957` |
| [src/move_generation.rs](src/move_generation.rs) | `f66d5bf0e3e2ad3bd248df7c47aad3f6f4c9d84f7cc569dc5a8376f5f33e7db3` |
| [src/opening_book.rs](src/opening_book.rs) | `37dbe9750c830b6a4132d199555ffe06fd63d834303ceb874866dd821e69f865` |
| [src/search.rs](src/search.rs) | `40f1cf64d25eddf9dff4f919fc28fcb37a58cbd9e697128bc1eb0e0647e582cb` |
| [src/search_control.rs](src/search_control.rs) | `c53dad5571d24f344779dc5b4ec0fa05b27332a4af807b00201b047affccded2` |
| [src/table_metrics.rs](src/table_metrics.rs) | `29bd32f01788a3e8a749a45f97f802cb02ebd81806bfca55b09870cbed2e4eb9` |
| [src/tablebase.rs](src/tablebase.rs) | `ef54f96bfeffd7494d5490d5ed335a7a59c55acc3033f691d3f927e6a6c2fe1b` |
| [src/transposition_table.rs](src/transposition_table.rs) | `b90902d06380ffdc39b61484f3cd37b8a3ab0dae451843615aecf3c6bffab823` |
