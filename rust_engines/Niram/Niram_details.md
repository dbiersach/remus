# Niram: instructor guide and source reference

## Instructor overview and learning goals

Teach Niram as one question asked of [Remus6](../Remus6/Remus6_details.md):
what must an engine do to lose the way a club player loses? Remus6 answers every
position with its best move. Niram keeps that search and changes only what
happens at the root, where it ranks five moves and chooses one of them.

Four ideas carry the engine, and each has a number a student can test:

- A lesser move must look safe for one move. The one-move check counts material
  after one reply and the captures that follow.
- A lesser move must stay within 400 centipawns of the best, the value of a knight
  or bishop plus a pawn.
- Mistakes come on some turns, not on all of them. The engine draws the kind of
  each turn at random, and a lesser turn comes up about one time in three.
- Moves in a row serve one plan, and the time a move takes fits its kind.

The position struct, packed move, bitboards, search, evaluation, and table are the
Remus6 files, unchanged. Students do not type this supplied Rust engine. Use it
after explaining Remus6, as an optional extension on how playing strength is
measured and shaped. The [engine overview](niram.md) contains the options,
the plan table, and the measurements.

## Recommended teaching sequence

| Step | Introduce in this order | Why this order works | Ask the student to explain |
| --- | --- | --- | --- |
| 1. One answer or five | Recall that Remus6 returns one move. Show `picks` and `scores`, the five ranked moves of a depth. | The choice among candidates means nothing until the candidates exist. | Why can the first root search not rank the other moves by the scores it saw? |
| 2. Ranking by exclusion | Follow `excluded` through the rank loop: each search skips the moves already ranked. | Alpha-beta proves the other moves no better than the best; it does not score them exactly. A new search of the rest does. | Which moves does the third search skip? |
| 3. The one-move check | Work the free-bishop position by hand, then read `one_move_scores()`. | A rule a student can apply at the board comes before the code that applies it. | Why does a fork pass the check, and why is the best move exempt? |
| 4. The margin and the third best move | Compare 100 and 400 centipawns with the piece values, and read the `Kind::Lesser` arms of `choose()`. | The margin decides what the engine can lose; the rank decides how often it loses it. | What is the most material one lesser move can give up? |
| 5. Kinds of turn and random draws | Read `draw_kind()`, `random()`, and the `Seed` option. | Students see that a repeatable check needs a seed and a new process. | Why is the kind drawn at depth 6 and not before the search starts? |
| 6. Plans | Send `planscores` in the starting position, then read one plan's arm in `plan_weight()` and `plan_score()`. | A weight and a score are two small functions; the ten plans repeat that shape. | Which moves does Development score in the starting position, and why does the fourth rank search only those? |
| 7. Thinking time | Follow the target from `think()` to `SearchControl::shorten()`. | The time rule depends on the kind, so it comes after the kinds. | What does the engine play when the target passes in the middle of a depth? |
| 8. Measuring strength | Read the Elo table in the overview and change `LesserPercent`. | Each rule has a measured cost, and one option moves the engine along that scale. | Why do sixteen games give a margin of more than 200 Elo? |

Keep steps 2 and 3 apart. Ranking is exact search work that Remus6 could also do.
The one-move check is a deliberate limit on what the engine is willing to see when
it picks a lesser move.

## Data structures and invariants

| Structure | Representation and ownership | Rationale and invariant |
| --- | --- | --- |
| `picks` and `scores` | Two local arrays of `CANDIDATES` (5) entries in `think()`: the move and the score of each rank at the last completed depth. | Index 0 is the best move, 1 the second best, 2 the third best. Indexes 3 and 4 hold moves that serve the plan. The next depth reads them to center its aspiration window and to try the same move first. |
| `Search::excluded` | `Vec<Move>` that the root of `alpha_beta()` skips. | Cleared at the start of each depth and at the end of `think()`. It grows by each ranked move, by the one-move failures before rank 2, and by the off-plan moves before rank 4. |
| `Search::root_first` | One `Move`, read only at ply 0. | The move that held this rank one depth earlier is searched first. `NO_MOVE` outside a rank search. |
| `failures` | Local `Vec<Move>` from `one_move_failures()`. | Computed once per turn, before the deep search. The best move is never tested against it. An interrupted check returns an empty list, and every move passes. |
| `Search::material_only` | `bool` read by `quiescence()`. | True only inside `one_move_failures()`, which sets it and clears it around the scoring. The deep search always uses the full evaluation. |
| `Kind` | Enum: `Undecided`, `Obvious`, `Sound`, `Lesser`. | Drawn once per turn, at the first completed depth of 6 or more. `Undecided` and `Sound` choose the same way. |
| Plan state | `plan: Option<usize>`, `plan_turns: i32`, and `forced_plan: Option<usize>` in `Search`. | A plan is an index into `PLAN_NAMES`. `None` means no plan applies, and every plan score is then 0. The state lasts across moves and ends at `ucinewgame`. |
| `off_plan` | Local `Vec<Move>`: the legal moves the plan in hand scores 0. | Empty when there is no plan, so ranks 4 and 5 then rank the fourth and fifth best moves. |
| `Search::rng` | One `u64`, stepped by the xorshift64* method. | Never 0. Started from the clock and the process number, or from the `Seed` option. It decides plans, kinds, and time targets, and no move of the search tree. |
| `Search::retake_square` | `Option<usize>` set by `main.rs` before each `go`. | The square where the opponent captured on its last move, read from `before_reply`. A FEN-only position has none. |
| `Search::choice` | `usize`: 5, or 1 during a ponder search. | With 1 the engine ranks one move and plans nothing, which is an ordinary Remus6 search. |
| Plan functions | `plan_weight(plan, position)` and `plan_score(plan, position, mv)` in `plans.rs`. | Both are pure functions of their arguments and never return a negative number. A score of 0 means the plan has no use for the move. |

The rank loop keeps one invariant above the others: every candidate after the
first passes the one-move check and scores within `CLOSE_MARGIN` of the best move.
The loop stops at the first rank that scores further below, so no later code has
to test the margin again.

## State ownership, classes, and Rust scope

`Search` owns all of the new state, as it owns the history, killers, and table in
Remus6. `main.rs` reaches into it through a few public fields and methods:
`lesser_percent`, `forced_plan`, and `report_choice` for the options, `seed()` and
`forget_plan()`, `retake_square`, and `choice`. Nothing in `plans.rs` holds state.
A plan is two functions and a name, so the same position and move always give the
same weight and score.

Several Rust features appear here for the first time in the Remus engines:

- `enum Kind` with `#[derive(Clone, Copy, PartialEq)]`. The derive line lets the
  code copy a kind and compare two kinds with `==`.
- A `match` arm with a guard: `Kind::Lesser if count >= 3 => (2, CLOSE_MARGIN)`. The
  arm applies only when the pattern matches and the condition holds; the next arm,
  `Kind::Lesser => (1, CLOSE_MARGIN)`, takes the other lesser turns.
- A labeled loop, `'deepening`. A timeout deep inside the rank loop leaves both
  loops at once with `break 'deepening`.
- `Option<usize>` for the plan. `if let Some(plan) = self.plan` runs its block only
  when a plan is in hand.
- Closures in `plan_score()`: `middle` and `wide` are small functions written
  inside the function that uses them.
- Bitboard loops in `plans.rs`: `pawns.trailing_zeros()` names the lowest pawn's
  square and `pawns &= pawns - 1` removes it, so the loop visits each pawn once.
- `wrapping_mul` in `random()`. The product is larger than 64 bits, and wrapping
  keeps its low 64 bits without a panic.

The borrow rules shape one detail of `think()`. `choose()` takes `&self` and the
arrays as slices, `&picks` and `&scores`, so it reads the candidates without owning
them. `draw_kind()` and `update_plan()` take `&mut self` because they step the
random numbers.

Integer division rounds toward zero, and the percentages rely on it. With
`lesser_percent` at 33, `33 * 11 / 10` is 36 and `33 / 2` is 16.

## Control flow and function call tree

![Niram module dependencies](../../utils/mermaid/Niram/modules.svg)

See the [turn diagram](niram.md#architecture-and-call-diagrams) for one `go`
command drawn as a flow. The tree below adds the calls inside its steps.

```text
main() -> run()
  setoption -> lesser_percent, forced_plan, report_choice, Search::seed()
  ucinewgame -> Search::forget_plan()
  position command -> Position construction, game-history replay, before_reply
  planscores -> plan_weight() and plan_score() for every legal move
  go command -> SearchControl::begin()
    retake_square from before_reply and captured_kind()
    go ponder with a replayed reply:
      choice = 1 -> Search::think(position before the reply) -> wait
      ponderhit -> continue_after_hit() -> Search::think(reached position)
    otherwise -> Search::think(position)
      list the legal moves; ranks = the smaller of choice and their number
      with two or more ranks:
        one_move_failures() -> one_move_scores()
          each legal move and each legal reply -> quiescence() on material alone
        update_plan() -> plan_weight() for each plan, then a weighted draw
        off_plan = the legal moves with plan_score() of 0
      each depth:
        each rank:
          add the failures before rank 2 and the off-plan moves before rank 4
          alpha_beta() at the root inside an aspiration window
            the root skips excluded moves and tries root_first first
          stop ranking after a best move that takes back, or past CLOSE_MARGIN
        at depth 6: draw_kind() -> time target -> SearchControl::shorten()
        choose() -> plan_score() for each candidate in the pool
        info line, SearchControl::completed(), soft_finished()
  legal_choice(); wait if needed; emit bestmove and optional predicted reply
```

A ponder search ranks one move. It runs on the opponent's time to fill the table
for every reply, so it plans nothing and draws nothing. After a hit, `think()`
runs again on the reached position with five ranks, and the kind's time target
counts from the hit.

The table's root entry belongs to the last rank searched, which is seldom the move
played. `think()` therefore builds the printed line from the chosen move and
follows the table from the position after it.

## Design rationale and tradeoffs

| Choice | What it saves or makes clear | Cost or boundary to explain |
| --- | --- | --- |
| Rank by repeated root searches | `alpha_beta()` is the Remus6 function with two root tests added. Each rank gets an exact score from its own search. | Up to five root searches at every depth. Later ranks reuse the table, yet the engine completes fewer depths than Remus6 in the same time. |
| One-move check on material alone | The rule matches what a player sees at a glance: something can be taken, or something can be won. Scores step by whole pawns, so the margin of 75 separates a lost pawn from no loss. | A pawn offered for position fails the check as a lesser move. The best move is exempt, so a sound sacrifice is still played. |
| A margin of 400 centipawns | The engine can lose a knight or bishop to a two-move tactic and cannot knowingly lose a rook or queen. | The loss is judged by the deep search's scores, which include positional terms. A lesser move can also walk into a forced mate that scores inside the margin. |
| The third best move on a lesser turn | Measured in 16-game runs: choosing the plan-fitting move among all lesser candidates rated about 2150, because that move was often the second best. | With two candidates only, a lesser turn plays the second best move. |
| Lesser turns on about one turn in three | Mistakes come in bursts between sound moves, as a player's do. Playing the third best move on every turn rated about 1350. | `LesserPercent` moves the engine between those two measurements. The percentage is a draw, so two games differ in how many lesser turns they hold. |
| Two ranks kept for plan moves | The three best moves seldom include a move the plan scores. Searching plan moves alone puts them among the candidates. | Those two ranks are not the fourth and fifth best moves. With no plan in hand they are. |
| Plans that score root moves only | The search tree is the Remus6 tree, so depth and tactics are unchanged and each plan is two short functions. | A plan favors single moves that match a pattern. It cannot find a maneuver of several moves, and it does not judge whether the plan is working. |
| A sound turn may follow the plan within 30 centipawns | The plan shows on every turn and costs at most 30 centipawns on a sound one. | A sound turn does not always play the best move of the search. |
| The kind is drawn at depth 6 | The draw needs the candidates and their scores to tell an obvious turn from a hard one, and depth 6 takes a few milliseconds. | A turn drawn as obvious stays obvious if a lesser candidate appears at a later depth. |
| A hard limit at the time target | One depth of five rankings can take many seconds. A soft target alone would let a quick turn run long. | The search can stop in the middle of a depth, and the engine then plays the choice of the last completed depth. |
| No opening book and no tablebase | Both supply best moves, which the engine exists to avoid on some turns. The program needs no network code and no external crate. | The engine leaves known opening lines early, where a player would know a few. |
| Random numbers from the clock, with a `Seed` option | No two games repeat, and a check can still repeat its draws. | A repeatable check also needs a new process, because the table of an earlier search changes later scores by a few centipawns. |
| Turn reports behind `ChoiceDiagnostics` | Normal UCI output matches Remus6. A check or a curious student turns the reports on. | The designer's check must set the option before it can read the candidates. |

## Worked example to teach at the board

Set up the position after 1.e4 e5 2.a3 Bb4, with White to move. The pawn on a3
attacks the bishop on b4 and nothing defends it. Ask which moves a careful
beginner would consider. The one-move check gives the same answer by counting.
After axb4 and any reply, White is a bishop ahead, a one-move score of 300. After
any other move Black saves the bishop or takes something, and the score is 0 or
less. Every move but axb4 stands 300 or more below the best one-move score, so 25
of the 26 legal moves fail. One candidate remains, the turn is Obvious, and the
engine plays axb4 within a second and a half.

Next use the starting position with the Development plan held in place. A search
to depth 8 ranks e2e4 at 23 centipawns, b1c3 at 13, and d2d4 at 13. The two plan
ranks hold g1f3 at 0 and e2e3 at -11, because Development scores a knight move 30
and a center pawn 15. On a sound turn the pool is the best move and the candidates
within 30 centipawns of it. The two knight moves share the highest plan score, and
b1c3 has the higher search score, so the engine plays b1c3. On a lesser turn
the pool starts at the third best move: d2d4, g1f3, and e2e3. The knight move wins
again, so the engine plays g1f3, 23 centipawns below the best move. Most lesser
moves cost this little. The next example shows one that costs more.

Play 1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 d6 5.d4 b5 6.Bb3 Nxd4 7.Nxd4 exd4. White is
a pawn down and Qxd4 takes it back at once, so Qxd4 passes the one-move check.
Only Bd5 and a4 pass with it. After Qxd4, Black plays ...c5 and then ...c4 and the
bishop on b3 has no square: the Noah's Ark trap. Set the position from its FEN,
`r1bqkbnr/2p2ppp/p2p4/1p6/3pP3/1B6/PPP2PPP/RNBQK2R w KQkq - 0 8`, with
`LesserPercent` at 100, and search to depth 12. The engine ranks Bd5 at 78
centipawns, a4 at 19, and Qxd4 at -54. Qxd4 is the third candidate, 132 centipawns
below the best and inside the margin, so the lesser turn plays it. Ask why the
engine walks in: the bishop is lost several moves away, and the one-move check
looks one move ahead.

Now send the same position as a game, with `position startpos moves` and the
fourteen moves. The engine then knows that Black just captured on d4. At depth 6
its best move is the retake Qxd4, so it ranks no lesser candidate and draws the
kind Obvious. The search runs on for up to a second and a half, finds Bd5 at depth
7, and plays it. The retake rule decided the kind of turn, and the deeper search
still chose the move.

Finally give the engine a 15+0 game. The first move plans a thirtieth of the
clock, 30 seconds. An obvious turn stops within 1.5 seconds. A sound turn draws a
target between 3 and 15 seconds. A lesser turn draws one between 24 and 33
seconds. Ask what a student would conclude from a long think followed by a weak
move, and whether a human opponent gives the same signal.

## Verification, misconceptions, and limits

Three misconceptions come up when students meet a weak engine. It does not search
less deeply: every candidate is ranked by the full Remus6 search. Its lesser moves
are not random: each one is the third best move or a plan move that the search
scored. Its plans are not understanding: a plan is a pattern over single moves.

The designer's check runs four parts at a fixed depth of 8. It compares each
plan's weight and top-scoring moves with values written down beforehand, compares
the engine's one-move failures with an independent material count in thirteen
positions, applies the choice rules to 220 reported choices, and repeats a seeded
run. The [verification section](niram.md#verification-and-limitations) of the
overview lists what those checks leave out: the clock, playing strength, and every
position not in the list.

A fixed-depth search here is not as repeatable as one in Remus6. The kind of turn
is a random draw, and the table left by an earlier search shifts later scores by a
few centipawns, which can change the order of two close candidates. Compare runs
only with the same `Seed` in a new process each. Each rank is also its own search,
so a later candidate can score a few centipawns above an earlier one. `choose()`
compares scores, not positions in the list, when two candidates fit the plan
equally.

The Elo estimate comes from 16 games and carries a margin of more than 200 Elo.
It places the engine among club players; it does not fix its strength to within a
class. The perft, mate, and fixed-depth checks of the workshop run against Remus6,
not against this engine. Nine source files are byte-for-byte the Remus6 files, and
the hashes at the end of this guide and of the Remus6 guide show that.

The exact source listing preserves comments verbatim. References there to
`search.py` or `evaluation.py` in Remus5 use the retired Python version label; the
active Remus5 is Rust.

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
| 3 | <code>//! Lucas Chess sends, &quot;position fen&quot;, &quot;go depth&quot;, &quot;go perft&quot;, &quot;eval&quot;, and</code> | Source explanation: Lucas Chess sends, &quot;position fen&quot;, &quot;go depth&quot;, &quot;go perft&quot;, &quot;eval&quot;, and |
| 4 | <code>//! &quot;planscores&quot; serve the workshop designer&#x27;s checks. The engine asks no tablebase,</code> | Source explanation: &quot;planscores&quot; serve the workshop designer&#x27;s checks. The engine asks no tablebase, |
| 5 | <code>//! and it plays from its opening book only when the OpeningBook option is on: both</code> | Source explanation: and it plays from its opening book only when the OpeningBook option is on: both |
| 6 | <code>//! give best moves.</code> | Source explanation: give best moves. |
| 7 | <code></code> | Blank line separating related declarations or steps. |
| 8 | <code>mod attacks;</code> | Include a sibling Rust module in this program. |
| 9 | <code>mod board;</code> | Include a sibling Rust module in this program. |
| 10 | <code>mod diagnostics;</code> | Include a sibling Rust module in this program. |
| 11 | <code>mod evaluation;</code> | Include a sibling Rust module in this program. |
| 12 | <code>mod exchange;</code> | Include a sibling Rust module in this program. |
| 13 | <code>mod make&#95;move;</code> | Include a sibling Rust module in this program. |
| 14 | <code>mod move&#95;generation;</code> | Include a sibling Rust module in this program. |
| 15 | <code>mod opening&#95;book;</code> | Include a sibling Rust module in this program. |
| 16 | <code>mod plans;</code> | Include a sibling Rust module in this program. |
| 17 | <code>mod search;</code> | Include a sibling Rust module in this program. |
| 18 | <code>mod search&#95;control;</code> | Include a sibling Rust module in this program. |
| 19 | <code>mod table&#95;metrics;</code> | Include a sibling Rust module in this program. |
| 20 | <code>mod transposition&#95;table;</code> | Include a sibling Rust module in this program. |
| 21 | <code></code> | Blank line separating related declarations or steps. |
| 22 | <code>use std::io::Write;</code> | Bring the named items into scope; no chess search runs here. |
| 23 | <code>use std::time::Instant;</code> | Bring the named items into scope; no chess search runs here. |
| 24 | <code></code> | Blank line separating related declarations or steps. |
| 25 | <code>use attacks::in&#95;check;</code> | Bring the named items into scope; no chess search runs here. |
| 26 | <code>use board::{EMPTY, Move, NO&#95;MOVE, Position, move&#95;target, move&#95;text, new&#95;move, parse&#95;square};</code> | Bring the named items into scope; no chess search runs here. |
| 27 | <code>use evaluation::evaluate;</code> | Bring the named items into scope; no chess search runs here. |
| 28 | <code>use make&#95;move::make&#95;move;</code> | Bring the named items into scope; no chess search runs here. |
| 29 | <code>use move&#95;generation::{MoveList, generate&#95;moves};</code> | Bring the named items into scope; no chess search runs here. |
| 30 | <code>use opening&#95;book::{BookLine, book&#95;moves, load&#95;book};</code> | Bring the named items into scope; no chess search runs here. |
| 31 | <code>use plans::{PLAN&#95;COUNT, PLAN&#95;NAMES, plan&#95;score, plan&#95;weight};</code> | Bring the named items into scope; no chess search runs here. |
| 32 | <code>use search::{CANDIDATES, Search, captured&#95;kind};</code> | Bring the named items into scope; no chess search runs here. |
| 33 | <code>use search&#95;control::{Mode, PonderCredit};</code> | Bring the named items into scope; no chess search runs here. |
| 34 | <code></code> | Blank line separating related declarations or steps. |
| 35 | <code>const HIT&#95;GAP: f64 = 2.0; // Maximum seconds between a stopped ponder and its matching go</code> | Define HIT&#95;GAP, including its explicit type and initial value. |
| 36 | <code></code> | Blank line separating related declarations or steps. |
| 37 | <code>struct Pondered {</code> | Declare the struct Pondered used by this module. |
| 38 | <code>    position&#95;words: Vec&lt;String&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 39 | <code>    credit: PonderCredit,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 40 | <code>    ended: Instant,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 41 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code></code> | Blank line separating related declarations or steps. |
| 43 | <code>const STACK&#95;BYTES: usize = 64 &#42; 1024 &#42; 1024; // Room for the deepest search</code> | Define STACK&#95;BYTES, including its explicit type and initial value. |
| 44 | <code></code> | Blank line separating related declarations or steps. |
| 45 | <code>/// Return the number after a word of &quot;go&quot;, such as wtime, or 0.</code> | Source explanation: Return the number after a word of &quot;go&quot;, such as wtime, or 0. |
| 46 | <code>fn read&#95;number(words: &amp;&#91;&amp;str&#93;, name: &amp;str) -&gt; i64 {</code> | Declare read&#95;number(); its parameters and return type define the interface. |
| 47 | <code>    for i in 0..words.len().saturating&#95;sub(1) {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 48 | <code>        if words&#91;i&#93; == name {</code> | Test the condition and execute this branch only when it matches. |
| 49 | <code>            return words&#91;i + 1&#93;.parse().unwrap&#95;or(0);</code> | Leave the current function with the displayed result. |
| 50 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 51 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 52 | <code>    0</code> | Evaluate or continue this expression in read&#95;number(); a final expression without a semicolon supplies its block&#x27;s value. |
| 53 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 54 | <code></code> | Blank line separating related declarations or steps. |
| 55 | <code>/// Return the move that UCI text such as &quot;e7e8q&quot; names.</code> | Source explanation: Return the move that UCI text such as &quot;e7e8q&quot; names. |
| 56 | <code>fn parse&#95;move(text: &amp;str) -&gt; Move {</code> | Declare parse&#95;move(); its parameters and return type define the interface. |
| 57 | <code>    let promotion = text</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 58 | <code>        .chars()</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 59 | <code>        .nth(4)</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 60 | <code>        .and&#95;then(&#124;letter&#124; &quot;.pnbrqk&quot;.find(letter))</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 61 | <code>        .unwrap&#95;or(0) as u8;</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 62 | <code>    new&#95;move(</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 63 | <code>        parse&#95;square(&amp;text&#91;0..2&#93;),</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 64 | <code>        parse&#95;square(&amp;text&#91;2..4&#93;),</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 65 | <code>        promotion,</code> | Evaluate or continue this expression in parse&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 66 | <code>    )</code> | Close the preceding block, expression, call, or collection. |
| 67 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 68 | <code></code> | Blank line separating related declarations or steps. |
| 69 | <code>/// Count the leaf positions of the legal move tree.</code> | Source explanation: Count the leaf positions of the legal move tree. |
| 70 | <code>fn perft(position: &amp;Position, depth: u32) -&gt; u64 {</code> | Declare perft(); its parameters and return type define the interface. |
| 71 | <code>    if depth == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 72 | <code>        return 1;</code> | Leave the current function with the displayed result. |
| 73 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 75 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in perft(); a final expression without a semicolon supplies its block&#x27;s value. |
| 76 | <code>    let mut count = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 77 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 78 | <code>        let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 79 | <code>        if !in&#95;check(&amp;child, position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 80 | <code>            count += perft(&amp;child, depth - 1);</code> | Update the named state using the expression and assignment operator shown. |
| 81 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 82 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 83 | <code>    count</code> | Evaluate or continue this expression in perft(); a final expression without a semicolon supplies its block&#x27;s value. |
| 84 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 85 | <code></code> | Blank line separating related declarations or steps. |
| 86 | <code>/// Return the preferred legal move, or a legal fallback after an immediate stop.</code> | Source explanation: Return the preferred legal move, or a legal fallback after an immediate stop. |
| 87 | <code>fn legal&#95;choice(position: &amp;Position, preferred: Move) -&gt; Move {</code> | Declare legal&#95;choice(); its parameters and return type define the interface. |
| 88 | <code>    let mut first = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 89 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 90 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in legal&#95;choice(); a final expression without a semicolon supplies its block&#x27;s value. |
| 91 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 92 | <code>        if !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 93 | <code>            if mv == preferred {</code> | Test the condition and execute this branch only when it matches. |
| 94 | <code>                return mv;</code> | Leave the current function with the displayed result. |
| 95 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code>            if first == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 97 | <code>                first = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 98 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 99 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 100 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 101 | <code>    first</code> | Evaluate or continue this expression in legal&#95;choice(); a final expression without a semicolon supplies its block&#x27;s value. |
| 102 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 103 | <code></code> | Blank line separating related declarations or steps. |
| 104 | <code>/// Return a legal move from the opening book, or NO&#95;MOVE.</code> | Source explanation: Return a legal move from the opening book, or NO&#95;MOVE. |
| 105 | <code>fn legal&#95;book&#95;move(book: &amp;&#91;BookLine&#93;, position: &amp;Position, played: &amp;&#91;&amp;str&#93;) -&gt; Move {</code> | Declare legal&#95;book&#95;move(); its parameters and return type define the interface. |
| 106 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 107 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in legal&#95;book&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 108 | <code>    for text in book&#95;moves(book, played, position.white) {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 109 | <code>        for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 110 | <code>            if move&#95;text(mv) == text &amp;&amp; !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 111 | <code>                return mv;</code> | Leave the current function with the displayed result. |
| 112 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 113 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 114 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 115 | <code>    NO&#95;MOVE</code> | Evaluate or continue this expression in legal&#95;book&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 116 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 117 | <code></code> | Blank line separating related declarations or steps. |
| 118 | <code>fn run() {</code> | Declare run(); its parameters and return type define the interface. |
| 119 | <code>    let book = load&#95;book();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 120 | <code>    let mut book&#95;enabled = false; // The OpeningBook option</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 121 | <code>    let mut played: Vec&lt;String&gt; = Vec::new(); // The moves of a game from the start</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 122 | <code>    let mut use&#95;book = true; // True while the game started from the starting position</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 123 | <code>    let mut use&#95;ponder = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 124 | <code>    let mut ponder&#95;diagnostics = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 125 | <code>    let mut pondered: Option&lt;Pondered&gt; = None;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 126 | <code>    let mut position&#95;words = vec!&#91;&quot;position&quot;.to&#95;string(), &quot;startpos&quot;.to&#95;string()&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 127 | <code>    let mut search = Search::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 128 | <code>    let mut position = Position::start();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 129 | <code>    let mut game&#95;history: Vec&lt;u64&gt; = Vec::new(); // The keys of the positions before this one</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 130 | <code>    // The position before the last move, its history, and the last move: a ponder</code> | Source explanation: The position before the last move, its history, and the last move: a ponder |
| 131 | <code>    // request searches there, so every reply the opponent can choose is prepared</code> | Source explanation: request searches there, so every reply the opponent can choose is prepared |
| 132 | <code>    let mut before&#95;reply: Option&lt;(Position, Vec&lt;u64&gt;, Move)&gt; = None;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>    let mut out = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 134 | <code></code> | Blank line separating related declarations or steps. |
| 135 | <code>    loop {</code> | Repeat until an explicit break, return, or other control transfer ends the loop. |
| 136 | <code>        let line = search.control.next&#95;command();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 137 | <code>        let words: Vec&lt;&amp;str&gt; = line.split&#95;whitespace().collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 138 | <code>        if words.is&#95;empty() {</code> | Test the condition and execute this branch only when it matches. |
| 139 | <code>            continue;</code> | Skip the rest of this iteration and advance the loop. |
| 140 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 141 | <code>        match words&#91;0&#93; {</code> | Select an arm by matching the expression against the listed patterns. |
| 142 | <code>            &quot;uci&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 143 | <code>                let &#95; = writeln!(out, &quot;id name Niram&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 144 | <code>                let &#95; = writeln!(out, &quot;option name Ponder type check default false&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 145 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 146 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 147 | <code>                    &quot;option name SearchDiagnostics type check default false&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 148 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 149 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 150 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>                    &quot;option name PonderDiagnostics type check default false&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 153 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 154 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 155 | <code>                    &quot;option name ChoiceDiagnostics type check default false&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 156 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 157 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 158 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 159 | <code>                    &quot;option name LesserPercent type spin default 33 min 0 max 100&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 160 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 161 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 162 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 163 | <code>                    &quot;option name LesserRank type spin default 3 min 2 max 3&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 164 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 165 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 166 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 167 | <code>                    &quot;option name LesserMargin type spin default 400 min 0 max 200000&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 168 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 169 | <code>                let &#95; = writeln!(out, &quot;option name OneMoveCheck type check default true&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 170 | <code>                let &#95; = writeln!(out, &quot;option name UsePlans type check default true&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 171 | <code>                let &#95; = writeln!(out, &quot;option name OpeningBook type check default false&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 172 | <code>                let &#95; = writeln!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 173 | <code>                    out,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 174 | <code>                    &quot;option name Seed type spin default 0 min 0 max 1000000000&quot;</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 175 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 176 | <code>                let mut plans = String::from(&quot;option name Plan type combo default Auto var Auto&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 177 | <code>                for name in PLAN&#95;NAMES {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 178 | <code>                    plans.push&#95;str(&quot; var &quot;);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 179 | <code>                    plans.push&#95;str(name);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 180 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 181 | <code>                let &#95; = writeln!(out, &quot;{plans}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 182 | <code>                let &#95; = writeln!(out, &quot;uciok&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 183 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 184 | <code>            &quot;setoption&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 185 | <code>                pondered = None;</code> | Update the named state using the expression and assignment operator shown. |
| 186 | <code>                if words.len() == 5 &amp;&amp; words&#91;1&#93; == &quot;name&quot; &amp;&amp; words&#91;3&#93; == &quot;value&quot; {</code> | Test the condition and execute this branch only when it matches. |
| 187 | <code>                    let enabled = words&#91;4&#93;.eq&#95;ignore&#95;ascii&#95;case(&quot;true&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 188 | <code>                    match words&#91;2&#93;.to&#95;ascii&#95;lowercase().as&#95;str() {</code> | Select an arm by matching the expression against the listed patterns. |
| 189 | <code>                        &quot;ponder&quot; =&gt; use&#95;ponder = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 190 | <code>                        &quot;choicediagnostics&quot; =&gt; search.report&#95;choice = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 191 | <code>                        &quot;ponderdiagnostics&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 192 | <code>                            ponder&#95;diagnostics = enabled;</code> | Update the named state using the expression and assignment operator shown. |
| 193 | <code>                            diagnostics::PONDER&#95;ENABLED</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 194 | <code>                                .store(enabled, std::sync::atomic::Ordering::Relaxed);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 195 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 196 | <code>                        &quot;searchdiagnostics&quot; =&gt; diagnostics::SEARCH&#95;ENABLED</code> | Handle this matching pattern with the expression or block on its right. |
| 197 | <code>                            .store(enabled, std::sync::atomic::Ordering::Relaxed),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 198 | <code>                        &quot;lesserpercent&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 199 | <code>                            if let Ok(percent) = words&#91;4&#93;.parse::&lt;u64&gt;() {</code> | Test the condition and execute this branch only when it matches. |
| 200 | <code>                                search.lesser&#95;percent = percent.min(100);</code> | Update the named state using the expression and assignment operator shown. |
| 201 | <code>                            }</code> | Close the preceding block, expression, call, or collection. |
| 202 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 203 | <code>                        &quot;lesserrank&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 204 | <code>                            if let Ok(rank) = words&#91;4&#93;.parse::&lt;usize&gt;() {</code> | Test the condition and execute this branch only when it matches. |
| 205 | <code>                                search.lesser&#95;rank = rank.clamp(2, 3);</code> | Update the named state using the expression and assignment operator shown. |
| 206 | <code>                            }</code> | Close the preceding block, expression, call, or collection. |
| 207 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 208 | <code>                        // 200,000 covers the gap between giving mate and being mated</code> | Source explanation: 200,000 covers the gap between giving mate and being mated |
| 209 | <code>                        &quot;lessermargin&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 210 | <code>                            if let Ok(margin) = words&#91;4&#93;.parse::&lt;i32&gt;() {</code> | Test the condition and execute this branch only when it matches. |
| 211 | <code>                                search.lesser&#95;margin = margin.clamp(0, 200&#95;000);</code> | Update the named state using the expression and assignment operator shown. |
| 212 | <code>                            }</code> | Close the preceding block, expression, call, or collection. |
| 213 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 214 | <code>                        &quot;onemovecheck&quot; =&gt; search.one&#95;move&#95;check = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 215 | <code>                        &quot;useplans&quot; =&gt; search.use&#95;plans = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 216 | <code>                        &quot;openingbook&quot; =&gt; book&#95;enabled = enabled,</code> | Handle this matching pattern with the expression or block on its right. |
| 217 | <code>                        // Seed 0 keeps the random numbers the clock started</code> | Source explanation: Seed 0 keeps the random numbers the clock started |
| 218 | <code>                        &quot;seed&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 219 | <code>                            if let Ok(seed) = words&#91;4&#93;.parse::&lt;u64&gt;()</code> | Test the condition and execute this branch only when it matches. |
| 220 | <code>                                &amp;&amp; seed &gt; 0</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 221 | <code>                            {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 222 | <code>                                search.seed(seed);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 223 | <code>                            }</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 225 | <code>                        // Any word that names no plan, such as Auto, frees the choice</code> | Source explanation: Any word that names no plan, such as Auto, frees the choice |
| 226 | <code>                        &quot;plan&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 227 | <code>                            search.forced&#95;plan = PLAN&#95;NAMES</code> | Update the named state using the expression and assignment operator shown. |
| 228 | <code>                                .iter()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 229 | <code>                                .position(&#124;name&#124; name.eq&#95;ignore&#95;ascii&#95;case(words&#91;4&#93;));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 230 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 231 | <code>                        &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 232 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 233 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 234 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 235 | <code>            &quot;ucinewgame&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 236 | <code>                pondered = None;</code> | Update the named state using the expression and assignment operator shown. |
| 237 | <code>                position&#95;words = vec!&#91;&quot;position&quot;.to&#95;string(), &quot;startpos&quot;.to&#95;string()&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 238 | <code>                position = Position::start();</code> | Update the named state using the expression and assignment operator shown. |
| 239 | <code>                played.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 240 | <code>                game&#95;history.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 241 | <code>                search.forget&#95;plan();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 242 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 243 | <code>            &quot;isready&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 244 | <code>                let &#95; = writeln!(out, &quot;readyok&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 245 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 246 | <code>            &quot;position&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 247 | <code>                position&#95;words = words.iter().map(&#124;word&#124; (&#42;word).to&#95;string()).collect();</code> | Update the named state using the expression and assignment operator shown. |
| 248 | <code>                // &quot;position startpos moves e2e4 e7e5&quot; or &quot;position fen ... moves e2e4&quot;</code> | Source explanation: &quot;position startpos moves e2e4 e7e5&quot; or &quot;position fen ... moves e2e4&quot; |
| 249 | <code>                let moves&#95;at = words.iter().position(&#124;word&#124; &#42;word == &quot;moves&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 250 | <code>                use&#95;book = words.get(1) == Some(&amp;&quot;startpos&quot;);</code> | Update the named state using the expression and assignment operator shown. |
| 251 | <code>                position = if use&#95;book {</code> | Update the named state using the expression and assignment operator shown. |
| 252 | <code>                    Position::start()</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 253 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 254 | <code>                    Position::from&#95;fen(&amp;words&#91;2..moves&#95;at.unwrap&#95;or(words.len())&#93;)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 255 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 256 | <code>                played.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 257 | <code>                game&#95;history.clear();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 258 | <code>                before&#95;reply = None;</code> | Update the named state using the expression and assignment operator shown. |
| 259 | <code>                if let Some(at) = moves&#95;at {</code> | Test the condition and execute this branch only when it matches. |
| 260 | <code>                    for text in &amp;words&#91;at + 1..&#93; {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 261 | <code>                        before&#95;reply = Some((position, game&#95;history.clone(), parse&#95;move(text)));</code> | Update the named state using the expression and assignment operator shown. |
| 262 | <code>                        game&#95;history.push(position.key);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 263 | <code>                        position = make&#95;move(&amp;position, parse&#95;move(text));</code> | Update the named state using the expression and assignment operator shown. |
| 264 | <code>                        played.push((&#42;text).to&#95;string());</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 265 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 266 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 267 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 268 | <code>            &quot;go&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 269 | <code>                let previous&#95;ponder = pondered.take();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 270 | <code>                if words.contains(&amp;&quot;perft&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 271 | <code>                    let count = perft(&amp;position, read&#95;number(&amp;words, &quot;perft&quot;) as u32);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 272 | <code>                    let &#95; = writeln!(out, &quot;perft {count}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 273 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 274 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 275 | <code>                let depth&#95;limit = if words.contains(&amp;&quot;depth&quot;) {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 276 | <code>                    Some(read&#95;number(&amp;words, &quot;depth&quot;) as i32)</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 277 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 278 | <code>                    None</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 279 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 280 | <code>                let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 281 | <code>                let clock&#95;left = read&#95;number(&amp;words, if white { &quot;wtime&quot; } else { &quot;btime&quot; }) as f64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 282 | <code>                let increment = read&#95;number(&amp;words, if white { &quot;winc&quot; } else { &quot;binc&quot; }) as f64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 283 | <code>                // Plan a thirtieth of the clock plus half the increment, and never more</code> | Source explanation: Plan a thirtieth of the clock plus half the increment, and never more |
| 284 | <code>                // than three times that or a fifth of the clock</code> | Source explanation: than three times that or a fifth of the clock |
| 285 | <code>                let mut seconds = 2.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 286 | <code>                let mut longest = 2.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 287 | <code>                if clock&#95;left &gt; 0.0 {</code> | Test the condition and execute this branch only when it matches. |
| 288 | <code>                    seconds = (clock&#95;left / 30.0 + increment / 2.0) / 1000.0;</code> | Update the named state using the expression and assignment operator shown. |
| 289 | <code>                    longest = (3.0 &#42; seconds).min(clock&#95;left / 5000.0);</code> | Update the named state using the expression and assignment operator shown. |
| 290 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 291 | <code>                if words.contains(&amp;&quot;movetime&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 292 | <code>                    seconds = read&#95;number(&amp;words, &quot;movetime&quot;) as f64 / 1000.0;</code> | Update the named state using the expression and assignment operator shown. |
| 293 | <code>                    longest = seconds;</code> | Update the named state using the expression and assignment operator shown. |
| 294 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 295 | <code>                let mode = if words.contains(&amp;&quot;ponder&quot;) {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 296 | <code>                    Mode::Ponder</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 297 | <code>                } else if words.contains(&amp;&quot;infinite&quot;) {</code> | Test the condition and execute this branch only when it matches. |
| 298 | <code>                    Mode::Infinite</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 299 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 300 | <code>                    Mode::Normal</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 301 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 302 | <code>                search.control.begin(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 303 | <code>                    mode,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 304 | <code>                    if depth&#95;limit.is&#95;some() {</code> | Test the condition and execute this branch only when it matches. |
| 305 | <code>                        f64::INFINITY</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 306 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 307 | <code>                        longest</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 308 | <code>                    },</code> | Close the preceding block, expression, call, or collection. |
| 309 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 310 | <code>                // A hit may spend extra time only from a clock with a minute in hand</code> | Source explanation: A hit may spend extra time only from a clock with a minute in hand |
| 311 | <code>                search.control.can&#95;reinvest =</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 312 | <code>                    clock&#95;left &gt;= 60&#95;000.0 &amp;&amp; !words.contains(&amp;&quot;movetime&quot;);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 313 | <code>                if let Some(last) = previous&#95;ponder</code> | Test the condition and execute this branch only when it matches. |
| 314 | <code>                    &amp;&amp; mode == Mode::Normal</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 315 | <code>                    &amp;&amp; depth&#95;limit.is&#95;none()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 316 | <code>                    &amp;&amp; last.position&#95;words == position&#95;words</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 317 | <code>                    &amp;&amp; last.ended.elapsed().as&#95;secs&#95;f64() &lt; HIT&#95;GAP</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 318 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 319 | <code>                    search.control.credit&#95;ponder(last.credit);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 320 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 321 | <code>                search.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 322 | <code>                    &quot;begin key={:016x} side={} history&#95;len={} planned&#95;ms={:.1} hard&#95;ms={:.1} command={line}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 323 | <code>                    position.key, if white { &quot;white&quot; } else { &quot;black&quot; },</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 324 | <code>                    game&#95;history.len(), seconds &#42; 1000.0, longest &#42; 1000.0</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 325 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 326 | <code>                // Remember where the opponent captured on its last move, so the search</code> | Source explanation: Remember where the opponent captured on its last move, so the search |
| 327 | <code>                // can take back there with its best move</code> | Source explanation: can take back there with its best move |
| 328 | <code>                search.retake&#95;square = None;</code> | Update the named state using the expression and assignment operator shown. |
| 329 | <code>                if let Some((before, &#95;, reply)) = &amp;before&#95;reply</code> | Test the condition and execute this branch only when it matches. |
| 330 | <code>                    &amp;&amp; captured&#95;kind(before, &#42;reply) != EMPTY</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 331 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 332 | <code>                    search.retake&#95;square = Some(move&#95;target(&#42;reply));</code> | Update the named state using the expression and assignment operator shown. |
| 333 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 334 | <code>                let started = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 335 | <code>                let mut mv = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 336 | <code>                // A book move also answers a ponder request and a hit: the engine</code> | Source explanation: A book move also answers a ponder request and a hit: the engine |
| 337 | <code>                // then waits for the hit or stop without searching</code> | Source explanation: then waits for the hit or stop without searching |
| 338 | <code>                if book&#95;enabled &amp;&amp; use&#95;book &amp;&amp; depth&#95;limit.is&#95;none() &amp;&amp; mode != Mode::Infinite {</code> | Test the condition and execute this branch only when it matches. |
| 339 | <code>                    let texts: Vec&lt;&amp;str&gt; = played.iter().map(String::as&#95;str).collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 340 | <code>                    mv = legal&#95;book&#95;move(&amp;book, &amp;position, &amp;texts);</code> | Update the named state using the expression and assignment operator shown. |
| 341 | <code>                    if mv != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 342 | <code>                        search.control.source = &quot;book&quot;;</code> | Update the named state using the expression and assignment operator shown. |
| 343 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 344 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 345 | <code>                let mut premove = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 346 | <code>                if mv == NO&#95;MOVE</code> | Test the condition and execute this branch only when it matches. |
| 347 | <code>                    &amp;&amp; mode == Mode::Ponder</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 348 | <code>                    &amp;&amp; depth&#95;limit.is&#95;none()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 349 | <code>                    &amp;&amp; let Some((before, before&#95;history, reply)) = &amp;before&#95;reply</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 350 | <code>                {</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 351 | <code>                    // Ponder on the position before the predicted reply. The table</code> | Source explanation: Ponder on the position before the predicted reply. The table |
| 352 | <code>                    // then holds a search of every reply, not just the predicted one.</code> | Source explanation: then holds a search of every reply, not just the predicted one. |
| 353 | <code>                    premove = true;</code> | Update the named state using the expression and assignment operator shown. |
| 354 | <code>                    search.control.stop&#95;on&#95;hit = true;</code> | Update the named state using the expression and assignment operator shown. |
| 355 | <code>                    // The opponent&#x27;s position gets an ordinary search for its best move</code> | Source explanation: The opponent&#x27;s position gets an ordinary search for its best move |
| 356 | <code>                    search.choice = 1;</code> | Update the named state using the expression and assignment operator shown. |
| 357 | <code>                    search.think(before, before&#95;history, seconds, longest, None);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 358 | <code>                    search.choice = CANDIDATES;</code> | Update the named state using the expression and assignment operator shown. |
| 359 | <code>                    search.control.wait();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 360 | <code>                    if search.control.mode == Mode::Normal {</code> | Test the condition and execute this branch only when it matches. |
| 361 | <code>                        // A hit: search the position the reply reached on our own</code> | Source explanation: A hit: search the position the reply reached on our own |
| 362 | <code>                        // clock, starting from the prepared table</code> | Source explanation: clock, starting from the prepared table |
| 363 | <code>                        search.control.continue&#95;after&#95;hit();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 364 | <code>                        mv = search.think(&amp;position, &amp;game&#95;history, seconds, longest, None);</code> | Update the named state using the expression and assignment operator shown. |
| 365 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 366 | <code>                        mv = search.ponder&#95;reply(before, &#42;reply);</code> | Update the named state using the expression and assignment operator shown. |
| 367 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 368 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 369 | <code>                if mv == NO&#95;MOVE &amp;&amp; !premove {</code> | Test the condition and execute this branch only when it matches. |
| 370 | <code>                    let elapsed = started.elapsed().as&#95;secs&#95;f64();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 371 | <code>                    mv = search.think(</code> | Update the named state using the expression and assignment operator shown. |
| 372 | <code>                        &amp;position,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 373 | <code>                        &amp;game&#95;history,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 374 | <code>                        (seconds - elapsed).max(0.0),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 375 | <code>                        (longest - elapsed).max(0.0),</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 376 | <code>                        depth&#95;limit,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 377 | <code>                    );</code> | Close the preceding block, expression, call, or collection. |
| 378 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 379 | <code>                mv = legal&#95;choice(&amp;position, mv);</code> | Update the named state using the expression and assignment operator shown. |
| 380 | <code>                search.control.wait();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 381 | <code>                if let Some(mut credit) = search.control.ponder&#95;credit() {</code> | Test the condition and execute this branch only when it matches. |
| 382 | <code>                    // The position before the reply searched one ply more than its</code> | Source explanation: The position before the reply searched one ply more than its |
| 383 | <code>                    // children, so a matching go recovers one depth less</code> | Source explanation: children, so a matching go recovers one depth less |
| 384 | <code>                    if premove {</code> | Test the condition and execute this branch only when it matches. |
| 385 | <code>                        credit.depth = (credit.depth - 1).max(1);</code> | Update the named state using the expression and assignment operator shown. |
| 386 | <code>                        credit.score = None;</code> | Update the named state using the expression and assignment operator shown. |
| 387 | <code>                        credit.deteriorating = false;</code> | Update the named state using the expression and assignment operator shown. |
| 388 | <code>                        credit.unstable = false;</code> | Update the named state using the expression and assignment operator shown. |
| 389 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 390 | <code>                    pondered = Some(Pondered {</code> | Update the named state using the expression and assignment operator shown. |
| 391 | <code>                        position&#95;words: position&#95;words.clone(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 392 | <code>                        credit,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 393 | <code>                        ended: Instant::now(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 394 | <code>                    });</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 395 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 396 | <code>                if ponder&#95;diagnostics {</code> | Test the condition and execute this branch only when it matches. |
| 397 | <code>                    search.control.report();</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 398 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 399 | <code>                // With no legal move (checkmate or stalemate) UCI says &quot;0000&quot;</code> | Source explanation: With no legal move (checkmate or stalemate) UCI says &quot;0000&quot; |
| 400 | <code>                let mut text = if mv == NO&#95;MOVE {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 401 | <code>                    &quot;0000&quot;.to&#95;string()</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 402 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 403 | <code>                    move&#95;text(mv)</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 404 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 405 | <code>                if use&#95;ponder &amp;&amp; mv != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 406 | <code>                    let mut reply = search.ponder&#95;reply(&amp;position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 407 | <code>                    let child = make&#95;move(&amp;position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 408 | <code>                    if reply == NO&#95;MOVE &amp;&amp; book&#95;enabled &amp;&amp; use&#95;book {</code> | Test the condition and execute this branch only when it matches. |
| 409 | <code>                        let mut continuation = played.clone();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 410 | <code>                        continuation.push(move&#95;text(mv));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 411 | <code>                        let texts: Vec&lt;&amp;str&gt; = continuation.iter().map(String::as&#95;str).collect();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 412 | <code>                        reply = legal&#95;book&#95;move(&amp;book, &amp;child, &amp;texts);</code> | Update the named state using the expression and assignment operator shown. |
| 413 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 414 | <code>                    reply = legal&#95;choice(&amp;child, reply);</code> | Update the named state using the expression and assignment operator shown. |
| 415 | <code>                    if reply != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 416 | <code>                        text.push&#95;str(&amp;format!(&quot; ponder {}&quot;, move&#95;text(reply)));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 417 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 418 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 419 | <code>                search.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 420 | <code>                    &quot;&gt; bestmove {text} source={}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 421 | <code>                    search.control.source</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 422 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 423 | <code>                diagnostics::ponder&#95;log(&amp;format!(</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 424 | <code>                    &quot;&gt; bestmove {text} source={}&quot;,</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 425 | <code>                    search.control.source</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 426 | <code>                ));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 427 | <code>                let &#95; = writeln!(out, &quot;bestmove {text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 428 | <code>                let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 429 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 430 | <code>            // The designer&#x27;s check of the plans: each plan&#x27;s weight in this position</code> | Source explanation: The designer&#x27;s check of the plans: each plan&#x27;s weight in this position |
| 431 | <code>            // and its score for every legal move that it favors</code> | Source explanation: and its score for every legal move that it favors |
| 432 | <code>            &quot;planscores&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 433 | <code>                let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 434 | <code>                generate&#95;moves(&amp;position, &amp;mut list);</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 435 | <code>                for plan in 0..PLAN&#95;COUNT {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 436 | <code>                    let weight = plan&#95;weight(plan, &amp;position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 437 | <code>                    let mut text = format!(&quot;planscores {} weight {weight}&quot;, PLAN&#95;NAMES&#91;plan&#93;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 438 | <code>                    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 439 | <code>                        if in&#95;check(&amp;make&#95;move(&amp;position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 440 | <code>                            continue;</code> | Skip the rest of this iteration and advance the loop. |
| 441 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 442 | <code>                        let fit = plan&#95;score(plan, &amp;position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 443 | <code>                        if fit != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 444 | <code>                            text.push&#95;str(&amp;format!(&quot; {}={fit}&quot;, move&#95;text(mv)));</code> | Evaluate or continue this expression in run(); a final expression without a semicolon supplies its block&#x27;s value. |
| 445 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 446 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 447 | <code>                    let &#95; = writeln!(out, &quot;{text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 448 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 449 | <code>                let &#95; = writeln!(out, &quot;planscores done&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 450 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 451 | <code>            &quot;eval&quot; =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 452 | <code>                let &#95; = writeln!(out, &quot;eval {}&quot;, evaluate(&amp;position));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 453 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 454 | <code>            &quot;quit&quot; =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 455 | <code>            &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 456 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 457 | <code>        let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 458 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 459 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 460 | <code></code> | Blank line separating related declarations or steps. |
| 461 | <code>fn main() {</code> | Declare main(); its parameters and return type define the interface. |
| 462 | <code>    // A panic must not leave the GUI waiting for a move forever: report the</code> | Source explanation: A panic must not leave the GUI waiting for a move forever: report the |
| 463 | <code>    // error, answer the pending &quot;go&quot;, and end the process. Only the first</code> | Source explanation: error, answer the pending &quot;go&quot;, and end the process. Only the first |
| 464 | <code>    // panicking thread answers; any other waits in call&#95;once until the process</code> | Source explanation: panicking thread answers; any other waits in call&#95;once until the process |
| 465 | <code>    // ends, so the GUI sees one bestmove</code> | Source explanation: ends, so the GUI sees one bestmove |
| 466 | <code>    std::panic::set&#95;hook(Box::new(&#124;info&#124; {</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 467 | <code>        static ANSWER: std::sync::Once = std::sync::Once::new();</code> | Define ANSWER, including its explicit type and initial value. |
| 468 | <code>        ANSWER.call&#95;once(&#124;&#124; {</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 469 | <code>            println!(&quot;info string error {info}&quot;);</code> | Format and send text to the output destination shown. |
| 470 | <code>            println!(&quot;bestmove 0000&quot;);</code> | Format and send text to the output destination shown. |
| 471 | <code>            std::process::exit(1);</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 472 | <code>        });</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 473 | <code>    }));</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 474 | <code>    // The search calls itself once per ply, so it runs on a thread with a large stack</code> | Source explanation: The search calls itself once per ply, so it runs on a thread with a large stack |
| 475 | <code>    let worker = std::thread::Builder::new()</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 476 | <code>        .stack&#95;size(STACK&#95;BYTES)</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 477 | <code>        .spawn(run);</code> | Evaluate or continue this expression in main(); a final expression without a semicolon supplies its block&#x27;s value. |
| 478 | <code>    if let Ok(handle) = worker {</code> | Test the condition and execute this branch only when it matches. |
| 479 | <code>        let &#95; = handle.join();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 480 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 481 | <code>}</code> | Close the preceding block, expression, call, or collection. |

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

### plans.rs

Ten plans: a weight for each position and a score for each move.

[Open source](src/plans.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! The plans of Niram. A plan is a familiar idea, such as attacking the king</code> | Source explanation: The plans of Niram. A plan is a familiar idea, such as attacking the king |
| 2 | <code>//! or pushing a passed pawn. Each plan gives two numbers: a weight that says how well</code> | Source explanation: or pushing a passed pawn. Each plan gives two numbers: a weight that says how well |
| 3 | <code>//! the plan suits a position, and a score that says how well a move serves the plan.</code> | Source explanation: the plan suits a position, and a score that says how well a move serves the plan. |
| 4 | <code>//! The engine holds one plan for several moves and prefers the candidate move with</code> | Source explanation: The engine holds one plan for several moves and prefers the candidate move with |
| 5 | <code>//! the highest score, so its moves in a row serve one idea.</code> | Source explanation: the highest score, so its moves in a row serve one idea. |
| 6 | <code></code> | Blank line separating related declarations or steps. |
| 7 | <code>use crate::attacks::{KNIGHT&#95;ATTACKS, PAWN&#95;ATTACKS, in&#95;check};</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code>use crate::board::{</code> | Bring the named items into scope; no chess search runs here. |
| 9 | <code>    BISHOP, EMPTY, KING, KNIGHT, Move, PAWN, Position, QUEEN, ROOK, move&#95;promotion, move&#95;start,</code> | Continue the enclosing declaration or initialization expression. |
| 10 | <code>    move&#95;target,</code> | Continue the enclosing declaration or initialization expression. |
| 11 | <code>};</code> | Close the preceding block, expression, call, or collection. |
| 12 | <code>use crate::evaluation::PIECE&#95;VALUES;</code> | Bring the named items into scope; no chess search runs here. |
| 13 | <code>use crate::make&#95;move::make&#95;move;</code> | Bring the named items into scope; no chess search runs here. |
| 14 | <code>use crate::search::{captured&#95;kind, material};</code> | Bring the named items into scope; no chess search runs here. |
| 15 | <code></code> | Blank line separating related declarations or steps. |
| 16 | <code>pub const PLAN&#95;COUNT: usize = 10;</code> | Define PLAN&#95;COUNT, including its explicit type and initial value. |
| 17 | <code></code> | Blank line separating related declarations or steps. |
| 18 | <code>const KING&#95;ATTACK: usize = 0;</code> | Define KING&#95;ATTACK, including its explicit type and initial value. |
| 19 | <code>const PAWN&#95;STORM: usize = 1;</code> | Define PAWN&#95;STORM, including its explicit type and initial value. |
| 20 | <code>const PASSED&#95;PAWN: usize = 2;</code> | Define PASSED&#95;PAWN, including its explicit type and initial value. |
| 21 | <code>const OPEN&#95;FILE: usize = 3;</code> | Define OPEN&#95;FILE, including its explicit type and initial value. |
| 22 | <code>const SIMPLIFY: usize = 4;</code> | Define SIMPLIFY, including its explicit type and initial value. |
| 23 | <code>const KNIGHT&#95;OUTPOST: usize = 5;</code> | Define KNIGHT&#95;OUTPOST, including its explicit type and initial value. |
| 24 | <code>const CENTER: usize = 6;</code> | Define CENTER, including its explicit type and initial value. |
| 25 | <code>const DEVELOPMENT: usize = 7;</code> | Define DEVELOPMENT, including its explicit type and initial value. |
| 26 | <code>const QUEENSIDE&#95;PUSH: usize = 8;</code> | Define QUEENSIDE&#95;PUSH, including its explicit type and initial value. |
| 27 | <code>const KING&#95;ACTIVITY: usize = 9;</code> | Define KING&#95;ACTIVITY, including its explicit type and initial value. |
| 28 | <code></code> | Blank line separating related declarations or steps. |
| 29 | <code>/// The name of each plan, one word each so a UCI option can carry it.</code> | Source explanation: The name of each plan, one word each so a UCI option can carry it. |
| 30 | <code>pub const PLAN&#95;NAMES: &#91;&amp;str; PLAN&#95;COUNT&#93; = &#91;</code> | Define PLAN&#95;NAMES, including its explicit type and initial value. |
| 31 | <code>    &quot;KingAttack&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 32 | <code>    &quot;PawnStorm&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 33 | <code>    &quot;PassedPawn&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 34 | <code>    &quot;OpenFile&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 35 | <code>    &quot;Simplify&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 36 | <code>    &quot;KnightOutpost&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 37 | <code>    &quot;Center&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 38 | <code>    &quot;Development&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 39 | <code>    &quot;QueensidePush&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 40 | <code>    &quot;KingActivity&quot;,</code> | Continue the enclosing declaration or initialization expression. |
| 41 | <code>&#93;;</code> | Close the preceding block, expression, call, or collection. |
| 42 | <code></code> | Blank line separating related declarations or steps. |
| 43 | <code>const FILE&#95;A: u64 = 0x0101&#95;0101&#95;0101&#95;0101; // The squares a8 to a1</code> | Define FILE&#95;A, including its explicit type and initial value. |
| 44 | <code></code> | Blank line separating related declarations or steps. |
| 45 | <code>/// Row 0 is rank 8, and column 0 is file a.</code> | Source explanation: Row 0 is rank 8, and column 0 is file a. |
| 46 | <code>fn row(square: usize) -&gt; i32 {</code> | Declare row(); its parameters and return type define the interface. |
| 47 | <code>    (square / 8) as i32</code> | Evaluate or continue this expression in row(); a final expression without a semicolon supplies its block&#x27;s value. |
| 48 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 49 | <code></code> | Blank line separating related declarations or steps. |
| 50 | <code>fn col(square: usize) -&gt; i32 {</code> | Declare col(); its parameters and return type define the interface. |
| 51 | <code>    (square % 8) as i32</code> | Evaluate or continue this expression in col(); a final expression without a semicolon supplies its block&#x27;s value. |
| 52 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 53 | <code></code> | Blank line separating related declarations or steps. |
| 54 | <code>/// The number of king steps between two squares.</code> | Source explanation: The number of king steps between two squares. |
| 55 | <code>fn distance(first: usize, second: usize) -&gt; i32 {</code> | Declare distance(); its parameters and return type define the interface. |
| 56 | <code>    (row(first) - row(second))</code> | Evaluate or continue this expression in distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 57 | <code>        .abs()</code> | Evaluate or continue this expression in distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 58 | <code>        .max((col(first) - col(second)).abs())</code> | Evaluate or continue this expression in distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 59 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 60 | <code></code> | Blank line separating related declarations or steps. |
| 61 | <code>/// The rank of a square counted from the side&#x27;s own back rank, 1 to 8.</code> | Source explanation: The rank of a square counted from the side&#x27;s own back rank, 1 to 8. |
| 62 | <code>fn rank&#95;for(square: usize, white: bool) -&gt; i32 {</code> | Declare rank&#95;for(); its parameters and return type define the interface. |
| 63 | <code>    if white {</code> | Test the condition and execute this branch only when it matches. |
| 64 | <code>        8 - row(square)</code> | Evaluate or continue this expression in rank&#95;for(); a final expression without a semicolon supplies its block&#x27;s value. |
| 65 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 66 | <code>        row(square) + 1</code> | Evaluate or continue this expression in rank&#95;for(); a final expression without a semicolon supplies its block&#x27;s value. |
| 67 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 68 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 69 | <code></code> | Blank line separating related declarations or steps. |
| 70 | <code>/// The king steps from a square to the nearest of the four center squares, 0 to 3.</code> | Source explanation: The king steps from a square to the nearest of the four center squares, 0 to 3. |
| 71 | <code>fn center&#95;distance(square: usize) -&gt; i32 {</code> | Declare center&#95;distance(); its parameters and return type define the interface. |
| 72 | <code>    let rows = if row(square) &lt;= 3 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 73 | <code>        3 - row(square)</code> | Evaluate or continue this expression in center&#95;distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 74 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 75 | <code>        row(square) - 4</code> | Evaluate or continue this expression in center&#95;distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 76 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 77 | <code>    let cols = if col(square) &lt;= 3 {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 78 | <code>        3 - col(square)</code> | Evaluate or continue this expression in center&#95;distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 79 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 80 | <code>        col(square) - 4</code> | Evaluate or continue this expression in center&#95;distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 81 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 82 | <code>    rows.max(cols)</code> | Evaluate or continue this expression in center&#95;distance(); a final expression without a semicolon supplies its block&#x27;s value. |
| 83 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 84 | <code></code> | Blank line separating related declarations or steps. |
| 85 | <code>fn pieces(position: &amp;Position, white: bool, kind: u8) -&gt; u64 {</code> | Declare pieces(); its parameters and return type define the interface. |
| 86 | <code>    position.by&#95;side&#91;usize::from(!white)&#93; &amp; position.by&#95;kind&#91;kind as usize&#93;</code> | Evaluate or continue this expression in pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 87 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 88 | <code></code> | Blank line separating related declarations or steps. |
| 89 | <code>fn king&#95;square(position: &amp;Position, white: bool) -&gt; usize {</code> | Declare king&#95;square(); its parameters and return type define the interface. |
| 90 | <code>    pieces(position, white, KING).trailing&#95;zeros() as usize</code> | Evaluate or continue this expression in king&#95;square(); a final expression without a semicolon supplies its block&#x27;s value. |
| 91 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 92 | <code></code> | Blank line separating related declarations or steps. |
| 93 | <code>fn file&#95;of(column: i32) -&gt; u64 {</code> | Declare file&#95;of(); its parameters and return type define the interface. |
| 94 | <code>    FILE&#95;A &lt;&lt; column</code> | Evaluate or continue this expression in file&#95;of(); a final expression without a semicolon supplies its block&#x27;s value. |
| 95 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 96 | <code></code> | Blank line separating related declarations or steps. |
| 97 | <code>/// The file of a column and the files beside it.</code> | Source explanation: The file of a column and the files beside it. |
| 98 | <code>fn near&#95;files(column: i32) -&gt; u64 {</code> | Declare near&#95;files(); its parameters and return type define the interface. |
| 99 | <code>    let mut files = file&#95;of(column);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 100 | <code>    if column &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 101 | <code>        files &#124;= file&#95;of(column - 1);</code> | Update the named state using the expression and assignment operator shown. |
| 102 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 103 | <code>    if column &lt; 7 {</code> | Test the condition and execute this branch only when it matches. |
| 104 | <code>        files &#124;= file&#95;of(column + 1);</code> | Update the named state using the expression and assignment operator shown. |
| 105 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 106 | <code>    files</code> | Evaluate or continue this expression in near&#95;files(); a final expression without a semicolon supplies its block&#x27;s value. |
| 107 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 108 | <code></code> | Blank line separating related declarations or steps. |
| 109 | <code>/// The squares on the rows a pawn of the side on the square has yet to cross.</code> | Source explanation: The squares on the rows a pawn of the side on the square has yet to cross. |
| 110 | <code>fn ahead(square: usize, white: bool) -&gt; u64 {</code> | Declare ahead(); its parameters and return type define the interface. |
| 111 | <code>    if white {</code> | Test the condition and execute this branch only when it matches. |
| 112 | <code>        (1u64 &lt;&lt; (row(square) &#42; 8)) - 1 // Row 0 is rank 8, so White&#x27;s pawns go to row 0</code> | Evaluate or continue this expression in ahead(); a final expression without a semicolon supplies its block&#x27;s value. |
| 113 | <code>    } else if row(square) == 7 {</code> | Test the condition and execute this branch only when it matches. |
| 114 | <code>        0</code> | Evaluate or continue this expression in ahead(); a final expression without a semicolon supplies its block&#x27;s value. |
| 115 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 116 | <code>        !((1u64 &lt;&lt; ((row(square) + 1) &#42; 8)) - 1)</code> | Evaluate or continue this expression in ahead(); a final expression without a semicolon supplies its block&#x27;s value. |
| 117 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 118 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 119 | <code></code> | Blank line separating related declarations or steps. |
| 120 | <code>/// Return true if no enemy pawn stands ahead of the square on its file or the files</code> | Source explanation: Return true if no enemy pawn stands ahead of the square on its file or the files |
| 121 | <code>/// beside it, so a pawn of the side on the square is a passed pawn.</code> | Source explanation: beside it, so a pawn of the side on the square is a passed pawn. |
| 122 | <code>fn is&#95;passed(position: &amp;Position, square: usize, white: bool) -&gt; bool {</code> | Declare is&#95;passed(); its parameters and return type define the interface. |
| 123 | <code>    pieces(position, !white, PAWN) &amp; near&#95;files(col(square)) &amp; ahead(square, white) == 0</code> | Evaluate or continue this expression in is&#95;passed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 124 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 125 | <code></code> | Blank line separating related declarations or steps. |
| 126 | <code>/// The outpost squares of the side: on its ranks 4 to 6, guarded by one of its pawns,</code> | Source explanation: The outpost squares of the side: on its ranks 4 to 6, guarded by one of its pawns, |
| 127 | <code>/// free of its own pieces, and out of reach of every enemy pawn.</code> | Source explanation: free of its own pieces, and out of reach of every enemy pawn. |
| 128 | <code>fn outposts(position: &amp;Position, white: bool) -&gt; u64 {</code> | Declare outposts(); its parameters and return type define the interface. |
| 129 | <code>    let own = position.by&#95;side&#91;usize::from(!white)&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 130 | <code>    let own&#95;pawns = pieces(position, white, PAWN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 131 | <code>    let enemy&#95;pawns = pieces(position, !white, PAWN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 132 | <code>    let mut squares = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 133 | <code>    for square in 0..64 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 134 | <code>        if !(4..=6).contains(&amp;rank&#95;for(square, white)) &#124;&#124; own &amp; (1u64 &lt;&lt; square) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 135 | <code>            continue;</code> | Skip the rest of this iteration and advance the loop. |
| 136 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 137 | <code>        // An enemy pawn standing on the square would attack the squares from which</code> | Source explanation: An enemy pawn standing on the square would attack the squares from which |
| 138 | <code>        // an own pawn guards it</code> | Source explanation: an own pawn guards it |
| 139 | <code>        let guarded = PAWN&#95;ATTACKS&#91;usize::from(white)&#93;&#91;square&#93; &amp; own&#95;pawns != 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 140 | <code>        let beside = near&#95;files(col(square)) &amp; !file&#95;of(col(square));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 141 | <code>        if guarded &amp;&amp; enemy&#95;pawns &amp; beside &amp; ahead(square, white) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 142 | <code>            squares &#124;= 1u64 &lt;&lt; square;</code> | Update the named state using the expression and assignment operator shown. |
| 143 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 144 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 145 | <code>    squares</code> | Evaluate or continue this expression in outposts(); a final expression without a semicolon supplies its block&#x27;s value. |
| 146 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 147 | <code></code> | Blank line separating related declarations or steps. |
| 148 | <code>/// The knights, bishops, rooks, and queens of both sides.</code> | Source explanation: The knights, bishops, rooks, and queens of both sides. |
| 149 | <code>fn piece&#95;count(position: &amp;Position) -&gt; u32 {</code> | Declare piece&#95;count(); its parameters and return type define the interface. |
| 150 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 151 | <code>    (kinds&#91;KNIGHT as usize&#93; &#124; kinds&#91;BISHOP as usize&#93; &#124; kinds&#91;ROOK as usize&#93; &#124; kinds&#91;QUEEN as usize&#93;)</code> | Evaluate or continue this expression in piece&#95;count(); a final expression without a semicolon supplies its block&#x27;s value. |
| 152 | <code>        .count&#95;ones()</code> | Evaluate or continue this expression in piece&#95;count(); a final expression without a semicolon supplies its block&#x27;s value. |
| 153 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 154 | <code></code> | Blank line separating related declarations or steps. |
| 155 | <code>/// The knights and bishops of the side still on its back rank, plus one while the</code> | Source explanation: The knights and bishops of the side still on its back rank, plus one while the |
| 156 | <code>/// side keeps a castling right.</code> | Source explanation: side keeps a castling right. |
| 157 | <code>fn undeveloped(position: &amp;Position, white: bool) -&gt; u32 {</code> | Declare undeveloped(); its parameters and return type define the interface. |
| 158 | <code>    let back&#95;rank: u64 = if white { 0xFF &lt;&lt; 56 } else { 0xFF };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 159 | <code>    let minors = pieces(position, white, KNIGHT) &#124; pieces(position, white, BISHOP);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 160 | <code>    let rights = if white {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 161 | <code>        position.castling &amp; 3</code> | Evaluate or continue this expression in undeveloped(); a final expression without a semicolon supplies its block&#x27;s value. |
| 162 | <code>    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 163 | <code>        position.castling &amp; 12</code> | Evaluate or continue this expression in undeveloped(); a final expression without a semicolon supplies its block&#x27;s value. |
| 164 | <code>    };</code> | Close the preceding block, expression, call, or collection. |
| 165 | <code>    (minors &amp; back&#95;rank).count&#95;ones() + u32::from(rights != 0)</code> | Evaluate or continue this expression in undeveloped(); a final expression without a semicolon supplies its block&#x27;s value. |
| 166 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 167 | <code></code> | Blank line separating related declarations or steps. |
| 168 | <code>/// The king steps from a square to the nearest pawn of either side.</code> | Source explanation: The king steps from a square to the nearest pawn of either side. |
| 169 | <code>fn nearest&#95;pawn(position: &amp;Position, square: usize) -&gt; i32 {</code> | Declare nearest&#95;pawn(); its parameters and return type define the interface. |
| 170 | <code>    let mut pawns = position.by&#95;kind&#91;PAWN as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 171 | <code>    let mut nearest = 8;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 172 | <code>    while pawns != 0 {</code> | Repeat this block while its condition remains true. |
| 173 | <code>        nearest = nearest.min(distance(square, pawns.trailing&#95;zeros() as usize));</code> | Update the named state using the expression and assignment operator shown. |
| 174 | <code>        pawns &amp;= pawns - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 175 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 176 | <code>    nearest</code> | Evaluate or continue this expression in nearest&#95;pawn(); a final expression without a semicolon supplies its block&#x27;s value. |
| 177 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 178 | <code></code> | Blank line separating related declarations or steps. |
| 179 | <code>/// Return how well the plan suits the side to move: 0 when the plan does not apply,</code> | Source explanation: Return how well the plan suits the side to move: 0 when the plan does not apply, |
| 180 | <code>/// and a larger number for a plan a player would reach for sooner.</code> | Source explanation: and a larger number for a plan a player would reach for sooner. |
| 181 | <code>pub fn plan&#95;weight(plan: usize, position: &amp;Position) -&gt; i32 {</code> | Declare plan&#95;weight(); its parameters and return type define the interface. |
| 182 | <code>    let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 183 | <code>    let own&#95;king = col(king&#95;square(position, white));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 184 | <code>    let enemy&#95;king = col(king&#95;square(position, !white));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 185 | <code>    let own&#95;pawns = pieces(position, white, PAWN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 186 | <code>    let own&#95;rooks = pieces(position, white, ROOK);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 187 | <code>    let own&#95;queens = pieces(position, white, QUEEN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 188 | <code>    let developed = undeveloped(position, white) &lt;= 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 189 | <code>    match plan {</code> | Select an arm by matching the expression against the listed patterns. |
| 190 | <code>        KING&#95;ATTACK =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 191 | <code>            if own&#95;queens != 0 &amp;&amp; developed {</code> | Test the condition and execute this branch only when it matches. |
| 192 | <code>                return 2;</code> | Leave the current function with the displayed result. |
| 193 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 194 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 195 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 196 | <code>        PAWN&#95;STORM =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 197 | <code>            // The kings stand on opposite wings, so advancing pawns bare no own king</code> | Source explanation: The kings stand on opposite wings, so advancing pawns bare no own king |
| 198 | <code>            let opposite = (own&#95;king &lt;= 2 &amp;&amp; enemy&#95;king &gt;= 5) &#124;&#124; (own&#95;king &gt;= 5 &amp;&amp; enemy&#95;king &lt;= 2);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 199 | <code>            if opposite &amp;&amp; (own&#95;queens &#124; own&#95;rooks) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 200 | <code>                return 5;</code> | Leave the current function with the displayed result. |
| 201 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 202 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 203 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 204 | <code>        PASSED&#95;PAWN =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 205 | <code>            let mut pawns = own&#95;pawns;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 206 | <code>            while pawns != 0 {</code> | Repeat this block while its condition remains true. |
| 207 | <code>                if is&#95;passed(position, pawns.trailing&#95;zeros() as usize, white) {</code> | Test the condition and execute this branch only when it matches. |
| 208 | <code>                    return 4;</code> | Leave the current function with the displayed result. |
| 209 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 210 | <code>                pawns &amp;= pawns - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 211 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 212 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 213 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 214 | <code>        OPEN&#95;FILE =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 215 | <code>            // A file with no own pawn and no own rook is a file to take</code> | Source explanation: A file with no own pawn and no own rook is a file to take |
| 216 | <code>            for column in 0..8 {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 217 | <code>                let file = file&#95;of(column);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 218 | <code>                if own&#95;rooks != 0 &amp;&amp; own&#95;pawns &amp; file == 0 &amp;&amp; own&#95;rooks &amp; file == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 219 | <code>                    return 3;</code> | Leave the current function with the displayed result. |
| 220 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 221 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 222 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 223 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code>        SIMPLIFY =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 225 | <code>            // The side ahead trades pieces to reach a won ending</code> | Source explanation: The side ahead trades pieces to reach a won ending |
| 226 | <code>            let balance = material(position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 227 | <code>            if balance &gt;= 200 {</code> | Test the condition and execute this branch only when it matches. |
| 228 | <code>                return 5;</code> | Leave the current function with the displayed result. |
| 229 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 230 | <code>            if balance &gt;= 100 {</code> | Test the condition and execute this branch only when it matches. |
| 231 | <code>                return 3;</code> | Leave the current function with the displayed result. |
| 232 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 233 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 234 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 235 | <code>        KNIGHT&#95;OUTPOST =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 236 | <code>            if pieces(position, white, KNIGHT) != 0 &amp;&amp; outposts(position, white) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 237 | <code>                return 3;</code> | Leave the current function with the displayed result. |
| 238 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 239 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 240 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 241 | <code>        CENTER =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 242 | <code>            if piece&#95;count(position) &gt;= 10 {</code> | Test the condition and execute this branch only when it matches. |
| 243 | <code>                return 2;</code> | Leave the current function with the displayed result. |
| 244 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 245 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 246 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 247 | <code>        DEVELOPMENT =&gt; match undeveloped(position, white) {</code> | Handle this matching pattern with the expression or block on its right. |
| 248 | <code>            0 =&gt; 0,</code> | Handle this matching pattern with the expression or block on its right. |
| 249 | <code>            1 =&gt; 2,</code> | Handle this matching pattern with the expression or block on its right. |
| 250 | <code>            &#95; =&gt; 6,</code> | Handle this matching pattern with the expression or block on its right. |
| 251 | <code>        },</code> | Close the preceding block, expression, call, or collection. |
| 252 | <code>        QUEENSIDE&#95;PUSH =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 253 | <code>            let wing = file&#95;of(0) &#124; file&#95;of(1) &#124; file&#95;of(2);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 254 | <code>            if own&#95;king &gt;= 4 &amp;&amp; developed &amp;&amp; piece&#95;count(position) &gt;= 6 &amp;&amp; own&#95;pawns &amp; wing != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 255 | <code>                return 2;</code> | Leave the current function with the displayed result. |
| 256 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 257 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 258 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 259 | <code>        KING&#95;ACTIVITY =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 260 | <code>            if position.by&#95;kind&#91;QUEEN as usize&#93; == 0 &amp;&amp; piece&#95;count(position) &lt;= 4 {</code> | Test the condition and execute this branch only when it matches. |
| 261 | <code>                return 6;</code> | Leave the current function with the displayed result. |
| 262 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 263 | <code>            0</code> | Evaluate or continue this expression in plan&#95;weight(); a final expression without a semicolon supplies its block&#x27;s value. |
| 264 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 265 | <code>        &#95; =&gt; 0,</code> | Handle this matching pattern with the expression or block on its right. |
| 266 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 267 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 268 | <code></code> | Blank line separating related declarations or steps. |
| 269 | <code>/// Return how well the move serves the plan: 0 for a move the plan has no use for.</code> | Source explanation: Return how well the move serves the plan: 0 for a move the plan has no use for. |
| 270 | <code>pub fn plan&#95;score(plan: usize, position: &amp;Position, mv: Move) -&gt; i32 {</code> | Declare plan&#95;score(); its parameters and return type define the interface. |
| 271 | <code>    let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 272 | <code>    let start = move&#95;start(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 273 | <code>    let target = move&#95;target(mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 274 | <code>    let kind = position.board&#91;start&#93; &amp; 7;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 275 | <code>    let victim = captured&#95;kind(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 276 | <code>    let enemy&#95;king = king&#95;square(position, !white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 277 | <code>    let rank = rank&#95;for(target, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 278 | <code>    let own&#95;pawns = pieces(position, white, PAWN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 279 | <code>    match plan {</code> | Select an arm by matching the expression against the listed patterns. |
| 280 | <code>        KING&#95;ATTACK =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 281 | <code>            if kind == KING {</code> | Test the condition and execute this branch only when it matches. |
| 282 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 283 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 284 | <code>            if kind == PAWN {</code> | Test the condition and execute this branch only when it matches. |
| 285 | <code>                // A pawn on the king&#x27;s file or beside it opens lines toward the king</code> | Source explanation: A pawn on the king&#x27;s file or beside it opens lines toward the king |
| 286 | <code>                return if (col(target) - col(enemy&#95;king)).abs() &lt;= 1 {</code> | Leave the current function with the displayed result. |
| 287 | <code>                    10</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 288 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 289 | <code>                    0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 290 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 291 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 292 | <code>            let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 293 | <code>            let gain = distance(start, enemy&#95;king) - distance(target, enemy&#95;king);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 294 | <code>            if gain &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 295 | <code>                score += 10 &#42; gain;</code> | Update the named state using the expression and assignment operator shown. |
| 296 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 297 | <code>            if distance(target, enemy&#95;king) &lt;= 2 &amp;&amp; distance(start, enemy&#95;king) &gt; 2 {</code> | Test the condition and execute this branch only when it matches. |
| 298 | <code>                score += 15;</code> | Update the named state using the expression and assignment operator shown. |
| 299 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 300 | <code>            if in&#95;check(&amp;make&#95;move(position, mv), !white) {</code> | Test the condition and execute this branch only when it matches. |
| 301 | <code>                score += 15;</code> | Update the named state using the expression and assignment operator shown. |
| 302 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 303 | <code>            score</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 304 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 305 | <code>        PAWN&#95;STORM =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 306 | <code>            let near&#95;king = (col(target) - col(enemy&#95;king)).abs() &lt;= 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 307 | <code>            if kind == PAWN &amp;&amp; near&#95;king {</code> | Test the condition and execute this branch only when it matches. |
| 308 | <code>                return 20 + 5 &#42; rank; // The further the pawn, the nearer the breakthrough</code> | Leave the current function with the displayed result. |
| 309 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 310 | <code>            let fresh = col(start) != col(target);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 311 | <code>            if kind == ROOK &amp;&amp; near&#95;king &amp;&amp; fresh &amp;&amp; own&#95;pawns &amp; file&#95;of(col(target)) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 312 | <code>                return 15; // A rook behind the storm</code> | Leave the current function with the displayed result. |
| 313 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 314 | <code>            0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 315 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 316 | <code>        PASSED&#95;PAWN =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 317 | <code>            if kind == PAWN {</code> | Test the condition and execute this branch only when it matches. |
| 318 | <code>                if move&#95;promotion(mv) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 319 | <code>                    return 90;</code> | Leave the current function with the displayed result. |
| 320 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 321 | <code>                if is&#95;passed(&amp;make&#95;move(position, mv), target, white) {</code> | Test the condition and execute this branch only when it matches. |
| 322 | <code>                    return 30 + 5 &#42; rank;</code> | Leave the current function with the displayed result. |
| 323 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 324 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 325 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 326 | <code>            let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 327 | <code>            let mut pawns = own&#95;pawns;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 328 | <code>            while pawns != 0 {</code> | Repeat this block while its condition remains true. |
| 329 | <code>                let pawn = pawns.trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 330 | <code>                pawns &amp;= pawns - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 331 | <code>                if !is&#95;passed(position, pawn, white) {</code> | Test the condition and execute this branch only when it matches. |
| 332 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 333 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 334 | <code>                // A rook belongs behind the passed pawn, and the king beside it</code> | Source explanation: A rook belongs behind the passed pawn, and the king beside it |
| 335 | <code>                let behind = col(target) == col(pawn) &amp;&amp; rank &lt; rank&#95;for(pawn, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 336 | <code>                if kind == ROOK &amp;&amp; behind &amp;&amp; col(start) != col(pawn) {</code> | Test the condition and execute this branch only when it matches. |
| 337 | <code>                    score = score.max(25);</code> | Update the named state using the expression and assignment operator shown. |
| 338 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 339 | <code>                if kind == KING &amp;&amp; distance(target, pawn) &lt; distance(start, pawn) {</code> | Test the condition and execute this branch only when it matches. |
| 340 | <code>                    score = score.max(10);</code> | Update the named state using the expression and assignment operator shown. |
| 341 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 342 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 343 | <code>            score</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 344 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 345 | <code>        OPEN&#95;FILE =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 346 | <code>            if kind != ROOK &amp;&amp; kind != QUEEN {</code> | Test the condition and execute this branch only when it matches. |
| 347 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 348 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 349 | <code>            let file = file&#95;of(col(target));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 350 | <code>            let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 351 | <code>            if col(start) != col(target) &amp;&amp; own&#95;pawns &amp; file == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 352 | <code>                // A file with no pawn at all is open; one with an enemy pawn is half open</code> | Source explanation: A file with no pawn at all is open; one with an enemy pawn is half open |
| 353 | <code>                score = if position.by&#95;kind&#91;PAWN as usize&#93; &amp; file == 0 {</code> | Update the named state using the expression and assignment operator shown. |
| 354 | <code>                    30</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 355 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 356 | <code>                    20</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 357 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 358 | <code>                let heavy = pieces(position, white, ROOK) &#124; pieces(position, white, QUEEN);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 359 | <code>                if heavy &amp; file &amp; !(1u64 &lt;&lt; start) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 360 | <code>                    score += 15; // Two heavy pieces on one file</code> | Update the named state using the expression and assignment operator shown. |
| 361 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 362 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 363 | <code>            if rank == 7 &amp;&amp; rank&#95;for(start, white) != 7 {</code> | Test the condition and execute this branch only when it matches. |
| 364 | <code>                score += 20; // The seventh rank, where the enemy pawns start</code> | Update the named state using the expression and assignment operator shown. |
| 365 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 366 | <code>            if kind == QUEEN {</code> | Test the condition and execute this branch only when it matches. |
| 367 | <code>                score /= 2;</code> | Update the named state using the expression and assignment operator shown. |
| 368 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 369 | <code>            score</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 370 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 371 | <code>        SIMPLIFY =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 372 | <code>            if victim == EMPTY &#124;&#124; kind == PAWN &#124;&#124; kind == KING {</code> | Test the condition and execute this branch only when it matches. |
| 373 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 374 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 375 | <code>            let gain = PIECE&#95;VALUES&#91;victim as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 376 | <code>            let cost = PIECE&#95;VALUES&#91;kind as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 377 | <code>            if victim != PAWN &amp;&amp; gain == cost {</code> | Test the condition and execute this branch only when it matches. |
| 378 | <code>                return 30 + gain / 20; // An even trade, worth more for a bigger piece</code> | Leave the current function with the displayed result. |
| 379 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 380 | <code>            if gain &gt; cost {</code> | Test the condition and execute this branch only when it matches. |
| 381 | <code>                return 20;</code> | Leave the current function with the displayed result. |
| 382 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 383 | <code>            0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 384 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 385 | <code>        KNIGHT&#95;OUTPOST =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 386 | <code>            if kind != KNIGHT {</code> | Test the condition and execute this branch only when it matches. |
| 387 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 388 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 389 | <code>            let squares = outposts(position, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 390 | <code>            if squares &amp; (1u64 &lt;&lt; target) != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 391 | <code>                return 40;</code> | Leave the current function with the displayed result. |
| 392 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 393 | <code>            // One jump away from an outpost, and not so before the move</code> | Source explanation: One jump away from an outpost, and not so before the move |
| 394 | <code>            if KNIGHT&#95;ATTACKS&#91;target&#93; &amp; squares != 0 &amp;&amp; KNIGHT&#95;ATTACKS&#91;start&#93; &amp; squares == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 395 | <code>                return 15;</code> | Leave the current function with the displayed result. |
| 396 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 397 | <code>            0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 398 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 399 | <code>        CENTER =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 400 | <code>            let middle =</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 401 | <code>                &#124;square: usize&#124; (3..=4).contains(&amp;row(square)) &amp;&amp; (3..=4).contains(&amp;col(square));</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 402 | <code>            let wide =</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 403 | <code>                &#124;square: usize&#124; (2..=5).contains(&amp;row(square)) &amp;&amp; (2..=5).contains(&amp;col(square));</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 404 | <code>            match kind {</code> | Select an arm by matching the expression against the listed patterns. |
| 405 | <code>                PAWN if middle(target) =&gt; 30,</code> | Handle this matching pattern with the expression or block on its right. |
| 406 | <code>                PAWN if wide(target) &amp;&amp; (3..=4).contains(&amp;row(target)) =&gt; 15,</code> | Handle this matching pattern with the expression or block on its right. |
| 407 | <code>                KNIGHT &#124; BISHOP if middle(target) &amp;&amp; !middle(start) =&gt; 20,</code> | Handle this matching pattern with the expression or block on its right. |
| 408 | <code>                KNIGHT &#124; BISHOP if wide(target) &amp;&amp; !wide(start) =&gt; 15,</code> | Handle this matching pattern with the expression or block on its right. |
| 409 | <code>                ROOK if (3..=4).contains(&amp;col(target)) &amp;&amp; !(3..=4).contains(&amp;col(start)) =&gt; 10,</code> | Handle this matching pattern with the expression or block on its right. |
| 410 | <code>                QUEEN if wide(target) &amp;&amp; !wide(start) =&gt; 5,</code> | Handle this matching pattern with the expression or block on its right. |
| 411 | <code>                &#95; =&gt; 0,</code> | Handle this matching pattern with the expression or block on its right. |
| 412 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 413 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 414 | <code>        DEVELOPMENT =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 415 | <code>            let home = rank&#95;for(start, white) == 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 416 | <code>            let middle&#95;file = &#124;square: usize&#124; (3..=4).contains(&amp;col(square));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 417 | <code>            if (kind == KNIGHT &#124;&#124; kind == BISHOP) &amp;&amp; home &amp;&amp; rank &gt; 1 {</code> | Test the condition and execute this branch only when it matches. |
| 418 | <code>                return 30;</code> | Leave the current function with the displayed result. |
| 419 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 420 | <code>            if kind == KING &amp;&amp; (col(start) - col(target)).abs() == 2 {</code> | Test the condition and execute this branch only when it matches. |
| 421 | <code>                return 40; // Castling</code> | Leave the current function with the displayed result. |
| 422 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 423 | <code>            if kind == PAWN &amp;&amp; rank&#95;for(start, white) == 2 &amp;&amp; middle&#95;file(start) {</code> | Test the condition and execute this branch only when it matches. |
| 424 | <code>                return 15; // A center pawn lets the bishops out</code> | Leave the current function with the displayed result. |
| 425 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 426 | <code>            if kind == ROOK &amp;&amp; home &amp;&amp; rank == 1 &amp;&amp; middle&#95;file(target) &amp;&amp; !middle&#95;file(start) {</code> | Test the condition and execute this branch only when it matches. |
| 427 | <code>                return 10;</code> | Leave the current function with the displayed result. |
| 428 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 429 | <code>            0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 430 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 431 | <code>        QUEENSIDE&#95;PUSH =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 432 | <code>            if col(target) &gt; 2 {</code> | Test the condition and execute this branch only when it matches. |
| 433 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 434 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 435 | <code>            if kind == PAWN {</code> | Test the condition and execute this branch only when it matches. |
| 436 | <code>                return 20 + 5 &#42; rank;</code> | Leave the current function with the displayed result. |
| 437 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 438 | <code>            if kind == ROOK &amp;&amp; col(start) &gt; 2 {</code> | Test the condition and execute this branch only when it matches. |
| 439 | <code>                return 10;</code> | Leave the current function with the displayed result. |
| 440 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 441 | <code>            0</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 442 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 443 | <code>        KING&#95;ACTIVITY =&gt; {</code> | Handle this matching pattern with the expression or block on its right. |
| 444 | <code>            if kind != KING {</code> | Test the condition and execute this branch only when it matches. |
| 445 | <code>                return 0;</code> | Leave the current function with the displayed result. |
| 446 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 447 | <code>            let mut score = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 448 | <code>            let gain = center&#95;distance(start) - center&#95;distance(target);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 449 | <code>            if gain &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 450 | <code>                score += 20 &#42; gain;</code> | Update the named state using the expression and assignment operator shown. |
| 451 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 452 | <code>            if nearest&#95;pawn(position, target) &lt; nearest&#95;pawn(position, start) {</code> | Test the condition and execute this branch only when it matches. |
| 453 | <code>                score += 10;</code> | Update the named state using the expression and assignment operator shown. |
| 454 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 455 | <code>            score</code> | Evaluate or continue this expression in plan&#95;score(); a final expression without a semicolon supplies its block&#x27;s value. |
| 456 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 457 | <code>        &#95; =&gt; 0,</code> | Handle this matching pattern with the expression or block on its right. |
| 458 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 459 | <code>}</code> | Close the preceding block, expression, call, or collection. |

### search.rs

Native move selection, iterative deepening, alpha-beta, quiescence, and ordering.

[Open source](src/search.rs)

| Line | Exact source | Explanation |
| ---: | --- | --- |
| 1 | <code>//! Choose a move by alpha-beta search, as Remus6 does, and then play like a club</code> | Source explanation: Choose a move by alpha-beta search, as Remus6 does, and then play like a club |
| 2 | <code>//! player. The search ranks five root moves at every depth: the best move and four</code> | Source explanation: player. The search ranks five root moves at every depth: the best move and four |
| 3 | <code>//! lesser candidates. think() draws the kind of each turn, holds a plan from</code> | Source explanation: lesser candidates. think() draws the kind of each turn, holds a plan from |
| 4 | <code>//! plans.rs for several turns, and plays the candidate the kind and the plan select.</code> | Source explanation: plans.rs for several turns, and plays the candidate the kind and the plan select. |
| 5 | <code></code> | Blank line separating related declarations or steps. |
| 6 | <code>use std::io::Write;</code> | Bring the named items into scope; no chess search runs here. |
| 7 | <code>use std::time::Instant;</code> | Bring the named items into scope; no chess search runs here. |
| 8 | <code></code> | Blank line separating related declarations or steps. |
| 9 | <code>use crate::attacks::{QUEEN&#95;LINES, in&#95;check};</code> | Bring the named items into scope; no chess search runs here. |
| 10 | <code>use crate::board::{BISHOP, KING, KNIGHT, ROOK};</code> | Bring the named items into scope; no chess search runs here. |
| 11 | <code>use crate::board::{</code> | Bring the named items into scope; no chess search runs here. |
| 12 | <code>    EMPTY, MATE&#95;SCORE, Move, NO&#95;MOVE, PAWN, Position, QUEEN, move&#95;promotion, move&#95;start,</code> | Continue the enclosing declaration or initialization expression. |
| 13 | <code>    move&#95;target, move&#95;text,</code> | Continue the enclosing declaration or initialization expression. |
| 14 | <code>};</code> | Close the preceding block, expression, call, or collection. |
| 15 | <code>use crate::evaluation::{PIECE&#95;VALUES, evaluate};</code> | Bring the named items into scope; no chess search runs here. |
| 16 | <code>use crate::exchange::exchange&#95;score;</code> | Bring the named items into scope; no chess search runs here. |
| 17 | <code>use crate::make&#95;move::{make&#95;move, make&#95;null&#95;move, play&#95;move};</code> | Bring the named items into scope; no chess search runs here. |
| 18 | <code>use crate::move&#95;generation::{MoveList, StackList, generate&#95;captures, generate&#95;moves};</code> | Bring the named items into scope; no chess search runs here. |
| 19 | <code>use crate::plans::{PLAN&#95;COUNT, PLAN&#95;NAMES, plan&#95;score, plan&#95;weight};</code> | Bring the named items into scope; no chess search runs here. |
| 20 | <code>use crate::search&#95;control::SearchControl;</code> | Bring the named items into scope; no chess search runs here. |
| 21 | <code>use crate::table&#95;metrics::TableMetrics;</code> | Bring the named items into scope; no chess search runs here. |
| 22 | <code>use crate::transposition&#95;table::{EXACT, LOWER, Table, UPPER};</code> | Bring the named items into scope; no chess search runs here. |
| 23 | <code></code> | Blank line separating related declarations or steps. |
| 24 | <code>const FUTILITY&#95;MARGIN: i32 = 200; // A quiet move seldom gains more than this</code> | Define FUTILITY&#95;MARGIN, including its explicit type and initial value. |
| 25 | <code>const DELTA&#95;MARGIN: i32 = 200; // A capture seldom gains more than its victim plus this</code> | Define DELTA&#95;MARGIN, including its explicit type and initial value. |
| 26 | <code>const ASPIRATION&#95;WINDOW: i32 = 50; // The first window around the last score</code> | Define ASPIRATION&#95;WINDOW, including its explicit type and initial value. |
| 27 | <code>const CAPTURE: i32 = 10&#95;000; // Every capture and queen promotion scores above this</code> | Define CAPTURE, including its explicit type and initial value. |
| 28 | <code>const HISTORY&#95;LIMIT: i32 = 3999; // Quiet history stays below both killer moves</code> | Define HISTORY&#95;LIMIT, including its explicit type and initial value. |
| 29 | <code>const MAX&#95;PLY: usize = 128; // Killer moves are kept for this many plies</code> | Define MAX&#95;PLY, including its explicit type and initial value. |
| 30 | <code>const MAX&#95;DEPTH: i32 = 64; // Iterative deepening stops here</code> | Define MAX&#95;DEPTH, including its explicit type and initial value. |
| 31 | <code>const EARLY&#95;PICKS: usize = 3; // Moves chosen one at a time before the rest are sorted</code> | Define EARLY&#95;PICKS, including its explicit type and initial value. |
| 32 | <code></code> | Blank line separating related declarations or steps. |
| 33 | <code>/// The number of root moves ranked at each depth: the best move and four lesser</code> | Source explanation: The number of root moves ranked at each depth: the best move and four lesser |
| 34 | <code>/// candidates.</code> | Source explanation: candidates. |
| 35 | <code>pub const CANDIDATES: usize = 5;</code> | Define CANDIDATES, including its explicit type and initial value. |
| 36 | <code></code> | Blank line separating related declarations or steps. |
| 37 | <code>/// A lesser candidate scores within this many centipawns of the best move, unless</code> | Source explanation: A lesser candidate scores within this many centipawns of the best move, unless |
| 38 | <code>/// the LesserMargin option sets another margin. The engine gives up as much as a</code> | Source explanation: the LesserMargin option sets another margin. The engine gives up as much as a |
| 39 | <code>/// knight or bishop (300), and never a rook (500).</code> | Source explanation: knight or bishop (300), and never a rook (500). |
| 40 | <code>const CLOSE&#95;MARGIN: i32 = 400;</code> | Define CLOSE&#95;MARGIN, including its explicit type and initial value. |
| 41 | <code></code> | Blank line separating related declarations or steps. |
| 42 | <code>/// A lesser turn looks at the move of this rank and the candidates after it, unless</code> | Source explanation: A lesser turn looks at the move of this rank and the candidates after it, unless |
| 43 | <code>/// the LesserRank option names the second best move.</code> | Source explanation: the LesserRank option names the second best move. |
| 44 | <code>const LESSER&#95;RANK: usize = 3;</code> | Define LESSER&#95;RANK, including its explicit type and initial value. |
| 45 | <code></code> | Blank line separating related declarations or steps. |
| 46 | <code>/// On a sound turn the engine leaves the best move only for a move that fits its plan</code> | Source explanation: On a sound turn the engine leaves the best move only for a move that fits its plan |
| 47 | <code>/// better and scores within this many centipawns of the best.</code> | Source explanation: better and scores within this many centipawns of the best. |
| 48 | <code>const SOUND&#95;MARGIN: i32 = 30;</code> | Define SOUND&#95;MARGIN, including its explicit type and initial value. |
| 49 | <code></code> | Blank line separating related declarations or steps. |
| 50 | <code>/// Three candidates within this many centipawns of the best make a position hard.</code> | Source explanation: Three candidates within this many centipawns of the best make a position hard. |
| 51 | <code>const NEAR&#95;MARGIN: i32 = 50;</code> | Define NEAR&#95;MARGIN, including its explicit type and initial value. |
| 52 | <code></code> | Blank line separating related declarations or steps. |
| 53 | <code>/// The engine draws the kind of its turn at this depth, which takes a few</code> | Source explanation: The engine draws the kind of its turn at this depth, which takes a few |
| 54 | <code>/// milliseconds.</code> | Source explanation: milliseconds. |
| 55 | <code>const DECIDE&#95;DEPTH: i32 = 6;</code> | Define DECIDE&#95;DEPTH, including its explicit type and initial value. |
| 56 | <code></code> | Blank line separating related declarations or steps. |
| 57 | <code>/// The last candidates are kept for moves that serve the plan in hand: the</code> | Source explanation: The last candidates are kept for moves that serve the plan in hand: the |
| 58 | <code>/// search of those ranks looks only at moves with a plan score above 0.</code> | Source explanation: search of those ranks looks only at moves with a plan score above 0. |
| 59 | <code>const PLAN&#95;SLOTS: usize = 2;</code> | Define PLAN&#95;SLOTS, including its explicit type and initial value. |
| 60 | <code></code> | Blank line separating related declarations or steps. |
| 61 | <code>/// The kind of a turn.</code> | Source explanation: The kind of a turn. |
| 62 | <code>#&#91;derive(Clone, Copy, PartialEq)&#93;</code> | Compiler attribute controlling the following declaration. |
| 63 | <code>enum Kind {</code> | Declare the enum Kind used by this module. |
| 64 | <code>    /// The search has yet to reach DECIDE&#95;DEPTH.</code> | Source explanation: The search has yet to reach DECIDE&#95;DEPTH. |
| 65 | <code>    Undecided,</code> | Continue the enclosing declaration or initialization expression. |
| 66 | <code>    /// No lesser candidate exists: the best move is played after a second or two.</code> | Source explanation: No lesser candidate exists: the best move is played after a second or two. |
| 67 | <code>    Obvious,</code> | Continue the enclosing declaration or initialization expression. |
| 68 | <code>    /// The best move, or a move within SOUND&#95;MARGIN that fits the plan better.</code> | Source explanation: The best move, or a move within SOUND&#95;MARGIN that fits the plan better. |
| 69 | <code>    Sound,</code> | Continue the enclosing declaration or initialization expression. |
| 70 | <code>    /// The move of the lesser rank or a lower candidate, whichever fits the plan</code> | Source explanation: The move of the lesser rank or a lower candidate, whichever fits the plan |
| 71 | <code>    /// best, after a long think.</code> | Source explanation: best, after a long think. |
| 72 | <code>    Lesser,</code> | Continue the enclosing declaration or initialization expression. |
| 73 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 74 | <code></code> | Blank line separating related declarations or steps. |
| 75 | <code>fn kind&#95;name(kind: Kind) -&gt; &amp;&#x27;static str {</code> | Declare kind&#95;name(); its parameters and return type define the interface. |
| 76 | <code>    match kind {</code> | Select an arm by matching the expression against the listed patterns. |
| 77 | <code>        Kind::Undecided =&gt; &quot;Undecided&quot;,</code> | Handle this matching pattern with the expression or block on its right. |
| 78 | <code>        Kind::Obvious =&gt; &quot;Obvious&quot;,</code> | Handle this matching pattern with the expression or block on its right. |
| 79 | <code>        Kind::Sound =&gt; &quot;Sound&quot;,</code> | Handle this matching pattern with the expression or block on its right. |
| 80 | <code>        Kind::Lesser =&gt; &quot;Lesser&quot;,</code> | Handle this matching pattern with the expression or block on its right. |
| 81 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 82 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 83 | <code></code> | Blank line separating related declarations or steps. |
| 84 | <code>/// The one-move check rejects a move that scores this far below the best one-move</code> | Source explanation: The one-move check rejects a move that scores this far below the best one-move |
| 85 | <code>/// score. The check counts material alone, where every score is a whole number of</code> | Source explanation: score. The check counts material alone, where every score is a whole number of |
| 86 | <code>/// pawns (100), so a pawn left to be taken fails and no positional point does.</code> | Source explanation: pawns (100), so a pawn left to be taken fails and no positional point does. |
| 87 | <code>const ONE&#95;MOVE&#95;MARGIN: i32 = 75;</code> | Define ONE&#95;MOVE&#95;MARGIN, including its explicit type and initial value. |
| 88 | <code></code> | Blank line separating related declarations or steps. |
| 89 | <code>/// The sort entries of one position&#x27;s moves.</code> | Source explanation: The sort entries of one position&#x27;s moves. |
| 90 | <code>type EntryList = StackList&lt;u64, 256&gt;;</code> | Declare the type EntryList used by this module. |
| 91 | <code></code> | Blank line separating related declarations or steps. |
| 92 | <code>/// The search stops by returning this error up through every call.</code> | Source explanation: The search stops by returning this error up through every call. |
| 93 | <code>struct SearchTimeout;</code> | Declare the struct SearchTimeout used by this module. |
| 94 | <code></code> | Blank line separating related declarations or steps. |
| 95 | <code>/// Everything the search keeps from one position to the next.</code> | Source explanation: Everything the search keeps from one position to the next. |
| 96 | <code>pub struct Search {</code> | Declare the struct Search used by this module. |
| 97 | <code>    nodes: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 98 | <code>    pub control: SearchControl,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 99 | <code>    best&#95;move: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 100 | <code>    history: Vec&lt;u64&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 101 | <code>    killers: &#91;&#91;Move; 2&#93;; MAX&#95;PLY&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 102 | <code>    quiet&#95;history: &#91;&#91;&#91;i32; 64&#93;; 64&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 103 | <code>    table: Table,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 104 | <code>    metrics: TableMetrics,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 105 | <code>    /// The rank of the root move think() returns: 1 is the best move.</code> | Source explanation: The rank of the root move think() returns: 1 is the best move. |
| 106 | <code>    pub choice: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 107 | <code>    /// The square where the opponent captured on its last move, if it captured.</code> | Source explanation: The square where the opponent captured on its last move, if it captured. |
| 108 | <code>    pub retake&#95;square: Option&lt;usize&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 109 | <code>    /// Root moves that rank above the one being searched; the root skips them.</code> | Source explanation: Root moves that rank above the one being searched; the root skips them. |
| 110 | <code>    excluded: Vec&lt;Move&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 111 | <code>    /// The root move to try first: the move of this rank one depth earlier.</code> | Source explanation: The root move to try first: the move of this rank one depth earlier. |
| 112 | <code>    root&#95;first: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 113 | <code>    /// True during the one-move check: quiescence then scores a position by its</code> | Source explanation: True during the one-move check: quiescence then scores a position by its |
| 114 | <code>    /// material alone.</code> | Source explanation: material alone. |
| 115 | <code>    material&#95;only: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 116 | <code>    /// The state of the random numbers that draw plans, turn kinds, and times.</code> | Source explanation: The state of the random numbers that draw plans, turn kinds, and times. |
| 117 | <code>    rng: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 118 | <code>    /// The share of turns, in percent, that play a lesser move.</code> | Source explanation: The share of turns, in percent, that play a lesser move. |
| 119 | <code>    pub lesser&#95;percent: u64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 120 | <code>    /// The rank a lesser turn starts from: 3 for the third best move, 2 for the</code> | Source explanation: The rank a lesser turn starts from: 3 for the third best move, 2 for the |
| 121 | <code>    /// second best.</code> | Source explanation: second best. |
| 122 | <code>    pub lesser&#95;rank: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 123 | <code>    /// A lesser candidate scores within this many centipawns of the best move.</code> | Source explanation: A lesser candidate scores within this many centipawns of the best move. |
| 124 | <code>    pub lesser&#95;margin: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 125 | <code>    /// True when a lesser candidate must pass the one-move check.</code> | Source explanation: True when a lesser candidate must pass the one-move check. |
| 126 | <code>    pub one&#95;move&#95;check: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 127 | <code>    /// True when the engine holds plans, draws the kind of each turn, and varies its</code> | Source explanation: True when the engine holds plans, draws the kind of each turn, and varies its |
| 128 | <code>    /// thinking time. False plays the move of the lesser rank on every turn, with</code> | Source explanation: thinking time. False plays the move of the lesser rank on every turn, with |
| 129 | <code>    /// the thinking time of Remus6.</code> | Source explanation: the thinking time of Remus6. |
| 130 | <code>    pub use&#95;plans: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 131 | <code>    /// A plan the designer&#x27;s check holds in place, or None when the engine chooses.</code> | Source explanation: A plan the designer&#x27;s check holds in place, or None when the engine chooses. |
| 132 | <code>    pub forced&#95;plan: Option&lt;usize&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 133 | <code>    /// The plan in hand, and the number of turns it has left.</code> | Source explanation: The plan in hand, and the number of turns it has left. |
| 134 | <code>    plan: Option&lt;usize&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 135 | <code>    plan&#95;turns: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 136 | <code>    /// True when the ChoiceDiagnostics option asks for the reports of each turn: the</code> | Source explanation: True when the ChoiceDiagnostics option asks for the reports of each turn: the |
| 137 | <code>    /// moves that fail the one-move check, the plan, the kind, and the candidates.</code> | Source explanation: moves that fail the one-move check, the plan, the kind, and the candidates. |
| 138 | <code>    pub report&#95;choice: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 139 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 140 | <code></code> | Blank line separating related declarations or steps. |
| 141 | <code>/// Return a list entry that sorts by priority and then by move, as Remus5 sorts the</code> | Source explanation: Return a list entry that sorts by priority and then by move, as Remus5 sorts the |
| 142 | <code>/// pairs (priority, move).</code> | Source explanation: pairs (priority, move). |
| 143 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 144 | <code>fn sort&#95;entry(priority: i32, mv: Move) -&gt; u64 {</code> | Declare sort&#95;entry(); its parameters and return type define the interface. |
| 145 | <code>    (u64::from(priority as u32) &lt;&lt; 16) &#124; u64::from(mv)</code> | Evaluate or continue this expression in sort&#95;entry(); a final expression without a semicolon supplies its block&#x27;s value. |
| 146 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 147 | <code></code> | Blank line separating related declarations or steps. |
| 148 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 149 | <code>fn entry&#95;move(entry: u64) -&gt; Move {</code> | Declare entry&#95;move(); its parameters and return type define the interface. |
| 150 | <code>    entry as Move</code> | Evaluate or continue this expression in entry&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 151 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 152 | <code></code> | Blank line separating related declarations or steps. |
| 153 | <code>/// Return the captured kind, including a pawn taken en passant, or EMPTY.</code> | Source explanation: Return the captured kind, including a pawn taken en passant, or EMPTY. |
| 154 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 155 | <code>pub fn captured&#95;kind(position: &amp;Position, mv: Move) -&gt; u8 {</code> | Declare captured&#95;kind(); its parameters and return type define the interface. |
| 156 | <code>    if position.board&#91;move&#95;start(mv)&#93; &amp; 7 == PAWN &amp;&amp; move&#95;target(mv) as i8 == position.en&#95;passant {</code> | Test the condition and execute this branch only when it matches. |
| 157 | <code>        return PAWN;</code> | Leave the current function with the displayed result. |
| 158 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 159 | <code>    position.board&#91;move&#95;target(mv)&#93; &amp; 7</code> | Evaluate or continue this expression in captured&#95;kind(); a final expression without a semicolon supplies its block&#x27;s value. |
| 160 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 161 | <code></code> | Blank line separating related declarations or steps. |
| 162 | <code>/// The priority of a move before the table, killers, and history have their say.</code> | Source explanation: The priority of a move before the table, killers, and history have their say. |
| 163 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 164 | <code>fn capture&#95;priority(position: &amp;Position, mv: Move) -&gt; i32 {</code> | Declare capture&#95;priority(); its parameters and return type define the interface. |
| 165 | <code>    let mut priority = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 166 | <code>    let victim = captured&#95;kind(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 167 | <code>    if victim != EMPTY {</code> | Test the condition and execute this branch only when it matches. |
| 168 | <code>        let attacker = PIECE&#95;VALUES&#91;(position.board&#91;move&#95;start(mv)&#93; &amp; 7) as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 169 | <code>        priority = CAPTURE + 10 &#42; PIECE&#95;VALUES&#91;victim as usize&#93; - attacker;</code> | Update the named state using the expression and assignment operator shown. |
| 170 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 171 | <code>    if move&#95;promotion(mv) == QUEEN {</code> | Test the condition and execute this branch only when it matches. |
| 172 | <code>        priority += CAPTURE + 9000;</code> | Update the named state using the expression and assignment operator shown. |
| 173 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 174 | <code>    priority</code> | Evaluate or continue this expression in capture&#95;priority(); a final expression without a semicolon supplies its block&#x27;s value. |
| 175 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 176 | <code></code> | Blank line separating related declarations or steps. |
| 177 | <code>/// Fill the entries with the moves of the position and their priorities. The entries</code> | Source explanation: Fill the entries with the moves of the position and their priorities. The entries |
| 178 | <code>/// stand in the order of generation: place&#95;next() or a sort puts the likely best first.</code> | Source explanation: stand in the order of generation: place&#95;next() or a sort puts the likely best first. |
| 179 | <code>#&#91;inline&#93;</code> | Compiler attribute controlling the following declaration. |
| 180 | <code>fn ordered&#95;moves(</code> | Declare ordered&#95;moves(); its parameters and return type define the interface. |
| 181 | <code>    position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 182 | <code>    first: Move,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 183 | <code>    killers: &#91;Move; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 184 | <code>    quiet&#95;history: &amp;&#91;&#91;i32; 64&#93;; 64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 185 | <code>    entries: &amp;mut EntryList,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 186 | <code>) {</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 187 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 188 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 189 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 190 | <code>        let mut priority = capture&#95;priority(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 191 | <code>        if captured&#95;kind(position, mv) == EMPTY &amp;&amp; move&#95;promotion(mv) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 192 | <code>            priority = quiet&#95;history&#91;move&#95;start(mv)&#93;&#91;move&#95;target(mv)&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 193 | <code>            if mv == killers&#91;0&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 194 | <code>                priority = 5000;</code> | Update the named state using the expression and assignment operator shown. |
| 195 | <code>            } else if mv == killers&#91;1&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 196 | <code>                priority = 4000;</code> | Update the named state using the expression and assignment operator shown. |
| 197 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 198 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 199 | <code>        if mv == first {</code> | Test the condition and execute this branch only when it matches. |
| 200 | <code>            priority = 1&#95;000&#95;000;</code> | Update the named state using the expression and assignment operator shown. |
| 201 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 202 | <code>        entries.add(sort&#95;entry(priority, mv));</code> | Evaluate or continue this expression in ordered&#95;moves(); a final expression without a semicolon supplies its block&#x27;s value. |
| 203 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 204 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 205 | <code></code> | Blank line separating related declarations or steps. |
| 206 | <code>/// Put the entry that belongs at this index in its place, so the moves come out in</code> | Source explanation: Put the entry that belongs at this index in its place, so the moves come out in |
| 207 | <code>/// the order a full sort gives. Each of the first few indexes takes the largest entry</code> | Source explanation: the order a full sort gives. Each of the first few indexes takes the largest entry |
| 208 | <code>/// left, which costs one pass over the list. The index after those sorts the rest.</code> | Source explanation: left, which costs one pass over the list. The index after those sorts the rest. |
| 209 | <code>/// Most cutoffs come from the first few moves, and then the sort never runs.</code> | Source explanation: Most cutoffs come from the first few moves, and then the sort never runs. |
| 210 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 211 | <code>fn place&#95;next(entries: &amp;mut &#91;u64&#93;, index: usize) {</code> | Declare place&#95;next(); its parameters and return type define the interface. |
| 212 | <code>    if index &lt; EARLY&#95;PICKS {</code> | Test the condition and execute this branch only when it matches. |
| 213 | <code>        let mut best = index;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 214 | <code>        for other in index + 1..entries.len() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 215 | <code>            if entries&#91;other&#93; &gt; entries&#91;best&#93; {</code> | Test the condition and execute this branch only when it matches. |
| 216 | <code>                best = other;</code> | Update the named state using the expression and assignment operator shown. |
| 217 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 218 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 219 | <code>        entries.swap(index, best);</code> | Evaluate or continue this expression in place&#95;next(); a final expression without a semicolon supplies its block&#x27;s value. |
| 220 | <code>    } else if index == EARLY&#95;PICKS {</code> | Test the condition and execute this branch only when it matches. |
| 221 | <code>        entries&#91;index..&#93;.sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in place&#95;next(); a final expression without a semicolon supplies its block&#x27;s value. |
| 222 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 223 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 224 | <code></code> | Blank line separating related declarations or steps. |
| 225 | <code>/// Return true if the side to move has a legal move. The caller says whether that</code> | Source explanation: Return true if the side to move has a legal move. The caller says whether that |
| 226 | <code>/// side is in check.</code> | Source explanation: side is in check. |
| 227 | <code>fn has&#95;legal&#95;move(position: &amp;Position, check: bool) -&gt; bool {</code> | Declare has&#95;legal&#95;move(); its parameters and return type define the interface. |
| 228 | <code>    if !check {</code> | Test the condition and execute this branch only when it matches. |
| 229 | <code>        // Out of check, a move can leave its own king attacked only by moving the</code> | Source explanation: Out of check, a move can leave its own king attacked only by moving the |
| 230 | <code>        // king, by capturing en passant, or by leaving a line through the king. A</code> | Source explanation: king, by capturing en passant, or by leaving a line through the king. A |
| 231 | <code>        // pawn off those lines with an empty square ahead has a legal step, and three</code> | Source explanation: pawn off those lines with an empty square ahead has a legal step, and three |
| 232 | <code>        // bitboard operations find one without generating a move.</code> | Source explanation: bitboard operations find one without generating a move. |
| 233 | <code>        let own = position.by&#95;side&#91;usize::from(!position.white)&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 234 | <code>        let king = (own &amp; position.by&#95;kind&#91;KING as usize&#93;).trailing&#95;zeros() as usize;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 235 | <code>        let free = own &amp; position.by&#95;kind&#91;PAWN as usize&#93; &amp; !QUEEN&#95;LINES&#91;king &amp; 63&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 236 | <code>        let ahead = if position.white { free &gt;&gt; 8 } else { free &lt;&lt; 8 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 237 | <code>        if ahead &amp; !position.occupied() != 0 {</code> | Test the condition and execute this branch only when it matches. |
| 238 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 239 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 240 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 241 | <code>    // Stop at the first move that leaves the moving side&#x27;s king safe</code> | Source explanation: Stop at the first move that leaves the moving side&#x27;s king safe |
| 242 | <code>    let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 243 | <code>    generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in has&#95;legal&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 244 | <code>    for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 245 | <code>        if !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 246 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 247 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 248 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 249 | <code>    false</code> | Evaluate or continue this expression in has&#95;legal&#95;move(); a final expression without a semicolon supplies its block&#x27;s value. |
| 250 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 251 | <code></code> | Blank line separating related declarations or steps. |
| 252 | <code>/// Return the material of the side to move less the material of the other side.</code> | Source explanation: Return the material of the side to move less the material of the other side. |
| 253 | <code>pub fn material(position: &amp;Position) -&gt; i32 {</code> | Declare material(); its parameters and return type define the interface. |
| 254 | <code>    let own = position.by&#95;side&#91;usize::from(!position.white)&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 255 | <code>    let other = position.by&#95;side&#91;usize::from(position.white)&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 256 | <code>    let mut total = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 257 | <code>    for kind in PAWN..=QUEEN {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 258 | <code>        let pieces = position.by&#95;kind&#91;kind as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 259 | <code>        let count = (pieces &amp; own).count&#95;ones() as i32 - (pieces &amp; other).count&#95;ones() as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 260 | <code>        total += PIECE&#95;VALUES&#91;kind as usize&#93; &#42; count;</code> | Update the named state using the expression and assignment operator shown. |
| 261 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 262 | <code>    total</code> | Evaluate or continue this expression in material(); a final expression without a semicolon supplies its block&#x27;s value. |
| 263 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 264 | <code></code> | Blank line separating related declarations or steps. |
| 265 | <code>/// Return true if the side has a piece other than its king and pawns.</code> | Source explanation: Return true if the side has a piece other than its king and pawns. |
| 266 | <code>#&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 267 | <code>fn has&#95;pieces(position: &amp;Position) -&gt; bool {</code> | Declare has&#95;pieces(); its parameters and return type define the interface. |
| 268 | <code>    let kinds = &amp;position.by&#95;kind;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 269 | <code>    let pieces = kinds&#91;KNIGHT as usize&#93;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 270 | <code>        &#124; kinds&#91;BISHOP as usize&#93;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 271 | <code>        &#124; kinds&#91;ROOK as usize&#93;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 272 | <code>        &#124; kinds&#91;QUEEN as usize&#93;;</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 273 | <code>    pieces &amp; position.by&#95;side&#91;usize::from(!position.white)&#93; != 0</code> | Evaluate or continue this expression in has&#95;pieces(); a final expression without a semicolon supplies its block&#x27;s value. |
| 274 | <code>}</code> | Close the preceding block, expression, call, or collection. |
| 275 | <code></code> | Blank line separating related declarations or steps. |
| 276 | <code>impl Search {</code> | Begin the implementation of methods or a trait for the named type. |
| 277 | <code>    pub fn new() -&gt; Search {</code> | Declare new(); its parameters and return type define the interface. |
| 278 | <code>        // The clock and the process number start the random numbers, so two engines</code> | Source explanation: The clock and the process number start the random numbers, so two engines |
| 279 | <code>        // started together play different games</code> | Source explanation: started together play different games |
| 280 | <code>        let mut clock = 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 281 | <code>        if let Ok(time) = std::time::SystemTime::now().duration&#95;since(std::time::UNIX&#95;EPOCH) {</code> | Test the condition and execute this branch only when it matches. |
| 282 | <code>            clock = time.as&#95;nanos() as u64;</code> | Update the named state using the expression and assignment operator shown. |
| 283 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 284 | <code>        Search {</code> | Evaluate or continue this expression in new(); a final expression without a semicolon supplies its block&#x27;s value. |
| 285 | <code>            nodes: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 286 | <code>            control: SearchControl::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 287 | <code>            best&#95;move: NO&#95;MOVE,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 288 | <code>            history: Vec::with&#95;capacity(1024),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 289 | <code>            killers: &#91;&#91;NO&#95;MOVE; 2&#93;; MAX&#95;PLY&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 290 | <code>            quiet&#95;history: &#91;&#91;&#91;0; 64&#93;; 64&#93;; 2&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 291 | <code>            table: Table::new(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 292 | <code>            metrics: TableMetrics::default(),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 293 | <code>            choice: CANDIDATES,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 294 | <code>            retake&#95;square: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 295 | <code>            excluded: Vec::with&#95;capacity(CANDIDATES),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 296 | <code>            root&#95;first: NO&#95;MOVE,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 297 | <code>            material&#95;only: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 298 | <code>            rng: (clock ^ (u64::from(std::process::id()) &lt;&lt; 32)) &#124; 1,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 299 | <code>            lesser&#95;percent: 33,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 300 | <code>            lesser&#95;rank: LESSER&#95;RANK,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 301 | <code>            lesser&#95;margin: CLOSE&#95;MARGIN,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 302 | <code>            one&#95;move&#95;check: true,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 303 | <code>            use&#95;plans: true,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 304 | <code>            forced&#95;plan: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 305 | <code>            plan: None,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 306 | <code>            plan&#95;turns: 0,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 307 | <code>            report&#95;choice: false,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 308 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 309 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 310 | <code></code> | Blank line separating related declarations or steps. |
| 311 | <code>    /// Start the random numbers from a seed, so a check can repeat its draws.</code> | Source explanation: Start the random numbers from a seed, so a check can repeat its draws. |
| 312 | <code>    pub fn seed(&amp;mut self, seed: u64) {</code> | Declare seed(); its parameters and return type define the interface. |
| 313 | <code>        self.rng = seed.max(1);</code> | Update the named state using the expression and assignment operator shown. |
| 314 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 315 | <code></code> | Blank line separating related declarations or steps. |
| 316 | <code>    /// Return the next random number, by the xorshift64&#42; method.</code> | Source explanation: Return the next random number, by the xorshift64&#42; method. |
| 317 | <code>    fn random(&amp;mut self) -&gt; u64 {</code> | Declare random(); its parameters and return type define the interface. |
| 318 | <code>        self.rng ^= self.rng &gt;&gt; 12;</code> | Update the named state using the expression and assignment operator shown. |
| 319 | <code>        self.rng ^= self.rng &lt;&lt; 25;</code> | Update the named state using the expression and assignment operator shown. |
| 320 | <code>        self.rng ^= self.rng &gt;&gt; 27;</code> | Update the named state using the expression and assignment operator shown. |
| 321 | <code>        self.rng.wrapping&#95;mul(0x2545&#95;F491&#95;4F6C&#95;DD1D) &gt;&gt; 16</code> | Evaluate or continue this expression in random(); a final expression without a semicolon supplies its block&#x27;s value. |
| 322 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 323 | <code></code> | Blank line separating related declarations or steps. |
| 324 | <code>    /// Return a random number from low up to high.</code> | Source explanation: Return a random number from low up to high. |
| 325 | <code>    fn uniform(&amp;mut self, low: f64, high: f64) -&gt; f64 {</code> | Declare uniform(); its parameters and return type define the interface. |
| 326 | <code>        low + (high - low) &#42; (self.random() % 10&#95;000) as f64 / 10&#95;000.0</code> | Evaluate or continue this expression in uniform(); a final expression without a semicolon supplies its block&#x27;s value. |
| 327 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 328 | <code></code> | Blank line separating related declarations or steps. |
| 329 | <code>    /// Drop the plan in hand: a new game starts with a new plan.</code> | Source explanation: Drop the plan in hand: a new game starts with a new plan. |
| 330 | <code>    pub fn forget&#95;plan(&amp;mut self) {</code> | Declare forget&#95;plan(); its parameters and return type define the interface. |
| 331 | <code>        self.plan = None;</code> | Update the named state using the expression and assignment operator shown. |
| 332 | <code>        self.plan&#95;turns = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 333 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 334 | <code></code> | Blank line separating related declarations or steps. |
| 335 | <code>    fn plan&#95;name(&amp;self) -&gt; &amp;&#x27;static str {</code> | Declare plan&#95;name(); its parameters and return type define the interface. |
| 336 | <code>        match self.plan {</code> | Select an arm by matching the expression against the listed patterns. |
| 337 | <code>            Some(plan) =&gt; PLAN&#95;NAMES&#91;plan&#93;,</code> | Handle this matching pattern with the expression or block on its right. |
| 338 | <code>            None =&gt; &quot;None&quot;,</code> | Handle this matching pattern with the expression or block on its right. |
| 339 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 340 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 341 | <code></code> | Blank line separating related declarations or steps. |
| 342 | <code>    /// Keep the plan in hand for this turn, or draw another. A plan lasts 6 to 12</code> | Source explanation: Keep the plan in hand for this turn, or draw another. A plan lasts 6 to 12 |
| 343 | <code>    /// turns and ends sooner when it stops suiting the position. The draw favors the</code> | Source explanation: turns and ends sooner when it stops suiting the position. The draw favors the |
| 344 | <code>    /// plans with the larger weights.</code> | Source explanation: plans with the larger weights. |
| 345 | <code>    fn update&#95;plan(&amp;mut self, position: &amp;Position) {</code> | Declare update&#95;plan(); its parameters and return type define the interface. |
| 346 | <code>        if let Some(plan) = self.forced&#95;plan {</code> | Test the condition and execute this branch only when it matches. |
| 347 | <code>            self.plan = Some(plan);</code> | Update the named state using the expression and assignment operator shown. |
| 348 | <code>            return;</code> | Leave the current function with the displayed result. |
| 349 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 350 | <code>        let mut expired = true;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 351 | <code>        if let Some(plan) = self.plan {</code> | Test the condition and execute this branch only when it matches. |
| 352 | <code>            expired = self.plan&#95;turns &lt;= 0 &#124;&#124; plan&#95;weight(plan, position) == 0;</code> | Update the named state using the expression and assignment operator shown. |
| 353 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 354 | <code>        if expired {</code> | Test the condition and execute this branch only when it matches. |
| 355 | <code>            let mut total = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 356 | <code>            for plan in 0..PLAN&#95;COUNT {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 357 | <code>                total += plan&#95;weight(plan, position);</code> | Update the named state using the expression and assignment operator shown. |
| 358 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 359 | <code>            self.plan = None;</code> | Update the named state using the expression and assignment operator shown. |
| 360 | <code>            if total &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 361 | <code>                let mut draw = (self.random() % total as u64) as i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 362 | <code>                for plan in 0..PLAN&#95;COUNT {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 363 | <code>                    draw -= plan&#95;weight(plan, position);</code> | Update the named state using the expression and assignment operator shown. |
| 364 | <code>                    if draw &lt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 365 | <code>                        self.plan = Some(plan);</code> | Update the named state using the expression and assignment operator shown. |
| 366 | <code>                        break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 367 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 368 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 369 | <code>                self.plan&#95;turns = 6 + (self.random() % 7) as i32;</code> | Update the named state using the expression and assignment operator shown. |
| 370 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 371 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 372 | <code>        self.plan&#95;turns -= 1;</code> | Update the named state using the expression and assignment operator shown. |
| 373 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 374 | <code></code> | Blank line separating related declarations or steps. |
| 375 | <code>    /// Draw the kind of this turn. With no lesser candidate the move is obvious. A</code> | Source explanation: Draw the kind of this turn. With no lesser candidate the move is obvious. A |
| 376 | <code>    /// hard position plays a lesser move more often than an easy one, as a player</code> | Source explanation: hard position plays a lesser move more often than an easy one, as a player |
| 377 | <code>    /// goes wrong more often where the right move is hard to see.</code> | Source explanation: goes wrong more often where the right move is hard to see. |
| 378 | <code>    fn draw&#95;kind(&amp;mut self, count: usize, hard: bool) -&gt; Kind {</code> | Declare draw&#95;kind(); its parameters and return type define the interface. |
| 379 | <code>        if count == 1 {</code> | Test the condition and execute this branch only when it matches. |
| 380 | <code>            return Kind::Obvious;</code> | Leave the current function with the displayed result. |
| 381 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 382 | <code>        // Most positions with a choice count as hard, so the hard share stays near</code> | Source explanation: Most positions with a choice count as hard, so the hard share stays near |
| 383 | <code>        // lesser&#95;percent</code> | Source explanation: lesser&#95;percent |
| 384 | <code>        let mut percent = if hard {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 385 | <code>            self.lesser&#95;percent &#42; 11 / 10</code> | Evaluate or continue this expression in draw&#95;kind(); a final expression without a semicolon supplies its block&#x27;s value. |
| 386 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 387 | <code>            self.lesser&#95;percent / 2</code> | Evaluate or continue this expression in draw&#95;kind(); a final expression without a semicolon supplies its block&#x27;s value. |
| 388 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 389 | <code>        if self.lesser&#95;percent &gt;= 100 {</code> | Test the condition and execute this branch only when it matches. |
| 390 | <code>            percent = 100;</code> | Update the named state using the expression and assignment operator shown. |
| 391 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 392 | <code>        if self.random() % 100 &lt; percent {</code> | Test the condition and execute this branch only when it matches. |
| 393 | <code>            Kind::Lesser</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 394 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 395 | <code>            Kind::Sound</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 396 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 397 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 398 | <code></code> | Blank line separating related declarations or steps. |
| 399 | <code>    /// Return the index of the candidate to play. The candidates stand best first,</code> | Source explanation: Return the index of the candidate to play. The candidates stand best first, |
| 400 | <code>    /// and each lesser one passes the one-move check and scores within lesser&#95;margin</code> | Source explanation: and each lesser one passes the one-move check and scores within lesser&#95;margin |
| 401 | <code>    /// of the best. A sound turn looks at the best move and the candidates within</code> | Source explanation: of the best. A sound turn looks at the best move and the candidates within |
| 402 | <code>    /// SOUND&#95;MARGIN of it. A lesser turn looks at the move of rank lesser&#95;rank and</code> | Source explanation: SOUND&#95;MARGIN of it. A lesser turn looks at the move of rank lesser&#95;rank and |
| 403 | <code>    /// the candidates after it, or at the last candidate when the list is shorter.</code> | Source explanation: the candidates after it, or at the last candidate when the list is shorter. |
| 404 | <code>    /// The candidate that fits the plan best is played, and of two that fit equally,</code> | Source explanation: The candidate that fits the plan best is played, and of two that fit equally, |
| 405 | <code>    /// the one with the higher score.</code> | Source explanation: the one with the higher score. |
| 406 | <code>    fn choose(</code> | Declare choose(); its parameters and return type define the interface. |
| 407 | <code>        &amp;self,</code> | Evaluate or continue this expression in choose(); a final expression without a semicolon supplies its block&#x27;s value. |
| 408 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 409 | <code>        picks: &amp;&#91;Move&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 410 | <code>        scores: &amp;&#91;i32&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 411 | <code>        count: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 412 | <code>        kind: Kind,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 413 | <code>    ) -&gt; usize {</code> | Evaluate or continue this expression in choose(); a final expression without a semicolon supplies its block&#x27;s value. |
| 414 | <code>        let (first, margin) = match kind {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 415 | <code>            Kind::Obvious =&gt; return 0,</code> | Handle this matching pattern with the expression or block on its right. |
| 416 | <code>            // Index 2 is the third best move. A lesser turn has two candidates or more.</code> | Source explanation: Index 2 is the third best move. A lesser turn has two candidates or more. |
| 417 | <code>            Kind::Lesser =&gt; ((self.lesser&#95;rank - 1).min(count - 1), self.lesser&#95;margin),</code> | Handle this matching pattern with the expression or block on its right. |
| 418 | <code>            &#95; =&gt; (0, SOUND&#95;MARGIN),</code> | Handle this matching pattern with the expression or block on its right. |
| 419 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 420 | <code>        if count &lt;= first {</code> | Test the condition and execute this branch only when it matches. |
| 421 | <code>            return 0;</code> | Leave the current function with the displayed result. |
| 422 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 423 | <code>        let mut chosen = first;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 424 | <code>        let mut best&#95;fit = -1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 425 | <code>        for index in first..count {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 426 | <code>            if scores&#91;0&#93; - scores&#91;index&#93; &gt; margin {</code> | Test the condition and execute this branch only when it matches. |
| 427 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 428 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 429 | <code>            let mut fit = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 430 | <code>            if let Some(plan) = self.plan {</code> | Test the condition and execute this branch only when it matches. |
| 431 | <code>                fit = plan&#95;score(plan, position, picks&#91;index&#93;);</code> | Update the named state using the expression and assignment operator shown. |
| 432 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 433 | <code>            // Each rank comes from its own search, so a later candidate can score a</code> | Source explanation: Each rank comes from its own search, so a later candidate can score a |
| 434 | <code>            // little above an earlier one: the scores decide between equal fits</code> | Source explanation: little above an earlier one: the scores decide between equal fits |
| 435 | <code>            if fit &gt; best&#95;fit &#124;&#124; (fit == best&#95;fit &amp;&amp; scores&#91;index&#93; &gt; scores&#91;chosen&#93;) {</code> | Test the condition and execute this branch only when it matches. |
| 436 | <code>                best&#95;fit = fit;</code> | Update the named state using the expression and assignment operator shown. |
| 437 | <code>                chosen = index;</code> | Update the named state using the expression and assignment operator shown. |
| 438 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 439 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 440 | <code>        chosen</code> | Evaluate or continue this expression in choose(); a final expression without a semicolon supplies its block&#x27;s value. |
| 441 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 442 | <code></code> | Blank line separating related declarations or steps. |
| 443 | <code>    /// Count one more position, and look at the clock every 1,024.</code> | Source explanation: Count one more position, and look at the clock every 1,024. |
| 444 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 445 | <code>    fn count&#95;node(&amp;mut self) -&gt; Result&lt;(), SearchTimeout&gt; {</code> | Declare count&#95;node(); its parameters and return type define the interface. |
| 446 | <code>        self.nodes += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 447 | <code>        if self.nodes.is&#95;multiple&#95;of(1024) &amp;&amp; self.control.poll(self.nodes) {</code> | Test the condition and execute this branch only when it matches. |
| 448 | <code>            return Err(SearchTimeout);</code> | Leave the current function with the displayed result. |
| 449 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 450 | <code>        Ok(())</code> | Evaluate or continue this expression in count&#95;node(); a final expression without a semicolon supplies its block&#x27;s value. |
| 451 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 452 | <code></code> | Blank line separating related declarations or steps. |
| 453 | <code>    /// Search captures and queen promotions, or every legal evasion in check.</code> | Source explanation: Search captures and queen promotions, or every legal evasion in check. |
| 454 | <code>    /// Checkmate and stalemate take precedence over standing pat or pruning.</code> | Source explanation: Checkmate and stalemate take precedence over standing pat or pruning. |
| 455 | <code>    fn quiescence(</code> | Declare quiescence(); its parameters and return type define the interface. |
| 456 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 457 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 458 | <code>        mut alpha: i32,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 459 | <code>        beta: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 460 | <code>        ply: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 461 | <code>    ) -&gt; Result&lt;i32, SearchTimeout&gt; {</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 462 | <code>        self.count&#95;node()?;</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 463 | <code>        let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 464 | <code>        let check = in&#95;check(position, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 465 | <code>        let mated = -(MATE&#95;SCORE - ply as i32);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 466 | <code>        // Out of check, a position with no legal move is stalemate. In check the loop</code> | Source explanation: Out of check, a position with no legal move is stalemate. In check the loop |
| 467 | <code>        // below tries every evasion, so it finds checkmate itself; only the two early</code> | Source explanation: below tries every evasion, so it finds checkmate itself; only the two early |
| 468 | <code>        // returns ask first, because checkmate comes before a draw or a stand pat.</code> | Source explanation: returns ask first, because checkmate comes before a draw or a stand pat. |
| 469 | <code>        if !check &amp;&amp; !has&#95;legal&#95;move(position, false) {</code> | Test the condition and execute this branch only when it matches. |
| 470 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 471 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 472 | <code>        if self.is&#95;draw(position) {</code> | Test the condition and execute this branch only when it matches. |
| 473 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 474 | <code>                return Ok(mated);</code> | Leave the current function with the displayed result. |
| 475 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 476 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 477 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 478 | <code>        let stand&#95;pat = if self.material&#95;only {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 479 | <code>            material(position)</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 480 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 481 | <code>            evaluate(position)</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 482 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 483 | <code>        if ply &gt;= MAX&#95;PLY {</code> | Test the condition and execute this branch only when it matches. |
| 484 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 485 | <code>                return Ok(mated);</code> | Leave the current function with the displayed result. |
| 486 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 487 | <code>            return Ok(stand&#95;pat); // Bound the stack during long checking sequences</code> | Leave the current function with the displayed result. |
| 488 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 489 | <code>        if !check {</code> | Test the condition and execute this branch only when it matches. |
| 490 | <code>            if stand&#95;pat &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 491 | <code>                return Ok(stand&#95;pat);</code> | Leave the current function with the displayed result. |
| 492 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 493 | <code>            alpha = alpha.max(stand&#95;pat);</code> | Update the named state using the expression and assignment operator shown. |
| 494 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 495 | <code></code> | Blank line separating related declarations or steps. |
| 496 | <code>        let mut entries = EntryList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 497 | <code>        if check {</code> | Test the condition and execute this branch only when it matches. |
| 498 | <code>            ordered&#95;moves(</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 499 | <code>                position,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 500 | <code>                NO&#95;MOVE,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 501 | <code>                &#91;NO&#95;MOVE; 2&#93;,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 502 | <code>                &amp;self.quiet&#95;history&#91;usize::from(!white)&#93;,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 503 | <code>                &amp;mut entries,</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 504 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 505 | <code>            entries.as&#95;mut&#95;slice().sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 506 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 507 | <code>            let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 508 | <code>            generate&#95;captures(position, &amp;mut list);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 509 | <code>            for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 510 | <code>                let priority = capture&#95;priority(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 511 | <code>                if priority &gt;= CAPTURE {</code> | Test the condition and execute this branch only when it matches. |
| 512 | <code>                    entries.add(sort&#95;entry(priority, mv));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 513 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 514 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 515 | <code>            entries.as&#95;mut&#95;slice().sort&#95;unstable&#95;by(&#124;a, b&#124; b.cmp(a));</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 516 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 517 | <code>        let mut has&#95;evasion = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 518 | <code>        for &amp;mut entry in entries.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 519 | <code>            let mv = entry&#95;move(entry);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 520 | <code>            let mut child = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 521 | <code>            play&#95;move(&amp;mut child, mv);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 522 | <code>            if in&#95;check(&amp;child, white) {</code> | Test the condition and execute this branch only when it matches. |
| 523 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 524 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 525 | <code>            has&#95;evasion = true;</code> | Update the named state using the expression and assignment operator shown. |
| 526 | <code>            if !check &amp;&amp; move&#95;promotion(mv) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 527 | <code>                let victim = PIECE&#95;VALUES&#91;captured&#95;kind(position, mv) as usize&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 528 | <code>                if stand&#95;pat + victim + DELTA&#95;MARGIN &lt; alpha {</code> | Test the condition and execute this branch only when it matches. |
| 529 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 530 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 531 | <code>                // A piece that takes one worth at least as much cannot lose material,</code> | Source explanation: A piece that takes one worth at least as much cannot lose material, |
| 532 | <code>                // so only the other captures play out the exchange. A king, worth 0</code> | Source explanation: so only the other captures play out the exchange. A king, worth 0 |
| 533 | <code>                // in PIECE&#95;VALUES, never plays it out: its legal captures land on</code> | Source explanation: in PIECE&#95;VALUES, never plays it out: its legal captures land on |
| 534 | <code>                // squares that no enemy piece attacks.</code> | Source explanation: squares that no enemy piece attacks. |
| 535 | <code>                let attacker = position.board&#91;move&#95;start(mv)&#93; &amp; 7;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 536 | <code>                if PIECE&#95;VALUES&#91;attacker as usize&#93; &gt; victim</code> | Test the condition and execute this branch only when it matches. |
| 537 | <code>                    &amp;&amp; exchange&#95;score(&amp;position.board, &amp;position.by&#95;kind, &amp;position.by&#95;side, mv) &lt; 0</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 538 | <code>                {</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 539 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 540 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 541 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 542 | <code>            // Evasions can repeat a position, so quiescence keeps the path too.</code> | Source explanation: Evasions can repeat a position, so quiescence keeps the path too. |
| 543 | <code>            self.history.push(position.key);</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 544 | <code>            let result = self.quiescence(&amp;child, -beta, -alpha, ply + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 545 | <code>            self.history.pop();</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 546 | <code>            let score = -result?;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 547 | <code>            if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 548 | <code>                return Ok(score);</code> | Leave the current function with the displayed result. |
| 549 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 550 | <code>            alpha = alpha.max(score);</code> | Update the named state using the expression and assignment operator shown. |
| 551 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 552 | <code>        if check &amp;&amp; !has&#95;evasion {</code> | Test the condition and execute this branch only when it matches. |
| 553 | <code>            return Ok(mated); // Checkmate: no evasion is legal</code> | Leave the current function with the displayed result. |
| 554 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 555 | <code>        Ok(alpha)</code> | Evaluate or continue this expression in quiescence(); a final expression without a semicolon supplies its block&#x27;s value. |
| 556 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 557 | <code></code> | Blank line separating related declarations or steps. |
| 558 | <code>    /// Return the root moves that fail the one-move check, which counts material</code> | Source explanation: Return the root moves that fail the one-move check, which counts material |
| 559 | <code>    /// alone.</code> | Source explanation: alone. |
| 560 | <code>    fn one&#95;move&#95;failures(&amp;mut self, position: &amp;Position, game&#95;history: &amp;&#91;u64&#93;) -&gt; Vec&lt;Move&gt; {</code> | Declare one&#95;move&#95;failures(); its parameters and return type define the interface. |
| 561 | <code>        self.material&#95;only = true;</code> | Update the named state using the expression and assignment operator shown. |
| 562 | <code>        let failures = self.one&#95;move&#95;scores(position, game&#95;history);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 563 | <code>        self.material&#95;only = false;</code> | Update the named state using the expression and assignment operator shown. |
| 564 | <code>        failures</code> | Evaluate or continue this expression in one&#95;move&#95;failures(); a final expression without a semicolon supplies its block&#x27;s value. |
| 565 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 566 | <code></code> | Blank line separating related declarations or steps. |
| 567 | <code>    /// Each legal move gets a one-move score: the lowest material balance any single</code> | Source explanation: Each legal move gets a one-move score: the lowest material balance any single |
| 568 | <code>    /// reply leaves, once the captures after that reply have played out. A move fails</code> | Source explanation: reply leaves, once the captures after that reply have played out. A move fails |
| 569 | <code>    /// when its score stands more than ONE&#95;MOVE&#95;MARGIN below the best one-move score,</code> | Source explanation: when its score stands more than ONE&#95;MOVE&#95;MARGIN below the best one-move score, |
| 570 | <code>    /// which happens in two ways:</code> | Source explanation: which happens in two ways: |
| 571 | <code>    ///</code> | Source explanation: |
| 572 | <code>    /// - Another move wins material or mates at once, and this move passes it up.</code> | Source explanation: - Another move wins material or mates at once, and this move passes it up. |
| 573 | <code>    /// - One reply to this move wins material or mates at once.</code> | Source explanation: - One reply to this move wins material or mates at once. |
| 574 | <code>    ///</code> | Source explanation: |
| 575 | <code>    /// A quiet reply that wins material a move later, such as a fork or a trapped</code> | Source explanation: A quiet reply that wins material a move later, such as a fork or a trapped |
| 576 | <code>    /// piece, leaves the one-move score alone, so that move passes.</code> | Source explanation: piece, leaves the one-move score alone, so that move passes. |
| 577 | <code>    fn one&#95;move&#95;scores(&amp;mut self, position: &amp;Position, game&#95;history: &amp;&#91;u64&#93;) -&gt; Vec&lt;Move&gt; {</code> | Declare one&#95;move&#95;scores(); its parameters and return type define the interface. |
| 578 | <code>        let mut scored: Vec&lt;(Move, i32)&gt; = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 579 | <code>        let mut best = -MATE&#95;SCORE - 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 580 | <code>        let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 581 | <code>        generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 582 | <code>        self.history.clear();</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 583 | <code>        self.history.extend&#95;from&#95;slice(game&#95;history);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 584 | <code>        self.history.push(position.key);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 585 | <code>        for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 586 | <code>            let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 587 | <code>            if in&#95;check(&amp;child, position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 588 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 589 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 590 | <code>            // A score at or below the floor already fails against the best score so</code> | Source explanation: A score at or below the floor already fails against the best score so |
| 591 | <code>            // far, and the best score only rises, so the replies stop there</code> | Source explanation: far, and the best score only rises, so the replies stop there |
| 592 | <code>            let floor = (best - ONE&#95;MOVE&#95;MARGIN - 1).max(-MATE&#95;SCORE - 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 593 | <code>            let mut lowest = MATE&#95;SCORE + 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 594 | <code>            let mut replies = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 595 | <code>            generate&#95;moves(&amp;child, &amp;mut replies);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 596 | <code>            self.history.push(child.key);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 597 | <code>            for &amp;mut reply in replies.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 598 | <code>                let after = make&#95;move(&amp;child, reply);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 599 | <code>                if in&#95;check(&amp;after, child.white) {</code> | Test the condition and execute this branch only when it matches. |
| 600 | <code>                    continue;</code> | Skip the rest of this iteration and advance the loop. |
| 601 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 602 | <code>                // Only a reply that leaves less than the lowest score so far matters,</code> | Source explanation: Only a reply that leaves less than the lowest score so far matters, |
| 603 | <code>                // so the lowest score is the top of the window</code> | Source explanation: so the lowest score is the top of the window |
| 604 | <code>                match self.quiescence(&amp;after, floor, lowest, 2) {</code> | Select an arm by matching the expression against the listed patterns. |
| 605 | <code>                    Ok(score) =&gt; lowest = lowest.min(score),</code> | Handle this matching pattern with the expression or block on its right. |
| 606 | <code>                    // Out of time: with no check finished, every move passes</code> | Source explanation: Out of time: with no check finished, every move passes |
| 607 | <code>                    Err(SearchTimeout) =&gt; return Vec::new(),</code> | Handle this matching pattern with the expression or block on its right. |
| 608 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 609 | <code>                if lowest &lt;= floor {</code> | Test the condition and execute this branch only when it matches. |
| 610 | <code>                    break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 611 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 612 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 613 | <code>            self.history.pop();</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 614 | <code>            if lowest &gt; MATE&#95;SCORE {</code> | Test the condition and execute this branch only when it matches. |
| 615 | <code>                // No legal reply: this move gives checkmate or stalemate</code> | Source explanation: No legal reply: this move gives checkmate or stalemate |
| 616 | <code>                lowest = if in&#95;check(&amp;child, child.white) {</code> | Update the named state using the expression and assignment operator shown. |
| 617 | <code>                    MATE&#95;SCORE - 1</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 618 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 619 | <code>                    0</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 620 | <code>                };</code> | Close the preceding block, expression, call, or collection. |
| 621 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 622 | <code>            best = best.max(lowest);</code> | Update the named state using the expression and assignment operator shown. |
| 623 | <code>            scored.push((mv, lowest));</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 624 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 625 | <code>        let mut failures = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 626 | <code>        for (mv, score) in scored {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 627 | <code>            if best - score &gt; ONE&#95;MOVE&#95;MARGIN {</code> | Test the condition and execute this branch only when it matches. |
| 628 | <code>                failures.push(mv);</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 629 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 630 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 631 | <code>        failures</code> | Evaluate or continue this expression in one&#95;move&#95;scores(); a final expression without a semicolon supplies its block&#x27;s value. |
| 632 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 633 | <code></code> | Blank line separating related declarations or steps. |
| 634 | <code>    /// Return true for the fifty-move rule or a repeated position.</code> | Source explanation: Return true for the fifty-move rule or a repeated position. |
| 635 | <code>    #&#91;inline(always)&#93;</code> | Compiler attribute controlling the following declaration. |
| 636 | <code>    fn is&#95;draw(&amp;self, position: &amp;Position) -&gt; bool {</code> | Declare is&#95;draw(); its parameters and return type define the interface. |
| 637 | <code>        if position.halfmove &gt;= 100 {</code> | Test the condition and execute this branch only when it matches. |
| 638 | <code>            return true;</code> | Leave the current function with the displayed result. |
| 639 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 640 | <code>        // The slice history&#91;len - halfmove:&#93; of Remus5, where a negative start counts</code> | Source explanation: The slice history&#91;len - halfmove:&#93; of Remus5, where a negative start counts |
| 641 | <code>        // back from the end of the list</code> | Source explanation: back from the end of the list |
| 642 | <code>        let length = self.history.len() as i64;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 643 | <code>        let mut start = length - i64::from(position.halfmove);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 644 | <code>        if start &lt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 645 | <code>            start = (length + start).max(0);</code> | Update the named state using the expression and assignment operator shown. |
| 646 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 647 | <code>        self.history&#91;start as usize..&#93;.contains(&amp;position.key)</code> | Evaluate or continue this expression in is&#95;draw(); a final expression without a semicolon supplies its block&#x27;s value. |
| 648 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 649 | <code></code> | Blank line separating related declarations or steps. |
| 650 | <code>    /// Return the score for the side to move, searching depth moves ahead.</code> | Source explanation: Return the score for the side to move, searching depth moves ahead. |
| 651 | <code>    fn alpha&#95;beta(</code> | Declare alpha&#95;beta(); its parameters and return type define the interface. |
| 652 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 653 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 654 | <code>        mut depth: i32,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 655 | <code>        ply: usize,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 656 | <code>        mut alpha: i32,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 657 | <code>        beta: i32,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 658 | <code>        can&#95;null: bool,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 659 | <code>    ) -&gt; Result&lt;i32, SearchTimeout&gt; {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 660 | <code>        self.count&#95;node()?;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 661 | <code>        let white = position.white;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 662 | <code>        let key = position.key;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 663 | <code>        let check = in&#95;check(position, white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 664 | <code>        if ply &gt; 0 &amp;&amp; self.is&#95;draw(position) {</code> | Test the condition and execute this branch only when it matches. |
| 665 | <code>            if check &amp;&amp; !has&#95;legal&#95;move(position, true) {</code> | Test the condition and execute this branch only when it matches. |
| 666 | <code>                return Ok(-(MATE&#95;SCORE - ply as i32));</code> | Leave the current function with the displayed result. |
| 667 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 668 | <code>            return Ok(0);</code> | Leave the current function with the displayed result. |
| 669 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 670 | <code>        if ply &gt;= MAX&#95;PLY {</code> | Test the condition and execute this branch only when it matches. |
| 671 | <code>            return self.quiescence(position, alpha, beta, ply);</code> | Leave the current function with the displayed result. |
| 672 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 673 | <code>        if check {</code> | Test the condition and execute this branch only when it matches. |
| 674 | <code>            depth += 1; // Never stop the search in check</code> | Update the named state using the expression and assignment operator shown. |
| 675 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 676 | <code>        if depth &lt;= 0 {</code> | Test the condition and execute this branch only when it matches. |
| 677 | <code>            return self.quiescence(position, alpha, beta, ply);</code> | Leave the current function with the displayed result. |
| 678 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 679 | <code>        let mut first = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 680 | <code>        self.metrics.probes += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 681 | <code>        if let Some(stored) = self.table.probe(key, ply as i32) {</code> | Test the condition and execute this branch only when it matches. |
| 682 | <code>            self.metrics.hits += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 683 | <code>            first = stored.mv;</code> | Update the named state using the expression and assignment operator shown. |
| 684 | <code>            if ply &gt; 0</code> | Test the condition and execute this branch only when it matches. |
| 685 | <code>                &amp;&amp; stored.depth &gt;= depth</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 686 | <code>                &amp;&amp; (stored.bound == EXACT</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 687 | <code>                    &#124;&#124; (stored.bound == LOWER &amp;&amp; stored.score &gt;= beta)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 688 | <code>                    &#124;&#124; (stored.bound == UPPER &amp;&amp; stored.score &lt;= alpha))</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 689 | <code>            {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 690 | <code>                self.metrics.cutoffs += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 691 | <code>                return Ok(stored.score);</code> | Leave the current function with the displayed result. |
| 692 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 693 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 694 | <code>        if ply == 0 &amp;&amp; self.root&#95;first != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 695 | <code>            first = self.root&#95;first;</code> | Update the named state using the expression and assignment operator shown. |
| 696 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 697 | <code>        // Only two tests read the score, both out of check: null move at depth 3 and</code> | Source explanation: Only two tests read the score, both out of check: null move at depth 3 and |
| 698 | <code>        // up, and futility at depth 1. Every other node skips the evaluation.</code> | Source explanation: up, and futility at depth 1. Every other node skips the evaluation. |
| 699 | <code>        let needs&#95;score = !check &amp;&amp; (depth == 1 &#124;&#124; (depth &gt;= 3 &amp;&amp; can&#95;null &amp;&amp; ply &gt; 0));</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 700 | <code>        let static&#95;score = if needs&#95;score { evaluate(position) } else { 0 };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 701 | <code>        // Null move: let the opponent move twice. If the side to move still stands above</code> | Source explanation: Null move: let the opponent move twice. If the side to move still stands above |
| 702 | <code>        // beta with a shallower search, its real moves will too.</code> | Source explanation: beta with a shallower search, its real moves will too. |
| 703 | <code>        if can&#95;null</code> | Test the condition and execute this branch only when it matches. |
| 704 | <code>            &amp;&amp; !check</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 705 | <code>            &amp;&amp; ply &gt; 0</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 706 | <code>            &amp;&amp; depth &gt;= 3</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 707 | <code>            &amp;&amp; static&#95;score &gt;= beta</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 708 | <code>            &amp;&amp; has&#95;pieces(position)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 709 | <code>            &amp;&amp; has&#95;legal&#95;move(position, false)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 710 | <code>        {</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 711 | <code>            let null = make&#95;null&#95;move(position);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 712 | <code>            self.table.prefetch(null.key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 713 | <code>            self.history.push(key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 714 | <code>            let result = self.alpha&#95;beta(&amp;null, depth - 3, ply + 1, -beta, -beta + 1, false);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 715 | <code>            self.history.pop();</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 716 | <code>            if -result? &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 717 | <code>                return Ok(beta);</code> | Leave the current function with the displayed result. |
| 718 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 719 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 720 | <code>        self.history.push(key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 721 | <code>        let original&#95;alpha = alpha;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 722 | <code>        let mut best&#95;score = -MATE&#95;SCORE - 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 723 | <code>        let mut best = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 724 | <code>        let mut legal&#95;count = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 725 | <code>        let mut entries = EntryList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 726 | <code>        ordered&#95;moves(</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 727 | <code>            position,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 728 | <code>            first,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 729 | <code>            self.killers&#91;ply&#93;,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 730 | <code>            &amp;self.quiet&#95;history&#91;usize::from(!white)&#93;,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 731 | <code>            &amp;mut entries,</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 732 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 733 | <code>        let moves = entries.as&#95;mut&#95;slice();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 734 | <code>        for index in 0..moves.len() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 735 | <code>            place&#95;next(moves, index);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 736 | <code>            let mv = entry&#95;move(moves&#91;index&#93;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 737 | <code>            if ply == 0 &amp;&amp; self.excluded.contains(&amp;mv) {</code> | Test the condition and execute this branch only when it matches. |
| 738 | <code>                continue; // A better root move: this search ranks the moves below it</code> | Skip the rest of this iteration and advance the loop. |
| 739 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 740 | <code>            let mut child = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 741 | <code>            play&#95;move(&amp;mut child, mv);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 742 | <code>            if depth &gt; 1 {</code> | Test the condition and execute this branch only when it matches. |
| 743 | <code>                // The child looks itself up in the table; at depth 1 it goes straight</code> | Source explanation: The child looks itself up in the table; at depth 1 it goes straight |
| 744 | <code>                // to quiescence, which does not</code> | Source explanation: to quiescence, which does not |
| 745 | <code>                self.table.prefetch(child.key);</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 746 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 747 | <code>            if in&#95;check(&amp;child, white) {</code> | Test the condition and execute this branch only when it matches. |
| 748 | <code>                continue; // Illegal: it leaves the king attacked</code> | Skip the rest of this iteration and advance the loop. |
| 749 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 750 | <code>            legal&#95;count += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 751 | <code>            let quiet = captured&#95;kind(position, mv) == EMPTY &amp;&amp; move&#95;promotion(mv) == 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 752 | <code>            let calm = quiet &amp;&amp; !check &amp;&amp; !in&#95;check(&amp;child, !white);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 753 | <code>            // Futility: one move from the leaves, a quiet move cannot lift a position far</code> | Source explanation: Futility: one move from the leaves, a quiet move cannot lift a position far |
| 754 | <code>            // below alpha</code> | Source explanation: below alpha |
| 755 | <code>            if depth == 1 &amp;&amp; calm &amp;&amp; legal&#95;count &gt; 1 &amp;&amp; static&#95;score + FUTILITY&#95;MARGIN &lt;= alpha {</code> | Test the condition and execute this branch only when it matches. |
| 756 | <code>                continue;</code> | Skip the rest of this iteration and advance the loop. |
| 757 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 758 | <code>            let mut score;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 759 | <code>            if legal&#95;count == 1 {</code> | Test the condition and execute this branch only when it matches. |
| 760 | <code>                score = -self.alpha&#95;beta(&amp;child, depth - 1, ply + 1, -beta, -alpha, true)?;</code> | Update the named state using the expression and assignment operator shown. |
| 761 | <code>            } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 762 | <code>                // Late move reduction: a late quiet move gets one ply less</code> | Source explanation: Late move reduction: a late quiet move gets one ply less |
| 763 | <code>                let reduce = depth &gt;= 3</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 764 | <code>                    &amp;&amp; legal&#95;count &gt; 3</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 765 | <code>                    &amp;&amp; calm</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 766 | <code>                    &amp;&amp; mv != self.killers&#91;ply&#93;&#91;0&#93;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 767 | <code>                    &amp;&amp; mv != self.killers&#91;ply&#93;&#91;1&#93;;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 768 | <code>                // Principal variation search: prove the move is no better than alpha with</code> | Source explanation: Principal variation search: prove the move is no better than alpha with |
| 769 | <code>                // a null window, and search again if it is</code> | Source explanation: a null window, and search again if it is |
| 770 | <code>                let reduced&#95;depth = depth - 1 - i32::from(reduce);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 771 | <code>                score =</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 772 | <code>                    -self.alpha&#95;beta(&amp;child, reduced&#95;depth, ply + 1, -alpha - 1, -alpha, true)?;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 773 | <code>                if score &gt; alpha &amp;&amp; (reduce &#124;&#124; score &lt; beta) {</code> | Test the condition and execute this branch only when it matches. |
| 774 | <code>                    score = -self.alpha&#95;beta(&amp;child, depth - 1, ply + 1, -beta, -alpha, true)?;</code> | Update the named state using the expression and assignment operator shown. |
| 775 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 776 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 777 | <code>            if score &gt; best&#95;score {</code> | Test the condition and execute this branch only when it matches. |
| 778 | <code>                best&#95;score = score;</code> | Update the named state using the expression and assignment operator shown. |
| 779 | <code>                best = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 780 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 781 | <code>            if score &gt; alpha {</code> | Test the condition and execute this branch only when it matches. |
| 782 | <code>                alpha = score;</code> | Update the named state using the expression and assignment operator shown. |
| 783 | <code>                if ply == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 784 | <code>                    self.best&#95;move = mv;</code> | Update the named state using the expression and assignment operator shown. |
| 785 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 786 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 787 | <code>            if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 788 | <code>                if quiet {</code> | Test the condition and execute this branch only when it matches. |
| 789 | <code>                    let entry = &amp;mut self.quiet&#95;history&#91;usize::from(!white)&#93;&#91;move&#95;start(mv)&#93;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 790 | <code>                        &#91;move&#95;target(mv)&#93;;</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 791 | <code>                    &#42;entry = HISTORY&#95;LIMIT.min(&#42;entry + depth &#42; depth);</code> | Update the named state using the expression and assignment operator shown. |
| 792 | <code>                    if self.killers&#91;ply&#93;&#91;0&#93; != mv {</code> | Test the condition and execute this branch only when it matches. |
| 793 | <code>                        self.killers&#91;ply&#93; = &#91;mv, self.killers&#91;ply&#93;&#91;0&#93;&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 794 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 795 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 796 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 797 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 798 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 799 | <code>        self.history.pop();</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 800 | <code>        if legal&#95;count == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 801 | <code>            // Checkmate, worse the sooner it comes, or stalemate</code> | Source explanation: Checkmate, worse the sooner it comes, or stalemate |
| 802 | <code>            return Ok(if check { -(MATE&#95;SCORE - ply as i32) } else { 0 });</code> | Leave the current function with the displayed result. |
| 803 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 804 | <code>        let mut bound = EXACT;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 805 | <code>        if best&#95;score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 806 | <code>            bound = LOWER;</code> | Update the named state using the expression and assignment operator shown. |
| 807 | <code>        } else if best&#95;score &lt;= original&#95;alpha {</code> | Test the condition and execute this branch only when it matches. |
| 808 | <code>            bound = UPPER;</code> | Update the named state using the expression and assignment operator shown. |
| 809 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 810 | <code>        self.metrics.stores += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 811 | <code>        self.metrics.replacements += u64::from(</code> | Update the named state using the expression and assignment operator shown. |
| 812 | <code>            self.table</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 813 | <code>                .store(key, depth, best&#95;score, bound, best, ply as i32),</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 814 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 815 | <code>        Ok(best&#95;score)</code> | Evaluate or continue this expression in alpha&#95;beta(); a final expression without a semicolon supplies its block&#x27;s value. |
| 816 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 817 | <code></code> | Blank line separating related declarations or steps. |
| 818 | <code>    /// Return the line of best play that the table holds, as UCI text.</code> | Source explanation: Return the line of best play that the table holds, as UCI text. |
| 819 | <code>    fn principal&#95;variation(&amp;self, position: &amp;Position, depth: i32) -&gt; String {</code> | Declare principal&#95;variation(); its parameters and return type define the interface. |
| 820 | <code>        let mut line = String::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 821 | <code>        let mut current = &#42;position;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 822 | <code>        for &#95; in 0..depth {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 823 | <code>            let Some(stored) = self.table.probe(current.key, 0) else {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 824 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 825 | <code>            };</code> | Close the preceding block, expression, call, or collection. |
| 826 | <code>            if stored.mv == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 827 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 828 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 829 | <code>            line.push(&#x27; &#x27;);</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 830 | <code>            line.push&#95;str(&amp;move&#95;text(stored.mv));</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 831 | <code>            current = make&#95;move(&amp;current, stored.mv);</code> | Update the named state using the expression and assignment operator shown. |
| 832 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 833 | <code>        line</code> | Evaluate or continue this expression in principal&#95;variation(); a final expression without a semicolon supplies its block&#x27;s value. |
| 834 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 835 | <code></code> | Blank line separating related declarations or steps. |
| 836 | <code>    /// Return a legal cached reply after the selected move.</code> | Source explanation: Return a legal cached reply after the selected move. |
| 837 | <code>    pub fn ponder&#95;reply(&amp;self, position: &amp;Position, mv: Move) -&gt; Move {</code> | Declare ponder&#95;reply(); its parameters and return type define the interface. |
| 838 | <code>        let child = make&#95;move(position, mv);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 839 | <code>        if let Some(stored) = self.table.probe(child.key, 0) {</code> | Test the condition and execute this branch only when it matches. |
| 840 | <code>            let mut moves = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 841 | <code>            generate&#95;moves(&amp;child, &amp;mut moves);</code> | Evaluate or continue this expression in ponder&#95;reply(); a final expression without a semicolon supplies its block&#x27;s value. |
| 842 | <code>            for &amp;mut reply in moves.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 843 | <code>                if reply == stored.mv &amp;&amp; !in&#95;check(&amp;make&#95;move(&amp;child, reply), child.white) {</code> | Test the condition and execute this branch only when it matches. |
| 844 | <code>                    return reply;</code> | Leave the current function with the displayed result. |
| 845 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 846 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 847 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 848 | <code>        NO&#95;MOVE</code> | Evaluate or continue this expression in ponder&#95;reply(); a final expression without a semicolon supplies its block&#x27;s value. |
| 849 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 850 | <code></code> | Blank line separating related declarations or steps. |
| 851 | <code>    /// Search one move deeper at a time and return the best move, or NO&#95;MOVE when there</code> | Source explanation: Search one move deeper at a time and return the best move, or NO&#95;MOVE when there |
| 852 | <code>    /// is no legal move. The search plans to use seconds, takes longer when the best</code> | Source explanation: is no legal move. The search plans to use seconds, takes longer when the best |
| 853 | <code>    /// move keeps changing, and never runs past longest. A depth limit replaces the</code> | Source explanation: move keeps changing, and never runs past longest. A depth limit replaces the |
| 854 | <code>    /// clock, for the workshop designer&#x27;s checks.</code> | Source explanation: clock, for the workshop designer&#x27;s checks. |
| 855 | <code>    pub fn think(</code> | Declare think(); its parameters and return type define the interface. |
| 856 | <code>        &amp;mut self,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 857 | <code>        position: &amp;Position,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 858 | <code>        game&#95;history: &amp;&#91;u64&#93;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 859 | <code>        mut seconds: f64,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 860 | <code>        longest: f64,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 861 | <code>        depth&#95;limit: Option&lt;i32&gt;,</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 862 | <code>    ) -&gt; Move {</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 863 | <code>        let native&#95;started = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 864 | <code>        self.metrics = TableMetrics::default();</code> | Update the named state using the expression and assignment operator shown. |
| 865 | <code>        self.nodes = 0;</code> | Update the named state using the expression and assignment operator shown. |
| 866 | <code>        self.best&#95;move = NO&#95;MOVE;</code> | Update the named state using the expression and assignment operator shown. |
| 867 | <code>        // Recent cutoffs matter more than those from earlier moves of the game.</code> | Source explanation: Recent cutoffs matter more than those from earlier moves of the game. |
| 868 | <code>        for side in &amp;mut self.quiet&#95;history {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 869 | <code>            for row in side {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 870 | <code>                for entry in row {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 871 | <code>                    &#42;entry /= 2;</code> | Update the named state using the expression and assignment operator shown. |
| 872 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 873 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 874 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 875 | <code>        self.table.new&#95;search();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 876 | <code>        // The legal moves: a position with fewer than five ranks all of them</code> | Source explanation: The legal moves: a position with fewer than five ranks all of them |
| 877 | <code>        let mut legal: Vec&lt;Move&gt; = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 878 | <code>        let mut list = MoveList::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 879 | <code>        generate&#95;moves(position, &amp;mut list);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 880 | <code>        for &amp;mut mv in list.as&#95;mut&#95;slice() {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 881 | <code>            if !in&#95;check(&amp;make&#95;move(position, mv), position.white) {</code> | Test the condition and execute this branch only when it matches. |
| 882 | <code>                legal.push(mv);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 883 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 884 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 885 | <code>        let mut ranks = self.choice.min(legal.len()).max(1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 886 | <code>        if !self.use&#95;plans {</code> | Test the condition and execute this branch only when it matches. |
| 887 | <code>            // Without plans no rank below the lesser rank is played, so none is searched</code> | Source explanation: Without plans no rank below the lesser rank is played, so none is searched |
| 888 | <code>            ranks = ranks.min(self.lesser&#95;rank);</code> | Update the named state using the expression and assignment operator shown. |
| 889 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 890 | <code>        // The best move may fail the one-move check: a deep search can find a sound</code> | Source explanation: The best move may fail the one-move check: a deep search can find a sound |
| 891 | <code>        // sacrifice. Only the lesser moves must pass it.</code> | Source explanation: sacrifice. Only the lesser moves must pass it. |
| 892 | <code>        let mut failures = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 893 | <code>        if self.one&#95;move&#95;check &amp;&amp; ranks &gt; 1 {</code> | Test the condition and execute this branch only when it matches. |
| 894 | <code>            failures = self.one&#95;move&#95;failures(position, game&#95;history);</code> | Update the named state using the expression and assignment operator shown. |
| 895 | <code>            if self.report&#95;choice {</code> | Test the condition and execute this branch only when it matches. |
| 896 | <code>                // The designer&#x27;s check reads this line to learn which moves failed</code> | Source explanation: The designer&#x27;s check reads this line to learn which moves failed |
| 897 | <code>                let mut text = String::from(&quot;info string one-move failures:&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 898 | <code>                for &amp;mv in &amp;failures {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 899 | <code>                    text.push(&#x27; &#x27;);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 900 | <code>                    text.push&#95;str(&amp;move&#95;text(mv));</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 901 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 902 | <code>                println!(&quot;{text}&quot;);</code> | Format and send text to the output destination shown. |
| 903 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 904 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 905 | <code>        // A turn with a choice holds a plan and draws its kind after a few depths.</code> | Source explanation: A turn with a choice holds a plan and draws its kind after a few depths. |
| 906 | <code>        // A ponder search ranks one move, so it plans nothing. With the UsePlans</code> | Source explanation: A ponder search ranks one move, so it plans nothing. With the UsePlans |
| 907 | <code>        // option off, every turn plays the lowest rank close enough to the best move.</code> | Source explanation: option off, every turn plays the lowest rank close enough to the best move. |
| 908 | <code>        let planning = self.use&#95;plans &amp;&amp; ranks &gt; 1;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 909 | <code>        if !self.use&#95;plans {</code> | Test the condition and execute this branch only when it matches. |
| 910 | <code>            self.forget&#95;plan();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 911 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 912 | <code>        let mut kind = Kind::Undecided;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 913 | <code>        let mut choice&#95;report = String::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 914 | <code>        // The legal moves that the plan in hand has no use for</code> | Source explanation: The legal moves that the plan in hand has no use for |
| 915 | <code>        let mut off&#95;plan: Vec&lt;Move&gt; = Vec::new();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 916 | <code>        if planning {</code> | Test the condition and execute this branch only when it matches. |
| 917 | <code>            self.update&#95;plan(position);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 918 | <code>            if self.report&#95;choice {</code> | Test the condition and execute this branch only when it matches. |
| 919 | <code>                println!(&quot;info string plan {}&quot;, self.plan&#95;name());</code> | Format and send text to the output destination shown. |
| 920 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 921 | <code>            if let Some(plan) = self.plan {</code> | Test the condition and execute this branch only when it matches. |
| 922 | <code>                for &amp;mv in &amp;legal {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 923 | <code>                    if plan&#95;score(plan, position, mv) == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 924 | <code>                        off&#95;plan.push(mv);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 925 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 926 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 927 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 928 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 929 | <code>        // The move and score of each rank at the last completed depth</code> | Source explanation: The move and score of each rank at the last completed depth |
| 930 | <code>        let mut picks = &#91;NO&#95;MOVE; CANDIDATES&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 931 | <code>        let mut scores = &#91;0; CANDIDATES&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 932 | <code>        let mut score: i32;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 933 | <code>        let mut completed&#95;move = NO&#95;MOVE;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 934 | <code>        let mut stdout = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 935 | <code>        &#x27;deepening: for depth in 1..=MAX&#95;DEPTH {</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 936 | <code>            if self.control.poll(self.nodes) {</code> | Test the condition and execute this branch only when it matches. |
| 937 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 938 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 939 | <code>            let previous = completed&#95;move;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 940 | <code>            let previous&#95;best = picks&#91;0&#93;;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 941 | <code>            // Search once per rank. The first search finds the best move; each later</code> | Source explanation: Search once per rank. The first search finds the best move; each later |
| 942 | <code>            // search skips the moves already ranked and finds the best of the rest.</code> | Source explanation: search skips the moves already ranked and finds the best of the rest. |
| 943 | <code>            self.excluded.clear();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 944 | <code>            let mut chosen = 0; // The lowest rank close enough to the best move</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 945 | <code>            for rank in 0..ranks {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 946 | <code>                if rank == 1 {</code> | Test the condition and execute this branch only when it matches. |
| 947 | <code>                    self.excluded.extend&#95;from&#95;slice(&amp;failures);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 948 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 949 | <code>                if planning &amp;&amp; rank == CANDIDATES - PLAN&#95;SLOTS {</code> | Test the condition and execute this branch only when it matches. |
| 950 | <code>                    // The last ranks hold the best moves that serve the plan</code> | Source explanation: The last ranks hold the best moves that serve the plan |
| 951 | <code>                    self.excluded.extend&#95;from&#95;slice(&amp;off&#95;plan);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 952 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 953 | <code>                if rank &gt; 0 {</code> | Test the condition and execute this branch only when it matches. |
| 954 | <code>                    // Stop when the best move and the failed moves leave nothing to rank</code> | Source explanation: Stop when the best move and the failed moves leave nothing to rank |
| 955 | <code>                    let mut remaining = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 956 | <code>                    for mv in &amp;legal {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 957 | <code>                        if !self.excluded.contains(mv) {</code> | Test the condition and execute this branch only when it matches. |
| 958 | <code>                            remaining = true;</code> | Update the named state using the expression and assignment operator shown. |
| 959 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 960 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 961 | <code>                    if !remaining {</code> | Test the condition and execute this branch only when it matches. |
| 962 | <code>                        break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 963 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 964 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 965 | <code>                let (mut alpha, mut beta) = (-MATE&#95;SCORE - 1, MATE&#95;SCORE + 1);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 966 | <code>                if depth &gt;= 4 {</code> | Test the condition and execute this branch only when it matches. |
| 967 | <code>                    alpha = scores&#91;rank&#93; - ASPIRATION&#95;WINDOW;</code> | Update the named state using the expression and assignment operator shown. |
| 968 | <code>                    beta = scores&#91;rank&#93; + ASPIRATION&#95;WINDOW;</code> | Update the named state using the expression and assignment operator shown. |
| 969 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 970 | <code>                self.root&#95;first = picks&#91;rank&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 971 | <code>                self.best&#95;move = NO&#95;MOVE;</code> | Update the named state using the expression and assignment operator shown. |
| 972 | <code>                loop {</code> | Repeat until an explicit break, return, or other control transfer ends the loop. |
| 973 | <code>                    self.history.clear();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 974 | <code>                    self.history.extend&#95;from&#95;slice(game&#95;history);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 975 | <code>                    match self.alpha&#95;beta(position, depth, 0, alpha, beta, true) {</code> | Select an arm by matching the expression against the listed patterns. |
| 976 | <code>                        Ok(found) =&gt; score = found,</code> | Handle this matching pattern with the expression or block on its right. |
| 977 | <code>                        Err(SearchTimeout) =&gt; break &#x27;deepening,</code> | Handle this matching pattern with the expression or block on its right. |
| 978 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 979 | <code>                    // Outside the window: search again with that side open</code> | Source explanation: Outside the window: search again with that side open |
| 980 | <code>                    if score &lt;= alpha {</code> | Test the condition and execute this branch only when it matches. |
| 981 | <code>                        alpha = -MATE&#95;SCORE - 1;</code> | Update the named state using the expression and assignment operator shown. |
| 982 | <code>                    } else if score &gt;= beta {</code> | Test the condition and execute this branch only when it matches. |
| 983 | <code>                        beta = MATE&#95;SCORE + 1;</code> | Update the named state using the expression and assignment operator shown. |
| 984 | <code>                    } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 985 | <code>                        break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 986 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 987 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 988 | <code>                if self.best&#95;move == NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 989 | <code>                    break &#x27;deepening; // No legal move</code> | Leave the selected loop, with a value where the expression supplies one. |
| 990 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 991 | <code>                picks&#91;rank&#93; = self.best&#95;move;</code> | Update the named state using the expression and assignment operator shown. |
| 992 | <code>                scores&#91;rank&#93; = score;</code> | Update the named state using the expression and assignment operator shown. |
| 993 | <code>                self.excluded.push(self.best&#95;move);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 994 | <code>                if rank == 0 {</code> | Test the condition and execute this branch only when it matches. |
| 995 | <code>                    // A best move that takes back on the square where the opponent</code> | Source explanation: A best move that takes back on the square where the opponent |
| 996 | <code>                    // just captured is played, with no lesser move considered</code> | Source explanation: just captured is played, with no lesser move considered |
| 997 | <code>                    if self.retake&#95;square == Some(move&#95;target(self.best&#95;move)) {</code> | Test the condition and execute this branch only when it matches. |
| 998 | <code>                        break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 999 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1000 | <code>                } else if scores&#91;0&#93; - score &gt; self.lesser&#95;margin {</code> | Test the condition and execute this branch only when it matches. |
| 1001 | <code>                    break; // Too far below the best move: this rank and the rest lose</code> | Leave the selected loop, with a value where the expression supplies one. |
| 1002 | <code>                } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 1003 | <code>                    chosen = rank;</code> | Update the named state using the expression and assignment operator shown. |
| 1004 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 1005 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1006 | <code>            let mut decided = false;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1007 | <code>            let count = chosen + 1; // The best move and the lesser candidates</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1008 | <code>            if planning {</code> | Test the condition and execute this branch only when it matches. |
| 1009 | <code>                if kind == Kind::Undecided &amp;&amp; depth &gt;= DECIDE&#95;DEPTH {</code> | Test the condition and execute this branch only when it matches. |
| 1010 | <code>                    decided = true;</code> | Update the named state using the expression and assignment operator shown. |
| 1011 | <code>                    let mut near = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1012 | <code>                    for index in 0..count {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 1013 | <code>                        if scores&#91;0&#93; - scores&#91;index&#93; &lt;= NEAR&#95;MARGIN {</code> | Test the condition and execute this branch only when it matches. |
| 1014 | <code>                            near += 1;</code> | Update the named state using the expression and assignment operator shown. |
| 1015 | <code>                        }</code> | Close the preceding block, expression, call, or collection. |
| 1016 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1017 | <code>                    // Hard: several moves score alike, or the best move just changed</code> | Source explanation: Hard: several moves score alike, or the best move just changed |
| 1018 | <code>                    let hard = near &gt;= 3 &#124;&#124; picks&#91;0&#93; != previous&#95;best;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1019 | <code>                    kind = self.draw&#95;kind(count, hard);</code> | Update the named state using the expression and assignment operator shown. |
| 1020 | <code>                    // An obvious move takes at most a second and a half, a sound</code> | Source explanation: An obvious move takes at most a second and a half, a sound |
| 1021 | <code>                    // move a tenth to a half of the planned time, and a lesser move</code> | Source explanation: move a tenth to a half of the planned time, and a lesser move |
| 1022 | <code>                    // about the whole of it.</code> | Source explanation: about the whole of it. |
| 1023 | <code>                    let target = match kind {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1024 | <code>                        Kind::Obvious =&gt; (seconds &#42; 0.1).min(1.5),</code> | Handle this matching pattern with the expression or block on its right. |
| 1025 | <code>                        Kind::Lesser =&gt; seconds &#42; self.uniform(0.8, 1.1),</code> | Handle this matching pattern with the expression or block on its right. |
| 1026 | <code>                        &#95; =&gt; seconds &#42; self.uniform(0.1, 0.5),</code> | Handle this matching pattern with the expression or block on its right. |
| 1027 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1028 | <code>                    .min(longest);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1029 | <code>                    // The search ends after the first depth completed past 80% of</code> | Source explanation: The search ends after the first depth completed past 80% of |
| 1030 | <code>                    // the target, and in the middle of a depth at the target itself</code> | Source explanation: the target, and in the middle of a depth at the target itself |
| 1031 | <code>                    seconds = target &#42; 1.6;</code> | Update the named state using the expression and assignment operator shown. |
| 1032 | <code>                    if depth&#95;limit.is&#95;none() {</code> | Test the condition and execute this branch only when it matches. |
| 1033 | <code>                        self.control.shorten(target);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1034 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1035 | <code>                    let difficulty = if hard { &quot;hard&quot; } else { &quot;easy&quot; };</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1036 | <code>                    if self.report&#95;choice {</code> | Test the condition and execute this branch only when it matches. |
| 1037 | <code>                        println!(&quot;info string kind {} {difficulty}&quot;, kind&#95;name(kind));</code> | Format and send text to the output destination shown. |
| 1038 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1039 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 1040 | <code>                chosen = self.choose(position, &amp;picks, &amp;scores, count, kind);</code> | Update the named state using the expression and assignment operator shown. |
| 1041 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1042 | <code>            if ranks &gt; 1 {</code> | Test the condition and execute this branch only when it matches. |
| 1043 | <code>                // The designer&#x27;s check reads this line: each candidate with its</code> | Source explanation: The designer&#x27;s check reads this line: each candidate with its |
| 1044 | <code>                // search score and its plan score. A turn without plans has the</code> | Source explanation: search score and its plan score. A turn without plans has the |
| 1045 | <code>                // kind Fixed.</code> | Source explanation: kind Fixed. |
| 1046 | <code>                choice&#95;report = format!(</code> | Update the named state using the expression and assignment operator shown. |
| 1047 | <code>                    &quot;info string choice kind={} plan={} played={} candidates=&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1048 | <code>                    if planning { kind&#95;name(kind) } else { &quot;Fixed&quot; },</code> | Test the condition and execute this branch only when it matches. |
| 1049 | <code>                    self.plan&#95;name(),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1050 | <code>                    move&#95;text(picks&#91;chosen&#93;)</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1051 | <code>                );</code> | Close the preceding block, expression, call, or collection. |
| 1052 | <code>                for index in 0..count {</code> | Visit the items in the displayed iterator, binding each item for this block. |
| 1053 | <code>                    let mut fit = 0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1054 | <code>                    if let Some(plan) = self.plan {</code> | Test the condition and execute this branch only when it matches. |
| 1055 | <code>                        fit = plan&#95;score(plan, position, picks&#91;index&#93;);</code> | Update the named state using the expression and assignment operator shown. |
| 1056 | <code>                    }</code> | Close the preceding block, expression, call, or collection. |
| 1057 | <code>                    choice&#95;report.push&#95;str(&amp;format!(</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1058 | <code>                        &quot;{}/{}/{fit} &quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1059 | <code>                        move&#95;text(picks&#91;index&#93;),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1060 | <code>                        scores&#91;index&#93;</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1061 | <code>                    ));</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1062 | <code>                }</code> | Close the preceding block, expression, call, or collection. |
| 1063 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1064 | <code>            completed&#95;move = picks&#91;chosen&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 1065 | <code>            score = scores&#91;chosen&#93;;</code> | Update the named state using the expression and assignment operator shown. |
| 1066 | <code>            self.best&#95;move = completed&#95;move;</code> | Update the named state using the expression and assignment operator shown. |
| 1067 | <code>            // The table&#x27;s root entry belongs to the last rank searched, so the line</code> | Source explanation: The table&#x27;s root entry belongs to the last rank searched, so the line |
| 1068 | <code>            // starts with the chosen move and follows the table from there</code> | Source explanation: starts with the chosen move and follows the table from there |
| 1069 | <code>            let child = make&#95;move(position, completed&#95;move);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1070 | <code>            let line = format!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1071 | <code>                &quot; {}{}&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1072 | <code>                move&#95;text(completed&#95;move),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1073 | <code>                self.principal&#95;variation(&amp;child, depth - 1)</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1074 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 1075 | <code>            let info = format!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1076 | <code>                &quot;info depth {depth} score cp {score} nodes {} pv{line}&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1077 | <code>                self.nodes</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1078 | <code>            );</code> | Close the preceding block, expression, call, or collection. |
| 1079 | <code>            let &#95; = writeln!(stdout, &quot;{info}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1080 | <code>            let &#95; = stdout.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1081 | <code>            // A best move that changes needs more time to settle</code> | Source explanation: A best move that changes needs more time to settle |
| 1082 | <code>            // The draw of the turn&#x27;s kind changes the choice without any new doubt</code> | Source explanation: The draw of the turn&#x27;s kind changes the choice without any new doubt |
| 1083 | <code>            let changed = previous != NO&#95;MOVE &amp;&amp; completed&#95;move != previous &amp;&amp; !decided;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1084 | <code>            // A turn with a choice keeps the time its kind planned</code> | Source explanation: A turn with a choice keeps the time its kind planned |
| 1085 | <code>            if changed &amp;&amp; !planning {</code> | Test the condition and execute this branch only when it matches. |
| 1086 | <code>                seconds = (seconds &#42; 1.5).min(longest);</code> | Update the named state using the expression and assignment operator shown. |
| 1087 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1088 | <code>            self.control.completed(depth, seconds / 2.0, score, changed);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1089 | <code>            self.control.log&#95;search(&amp;info);</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1090 | <code>            if score.abs() &gt; MATE&#95;SCORE - 100 {</code> | Test the condition and execute this branch only when it matches. |
| 1091 | <code>                break;</code> | Leave the selected loop, with a value where the expression supplies one. |
| 1092 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1093 | <code>            match depth&#95;limit {</code> | Select an arm by matching the expression against the listed patterns. |
| 1094 | <code>                Some(limit) if depth &gt;= limit =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 1095 | <code>                None if self.control.soft&#95;finished(seconds / 2.0) =&gt; break,</code> | Handle this matching pattern with the expression or block on its right. |
| 1096 | <code>                &#95; =&gt; {}</code> | Handle this matching pattern with the expression or block on its right. |
| 1097 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 1098 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 1099 | <code>        let native&#95;seconds = native&#95;started.elapsed().as&#95;secs&#95;f64();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 1100 | <code>        self.control.log&#95;search(&amp;format!(</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1101 | <code>            &quot;info string serial workers=1 nodes={} native&#95;ms={:.1} nps={:.0} hash&#95;mib={} {}&quot;,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1102 | <code>            self.nodes,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1103 | <code>            native&#95;seconds &#42; 1000.0,</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1104 | <code>            self.nodes as f64 / native&#95;seconds.max(0.000&#95;001),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1105 | <code>            self.table.size&#95;mib(),</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1106 | <code>            self.metrics</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1107 | <code>        ));</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1108 | <code>        self.control.nodes = self.nodes;</code> | Update the named state using the expression and assignment operator shown. |
| 1109 | <code>        if self.report&#95;choice &amp;&amp; !choice&#95;report.is&#95;empty() {</code> | Test the condition and execute this branch only when it matches. |
| 1110 | <code>            println!(&quot;{choice&#95;report}&quot;);</code> | Format and send text to the output destination shown. |
| 1111 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 1112 | <code>        self.excluded.clear();</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1113 | <code>        self.root&#95;first = NO&#95;MOVE;</code> | Update the named state using the expression and assignment operator shown. |
| 1114 | <code>        // Only a completed depth has ranked the moves, so an unfinished depth never</code> | Source explanation: Only a completed depth has ranked the moves, so an unfinished depth never |
| 1115 | <code>        // replaces its choice</code> | Source explanation: replaces its choice |
| 1116 | <code>        if completed&#95;move != NO&#95;MOVE {</code> | Test the condition and execute this branch only when it matches. |
| 1117 | <code>            self.best&#95;move = completed&#95;move;</code> | Update the named state using the expression and assignment operator shown. |
| 1118 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 1119 | <code>        self.best&#95;move</code> | Evaluate or continue this expression in think(); a final expression without a semicolon supplies its block&#x27;s value. |
| 1120 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 1121 | <code>}</code> | Close the preceding block, expression, call, or collection. |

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
| 55 | <code>    pub source: &amp;&#x27;static str, // Always &quot;native&quot;: this engine plays no advice</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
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
| 246 | <code>    /// only for a native search.</code> | Source explanation: only for a native search. |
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
| 312 | <code>    /// Lower the hard limit of this search. A turn that plans a short think stops</code> | Source explanation: Lower the hard limit of this search. A turn that plans a short think stops |
| 313 | <code>    /// there, in the middle of a depth if need be.</code> | Source explanation: there, in the middle of a depth if need be. |
| 314 | <code>    pub fn shorten(&amp;mut self, longest: f64) {</code> | Declare shorten(); its parameters and return type define the interface. |
| 315 | <code>        self.longest = self.longest.min(longest);</code> | Update the named state using the expression and assignment operator shown. |
| 316 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 317 | <code></code> | Blank line separating related declarations or steps. |
| 318 | <code>    pub fn elapsed(&amp;self) -&gt; f64 {</code> | Declare elapsed(); its parameters and return type define the interface. |
| 319 | <code>        if self.mode == Mode::Normal {</code> | Test the condition and execute this branch only when it matches. |
| 320 | <code>            self.started.elapsed().as&#95;secs&#95;f64()</code> | Evaluate or continue this expression in elapsed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 321 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 322 | <code>            0.0</code> | Evaluate or continue this expression in elapsed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 323 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 324 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 325 | <code></code> | Blank line separating related declarations or steps. |
| 326 | <code>    /// Record a completed depth, the soft target, the score, and whether the best</code> | Source explanation: Record a completed depth, the soft target, the score, and whether the best |
| 327 | <code>    /// move changed in this iteration.</code> | Source explanation: move changed in this iteration. |
| 328 | <code>    pub fn completed(&amp;mut self, depth: i32, soft&#95;limit: f64, score: i32, changed: bool) {</code> | Declare completed(); its parameters and return type define the interface. |
| 329 | <code>        self.completed&#95;depth = depth;</code> | Update the named state using the expression and assignment operator shown. |
| 330 | <code>        self.soft&#95;limit = soft&#95;limit;</code> | Update the named state using the expression and assignment operator shown. |
| 331 | <code>        // The shallow iterations a Lucas restart replays keep the deeper score</code> | Source explanation: The shallow iterations a Lucas restart replays keep the deeper score |
| 332 | <code>        if depth &gt;= MATURE&#95;DEPTH.max(self.score&#95;depth) {</code> | Test the condition and execute this branch only when it matches. |
| 333 | <code>            if let Some(last) = self.score</code> | Test the condition and execute this branch only when it matches. |
| 334 | <code>                &amp;&amp; last - score &gt;= SCORE&#95;DROP</code> | Evaluate or continue this expression in completed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 335 | <code>            {</code> | Evaluate or continue this expression in completed(); a final expression without a semicolon supplies its block&#x27;s value. |
| 336 | <code>                self.deteriorating = true;</code> | Update the named state using the expression and assignment operator shown. |
| 337 | <code>            }</code> | Close the preceding block, expression, call, or collection. |
| 338 | <code>            self.unstable = changed;</code> | Update the named state using the expression and assignment operator shown. |
| 339 | <code>            self.score = Some(score);</code> | Update the named state using the expression and assignment operator shown. |
| 340 | <code>            self.score&#95;depth = depth;</code> | Update the named state using the expression and assignment operator shown. |
| 341 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 342 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 343 | <code></code> | Blank line separating related declarations or steps. |
| 344 | <code>    /// Report ponder work separately from time spent on our own clock.</code> | Source explanation: Report ponder work separately from time spent on our own clock. |
| 345 | <code>    pub fn report(&amp;self) {</code> | Declare report(); its parameters and return type define the interface. |
| 346 | <code>        if !self.was&#95;ponder {</code> | Test the condition and execute this branch only when it matches. |
| 347 | <code>            return;</code> | Leave the current function with the displayed result. |
| 348 | <code>        }</code> | Close the preceding block, expression, call, or collection. |
| 349 | <code>        let end = Instant::now();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 350 | <code>        let ponder&#95;end = self.hit&#95;time.unwrap&#95;or(end);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 351 | <code>        let outcome = if self.hit&#95;time.is&#95;some() {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 352 | <code>            &quot;hit&quot;</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 353 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 354 | <code>            &quot;stopped&quot;</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 355 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 356 | <code>        let own&#95;seconds = self.hit&#95;time.map&#95;or(0.0, &#124;hit&#124; (end - hit).as&#95;secs&#95;f64());</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 357 | <code>        let ponder&#95;ms = (ponder&#95;end - self.search&#95;started).as&#95;secs&#95;f64() &#42; 1000.0;</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 358 | <code>        let hit&#95;cap&#95;ms = if self.soft&#95;limit.is&#95;finite() {</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 359 | <code>            (2.0 &#42; self.soft&#95;limit).min(self.longest / 2.0) &#42; 1000.0</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 360 | <code>        } else {</code> | Begin the alternative branch when the preceding condition did not match. |
| 361 | <code>            0.0</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 362 | <code>        };</code> | Close the preceding block, expression, call, or collection. |
| 363 | <code>        let text = format!(</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 364 | <code>            &quot;info string ponder outcome={outcome} ponder&#95;ms={ponder&#95;ms:.1} hit&#95;depth={} hit&#95;nodes={} final&#95;depth={} final&#95;nodes={} own&#95;ms={:.1} hit&#95;kind={} reinvest={} shallow&#95;hit={} deteriorating={} unstable={} hit&#95;cap&#95;ms={hit&#95;cap&#95;ms:.1}&quot;,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 365 | <code>            self.hit&#95;depth,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 366 | <code>            self.hit&#95;nodes,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 367 | <code>            self.completed&#95;depth,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 368 | <code>            self.nodes,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 369 | <code>            own&#95;seconds &#42; 1000.0,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 370 | <code>            self.hit&#95;kind,</code> | Evaluate or continue this expression in report(); a final expression without a semicolon supplies its block&#x27;s value. |
| 371 | <code>            u8::from(self.source == &quot;native&quot; &amp;&amp; self.reinvest()),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 372 | <code>            u8::from(self.hit&#95;depth &lt; SHALLOW&#95;DEPTH),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 373 | <code>            u8::from(self.deteriorating),</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 374 | <code>            u8::from(self.unstable)</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 375 | <code>        );</code> | Close the preceding block, expression, call, or collection. |
| 376 | <code>        let mut out = std::io::stdout();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 377 | <code>        let &#95; = writeln!(out, &quot;{text}&quot;);</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 378 | <code>        let &#95; = out.flush();</code> | Bind the local name or destructured fields to the expression; mut permits later reassignment. |
| 379 | <code>        diagnostics::ponder&#95;log(&amp;format!(&quot;search={} {text}&quot;, self.search&#95;id));</code> | Specify this field, argument, or element&#x27;s type or value in the enclosing declaration. |
| 380 | <code>    }</code> | Close the preceding block, expression, call, or collection. |
| 381 | <code>}</code> | Close the preceding block, expression, call, or collection. |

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

The reference covers all 14 runtime Rust modules and all 4,205 physical source lines. These are source-reference line numbers, not student typing totals. The overview's Lines of code count excludes blank and comment lines. SHA-256 identifies exact source bytes, including line endings.

| Source | SHA-256 |
| --- | --- |
| [src/attacks.rs](src/attacks.rs) | `a603a0e200d148fe4f24c53173ae0059ec52fc4080f05789fc6714355d287965` |
| [src/board.rs](src/board.rs) | `f270d32c8b7f79bc95d1487a35d6996936ee6f461f375036a5cbdcee0751f537` |
| [src/diagnostics.rs](src/diagnostics.rs) | `3e31666228aa6dd233fb48d1f1bd3ef9914a6da81892115b1951a310de949e08` |
| [src/evaluation.rs](src/evaluation.rs) | `f17631363f0026923bf69659a0d722c3a1d2accda5f30a0894cbd5406ac5905a` |
| [src/exchange.rs](src/exchange.rs) | `c1b1fe90c897dccafcf28744abb1b2d127397f0c073ea0051bf75cf76b50e892` |
| [src/main.rs](src/main.rs) | `9b02bf0b50073c29d228cd5868fc43bcd4f343005acd4f71328fc9ff2378b747` |
| [src/make_move.rs](src/make_move.rs) | `4938de91a0a73b973c936fe698821881b85f50b11e0475eecff0668379bf9957` |
| [src/move_generation.rs](src/move_generation.rs) | `f66d5bf0e3e2ad3bd248df7c47aad3f6f4c9d84f7cc569dc5a8376f5f33e7db3` |
| [src/opening_book.rs](src/opening_book.rs) | `37dbe9750c830b6a4132d199555ffe06fd63d834303ceb874866dd821e69f865` |
| [src/plans.rs](src/plans.rs) | `7b3c46c7e2ca75e6410fb731e81d204ba0354ccb16b547c395bbcfb7fe1b1734` |
| [src/search.rs](src/search.rs) | `ea17be60bedda2e3c8a1b02e9dfe7bbc95e77f22e4c63aed4f313b35146f3d45` |
| [src/search_control.rs](src/search_control.rs) | `027cd97e2b02dc01d17cc8cd4dff06188289cde8ceb92c072b64f807ab51b149` |
| [src/table_metrics.rs](src/table_metrics.rs) | `29bd32f01788a3e8a749a45f97f802cb02ebd81806bfca55b09870cbed2e4eb9` |
| [src/transposition_table.rs](src/transposition_table.rs) | `b90902d06380ffdc39b61484f3cd37b8a3ab0dae451843615aecf3c6bffab823` |
