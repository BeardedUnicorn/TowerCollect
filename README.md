# TowerCollect

Records what The Tower shows during a battle, wave by wave, from screenshots of the game on a Mac.

TowerCollect watches a battle in The Tower – Idle Tower Defense and writes down, wave by wave, what
the game's own Wave Info modal shows: every enemy's spawn chance, health, attack, speed and mass,
the spawn rate and the skip counters. It also keeps the running count of every enemy type from the
STATS tab, and it works the game while it records (all of it on unless a `--no-…` switch says not):

- film the whole STATS list every wave, Utility and the survival sections with it;
- claim the ad gem and the floating gem (`--gems`);
- start a battle from the main menu, and retry it when it ends (`--auto-start`, `--auto-restart`);
- record a tournament's heat, which it has in place of perks (`--perk-list`);
- record each time Second Wind and Demon Mode fire, and once Second Wind has, tap Demon Mode when
  the tower's health falls under half, or where bosses come every 9 waves at the wave before the
  next boss (`--demon-on-second-wind`);
- buy in-run upgrades by a preset of your own (`--upgrades`).

The Mac app shows the run as it goes on a dashboard, with every run before it, and starts and
steers it; an Android companion app does so from a phone
([The Mac app, and the remote](#the-mac-app-and-the-remote-an-android-companion)). In a terminal a
run is a log, a coloured line a wave.

It reads screenshots of the game's window and clicks in it. It does not touch the game's memory,
and of the game's files it only reads the export the game writes itself (for `--upgrades`).

## What it needs

- macOS 15 or later, and a Swift 6.4 toolchain (Xcode or the command line tools).
- The game running in a window on this Mac (the iOS app, on Apple silicon).
- **Screen & System Audio Recording** permission for the terminal you run it from, always.
- **Accessibility** permission as well, because the tool clicks in the game (not needed under
  `--no-stats`, unless `--reopen` is given).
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
./capture
```

That is the whole run: everything is collected and done unless told otherwise (since
2026-12-05). It is what `./capture --stats --perk-list --upgrades auto --gems
--demon-on-second-wind` was. Driving the game is the default, so `--stats` is refused since
2026-12-06. Each part has its switch:

| Switch | Leaves out |
|---|---|
| `--no-stats` | the whole of the driving below: the tool clicks nothing, and reads WAVE INFO as you leave it open |
| `--no-perk-list` | reading the game's list of perks after each perk |
| `--no-upgrades` | buying upgrades (without the presets or the in-run table it goes on without buying, and says so) |
| `--no-gems` | taking the ad gem and floating gems |
| `--no-demon` | tapping Demon Mode after Second Wind |
| `--no-health-trace` | writing every change of the health bar (it is then written once a wave) |
| `--no-tower-stats-pass` | filming the upgrade panel's three tabs at a battle's set-up |

How much of each battle is filmed is its own switch (see "How much is filmed"): `--collect auto`
(the default) films every wave of a tier that is not yet well recorded and goes lean on one that is;
`--collect full`, or `--every-wave`, films every wave whatever; `--collect lean` films only what the
run decides by, and a whole film every `--sample-every` waves (50).

A one-off mode (`--replay`, `--perks-read`, `--stats-survey`, the probes and the like) does only
what it says.

`./capture` builds the tool when its sources have changed, then runs it with the Mac kept awake.

If the tool crashes, `./capture` starts it again with the same options. It carries on from the
screen the game is on (a battle in progress is set up and recorded as it is; GAME STATS gets
RETRY under `--auto-restart`), writes a new `out/<start time>`, and records a `relaunched` event
there. Three crashes inside ten minutes and it gives up. Running `.build/release/towercollect`
by hand does not start it again.

What the options asked to be done once is not done again by such a start (since 2026-12-14). The
battle in hand is never ended for the one asked for (`--start-when now` is for the first start).
A tournament the run had entered is not entered again and no ticket is bought; where the tool
cannot tell what the run had done, it takes it that the tournament was entered. A battle the run
had started itself is the one `--tier` or `--dissonant` asked for, and none is queued after it.

The folders of one sitting are one run to the dashboard: a start after a crash carries on the
run the folder before it was of, and so does a start by hand in the middle of a battle (see
"Runs and battles").

It does the same when the tool's text recognition has stopped working for a minute, or at once
when a request to it has not come back for 15 seconds, or when it has begun to fail three times
within two minutes though it answered in between (see "When readings are incomplete"): the
tool writes what it has and ends itself with status 75, and `./capture` starts it again, with
`"reason": "recognition"` on the `relaunched` event. For this it never gives up (since
2026-12-14; until then these starts counted towards the three in ten minutes, and a farm stood
for hours on 2026-12-10 and -13 with nobody to start it). It waits longer before each start while
the outage lasts (2 s, 30 s, 2 minutes, then 5 minutes each time; a tool that read for ten minutes
begins the waits again), and the start after an outage reads on the CPU
(`TOWER_RECOGNISER_CPU=1`), which is where a new process's recogniser answered on 2026-12-13. The
phone is told once that text recognition is out and once that the tool reads again, not at each
start. `tools/capture-loop-test.sh` runs the loop against a stand-in for the tool.

With `TOWER_RECOGNISER_WORKER=1` the recogniser is asked from a process of its own
(`RecogniserWorker.swift`, since 2026-12-14): this same program started with
`--recogniser-worker`, sent each picture and answering its words. A request not answered in twelve
seconds ends that process, and the next request starts another, so the run goes on in the same
folder with its set-up as it was, where ending the tool for `./capture` cost a median 95 seconds
without a row. It reads the same words as the tool's own process on the kept pictures. It is off
unless asked for: each request sends the picture down a pipe, and whether that costs anything a
wave is to be read from a live run's `timings.json` first. Nor is it known whether a new worker
reads during the kind of outage a whole new process did not cure; when it does not, the run ends
for `./capture` as before.

Before a run drives the game it looks once at what it stands on (since 2026-12-14, a `startCheck`
event). Under 5 GB free on the disk it writes to, or a recogniser that does not answer a first
request, and it does not begin: nothing is tapped, and it says why (started by `./capture`, a
recogniser that does not answer ends it with status 75, to be started again when the script has
waited). A window of another size than the readers' drawings were made at (642 × 951 points), or
a game on another build than the last run recorded, is said in the log and to the phone, and the
run goes on: a new build may have changed nothing the tool reads, and only the first battle shows.

A tool that hangs does not exit, so `./capture` has nothing to start again: that is the agent's
to see (since 2026-12-14). The tool says every ten seconds that it is going (a `beat` on the line
to the agent), with how long since its capture thread last showed it was, which it does at every
wait and every look. The agent takes a capture to have stopped answering when no beat has come
for half a minute, or when they come and the capture thread has not moved for three minutes while
the run says it is capturing. It says so once, on the phone and in its log. After five minutes of
it, a capture the agent started is asked to stop, ended if it does not hear, and started again
with what it was started with, told that it is a start again (`"reason": "stalled"`), so that it
does not repeat what its options asked for once. A capture started in a terminal is said, and left
to its player. A tool older than this sends no beat and is not watched.

A game whose window is gone (quit, or minimised) is looked for twice a second; after ten minutes
without it the run ends with a `windowGone` event. A folder a start makes and writes nothing into
(a probe, a start that finds no game) is taken away again when the tool ends.

`./capture --help` prints the option list. An option given with the switch that leaves it out
(`--gems --no-gems`) is refused, and so is `--dry-run` without `--mend` or `--fold-names`.

Start it before a battle, or during one:

- Before: it waits for the battle, pauses it the moment it appears, sets itself up, then sets the
  game speed (`--speed`, default 5.0) and records from wave 1.
- During: it pauses the battle within about two seconds and records from the wave it caught.

With `--no-stats` it clicks nothing. Open the Wave Info modal yourself and run:

```bash
./capture --no-stats --every-wave --reader auto
```

Stop with `q` (or Ctrl-C). When the tool drives the game, holding Escape for a second in any app also stops it.
What has been screenshotted is read and written before it leaves. A `kill`, and the terminal
closing, stop it the same way.

When the tool has driven the game, the last lines it prints account for its waves: how many were written, how many wave
numbers the game never showed (its Wave Skip card), how many the tool passed over (see "What the
tool does to the game"), how many the game showed that have no row, and how long the tool held the game paused.

## What it writes

Everything goes to `out/<start time>/` beside this file (or to `--out`). That folder is a player's
own game and is kept out of git.

| File | What it holds |
|---|---|
| `run.json` | What the run was made with, written once at its start: `schema`, the tool's `commit`, the `arguments`, the reader, the look interval, the game speed, the window's size, the start time with its zone, and the game's build (`gameVersion`, from its export), and `sdkVersion`, the TheTowerSDK the catalogs it names things by were written from. A start after a crash adds `relaunch` (`count`, `reason`) and, when the folder before it was written to within five minutes, `continues`: that folder's name, the run this one carries on. |
| `continues` | Only in a folder started by hand in the middle of a battle the folder before it was in: that folder's name, written at the first wave, when the wave showed it (see "Runs and battles"). |
| `readings.jsonl` | One line per wave: tier, wave, every enemy's five values as the panel wrote them, active enemies, spawn rate, the two skip counters, `complete`, which reader read it, and `stats` (the STATS counts for that wave) when there are any, with `statsMore` (the other rows on that screenshot, under the game's own names; `statsMoreRaw` says which were changed, see "Names"). Where the wave stands: `battle` (1, 2, … under `--auto-restart`: a wave lower than the row before's begins the next; where the driver counts another, the one events, sweeps and export copies say, the row has it as `driverBattle` and the log says so) and `wavesSkippedBefore` (wave numbers the title jumped over to reach it, seen as it happened) or `wavesUnseenBefore` (wave numbers that went by while the tool was away from the title: skipped, or played unseen), and `wavesPassedOver` (waves after it the tool let by, which the row covers too: see "A wave number with no row"). When its figures were taken: `statsCapturedAt` (the count's screenshot, to the millisecond) and `waveSeconds` (how long the wave showed, less any pause the tool made). What the battle was: `tournament: true` in a tournament, with `heatBarWave` (the first number on the bar above the modal, which there is the heat's and not the wave: it is not held to the panel, and no row is called stale by it), `gameSpeed`, the speed the game's control last showed, and `coinMultiplier`, the coin multiplier the battle screen showed at the battle's set-up (see "The coin multiplier and All Coins Bonuses"). The tower's damage and regeneration as the battle screen showed them on the wave's look with the modal closed: `towerStrip` (`damage`, `regen`, each with its value, and `capturedAt`; see "The tower's stats"). And how the capture went: `tabVisitSeconds` (time away from STATS at WAVE INFO), `readerSeconds` (what the reader took), `readSeconds` (screenshot to written row, which waits for the wave to end) and `learned` (drawings learned so far). A count that was read after its wave's row had been written is a line of its own, `"kind": "lateStats"`, with the `battle`, `tier` and `wave` of its row and the row's `stats` fields; one with `"confirmedBy": "roundStats"` is a battle's last count that did not read completely and that the game's ROUND STATS gave the same Total Enemies for. A row whose wave was under way when the run stopped has `"statsAt": "stop"`: its count is part of the wave. |
| `readings.csv` | The same waves as a table: the twelve chances, Basic's health, attack, speed and mass, the counters, and `battle` last. |
| `stats.csv` | One STATS reading per wave, the one written with the wave (complete or not): Total Enemies, the twelve types, Summoned Enemies, and `battle` last. |
| `utility.csv` | Unless `--no-stats`, one line per wave the Utility section was read for (the wave's row in `readings.jsonl` also has `counts`: the Counts section's Second Wind and Demon Mode, read on the same screenshot): `RecoveryPackages`, `FreeAttackUpgrade`, `FreeDefenseUpgrade`, `FreeUtilityUpgrade`, `EnemyAttackLevelsSkipped`, `EnemyHealthLevelsSkipped` (running counts for the battle, as written), with `complete`, `reader` and `suspect`. The same goes into the wave's row of `readings.jsonl` as `utility` (an object keyed by the game's row names), `utilityCapturedAt` (to the millisecond), `utilityReader` (`glyph` or `vote`), `utilityComplete`, `utilitySuspect` (counts left out, and why) and `utilitySkipsDiffer` (see "Utility, every wave"). A run made before 2026-12-05, when Utility was a visit away from Total Enemies, also has `utilityVisitSeconds` (how long the list was away for it) and `utilityOverran` (the wave turned meanwhile). It is a file of its own because these counts have their own screenshot and time; `stats.csv` stays one Total Enemies reading a line. |
| `survival.csv` | Unless `--no-stats`, one line per wave the survival sections were read for (see "The survival rows, every wave"): Damage Taken (`Tower`, `Wall`), Bonus Health Gained (`From Death Wave`), Health Regenerated (`Lifesteal`, `Tower Health Regen`, `Wall Health Regen`, `Recovery Packages`) and Damage Blocked (its eight layers; The Dome is there from game build 1320), running totals for the battle as written, each column named `Section.Row`, with `complete`, `reader` and `suspect`. The same goes into the wave's row of `readings.jsonl` as `survival` (keyed `Section/Row`), `survivalCapturedAt`, `survivalReader`, `survivalComplete` and `survivalSuspect`. (In a run made before 2026-12-05, a wave whose visit left the survival leg out for want of time has `survivalSkipped`.) |
| `events.jsonl` | What happened that is not a wave's reading, one line each: the screen changed (`screen`, with `from` and `to`), a look for the ad gem (`gemLook`, `adGems`), each wave's film of the whole STATS list (`statsSweep`), the battle's end (`battleEnded`: `by` the box it ended on, GAME STATS or TOURNAMENT STATS, the `wave`, `tier` and `killedBy`, and on a tournament's box its `league`, `rank`, `coinsEarned` and `adCoinsEarned`, or `rankShown: false` when the box still said "currently at rank: ..."; a rank that a look after ROUND STATS finds is a `tournamentRank` line of its own), the upgrade preset chosen or changed (`upgradePreset`), a visit to the upgrade panel (`upgradeVisit`) and each upgrade bought on it (`upgradeBought`), what the game's export said of the battle (`gameExport`, every five minutes under `--upgrades`: the perks picked, the game's own count of waves skipped, every stat's level, its clocks), a look behind the modal at a wave that stood (`stallCheck`, with the speed it saw and whether it set it; until 2026-12-05), a Mac that slept (`slept`), an upgrade's info pop-up read (`upgradeInfo`: its `level`, `maxLevel`, the `wave`, the OTHER DETAILS rows as `details`, each figure with the recogniser's lookalikes put right ("x5,47" is x5.47, "xб.16" x6.16), a row whose figure is still none a card writes in `detailsMisread` as read, and `why` it was opened: "before buying", "found open", or "survey" for the schedule and `--info-survey`; see "Buying upgrades"), a perk taken (`perkBar`: the `wave` it was seen at, the wave it was due at as `before`, the wave the `next` comes at, and `taken`, the battle's count so far) and, with `--perk-list`, the game's list of the battle's perks (`perks`: `active`, each with the catalog's `perk`, `index` and `pool` and the row as it was `raw`; `new`, what the read before did not have or had with another value, then with `was`, and `by`, `auto` or `player`; and `autoPick`, the panel's box). In a tournament (see "Tournaments"): `tournament` once, when the battle is known to be one (its `tier`, "5+", and what showed it, `by`); `heatBar` for each step of the heat (the wave the `next` step comes at, and the one `before`); and with `--perk-list`, `tournamentHeat`, the heat modal as it was read (`heat`, each condition's `name`, `level` and `text`; `overheat`, each `name`, `wave` and `text`; `changed`, the conditions new since the last read or at another level, with `was`). Each time Second Wind or Demon Mode fires (see "Second Wind and Demon Mode"): `secondWind` and `demonMode`, with the battle's `count`, the `wave` of the reading that first showed it and the wave of the one before (`since`), `beforeWatching` for one the battle's first reading already showed, and for Demon Mode `byTool`; and with `--demon-on-second-wind`, `demonModeArmed` (Second Wind seen, the health watched from then), `demonModeTap` (each tap of the button, or the watch giving up, with how it showed before and after, the `reason`, the `health` read and `waitedSeconds`), `demonModeWaiting` (due, and the button disabled) and `demonModeOff` (the card preset in use lacks a card). When a battle ends on its GAME STATS box, `roundStats` has the game's own account of it: every section of the ROUND STATS panel as `sections` (Battle Report with the game and real time, coins and cells earned and per hour; Records; Damage; and the rest), with `wave`, `tier` and the kept pictures. A figure there that the recogniser read with its letter as a digit (`542.789` for `542.78q`: three decimals, which the panel never writes) is spelled from its glyphs instead; one the drawings cannot spell is left unread (`""`) and listed in `misread` with the text as read, since a letter guessed wrong is a figure a thousand times off. Every line says its `battle`. A `statsSweep` or `upgradeVisit` line has `pausedSeconds`, the part of its `seconds` the game stood paused for. A pause of yours (`p` to `u` on the dashboard) is `playerPause`: its `seconds`, whether the game was `paused` (then `pausedSeconds` too) and whether its speed was set again (`speedSet`). A `statsSweep` line's `rows` counts the rows under the game's own names (144 when the list is whole); `rowsRead` counts them as the recogniser wrote them, a misread name twice; and `missing` names the rows of the list the sweep lacks (in its line of `stats-sections.jsonl` too). A `statsSweep` line also has `wavesNotShown` (wave numbers the title has jumped over this battle, seen as it happened) and `wavesUnseen` (those that went by while the tool was away) beside `wavesSkipped` (the game's own count): the game's lies between the first and the two together. The tool's two are as of `wavesCountedTo`, the title it saw when the sweep was made, and the game's as of `sweepWave`, the sweep's own title, which can be a wave or two on. A visit to the upgrade panel made because the cash at the top left buys something is `upgradeVisit` with `why` "cash". Until 2026-12-05, `--health-trace` marked each window's start and end with `healthTrace`, and `survivalOff` said the survival rows were given up. The tower's stats as the upgrade cards showed them: `towerStats` (`why`: "set-up", "visit", "export", "battle end" or "stop"; `stats`, each upgrade by name with its `value` as written, its `number` and `unit`, `level` with `levelBy`, `counted`, `maxed`, `tab`, `wave` and `at`; see "The tower's stats"). At each battle's set-up, `coinBonuses` has the All Coins Bonuses pop-up as it was read, and a coin multiplier that changes later in the battle is a `coinMultiplierChanged` line (see "The coin multiplier and All Coins Bonuses"). |
| `cash.csv` | Unless `--no-stats`: the cash and the coins at the top left of the screen, one line for every reading of them (see "The cash and the coins"): when, tier and wave, each as the game wrote it and as a number, how it was read (`crop` or `look`), and why a figure was set aside if it was. The wave's row in `readings.jsonl` has `cash`: the cash and coins at the wave's last reading (`cash`, `cashValue`, `coins`, `coinsValue`, `capturedAt`), `looks`, `setAside`, and `coinsGained` since the row before in the same battle. |
| `summary.json` | Every run: each battle of the folder in the figures a coach plans by, worked out from the files here the same way each time (`Summary.swift`). Written at each battle's end (after ROUND STATS, a rank found later, or the next battle's start), every ten minutes of a battle (at background priority, off the driver), and when the run stops; whole or not at all. It has `schema` (1), the run's `commit`, `gameVersion`, `startedAt`, `continues`, and `battles`, one entry each: `tier`, `tournament` (with `league` and `heat`), `firstWave`, `lastWaveRead`, `wavesRead`, `wavesPassedOver`, `metPartWay`, `collect`, `end` (`wave`, `killedBy`, `by`, `league`, `rank`, `playerEnded`), `report` (the Battle Report from ROUND STATS, else the last pass through STATS, with times in seconds and figures as numbers, and its `source`), `realGameSpeed` (from the export's clocks), `gameBuild`, `cash` (earned, and per real minute over the battle and between the last two exports), `waveSkip` (the game's own count), `coinBonus`, `deathWaveHealth`, `enemiesPerWave`, `towerStats` (the cards as the battle showed them), `perks`, `survival`, `cardPreset`, `upgradePreset`, `gems`, `upgrades` (levels and cash by stat), `secondWind`, `demonMode`, `gameSpeedRaised`, a `curve` (a point every 100 waves: time, cash, coins, maximum health, enemies, the skip counters, free upgrades) and `warnings` (what was not read). The names are those of the tower-pro-coach skill's `towercollect_runs.py --json`. A battle carried over several folders is a piece in each, and the first piece's folder is named by the next's `continues`. `./capture --summary-json out/<run>` (or `--summary-json out`, every run) writes it for a run made before, without the game. |
| `timings.json` | Every run: how long each part of the capture took (each label with its `count`, `seconds` in all, `meanMs` and `longestMs`), so runs can be set beside each other. See "How long things take". |
| `health.csv` | Unless `--no-stats`: the tower's health bar, one line for every look that showed it (see "The tower's health"): when, tier and wave, current and max as the game wrote them and as numbers, which reader, and why the reading is suspect if it is. |
| `health-trace.csv` (until 2026-12-05) | With `--health-trace K,M`: one line for each change of the tower's health bar while a window of the trace was open, read on every frame: `capturedAt`, the `wave` the perk bar said, `current` and `max` as the game wrote them and as numbers, and the `reader`. See "The health trace". |
| `stats-sections.jsonl` | Unless `--no-stats`: one line per wave's film of the whole STATS list, every section's rows as text, under the game's own names (see "Names"); `sectionsRaw` and `sectionsFlagged` when a name was changed. |
| `exports/` | Copies of the game's own export (`tool_export.json`), so the run carries the account it was played with. See below. |
| `capture.log` | Every line the tool said, without colour. |
| `*.png` | Screenshots. With `--save-all`, one per wave cut down to the panel, and the STATS screenshot each wave's count was read from. An incomplete reading's screenshot is always kept. `round-stats-<time>.png` (and `-2`, `-3`, …) are the screens of ROUND STATS at a battle's end. `perk-bar-<time>.png` is the top of the window as it was when a perk was seen taken, and `perks-<time>.png` the list of perks as it was read. In a tournament, `heat-<time>.png` and `overheat-<time>.png` are the two tabs of the heat modal as they were read. `coin-bonuses-<time>.png` is the All Coins Bonuses pop-up as it was read at a battle's set-up. `failed-<time>.png` is the game's window when the run gave up (the set-up could not do a step it needs, say). |

**The account a battle was played with.** The game writes its own export, `tool_export.json`: the
cards and their presets, the workshop, the labs, every stat's in-run level. A capture copies it
into `exports/` when a battle starts (each RETRY under `--auto-restart` too), each time the game
rewrites it (every five minutes of real time), and when the battle ends, as
`exports/b<battle>-<time>-<start|rewrite|end>.json`. The game's file is only read, and nothing
else of the game's is. Each copy has a line in `events.jsonl`: `exportSaved`, with `why`,
`battle`, `file`, `exportedAt` (the export's own time), `ageSeconds` (how old the export was when
copied), `cardPreset` and `bytes`. An export whose bytes are those of the last copy is not stored
again; at a battle's start or end that is recorded as `exportUnchanged`, naming the copy that
stands for it. The game does not write its export when a battle starts, so a `start` copy is up to
five minutes old and may be of the battle before (`ageSeconds` says how old; the first `rewrite`
copy is the first written during the battle). If no export is found the run says so once
(`exportMissing`) and carries on. `run.json` has the same at the run's start, as `export`:
`cardPreset`, `exportedAt`, `ageSeconds`. An export is 0.4 to 0.9 MB, so a run adds about 5 to
10 MB an hour: 20 to 60 MB for four to six hours. Like everything in `out/`, the copies are a
player's own account and are kept out of git.

A reading is `complete` only if every cell is well-formed and the panel agrees with itself: the
ordinary chances total 100 (or 98 to 102 as the panel rounds them, when two independent reads gave
the same chances: the glyph matcher sure of every glyph, the matcher and the vote alike, or each row
read again alone; the tournament of 2026-12-11 wrote 73% 11% 10% 5% 2%), cells the panel repeats match, and the wave and counters follow on from
the reading before. A STATS reading is complete only if its type rows add up to its total.

**Which wave a count belongs to.** When the tool drives the game, the count written for a wave
is the count at that wave's end (see "What the tool does to the game"). So wave 4's count includes wave
4's enemies, and the difference from wave 3's count is what wave 4 added: the log writes
`+29 in W4` on wave 4's line, and the dashboard lists +29 against wave 4, with wave 4's spawn rate.
A row written this way carries `"statsAt": "end"`. Runs made before the tool worked this way read
the count as each wave began; their rows have no such mark, and a replay puts their gains on the
wave before.

A wave's row is written when the wave ends, since that is when its count is known. The dashboard
shows the wave as soon as its WAVE INFO has been read.

**How exact a count is.** The count is read on the film made as the wave turns, so it holds the
wave that ended and the first second or two of the next, of a wave of seven to nine seconds at x5.
(Until 2026-12-05 it was the last look before the title turned, short of the wave's end by up to
half a second.) `statsCapturedAt` and `waveSeconds` are in the row for anyone who wants to allow
for it.

**A wave number with no row.** With the Wave Skip card about one wave number in five never
appears: the game goes from wave 3 to wave 5. Those are counted (`wavesSkippedBefore` on the next
row). A jump the tool finds after a while without reading the wave (an upgrade visit, a perk read,
a wave's cycle that ran long) is counted apart (`wavesUnseenBefore`): those waves were skipped, or were played
while it was away, and the title cannot say which. Faster than x5.0 the tool lets some waves by
(see "What the tool does to the game"): those are counted too, as `wavesPassedOver` on the row
before. That row stands for them as well as its own wave: its count and its cash are as the last
of them ended, its `waveSeconds` is the length of them all, and so are the lines of `health.csv`
and `cash.csv` that say its wave. A gap between two rows beyond these counts is a wave the game did
show and the tool did not record; the closing lines and the Capture view say how many there were.

**A game that stands still.** The tool pauses the game for a battle's set-up, a visit to the
upgrade panel and a perk choice, and sets its speed again afterwards whether or not it could read
the pause back. Until 2026-12-05, a wave that stood for three waves' worth made it look behind the
modal and set a game standing at x0.0 going again (`stallCheck`). That check went with the old
loop: at home a game paused in the game itself stays paused, and the dashboard's header says
"stalled". A battle that ends is still seen at home (see "What the tool does to the game"). A Mac
that sleeps takes the game with it; when it wakes the sleep is recorded (`slept`), taken off the wave's
length, and the speed is looked at and set. A Mac on battery sleeps when the battery runs low:
plug it in for a long run (the tool says so at the start).

**A row without its count.** A row is written a minute and a half after its wave at the latest,
with or without the wave's STATS count. A count that comes later is added as a `lateStats` line.
For a run made before that (its counts are in `stats.csv` all the same),
`tools/join-late-stats.py out/<run>` writes the rows again with their counts, to a file of its own.

**The tower's health.** The battle screen writes the tower's health on a bar at the bottom left,
as `49.77B / 3.04B`: current, then maximum. Current is often the larger (Recovery Packages heal
past maximum), and is written as the game writes it. The Tier / Wave modal covers that bar on both
of its tabs; the tool's home is the battle screen with the modal closed (see "What the tool does
to the game"), where the bar is read by its glyphs on every frame. Every change of it is written,
and once each wave whatever it shows (`--no-health-trace`: once each wave only). The bar is also
read on every other look made with the modal closed: a visit to the upgrade panel, the set-up.

- Every such reading is a line of `health.csv`.
- The row of a wave that had one carries `"health"`: `current` and `max` from the last reading
  before the wave's title turned, `min` (the lowest `current` among the wave's readings),
  `currentValue`, `maxValue` and `minValue` (the same as numbers), `capturedAt` (to the
  millisecond), `reader` (`glyph` or `vote`) and `looks` (how many readings the wave had: one
  for each change of the bar at home, and one at least). `min` is the lowest the bar was seen at
  home, which misses the four or five seconds of the wave's cycle with the modal over it. Under
  `--no-health-trace` a wave has one reading, and `min` is then `current`.
- When maximum health has moved a hundredth or more from what it was at the last such event (or
  at the battle's first reading), `events.jsonl` gets
  `{"kind":"maxHealthChanged","wave":N,"from":"3.04B","to":"912.00M","ratio":0.3,"fromAt":"…"}`.
  `from` is the figure at the last event and `fromAt` when the look before this one was made: a
  step came between then and now. In a long battle maximum creeps up a thousandth every wave or
  two, which `health.csv` has in full and the events sum up; a drop to 0.3 or 0.4 of what it was
  is a trade-off perk's.

The bar is read by glyph (drawings of its typeface in `health-glyphs.json`, made from kept
`peek-*.png` by `--health-learn out`), and the recogniser's reading of the same look is its
check; where the glyphs are not sure the recogniser reads the bar under several preparations
and the majority is taken. A reading is marked suspect, and gives a row no figures, when current
is over a hundred times maximum (a suffix or a point misread), or when maximum changes on the
word of one reader only and has not been seen twice: a jump that is gone on the next look was a
misread. Suspect readings are listed in the row's `health.suspect` and keep their line in
`health.csv`. `./capture --health-read out/<run>/peek-<time>.png` prints what each reader makes
of a kept picture.

## The dashboard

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

## The Mac app, and the remote: an Android companion

`remote/` holds the Mac app (TowerCollect's one window on the Mac), a phone app that shows the run
and steers it from anywhere, and the agent on the Mac that runs the captures and keeps both in step:

```
Mac app  <->  agent (on this Mac: 127.0.0.1)  <->  towercollect --remote
phone app  <->  Firebase Realtime Database  <->  agent    (only while the phone link is on)
```

The capture tool itself never touches the network. Under `--remote` it connects to the agent's
Unix socket (`~/Library/Application Support/towercollect/remote.sock`) and talks to it as it does
to the dashboard: the run in plain figures, the events that are news, and the dashboard's own
frames, so the apps draw the views the terminal does. The agent keeps all of it on the Mac for the
Mac app, mirrors it into the database while the phone link is on, and brings the commands of both
back. A capture, replay or browse started by hand links to the agent by itself when its socket is
there (`--no-remote` leaves it alone), so a run started in a terminal is in the Mac app too.

| Part | Where | What it is |
|---|---|---|
| The shapes everything says | `remote/protocol/protocol.ts` | One TypeScript file the agent and the apps share. The Swift copy is `RemoteProtocol.swift`. |
| The agent | `remote/agent` | Node. The Mac app starts it; or run it in a Terminal tab: `pnpm agent`. |
| The apps | `remote/app` | Tauri 2, React, TypeScript; Recharts for the graphs. One project: Android is the phone app, macOS the Mac app (`src/mac`, `src-tauri/src/mac.rs`). |
| The database's rules | `remote/firebase` | Each account reads and writes its own data, and only once it has been let in. |
| The alerts' sender | `remote/firebase/functions` | A Cloud Function: it sends the phone what the agent leaves for it. |

**Setting it up, once.**

1. The Firebase project is `towercollect-remote`: the Realtime Database, Authentication with Google
   and Email/Password (`localhost` among its authorized domains, for the agent's sign-in window),
   and the pay-as-you-go plan, which the Cloud Function needs.
2. Its web app's settings go in `remote/app/.env` (`.env.example` says which). The agent reads them
   there too, or from `~/Library/Application Support/towercollect/remote.json` (`apiKey`,
   `authDomain`, `databaseURL`, `projectId`, `appId`). None of them is a secret.
3. `firebase deploy --only database,functions` in `remote/firebase` (`npm install` in its
   `functions` first). The Firebase CLI is 15 or later, and its emulators need Java 21 or later.
4. `pnpm install`, then open the Mac app (below), turn its **Phone link** on, and sign in in the
   window the browser opens. (Or `pnpm agent --login` in a Terminal tab, and leave it running: a
   capture it starts then has that terminal's Screen Recording and Accessibility grants.)
5. Build the app and put it on the phone: `cd remote/app && pnpm tauri android build --debug --apk
   --target aarch64`, then `adb install` the APK it names. Sign in with the account the Mac has.

**Signing in.**

The agent runs signed out: the Mac app and the captures need no account. The **phone link** (the
sign-in, the database, the phones' commands and alerts) is a switch: the Mac app's header has it,
and the agent starts with it as it was left. Turned on with no sign-in kept, the agent opens a
window in the browser to sign in; no window ever opens by itself. An account not let in, a sign-in
that is no longer good, or another Mac already at work for the account turns it off again, and the
Mac app says why; the agent goes on (it used to stop).

| Command | Does |
|---|---|
| `pnpm agent --login` | Opens a window in the browser to sign in, with Google or an email and password, starts the agent and turns the phone link on. The sign-in is kept in the Mac's Keychain. |
| `pnpm agent` | Starts the agent, the phone link as it was left (on, signed in as last time, or off). Its log is plain lines (`--plain` is still taken). |
| `pnpm agent --logout` | Forgets the sign-in on this Mac. (The phone's is behind the account button on Live.) |
| `pnpm agent --invite EMAIL` | Lets an account in; `--uninvite EMAIL` shuts it out. The owner's alone: `/owner` in the database is the owner's uid. |

Each account has its own Mac, phone and data, under `/users/{uid}`, and can see no other's. (The
owner of the Firebase project can see everybody's in its console.) An account has one Mac at a
time: a second agent says where the first is and leaves. An address given with a password has to be
shown to be one's own, by the link in an email, before it is let in.

**What the app does.**

- **Live**: how the run stands, its tier and wave, what the battle has earned, and the game speed.
  The other controls are under More controls. The panels the dashboard always shows are under Wave
  data, with every event; the few that are news (`news` in `blocks/plain.ts`) are shown without it.
- **Start**: one Start button, for every kind of start: a **Battle** or a **Dissonant** run on a
  tier, or the **Battle in hand** (the battle the game is already in, recorded as it stands: what
  monitoring was). With a battle in hand the one asked for comes **after it ends** (the default: it is
  recorded, and the asked one started by HOME and the main menu), or **ends it now** (asked first;
  never a tournament's). With no capture running the agent starts
  `./capture --remote --plain --auto-start --tier N` (and `--start-when now`, `--auto-restart`,
  `--speed`), or for the battle in hand `--keep-speed`. Its presets
  are the card presets the game's export names (and the one in use), and your upgrade presets
  (`upgrade-presets.json` in the TowerCollect folder, read by the agent: nothing is bundled in the
  apps). The agent reads the latest export when it starts, when the Mac app opens, when the phone
  link comes on, and every five minutes with no capture attached (`towercollect --catalog-json`;
  a capture sends its own), so they are there before any battle. Three switches say what `--no-gems`, `--no-demon` and `--no-upgrades` say at the start: they change the run in
  hand, and the next run started from the phone is started without what is switched off. The
  upgrade preset may be chosen at any time, the Mac offline included: it is kept on the phone, the
  next run started there buys by it (`--upgrades NAME`), and a run in hand buys by it from then on.
- **History**: what was earned today, yesterday and in seven days, and every run under `out/` with
  its battles (the agent reads `towercollect --history-json`; the phone is sent the newest 200). A
  battle stopped as it began, with one wave read and nothing earned, is not listed. Coins and cells
  are a day's when they were earned in it (since 2026-12-14; see "All time" under The Mac app): a
  battle that goes past midnight has each day's part, where before all of it was the day's it ended in.
- **Graphs**: the views of the dashboard (the same frames, drawn with Recharts), of the run in
  hand or any past run and battle: what it earned first, and what is kept of each wave last, in one
  group (`graphGroups.ts`). With no capture running the agent starts
  `towercollect --browse --remote` to serve them; it taps nothing.

**Commands**, and what each does today:

| Command | Does |
|---|---|
| pause, resume | As the dashboard's `p` and `u`: the game is paused at x0.0 when the step in hand is done. |
| stop tool | As `q`: the tool stops after its look; the game is left as it is. |
| speed | Sets the game's speed and the speed the run keeps it at. |
| auto-restart | Turns RETRY at a battle's end on or off for the rest of the run. |
| upgrade preset | Buys by another preset, or `auto` (the card preset's own). |
| start | One command for every kind of start (`start`; the phone's older `startRun` and `startMonitor` are still taken, as a start that ends the battle in hand when a capture has one, and as the battle in hand). With no capture running: starts one, which starts the battle asked for from the main menu, or records a battle the game is already in and starts the asked one when it ends (`--start-when now`: ends it first). With a capture: waiting for a battle, it is the one started; with a battle in hand, it comes next, by HOME and the main menu once the battle ends, auto-restart or not, or (when now) the battle is ended (as end battle does) and the asked one started. The battle is the main menu's BATTLE on the tier (the Difficulty arrows set it), or a **Dissonant run**: the Dissonant Run button, the upgrade tab to disable in its box (Attack, Defense, Utility or Ultimate Weapons, checked by the boost the box names; or left as the game last had it), and the box's own BATTLE. A run started Dissonant starts each later battle the same way, by HOME and the main menu, not RETRY. The **battle in hand** (`--keep-speed`, no `--auto-start`) starts and ends no battle, does not open the game, and keeps the game at the speed it finds, until the battle has the Increase Max Game Speed perk: then it goes to x6.0, as any run does (a battle found at x6.0 stays there). Ending a tournament's battle is refused: ask for the battle after it. |
| end battle | Pauses the game (x0.0), opens its menu, taps EXIT BATTLE and then Surrender. The battle ends on GAME STATS at once: the game asks nothing more. With auto-restart on the next battle is started; off, the tool stops. If the battle does not end, the speed is put back. Refused in a tournament battle. |
| card preset | The game changes its card preset only with no battle in hand, so the tool never taps for it in one. The preset asked for is kept, and taken at the main menu (the Cards tab, then the preset's button, checked by its green edge) before the next battle the tool starts: that battle is started by HOME and BATTLE, not RETRY. With no battle in hand it is switched at once, from whatever screen out of a battle the game shows: each tab of the bottom bar, each page the Battle tab's buttons open (left by its "Tap To Return To Game"), and each box over them (closed by its X, found by its look) is known, and the game is left on its Battle tab. |

**Notifications.** The phone is sent a push notification when a battle ends, when the
capture stops or is started again after a crash, and when text recognition starts failing. The
app asks Android once whether it may show them. The agent leaves each in the account's `outbox`
and the Cloud Function sends it; one not taken within a minute is taken back. The log says so once,
and again when they get through, with how long they did not and the alerts that were lost; Live
says meanwhile how long alerts have not reached the phone. The function runs only while the
project has an open billing account: on 2026-12-11 the account was closed, and from 03:14 nothing
was sent (`firebase functions:log --only sendtophones` said "billing is disabled").

**Live battle.** While a run goes on, the battle in hand stays in the phone's notifications: its
wave, the coins it has earned and the coins an hour. From Android 17 it is a Live Update, on the
lock screen and with the wave in the status bar (`RunNotification.kt`); before that an ordinary
notification. Its wave is green while the run is captured, amber while it is paused, and red when
no new wave comes or the reader is failing. It makes no sound and has no buttons, so nothing in it
reaches the game; one swiped away stays away until the next battle.

**Widgets.** The app has four home-screen widgets (long-press the home screen, Widgets, TowerCollect
Remote). **Active run** shows the tier, the wave, the coins the battle has earned and the coins an
hour, or "No capture running". Its hexagon and border are green while the run is captured, amber
while it is paused, red when it is stuck (no new wave for a long while, or the reader failing),
and gray when its figures are more than fifteen minutes old. The hexagon's edge is a gauge: it
fills toward the best wave the history has for that tier. Made larger, the widget has room for
more. **Today and 7 days** has a tile for each: coins, cells, gems and the time captured, with
yesterday's coins under today's. **Recent battles** has a row for each of the last, up to six: how
near it came to the best wave on its tier, its coins, when it ended and how long it took. (Their numbers are drawn as pictures, `WidgetArt.kt`: Android takes no font of the app's
own in a widget's text.) "Today" is the Mac's own day, and a battle counts toward the
day it ended; the time captured leaves out any stretch of more than five minutes with nothing
recorded. The same totals head the app's History screen, with yesterday's.

**Game speed** is the one widget that reaches the game. Its − and + change a number on the phone and
nothing else; a **Set** then appears, away from both, and that alone sends the speed to the Mac, as
the app's own does. It sends nothing for a number picked more than a minute before, on a locked
phone, or when the run has not been heard of for fifteen minutes; and it is not offered for the lock
screen. "asked x6.0" stands under the speed until the Mac has set it; "not sent" says the database
was not reached (nothing is kept to be sent later), and "not set" that the Mac could not, or has not
answered. With no room for the buttons it shows the speed alone. A widget works with the app closed,
out of reach of the page's sign-in, so the phone signs in for it once more, with the same Google
account: tap the widget, or the account button on Live (`SpeedLink.kt`), where it is turned off again
too. An account with a password alone has the speed to look at.

The figures come from the Mac, not from the phone asking: they are sent as a silent push
about once a minute while a capture runs, and at once when a battle starts or ends, the capture
stops, the run is paused or stuck, or its speed changes. Android may hold a push back while the phone sleeps, so each
says when its figures are from ("Wave at 14:32"), and a push that comes after a newer one is passed
over. Opening the app brings them up to date at once.

A command older than a minute when the agent sees it is refused: a tap must never fire long after
it was asked for. (The phone says when it was tapped: one it could not send until later is as old
as its tap.) Every command is answered (accepted, running, done, or failed and why), and the
app shows the answer.

Since 2026-12-14 three more things hold a command to that. It must say when it was tapped
(`askedAt`): the database's rules take no command without it, and the agent refuses one, since a
command queued on a phone that was cut off is stamped as new when the phone is back. Each command
the capture thread is to do goes to the tool with the time the agent gives it up (`notAfter`, three
minutes on): a command the tool only comes to after that is answered "too late" and not done. And
a step of the viewer (to another battle or run) is one of six names and nothing else: its name
goes to the tool as a command's, and `endBattle` asked for as a step was done unchecked. The
rules' change takes effect when they are deployed (`firebase deploy --only database`, in
`remote/firebase`).

**The Mac app.** The macOS build of `remote/app`: one window with the dashboard `./capture` draws,
in full. The runs along the top; the header; THIS WAVE and TOTAL ENEMIES with the run's controls
(game speed, auto-restart, pause and resume, End battle and Stop tool, which ask first); every view
of the six groups and each view's own graphs; a wave's table (`d`); EVENTS, LAST WAVES, the run's
log with its filter (`l`), AGENT LOG; the footer. The keys are the ones the terminal dashboard had
(`src/mac/keys.ts`, with that program's own tests kept in `keys.test.ts`), but for `q`, which stops nothing. With no capture
running the agent starts a viewer of past runs for it, so it opens on the newest run; `{` `}` and
History open any other. Its other tabs are the phone's Start (with Presets) and History, and Agent:
how the agent stands, why the phone link is off if it is, and its log. Its view, run and battle are
its own, apart from the phone's.

It finds the agent where the agent writes it listens (`ui.json`, beside `remote.sock`: a port on
127.0.0.1 and a token made at each start, readable by this user alone; a page of another origin is
refused). With no agent there it starts one, from `~/code/TowerCollect` (or the `repo` named in
`mac-app.json` beside `ui.json`, or `TOWER_REPO`), with a login shell's `PATH`. The agent it starts
is a process of the app's, so a capture the agent starts has the app's grants, not the terminal's:
Screen Recording, Accessibility, and leave to read the game's export, which is in the game's
container and so another app's data (Full Disk Access, or App Data where System Settings lists it;
macOS records a refusal without asking, and the capture then says the export cannot be read). Grant
them to TowerCollect once, and sign the app with one identity
(an Apple Development certificate, or a self-signed one) so that a rebuilt app keeps them. The
identity is named when the app is built, in `APPLE_SIGNING_IDENTITY`, and is in no file here
(until 2026-12-14 it was in `tauri.macos.conf.json`, by name, in a public repository). Its **Setup** tab checks each of these
from the app itself, every two seconds while it shows, and opens System Settings at the right
pane; the app opens on it when a capture would be missing one. It also checks that the agent is
this app's: an agent started in a terminal, or left running by a TowerCollect that has since quit
(a rebuilt app opened again), is responsible for itself, and its captures have none of the app's
grants whatever System Settings shows, so Setup offers to restart it here (a capture running goes
on). An entry an older build left can show as on and count for nothing: Setup clears the app's own
entries (`tccutil reset`) to be turned on again. Closing
the window hides it: the app, the agent and a capture go on. The menu bar item says how the run
stands, shows the window, and quits (the agent and a capture go on, and the app finds them again)
or stops the agent and quits. While the phone link is off the Mac app gives the phone's alerts
itself, in the Notification Center: a battle ended, the capture stopped, the reader failing.

**All time.** The Mac app's History has a second view beside its runs (Runs, All time at its
top): all of them together by the day, for 14, 30 or 90 days or as far back as they go. It is for
three questions. What is the farm earning, and is that going up: the coins and the cells earned
each day, and the days shown together beside the same number of days before them. How much of
the time is it running, and when does it stop: the hours recorded each day, and each of the last
fourteen days hour by hour, filled where a capture was recording, with a tick where a recording
was started again. Is the tower getting stronger: coins per hour of battle each day (the rate,
with the stopped hours left out), and the wave each battle seen to end reached, by tier, with the
tier's best so far. The graphs by the day share one axis and one pointer, so a day that earned
little is seen at once to be one that was not recorded, or one that was and earned less.

A day's figures are what was earned in it (`remote/protocol/days.ts`, which the agent's totals
use too). A battle's course says what it had earned by when: the coins, and since 2026-12-14 the
cells, that the game's Battle Report gave at every fiftieth wave, with the seconds the battle had
run by the game's own clock. It is laid on the wall clock from the battle's start (its end less
the game's Real Time, so a battle a capture took over part-way begins when the game says it did),
and what was earned between two midnights is read off it. A battle with no course is taken to
have earned evenly; one whose course has no cells has them evenly, and the graph says how many
such battles there are. Gems are few and whole, and are the day's the battle was last seen in.
Hours recorded are a battle's time less the stretches with nothing recorded. On the runs of
2026-12-05 to -14 the days' coins and cells came to the battles' own to the last cell (362.46B and
294,959), and on the days recorded without a stop they were within one part in a hundred of what
the raw STATS passes add up to (which is a little under: what was earned before a folder's first
pass is not in them).

```bash
export APPLE_SIGNING_IDENTITY="Apple Development: <your name> (<id>)"   # security find-identity -v -p codesigning lists yours
cd remote/app && pnpm tauri build --bundles app      # src-tauri/target/release/bundle/macos/TowerCollect.app
pnpm --filter @towercollect/app dev:mac              # the same page in a browser, against a running agent (port 5185)
```

The Mac build's page may load its own files, talk to the app's own side and to the agent on this
Mac (`ws://127.0.0.1`), and nothing else (the content security policy in `tauri.macos.conf.json`;
the phone's build, which talks to Firebase, has none yet). What the agent prints when the app
starts it is kept in `agent-app.log` beside `agent.log`, 5 MB of it and one old copy. A page that
fails as it is drawn says so, with a button to load it again, in place of an empty window.

The page shown in a browser on the sample frames is `pnpm --filter @towercollect/app dev:fixture`
at `#scene=mac` (`mac-off`, `mac-failed`; `&tab=start`, `history`, `agent`).

**What the agent says.** One line to an event, in the Mac app's AGENT LOG, in the terminal it runs in and in
`~/Library/Application Support/towercollect/agent.log` (5 MB of it, and one old copy):

```
22:15:09   command   startRun {"tier":7,"upgrades":"Push"} from phone dm0n4
22:15:09   capture   starting ./capture --plain --upgrades Push --auto-start --tier 7
22:15:25   run       capturing: Tier 7, wave 1
22:16:02 ! command   endBattle from phone dm0n4 refused: sent 73 seconds ago: too old to act on
```

A `!` marks what went wrong. In a terminal it is in colour: what a phone did in cyan, the game and
the tool in green, the cloud in magenta, trouble in yellow (`NO_COLOR=1` for none; the file has
none). Everything a phone does is there (the app opened and left, the graphs
looked at, each command and how it ended), with the run's own news, the database lost and found,
and the alerts sent. A line said again within a minute is folded into one, with how often it was
said. `TOWER_REMOTE_VERBOSE=1` says more.

**Asleep.** The Mac is kept awake for as long as the agent runs, by macOS's own `caffeinate`
(`-ims`: the display may still go dark). Closing a laptop's lid puts it to sleep all the same.
`TOWER_REMOTE_ALLOW_SLEEP=1` leaves the Mac to sleep as it will.

**Stopping the agent.** From the Mac app's menu bar item, or Ctrl-C in the terminal it was started
in: Ctrl-C stops the capture the agent started, which saves what it has read, and then the agent. The game is left as it is. A second Ctrl-C leaves without waiting.
A capture started in a terminal of its own goes on, and so does any when the agent's terminal is
closed; the log says so.

**One tool at a time** has the agent's line. A capture takes it from a viewer of past runs; a second
capture, or a viewer left over, is left out and that is said in the log.

**Without the cloud.** `firebase emulators:start --only auth,database,functions` in
`remote/firebase`, `TOWER_REMOTE_EMULATOR=1 pnpm agent --login`, and `pnpm --filter @towercollect/app dev:emulator` run the
whole chain on this Mac; `towercollect --replay <run> --remote` gives it a run to show.
`pnpm --filter @towercollect/app dev:fixture` shows the app alone, from the dashboard's test frames.
The page's address chooses the state it is shown in (`#scene=paused&tab=presets`; the scenes are in
`src/fixtureScenes.ts`), and an app built with `VITE_FIXTURE=1` is the same sample on a phone or
an emulator.

## How it reads

`--reader` chooses:

- `match` compares each glyph with stored pictures of the game's characters
  (`glyph-templates.json`). It takes a few hundredths of a second and, when it reads a panel
  completely, has not been wrong on the screenshots it was tested on. The pictures only fit the
  window size they were cut at.
- `vote` asks the system text recogniser up to five ways and votes. About a second and a half.
- `auto` matches first and falls back to the vote. The default (it was `vote`): the recogniser
  answers one request at a time, and a vote of every WAVE INFO screenshot held up the driver's
  own reads (see "How long things take").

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
run can confirm them. One not seen again for two days decays: it is dropped when a run starts,
and while a run goes on, and the log says how many went. A drawing stops waiting as
soon as the templates read it (because one like it was learned), so the count on the dashboard
is only what the matcher still cannot read. The closing summary lists which characters those are.

When a complete vote reads a drawing as one character and the matcher, closely, reads another,
nothing is learned from it: the log says so and the dashboard counts it ("disputed by a vote").
If the drawing the matcher went by was a learned one and votes contradict it at two different
waves, it is retired: taken out of use and moved to the learned file's `retired` list. A drawing
from `glyph-templates.json` is only reported.

A bad drawing can also be taken out by hand. `GlyphAccuracyTests` (see "Code and tests") reads every
screenshot again with each drawing's own template held out and names the drawings it takes for
another character; delete such an entry from `glyph-templates.learned.json` while no capture is
running (a running one writes the file again from what it holds). The learned drawings read the
Wave Info values, the title and the STATS tab only: the upgrade panel, its info pop-ups and the
cash are read by the recogniser alone, so a Cyrillic letter or a baht sign in their figures is the
recogniser's, not a drawing's.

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

## What the tool does to the game

Unless `--no-stats` or a one-off mode is given, the tool pauses the game, screenshots WAVE INFO for
the wave it is paused at, films the STATS list, reads the upgrade panel and the info pop-ups it has
(see below), sets the speed (`--speed`, default 5.0), closes the modal, and from then on stays on
the battle screen (since 2026-12-05; it stayed on STATS with the modal open before):

1. **Home is the battle screen**, watched frame by frame as the window's stream gives them:
   - the tower's health bar, read by its glyphs on every frame; every change goes to `health.csv`;
   - Demon Mode's button, when it is due;
   - the cash and coins once a second;
   - gems, taken as they show;
   - the tower strip and the coin multiplier, once a wave;
   - the Tier / Wave tile, for the wave to turn.
2. **When the wave turns**, the modal is opened by the tile (its title says the wave), and:
   - the whole STATS list is filmed from its top to its end with the game running (see "Lists
     filmed" below). The film stops a moment on the survival sections, on Utility and on Total
     Enemies, and each of those frames goes to that section's reader. Each press of the film
     begins with a short move, the one the game does not follow. A stop where the list still did
     not go as far as it was dragged (told by where the headings stand on the picture, with no
     words read) is put on its place by a short drag of its own before its frame is taken;
   - WAVE INFO is screenshotted;
   - the list is flung back to its top for the next wave's film;
   - the modal is closed.
3. **Between turns, from home**: an upgrade visit when the cash buys something (the game is paused
   for it), the perk list after a perk (filmed, not paused), a perk choice, a second WAVE INFO
   look when the first did not read.

The count Total Enemies shows just after the turn is the count the wave that ended came to (with a
second or two of the next), so it is written as that wave's, as the last look before the turn
was. It is taken twice, a moment apart: the gap a Scatter's splits leave between Total Enemies and
the type rows is believed once two looks show it. Utility, Counts and the survival sections go to
the wave they were read in.

A wave's cycle (open, film, WAVE INFO, fling, close) takes about six seconds (5.97 s on average,
6.66 s at the longest, over 579 cycles of the T7 run of 2026-12-12 at x5). When two of the
last three waves with nothing else to do ended before their cycle did, the game is slowed a step
from home, not paused: at most every three waves, never under x1, and the next battle starts at
`--speed` again. `gameSpeedLowered` in `events.jsonl` says when.

Once the list of perks has "Increase Max Game Speed", the game is set from x5.0 to x6.0, the
fastest it then goes by halves (from x4.5 or less, if it had been slowed as above), and each pause
of the tool's puts it back to that. The next battle starts at `--speed`. `gameSpeedRaised` in
`events.jsonl` says when. A run asked to go slower than x5.0 (by `--speed`, or from the phone), or
started with `--no-perk-list`, is left at its speed. A run started with `--keep-speed` (start
monitoring, and each time `./capture` starts it again) is raised from any speed it found: that may
be the tool's own, a step the governor took before a relaunch or the x5.0 a set-up left, and a
battle found at x6.0 goes on there. A speed asked from the phone since holds it, as `--speed` does.
The speed is the one shown before the first pause, also when the modal or a pop-up was over the
control: a capture stopped in the middle of a film leaves the modal open.

A wave at x6.0 lasts about six and a half seconds, which a cycle only just fits in. Faster than
x5.0 the game is not slowed for it: **some waves are passed over** instead. One is when the cycle
before ran into it, and one after four waves filmed with no second left over; never two running.
The tool stays at home for it, with the health bar, the cash, gems, perks and upgrade visits as
ever, and films the next. What only the film and WAVE INFO give (Second Wind's and Demon Mode's
counts with them) then comes a wave later. At x5.0 or less a wave is passed over only for the list
after a perk, when the waves have left no time to read it.

- Clicks go to the game in the background: the mouse is left alone and the game window can sit
  behind other windows, but not minimised. `--click-probe` checks that this works on your system,
  and says whether any part of a click moves the game's window among the others;
  `--foreground-clicks` uses the real mouse where it does not. If the window does come forward
  during a run, the log says so and names what the script had just done.
- The speed is read only where its control is. The coins multiplier beside the Tier / Wave tile is
  written the same way ("x190.91"), and a click beside it opens the game's All Coins Bonuses
  pop-up. If that pop-up is open, however it came to be, the tool closes it by its X and goes on.
- The game's window is streamed into memory (ScreenCaptureKit), and a look is the stream's newest
  frame, which costs nothing measurable. A PNG is written only for a screenshot that is kept.
- One thread drives the game. Screenshots and frames are read on other threads, one request to the
  system's text recognition at a time, the driver's first; and written in wave order by another.
- If the battle screen does not show (no health bar and no tile) for two seconds, it looks for the
  way back. If the screen shows no modal, tile or speed control for a minute, it takes the battle
  to have ended, keeps that screen as `battle-ended.png`, and stops with its totals.

### How much is filmed

Every wave's cycle feeds TheTowerSDK and the coach the battle as the game shows it, and it takes
most of a wave (above). On a tier farmed for days that adds little to what is recorded of it, and
each cycle loads the text recognition whose hangs restart the tool. So how much a battle is filmed
is chosen (`Collection.swift`):

- **full**: every wave, as above.
- **lean**: the battle screen is watched as ever: the health bar on every frame, the cash and coins,
  gems, the perk bar, the tower strip, the end. Everything decided from it is decided as before:
  upgrades bought, gems taken, perks read and chosen, the speed raised to x6.0, the battle's end and
  RETRY. The modal is opened for a whole film every `--sample-every` waves (50); at a battle's first
  waves; when the tile goes lower (a new battle) or jumps more than ten (a misread, or a long time
  away); and every wave while Demon Mode waits for Second Wind, whose count only the film reads (a
  card preset without both cards, as farms have, does not). The film's row stands for the waves let
  by since (`wavesPassedOver`, as for a wave passed over at x6): its count and its cash are as the
  last of them ended, its `waveSeconds` the length of them all. `health.csv` and `cash.csv` still
  have every reading, each with the wave the tile showed, so the battle's economy is there wave by
  wave; `summary.json`'s curve is made from both.
- **auto** (the default): full while this kind of battle (its tier, farm or tournament, on this
  game build) has fewer than `--coverage` (3) battles of 300 rows or more recorded at full cadence
  under `out/`, and always for a tournament; lean after. A new game build starts full again. The
  battles are counted off the driver when the run starts; until they are, it films every wave.

`--collect full` (or `--every-wave`) and `--collect lean` force one. The phone's Live (under More
controls) and the Mac app's controls have an **Every wave** switch (`setCollection`: on is full, off
is auto again), and Start a switch for the next run. Each battle's choice and each change is a
`collectMode` event (`mode`, `why`, `asked`, `sampleEvery`, and `coverage`, the battles of its kind
counted), run.json says what was asked (`collect`), the dashboard's header says "lean · film every
50" while it is, and the phone's status has `collect` and `collectWhy`.

### Lists filmed

The STATS list, the perk list and the upgrade panel's three lists are read the same way
(`ListFilm.swift`): dragged from one end to the other without a stop while the window's stream
keeps a frame every so often, each frame read for the list's part of the window as it comes, and
the frames put together by what two in a row both show. The frames are kept a little over half a
view apart (each row is on two of them), and a film whose frames do not overlap is not taken.

- **STATS**: 3.2 window heights a second, about 25 frames, three seconds (`TOWER_SWEEP=speed,spacing`
  for other figures; `pages` page by page). Every wave's list goes to `stats-sections.jsonl`.
- **Perks**: from the end the list was left at to the other, with the game running; the length is
  the perks known and three more (the whole catalog's at a battle's first read). It took ten to
  twenty seconds a screen at a time, paused.
- **Upgrade panel**: at the set-up each tab is filmed, which reads every card's stat and maps
  where each card stands; a visit then drags straight to a card by the map
  (`TOWER_UPGRADE_FILM=search|map|film`: as before, by the map, or each tab filmed again on a
  visit).

## More of STATS

The STATS tab is one long list of sections. Total Enemies is the one each wave's count is read
from, by glyph, and checked (its rows add up). Whatever other rows share its frame are read as well
and written with the wave as `statsMore` in `readings.jsonl`, keyed `Section/Row`, as the text the
tab wrote (`"1 [4.2%]"`). Where each wave's film stops for Total Enemies, those are the rows of
"Killed With Effect Active" above it (Orbs, Death Wave, Black Hole, the bots and the rest), and now
and then Coins Earned below it. (While the tool stayed on STATS, until 2026-12-05, they were Orbs
above Total Enemies and the first seven rows of "Coins" below it.) Their figures have no rule to be
held to: they are what was read, unchecked. Every section's rows are in `stats-sections.jsonl`.

### Names

The names of headings and rows come from the text recogniser, which now and then writes "Urbs"
for "Orbs", "Loins / Kill" for "Coins / Kill" or "otal tnemie!" for "Total Enemies". So that one
stat is not kept under several keys, every name is folded onto a catalog of the list as the game
writes it (`statsCatalog` in `StatsNames.swift`: 16 sections and 144 rows in the list's own
order, the names all 145 sweeps of the runs to 2026-12-03 agreed on). This is done where the
names are written, in `statsMore` and in each line of `stats-sections.jsonl`:

- A name is matched exactly, then without regard to case, then to the nearest catalog name by
  edit distance (O, U and 0 count as one letter, as do I, l and 1). It must be within three
  tenths of the real name's length, and no other name may be nearly as close, so a misreading
  midway between two real rows goes to neither.
- A row is matched within its section, because several names repeat (`Orbs`, `Death Wave`,
  `Golden Tower`, `Black Hole`, `Flame Bot`, `Recovery Packages`). A heading too garbled to match
  is known by its rows, when at least three are one section's and no other section has as many.
  A row that is none of its section's but is a row of exactly one other section is moved there.
- A row whose heading is off the screenshot (`?/Orbs`) is given its section only when the
  evidence names one: the section just above the first heading on the screenshot has such a row,
  or the figure carries a share (`[17.8%]`, which only Killed With Effect Active writes), or only
  one section has a row of that name. So the wave's `?/Orbs` is written as
  `Killed With Effect Active/Orbs`. Evidence that points two ways leaves the `?`.
- When a misread name folds onto a name the same reading has, the figure under the real name is
  kept and the other dropped. If the two figures differ both are kept, the misread one under its
  name as read, and its key is listed in `statsMoreFlagged` (`sectionsFlagged` in a sweep's line).
- What was read is kept: `statsMoreRaw` (`sectionsRaw` in a sweep's line) maps each key that was
  changed to the key it became, and is absent when nothing was. A name that matches nothing
  stays as read. A row the game adds is such a name until it is added to the catalog.
- Figures are never changed, and a misread name often has a misread figure beside it.

A capture closes with a count (`STATS names folded onto the game's own: 12. Left as read: 1
unmatched, 0 with no section.`) when there is anything to count.

`./capture --fold-names out/<run>` does the same to a finished run: it writes
`readings.folded.jsonl` and `stats-sections.folded.jsonl` beside the originals, which are left as
they are, and prints every name it changed and every name it left. Given a folder of runs
(`--fold-names out`) it does each. With `--dry-run` it prints and writes nothing.
`--mend` does that and puts the figures right as well: see "Mending a finished run".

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

### Utility, every wave

The Utility section's six rows (Recovery Packages, the three Free … Upgrade rows, Enemy Attack
Levels Skipped, Enemy Health Levels Skipped) are read with every wave: what happens across one
skipped wave or one boss wave cannot be seen every 75 waves. Each wave's film of STATS stops a
moment with Utility's heading at the top of the list's view, Counts under it, and that frame is
read for them. The counts are those of the wave's first seconds (`utilityCapturedAt` says when),
where `stats` is the count as the wave ended.

- **Reading.** The six labels are found by the text recogniser and held to the six names (a
  label's place among the others counts too: Health Regenerated has a "Recovery Packages" of its
  own). Each count is spelled glyph by glyph from the STATS drawings. A count the drawings do not
  settle is taken from the recogniser only when two of its readings agree (the whole screenshot,
  the row's cell, the cell shown another way); otherwise it is left out. Abbreviated counts
  ("1.09K") are kept as written.
- **Checks.** A count never falls within a battle: one below the last accepted is left out of the
  row and named in `utilitySuspect` ("Free Attack Upgrade: 53 after 59"). If a count stays below
  for three readings running, the earlier, higher one was the misread, and the lower is taken
  from then on (the row says so). The two skip counts are the same counters the Wave Info modal
  shows as `attackSkips` and `healthSkips`: where they differ for a wave, the row has
  `utilitySkipsDiffer` (`{"attack": 1}` is Utility one ahead), and a difference that stands for
  five waves is said in the log. Nothing is hidden or put right.
- With `--save-all` each frame is kept as `<time>-utility.png`; an incomplete one always is. How
  long each part of the capture took is in `timings.json`; `TOWER_TIMING=1` adds it to the closing
  lines (`TOWER_TIMING=2`: each one as it ends, on stderr).

### The survival rows, every wave

Above Utility in the list stand Damage Taken (Tower, Wall), Bonus Health Gained (From Death Wave),
Health Regenerated (Lifesteal, Tower Health Regen, Wall Health Regen, Recovery Packages) and Damage
Blocked (eight layers): what the tower took, and what kept it up, as running totals for the battle.
TheTowerSDK's survival model fits its hits to totals, and a wave's worth pins it far better than
ten. Each wave's film stops a moment with Damage Taken's heading at the top of the list's view: the
four sections are 21.2 rows with their headings, inside the 25.6 the view shows.

- **Reading.** The rows are found by their names within their section (Recovery Packages, Flame
  Bot and Chrono Field are rows of other sections too; rows above the first heading in view are the
  section before it), a row whose label was missed is placed from the others, and each figure is
  settled as Utility's are: spelled from the STATS drawings, or two of the recogniser's readings
  agreeing, or a lone ring for "0". A form these rows write is a count, a total ("48.60B") or
  Bonus Health's "0.00". A total never falls within a battle: one below the last is left out and
  named in `survivalSuspect`, as Utility's are.
- With `--save-all` each frame is kept as `<time>-survival.png`; an incomplete one always is.

### The whole list, every wave

Each wave's film reads every section of the list, and writes one line to `stats-sections.jsonl`.
Every row on the list is read whether the catalog has its name or not, so one the game adds is
picked up. The frames are read on a lane of their own, and the line is written once they have
been: its `seconds` is the film's time, and `paused` is false but for the set-up's, made with the
game paused. A film whose frames do not cover the list is dropped (`statsSweep` with `dropped`),
and the next wave's is made as usual.

Where the list stands is known from one look. The catalog has the list's sections and rows in
order, a row is one row's height and a heading 1.8 (measured on the kept screenshots), so the rows
and headings a look reads say which part of the list is in view, how far any other row is, and
whether an end is in view. The film knows from it how far the list is to be dragged, and where to
stop for the survival sections, Utility and Total Enemies. After the film the list is flung back
to its top by six quick swipes up, with no hold before the lift, so it coasts on after each and
its top stops it.

The window's stream sends sixty frames a second, so the list is dragged from its top to its end at
an even speed without a stop but at those three stops, and a frame is kept every so often (a
little over half the list's view apart, so every row is on two frames), each read for the list's
part of the window as it comes. The film is taken only when every two frames in a row have labels
in common and the last shows the list's end. `TOWER_SWEEP=speed,spacing` (default `3.2,0.55`:
window heights a second, and how far apart the frames are as a part of the view) films it
otherwise; `TOWER_SWEEP=pages` reads `--stats-survey`'s pass page by page.

`./capture --stats-survey` makes one such pass on its own, keeps each screenshot as
`survey-NN.png`, and prints the sections and rows it found, with how each figure was read.
`./capture --learn-survey out/<run>` reads those kept screenshots again and learns from them,
without the game.

## The cash and the coins

The battle screen writes the run's cash at its top left (`$ 1.17M`), and the coins under it
(`10.26B`). Both stand above the Tier / Wave modal, so they are in sight on nearly every screenshot
the tool takes, modal open (dimmed) or not. A frame at home, once a second, goes to a lane of its
own, which reads the two lines from their part of the picture (about 30 ms, against 170 to 260 for the whole
window), only when that part has changed since its last read; the words of any look the tool makes
for itself are taken too. A reading of the cash counts when it is near the last that did (within
three times either way); one further off counts when the next reading agrees with it within a fifth
(after a buy the cash falls and then rises at every reading). The coins only rise, and slowly: a
rise of a tenth counts at once, anything else on three readings running within a hundredth of each
other. A K read small (`$ 646.60k`) is a K; the coin drawn before the coins, read into the figure
(`17.22B` for 7.22B), is left out, as is "Interest: $5.00K" written under the cash, whether read as
one word or two (its "$" stands about 0.15 across, the cash's at the left edge, under 0.09). An "interest" figure that floats up over the cash (`+$5.00K`) is not the
cash, and stray marks read around a figure (`•$ 5.09M`, `>$ Z.32M`) are left out.

Every reading is a line of `cash.csv`; each wave's row has the figures at its last reading and the
coins gained since the row before (`cash`). The dashboard shows them on the THIS WAVE panel as
they change, with `--upgrades` or without, and a replay shows each wave's. The upgrades go by them
(see "Buying upgrades").

```bash
./capture --cash-read out/<run>/peek-<time>.png    # what a kept picture's top left reads as
```

### The coin multiplier and All Coins Bonuses

Left of the Tier / Wave tile the battle screen writes the account's coin multiplier, after a coin
("x194.25"). It did not move through a whole battle of 2026-12-05, from wave 1 to 1564, through a
coin perk taken and raised, so when the tool drives the game it is read at each battle's set-up, where the game
is paused with the modal closed, and goes on every row of the battle as `coinMultiplier`. After
that it is read once a wave at home, with the tower strip, and on every other look at the bare
battle screen: a different figure read twice running is a `coinMultiplierChanged` event (`from`, `to`, `wave`).

At the same set-up, once a battle, a click on the multiplier opens the game's All Coins Bonuses
pop-up: a row for each thing that multiplies coins ("Disable ads x1.50", "Starter pack x2.00", a
row the account lacks written "Inactive") and the total. It is read, kept as
`coin-bonuses-<time>.png`, recorded as a `coinBonuses` event (`multiplier`, `rows` with each
`label` and `value` as written, `total`, `file`) and closed by its X. If the click opens anything
else, or the pop-up will not close, the event says so (`opened` or `closed` false), the picture is
kept, and it is not tried again that run. TheTowerSDK models the same rows
(`computeTotalCoinBonus`).

```bash
./capture --coin-bonuses-read out/<run>/coin-bonuses-<time>.png   # the multiplier and the pop-up's rows a kept picture shows
```

## How long things take

Every run writes `timings.json`: each part of the capture by name, how often, and how long. These
were measured on the runs of 2026-12-04 and 2026-12-05 and on saved screenshots:

| | Before 2026-12-05 | Live runs of 2026-12-05, T7, still staying on STATS |
|---|---|---|
| A sweep of STATS | 18 to 22 s, all of it paused | paused 6.3 to 7.7 s (7.1 on average); about 11 s in all, the rest with the game running |
| A visit to the upgrade panel | 15 to 50 s paused | 4.6 s paused on average (2 s for a level or two); visits come whenever the cash buys something |
| Setting the speed | about a dozen recognised looks, 0.4 s after each click | 0.77 s: most of it the clicks themselves (x5.0 to x0.0 is nine, each held and let go over a frame or more) |
| Closing / opening the modal | 2 to 4 recognised looks each | 0.27 s / 0.39 s, by place |
| The look at WAVE INFO each wave | 0.38 to 0.42 s | 0.27 s |
| The health look each wave | 0.71 to 0.76 s | 0.50 s |
| Reading WAVE INFO (`--reader`) | 1.3 s by vote | 0.02 s by the matcher |
| The driver's wait for the recogniser | 220 to 290 ms behind a lane's read | 14 to 18 ms on average |
| Reading the cash | only on the upgrade panel | every look, about 70 ms with its wait, off the driver |
| A tap | pressed 0.08 s | 0.04 s |

Since the battle screen became home (the run of 2026-12-05 21:23, nine minutes at x5, T7):

| | Staying on STATS | At home on the battle screen |
|---|---|---|
| STATS read | Total Enemies twice a second (247 ms each), Utility on a third of waves (3.2 s a visit), the whole list every ten waves | the whole list every wave, filmed with the game running: 2.7 s; the wave's cycle 5.7 s of an 8 s wave |
| Rows with Utility and the survival sections | about one in three | every one |
| An upgrade visit | 9.3 s, 5.1 s paused | 4.7 s, 4.2 s paused; a card found in 0.57 s (0.94 s) |
| The upgrade panel at the set-up | 20.7 s, a fifth of the window at a time | 7.5 s, each tab filmed |
| The perk list | 14.3 s, paused | 5.1 s, not paused |
| An info pop-up | 1.4 s | 0.54 s |
| Waves gone by unseen | — | none |

How it is done:

- **One request at a time, the driver's first.** The system recogniser answers one request at a
  time in a process, however many threads ask: two reads of the whole window together took twice
  as long as one, and a read of a small strip made while a lane read the whole window waited 220
  to 290 ms for it. Requests now take turns (`RecognitionGate`): the driver's (a look it acts on),
  then the cash's, then the lanes'. `timings.json` has how long each waited
  (`recogniser: waited, driver`, …).
- **Waiting on the screen, not the clock.** The game draws about sixty frames a second and the
  window's stream hands each one over (taken at sixty a second now, thirty before). After a click
  the tool watches the frames for what the click was for: the battle screen behind the modal (its
  health bar by glyph), the modal's title, the speed in its strip, a panel's heading that has
  changed, a list that has stopped moving. Each quick move has a deadline, after which it goes the
  careful way, by recognised looks, as before.
- **Reading only what is needed.** Several parts of a picture are read as one request over the
  part that holds them all; the cash's part is not read again while it has not changed. The
  upgrade panel is read from its own part of the window.
- **A setting learned right.** The speed's step was learned from the first click the set-up made,
  which from x0.0 goes to x1.0: a step of 1.0 where it is 0.5, and every burst of clicks sent half
  what it should. It is learned from a click between two speeds of x1.0 or more now.
- **Off the driver's thread.** Pictures kept by the driver (a gem look, the perks, the heat) are
  written on a thread of their own, and the drawings learned are saved without holding the lock
  the driver's every look at the title waits on.

`./capture --scroll-probe` (with the modal open on STATS) turns the scroll wheel over the list and
says whether the game moved it: a list moved by the wheel would not coast on as a dragged one does.
On 2026-12-05 the game did not take it (an iPad app's Unity lists on a Mac do not, unless the game's
Touch Alternatives "Scroll Drag" is on), so the lists are dragged.

## Gems

`--gems` (on unless `--no-gems` or `--no-stats`) claims the ad gem. Its `CLAIM` button stands at
the window's left edge on the battle screen, which is the tool's home, so it is looked for there:
once a second the button's strip is read (sixty claims a day is the game's limit, counted by the
tool's own claims), and when it shows CLAIM a whole look is made and the button clicked (again
while it stays, for gems stacked by the Vault's upgrade). The gem counter is read before and after:
a claim it bears out is `"confirmed": true` on the `adGems` line in `events.jsonl`. A battle is
counted no more gems for a claim than the game pays (six, or two for the floating gem), whatever
the counter read: it is misread now and then, and quests and guild boxes move it too. The picture the
claim was made from is kept as `peek-<time>.png`. (Until 2026-12-05 the tool stayed on STATS: it
closed the modal to look only when a gem was due by the game's ten-minute rule, looked again after
one minute, then two, four, eight and ten when none was there, and opened STATS again.) The button is only clicked during a battle: the same tile
on the main menu is left alone. It assumes the No Ads purchase: a click claims at once. Without it a click starts an
advert, which the tool does not know how to sit through.

The floating gem (the block that circles the tower) is looked for at home too. It is found by
its pixels: a square frame with a purple glow and a white gem inside, on the circle it travels
round the tower. A Boss walking in through that circle looked the same to it (a square frame,
with white inside where a beam crossed it): every tap at a "gem" that missed in the runs of
2026-12-04 and 05 was on a Boss wave. A Boss's thick magenta frame glows over 1,400 pixels in a
window 1284 wide, the gem's thin one 370 to 680, so a frame that glows more than 1,100 is a Boss's,
and so is any frame standing inside it. When a tap misses all the same, the pictures it was aimed
from are kept (`gem-miss-<time>-<n>.png`, listed in the `floatingGem` line with where each aimed). It moves, so it is found twice a moment apart and tapped where it will be when
the tap lands, up to three times; the gem counter rising by two is the check (`floatingGem` in
`events.jsonl`). It is looked for from wave 10: at the first chance, since one may be waiting,
and after a tap by the game's rule (thirty minutes and four hundred waves; eleven minutes for a
new battle's first). While one is due it is looked for once a second.

`./capture --find-gem <picture or folder>` says where the detector finds the gem in kept
pictures, and `./capture --battle-watch` takes a picture of the game every two seconds without
clicking. The detector's sizes are fractions of the window, measured at one window size
(1284 pixels wide); it has not been tried at another.

## Starting battles

`--auto-start` (not with `--no-stats`): if the game is at its main menu when the tool starts, it clicks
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

`--upgrades auto` (on unless `--no-upgrades` or `--no-stats`) spends the battle's cash on in-run upgrades, by a preset in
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

**`gain` in place of `to`.** An entry may say how many levels the stat is to have gained this
battle (`"gain": 300`) where it would say the level (`"to": 2800`). Cash prices go by the levels
gained, so a rung written this way costs the same whatever the workshop's level, and needs no
change when the workshop's is raised. An entry has one of the two.

**Small rungs.** The list is a queue, not a budget: an entry that costs $27M takes every dollar
until it is met, and what is after it gets nothing meanwhile, while free upgrades take its cheap
rows. So a stat is best named many times, in small rungs set between the others' in the order the
cash should go (`gain` 50, then another stat's, then `gain` 100, ...): the cheap rows of every stat
are bought first, and free levels then land on dearer ones.

**Turns by the cash a minute.** A preset with `"bracketMinutes": 0.5` buys by turns: the stats go
round in the list's order, and a turn is over once half a minute of the battle's cash has gone on
the stat (always one level at the least; sooner when its entry is met). An entry's `"brackets": 3`
makes its stat's turn three times that. The cash a minute is the game's own count of the cash
earned (`CashEarnedThisRound`) over the time between the last two exports; until an export says
it, the list is the strict order it otherwise is. Turns share the cash evenly, which a list in
small rungs does not have to: a replay of the T7 farm of 2026-12-07 lost about 2.5% of its skipped
enemy level-ups to turns, whatever their length, so try a preset with `--upgrades-replay` before
it is given turns.

**A kept run, played again.** `./capture --upgrades-replay out/<run> [preset]` gives a preset the
cash and the free upgrades a kept run had (its `exports/`), buys by the same plan the tool makes
in a battle, and prints the levels by each wave beside what the run itself did, with the cash
spent, the Max Recovery x Health buffer over the workshop's, and the enemy level-ups skipped. With
`--upgrade-presets` it is another file's preset, so two orders can be compared on one battle. It
clicks nothing. The cash is taken as the run earned it, whatever is bought, and free levels are
shared evenly over each tab's stats.

**Interest.** Enough cash is always held for a wave to pay its most interest: the cap (the Max
Interest lab's: $50 with none, $5,000 at level 11, $15,000 at 15) over the rate (Interest / Wave's
table value at its level, times 1 + 0.02 a level of the Interest lab). With Interest / Wave at 99,
the Interest lab at 8 and Max Interest at 11 that is $72.6K. The labs' levels come from the export
(`ResearchLevel`), the rates from TheTowerSDK and the caps from the wiki (in-run-upgrades.ts says
why not the SDK's). Whichever is more of that and `keepCash` is held, which serves both, and no
visit is made for cash that only covers it. `--upgrades-plan` says what is held; `upgradeVisit` and
`upgradeCheck` lines have it as `interestReserve`. (On the runs of 2026-12-05 every played wave
already paid the $5,000, since kills refill the cash before a wave ends: the reserve is insurance.)
The Cash workshop enhancement, which raises the cap, is not counted; an account with utility
enhancements is told so.

The held cash is kept at the taps too, not only in the plan. The plan prices its levels by the
levels the tool believes, and a card can say a higher level (free levels since), whose prices are
higher; taps can also buy levels the count misses. So each burst of taps is sized by the cash the
panel shows then: it buys no level that would take the cash under what is held, and a buy spends
no more than the plan gave it. Where the card is ahead of the plan, what the plan gave it is the
price of the same levels at the card's level (the T7 farm of 2026-12-08: 221 of 1,716 buys were of
one level a free level had made a little dearer than planned, and the visit bought nothing with
the cash on hand for it); with the panel's cash unread it stays the plan's own cost. A buy ended or not begun for that says so (`note`, and
`"heldBack": true` on its `upgradeBought` line, which has what was held as `held`); what it left
is planned again at the next visit. Should a buy leave the cash under the held all the same (a cash
misread, a tap that bought more than a level), the log warns, its `upgradeBought` line has how far
under as `overspent`, and `events.jsonl` has an `upgradeOverspend` line with the stat, `held`,
`cashBefore`, `cashAfter`, `under`, the taps and the levels counted. (Until 2026-12-08 the planned count was tapped whatever it
cost: 112 of 4,525 buying visits ended under the $72.6K held, two of them with under $4K left.)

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

**The level is checked before every buy.** The plan is made from the levels the tool believes: the
export's, which can be five minutes old, with what the tool has bought since. Levels bought by hand,
or by an earlier run of the tool (`./capture` starts it again after a crash, part way through the
battle), are not in them. So before the first tap of each buy the stat's card is read, and its price
says the level the stat is at. Each entry of the preset is held to its own level (its `to`, less the
free levels expected within `freeHorizonWaves`): one the card shows at or past it is not bought
(`upgradeBought` says `levelBefore`, the card's level, `aim`, and the note), and one part of the way
there is bought only for the rest. That goes for every rung of a ladder ("Health to 1850", then "to
1950"): until 2026-12-05 only the first buy of a stat in a visit was checked, and the rungs after it
were bought in full from the level the plan had started from. A card whose price cannot be read, or
is not a price the table has near the level, is not bought at all. A battle the set-up could not
read the wave of is taken as met part way (it was taken as one at wave 1, bought for from the
workshop's levels), and so is one whose title goes down to a wave past 10.

**Each stat's info says its level.** A tap on a card's name opens the upgrade's info pop-up: its
name, what it does, "Current Level 2009" and "Max Level 6000", and for some an OTHER DETAILS box
with a row for each bonus ("Bonus from Death Wave ×1.96"). The Current Level is exact where a
price is only near it, so at the first buy of each stat in a visit the tool opens its info, takes
the level from it, and closes it (a tap outside it, above its top left: it has no X) before any tap
on the price. Later rungs of the same stat in that visit go by the count. Each read is an
`upgradeInfo` line: the `stat` (the table's name for the pop-up's `name`), the `level` and
`maxLevel`, the `wave` it was seen at, the `description`, the `details` rows as written
(`label`, `value`; a label on two lines is one, as "Damage absorbed this round (Berserker Card)"), what opened it (`why`: "before buying", or "found open"), and `counted` when
the tool had counted the stat at another level. The first of each upgrade in a run is kept as
`upgrade-info-<time>.png`. The `upgradeBought` line has `levelByInfo`, and `levelByPrice` when the
card's price said another level (or none near it). If the pop-up does not open, or its name is
not the card's, the price says the level as before; if it will not close, nothing more is tapped
for that stat. The log says "ⓘ Health at wave 250: level 2009 of 6000 (Bonus from Death Wave
x1.96)". The pop-up does not pause the game. It was once found open at the start of a tournament
battle, over the speed control: the set-up could not see the speed under it and ended the run
(2026-12-05). It is a known pop-up now: wherever the tool closes pop-ups it reads it first, and a
run started with one over the battle goes on to the set-up, which reads it, closes it and pauses.

**A visit.** When the export is rewritten with this battle's levels and its cash buys something of
the preset, the game is paused from home (so no wave goes by unread), the multiplier set to x1, and each upgrade's card found on its tab (the list is dragged
in the margin left of the cards). Taps come in bursts, and after each the card is read again: the
levels bought are how far its price has moved on. Far into a battle one more level does not move
the price as it is written (two neighbouring levels are both "$1.31M"), so the cash is read too:
what it fell by says how many levels a burst bought. At most `--upgrade-taps` (300) taps a visit, so
the game is not held paused for long; what is left waits for the next. Then the game's speed is
set again and the tool is back home on the battle screen. A battle caught at its start, or begun by RETRY, also
buys once at the set-up with its starting cash. `events.jsonl` has an `upgradeVisit` line for each
visit and an `upgradeBought` line for each upgrade, with the cash before and after and what it fell
by (`spent`), the card's price before and after as the screen showed it (`priceBefore`,
`priceAfter`), the taps sent, and whether the card's price or the cash gave the count (`countedBy`).
A price after a burst lower than the one before is misread (the recogniser has split "$131.03K" at
its point, and "$131" was recorded): the card is read once more, and if it is still lower the
price is not taken, and is `priceAfterRefused`.
`cost` is the table's price for the levels counted. A card that cannot be read after a burst of
taps is found again; if it still cannot, the burst is counted by the cash, the line says so
(`note`) and a picture is kept (`upgrade-unread-….png`). A card that is not found before any tap
keeps a picture too (`upgrade-card-not-found-….png`). A stat whose card has never been found this
battle, on a tab read to its end, is taken as not unlocked and not looked for again; one found
before, or missed because the tab could not be read, is looked for again at the next visit, and
given up after three misses in a row. Nothing is bought on a visit whose pause
could not be read back: with the game running, cash and levels move under the count.

**When the cash buys something.** The cash is read on every look (see "The cash and the coins"),
so the tool knows at any moment whether it buys some level of the preset. When it does, and `--upgrade-every` waves (3 unless said) or more have been shown
since the last visit, the panel is visited (`upgradeVisit` with `"why": "cash"`). A preset's
`"everyWaves"` also holds those visits that many wave numbers apart, as `--upgrades-replay` counts
them (until 2026-12-11 it was counted in waves shown, and under Wave Skip a tournament shows about one
wave number in ten: the Tournament preset's 50 came to some 500, and every visit of the tournament of
2026-12-11 18:27 was made when the export was written);
`--upgrade-every 0` visits only when the export is written. (Until 2026-12-05 a battle was bought
for only when the game wrote its export: on the farm of 2026-12-04 the next level was affordable two
seconds after each visit, the median, and the cash then waited 36 waves, five minutes, for the next.) A battle on a high tier
can be over before the game has written its export twice (the T14 pushes of 2026-12-04 lasted 3m56s
and 5m18s, and were bought for once, at wave 28, and not at all); this buys for it all the same.
The levels are the last export's (or the workshop's, for a battle seen from its start) with what
the tool has bought since, and a free level since then shows on its card's price, as above. A
battle met part way is not bought for this way until an export of its own has been read. When the
cash has not been read for ten seconds, a preset with `"everyWaves"` reads it off the battle
screen before pausing: when it buys nothing of the preset the game is never paused, and
`events.jsonl` has an `upgradeCheck` line.

**A visit, quickly.** A visit starts and ends at home, with the modal closed. The speed is read
from its own strip and checked on the frames as they come (see "How long things take"), as the
modal's X and the Tier / Wave tile are for each wave's cycle. The panel is read from its own part of the window. A tap on a
tab or the multiplier is followed by a watch for the heading to change, a burst by a watch for the
card to stand still, and a drag of the list by a watch for it to stop; the cards showing say how
far the one wanted is, and the list is moved that far at once. The cash before and after each
buy is read off the looks the buying makes anyway. The buys are made tab by tab, in the order of
the cards (the game is paused, so the cash pays for them in any order; `planOrder` on an
`upgradeBought` line says where the buy stood in the preset), unless the taps a visit may send
would not cover them all. A stat's info pop-up is read at its first buy in a battle, and again
only when its card's price says nothing of its level or says fewer levels than are counted.

**Info on a schedule.** When the tool drives the game, two info pop-ups are also read on a schedule, inside the
pauses the tool makes anyway (each visit to the panel, and a battle's set-up), as `upgradeInfo` with
`why` "survey": Health when it has not been read this battle or fifty waves have gone by since (its
OTHER DETAILS has the Death Wave bonus, which grows through a battle), and Damage once a visit (its
rows have Berserker's, and Project Funding's where it is equipped), unless a buy has just read them.
Each is about a second and
a half.

**Every upgrade's info, once.** `./capture --info-survey` pauses the battle on screen, opens every
in-run upgrade's info pop-up tab by tab, records each (`upgradeInfo`, `why` "survey", every picture
kept as `upgrade-info-<time>.png`), prints which upgrades have OTHER DETAILS and what their rows
are, and sets the speed back: 70 to 90 seconds, to run once per game version. It taps the tabs, the
list, the cards' names and outside the pop-ups; never a price.

```bash
./capture --info-survey                   # every upgrade's info pop-up, once
./capture --upgrades-plan                 # the levels the export gives, and what would be bought now
./capture --upgrades-replay out/<run>     # what the preset would have bought in a kept run
./capture --upgrades-probe                # the panel as the tool reads it, tab by tab; buys nothing
./capture --upgrades-read out/<run>/peek-<time>.png
```

## The Workshop

`./capture --workshop-survey` reads the Workshop out of a battle. It opens the Workshop from the
main menu (or starts on it), sets the multiplier to x1, and goes through the Attack, Defense and
Utility tabs from the top of each list to its end. As each upgrade's card comes into sight whole,
it taps the card's name, reads the info pop-up (Current Level, Max Level and what the upgrade
does), keeps its picture, and closes it with a tap in the blank margin left of the cards. On the
Ultimate tab it taps each weapon's drawing, left of its boxes: that opens the weapon's info (what it
does, its three stats, its Enhancements). It gives no level. Then it puts the multiplier back,
returns to the tab it began on, and goes back to the main menu if it started there. It takes about
two minutes.

It buys nothing. A Workshop tap spends wherever it lands near a figure: a card's button buys a
level, a weapon's box a stat level, "New Ultimate Weapon" a weapon, and a locked group's button
("Unlock The Wall 500.00M") the group. Every tap is put to a guard first (`WorkshopGuard.swift`). A
tap is refused unless it is one the survey makes, in the place it was read on the look it is aimed
from, and clear of every figure, Max, button that buys, Respec, the workshop presets and the bottom
bar. A refused tap is recorded with its picture, and is never moved and tried again. The first name
tapped is a card that cannot be bought: one showing Max, or one dearer than the coins held. After
each info is closed, the coins, gems and stones, and the tapped card's value and price (a weapon's
values and stones), must read as they did. Anything else stops the survey where it is. The game's
export is copied before and after, into `exports/`. A battle on screen, its modal or the box it ended
on is refused: go to the main menu or the Workshop first. (A battle left paused behind the main
menu is no matter: nothing the survey taps reaches it.)

It writes `out/workshop-<time>/workshop.json`, and its pictures, as `workshop-<tab>-NN.png` and
`workshop-info-<tab>-NN-<upgrade>.png`:

| Key | What it holds |
|---|---|
| `tabs[].upgrades[]` | Each upgrade of Attack, Defense and Utility: `name`, the SDK's `stat` key and `categoryIndex` (by `in-run-upgrades.json`), the `card` as read (`value`, `price` as written and `priceCoins`, `maxed`, `sightings`), the `info` (`title`, `level`, `maxLevel`, `description`, OTHER DETAILS as `details`, its picture as `file`) and `titleMatchesCard` |
| `tabs[].notSeen` | The tab's upgrades never read whole on the page: locked, or not read |
| `tabs[3].weapons[]` | Each weapon: `name`, its save `slot`, its three boxes as `stats` (`label`, `value`, `cost` and `costStones`, or `maxed`) and its `info` (`description`, `stats`, `enhancements`); `newWeapon.stones` is the next weapon's price |
| `topBar` | The coins, gems and stones `before` and `after`, and whether they are `unchanged` |
| `export` | The copies kept, whether the game rewrote its export meanwhile, and if so what it counts as spent before and after (`spendRises`, empty when nothing was bought) |
| `refusals`, `notes`, `aborted`, `stopped` | Taps the guard refused, what went other than planned, and why the survey ended early if it did |

Lone figures are the recogniser's weak point here. It drops a lone short word in a whole list, so the
list is read two ways and a button still short is read again by itself. It never reads a lone 0 in
the game's font, in any cut or preparation: a figure that is one glyph drawn as a ring is taken as 0
(Health Regen, Defense Absolute and the two Level Skips at level 0).

```bash
./capture --workshop-survey                       # the Workshop read through; buys nothing
./capture --workshop-read out/workshop-<time>     # each kept picture as the survey reads it, with the taps the guard allows
pnpm workshop-check out/workshop-<time>           # the survey against TheTowerSDK
```

`--workshop-read` clicks nothing. For each picture it prints the page, each card, the taps the
survey would make and the guard's verdicts. It also sweeps every point of everything that buys, for
every kind of tap, and says if any would be allowed.

## The tower's stats

Each in-run upgrade card writes its stat's value above its price ("Damage 759.65K", "Critical
Factor x37.60", "Attack Range 69.50m", "Health Regen 3.49K/sec", "Damage / Meter x1.1215 / m"):
the stat as the game composes it from the workshop, the labs, the cards, the modules, the relics,
the perks and the battle's levels. TheTowerSDK builds the same figures from those parts. When
the tool drives the game, every look at the panel the tool makes anyway (each visit's, a gem taken) takes in
the cards it shows, and the battle's stats are written as a `towerStats` line in `events.jsonl`:
those shown since the last line, at the end of each visit to the upgrade panel (inside its pause),
when a rewrite of the game's export is taken in, when a battle ends and when the run stops. Each
stat has its value as written and as a number with its unit (`%`, `x`, `m`, `/sec`, `x/m`, `s`, or
none: a card writes metres and seconds where the Wave Info panel writes suffixes). The recogniser's
lookalikes are put right first (the baht sign for B, Cyrillic б for 6 and З for 3, Z for 2, a comma
for the point); a value still no figure a card writes ("69. .50m", split at its point) is not
taken, and the next look reads it again.

A card shows no level. `level` is one the screen gave with the value, and `levelBy` says how:
`max` (the card shows Max), `price` (its price at x1, which the levels gained this battle make; not
where a neighbouring level writes the same price), or `info` (the info pop-up opened from that card,
in the same pause). `counted` is the tool's own count of the stat's levels under `--upgrades`, where
it is not that level and the battle's levels are known: the export's level with the levels bought
and seen since, which lags the free levels. (It was once written as the level, and a value was
recorded beside a level minutes old, or the workshop's.)

Once a battle, at its set-up, where the game is paused already, the three tabs are read through
from top to bottom so that the stats no visit reaches are on record too: a `towerStats` line with
`why` "set-up", the `count` of stats read and the `seconds` it took (about 15 to 20, the game
paused). `--no-tower-stats-pass` leaves it out. The cards are named by the in-run upgrade table
(`in-run-upgrades.json`), which `./capture` writes.

The panel beside the Tier / Wave tile writes the tower's damage after a sword and its health
regeneration after a heart ("7.63M", "920/s"), the Damage and Health Regen cards' figures. They are
read from the picture each wave's look at the health bar takes, and from any look made with the
modal closed, and go on the wave's row as `towerStrip`.

```bash
./capture --upgrades-read out/<run>/peek-<time>.png   # each card's value, as a visit reads the panel
./capture --coin-bonuses-read out/<run>/peek-<time>.png   # the damage, regeneration and coin multiplier beside the tile
```

## Perks

A battle earns a perk every so many waves, and with the Auto Pick Perks lab the game takes it
itself, with no choice shown that a screenshot could catch. What the screen always shows is the
bar at its top, "806 / 858": the wave, and the wave the next perk comes at. The tool reads it at
home once a wave, after the turn (one small read, no click), and every half second while a new
number waits to be read a second time. When its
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

`--perk-list` (on unless `--no-perk-list` or `--no-stats`) reads it. After each perk, from home and with the game running, the
bar is tapped, the list filmed (see "Lists filmed") and the panel closed by its X. When the list has been read before in the battle, the top screen is
enough: what it shows new or changed is the perk just taken (`new` in the `perks` line, with `was`
for a value that changed). The first read of a battle, a read whose top screen shows nothing new,
and the read from the PERKS button when the battle ends go through every screen. A battle the tool
met part way is read in full at once. Each read is a `perks` line with `active` in the list's
order and a kept picture of each screen read. The names are matched to TheTowerSDK's catalog
(`perks.json`, written by `./capture` with `perks.ts`; `pnpm perks` does the same by hand): the
nearest name by its letters, so a misread letter does not make a new perk, with the row as it was
read kept as `raw`. "Unlock a Random Ultimate Weapon" is listed, once taken, as the weapon it gave
("Chrono Field unlocked"): the catalog has those lines too, one per weapon, from TheTowerSDK's
`listPerkUnlockTexts`, and such a row is perk 11 with the line as `unlock` and the weapon's index
as `ultimateWeapon`. Text that is no perk of the catalog is kept as read, with `"unmatched": true`.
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

**A perk that waits for the player.** With Auto Pick Perks off the game does not stop for a
perk: the bar says "New Perk" until one is picked. A wave is some eight seconds at x5 and the
modal opens for each wave's cycle, so the player can hardly get at the choice. Unless `--no-stats`, when the bar says
New Perk (`perkWaiting`), the tool pauses the game from home and taps the bar, which
opens the choice, and then waits, clicking nothing, until the bar shows its two numbers again or
five minutes are up. After a pick it reads the game's list of perks (the `perks` line, with
`"by": "player"`), sets the speed again and goes back home; the `perkChoice` line has
`picked`, the seconds `waited` and a picture of the choice (`perk-choice-<time>.png`). With
several perks waiting the choice is opened again while the bar still says so. If nobody picks,
the choice is closed by its X, the capture carries on, and the choice is opened again ten
minutes later if the bar still says New Perk. A perk is never tapped. This was written on
2026-12-04 from the bar's words alone: the choice itself had not been seen, and what closes it
is taken to be what closes the list.

The panel is a pop-up the tool knows (see Screens), so one left open is closed like any other.
`--perk-list` is on by default since 2026-12-05 (`--no-perk-list` turns it off). Until then it
had to be asked for, because it paused the game for a few seconds at every perk. It was run against the game on 2026-12-03 (a battle met part way: five
screens, 21 perks) and on 2026-12-04 (perks at waves 192, 300 and 450, each read from the top
screen right after it was taken, and the list read again at GAME STATS). If the tap opens nothing that names
a perk, or the panel will not close, the tool says so, keeps the picture, and does not open it
again that run.

```bash
./capture --perks-probe                   # open the list once, print what it shows, close it
./capture --perks-read out/<run>/peek-<time>.png    # the bar and the perks a kept picture shows
./capture --perks-read out/<run>          # the bar of each whole-window picture, and the perks they add up to
```

## Tournaments

**For the phone and the Mac app.** A tournament battle is shown by its league and its heat: Live
has the league's hexagon ("Gold League", "5+") in place of the tier's, the wave the heat next steps
up at, how many conditions it has and the last change of them, and the rank once the end box gives
it; the widgets and the run's notification write the tier as the game does ("5+"), and History
marks the battle with its league and rank (`tournament`, `league`, `rank` on each battle). From the
game's export the catalog has the account's tournaments (`catalog.tournament`: the league, the
highest, the tournament under way and whether a run has been entered in it, the last results), and
Start's Tournament card has them, with whether one is open (they open every Wednesday and Saturday
at 00:00 UTC) and how long until the next.

**Starting one.** Start's **Tournament** asks for one (`start` with `kind: 'tournament'`; the tool's
`--auto-start --tournament`): with the free ticket, or with none, one bought for at most the gems
the phone names (`--ticket-gems N`, asked first on the phone), never by an advert; after the battle
in hand ends (the farm's), or in its place. From the main menu (never with a battle in hand: a
farm's battle is ended through its own end box first) the tool taps the trophy while it says OPEN,
then the tournament screen's BATTLE. With a ticket in hand that starts the battle. With none the
game opens Buy Ticket with its price in gems (20 for the day's second extra ticket, 2026-12-12):
the tool buys it only when the price is within the gems allowed and held, and the battle starts
at once. Otherwise it presses Cancel and goes back to the main menu with nothing spent. The price
is read on two looks, and bought only when both say the same (since 2026-12-14: one reading that
drops a digit would pass a limit ten times too low); the gems allowed are 200 at the most, whoever
asks (the stepper, the agent and the tool each refuse more). The gems before and after, the price
and the league are recorded (`tournamentEntry`; `priceAgain` when the two looks differed). The screens were learned from
pictures kept with the tests (`Tests/Fixtures/main-menu-*.png`, `tournament-*.png`).

**After it.** A tournament the tool entered from a farm ends as below, and then its
box is closed by its OK and the farm started again, its tier and kind as they were. Any other
tournament's end ends the run, the box left for the player.

A tournament battle has no perks. The bar at the top of the screen is its heat: drawn in flames,
it says the wave and the wave the heat next steps up at ("751 / 800"), and a tap on it opens the
TOURNAMENT HEAT modal, not a list of perks. The modal has two tabs. Heat ("- Increasing Heat -")
lists the battle conditions in force, each with its level ("Knockback Resistance, Level 50:
Knockback force applied to enemies is reduced to 50.0%"); it ramps up with the waves. Overheat
("- Activate on Wave -") lists those fixed by the league, each with the wave it starts at ("More
Bosses, Wave 1: Bosses spawn every 8 waves instead of 10").

**Telling one.** The modal's title says "Tier 5 - Wave 753" in a tournament as in a battle of Tier
5, but the Tier / Wave tile on the battle screen writes the league as a tier with a plus, "Tier 5+",
behind a trophy. So a look at the battle screen with the modal closed (the set-up makes one before
anything else, and a gem taken, the upgrade visits and the perk reads make more) says the
battle is a tournament. So does the heat modal itself, if it is ever showing. It is said once and
recorded (`tournament`). From then on, in that battle:

- the bar is followed as the heat's, by its second number: each step is a `heatBar` line. Its first
  number is not always the wave (it read "2 / 20" at wave 10, and ran nine behind the title in the
  Intro Sprint), so it is not held to the title: each row keeps it as `heatBarWave`, and says
  `tournament: true`.
- nothing is done for perks: no `perkBar`, no list read, no choice offered, and no PERKS read at
  the end.
- it ends on a TOURNAMENT STATS box, not GAME STATS: the league ("Gold League"), the wave, what
  killed the tower, "currently at rank: 6", More Stats, the coins earned (and the ad's), and OK.
  It has no RETRY. Its rank comes a moment after the box ("currently at rank: ..." first), so it is
  waited for, ten seconds at most, and looked for once more after ROUND STATS (after a tournament's
  first battle it can take longer: the second entry of 2026-12-11 still said "..." after ten
  seconds); not shown by then, `battleEnded` says `rankShown: false`. The tool keeps it (`battle-ended-<time>.png`), records it as `battleEnded` with
  `by` "TOURNAMENT STATS", `league`, `rank`, `coinsEarned` and `adCoinsEarned` as written
  ("2.98M"), opens More Stats for ROUND STATS as at GAME STATS, and ends the run, with
  `--auto-restart` or without: another tournament battle takes a ticket. It taps nothing else,
  and leaves the box for you to close with OK.

**Reading the heat** (`--perk-list`, which reads what the bar opens). Once, as soon as the battle is
known to be a tournament, the bar is tapped from home, as for the list of perks (the game is not
paused), both tabs read (the tab it opens on first, then the other by tapping its tab), and
the modal closed by its X, left on the tab read last: it opens where it was left, and is not
switched back. Then again at each step of the heat, the Heat tab only (Overheat does not change):
a tap on Heat first if the modal opens on Overheat. Each read is a `tournamentHeat` line and a picture of each tab
(`heat-<time>.png`, `overheat-<time>.png`), and the log says what changed ("🔥 heat at wave 800:
Knockback Resistance 50 → 55"). A row is a condition's name with its level or wave at the right,
and the line or two under it that says what it does, kept as written. The names are folded onto
TheTowerSDK's battle conditions (`battle-conditions.json`, written by `./capture` with `names.ts`;
`pnpm names` by hand), the row as it was read kept as `raw`, and a name that is none of them kept
as read with `"unmatched": true`. A list longer than the modal shows is dragged to its end and
back. Only the bar, the tabs and the X are tapped; never the modal's (i).

This was written from the runs of 2026-12-04 at 21:42 and 22:27 (Gold league), where the tool did
not yet know the modal: it tapped the bar as the perks', took the modal for a screen it did not
know, and after a minute ended the run. Read again from the pictures they kept, the Heat tab says
Knockback Resistance 50 and Tank's Ultimate 80, and the Overheat tab Skip Decay, Skip Reduction -
Multiply and More Bosses, each from wave 1. The run of 2026-12-05 at 02:07 knew both, and showed
the end box: the tool took its "Wave 771" for the battle's tile and tapped it for eight minutes,
until it was stopped. The box is known now, from the picture kept of it
(`Tests/Fixtures/tournament-stats.png`).

```bash
./capture --heat-read out/<run>/heat-<time>.png   # what a kept picture of the modal shows, as the tool reads it
./capture --heat-read out/<run>                   # each picture of a run's folder that shows it
```

## Second Wind and Demon Mode

Second Wind (a card) brings the tower back at half health, with a shield for 10 to 40 seconds,
when a hit would end it. Demon Mode (a card) is turned on by hand, by its button on the battle
screen: 300 times the damage and no damage taken for 180 to 300 seconds. Each fires once a battle,
unless its lab makes it recharge (every 300 to 2,000 waves); in a tournament both stop after a limit.

**When each fires.** The STATS tab counts both, in its Counts section, and the frame each wave's
film holds on the Utility section has Counts under it: the two rows are read there by the
same rules as Utility's (glyph by glyph, or two readings of the recogniser that agree), and
written in the wave's row as `counts`. Each time a count rises is a
`secondWind` or `demonMode` line in `events.jsonl` and a line of the log ("💨 Second Wind fired at
wave 1234 (1st this battle)"): `wave` is the reading that first showed it and `since` the one
before, so it fired between them (one wave apart, since every wave's film reads them). A count the battle's
first reading already shows fired before the tool was watching (`beforeWatching`). A count read
lower than the last is held back, as Utility's are, so a misread makes no rise. The closing lines
list each battle's. This is always on when the tool drives the game: it reads nothing each wave's film does not
already take.

Until 2026-12-05 Utility was a visit away from Total Enemies, left out of waves too short for it,
and Counts was then only read at the ten-wave sweeps: in the tournament of 2026-12-05, with waves
of a second and a half, Second Wind was seen eleven waves after the reading before it, and Demon
Mode came half a minute after Second Wind. Every wave's film reads Counts now, so a rise is seen at
the next wave's turn.

**Demon Mode after Second Wind** (`--demon-on-second-wind`). A rise of Second Wind makes Demon
Mode due, and so does a battle met part way whose first reading shows Second Wind fired and Demon
Mode not. It is not tapped then: Second Wind leaves the tower at half its health, and Demon Mode is
kept for when the health falls under half again. From then until the tap the bar and the button
are read on every frame at home (the game draws about sixty a second; health comes back fast, so a
dip may show for a moment only). Every
reading of the bar that changes goes to `health.csv`. The button is tapped when it is enabled and a
reading shows the health under half: one whose max is the one the battle's readings agree on, or
two running with the same max (a misread max, or one just raised). Exactly half is not under. If
the bar cannot be read at all (no `health-glyphs.json`), or is not read for three seconds, the
button is tapped as soon as it is enabled, as before: held for a health it cannot see, the battle
could be lost with Demon Mode unused. Everything else goes on from home as before: each wave's
cycle still opens the modal for its four or five seconds, when the bar is out of sight, and an
upgrade visit pauses the game, so the health cannot fall during it. `demonModeArmed` marks the
watch's start. (Until 2026-12-05, when the tool stayed on STATS, the modal was kept closed for the
watch and STATS, WAVE INFO, Utility, the sweeps, gems and perks waited.)

**At the wave before a boss.** Where the battle's bosses come every 9 waves (Tier 14 and up: WAVE
INFO shows Boss 100% at waves 9, 18, 27 ...), the button is also tapped, enabled, once the wave
before the next boss begins; whichever of the two comes first. A T14 boss lands one hit and dies
to Thorns, and that hit takes the whole overheal buffer at once, so the health never shows under
half before the tower dies: in the nine T14 battles of 2026-12-06 to 11 Demon Mode never fired,
and on 2026-12-11 it was tapped at "health 0% (0 / 7.26B)". At level 1 Demon Mode lasts 180 s,
about five T14 waves, so tapped a wave ahead the boss's hit falls inside it. The next boss is the
first wave after the one Second Wind was seen at that the boss waves fall on, counted from the
last three boss waves the panel showed, which must be whole steps of 9 apart (one misread Chance
does not set it; a boss wave Wave Skip jumped or the panel missed is stepped over: the Rush run of
2026-12-11 saw bosses at 54, 72 and 81). The tap's `reason` is "boss due at wave N".
Tournaments, and tiers whose bosses come every 10 waves, keep the health rule alone: a T7 farm
dies to Ranged and Basic, where the tap at 48% fired Demon Mode (2026-12-09).

The button is the square right of the Nuke's, with a demon's horns in it, and it is found by its
frame's colour: a light pink in a magenta glow when it is enabled, a dull mauve when it is
disabled. It is disabled when Demon Mode is spent or recharging, and in a tournament through its
Intro Sprint (the run of 2026-12-04 21:42 showed it so from wave 10 to 740, and enabled at 751). A
disabled button is waited for (`demonModeWaiting`, once). A picture is kept before and after each
tap (`demon-<time>.png`, `demon-after-<time>.png`), and `demonModeTap` says why it was tapped
(`reason`, "health 43% (2.10B / 4.88B)"), the `health` read and how long it waited
(`waitedSeconds`); if the button still shows enabled it is tapped once more, and the `demonMode`
line that follows, with `byTool`, confirms it. With no button for three seconds while the battle
is in sight (the card is not in the preset, or Demon Mode was tapped by hand), that Second Wind is
given up. When neither the bar nor the button shows for two seconds (the battle has ended, a
pop-up), the run's own looks have the screen for three seconds before the watch goes on.

The card preset in use decides whether it can work at all: the game's export says which cards are
in use (`CardActive`), and `cards.json` (written by `./capture` from TheTowerSDK, with `names.ts`)
which of them are Second Wind and Demon Mode. When a recent export (six minutes or less) says the
card preset lacks either, it is off for the battle, and said once (`demonModeOff`). When it is not
known, the screen decides: Second Wind cannot fire without its card, and without Demon Mode's there
is no button.

What the button looks like while Demon Mode runs has not been seen: anything that is neither of the
two frames is not tapped.

```bash
./capture --find-demon out/<run>/peek-<time>.png   # where the button is in a kept picture, and whether it is enabled
```

## The health trace

One look a wave says where the tower's health stood as the wave began; it cannot show what
happens in between: regeneration through the cooldown between waves, a Vampire's drain, a Ray's
shot, a recovery package's heal, what a rise in max health does to the current. TheTowerSDK's
survival model assumes each of those.

At home on the battle screen (see "What the tool does to the game") the bar is read on every
frame, and every change goes to `health.csv`: the trace is always on, but for the four or five
seconds of each wave the modal is open for its film. `--no-health-trace` writes the bar once a
wave instead. (Until 2026-12-05 it was an experiment, `--health-trace K,M`, that kept the modal
closed for K waves every M and left those waves without rows; the option is refused now.)

## Round stats

When a battle ends on its GAME STATS box, the tool (unless `--no-stats`) taps MORE STATS, which opens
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
pop-up over it (All Coins Bonuses, read at a battle's set-up and otherwise closed; Perks, Round Stats, a tournament's Tournament Heat: closed by its
X; an upgrade's info, read and closed by a tap outside it), the main menu, or unknown. The main menu on two looks running ends the run at
once; a screen with no name is kept as `unknown-<time>.png` (once for each) and nothing is clicked
on it. A minute of nothing known still ends the run, as before.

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

## When readings are incomplete

- **Every reading incomplete on some tier or account:** an enemy-specific lab or battle condition
  can make cells differ that the checks expect to match. `--no-cross-checks` turns those off;
  `--no-sequence-checks` is for a battle condition where a skip counter can fall.
- **`stale` is `yes` in the CSV:** the panel's wave is behind the wave in the battle's header, so
  the panel is not updating while open. Use `--reopen` (see `--where`). (Not in a tournament: the
  bar there is the heat's, kept as `heatBarWave`, and no row is called stale by it. Every row of the
  tournaments of 2026-12-05 was, by a bar nine behind the title.)
- **The matcher passes everything to the vote:** the window size has changed. Rebuild the templates.
- **STATS incomplete for a stretch:** look at the kept `-stats.png` files and `stats.csv`; the type
  rows did not add up to the total.
- **Utility missing or `utilityComplete` false for a stretch:** look at the kept `-utility.png`
  files and the `suspect` column of `utility.csv`. "not in view" means the film's stop did not put
  the section in view (a row the game has added above it moves it); a film dropped now and then
  leaves its wave without one.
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
| `main.swift`, `Usage.swift` | The call that starts the program, and the option list `--help` prints. |
| `Options.swift` | Options and their parsing. |
| `State.swift` | The program's state, in six groups, each with its owner written on it. |
| `GameWindow.swift` | Finding the window, screenshotting it, clicks. |
| `VoteReader.swift` | The text recogniser, the vote, and the checks and repairs on a reading. |
| `GlyphMatcher.swift` | The glyph matcher and its templates. |
| `GlyphLearner.swift` | What the matcher learns from the vote, and the learned file. |
| `StatsReader.swift` | The STATS tab. |
| `Utility.swift` | The Utility section, read every wave: its reader and checks, the driver's visit, and what the row says. |
| `GameDriver.swift` | Driving the game: looking, clicking, the set-up and the probes. |
| `Upgrades.swift` | `--upgrades`: the export, each stat's level, presets, and what to buy. |
| `UpgradePanel.swift` | `--upgrades`: the upgrade panel read and worked, and its probes. |
| `UpgradeInfoPopUp.swift` | An upgrade's info pop-up (a tap on a card's name): its level, max level and OTHER DETAILS read, logged and closed. |
| `WorkshopPage.swift`, `WorkshopUltimate.swift` | `--workshop-survey`: the Workshop page read (its tabs, cards, prices, the multiplier, the locked groups' buttons), and the Ultimate tab and a weapon's info. |
| `WorkshopGuard.swift` | What the Workshop survey may tap: the purposes, the zones nothing may tap, the verdict, and the checks that nothing was bought. |
| `WorkshopSurvey.swift` | The Workshop survey itself, the way its looks are read, and `--workshop-read`. |
| `RoundStats.swift` | ROUND STATS at a battle's end. |
| `CoinBonuses.swift` | The coin multiplier beside the tile, and the All Coins Bonuses pop-up read at the set-up. |
| `Home.swift` | The battle screen as home: the watch of each frame, each wave's cycle (STATS filmed, WAVE INFO), what is done from home, the speed governor. |
| `ListFilm.swift` | A list filmed as it is dragged: the presses, the frames read as they come, whether they cover it, its rows put together. |
| `UpgradeFilm.swift` | The upgrade panel's lists filmed: where each card stands, and a card found by that map. |
| `Survival.swift` | The survival rows (Damage Taken, Bonus Health Gained, Health Regenerated, Damage Blocked), read from each wave's film of STATS. |
| `TowerStats.swift` | The tower's stats as the upgrade cards show them: each card's value, the log of the battle's, and the pass of the three tabs at the set-up. |
| `Perks.swift` | Perks: the catalog and its matcher, the bar that says when one was taken, the list that names them. |
| `Pipeline.swift` | The reading lanes and what they hand to the writer. |
| `Records.swift` | CSV and JSONL lines; one row per wave, in order. |
| `Run.swift` | The modes and the capture loops. |
| `Output.swift`, `CaptureModel.swift`, `DashboardData.swift` | The log, and what the dashboard shows. |
| `DashboardProtocol.swift`, `DashboardSnapshot.swift` | The dashboard's frames: what the Mac app and the phone are told to draw. |
| `RemoteProtocol.swift`, `RemoteLink.swift`, `RemoteCommands.swift` | What the Mac agent is told for the phone's app, the line to it, and the phone's commands the capture thread does (`--remote`, `--history-json`). |
| `Replay.swift` | A finished run read back for `--replay`; a run of several folders as one. |
| `RunLibrary.swift` | Every run under `out/`: a folder read quickly into its battles, folders joined into runs, a run opened to be looked at, `--browse`. |
| `capture` (beside `Package.swift`) | Builds the tool and the dashboard, writes the upgrade table and the perk catalog, keeps the Mac awake, and starts the tool again after a crash. |
| `in-run-upgrades.ts` | Writes the in-run upgrade table from TheTowerSDK. |
| `perks.ts` | Writes the perk catalog from TheTowerSDK. |
| `sdk-fixtures.ts` | Writes TheTowerSDK's fixtures from runs (`pnpm sdk-fixtures`): the Wave Info panel, the STATS counts, and the kinds in `sdk-fixture-kinds.ts`. |
| `sdk-fixture-kinds.ts` | The fixture kinds beside the panel and the counts: tower stats, coin bonuses, upgrade info, STATS sweeps, survival rows, round stats, perk reads and the game's clocks. |
| `sdk-handoff.ts` | Hands every run to TheTowerSDK's `fixtures/mechanics` the same way each time, and keeps its manifest (`pnpm sdk-handoff`). |
| `sdk-check.ts` | Puts a run's figures beside what TheTowerSDK predicts for them (`pnpm sdk-check`). |
| `workshop-check.ts` | Puts a Workshop survey beside TheTowerSDK (`pnpm workshop-check`): max levels, prices, values, weapon stone prices and values. |
| `sdk-compare.ts` | What the two checks share: a figure as the screen writes it, whether a prediction is it, and the account a Workshop row is worked out with. |
| `run-battles.ts` | Which battle each event of a run is of, for the two above: by time, for a run whose events do not name every battle its readings have. |

```bash
pnpm install    # the upgrade tests read the SDK's workshop table from node_modules
swift test
pnpm check      # every check there is, one after another (tools/check.sh); --no-swift leaves the Swift tests out
```

`pnpm check` is the agent's types and tests, the app's types and tests, the push function's tests,
`./capture`'s restart loop and the tool's tests. The same runs on GitHub for every push to main
and every pull request (`.github/workflows/check.yml`), where the database's rules are tested
under its emulator and a live capture is not disturbed: a build at full speed has stalled a
capture's text recognition, so with one running leave the Swift tests to GitHub (`--no-swift`).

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

### What the tool tapped

Every look comes in, and every tap, burst, drag and turn of the wheel goes out, by one door
(`GameIO.swift`, since 2026-12-14). Each thing sent is a line of `taps.jsonl` in the run's folder:
when, its `kind`, what it was for (`purpose`: `step` for a tab or a close button, and by name the
ones that spend or end something: `ticket`, `surrender`, `retry`, `start`, `upgrade`, `gem`,
`demon`, `speed`, `list`), where in the window (`across`, `down`), how many clicks, the wave's
title, and whether it was `sent`.

`./capture --observe` is the run that drives the game with nothing sent: it goes through every
step, and each tap it would make is written down as not sent. The game does not answer a tap it
did not get, so it shows what the tool would do first on each screen it meets, not a battle played.

A test puts a run of screens in the game's place (`withScriptedGame`) and reads the taps back.
Entering a tournament is held this way (`GameIOTests`): by the trophy and BATTLE with a ticket in
hand, a ticket bought only at a price read the same twice, none beyond the gems allowed or from a
box the tool did not open, nothing tapped with a battle in hand. The loops that also read the
window's picture themselves (the pause at a battle's start, the upgrade panel, the way back) are
not yet run this way.

### Making room

`./capture --prune out` (or `--prune out/<run>`) takes the pictures of complete readings out of
finished runs: a panel's picture that its row of `readings.jsonl` calls complete, and a STATS
count's that `stats.csv` calls complete, but for every fiftieth wave's. They are most of what a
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

The recogniser gives one candidate a word and no more (`topCandidates` returned a single one for
every one of 12,610 words of 148 kept pictures, with language correction off), so there are no
second readings to choose among. Its confidence is 1 for all but seven words in a thousand, and
the rest are nearly all words made of half a row or a drawing: such a figure is not taken
(`Word.doubted`).

## TowerCollect and TheTowerSDK

TowerCollect is a companion to [TheTowerSDK](https://github.com/BeardedUnicorn/TheTowerSDK), a
TypeScript SDK of The Tower's game data and save files. The tool's tables of the game come from the
published [`@beardedunicorn/thetowersdk`](https://www.npmjs.com/package/@beardedunicorn/thetowersdk)
package, written as JSON by `./capture`: the in-run upgrade table (each upgrade's name, tab, highest
level and cash prices, `in-run-upgrades.ts`), the perks (`perks.ts`), and the cards and battle
conditions (`names.ts`). So a value corrected in the SDK reaches the tool with the next `pnpm install`. In the other
direction, the SDK's Wave Info test fixtures (tiers 1 to 12) were read with TowerCollect.

`pnpm sdk-fixtures` writes those fixtures from runs, in the shape of the SDK's
`fixtures/mechanics/wave-info-panel-t8-readings.fixtures.json`, two files a battle:

- `wave-info-panel-[tournament-]t<tier>-readings.fixtures.json`: the panel at each wave read
  (complete readings only), the waves the game showed that have no reading (`missingWaves`; the
  ones its Wave Skip card skipped are neither), the account the battle was played with (read from
  the export copies with the SDK), its perks, and for a tournament its heat;
- `enemy-counts-t<tier>[-tournament].fixtures.json`: the STATS count of each enemy type as each
  wave ended, and what the wave added.

Runs that meet one battle part way (a capture started again) are joined into it. The battle with
the most readings of each tier gets the plain name, the others the time each was first met: its
run's name, or for a later battle of a run (under `--auto-restart`) its first reading's time
(`…-2026-12-06T03-43-18`); `--sdk` names the SDK's fixtures folder, so a name already there gets a
time too. The perk note holds the panel to what trade-off perks would show: Boss health 20 times
Basic, Boss speed the Protector's, Ranged attack Basic's, and Basic health and attack neither
falling below three quarters of the reading before nor more than doubling between readings at most
three waves apart; each step found is told with the perk the list of perks first shows there.

Before commit 9c73688 a battle the tool did not start went on as the one before in every event,
sweep and export copy's name, while the readings counted it. A run whose events do not name every
battle its readings have has its events put in battles by time (`run-battles.ts`): each battle from
its first reading, or from an event before it titled at its first wave. `sdk-fixtures` says so in
the provenance, `sdk-check` in its table and in a `{"kind":"battles"}` line.

```bash
pnpm sdk-fixtures out/2026-12-04T15-08-03 out/2026-12-04T19-08-59 --sdk ../TheTowerSDK/fixtures/mechanics
```

Beside those two it writes one file a battle of each kind the battle has rows of
(`<kind>-t<tier>[-tournament][-<time>].fixtures.json`, `sdk-fixture-kinds.ts`), each the game's
text as read, with the panel's provenance:

| Kind | From | What the SDK can hold to it |
|---|---|---|
| `tower-stats` | `towerStats`: each upgrade card's value and level | The composed stats every model starts from |
| `coin-bonuses` | `coinBonuses`: the multiplier and All Coins Bonuses | `computeTotalCoinBonus` row by row |
| `upgrade-info` | `upgradeInfo`: level, Max Level, OTHER DETAILS | The Death Wave health curve; Berserker |
| `stats-sweeps` | `stats-sections.jsonl`, one sweep every 10 waves | Damage by source, coins by source, Killed With Effect Active |
| `survival-rows` | each wave's `survival` | The survival model's hit curves and layers |
| `round-stats` | `roundStats` at the battle's end | The export's battle record |
| `perk-reads` | `perks`: the list of perks as read | `perkWaves`, trade-off perks |
| `game-clock` | `gameExport`: the export's game and real clocks | `realGameSpeed` |

An upgrade-info read whose level is above the pop-up's own Max Level was misread, and is left out
with a note. `--panel-only` writes the first two kinds alone.

`pnpm sdk-handoff` does the whole handoff the same way every time. With no runs named it takes
every run under `out/` (so a battle carried over several runs is joined), writes every kind into
`out/sdk-handoff/`, and compares each file with the SDK's:

```bash
pnpm sdk-handoff --sdk-repo ../TheTowerSDK                   # the plan: new, differs, the same
pnpm sdk-handoff --sdk-repo ../TheTowerSDK --apply           # copy the new files
pnpm sdk-handoff --sdk-repo ../TheTowerSDK --apply --update  # and replace the ones that differ
```

A file that differs is replaced only with `--update`, because the SDK's tests pin the counts of
the fixtures they read and some notes there were edited by hand; the plan names the tests that
read each one. `--apply` keeps `fixtures/mechanics/towercollect-fixtures.manifest.json`: each
battle by its key (its first run, and its battle number where the run has more than one), its tag
and its files. A battle already in the SDK keeps its name on the next handoff, found by the
manifest or, for one written before it, by the run its panel fixture's provenance names. The SDK's
`tests/mechanics/towercollect-fixtures.test.ts` checks every file the manifest lists. A battle the
panel read over fewer than 10 waves is left out (`--min-waves`).

TheTowerSDK is public, so the handoff never copies a run whole. Each file goes over trimmed: its
description, provenance and notes, a `trimmed` summary (how many rows, which waves), and of its
rows only the fields the SDK's tests read, as the manifest's `keep` names them by kind (`wave` is
always kept with them; a dotted path keeps part of a row, such as `sections.Battle Report`):

```json
"keep": { "game-clock": ["gameplayTime", "realTime"] }
```

A kind `keep` does not name goes over with no rows. A test that needs more adds the field to
`keep`, and the next `pnpm sdk-handoff --apply --update` writes it. The full files stay in
`out/sdk-handoff/` on this Mac. A file already in the SDK that one of its tests names (the panel
and counts of the battles handed over before the manifest) is left as it is.

`pnpm sdk-check` puts what a run recorded beside what the SDK predicts for the same inputs (the
panel's tier, wave and skip counters, and the account in the export copies), and writes each
disagreement to `out/<run>/sdk-check.jsonl` (or `<folder>/<run>.sdk-check.jsonl` with
`--out <folder>`) with a summary line per check. Every predicted figure
is an SDK export's; the perk-wave check alone applies the SDK's stated rule, as it has no function
for it. A run that may still be being written is left alone. A tournament is checked as its league,
read from the game's export: TheTowerSDK has the Gold league's panel from 3.10.0, and gives any other
its tier's. Its Boss row is compared only on a wave that follows the one before: the Intro Sprint
shows a boss on every wave it shows.

- Exact: `waveInfo` (spawn rate, chances, elites, bosses, fleets, every row's speed and mass, and
  Basic health and attack), `perkWaves` (each `perkBar`'s waves), `prices` (each `upgradeBought`
  against the in-run price table), `levelSkips` (the Utility skip counts against the SDK's
  simulation), `gameCounters` (STATS and Utility against the counters in the game's own export).
- Measured, with a 95% interval beside the SDK's figure: `rates` (free upgrades, recovery packages,
  wave skips), `gameSpeed` (game seconds per real second, and wave length), `enemiesPerWave`.

```bash
pnpm sdk-check out/2026-12-04T15-08-03 out/2026-12-05T02-45-46
```

`pnpm workshop-check` does the same for a Workshop survey (`--workshop-survey`). It calls the SDK
with what the survey read off the screen. From the export copy kept beside it, it takes only the
account: each tab's Workshop Discount lab, and what adds to a row's value. It checks:
- each info's Max Level against `WORKSHOP_IMPORT_CATALOG`;
- each card's x1 price against `computeWorkshopUpgradePrice` at the info's level, with the tab's
  discount;
- that a Max card is at its max level;
- each card's value against `computeWorkshopScreenValue`;
- each weapon box's stone price against `uwStoneChartData` (the level it is the next price of is the
  box's level), and the box's value against the chart's at that level;
- the New Ultimate Weapon price against `getNextUltimateWeaponStoneCost`.

It writes `workshop-check.jsonl` beside `workshop.json`, in `sdk-check`'s form. Every description
read goes in as a `description` line: the SDK has no table of them. On the survey of 2026-12-07
(game build 1320), every max level, price, Max card, weapon stone price and the next weapon's price
agreed with the SDK. Three card values did not:
- Damage: the SDK leaves out the Damage card;
- Orb Speed and Death Defy: the SDK leaves out module substats.

Five weapon values were above the chart's, which is the bare ladder with no lab, relic or module.

## Privacy

Everything the tool writes stays on your Mac, in `out/` beside this file: screenshots and readings
of your own game. `.gitignore` keeps them out of git, with the drawings learned from your runs, your
upgrade presets and the generated upgrade table. The tool makes no network requests (the first
`swift build` and `pnpm install` fetch their packages).

The phone link is the one exception, and only while it is on: the agent sends the run's figures,
its graphs' data and the summaries of your past runs to a Firebase database, which only the account
you sign in with can read, and whoever owns the Firebase project. No screenshot leaves the Mac.
With the link off (the Mac app's switch), the agent serves the Mac app on 127.0.0.1 alone, and
nothing leaves the Mac.

## License

MIT. See [LICENSE](LICENSE).
