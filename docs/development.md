# Working on it

Running it without the game, the tests, what the tool tapped, making room, mending a run. Part of [TowerCollect](../README.md); the other pages are listed there.

## Without the game

```bash
./capture --replay out/<run>                  # the run as the log would have printed it
./capture --replay out/<run> --remote         # played to the Mac app's dashboard in about ten seconds
./capture --browse --remote                   # the runs under out/ shown to the Mac app, with no capture (the agent runs this itself)
./capture --reread out/<run>                  # read every screenshot again: reread.csv, reread.jsonl (and reread-stats.csv, reread-lists.jsonl)
./capture --ocr-file shot.png --reader auto   # read one screenshot and print it
```

`--browse` is for looking at runs: `{` `}` go to the run before and after, `[` `]` to a run's
battles, `6` has the run's totals and every run side by side, and `r` goes back to the run it
opened on. It reads a run from all its folders (see "Runs and battles"); `--replay` plays one
folder through as it was captured. `--browse <dir>` with a folder that is no run's reads the
runs in it.

`--stats-probe` prints what the driver can find on the screen as it is, and clicks nothing. `--capture-check`
takes the window's picture both ways (from the stream, and by the screenshot command) and says
whether they match and how long each takes; it clicks nothing either. Every
option is listed by `./capture --help` (`Sources/towercollect/Usage.swift`).

Environment switches, for measuring the readers: `TOWER_OCR_RAW=1` stops after the vote (no second
looks or repairs), `TOWER_OCR_READS=n` lets at most n preparations vote, `TOWER_TEMPLATES=<path>`
names another templates file, `TOWER_MATCH_DEBUG=1` says why the matcher could not cut a panel, `TOWER_DRIVE_DEBUG=1`
says how each tab switch went and how long it took, `TOWER_RECOGNISER_CPU=1` runs the text recogniser on
the CPU, and `TOWER_RECOGNISER_FAILS_AFTER=n` makes every recogniser request after the nth fail, to
try what a run does when the recogniser stops.

## Code and tests

The Swift sources are in `Sources/towercollect`, the tests in `Tests/TowerCollectTests`.

The files, one by one, and how the parts fit together are in [ARCHITECTURE.md](../ARCHITECTURE.md).

```bash
pnpm install    # the upgrade tests read the SDK's workshop table from node_modules
swift test
pnpm check      # every check there is, one after another (tools/check.sh); --no-swift leaves the Swift tests out
```

Since 2026-12-23 pnpm holds `node_modules` to the lock file before it runs a script, and installs again
where they differ (`verifyDepsBeforeRun` in `pnpm-workspace.yaml`): a worktree given a new branch keeps the
packages of its old one. `swift test` and `./capture` do not go through pnpm: there, `pnpm install` is still
yours to run.

`pnpm check` is the agent's types and tests, the app's types and tests, the push function's tests,
the version worked out from git, `./capture`'s restart loop and the tool's tests. A build at full speed has stalled a capture's text
recognition, so with one running leave the Swift tests out (`--no-swift`), and run `swift test` here
when it has ended.

GitHub runs the rest for every push to main and every pull request (`.github/workflows/check.yml`),
with the database's rules, under its emulator, and the Mac app's own side (Rust). It runs the tool's
tests only where its Mac has the Swift that `Package.swift` asks for (6.4). Where it has not, the step
"The tool's tests" is skipped with a warning and the job still passes: so it was in all six runs looked
at on 2026-12-16. Until that step is seen to run, the only full run of the Swift tests is the one here.

runs the tests that need no run's folder. (One reads `Tests/Fixtures/stats-utility.png`: the STATS
tab on its Utility section, from the survey of 2026-12-01, with everything outside the modal
blacked out. It is the only real screenshot of that section there is: sweeps keep none.) Two more read a saved run again and hold the readers and
the reading lanes to what the run recorded. They need a run's folder and an optimised build:

```bash
TOWER_FIXTURES=$PWD/out/<a --save-all run> swift test --no-parallel -c release -Xswiftc -enable-testing
```

A third measures the stored drawings against every screenshot of every run: how many glyphs the
matcher reads as recorded, how many it is unsure of, and how many it takes for another character,
with the templates as they are and with each drawing's own template held out. It writes nothing
to the runs:

```bash
TOWER_FIXTURES_ROOT=$PWD/out TOWER_ACCURACY_OUT=/tmp/glyph-accuracy swift test -c release -Xswiftc -enable-testing --filter GlyphAccuracyTests
```

On the 57 runs kept by 2026-12-01 (2.5 million Wave Info glyphs, 150 thousand STATS glyphs) no
glyph was taken for another character. Where the matcher and a run's record differed (78 values
in 2,128 panels recorded by the vote, none in 5,752 recorded by the matcher), the screenshot
showed what the matcher read each time.

`FieldAccuracyTests` measures the figures the matcher does not read: the rows beside the counts
(`statsMore`), the sweeps, the strip beside the tile, the cash, the cards and ROUND STATS. No run
keeps a picture of them, so each figure is held against what the run's own records can say of it
(`Audit.swift`): the forms the game writes, a share against Total Enemies (`3032 [1.4%]` is 3032
of the total, rounded), the sweep filmed two seconds before the screenshot, the readings either
side. It writes `report.txt`, `fields.csv` and `suspects.jsonl`:

```bash
TOWER_FIXTURES_ROOT=$PWD/out TOWER_ACCURACY_OUT=/tmp/field-accuracy swift test -c release -Xswiftc -enable-testing --filter FieldAccuracyTests
```

What it counts is a floor: a figure that is a form the game writes and that no witness contradicts
is not counted, right or wrong. On the 17 runs of 2026-12-05 to 2026-12-07 (15,646 wave rows):

| Family | Figures | Suspect | |
|---|---|---|---|
| `statsMore` | 126,068 | 3,442 (2.73%) | 2,141 no form the game writes, 1,248 rows cut by the list's edge |
| sweeps | 1,908,071 | 50 (0.003%) | |
| sweeps' Game Time | 27,258 | 211 (0.77%) | the `s` read as a 5, the zero as an O |
| strip beside the tile | 25,237 | 9 (0.04%) | |
| cards (`towerStats`) | 10,184 | 195 (1.9%) | 114 of them read by today's parser |
| ROUND STATS | 1,018 | 4 (0.4%) | |

Its second test reads the kept `-stats.png` pictures again with the reader as it is. Those are
the pictures a run could not read whole, so it is the reader on its worst pictures: of 826 rows
beside the counts on 86 of them, 25 were no form the game writes and 21 were rows cut by the
list's edge before 2026-12-07, and none of 793 after (`settledMore`: a row the edge cuts is left
out, a figure that is no form goes to `statsMoreUnread`).

A figure a person read off a kept picture goes in `out/labels.jsonl`, a line each
(`{"run", "file", "line", "path", "truth"}`), and the test says how many of them the record has
right. A run keeps the pictures for that since 2026-12-07: every 50th wave's STATS screenshot, cut
down to the list (`--keep-stats-every`), and one whose rows were not all read.

### How a message is worded

Since 2026-12-24 every message the Mac app or the phone shows is written for them where it is written, in
the tool and the agent: a command's reply (a toast), an event (the Events list), an alert, why a capture
stopped, and the lines of the agent's log and the run's log. Until then they were written for a terminal,
and the apps took out what they could (`blocks/plain.ts`). What only a terminal reads (a probe, `--replay`,
`--mend`, `--help`) names its flags as before: whoever reads it typed them.

1. **What happened, then why, then what to do**, each only where it adds something. A reply fits a toast:
   one sentence of about ninety characters, and a second only for what to do.
2. **Nothing of the command line or the disk**: no flag (`--tier`), file name, path, process id, key
   (Ctrl-C, `q`) or `./capture`. A control is called what the apps call it: Auto-restart, Game speed, Every
   wave, Stop, Start, Continue. (The run's folder is said once, in the run's log, as the run stops.)
3. **One name for a thing**, by the table below.
4. **A sentence as it is shown**: a capital first, no full stop after a single sentence, full stops between
   two. The apps add and change nothing.
5. **An alert's title is the news** ("The capture stopped", "Battle ended on Tier 7"), with no
   "TowerCollect:" before it: the phone shows the app's name beside it. Its body is the detail.
6. **What a program needs is a field, not a word.** Who started a battle is `RemoteEvent.by`; whether a
   line is said of every wave is `routine`; a line's kind is `kind`. Nothing reads a message to decide.
7. **Nothing the player could act on is left out**: what was or was not spent, ended or changed stays in
   the sentence ("Nothing was spent", "The battle was not ended").

| Say | Not |
|---|---|
| the capture | the tool, the capture tool, the script, the run's process |
| the Mac | this machine, the host |
| the game | the app (that is TowerCollect's own), the window (but for the window itself) |
| the current battle | the battle in hand |
| the next battle | the battle to come, the battle asked for |
| the main menu, the battle screen | home (but for the game's HOME button) |
| the game's own words, in its capitals: BATTLE, RETRY, HOME, GAME STATS, ROUND STATS, WAVE INFO | those words for anything not on its screen |
| card preset, Workshop preset, upgrade preset | cards preset, loadout |
| text recognition | the recogniser, OCR, Vision |
| the queue | the list of battles |
| Stop, Start, Continue, Auto-restart, Game speed, Every wave | `stopTool`, `--auto-restart`, `--speed`, `--collect full` |

A line of the run's log keeps its mark (`✓ ! ✗ ◆ ✦ ▲ ⓘ ♥ ⇩`) and its time, which the Mac app sets in
columns. Whether a line is routine (`LogLine.routine(of:)`: an upgrade bought, a card's level, the export
kept, a film of STATS) and whether it is for the terminal alone (`LogLine.terminalOnly`: which key stops
the run or carries it on, and the folder it writes to as it starts) are told from the line, so that a run recorded before reads the same. A test holds every message an
app is sent to rule 2 (`MessageWordingTests`, and `wording.test.ts` in the agent). Since 2026-12-28 what the two apps say of
their own is held to rule 3 too: `remote/app/src/wording.test.ts` reads every string and every text between tags in their sources, and fails on
the names the table keeps out. (Coins may be in hand: that is money.)

### Versions

Since 2026-12-23 nobody types a version into a file. `tools/version.sh` works it out from git, one number for the
Mac app, the Android app, the agent and the capture tool, and every build asks it:

| | What it is | Example |
|---|---|---|
| The version | The last release's tag, its last figure raised by the commits since. | `v0.2.0` and 7 commits: `0.2.7` |
| `--commit` | The commit, with `-dirty` where changes were not committed. | `a5ced3c-dirty` |
| `--code` | Android's `versionCode`: 2000 and every commit there is. | 511 commits: `2511` |

- **The apps.** `pnpm tauri build` and `pnpm tauri android build` go through `remote/app/scripts/tauri.mjs`, which hands
  Tauri the version and the code. `Cargo.toml` has to have a version, and says 0.0.0: an app that says so was built around the script.
- **The tool.** `./capture` and the agent build it, and write what it was built from beside it
  (`.build/release/towercollect.version`). The tool says that (`--version`, `run.json`, and to the agent), not what the checkout
  is at by then. One built by hand with `swift build` since the last stamp says what the checkout is at as it starts.
- **The agent** runs from the sources, and is what the checkout was as it started.

A release is a tag on main, `vX.Y.Z`, higher than what `tools/version.sh` says already (after 0.2.7, `v0.3.0`, or `v0.2.8`): a
lower one would take the version back. Android goes by the code, which goes up by itself. (Tauri's own code for 0.2.7 is
2007, and a thousand commits after 0.2.0 would have been 0.3.0's.)

```bash
tools/version.sh
git tag v0.3.0 && git push origin v0.3.0
```

A tag made on GitHub is not here until `git fetch --tags`: until then the version goes on from the tag before. Two branches with
as many commits since the tag have the same version, and the commit tells them apart; an APK from a branch with fewer
commits than the one on the phone is refused as older. With no git or no tag the version is 0.0.0.

### What the tool tapped

Every look comes in, and every tap, burst, drag and turn of the wheel goes out, by one door
(`GameIO.swift`, since 2026-12-14). Each thing sent is a line of `taps.jsonl` in the run's folder:
when, its `kind`, what it was for (`purpose`), where in the window (`across`, `down`), how many
clicks, the wave's title, and whether it was `sent`. The purposes: the ones that spend something,
end something or start a battle (`ticket`, `surrender`, `retry`, `start`, `upgrade`, `gem`,
`demon`), and the steps on the way by what they are steps of (`modal`: the Tier / Wave modal's
tile, tabs and X; `close`: a pop-up or a box closed; `info`: something opened only to be read;
`menu`: the game's menus, the main menu, a card preset, the tournament's screen; `card`: a card put
into the preset in use or taken out of it, for a Dissonant run; `panel`: the
upgrade panel's tabs and multiplier; `speed`; `list`; `survey`: the Workshop survey's). `step` is
a probe's tap.

`./capture --observe` is the run that drives the game with nothing sent: it goes through every
step, and each tap it would make is written down as not sent. The game does not answer a tap it
did not get, so it shows what the tool would do first on each screen it meets, not a battle played.
Two things it needs to be of use beside a battle (learned 2026-12-27, on a battle played by hand): `--no-setup`,
because the set-up opens the Wave Info panel, cannot, and ends the run eight seconds in; and `--no-remote`,
because with an agent running it is told to it as any capture is, which stops the agent's viewer and, when the
observer ends, sends the phone "The capture stopped". With both it reads the battle screen for as long as it is
left (the health bar, the game's export at each writing, a gem as it shows) and writes the taps it would have
made; no row of `readings.csv` comes of it, since no panel opens.

A test puts a run of screens in the game's place (`withScriptedGame`) and reads the taps back.
The screens are word lists, or kept pictures of the whole window read as a look reads them; they go
by a look at a time, or stand until something is sent, as a game answers a tap. Held this way
(`GameIOTests`): entering a tournament (by the trophy and BATTLE with a ticket in hand, a ticket
bought only at a price read the same twice, none beyond the gems allowed or from a box the tool
did not open, nothing tapped with a battle in hand); the way back (the tile tapped on the battle
screen, nothing on a screen not known, the main menu taken for the end on its second look); RETRY
(tapped on a battle's box, never on a tournament's); a battle's start (one in hand is paused and
none started, BATTLE tapped once from the main menu when a battle was asked for); and buying an
upgrade (no more clicks on the card than the visit had left, and none under the cash held).

### Making room

`./capture --prune out` (or `--prune out/<run>`) takes the pictures of complete readings out of
finished runs: a panel's picture that its row of `readings.jsonl` calls complete, and a STATS
count's that `stats.csv` calls complete, but for every fiftieth wave's. The counts' pictures are
taken only from a run made with `--save-all` (or `--keep-all`): any other kept none of complete
counts but its samples (`--keep-stats-every`), which stay (since 2026-12-16). They are most of what a
run weighs, and every figure on them is in the run's files. Everything else stays: every file
that is not a picture, the picture of any reading that was not complete or that no row names,
the peeks, perks, pop-ups and ROUND STATS, and any file `out/labels.jsonl` names. Only runs
finished seven days ago are touched (`--older-than 36h`, `--older-than 0d`: ten minutes at the
least), and `--dry-run` only says what would go. A run pruned cannot be read again whole
(`--reread`, and the tests that hold the readers to every kept picture).

A run is not begun with under 5 GB free, says so under 4, and under 2 it stops while what it has
read can still be written (`diskFull`).

### Mending a finished run

`./capture --mend out/<run>` (or `--mend out` for every run) writes the figures the witnesses
settle beside the run's own files, which are left as they are: `readings.mended.jsonl`,
`stats-sections.mended.jsonl`, `events.mended.jsonl`, and `corrections.jsonl`, a line for every
figure changed or only flagged, with what was read, the rule and the evidence. With `--dry-run`
it only prints. A run written to in the last ten minutes is left alone. Deleting the four files
undoes it.

- **certain**: no digit is changed and the text allows one reading: `5.73฿`, `2787 [1.4%]]`,
  `6h 59m 445`.
- **witnessed**: a point, a suffix or a bracket is put back and a witness picks the figure:
  `9119 [14.10]` by its share, `38192M` between the sweeps before and after, `25102M` by the
  sweep's own `351.08M`. A digit is exchanged for its lookalike only where the share and the
  sweeps both allow one reading.
- **flag**: nothing settles it. Reported, not changed.

Text alone is not enough for the second kind: made with the sweeps hidden and held against them
afterwards, 129 mends of 136 were the sweeps' figure, and the 7 that were not had a digit misread
as well (`1330 [1.270]` for 1336). On the 16 finished runs the mend left 156 of 90,648 `statsMore`
figures in no form the game writes (0.17%), from 1,376 of 91,520 (1.50%).

### Repairing a finished run

`./capture --repair out/<run>` (or `--repair out` for every run, since 2026-12-22) corrects the run's own
files, so that everything that reads them has the figures right. It does what `--mend` does, and what
that leaves because it takes the whole battle, or another file, to settle:

| Rule in `corrections.jsonl` | What it puts right |
|---|---|
| `running-total` | A total's letter read as a digit or as another letter (`62.895` for `62.89S`), by the battle's own series on both sides. |
| `outside-its-series` | A total that is a figure and stands out of its battle's rising series (`117.61N` between two of 117M): the one letter that fits, or unread. |
| `health-suffix` | A wave whose enemies' health is a thousand times under the wave before, its `Q` read as a `q`, where the table then passes its checks. |
| `checks-pass` | A wave marked incomplete whose values pass every check the reader makes today, with the battle's own Boss health perk, or, where its lists never named the perk, the run's other battles' (since 2027-01-01). |
| `health-after-end` | The next battle's health on a battle's last row, and the wave on those lines of `health.csv`. |
| `count-from-stats-csv` | A row without its count, where `stats.csv` or a `lateStats` line has a complete one between the counts either side (`statsJoined`). |
| `gap-counted` | Wave numbers that nothing counted: added to `wavesUnseenBefore`. |
| `battle-after-end`, `tournament-tier`, `bar-far-from-panel`, `left-not-ended` | A battle, a tier, a bar's wave or a battle's end that was put down wrong. |
| `unread`, `unknown-label` | What nothing settles: moved to the row's unread field, never guessed. |

No line is added or taken away, and no picture or export is touched. Every file that changes is first
copied to `repair-backup/<day>/<run>/` beside the runs, and the copy compared with it; each file is then
written whole. `corrections.jsonl` has a line for every change: the file and line, what it was, what
it is, the rule and the evidence. The files an older `--mend` left are moved to the backup, and
`summary.json` is made again. With `--dry-run` it only prints. A run written to in the last ten minutes is
left alone. Copying a run's backup over it, and deleting its `corrections.jsonl`, undoes it.
All 180-odd runs together took under three minutes, six at a time; beside a capture, run it with `taskpolicy -b`.

Every run up to 2026-12-22 was repaired that day: 8,780 lines of 130 runs. The totals at the ends of
the battles that the game's own history still had were held against it: of 96 damage figures 95 agreed,
ten of them unread before, and the other was a battle of one wave, looked at before its last hit.

### One candidate a word

The recogniser gives one candidate a word and no more (`topCandidates` returned a single one for
every one of 12,610 words of 148 kept pictures, with language correction off), so there are no
second readings to choose among. Its confidence is 1 for all but seven words in a thousand, and
the rest are nearly all words made of half a row or a drawing: such a figure is not taken
(`Word.doubted`).
