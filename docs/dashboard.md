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

- **Runs** (one control since 2026-12-21): the first row names the run shown, with the run before and after beside it, and opens a
  list of every run under `out/`, the newest first, each with its tier, its best wave and its coins. A dot marks the run being
  captured. `{` and `}` show the run before and after. Beside it are the battle shown, with the one before and after, what comes
  next in the queue ([remote.md](remote.md), "The queue"), Logs and Keys.
- **Header:** tier and wave, state, what the battle has earned with what is usual at this wave, and as figures under their names
  game speed, seconds per wave, waves and coins per hour of
  real time (over the last ten minutes; the coins from the Coins Earned row read with every
  count), the battle's number in a run that has had several, time running. It turns yellow, then
  red ("stalled"), when no new wave has been read for two minutes and for five, and says how far the
  readers are behind the capture when they are. Trouble (no new wave, text recognition out) has a line of its own across the
  header, with what happens next and See the log. While an earlier battle or another run is being
  shown it says which, where the capture has got to meanwhile, and that `r` goes back.
- **THIS WAVE:** three lines on the wave (the ordinary chances, lit when one changes; elites,
  fleets and boss; speed, spawn rate, skips, active enemies) and three on the run. In the Mac app the chances are one bar cut by
  them, in the enemies' colours, over each kind's name and figure, three to a line (since 2026-12-25; the bar is drawn where every
  chance was read). A fact of the run's lines goes to the next line whole, and what the tool says of why every wave is filmed or
  not stands under that switch, at the column's width, as the reasons under Upgrades and Perks do under theirs
  ([remote.md](remote.md)). The three lines on the run:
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
- **Overview** (`0`; since 2026-12-21, and what the window opens on unless another view was left chosen): is this battle fine, what does it
  earn beside what is usual, and how far is it from the best. The coins an hour by the wave, over the range that the last battles like
  it came to (up to seven; the middle one dashed, and with five or more the highest and the lowest left out; none under three), for
  the battle so far or at that wave; the wave on the way to the best of its kind, with where such battles usually end; and the
  tower's health, the least and the total (the least can stand above the total: Recovery Packages heal past it, which the card says under the pointer since 2026-12-28). It is drawn by the app from the history (`mac/Overview.tsx`), which has a point in every fifty
  waves and is read again about every five minutes, so its line says to which wave it goes.
- **Views**, in seven groups. A group's key shows its first view, and pressed again its next;
  `←` `→` go through every view in turn. In a narrow window the views of a group are a menu.

  | Key | Group | Views |
  |---|---|---|
  | `1` | Enemies | per wave; per unit of spawn rate; each type's share by wave; the mix seen against the panel's chances; the run by the hundred waves, in figures |
  | `2` | Wave Info | the ordinary chances by wave; the elites' and fleets'; one enemy's health, attack, speed and mass with the spawn rate (`,` `.` choose the enemy); the skip counters and active enemies |
  | `3` | Economy | coins; upgrades; gems |
  | `4` | Battle | every section of STATS as last read; a section between passes |
  | `5` | Cards and Perks | the cards the battle is played with; the perks taken |
  | `6` | Capture | six pages on how the reading went, and what the readers did: by glyph, by vote, learned, incomplete |
  | `7` | Run | the run's totals; its battles, one to a row; its battles side by side, in four graphs; every run there is |

  - **Coins:** the rows of STATS that are read with every count (`statsMore`: where each wave's
    film stops for Total Enemies, the rows of Killed With Effect Active above it, and now and then
    Coins Earned below it), each as written and with what it gained over the last fifty readings, beside the coins
    earned per wave. A row's section has a column of its own and is said once, at the first of its rows (since 2026-12-25). The rows are whatever the run kept (`statsMore`): none is named in the code.
    A name the sweeps of the whole list do not have is a misreading and is left out. A figure the
    game abbreviates moves in steps of its last digit, so a wave's gain is no finer than that.
  - **Upgrades:** the preset in use and why, the cash, what the list waits for, each upgrade
    bought (levels, the level reached, cash spent, the wave), and each visit with what it bought
    and how long it held the game.
  - **Gems:** gems gained, looks made and what they found, the last claims.
  - **Battle stats:** every section of the STATS list as the last pass through it read them
    (`stats-sections.jsonl`), in columns; `,` and `.` turn the pages. A row's name that most
    passes do not have is a misreading and is left out, and a figure in none of the forms the
    list writes is lit. In the Mac app every section is open from the start and they go down columns, each as tall as its
    rows (since 2026-12-25); the phone opens the first, and the others as they are tapped.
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
- **LAST WAVES, EVENTS, and the logs:** the newest waves, what changed, and the tail of `capture.log`. The first two are under the
  views, the whole width of them, and fold away; they fold by themselves where the graph would have under 260 points. The logs are a
  drawer (since 2026-12-21): `l` or Logs opens it, See the log opens it at the trouble, and Logs is marked while there is a warning
  in them not looked at. A message is one row, with its time in a column that stays as the rows are read on sideways (← → do that
  with the log in focus); Wrap has long ones go on below, clear of the times. The drawer's left edge is dragged to make it wider, up
  to the whole window (a double click goes there and back). Both are kept.
  EVENTS also has what `events.jsonl` records that is news: gems claimed, a perk taken (with the
  battle's count), a pass through STATS,
  a battle's end and what ended it. LAST WAVES has, for each wave, the wave numbers skipped
  before it, what it added in all and by type, the coins it earned, its seconds and its spawn
  rate (the chances stand for hundreds of waves at a time, and are in THIS WAVE and the Wave Info
  views; a capture under `--no-stats` has only the chances, and shows those). What a wave added has its columns only where a
  row shown has it (since 2026-12-25): a lean capture, which counts every fiftieth wave, has none. In the Mac app an event's wave
  is in a column as wide as the longest of them. A table's headings, its rows' names and a view's first line begin with a
  capital and are written out (since 2026-12-25: "Seconds", "Ranged", "Coins / hour"). It marks a stale
  panel. The log's wave lines write the chances when they change and every twenty-fifth line,
  and "chances as before" between.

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
| `0` | The Overview. |
| `1` to `7` | Choose a group of views; again for the group's next view. |
| `←` `→`, Tab | The view before and the view after. |
| `d` | Every row of a wave's table. `,` and `.` step to older and newer waves; Esc closes. |
| `,` `.` | Battle stats: the page before and after. Values by type: another enemy. Between passes: another section. Battles of the run, All runs: another row. |
| `[` `]` | The battle before and the battle after, in every view. Past the newest it is the battle in hand again. |
| `{` `}` | The run before and the run after (the first row names the one shown, and lists them all). |
| Enter | Battles of the run: open the battle picked. All runs: open the run picked. |
| `r` | Back to the capture (or the run the dashboard opened on) and its battle in hand. |
| `l` | The logs: the run's, its votes and training alone, the agent's, and shut. Esc shuts them. |
| `↑` `↓` PgUp PgDn Home End | Scroll the log panel. |
| `p` | Pause: once the step under way ends (a few seconds at most), the game is paused at x0.0 and the capture stops looking and clicking. Under `--no-stats` only the capture pauses: the tool does not set the game's speed there. A stop while paused leaves the game paused. |
| `u` | Carry on after `p`: the game is set going again at its speed, and the capture goes on from the battle screen. The time paused is left out of the wave's `waveSeconds`. |
| space, `e` | In a replay: pause, and jump to the end. |
| `q`, Ctrl-C | Stop. Press again to leave at once. (Not in the Mac app, where Stop capture asks first.) |
| `?` | The keys. |

A new wave lights the title for a moment. `--no-motion` (or `NO_COLOR`, or `TOWER_REDUCE_MOTION=1`) shows the
dashboard without any of it.
