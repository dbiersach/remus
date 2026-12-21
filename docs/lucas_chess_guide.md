# Lucas Chess: Play and Watch Remus

Remus has no board window of its own. It reads moves as text and answers with text.
**Lucas Chess** is the chess app on every class laptop, and it gives Remus a board,
pieces, and clocks. Lucas Chess starts Python versions through `remusN.bat` in
their Day folders and Rust versions through `remusN.exe` under `rust_engines`.
It talks to Remus in UCI, the Universal Chess Interface: Lucas sends `position startpos moves
e2e4` and `go`, and Remus answers `bestmove c7c5`. [`uci.md`](uci.md) explains that
conversation line by line.

This guide shows four things:

1. Start Lucas Chess.
2. Find the engines in Lucas Chess.
3. Play one team game against Remus1, as each student pair does at the end of Day 1.
4. Run tournaments between the versions: Remus2 against Remus1, Remus3 against Remus2,
   and Remus4 against Remus3.

The class entries for Remus1 to Remus4 point to the Python engine folders inside
Days 1 to 4. Games exercise the student pair's own code. First run that version's
`verify_remusN.py` in VS Code and require its success line. The verifier checks
reference cases; a game checks the launcher and GUI integration for the positions
reached, and neither establishes a dependable Elo rating. Remus5 to Remus8 are
supplied Rust executables under `rust_engines`.

## Part 1: Start Lucas Chess

Click the Windows **Start** button, then **All**, and find **Lucas Chess (R)** under
the letter L. You can also double-click the Lucas Chess icon on the desktop.

Always start Lucas Chess one of these two ways. Both start it from its own folder,
and Lucas needs that folder to run engine-against-engine games.

![The Lucas Chess main window](../utils/images/lucas_chess/01_main_window.jpg)

The buttons along the top open menus. This guide uses **Play** and **Engines**.

## Part 2: Find the engines

For the workshop, the instructor follows the
[laptop preparation guide](instructor_laptop_setup.md) before Day 1. It covers
installation, first-run initialization, student cleanup, and automatic registration
of Remus1 through Remus8. Students use the prepared workspace and engine entries;
they do not download tools or run setup in class.

For home use with the completed engines, follow the [README setup steps](../README.md#setup).
Setup tells Lucas Chess where each engine program is and saves its settings. It
does not start the engines or test how they play. Open `Remus.code-workspace`, then open Lucas Chess to check the list.

**Step 1.** Click **Engines**, then **External engines**.

![The Engines menu](../utils/images/lucas_chess/02_engines_menu.jpg)

**Step 2.** The window lists Remus1 through Remus8. Click
**Close**. If you see a name, Lucas Chess knows where that engine is. You find out
whether the engine plays only when you start a game with it.
If a name is missing after setup succeeds, close Lucas Chess. In VS Code, open
`utils/install_lucas_engines.py` and press Run Python File. Expect registration
messages, then reopen Lucas Chess and check the list again. This repairs saved
engine paths without deleting student work; do not repeat student cleanup.

![The Remus engines in the list](../utils/images/lucas_chess/03_external_engines.jpg)

## Part 3: Play against Remus as a team

The student pair plays together as a team in one game against Remus. Discuss each
move and agree on it before moving a piece. Choose whether to play White or Black.

**Step 1.** Click **Play**, then **Play against an engine**.

![The Play menu](../utils/images/lucas_chess/04_play_menu.jpg)

**Step 2.** Under **Opponent**, click the wide button with the engine's name, then
choose **External engines** and **Remus1**. Under **Side you play with**, pick White
or Black for the student pair.

![Choose Remus as your opponent](../utils/images/lucas_chess/05_choose_remus.jpg)

**Step 3.** Open the **Time** tab and tick **Activate the time control**. Set **Total
minutes** to 10 and **Seconds added per move** to 0, so each side has 10 minutes for
the whole game. This is **10+0**: 10 minutes per side, with no increment. One game
can use up to 20 minutes on the clocks; allow additional time for setup.

![Turn on the clock](../utils/images/lucas_chess/06_time_control.jpg)

**Step 4.** Click **Accept**, then **Continue**. If you chose White, drag a piece
to make your first move; if you chose Black, wait for Remus to move first. Expect
Remus's move on the board and in the move list, with the clocks changing sides.
This exercises the student pair's code through the launcher and GUI for the positions
reached; it does not replace the verifier's reference checks.

![A game against Remus1](../utils/images/lucas_chess/07_playing_remus.jpg)

The screenshot shows White playing e4, Nc3, and Nf3, with Remus1 answering Nf6, g6,
and c5. These are examples, not expected test moves: Remus1 chooses randomly and
usually answers immediately. Later versions can take time to search, while Remus3
and Remus4 can answer immediately from their opening books. Move times vary with
the position and clock; an immediate reply alone does not prove a book was used.

Lucas has a tutor, and the bar under the moves shows that it is on. When the tutor
finds a better move than yours, a small menu opens beside the board. Click **Select my
move** to keep your move, or **Try again** to take it back.

To end a game early, click **Cancel** and answer **Yes**, then click **Close**.

Days 1 and 2 schedule one team game against the student pair's finished version;
Days 3 and 4 include it only if time remains. Select that day's Remus version in
Step 2 and use the same 10+0 settings. The student pair chooses White or Black
for its single game. Record whether the game was a win, draw, loss, or unfinished.
These observations do not establish a reliable strength rating.

## Part 4: Run a tournament between two versions

Lucas calls a match between engines a "tournament", even when it has only two players.
The class runs three of them, one each time a new version is finished:

| Tournament | New engine | Previous engine |
| --- | --- | --- |
| `Remus2 vs Remus1` | Remus2 | Remus1 |
| `Remus3 vs Remus2` | Remus3 | Remus2 |
| `Remus4 vs Remus3` | Remus4 | Remus3 |

Both engines must be on the list from Part 2. These steps build the first tournament,
and the same steps apply to the other two.

**Step 1.** Click **Engines**, then **Tournaments between engines** (the last line of
the menu in the picture from Part 2). Click **New**, type the name `Remus2 vs Remus1`,
and click **Accept**.

![Name the new tournament](../utils/images/lucas_chess/08_new_tournament.jpg)

**Step 2.** The **Configuration** tab opens. Lucas can stop a game early and give the
win to whichever side is far ahead. To watch every game to the end, set **Minimum
centipawns to assign winner** to `0` and **Minimum movements to assign draw** to `0`.
A centipawn is one hundredth of a pawn, so 350 centipawns means "ahead by three and a
half pawns".

![Set both adjudication boxes to 0](../utils/images/lucas_chess/09_play_to_the_end.jpg)

**Step 3.** Open the **Engines** tab and click **Import**. Choose **External
engines**, then **Remus2**. Click **Import** again, and choose **External engines**,
then **Remus1**.

![Import the engines](../utils/images/lucas_chess/10_import_remus.jpg)

**Step 4.** The tab shows two engines. Click a name to see its settings on the right.
For each Remus entry, use **Modify** and set **Opening book** to **`<None>`**,
not **`<By default>`**, so Lucas does not choose its moves from a GUI book. Saving
these settings does not test the engine; you find out how it plays when a game runs.

![Both engines in the tournament](../utils/images/lucas_chess/11_two_engines.jpg)

**Step 5.** Open the **Games queued** tab and click **New**. Set **Rounds** to 1,
**Total minutes** to 10, and **Seconds added per move** to 0, and click **Accept**. Each
engine gets 10 minutes on its clock for the whole game.

![Choose the rounds and the clock](../utils/images/lucas_chess/12_new_games.jpg)

**Step 6.** One round makes two games, so each engine plays once with White and once
with Black. The **Time** column shows 600 seconds.

![Two games wait to be played](../utils/images/lucas_chess/13_games_queued.jpg)

**Step 7.** Click **Launch workers** at the top of the window and choose **2**. A
worker is another Lucas window that plays one game at a time, so two workers play both
games of the round at once.

![Remus2 plays Remus1](../utils/images/lucas_chess/14_game_running.jpg)

Expect each worker window to show a board, clocks, and a growing move list. The
number after a move is the engine's estimate in pawns; +1.80 estimates an advantage
for White, not a proven result. Remus2 wins material in this screenshot, but the
same moves and winner are not guaranteed in another game. Remus1 reports +0.00
without evaluating the position, so its displayed score is not evidence of equality.

A game lasts up to 20 minutes, and the two games run side by side, so the round lasts
up to 20 minutes. When both games are over, the **Games finished** and **Results** tabs
of the tournament show who won. To stop early, click **Cancel** in each worker window;
the unfinished games stay in **Games queued**.

**Step 8.** Build the other two tournaments the same way when their versions are
finished, and launch two workers for each. Remus3 and Remus4 use their supplied
opening books when a legal continuation is available. The box at the bottom right
can show the engine's predicted line; it is neither a guaranteed continuation nor
proof that a particular move came from the book.

![Remus3 plays Remus2](../utils/images/lucas_chess/15_remus3_vs_remus2.jpg)

![Remus4 plays Remus3](../utils/images/lucas_chess/16_remus4_vs_remus3.jpg)

The list of tournaments keeps each one, so you can open it later to read its results.
Compare recorded wins, draws, and losses, keeping unfinished games separate. One
round illustrates play; it does not establish an Elo rating, prove one version is
stronger, or isolate an enhancement's effect. The worker windows show scores and predicted
lines but no search depth.

![The three tournaments in the list](../utils/images/lucas_chess/17_three_tournaments.jpg)

### A tournament against Stockfish 1500

This tournament follows the rounds against the previous version and the student
pair in Period 4 of Days 2 and 3. Skip it if time is short.

Lucas Chess includes Stockfish with a limited-strength setting labeled 1500 Elo. This is an opponent
setting, not a measured rating for Remus or a guaranteed result for any game. To use it as an
opponent, click **Import** in Step 3 and choose **Engines with limited elo**, then
**1500**, then **Stockfish 19 (1500)**. Click its name in the **Engines** tab, and its
ELO line reads 1500. The rest of the tournament goes the same way: one round, with 10
minutes for each side, and two workers.

### A tournament against Remus5

On Day 4 the second tournament of Period 4 plays Remus4 against Remus5, right after
Remus4 against Remus3. Remus5 implements the Remus4 algorithms in Rust, with the
same core evaluation and search, a different implementation, and a larger table.
Compare the game results; this short round does not isolate the
contribution of speed from that of the table or establish a strength difference. Click **Import** in Step 3, choose **External engines**, then
**Remus5**. The rest of the tournament goes the same way: one round, with 10
minutes for each side, and two workers.

Before importing Remus5, you can check its entry under **Engines**, **External
engines**, **Remus5**, **Modify**. Its file should end in
`rust_engines/Remus5/remus5.exe`. Click **Cancel** when finished inspecting it.
The ELO box is saved GUI metadata; zero here does not mean the engine has zero
playing strength.

![Remus5 points to the supplied Rust executable](../utils/images/lucas_chess/18_remus5_path.jpg)

## Start Remus from a set-up position

Remus2 to Remus8 and Niram can play on from any position, not only the normal start.
Load a PGN in Lucas Chess, or set up a position in its position editor, then start a
game against the engine from that position. A PGN that begins from the normal start
reaches Remus as `position startpos moves ...`. A PGN with a `[FEN]` tag, or a
position set up by hand, reaches Remus as `position fen` followed by the six FEN
fields, which Remus reads with `parse_fen()`. Remus3 and Remus4 skip their opening
book after a set-up position, because the book's lines begin at the normal start.
Remus1 plays only from the normal start.

If an error stops Remus2 to Remus8 or Niram, the engine still answers Lucas Chess
with `bestmove 0000` before it ends, so Lucas does not freeze waiting for a move.

## Lucas Chess at home

Lucas Chess is free. To use it on your own computer at home, download the installer
from the official site, [lucaschess.pythonanywhere.com/downloads](https://lucaschess.pythonanywhere.com/downloads),
and run the installer. Lucas Chess includes Stockfish,
so every tournament in Part 4 works the same way at home. Remus and its `remusN.bat`
launcher run on Windows only.

To play your own Remus at home, copy the Remus folder from your USB drive to a Windows
computer, install `uv`, and run `uv sync` once in the Remus folder, as described
in the [README setup instructions](../README.md#setup). In Lucas Chess, click **Engines**,
**External engines**, and **New**. The window that opens shows only `.exe` files, so
paste the full path of your `remusN.bat` into the **File name** box and click **Open**.
Choose the file in the student pair's own folder, for example
`Remus/Day 4 - Remus4 adds everything else/Remus4/remus4.bat`. Give the entry
a distinct name such as **My Remus4**, then click **Accept**. Expect that entry in
**External engines**. Adding the entry does not test how the engine plays. First
run `verify_remusN.py` (with your version number in place of N) in the same student engine folder and check its success line.
Then select **My Remus4** in Part 3: the moves should appear on the board, exercising
your own copy through Lucas Chess for that game.

## When something goes wrong

| What you see | What to check |
| --- | --- |
| Lucas shows an error when you add a workshop Python engine | Open `uci.py` beside the selected `remusN.bat` and press Run Python File. A load error shows a traceback naming the file and line. Successful startup waits silently for commands; it does not test chess functions. Close that run's terminal before retrying in Lucas. |
| A workshop Python engine never moves | Open `verify_remusN.py` (with your version number in place of N) in the engine folder selected by Lucas and press Run Python File. Require its success line; fix any `PROBLEM:` or traceback. Its UCI check looks for the name and handshake replies, then checks nine move histories against independent legal-reply references, including castling, en passant, promotion, checkmate, and stalemate. Remus2 to Remus4 also answer three set-up positions sent as FEN and answer `bestmove 0000` after an unreadable FEN. Terminal cases require `0000`; other cases reject it. It does not test every position or book choice. If it passes but Lucas still fails, check the saved engine path and project setup; the verifier launches `uci.py` directly and does not test `remusN.bat` or Lucas's configuration. |
| Remus5 cannot start | Confirm the entry points to `rust_engines/Remus5/remus5.exe`, not a Python launcher. The workshop Python verifier does not test this executable. Report a persistent startup error to the teacher; opening a console window alone is not a chess test. |
| **Launch workers** does nothing | Quit Lucas Chess and start it again from the Start menu or the desktop icon, then reopen the queued tournament. Launching workers should open board windows and advance the move lists. If it does not, the games have not started; this is not a failed chess result. |

## Supplied Rust engine settings

Remus5 implements the workshop Remus4 algorithms in Rust with a fixed 512 MiB
transposition table. Remus6 adds search and evaluation features, optional
root tablebase advice from solved endgame positions, and UCI pondering (searching
during the opponent's turn). Remus7 uses Lazy SMP, symmetric multiprocessing with
a shared search table. Remus8 uses YBWC, the Young Brothers Wait Concept: search
the first move before dividing the remaining moves among workers. Each executable and its guide live under `rust_engines/RemusN`.
Student pairs do not type these engines.

Remus6 to Remus8 advertise `Ponder` and `LichessTablebase`. Ponder defaults to false;
enable it in the external-engine and tournament entries when it is part of the
experiment. Tablebase advice defaults to true and can fall back to native search.
Remus7 and Remus8 default to four search threads and 512 MiB Hash for the workshop's
8 GB, four-core laptops. Student setup's registration script sets **Hash = 512**
and **Threads = 4** in their external-engine entries, replacing older values such
as 2048 and 16 while preserving other options. Running the registration script
again also reapplies these two settings; do not repeat student cleanup.
Existing tournament entries are separate: check their options and select
**Hash = 512** and **Threads = 4** there too. See each engine's guide for supported
options.

Each running engine has its own table and search threads. Two Remus7 or Remus8
processes at these settings request 1 GiB of hash memory and eight search threads
in total; Windows, Lucas Chess, and other engine data need additional memory.
When searches overlap, including pondering, their threads share the four cores.
The published Elo results used 16 threads and a 2 GiB table on the benchmark
computer, so they do not establish playing strength on the workshop laptops.

## Remus opening books

Every Remus engine uses only its supplied `opening_book.txt` for opening-book
moves. Python reads the text file; Rust embeds it when the executable is built.
A Rust book edit therefore requires rebuilding the executable. Remus1 and Remus2
have no opening book. Other versions use native search when the file supplies no
legal continuation.

For tournament engines, select **Engines**, the Remus entry, and **Modify**.
Set **Opening book** to **`<None>`**, not **`<By default>`**. This disables Lucas
Chess's external book for that engine, even if the tournament has a default book.
It does not disable the book inside Remus. The book-selection **Mode**, such as
**Proportional random**, has no effect without a Lucas-supplied book.

This setting applies to Remus5, Remus6, Remus7, and Remus8 as well as the
workshop engines. Imported tournament entries carry their saved settings, so
check **Opening book** when importing an entry. In **Play against an engine**,
leave the opponent's **Activate book** option unchecked and do not force an
opening line when Remus should choose its own opening moves.
