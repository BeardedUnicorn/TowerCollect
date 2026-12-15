# The dashboard

The views of a run, as the Mac app (and the phone's Graphs) draws them. Part of [TowerCollect](../README.md); the other pages are listed there.

The dashboard is the Mac app's (see "The Mac app"): every panel, view and key below is drawn
there, in a window. Everything shown is worked out in the tool, from `CaptureModel`, and told to
the Mac agent as frames, one JSON object to a line (`DashboardProtocol.swift`;
`remote/protocol/protocol.ts` is the apps' copy); the app decides only how it is laid out. In a
terminal a capture is the log, one coloured line per wave (`--plain`, which the agent gives, says
the same).

Until 2026-12-14 a terminal drew the dashboard too, by a program of its own in Go
(`towercollect-dash`). It went when the Mac app had every view of it: one drawing of the frames to
keep, and no Go to build. What follows was written of the terminal and is as true of the window,
but for the sizes ("a terminal under 18 rows") and `--render`, which drew the views as text with
that program and is no more.

- **Runs:** the first row names every run under `out/`, the oldest first, by when it started
  ("12-05 12:13"). The run being shown is a block of the accent colour, and the run being
  captured has a dot. Where they do not all fit, the ones either side of the run shown are named
  and the rest counted (`‹ 4`, `7 ›`). `{` and `}` show the run before and after. (A terminal
  under 18 rows has no room for the row.)
- **Header:** tier and wave, state, game speed, seconds per wave, waves and coins per hour of
  real time (over the last ten minutes; the coins from the Coins Earned row read with every
  count), the battle's number in a run that has had several, time running. It turns yellow, then
  red ("stalled"), when no new wave has been read for two minutes and for five, and says how far the
  readers are behind the capture when they are. While an earlier battle or another run is being
  shown it says which, where the capture has got to meanwhile, and that `r` goes back.
- **THIS WAVE:** three lines on the wave (the ordinary chances, lit when one changes; elites,
  fleets and boss; speed, spawn rate, skips, active enemies) and three on the run:
  - `next`: when the next ad gem and export from the game fall due (every wave's STATS is filmed,
    so no sweep is waited for);
  - `waves`: how many the battle has read, how many the game skipped (with its own count from
    the last sweep), how many it showed that were not read, and the share of the run the tool has
    held the game paused;
  - `buys`: the upgrade preset, the cash, the levels bought and what the list waits for. Without
    `--upgrades` the line is `disk`: room free, and the size of the run's folder.
- **TOTAL ENEMIES:** the counts by type, each type's share, what the last wave added. A count the
  game abbreviates ("1.31M") is shown as written. It says "as of wave N" when the counts are
  behind the wave shown. On a wide terminal a last line gives the battle so far (coins and cells,
  each per hour of game time, and the game time) from the last pass through the whole STATS list.
- **Views**, in six groups. A group's key shows its first view, and pressed again its next;
  `←` `→` go through every view in turn.

  | Key | Group | Views |
  |---|---|---|
  | `1` | Enemies | per wave; per unit of spawn rate; each type's share by wave; the mix seen against the panel's chances; the run by the hundred waves, in figures |
  | `2` | Wave Info | the ordinary chances by wave; the elites' and fleets'; one enemy's health, attack, speed and mass with the spawn rate (`,` `.` choose the enemy); the skip counters and active enemies |
  | `3` | Economy | coins; upgrades; gems |
  | `4` | Battle | every section of STATS as last read; a section between passes |
  | `5` | Capture | six pages on how the reading went |
  | `6` | Run | the run's totals; its battles, one to a row; its battles side by side, in four graphs; every run there is |

  - **Coins:** the rows of STATS that are read with every count (`statsMore`: where each wave's
    film stops for Total Enemies, the rows of Killed With Effect Active above it, and now and then
    Coins Earned below it), each as written and with what it gained over the last fifty readings, beside the coins
    earned per wave. The rows are whatever the run kept (`statsMore`): none is named in the code.
    A name the sweeps of the whole list do not have is a misreading and is left out. A figure the
    game abbreviates moves in steps of its last digit, so a wave's gain is no finer than that.
  - **Upgrades:** the preset in use and why, the cash, what the list waits for, each upgrade
    bought (levels, the level reached, cash spent, the wave), and each visit with what it bought
    and how long it held the game.
  - **Gems:** gems gained, looks made and what they found, the last claims.
  - **Battle stats:** every section of the STATS list as the last pass through it read them
    (`stats-sections.jsonl`), in columns; `,` and `.` turn the pages. A row's name that most
    passes do not have is a misreading and is left out, and a figure in none of the forms the
    list writes is lit.
  - **Between passes:** one section (`,` `.` choose it) with each row as first read, at the pass
    before and now, what it gained between those two, and that gain per hour.
  - **Run totals:** what the run's battles come to: battles and how many ended, waves reached
    and read, time in battle, coins and cells with each per hour of real time, waves an hour,
    gems, upgrades; and beside it the best battle and the average by wave reached, coins, coins
    an hour, cells, time and enemies. A total says how many battles it is of where the coins or
    cells of some were never read ("1.20B (4 of 5 battles)").
  - **Battles of the run:** each battle, the newest first: its tier, waves, rows, skipped waves,
    time, enemies, coins, coins an hour, cells, gems, upgrades and how it ended. `,` and `.` pick
    a row and Enter opens that battle: every view, the panels and the header are then of it,
    until `r` (or `]` past the newest) goes back to the battle in hand. `[` and `]` do the same
    from any view.
  - **Battle by battle:** one point to a battle, in four graphs (`←` `→`): coins an hour, the
    wave reached, minutes in battle, enemies. It names the best.
  - **All runs:** every run under `out/`, the newest first, in a line of its totals: folders,
    tier, battles, best wave, waves, time, coins, coins an hour, cells, gems. `,` and `.` pick a
    run and Enter opens it (as `{` and `}` do from any view); the capture goes on meanwhile.
  - **Capture:** a strip with a cell for each wave showing how it was read (by glyph, by vote,
    incomplete, not at all, or skipped by the game or the tool), for both tabs; the seconds each wave took;
    the seconds the driver was away from STATS at WAVE INFO, against the wave's length; the
    seconds from a screenshot to its written row; the share of readings that needed the vote
    beside the drawings learned; and an account of the waves, the pauses and the disk.
- **EVENTS, LAST WAVES, LOG:** what changed, the newest waves, and the tail of `capture.log`.
  EVENTS also has what `events.jsonl` records that is news: gems claimed, a perk taken (with the
  battle's count), a pass through STATS,
  a battle's end and what ended it. LAST WAVES has, for each wave, the wave numbers skipped
  before it, what it added in all and by type, the coins it earned, its seconds and its spawn
  rate (the chances stand for hundreds of waves at a time, and are in THIS WAVE and the Wave Info
  views; a capture under `--no-stats` has only the chances, and shows those). It marks a stale
  panel. The log's wave lines write the chances when they change and every twenty-fifth line,
  and "chances as before" between. The footer counts the gems the run has gained.

A replay (`--replay`) shows all of this from the run's files, the events and passes in their
places among the waves.

**A range of waves.** In the Mac app, a drag across any graph by wave cuts every such graph of
the battle to the waves dragged over (since 2026-12-14): the view's bar then has the range's two
ends, each a field to type a wave into, and All waves; Esc, or a double-click on a graph, shows
every wave again, and so does another battle or run being shown. The graph is cut at once from the
points in hand, and the tool then draws the range with as many points as it gives a whole battle
(600), so a stretch of a long battle is seen wave by wave: the range goes to the tool with what is
asked to be shown (`DashShow.from`, `to`), and `CaptureModel.withWaves` makes the view's blocks
from that range's waves alone. The views drawn by the wave take a range (`DashView.slices`); the
battle's account, its battles and its cards do not, and the range waits for the views that do.

The views are one list (`DashView` in CaptureModel.swift), each in a group (`DashGroup`): a view
added there has its place in the tab bar, under its group's key, and in the tests.
What a view shows is said in `DashboardSnapshot.swift` as lines of text, tables and series for
charts, so a new view needs nothing new in the app.

### Runs and battles

A battle's coins, cells and times are the game's own account of it, from the best place there
is: ROUND STATS when the battle has ended, else the newest pass through the STATS list, else
the Coins Earned row read beside the counts. Per hour is of real time: over the game's Real
Time where it gave one (which counts the part before the tool joined the battle, as its coins
do), else from the battle's first row to its last.

Each battle of a run keeps its own waves, counts and passes (an ended battle only the passes
its views read: the first, the one before the last, and the last), so an earlier battle can be
looked at again. An earlier battle shown has its own upgrades, gems and pauses; the events and
the log are the run's.

A run is what one sitting made, which may be several folders. A folder joins the run before it
when
- it says so: `continues` in its `run.json` (a start after a crash, where the folder before was
  written to within five minutes), or its `continues` file (below); or
- it has a `relaunched` event one count on from that run's, for the same game, within five
  minutes of the run's last line (runs made before the folders said so); or
- its first battle is that run's last one carried on: the same tier, not ended, met part way
  (no `battleStarted` before its first row, and that row past wave 1) at a wave no lower than
  the one the last folder reached, within half an hour (`runJoinGapSeconds`), or later when the
  game's own clock (Real Time, off STATS) says the battle had begun before that run's last line:
  one battle is fought at a time, so it is the same one, and the game's coins for it are of all of
  it. That is a start by hand in the middle of a battle. Within the half hour, a capture finds this at its first wave, writes the folder's
  `continues` file, and reads the run's earlier folders into the dashboard before the wave.

Where a folder joins, its first battle is the last folder's carried on under the same test, and
the run's next battle otherwise. A folder with no rows is part of a run only where it says so
or its count does; alone it is no run.

The folders are read on another thread when the dashboard starts, each into its battles in
figures, and those are kept in `~/Library/Caches/towercollect/` until a folder's files change
(nothing is written in a finished run's folder). A run opened with `{` `}` or Enter is read
from all its folders and played into a model of its own, a few hundred waves at a time; the
capture keeps recording, and `p`, `u` and `q` are still its keys.

| Key | What it does |
|---|---|
| `1` to `6` | Choose a group of views; again for the group's next view. |
| `←` `→`, Tab | The view before and the view after. |
| `d` | Every row of a wave's table. `,` and `.` step to older and newer waves; Esc closes. |
| `,` `.` | Battle stats: the page before and after. Values by type: another enemy. Between passes: another section. Battles of the run, All runs: another row. |
| `[` `]` | The battle before and the battle after, in every view. Past the newest it is the battle in hand again. |
| `{` `}` | The run before and the run after (the first row names them). |
| Enter | Battles of the run: open the battle picked. All runs: open the run picked. |
| `r` | Back to the capture (or the run the dashboard opened on) and its battle in hand. |
| `l` | Log panel: everything, only votes and training, off. |
| `↑` `↓` PgUp PgDn Home End | Scroll the log panel. |
| `p` | Pause: once the step under way ends (a few seconds at most), the game is paused at x0.0 and the capture stops looking and clicking. Under `--no-stats` only the capture pauses: the tool does not set the game's speed there. A stop while paused leaves the game paused. |
| `u` | Carry on after `p`: the game is set going again at its speed, and the capture goes on from the battle screen. The time paused is left out of the wave's `waveSeconds`. |
| space, `e` | In a replay: pause, and jump to the end. |
| `q`, Ctrl-C | Stop. Press again to leave at once. (Not in the Mac app, where Stop tool asks first.) |
| `?` | The keys. |

A new wave lights the title for a moment, and an incomplete reading and a learned drawing their
counts in the footer. `--no-motion` (or `NO_COLOR`, or `TOWER_REDUCE_MOTION=1`) shows the
dashboard without any of it.
