# TowerCollect

Records what The Tower shows during a battle, wave by wave, from screenshots of the game on a Mac.

TowerCollect watches a battle in The Tower – Idle Tower Defense and writes down, wave by wave, what
the game's own Wave Info modal shows: every enemy's spawn chance, health, attack, speed and mass,
the spawn rate and the skip counters. With `--stats` it also keeps the running count of every enemy
type from the STATS tab, and it can work the game while it records:

- read the whole STATS list every few minutes (`--stats-sweep`);
- claim the ad gem and the floating gem (`--gems`);
- start a battle from the main menu, and retry it when it ends (`--auto-start`, `--auto-restart`);
- buy in-run upgrades by a preset of your own (`--upgrades`).

A live terminal dashboard shows the run as it goes, and `--replay` plays a finished one back.

It reads screenshots of the game's window and clicks in it. It does not touch the game's memory,
and of the game's files it only reads the export the game writes itself (for `--upgrades`).

## What it needs

- macOS 15 or later, and a Swift 6.4 toolchain (Xcode or the command line tools).
- The game running in a window on this Mac (the iOS app, on Apple silicon).
- **Screen & System Audio Recording** permission for the terminal you run it from, always.
- **Accessibility** permission as well for `--stats` and `--reopen`, which click in the game.
- For the dashboard: Go 1.27 or later (`brew install go`). Without it a capture shows the plain log.
- For `--upgrades` and for `swift test`: Node.js 22 or later, and pnpm.

Both permissions are under System Settings > Privacy & Security.

## Install

```bash
git clone https://github.com/BeardedUnicorn/TowerCollect.git
cd TowerCollect
pnpm install    # only for --upgrades and the tests
```

## Start

```bash
./capture --stats --reader auto --save-all
```

`./capture` builds the tool and the dashboard's program when their sources have changed, then
runs the tool with the Mac kept awake.
The dashboard's first build fetches its Go libraries.

If the tool crashes, `./capture` starts it again with the same options. It carries on from the
screen the game is on (a battle in progress is set up and recorded as it is; GAME STATS gets
RETRY under `--auto-restart`), writes a new `out/<start time>`, and records a `relaunched` event
there. Three crashes inside ten minutes and it gives up. Running `.build/release/towercollect`
by hand does not start it again.

It does the same when the tool's text recognition has stopped working for a minute (see "When
readings are incomplete"): the tool writes what it has and ends itself with status 75, and
`./capture` starts it again, with `"reason": "recognition"` on the `relaunched` event. These
starts count towards the same three in ten minutes.

Start it before a battle, or during one:

- Before: it waits for the battle, pauses it the moment it appears, sets itself up, then sets the
  game speed (`--speed`, default 5.0) and records from wave 1.
- During: it pauses the battle within about two seconds and records from the wave it caught.

Without `--stats` it clicks nothing. Open the Wave Info modal yourself and run:

```bash
./capture --every-wave --reader auto
```

Stop with `q` (or Ctrl-C). Under `--stats`, holding Escape for a second in any app also stops it.
What has been screenshotted is read and written before it leaves. A `kill`, and the terminal
closing, stop it the same way.

The last lines a `--stats` run prints account for its waves: how many were written, how many wave
numbers the game never showed (its Wave Skip card), how many it showed that have no row, and how
long the tool held the game paused.

## What it writes

Everything goes to `out/<start time>/` beside this file (or to `--out`). That folder is a player's
own game and is kept out of git.

| File | What it holds |
|---|---|
| `run.json` | What the run was made with, written once at its start: `schema`, the tool's `commit`, the `arguments`, the reader, the look interval, the game speed, the window's size, the start time with its zone. |
| `readings.jsonl` | One line per wave: tier, wave, every enemy's five values as the panel wrote them, active enemies, spawn rate, the two skip counters, `complete`, which reader read it, and `stats` (the STATS counts for that wave) when there are any. Where the wave stands: `battle` (1, 2, … under `--auto-restart`) and `wavesSkippedBefore` (wave numbers the title jumped over to reach it). When its figures were taken: `statsCapturedAt` (the count's screenshot, to the millisecond) and `waveSeconds` (how long the wave showed, less any pause the tool made). And how the capture went: `tabVisitSeconds` (time away from STATS at WAVE INFO), `readerSeconds` (what the reader took), `readSeconds` (screenshot to written row, which waits for the wave to end) and `learned` (drawings learned so far). |
| `readings.csv` | The same waves as a table: the twelve chances, Basic's health, attack, speed and mass, and the counters. |
| `stats.csv` | One STATS reading per wave, the one written with the wave (complete or not): Total Enemies, the twelve types, Summoned Enemies. |
| `events.jsonl` | What happened that is not a wave's reading, one line each: the screen changed (`screen`, with `from` and `to`), a look for the ad gem (`gemLook`, `adGems`), a sweep of STATS (`statsSweep`), the battle's end (`battleEnded`), the upgrade preset chosen or changed (`upgradePreset`), a visit to the upgrade panel (`upgradeVisit`) and each upgrade bought on it (`upgradeBought`), a perk taken (`perkBar`: the `wave` it was seen at, the wave it was due at as `before`, the wave the `next` comes at, and `taken`, the battle's count so far) and, with `--perk-list`, the game's list of the battle's perks (`perks`: `active`, each with the catalog's `perk`, `index` and `pool` and the row as it was `raw`, and `new`, what the read before did not have or had with another value, then with `was`). When a battle ends on its GAME STATS box, `roundStats` has the game's own account of it: every section of the ROUND STATS panel as `sections` (Battle Report with the game and real time, coins and cells earned and per hour; Records; Damage; and the rest), with `wave`, `tier` and the kept pictures. A `statsSweep` line also has `wavesNotShown` (wave numbers the title has jumped over this battle) beside `wavesSkipped` (the game's own count), which should keep step. |
| `stats-sections.jsonl` | With `--stats-sweep`: one line per pass through the whole STATS list, every section's rows as text. |
| `capture.log` | Every line the tool said, without colour. |
| `*.png` | Screenshots. With `--save-all`, one per wave cut down to the panel, and the STATS screenshot each wave's count was read from. An incomplete reading's screenshot is always kept. `round-stats-<time>.png` (and `-2`, `-3`, …) are the screens of ROUND STATS at a battle's end. `perk-bar-<time>.png` is the top of the window as it was when a perk was seen taken, and `perks-<time>.png` the list of perks as it was read. |

A reading is `complete` only if every cell is well-formed and the panel agrees with itself: the
ordinary chances total 100, cells the panel repeats match, and the wave and counters follow on from
the reading before. A STATS reading is complete only if its type rows add up to its total.

**Which wave a count belongs to.** Under `--stats` the tool stays on the STATS tab, and the count
written for a wave is the last one read before that wave ended. So wave 4's count includes wave
4's enemies, and the difference from wave 3's count is what wave 4 added: the log writes
`+29 in W4` on wave 4's line, and the dashboard lists +29 against wave 4, with wave 4's spawn rate.
A row written this way carries `"statsAt": "end"`. Runs made before the tool worked this way read
the count as each wave began; their rows have no such mark, and a replay puts their gains on the
wave before.

A wave's row is written when the wave ends, since that is when its count is known. The dashboard
shows the wave as soon as its WAVE INFO has been read.

**How exact a count is.** The count is the last look before the title turned, so it is short of
the wave's end by up to one look: half a second under `--stats` (it was a second), of a wave of
seven to nine seconds at x5. `statsCapturedAt` and `waveSeconds` are in the row for anyone who
wants to allow for it.

**A wave number with no row.** With the Wave Skip card about one wave number in five never
appears: the game goes from wave 3 to wave 5. Those are counted (`wavesSkippedBefore` on the next
row). A gap between two rows beyond that count is a wave the game did show and the tool did not
record; the closing lines and the Capture view say how many there were.

## The dashboard

In a terminal a capture shows a live dashboard. `--plain` gives one line per wave instead, and is
what you get when the output is not a terminal.

The dashboard is a program of its own, `towercollect-dash` (`dashboard/`, in Go, on Bubble Tea).
The tool starts it, leaves it the terminal, and tells it what to draw over a socket, one JSON
object to a line (`DashboardProtocol.swift`; `dashboard/internal/proto` is the other side's
copy). Everything shown is still worked out in the tool, from `CaptureModel`; the dashboard
decides only what fits its terminal, down to 60 by 16. If it dies it is started again and told
everything once more; if it dies a second time, or was never built, the run carries on as the
plain log.

- **Header:** tier and wave, state, game speed, seconds per wave, waves and coins per hour of
  real time (over the last ten minutes; the coins from the Coins Earned row read with every
  count), the battle's number in a run that has had several, time running. It turns yellow, then
  red ("stalled"), when no new wave has been read for several wave-lengths, and says how far the
  readers are behind the capture when they are.
- **THIS WAVE:** three lines on the wave (the ordinary chances, lit when one changes; elites,
  fleets and boss; speed, spawn rate, skips, active enemies) and three on the run:
  - `next`: when the next sweep of STATS, look for the ad gem and export from the game fall due;
  - `waves`: how many the battle has read, how many the game skipped (with its own count from
    the last sweep), how many it showed that were not read, and the share of the run the tool has
    held the game paused;
  - `buys`: the upgrade preset, the cash, the levels bought and what the list waits for. Without
    `--upgrades` the line is `disk`: room free, and the size of the run's folder.
- **TOTAL ENEMIES:** the counts by type, each type's share, what the last wave added. A count the
  game abbreviates ("1.31M") is shown as written. It says "as of wave N" when the counts are
  behind the wave shown. On a wide terminal a last line gives the battle so far (coins and cells,
  each per hour of game time, and the game time) from the last pass through the whole STATS list.
- **Views**, in five groups. A group's key shows its first view, and pressed again its next;
  `←` `→` go through every view in turn.

  | Key | Group | Views |
  |---|---|---|
  | `1` | Enemies | per wave; per unit of spawn rate; each type's share by wave; the mix seen against the panel's chances; the run by the hundred waves, in figures |
  | `2` | Wave Info | the ordinary chances by wave; the elites' and fleets'; one enemy's health, attack, speed and mass with the spawn rate (`,` `.` choose the enemy); the skip counters and active enemies |
  | `3` | Economy | coins; upgrades; gems |
  | `4` | Battle | every section of STATS as last read; a section between passes; the battles of the run |
  | `5` | Capture | six pages on how the reading went |

  - **Coins:** the rows of STATS that are read with every count (the coin sources, and the orbs'
    kills), each as written and with what it gained over the last fifty readings, beside the coins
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
  - **Battles of the run:** each battle's tier, waves, rows, skipped waves, time, enemies, coins,
    gems, upgrades and how it ended. The graphs are of the battle in hand only.
  - **Capture:** a strip with a cell for each wave showing how it was read (by glyph, by vote,
    incomplete, not at all, or skipped by the game), for both tabs; the seconds each wave took;
    the seconds the driver was away from STATS at WAVE INFO, against the wave's length; the
    seconds from a screenshot to its written row; the share of readings that needed the vote
    beside the drawings learned; and an account of the waves, the pauses and the disk.
- **EVENTS, LAST WAVES, LOG:** what changed, the newest waves, and the tail of `capture.log`.
  EVENTS also has what `events.jsonl` records that is news: gems claimed, a perk taken (with the
  battle's count), a pass through STATS,
  a battle's end and what ended it. LAST WAVES has, for each wave, the wave numbers skipped
  before it, what it added in all and by type, the coins it earned, its seconds and its spawn
  rate (the chances stand for hundreds of waves at a time, and are in THIS WAVE and the Wave Info
  views; a capture without `--stats` has only the chances, and shows those). It marks a stale
  panel. The log's wave lines write the chances when they change and every twenty-fifth line,
  and "chances as before" between. The footer counts the gems the run has gained.

A replay (`--replay`) shows all of this from the run's files, the events and passes in their
places among the waves.

The views are one list (`DashView` in CaptureModel.swift), each in a group (`DashGroup`): a view
added there has its place in the tab bar, under its group's key, in `--render` and in the tests.
What a view shows is said in `DashboardSnapshot.swift` as lines of text, tables and series for
charts, so a new view needs nothing new in the dashboard's program.

| Key | What it does |
|---|---|
| `1` to `5` | Choose a group of views; again for the group's next view. |
| `←` `→`, Tab | The view before and the view after. |
| `d` | Every row of a wave's table. `,` and `.` step to older and newer waves; Esc closes. |
| `,` `.` | Battle stats: the page before and after. Values by type: another enemy. Between passes: another section. |
| `l` | Log panel: everything, only votes and training, off. |
| `↑` `↓` PgUp PgDn Home End | Scroll the log panel. |
| `p` | Pause the capture: no looking, no clicking, so you can use the game. `p` again carries on. |
| space, `e` | In a replay: pause, and jump to the end. |
| `q`, Ctrl-C | Stop. Press again to leave at once. |
| `?` | The keys. |

A new wave lights the title for a moment, and an incomplete reading and a learned drawing their
counts in the footer. `--no-motion` (or `NO_COLOR`, or `TOWER_REDUCE_MOTION=1`) shows the
dashboard without any of it.

## How it reads

`--reader` chooses:

- `match` compares each glyph with stored pictures of the game's characters
  (`glyph-templates.json`). It takes a few hundredths of a second and, when it reads a panel
  completely, has not been wrong on the screenshots it was tested on. The pictures only fit the
  window size they were cut at.
- `vote` asks the system text recogniser up to five ways and votes. About a second and a half.
- `auto` matches first and falls back to the vote. Use this.

Each tab has its own set of drawings: the Wave Info values, the title, and the STATS counts.
They are kept apart because they are different drawings: the title is white and larger, and STATS
is a lighter typeface at another size. Read against the Wave Info templates, none of the 1,115
shipped STATS drawings comes out sure (nor any Wave Info drawing against the STATS or title
templates), so one shared set would share nothing and only add look-alikes to weigh.
Within a set every row reads from the same drawings. The game sets text at fractions of a pixel,
so a character lands a pixel higher or lower from one row to the next; the matcher compares
drawings lined up on their own ink and slid a pixel either way, so what is known from one row is
read in all of them. It also goes by a glyph's place: a suffix letter can only end a value, after
its two decimals, so a digit is never weighed against a letter that looks like it (8 and B).

Under `auto` the matcher learns: a drawing it was unsure of becomes a template once the vote has
given it the same character at two sightings. A sighting is a cell of the panel, at a wave, in a
run: a second cell of the same reading counts (each cell is voted on by itself), and so does a
later wave or a later run; another look at the same cell in the same wave does not. The same
character a pixel apart is the same drawing, by the limit the matcher itself reads it at (looser
for digits and the title than for suffix letters). Learned drawings go to
`glyph-templates.learned.json` beside the templates (not in git), each with the tier and waves it
was learned at. `--no-learning` turns this off.

Drawings named once and still waiting are kept in the same file, under `pending`, so the next
run can confirm them; one not seen again for thirty days is dropped. A drawing stops waiting as
soon as the templates read it (because one like it was learned), so the count on the dashboard
is only what the matcher still cannot read. The closing summary lists which characters those are.

When a complete vote reads a drawing as one character and the matcher, closely, reads another,
nothing is learned from it: the log says so and the dashboard counts it ("disputed by a vote").
If the drawing the matcher went by was a learned one and votes contradict it at two different
waves, it is retired: taken out of use and moved to the learned file's `retired` list. A drawing
from `glyph-templates.json` is only reported.

A learned file that cannot be read, or has entries that are not drawings, is never written over:
it is kept beside the new one as `glyph-templates.learned.json.kept-<time>`.

`glyph-templates.json` need not be there. Without it, `auto` starts from whatever has been learned
(nothing, the first time), reads by vote, and learns every drawing as it goes: delete the file and
`glyph-templates.learned.json` to start afresh. Until a set has a drawing of each of the ten digits
the matcher holds every glyph to the strict limit, so it does not take a digit it has not met for
one it has.

If you resize the game window, or the matcher reads nothing, either let it learn the new size that
way or rebuild the templates from a folder of screenshots whose readings are known:

```bash
./capture --reader vote --reread out/<run>            # writes reread.jsonl beside the screenshots
./capture --build-templates out/<run>
./capture --build-stats-templates out/<run>           # the STATS tab's typeface, from stats.csv
```

Those two write a set afresh from one folder. To add what every finished run shows instead,
without taking anything out:

```bash
./capture --gather-templates out
```

It cuts the glyphs out of every run folder's screenshots, names each from that folder's readings
(only complete ones, whose screenshot is still there), and adds a drawing to `glyph-templates.json`
when the runs gave it one character, it was seen in two values or more (once is enough for the
title and for STATS), and the matcher cannot already read it. A drawing the runs gave two
characters, or that the templates closely read as another character, is listed and left out. The
learned file's drawings are written into `glyph-templates.json` as well; the learned file itself is
not changed. Set `TOWER_TEMPLATES=<a copy>` to try it on a copy first.

## What `--stats` does to the game

It pauses the game, opens the Wave Info modal, scrolls the STATS tab to Total Enemies, screenshots
WAVE INFO for the wave it is paused at, sets the speed, and then stays on STATS:

1. Every look (twice a second; `--interval` changes it) is a screenshot of STATS. Each is read.
2. The title is on both tabs. When it shows a new wave, the tool clicks WAVE INFO, screenshots the
   table once, and clicks straight back to STATS. The table does not change within a wave, so one
   screenshot is enough.
3. When the next wave begins, the last STATS screenshot of the wave that read completely is the
   count written for it, and the wave's row is written.

The time away from STATS is a click, a screenshot and a click: about 0.4 seconds a wave, measured. The price of staying on STATS is
that a wave's table is screenshotted a moment after the wave begins, not before: a wave shorter
than that moment (a second or two) would lose its WAVE INFO row. The Capture view's third graph
shows the time away against the wave's length.

- Clicks go to the game in the background: the mouse is left alone and the game window can sit
  behind other windows, but not minimised. `--click-probe` checks that this works on your system,
  and says whether any part of a click moves the game's window among the others;
  `--foreground-clicks` uses the real mouse where it does not. If the window does come forward
  during a run, the log says so and names what the script had just done.
- The speed is read only where its control is. The coins multiplier beside the Tier / Wave tile is
  written the same way ("x190.91"), and a click beside it opens the game's All Coins Bonuses
  pop-up. If that pop-up is open, however it came to be, the tool closes it by its X and goes on.
- The game's window is streamed into memory (ScreenCaptureKit), and a look is the stream's newest
  frame, which costs nothing measurable. The screenshot command it replaced took about a second a
  picture. A PNG is written only for a screenshot that is kept.
- One thread drives the game and reads nothing. Screenshots are read on two other threads (Wave
  Info, STATS) and written in wave order by a third, so a slow reading costs the game no time.
- The tabs are told apart, and a new wave seen, from the screenshot's pixels. If the tabs cannot be
  found that way, or the STATS list has been scrolled off Total Enemies, it falls back to
  recognised looks and scrolls it back.
- If the modal is closed or covered, it waits and clicks only when the modal or its tile is found
  again. If the screen shows no modal, tile or speed control for a minute, it takes the battle to
  have ended, keeps that screen as `battle-ended.png`, and stops with its totals.
- Lower `--speed` if waves go missing from `readings.jsonl`: they are ending before their WAVE INFO
  can be screenshotted.

## More of STATS

The STATS tab is one long list of sections. Total Enemies is the one the tool stays on, reads by
glyph and checks (its rows add up). Whatever other section shares the screenshot (the end of
"Killed With Effect Active", as the list is left by the set-up) is read as well and written with
the wave as `statsMore` in `readings.jsonl`, keyed `Section/Row`, as the text the tab wrote
(`"1 [4.2%]"`). These rows have no rule to be held to: they are what was read, unchecked.

Every row of the list is read as Total Enemies is: glyph by glyph against the STATS drawings,
when every glyph is known and the result is a form the list writes (a count, `1.12K`, `0.00`,
`$28.40K`, `20m 43s`, `10 [11.8%]`). What the drawings do not cover falls to the text
recogniser, which drops lone digits and reads a zero as "O".

The matcher learns the list's drawings by itself. With no rule to prove a figure right, the
proof is agreement: a figure is taught only when the recogniser was asked about it twice (on two
screenshots of a sweep, which overlap, or as the whole screenshot and the cell alone) and gave
the same text both times, that text is one of the forms above, the glyphs cut are as many as
its characters, and no glyph the matcher already knows says otherwise. A drawing taught is used
once it has been named the same at a second sighting, as everywhere else. Only a sweep made
with the game paused teaches. The drawings join the one STATS set; Total Enemies is still held
to its total, and a learned drawing that complete readings contradict twice is retired.

`--stats-sweep 5` goes further: every five minutes it scrolls through the whole list, reads every
section, writes one line to `stats-sections.jsonl`, and scrolls back to Total Enemies. No section
or row name is built in, so one the game adds is picked up. A sweep is about a minute and a half of
scrolling, so the game is paused for it (the modal is closed, the speed set to zero, and the
same again to carry on): no wave goes by unread. Its length is in the line, as `seconds`. A
sweep due within a minute of a visit to the upgrade panel is made under that visit's pause.

`./capture --stats-survey` makes one such pass on its own, keeps each screenshot as
`survey-NN.png`, and prints the sections and rows it found, with how each figure was read.
`./capture --learn-survey out/<run>` reads those kept screenshots again and learns from them,
without the game.

## Gems

`--gems` (with `--stats`) claims the ad gem. The modal covers the button, so the tool has to leave
STATS to see it. It does so only when one is due by the game's own rule (a new one roughly every
ten minutes of play, sixty a day): at the first chance after starting, then ten minutes after each
claim. A look that finds no button is made again after one minute, then two, four, eight and ten.

A look closes the modal, clicks `CLAIM` at the window's left edge if it is there (again while it
stays, for gems stacked by the Vault's upgrade), and opens STATS again. The gem counter is read
before and after: a claim it bears out is `"confirmed": true` in `events.jsonl`. Every look's
screenshot is kept as `peek-<time>.png`. The button is only clicked during a battle: the same tile
on the main menu is left alone. It assumes the No Ads purchase: a click claims at once. Without it a click starts an
advert, which the tool does not know how to sit through.

The floating gem (the block that circles the tower) is taken on the same look. It is found by
its pixels: a square frame with a purple glow and a white gem inside, on the circle it travels
round the tower. It moves, so it is found twice a moment apart and tapped where it will be when
the tap lands, up to three times; the gem counter rising by two is the check (`floatingGem` in
`events.jsonl`). It is looked for from wave 10: at the first chance, since one may be waiting,
and after a tap by the game's rule (thirty minutes and four hundred waves; eleven minutes for a
new battle's first). A look that finds none is made again as the ad gem's is.

`./capture --find-gem <picture or folder>` says where the detector finds the gem in kept
pictures, and `./capture --battle-watch` takes a picture of the game every two seconds without
clicking. The detector's sizes are fractions of the window, measured at one window size
(1284 pixels wide); it has not been tried at another.

## Starting battles

`--auto-start` (with `--stats`): if the game is at its main menu when the tool starts, it clicks
the BATTLE button, and the battle is paused and set up as one started by hand is. The battle is
the one the menu has selected, unless `--tier 11` names another: the tool then clicks the
Difficulty panel's arrows until the menu shows that tier, and only then BATTLE. If the tier will
not come up (it is not unlocked) the run ends with no battle started. With a battle already
running `--tier` does nothing, and says so. RETRY repeats the tier of the battle that ended.

`--auto-restart`: when a battle ends on its GAME STATS box, the tool keeps that screen
(`battle-ended-<time>.png`), clicks RETRY, sets the new battle up and carries on in the same
folder. A new battle's waves start again from 1 in `readings.jsonl`; `events.jsonl` has a
`battleEnded` line (wave, tier, what killed the tower) and a `battleStarted` line between them.
The run then only ends when it is stopped, or after `--hours`. If a new battle's set-up cannot
be done (the speed control cannot be found, say) the run ends with a message, as at the start.

## Buying upgrades

`--upgrades auto` (with `--stats`) spends the battle's cash on in-run upgrades, by a preset in
`upgrade-presets.json` beside this file: a player's own, kept out of git.
`upgrade-presets.example.json` shows the form. There is one preset per card preset, by its name,
and `auto` takes the one named like the card preset in use (`--upgrades Farm` names one). A card
preset with no upgrade preset (DATA, say) buys nothing.

**Which preset.** The game's export names its card presets and says which is in use
(`PresetName`, `CurrentPreset`). Under `auto` the upgrade preset is the one of that name, or one
that lists the name under `"cardPresets"` (so one preset can serve several card presets); names
are compared without their case or the spaces around them, and two presets may not answer to the
same card preset. The choice is made when the tool starts, at each new battle, and each time the
export is rewritten; every change is said in the log and recorded (`upgradePreset`), with the
reason. A battle's first choice goes by the export written before it: if that export is more than
six minutes old (the game writes one every five while it runs) the card preset is not known, and
the set-up's buying waits for the next export. `./capture --upgrades-plan` lists every card
preset with the upgrade preset it would be bought by, and the export's age.

A preset named on the command line that is not in the file ends the run before it starts, and so
does a key the tool does not know (`"fromwave"` for `"fromWave"`), in a preset or an entry. Keys
that start with `_`, and `notes` and `why`, are yours.

A preset is a list in priority order: an upgrade (as the Workshop names it) and the in-run level
to take it to, or `max`, and if wanted the wave it waits for. On each visit the entries are bought
in order, each as far as it wants. The first that the cash does not cover is bought as far as the
cash goes, and the list stops there: what comes after waits until it is met. `keepCash` is never
spent (Project Funding goes by the cash held).

**Levels.** The panel shows no levels, so they come from the game's own export, `tool_export.json`
in its container under `~/Library/Containers` (or where `TOWER_TOOL_EXPORT` says). The game
rewrites it every five minutes, in a battle too, with every stat's in-run level, the workshop
levels, the cash and the card preset in use. The tool only reads it. To those levels it adds what
it has bought since, and on the panel it checks each card's price against them (below).

**Free upgrades.** They land every wave on any upgrade not yet at its highest. The export says how
many each stat has had this battle, so the tool knows each stat's rate: levels it is expected to
get free within the preset's `freeHorizonWaves` are not bought.

**Prices.** At the x1 multiplier a card's price is one level's. It goes by the levels the stat has
gained in this battle, free or bought, not by its level: Damage at Workshop 805 costs $10 for its
first in-run level, the workshop table's first row. So a card's price says how many levels the
stat has gained, which is how a free level since the last export is seen. The prices come from
TheTowerSDK's npm package: `./capture` writes `in-run-upgrades.json` from it with
`in-run-upgrades.ts` (`pnpm upgrades` does the same by hand), which needs node and this folder's
packages (`pnpm install`). The table is written again after each `pnpm install`.

**A visit.** When the export is rewritten with this battle's levels and its cash buys something of
the preset, the modal is closed, the game paused (as for a sweep of STATS, so no wave goes by
unread), the multiplier set to x1, and each upgrade's card found on its tab (the list is dragged
in the margin left of the cards). Taps come in bursts, and after each the card is read again: the
levels bought are how far its price has moved on. Far into a battle one more level does not move
the price as it is written (two neighbouring levels are both "$1.31M"), so the cash is read too:
what it fell by says how many levels a burst bought. At most `--upgrade-taps` (300) taps a visit, so
the game is not held paused for long; what is left waits for the next. Then the game's speed is
set again and the modal opened on STATS. A battle caught at its start, or begun by RETRY, also
buys once at the set-up with its starting cash. `events.jsonl` has an `upgradeVisit` line for each
visit and an `upgradeBought` line for each upgrade, with the cash before and after.

```bash
./capture --upgrades-plan                 # the levels the export gives, and what would be bought now
./capture --upgrades-probe                # the panel as the tool reads it, tab by tab; buys nothing
./capture --upgrades-read out/<run>/peek-<time>.png
```

## Perks

A battle earns a perk every so many waves, and with the Auto Pick Perks lab the game takes it
itself, with no choice shown that a screenshot could catch. What the screen always shows is the
bar at its top, "806 / 858": the wave, and the wave the next perk comes at. It can be read behind
the modal, so under `--stats` the tool reads it once a wave (one small read, no click). When its
second number moves, a perk was taken: `events.jsonl` gets a `perkBar` line, the log a line, and
the dashboard's EVENTS the same with the battle's count ("perk 7 taken"). A new number is believed
once it has been read twice, and only on the wave the modal's title shows. A battle met part way
(the tool started after wave 10) gets a `perkBar` line with `"start": true` for where its bar
stood, counts what it sees from there (`"fromStart": false`), and with `--perk-list` has its list
read at once, so the perks it took before the tool started are recorded too. The bar also says how far apart perks are, which the
Perk Wave Requirement perk changes.

Which perk it was is only in the game's list of the battle's perks: a tap on the bar opens a
"Perks" panel with one row for each perk the battle has, seven and a half rows at a time. A perk
taken more than once is still one row, with the value it has come to ("x2.18 max health",
"Orbs +2"), so the list has no count: a perk taken again shows as its value changing.
The rows stand newest first: a perk taken, or taken again, goes to the top. The panel opens where
it was last left.

`--perk-list` (with `--stats`) reads it. After each perk the modal is closed and the game paused,
the bar tapped, the list dragged to its top and read, the panel closed by its X, the speed set
again and STATS opened. When the list has been read before in the battle, the top screen is
enough: what it shows new or changed is the perk just taken (`new` in the `perks` line, with `was`
for a value that changed). The first read of a battle, a read whose top screen shows nothing new,
and the read from the PERKS button when the battle ends go through every screen. A battle the tool
met part way is read in full at once. Each read is a `perks` line with `active` in the list's
order and a kept picture of each screen read. The names are matched to TheTowerSDK's catalog
(`perks.json`, written by `./capture` with `perks.ts`; `pnpm perks` does the same by hand): the
nearest name by its letters, so a misread letter does not make a new perk, with the row as it was
read kept as `raw`. Text that is no perk of the catalog is kept as read, with `"unmatched": true`.
The tool taps the bar or the button, drags the list and taps the X; never a perk, and never the
panel's Auto Pick Perks box.

**Who took a perk.** The panel's Auto Pick Perks box is read with the list (never tapped): its
tick is green. Each `perks` line has `"autoPick": true|false`, and each perk under `new` has
`"by": "auto"` or `"by": "player"` from it: with the box ticked the game takes a perk itself as
it is earned, with it clear the perk waits for the player. It is the box as it stood when the
list was read, so for a battle met part way it speaks for the perks taken before the tool was
watching only if the box was not changed meanwhile. A ticked box was read from the game's
pictures of 2026-12-03 and 2026-12-04; a clear box has not been seen yet, and is told by there
being no green in it. Without `--perk-list` the panel is not opened, and `perkBar` lines do not
say who took the perk.

The panel is a pop-up the tool knows (see Screens), so one left open is closed like any other.
`--perk-list` is asked for, and not on with `--stats`, because it pauses the game for a few
seconds at every perk. It was run against the game on 2026-12-03 (a battle met part way: five
screens, 21 perks) and on 2026-12-04 (perks at waves 192, 300 and 450, each read from the top
screen right after it was taken, and the list read again at GAME STATS). If the tap opens nothing that names
a perk, or the panel will not close, the tool says so, keeps the picture, and does not open it
again that run.

```bash
./capture --perks-probe                   # open the list once, print what it shows, close it
./capture --perks-read out/<run>/peek-<time>.png    # the bar and the perks a kept picture shows
./capture --perks-read out/<run>          # the bar of each whole-window picture, and the perks they add up to
```

## Round stats

When a battle ends on its GAME STATS box, the tool (under `--stats`) taps MORE STATS, which opens
ROUND STATS: the game's account of the whole battle, in the same kind of list as the STATS tab.
The list is dragged to its top and read to its end, each screen kept as a picture, the panel
closed by its X, and everything written as one `roundStats` line of `events.jsonl`. The battle is
over, so nothing is paused or missed for it; with `--auto-restart`, RETRY is clicked afterwards as
before. The panel is a pop-up the tool knows, so one left open is closed before RETRY is looked
for. If MORE STATS opens something else, or the panel will not close, the tool says so and does
not try again that run.

Labels repeat between sections ("Death Wave" stands under eight headings), so a row whose heading
has scrolled off its screen keeps the heading it had on the screen before: the screens overlap. A
figure under the panel's copy button is taken from the next screen, where the row stands higher.
The text recogniser drops short numbers in this list ("0", "3", "11"): such a figure is spelled
from its glyphs by the drawings the STATS list is read with, and failing that a lone "0" or "1" is
told from its pixels (a ring, a narrow stroke). A figure nothing could read is written as "".

This ran against the game on 2026-12-03 and 2026-12-04, at the end of a Tier 12 and a Tier 11
battle: 13 screens each, closed by the X. Read again from the pictures they kept, each list is 145
rows in 16 sections with every figure read. `--round-stats-read <picture>` prints the rows a kept picture shows, and
`--round-stats-read <run folder>` the whole list from a run's `round-stats-*.png`.

## A battle lost behind the modal

When the tower dies with the modal open, the GAME STATS box comes up *under* the modal: the
background goes a little darker and the modal goes on showing the last wave. So when the title
has shown one wave for three waves' worth of time (21 seconds at x5; never less than 20), the
tool closes the modal and looks. If the battle has ended it stops, or restarts with
`--auto-restart`, and keeps the screenshot that showed the modal as
`ended-under-modal-<time>.png`. If the battle is still on (the game is paused, or running slower
than `--speed`) it opens the modal again and waits twice as long before the next such look, up
to five minutes.

## Screens

Each look that is not one of the modal's two tabs is given a name: the battle screen, a known
pop-up over it (All Coins Bonuses, Perks, Round Stats: closed by its X), the main menu, or unknown. The main menu on two looks running ends the run at
once; a screen with no name is kept as `unknown-<time>.png` (once for each) and nothing is clicked
on it. A minute of nothing known still ends the run, as before.

## Without the game

```bash
./capture --replay out/<run>                  # the dashboard, played through in about ten seconds
./capture --replay out/<run> --plain          # the run as the log would have printed it
./capture --replay out/<run> --render 120x34  # each view drawn once as text, for checking a layout
./capture --reread out/<run>                  # read every screenshot again: reread.csv, reread.jsonl
./capture --ocr-file shot.png --reader auto   # read one screenshot and print it
```

`--stats-probe` prints what `--stats` can find on the screen as it is, and clicks nothing. `--capture-check`
takes the window's picture both ways (from the stream, and by the screenshot command) and says
whether they match and how long each takes; it clicks nothing either. Every
option is listed in the header of `Sources/towercollect/main.swift`.

Environment switches, for measuring the readers: `TOWER_OCR_RAW=1` stops after the vote (no second
looks or repairs), `TOWER_OCR_READS=n` lets at most n preparations vote, `TOWER_TEMPLATES=<path>`
names another templates file, `TOWER_MATCH_DEBUG=1` says why the matcher could not cut a panel, `TOWER_DRIVE_DEBUG=1`
says how each tab switch went and how long it took, `TOWER_RECOGNISER_CPU=1` runs the text recogniser on
the CPU, and `TOWER_RECOGNISER_FAILS_AFTER=n` makes every recogniser request after the nth fail, to
try what a run does when the recogniser stops.

## When readings are incomplete

- **Every reading incomplete on some tier or account:** an enemy-specific lab or battle condition
  can make cells differ that the checks expect to match. `--no-cross-checks` turns those off;
  `--no-sequence-checks` is for a battle condition where a skip counter can fall.
- **`stale` is `yes` in the CSV:** the panel's wave is behind the wave in the battle's header, so
  the panel is not updating while open. Use `--reopen` (see `--where`).
- **The matcher passes everything to the vote:** the window size has changed. Rebuild the templates.
- **STATS incomplete for a stretch:** look at the kept `-stats.png` files and `stats.csv`; the type
  rows did not add up to the total.
- **`✗ text recognition is failing`:** the system's text recogniser stopped answering, and it does
  not come back for as long as the process lives. Seen on 2026-11-30, 2026-12-01 and 2026-12-02.
  On the last two, a Debug build of the tool (a `--ocr-file` or a probe, run from another
  checkout) had been started beside the run. The recogniser's model is compiled into a
  cache named after the process (`~/Library/Caches/<name>/com.apple.e5rt.e5bundlecache`), and a
  different binary of the same name compiles it again (a minute or two, measured). When it is
  done, a recogniser already running from the old one fails for good. This was reproduced:
  a release `--reread` failed 77 seconds after a Debug `--ocr-file` started; two copies of one
  build do not do it. So a capture now goes by the name `towercollect-live`, with a cache
  of its own: the one-off modes keep the program's name and cannot reach it (also reproduced: the
  live capture read on through the same rebuild). Its first start compiles that cache, about a
  minute of "Getting ready", and later starts take seconds. If the recogniser fails all the same:
  - Wave Info is still read (the matcher needs no recogniser).
  - STATS is read by glyph from where its rows were the last time the recogniser read them
    (the driver keeps the list where it was). The log says "STATS is read by glyph from where its
    rows last were", and `readings.jsonl` has `"statsReader": "layout"`. The other sections on
    the screenshot (`statsMore`) are not read.
  - Gem looks, upgrade visits and sweeps wait: they need the recogniser to find what they look for.
  - After a minute, a run that `./capture` started ends itself and is started again (see "Start").
    A run started by hand says so once and carries on as above.
  The kept `-stats.png` of any wave that went unread can be read again with `--reread`.

## Code and tests

The Swift sources are in `Sources/towercollect`, the tests in `Tests/TowerCollectTests`.

| File | What is in it |
|---|---|
| `main.swift` | The option list, and the call that starts the program. |
| `Options.swift` | Options and their parsing. |
| `State.swift` | The program's state, in six groups, each with its owner written on it. |
| `GameWindow.swift` | Finding the window, screenshotting it, clicks. |
| `VoteReader.swift` | The text recogniser, the vote, and the checks and repairs on a reading. |
| `GlyphMatcher.swift` | The glyph matcher and its templates. |
| `GlyphLearner.swift` | What the matcher learns from the vote, and the learned file. |
| `StatsReader.swift` | The STATS tab. |
| `GameDriver.swift` | Working the game for `--stats`. |
| `Upgrades.swift` | `--upgrades`: the export, each stat's level, presets, and what to buy. |
| `UpgradePanel.swift` | `--upgrades`: the upgrade panel read and worked, and its probes. |
| `RoundStats.swift` | ROUND STATS at a battle's end. |
| `Perks.swift` | Perks: the catalog and its matcher, the bar that says when one was taken, the list that names them. |
| `Pipeline.swift` | The reading lanes and what they hand to the writer. |
| `Records.swift` | CSV and JSONL lines; one row per wave, in order. |
| `Run.swift` | The modes and the capture loops. |
| `Output.swift`, `CaptureModel.swift`, `DashboardData.swift` | The log, and what the dashboard shows. |
| `DashboardProtocol.swift`, `DashboardSnapshot.swift`, `DashboardLink.swift` | What the dashboard's program is told, and the line to it. |
| `Replay.swift` | A finished run read back for `--replay`. |
| `dashboard/` | The dashboard's program, in Go: `go test ./...` there runs its tests. |
| `capture` (beside `Package.swift`) | Builds the tool and the dashboard, writes the upgrade table and the perk catalog, keeps the Mac awake, and starts the tool again after a crash. |
| `in-run-upgrades.ts` | Writes the in-run upgrade table from TheTowerSDK. |
| `perks.ts` | Writes the perk catalog from TheTowerSDK. |

```bash
pnpm install    # the upgrade tests read the SDK's workshop table from node_modules
swift test
```

runs the tests that need no screenshot. Two more read a saved run again and hold the readers and
the reading lanes to what the run recorded. They need a run's folder and an optimised build:

```bash
TOWER_FIXTURES=$PWD/out/<a --stats --save-all run> swift test --no-parallel -c release -Xswiftc -enable-testing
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

## TowerCollect and TheTowerSDK

TowerCollect is a companion to [TheTowerSDK](https://github.com/BeardedUnicorn/TheTowerSDK), a
TypeScript SDK of The Tower's game data and save files. It uses the SDK in one place: the in-run
upgrade table (each upgrade's name, tab, highest level and cash prices) comes from the published
[`@beardedunicorn/thetowersdk`](https://www.npmjs.com/package/@beardedunicorn/thetowersdk) package,
so a price corrected in the SDK reaches the tool with the next `pnpm install`. In the other
direction, the SDK's Wave Info test fixtures (tiers 1 to 12) were read with TowerCollect.

## Privacy

Everything the tool writes stays on your Mac, in `out/` beside this file: screenshots and readings
of your own game. `.gitignore` keeps them out of git, with the drawings learned from your runs, your
upgrade presets and the generated upgrade table. The tool makes no network requests (the first
`swift build` and `pnpm install` fetch their packages).

## License

MIT. See [LICENSE](LICENSE).
