# Remus

Remus4 plays chess with 654 lines of Python. It generates legal moves, scores
positions, and searches ahead with alpha-beta, which skips branches that cannot
change the best move. An opening book supplies stored opening lines. Playing
strength depends on the position, time control, and hardware.

The "Turning a Chess Engine into Science SI" workshop builds Remus one lesson
at a time in plain Python. SI stands for Super Intelligence. The supplied Rust
versions extend the same ideas.

<table>
  <tr>
    <td width="39%" valign="top">
      <a href="docs/lucas_chess_guide.md"><img src="utils/images/lucas_chess/14_game_running.jpg" alt="Remus2 plays Remus1 in Lucas Chess, with the board, both clocks, and the score of each move" width="100%"></a>
    </td>
    <td width="61%" valign="top">
      <a href="utils/mermaid/Remus2/modules.svg"><img src="utils/mermaid/Remus2/modules.svg" alt="The module call diagram of Remus2" width="100%"></a>
    </td>
  </tr>
  <tr>
    <td valign="top">Remus2 plays Remus1 in <a href="docs/lucas_chess_guide.md">Lucas Chess</a>.</td>
    <td valign="top">Inside Remus2: which function <a href="Day%202%20-%20Remus2%20searches%20ahead/Remus2/Remus2.md">calls which</a>.</td>
  </tr>
</table>

Its name reaches back more than four thousand years. Sargon of Akkad (about 2335 to
2279 BC) founded the Akkadian Empire in Mesopotamia, the first known great empire. In
1978 his name went to Sargon, a chess program by Dan and Kathe Spracklen. Written in
Z80 assembly for the Wavemate Jupiter II, Sargon won the first microcomputer chess
tournament, at the West Coast Computer Faire in 1978, with a perfect 5-0. The
Spracklens then published its complete source as a book, *Sargon: A Computer Chess
Program* (Hayden, 1978), so anyone could read a real engine and learn from it. Sargon
II, 2.5, and III followed, and Sargon III ran on the first Macintosh.

Sargon of Akkad's first son and heir was Rimush (about 2279 to 2270 BC), who held the
empire together through widespread revolts. Remus echoes Rimush: a "son of Sargon," an
heir to the small, readable chess programs whose insides lie open for learners,
rebuilt in modern Python.

## A strong chess engine in surprisingly little code

Build an opponent that can beat you. Remus starts with 189 lines of Python that
play legal chess. At 323 lines it searches ahead; at 654 lines it combines the
workshop's search and evaluation techniques with a recorded ELO estimate of 2195.
You can understand every part of an engine whose moves may be stronger than your own.

**TLOC means Total Lines of Code**: runtime code excluding blank lines, comments,
docstrings, and supplied verification programs.
The supplied data files do not have to be typed and don't represent code.

| Engine | ELO | Rank | Language | TLOC | What to explore |
| --- | ---: | --- | --- | ---: | --- |
| [Remus1](Day%201%20-%20Remus1%20plays%20legal%20chess/Remus1/Remus1.md) | 300 | Below Class D | Python | 189 | Legal moves and a random choice: the starting point |
| [Remus2](Day%202%20-%20Remus2%20searches%20ahead/Remus2/Remus2.md) | 1840 | Class A player | Python | 323 | Evaluation and alpha-beta search turn rules into decisions |
| [Remus3](Day%203%20-%20Remus3%20adds%20the%20biggest%20gains/Remus3/Remus3.md) | 2086 | Expert | Python | 508 | Remember positions, order moves, and use an opening book |
| [Remus4](Day%204%20-%20Remus4%20adds%20everything%20else/Remus4/Remus4.md) | 2195 | Expert | Python | 654 | Refine search, recognize draws, and improve endgame play |
| [Remus5](rust_engines/Remus5/remus5.md) | 2738 | Super Grandmaster | Rust | 1,857 | Run Remus4's core algorithms as compiled code with a larger table |
| [Remus6](rust_engines/Remus6/remus6.md) | 2824 | Super Grandmaster | Rust | 2,919 | Add positional terms, speed techniques, pondering, and tablebase advice |
| [Remus7](rust_engines/Remus7/remus7.md) | 3026 | Super Grandmaster | Rust | 3,338 | Use Lazy SMP (symmetric multiprocessing): search threads share a table |
| [Remus8](rust_engines/Remus8/remus8.md) | 3099 | Super Grandmaster | Rust | 3,949 | Use Young Brothers Wait Concept (YBWC): search the first move before splitting work |

ELO values estimate playing strength from benchmarks; Remus1 is a rough estimate.
Rank compares those numbers with human rating bands. These labels are not FIDE
titles or measured results against people.

Python makes the ideas approachable. Rust shows how much execution speed can add:
Remus5 retains Remus4's core algorithms and reaches a much higher benchmark rating
on one search thread. Remus7 and Remus8 explore the next step, parallel search;
their listed ratings use 16 threads and a 2 GiB table. The workshop defaults are
four search threads and a 512 MiB table for each engine on the 8 GB, four-core
laptops. The listed ratings do not measure this laptop configuration.
Speed and parallelism are central to Remus's progression, but algorithms,
evaluation, and hardware also matter. Parallelism is
not a prerequisite for the single-threaded Remus5 result.

**[Explore the full Remus version guide](docs/remus_versions.md)** for the enhancement
catalog, nodes-per-second comparisons, engine settings, and rating methods and
confidence intervals. Follow an engine link above to see how that version works.

## The workshop

The workshop is for students ages 10+ who have some coding experience and know
how to play chess. Students should understand functions, loops, and lists in a
language such as Java or Scratch, and recognize chess notation such as e4 and Nf3.
See the [workshop prerequisites](docs/workshop_syllabus.md#prerequisites).

Students work in ten student pairs over five days. Each day has four
90-minute periods. Students type Python from the period screenshots, check their
own code with the supplied verifier, and play their own engine in Lucas Chess.
On Day 5 they apply the same search ideas to science problems.

## Workspace layout

| Place | Contents |
| --- | --- |
| `Day 1 - ...` through `Day 4 - ...` | Day and period syllabuses, with one `RemusN` subfolder for that day's Python engine |
| Each `Day N - .../RemusN` | Python engine source, `RemusN.md`, `remusN.bat`, `verify_remusN.py`, and supplied data |
| `Day 5 - Solve a science problem with chess SI` | Day and period syllabuses and the two science starter programs |
| `rust_engines/Remus5` through `Remus8` | Rust source, ready-to-run Windows executables, and engine documentation |
| `docs` | Shared guides and briefs, containing only Markdown and PDF files |
| `utils` | VS Code extension installation, Lucas Chess engine registration, and other setup utilities |
| `utils/images` | Code screenshots, science figures, chess illustrations, and guide screenshots, grouped into named subfolders |
| `utils/mermaid` | Diagram sources, rendered SVGs, and manifests, grouped by engine or topic |

The [workshop syllabus](docs/workshop_syllabus.md) leads through each day.
The [version guide](docs/remus_versions.md) explains the engine progression.
Remus2 to Remus4 receive `piece_square_tables.json`; Remus3 and Remus4 also
receive `opening_book.txt`. Student pairs do not type those data files.

## Setup

Choose **one installer** for your platform. Use the regular installer to play
or develop Remus with the completed engines. Use student setup only on a fresh
classroom clone.

| Platform | Regular installation | Classroom copy only |
| --- | --- | --- |
| Windows PowerShell | `.\utils\install.ps1` | `.\utils\setup_student.ps1` |
| x86-64 Linux | `bash utils/linux/install.sh` | `bash utils/linux/setup_student.sh` |

**Student setup deletes local work.** It runs the regular installer, then removes
the Day 1 to 4 Python engine modules, including your edits, the local `.git`
folder, private materials, and both student setup scripts. It runs without a
confirmation prompt, even in a development checkout. Use a separate fresh clone.

### Prerequisites

On Windows 11, install Git, VS Code, and uv if needed. In PowerShell, run

```powershell
winget install --id Git.Git -e
winget install --id Microsoft.VisualStudioCode -e
winget install --id astral-sh.uv -e
```

Reopen PowerShell so it finds the installed commands. On x86-64 Linux, install
Git, Bash, uv, VS Code with the `code` command, and `pgrep` (Debian's `procps`).
The repository supplies compiled engines for both platforms. Linux needs Cargo
and a C toolchain only to build missing [native engines](rust_engines/linux/README.md).

Install [Lucas Chess](https://lucaschess.pythonanywhere.com/downloads) for your
platform. Use `%LOCALAPPDATA%\Programs\LucasChessR` on Windows or
`~/LucasChessR` on Linux. Open it once, complete the prompts, wait for the main
window, then **close Lucas Chess** so the installer can update its settings.

### Clone the repository

Choose a permanent location for the Remus folder. For regular installation,
you can also open a terminal in an existing copy and skip this step.

```sh
git clone https://github.com/dbiersach/remus.git Remus
cd Remus
```

### Student laptops

On a Windows student laptop, keep Lucas Chess closed. From the fresh `Remus`
folder, run **only this setup command** in PowerShell.

```powershell
.\utils\setup_student.ps1
```

Student setup calls `install.ps1` automatically. You do not need to run
`install.ps1`, `uv sync`, or either installation helper separately. Wait for
`Workshop setup complete`, then follow the
[instructor guide](docs/instructor_laptop_setup.md#6-inspect-the-classroom-workspace-and-editor)
to check the laptop. Skip the regular installation and Remus1 test below.

### Regular installation for home use or development

On Windows, run

```powershell
.\utils\install.ps1
```

On Linux, run

```bash
bash utils/linux/install.sh
```

For a different Linux installation, append `--lucas-dir "/path/to/LucasChessR"`.
For custom user data, also pass `--lucas-config-dir "/path/to/__Config__"`.

The installer sets up the workshop extensions in your VS Code profile, runs
`uv sync` to prepare Python 3.14 and dependencies in `.venv`, and registers
Remus1 through Remus8. Linux also checks the native engines' startup replies
and makes the Day folder launchers executable.

Both installers remove `ms-python.isort` if detected. After installing the
extensions, they remove Microsoft's Python Environments
(`ms-python.vscode-python-envs`) even if the Python extension installed it
automatically. Setup stops if the extension remains installed. Remus uses
the project's `.venv` with Python, Pylance, and Python Debugger.

Expect `Remus installation complete`. If a step fails, fix the reported problem
and rerun the same installer. Lucas Chess uses the engines' own opening choices.
Registration sets Remus7 and Remus8 to 512 MiB of Hash and 4 Threads, replacing
saved values for those options. Existing tournament entries are separate.

### Check the regular installation

Open the workspace and check the supplied Remus1 engine from the repository root.

```sh
code Remus.code-workspace
uv run "Day 1 - Remus1 plays legal chess/Remus1/verify_remus1.py"
```

In VS Code, open a Python file and check for the Run Python File button. The
verifier checks reference move counts and legal UCI replies. Look for
`Remus1 passes every test` and elapsed time. Resolve any `PROBLEM:` or traceback
before playing.

Reopen Lucas Chess and check **Engines > External engines** for Remus1 through
Remus8. Follow the [Lucas Chess guide](docs/lucas_chess_guide.md) to play.
If you move the repository or an entry is missing, close Lucas Chess and rerun
the regular installer. To repair only the engine paths and settings, use
`uv run utils/install_lucas_engines.py` on Windows or
`bash utils/linux/install_lucas_engines.sh` on Linux. The Linux repair command
uses `--lucas-dir` and `--config-dir` for custom paths.

## Explore and modify the engines

Start with the Remus1 source and its guide, then compare each successive version.
The Day folders include lessons and code screenshots if you want a guided
walkthrough. You can also edit the supplied code directly and try your own ideas.
Before playing a modified Python engine, run its `verify_remusN.py` in the same
folder. Use `verify_remus2.py`, `verify_remus3.py`, or `verify_remus4.py` for the
corresponding version.

| What you run | Expected result | What it checks |
| --- | --- | --- |
| A helper module such as `make_move.py` | Exits without output, or shows a traceback | Syntax, imports, and any top-level initialization; it does not call the chess functions to test them |
| `uci.py` | Waits silently for UCI commands; no board window | Startup only; close that terminal when finished |
| The day's `verify_remusN.py` | Prints actual and expected results, then `RemusN passes every test` and elapsed time; Day 4 intermediate checks name the period | Reference move counts, UCI legal replies, and version-appropriate evaluation and search checks; not every position, Elo, or Lucas configuration |
| Lucas Chess with a completed Python engine | Board moves and clocks advance | The engine and launcher operate through the GUI for that game |
| A Day 5 science program | Prints measurements and displays graphs; close each graph to continue | Exercises the completed functions; compare results with the period instructions, since printed expectations are not automatic pass/fail assertions |

`PROBLEM:` or a traceback means a verifier has not passed. Fix the named problem
and rerun it before playing that version. Short games illustrate behavior; they do
not establish a dependable Elo rating or prove correctness for all positions.

To use your modified engines on another computer, copy the project with your
source and data files, then follow the setup steps there. Let `uv sync` create
that computer's Python environment rather than copying `.venv`.

## License

[BSD 3-Clause License](LICENSE.md)

Copyright (c) 2026, David Biersach

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
