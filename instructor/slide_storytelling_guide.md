# How David Teaches with Slides

Read this guide before outlining or revising a Remus deck. It describes how
David's 25 QIS101 decks tell a story, pace an idea, and speak to students, then
applies those habits to the workshop. The formatting rules live in
[AGENTS.md](../AGENTS.md#workshop-powerpoint-slides), which decides any
question of layout, color, builds, or wording. This guide decides what goes on
the slides and in what order.

The counts come from the text, pictures, and builds stored in the PowerPoint
files. Words inside pictures are not counted. The reading of style is an
interpretation for David to correct.

## The approach in one page

David teaches by letting students discover something. A deck poses a problem a
curious person would care about, works a tiny case by hand, shows the code that
does the same work at scale, runs it, and then asks about the result. The answer
opens the next problem. A formula or an algorithm arrives when students
already want it.

Six habits carry nearly every deck:

1. **A problem comes before its tool.** "Your scientist needs..." opens many
   labs. Students meet a goal, such as finding which of three signals from deep
   space is intelligent, before they meet the Fourier transform.
2. **One idea grows across many slides.** A hard idea gets five to twenty
   slides that change one thing at a time. The slide count is high because each
   slide asks little of the reader.
3. **The program runs, and the output matters.** One slide in five is a **Run**
   slide. The output confirms a prediction, breaks something, or raises a
   question.
4. **Failure is part of the plan.** The naive version runs first and disappoints:
   it is slow, wrong, or unstable. Students see why, and the improvement
   earns its place.
5. **People did this.** Ideas arrive with a name, a face, a date, an age, and
   often a quarrel, a lucky guess, or a mistake.
6. **Trust is earned.** "Always seek independent confirmation of your program's
   output!" A second method, a known value, or another tool checks the result.

The theme underneath is that simple rules make complicated things, and that a
student with a small program can find the simple rule. "There is a simple order
behind the chaos!" and "It is not magic" are two sides of that belief.

## What the numbers say

| Measure | QIS101, 25 decks | Remus Day 1, 4 decks |
| --- | --- | --- |
| Slides | 3,481 in all, median 135 per deck | 55 in all, 10 to 16 per deck |
| Slides holding a picture | 76% | 27%, title slides included |
| Slides with three or more bullets | 19% | 80% |
| Slides that continue the previous slide's title | 26% | 0% |
| **Run** slides | 694, about 20% | 1 |
| Typed words per slide | 27 | 45 |
| Click builds per slide | 3.3 | 2.5 |

A QIS101 deck of Sessions 3 to 25 has one to five parts, each opened by its own
topics slide. There are 60 such parts, averaging 56 slides. A part is a closer
match to one workshop period than a whole deck is.

The Remus slides hold more words than David's, not fewer. They feel terse
because each one states a finished conclusion in bullets, then the deck moves to
the next topic. The missing slides are the ones between the question and the
conclusion.

## The shape of a deck

1. **Title**, the same layout every time.
2. **Topics**, "Part 1 of 3" when there are parts. Each bullet starts with an
   active verb: consider, derive, appreciate, implement, compare.
3. **A hook**: a question, a puzzle, a story, or a surprising picture.
4. **Several labs**, each following the cycle below, each prompted by the one
   before it.
5. **"Now You Know..."**, one to four slides that restate what was learned as
   complete ideas, often with one last line of encouragement.
6. **Tasks**, usually two to five, that stretch the lesson instead of repeating
   it. Hints get their own slides.

### The lab cycle

| Step | What the slides do | Typical length |
| --- | --- | --- |
| Problem | State what is needed, and why anyone would want it | 1 to 2 slides |
| By hand | Work a small case with real numbers or a drawing | 2 to 18 slides |
| Predict | Ask what will happen, and leave the question unanswered | 1 slide |
| **Open** | Show the top or center of the program with numbered arrows | 1 slide, 3 to 15 clicks |
| **View** | Show the rest, one screenful at a time | 0 to 4 slides |
| **Run** | Show real output, with a callout on the value that matters | 1 to 3 slides |
| **Check** | Confirm the result by an independent route | 0 to 1 slide |
| **Edit**, then **Run** | Change one line and run again | 0 to 6 slides |
| Why | Explain or derive what the output showed | 1 to 10 slides |
| Next | Point to the flaw or question that starts the next lab | 1 line |

The steps bend to fit the topic. Session 9 runs the experiment first and proves
the result afterward. Session 13 repeats **Edit** and **Run** several times to
isolate one parameter each time.

## How ideas are explained

- **Start from what students can picture.** Mailboxes on a street explain list
  indexes. A farmer's fence explains the off-by-one error. A circus cannon
  explains projectile motion, first with "SPLAT!" and then with "SAFE!".
- **Step through an algorithm in pictures before showing code.** The convex hull
  in Session 15 takes 18 slides that add one line at a time. Bisection, Huffman
  trees, DNA matching, and k-means get the same treatment. Students can predict
  the next step before they see a loop.
- **Put the idea beside its code.** The equation or picture sits next to the
  line that carries it out.
- **Explain idioms when they appear.** A callout covers the shebang, the walrus
  operator, or `flush=True` at the moment students meet it.
- **Go all the way down.** David derives the formula, or explains the machine,
  rather than asking students to accept it. Difficult material stays difficult,
  but each step is small.
- **Admit limits.** A slide says when a fit gets worse, a metric is crude, a
  problem is contrived, or an idea is David's own speculation.
- **Bring examples back.** The ellipse, the ocean floor, and pi return in later
  sessions with better tools. Slides name the earlier session or slide number.

## How the story moves

- **Bad, better, best.** Session 5 is the clearest model. Card dealing goes from
  bogus to slow to fast. Prime Racer runs four times, and each result prompts
  the next idea, falling from 2.071 to 0.043 seconds.
- **Mystery, then reveal.** Session 14 shows all three deep-space signals before
  analyzing any of them. Session 11 leaves a chemical equation unsolved for
  about 20 slides until the student's own program balances it.
- **Discovery, then explanation.** The number 12 falls out of a random-number
  experiment in Session 9, and the class asks why Mother Nature would pick it.
- **Formula, then physics.** In Session 8 Rydberg's formula works and nobody
  knows why. "Formulas ≠ Physics" sets up Bohr, whose derivation gives the same
  numbers and a reason.
- **"Who cares?"** After the idea works, a slide shows where it matters: JPEG
  images, medical scanners, satellite dishes, encrypted websites.

A section often ends on a line worth repeating aloud: "Sometimes a little
complexity is worth the effort!", or "What you are taught cannot be the limit of what
you know!"

## Voice

- Plain, direct, and conversational. David writes "Where do I even start?" on a
  slide because students are thinking it.
- He speaks to students as capable people with real work to do. He expects
  effort and says so: "It is not what you know, but what you can show."
- Questions are real. Some go unanswered on the slide so that the class can
  argue: "Which method would you want to use? Why?"
- Humor is dry and brief, usually one line in a callout.
- Exclamation points mark earned surprise, often on a **Run** slide.
- "Mother Nature" sets the rules, and scientists try to find them out.
- Titles are short names for the thing at hand. One title can stay on screen
  for ten slides while the picture beneath it changes.
- Praise goes to curiosity, persistence, and checking, not to being clever.

Session 1 states these values openly. Later decks show them.

## Visuals

- The picture is usually the slide, and text supports it as a label, a callout,
  or a caption in a box. Bullets carry definitions and problem statements.
- Pictures come from actual runs, instruments, documents, and historical
  sources: a photograph of a double-slit experiment, a measured capacitor curve,
  a page of a paper with one sentence outlined.
- Consecutive slides repeat a drawing with one new element, so the change is
  the lesson.
- Portraits carry a name and dates.
- Software instructions show one click per slide with a screenshot. Session 22
  uses about 40 slides to build a first circuit in a simulator.
- Speaker notes are rare: 14 slides in all 25 decks. The slides hold the story.

## The decks, one by one

| Deck | Slides | What it does |
| --- | --- | --- |
| 1. Introducing Quantum Computing | 85 | Sets out who teaches, why the course exists, and what it asks of students. A ball-and-box metaphor charms, then shows why metaphors run out and mathematics begins |
| 2. Installing the Courseware | 33 | One action and one screenshot per slide, ending with a first program that works |
| 3. Introducing Python | 154 | Teaches the language through number stories: temperature, fence posts, Leibniz, Euler, perfect numbers |
| 4. Computational Mathematics | 154 | Proves by picture, computes by hand, then codes. Pi and *e* turn up where nobody expects them |
| 5. Algorithmic Efficiency | 79 | Bad, better, best, measured by the clock. The best single model for Remus |
| 6. Data Visualization | 173 | Treats a graph as a story and as a way to find mathematics, from ellipses to medical imaging |
| 7. Information Theory | 145 | Runs from bits to breaking codes, with an encrypted file as the mystery and RSA as the wall |
| 8. Early Quantum Mechanics | 50 | A historical detective story: strange data, a formula that works, then a reason |
| 9. Probability and Statistics | 109 | Opens with role-playing dice and asks questions on 29% of its slides, the highest share of any deck |
| 10. Numerical Analysis | 253 | A toolbox tour with a steady beat: predict, plot, prove |
| 11. Scientific Computing and Data Science | 206 | Real puzzles from DNA, chemistry, materials, and the sea floor, including a former intern's discovery |
| 12. Complex Algebra | 153 | Climbs from complex numbers to the Riemann hypothesis, and labels its closing idea as speculation |
| 13. Classical Wave Equations | 135 | Changes one parameter at a time, and tries the wrong derivative before the right one |
| 14. Fourier Analysis | 112 | The tightest single arc: a hunch, a tool, a mystery signal, real data, and the tool's limits |
| 15. Linear Algebra | 276 | Builds from arrows to eigenvectors slowly, then ends with a maze that students draw, encode, and solve |
| 16. Vector Algebra | 63 | Builds one 3D picture a line at a time until students need the cross product |
| 17. Mathematical Modeling and Machine Learning | 233 | Goes from a line through points to a neural network, asking at each stage where the formula came from |
| 18. Differential Equations | 167 | Cannon, circuit, pendulum, epidemic. Simulations fail, measured data judges, and the fix is one line |
| 19. Dynamical Systems | 128 | Steps a one-line rule into chaos, then grows a fern from 24 numbers |
| 20. Symplectic Methods | 90 | Compares methods by energy and phase. The most text-driven deck, with fewer stories |
| 21. Monte Carlo Methods | 95 | One question, the volume of a four-dimensional sphere, answered by starting with dots in a circle |
| 22. Digital Circuits | 121 | Gates, a hand-built circuit, memory, the Apollo computer, then the same gates as matrices |
| 23. Quantum Mechanics | 142 | Returns to the double slit, now with the mathematics to explain it |
| 24. Quantum Circuits | 127 | Many short **Run** slides, each changing one gate |
| 25. Quantum Algorithms | 198 | A traveler questions an Oracle, first as a riddle and then as mathematics, before a run on real hardware |

Use Session 20 as the format reference that AGENTS.md names, not as the model
for pacing. Nearly half its slides hold three or more bullets, against 19%
across all the decks. For storytelling, study Sessions 5, 8, 14, and 21, and the
maze in Session 15.

## Applying this to Remus

The workshop differs from QIS101 in three ways. Students are ages 10+, they type
most of the code themselves, and a period lasts 90 minutes. The story habits
carry over. The mathematics does not need to.

### Length

Plan 35 to 50 slides for a period with 20 to 40 minutes of typing, and more for
a period with less typing. This range is a proposal, based on the 56-slide
average for one QIS101 part. Let the story set the count: add slides by
splitting an idea into steps, never by adding topics or padding.

### What each period needs

1. **A question that the period answers.** Put it on the slide after the topics
   and return to it at the end.
2. **A position worked by hand on a board** before each file. Move one piece, or
   light up one square, per slide.
3. **A prediction** before each run or reveal.
4. **A visible result.** `board.py` prints nothing when it runs, so show the
   effect another way: a diagram, a small supplied demonstration, or a value
   the instructor displays from the finished engine.
5. **Something that goes wrong**, and the reason.
6. **A person or a moment in chess computing** that fits the idea.
7. **A recap in complete ideas**, then the question that leads to the next
   period.

Keep the introduction, code-highlight, and Type sequence from AGENTS.md. The
hand-worked position belongs between a file's introduction and its code.

### A story for Day 1

This sketch is a starting point for David's review, not an approved outline.
Check each historical fact against a source before it reaches a slide.

| Period | Question | Possible path |
| --- | --- | --- |
| 1 | How can a list of numbers be a chessboard? | Show Remus2 playing, then ask what the computer sees. Number the squares and let students find e2. Place pieces one by one until the list is a starting position. Show two identical boards where castling is legal on only one, so the board alone is not enough |
| 2 | How does a program try a move without wrecking the game? | Change the only board and lose the original, then copy it. Follow e4 through the list. Stand on the king's square and look outward one ray at a time to find the attacker |
| 3 | How many moves does White have at the start? | Students count by hand and commit to a number. Build it from pawns and knights to 20. Then show a listed move that would lose the king |
| 4 | Does it really play chess? | Resolve the pinned-knight cliffhanger. Predict the count after one move each, then run the verifier and see 20 and 400. Play Remus1, watch it blunder, and ask what it would need to know to stop |

Day 1 ends with an engine that moves its pieces legally and chooses at random.
That flaw is the hook for Day 2. Across the week, each engine can play the part that
each version of Prime Racer plays in Session 5: run it, find its weakness, and
let the weakness ask for the next idea.

### Before and after

The Day 1 Period 4 deck explains the pin on one slide with three bullets: the
knight has candidate moves, moving it exposes the king, and the test rejects
every knight move. The same content in David's manner might take six slides with
one title:

1. The position alone: White king on e1, White knight on e2, Black rook on e8.
   "Where can this knight go?"
2. The knight's candidate squares light up.
3. One knight move is played on the board.
4. The rook's line runs down the open e-file to the king.
5. "Is any knight move safe?" The slide leaves the question open.
6. The two lines of `think()` that make the move on a copy and test the king,
   with numbered arrows.

### What not to copy

- Keep every wording rule in AGENTS.md, even where an older QIS101 slide does
  something else. That covers dashes, final periods, "Remember", "Notice", and
  other signposts.
- Write in David's manner without inventing his memories. Ask him for a
  personal story, or leave a marked place for one.
- Do not imitate a catchphrase in every deck. Each works because it is rare.
- Leave college mathematics and quantum examples out unless the Day 5 science
  calls for them.

## Checklist for a new deck

- [ ] Does the deck open on a question that a chess player would want answered?
- [ ] Does each new file solve a problem that students have already met?
- [ ] Is each hard idea worked by hand before its code appears?
- [ ] Do most slides show a board, code, output, or a person?
- [ ] Do fewer than a third of the slides rely on three or more bullets?
- [ ] Can students predict something, and find out whether they were right?
- [ ] Does something fail for a reason that students can explain?
- [ ] Is each result checked against a known answer?
- [ ] Does the ending raise the next period's question?
