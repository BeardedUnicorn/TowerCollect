# What a run writes

Every file of a run's folder, `out/<start time>/`, and what is in it. Part of [TowerCollect](../README.md); the other pages are listed there.

## What it writes

Everything goes to `out/<start time>/` beside this file (or to `--out`). That folder is a player's
own game and is kept out of git. (`out/presets-backup/` is no run: it has the upgrade presets as they were before each save from the
Mac app's editor.)

| File | What it holds |
|---|---|
| `run.json` | What the run was made with, written once at its start: `schema`, the tool's `commit`, the `arguments`, the reader, the look interval, the game speed, the window's size, the start time with its zone, and the game's build (`gameVersion`, from its export), and `sdkVersion`, the TheTowerSDK the catalogs it names things by were written from. A start after a crash adds `relaunch` (`count`, `reason`) and, when the folder before it was written to within five minutes, `continues`: that folder's name, the run this one carries on. |
| `continues` | Only in a folder started by hand in the middle of a battle the folder before it was in: that folder's name, written at the first wave, when the wave showed it (see "Runs and battles"). |
| `readings.jsonl` | One line per wave: tier, wave, every enemy's five values as the panel wrote them, active enemies, spawn rate, the two skip counters (absent where the panel does not show them, and the row then has `skipCountersShown: false`, since 2026-12-17), `complete`, which reader read it, and `stats` (the STATS counts for that wave) when there are any, with `statsMore` (the other rows on that screenshot, under the game's own names; `statsMoreRaw` says which were changed, see "Names"). Where the wave stands: `battle` (1, 2, … under `--auto-restart`: a wave lower than the row before's begins the next, and since 2026-12-22 so does the first wave after an end that was seen, whatever its number; where the driver counts another, the one events, sweeps and export copies say, the row has it as `driverBattle` and the log says so) and `wavesSkippedBefore` (wave numbers the title jumped over to reach it, seen as it happened) or `wavesUnseenBefore` (wave numbers that went by while the tool was away from the title: skipped, or played unseen), and `wavesPassedOver` (waves after it the tool let by, which the row covers too: see "A wave number with no row"). When its figures were taken: `statsCapturedAt` (the count's screenshot, to the millisecond) and `waveSeconds` (how long the wave showed, less any pause the tool made). What the battle was: `tournament: true` in a tournament (its rows keep the tier it began on; a title that said another, as at its end, is in `tierRead`, since 2026-12-22), with `heatBarWave` (the first number on the bar above the modal, which there is the heat's and not the wave: it is not held to the panel, and no row is called stale by it), `gameSpeed`, the speed the game's control last showed, and `coinMultiplier`, the coin multiplier the battle screen showed at the battle's set-up (see "The coin multiplier and All Coins Bonuses"). The tower's damage and regeneration as the battle screen showed them on the wave's look with the modal closed: `towerStrip` (`damage`, `regen`, each with its value, and `capturedAt`; see "The tower's stats"). And how the capture went: `tabVisitSeconds` (time away from STATS at WAVE INFO), `readerSeconds` (what the reader took), `readSeconds` (screenshot to written row, which waits for the wave to end) and `learned` (drawings learned so far). A count that was read after its wave's row had been written is a line of its own, `"kind": "lateStats"`, with the `battle`, `tier` and `wave` of its row and the row's `stats` fields; one with `"confirmedBy": "roundStats"` is a battle's last count that did not read completely and that the game's ROUND STATS gave the same Total Enemies for. A row whose wave was under way when the run stopped has `"statsAt": "stop"`: its count is part of the wave. |
| `readings.csv` | The same waves as a table: the twelve chances, Basic's health, attack, speed and mass, the counters, and `battle` last. |
| `stats.csv` | One STATS reading per wave, the one written with the wave (complete or not): Total Enemies, the twelve types, Summoned Enemies, and `battle` last. |
| `utility.csv` | Unless `--no-stats`, one line per wave the Utility section was read for (the wave's row in `readings.jsonl` also has `counts`: the Counts section's Second Wind and Demon Mode, read on the same screenshot): `RecoveryPackages`, `FreeAttackUpgrade`, `FreeDefenseUpgrade`, `FreeUtilityUpgrade`, `EnemyAttackLevelsSkipped`, `EnemyHealthLevelsSkipped` (running counts for the battle, as written), with `complete`, `reader` and `suspect`. The same goes into the wave's row of `readings.jsonl` as `utility` (an object keyed by the game's row names), `utilityCapturedAt` (to the millisecond), `utilityReader` (`glyph` or `vote`), `utilityComplete`, `utilitySuspect` (counts left out, and why) and `utilitySkipsDiffer` (see "Utility, every wave"). A run made before 2026-12-05, when Utility was a visit away from Total Enemies, also has `utilityVisitSeconds` (how long the list was away for it) and `utilityOverran` (the wave turned meanwhile). It is a file of its own because these counts have their own screenshot and time; `stats.csv` stays one Total Enemies reading a line. |
| `survival.csv` | Unless `--no-stats`, one line per wave the survival sections were read for (see "The survival rows, every wave"): Damage Taken (`Tower`, `Wall`), Bonus Health Gained (`From Death Wave`), Health Regenerated (`Lifesteal`, `Tower Health Regen`, `Wall Health Regen`, `Recovery Packages`) and Damage Blocked (its eight layers; The Dome is there from game build 1320), running totals for the battle as written, each column named `Section.Row`, with `complete`, `reader` and `suspect`. The same goes into the wave's row of `readings.jsonl` as `survival` (keyed `Section/Row`), `survivalCapturedAt`, `survivalReader`, `survivalComplete` and `survivalSuspect`. (In a run made before 2026-12-05, a wave whose visit left the survival leg out for want of time has `survivalSkipped`.) |
| `events.jsonl` | What happened that is not a wave's reading, one line each: the screen changed (`screen`, with `from` and `to`), a look for the ad gem (`gemLook`, `adGems`), each wave's film of the whole STATS list (`statsSweep`), the battle's end (`battleEnded`: `by` the box it ended on, GAME STATS or TOURNAMENT STATS, the `wave`, `tier` and `killedBy`, and on a tournament's box its `league`, `rank`, `coinsEarned` and `adCoinsEarned`, or `rankShown: false` when the box still said "currently at rank: ..."; a rank that a look after ROUND STATS finds is a `tournamentRank` line of its own), a battle left for the main menu and not resumed in ten minutes, or, since 2026-12-22, for a screen the tool did not know for a minute (`battleLeft`; then `by` is "nothing known for a minute", with the `screen` and its `seconds`. Until then that was a `battleEnded`), the upgrade preset chosen or changed (`upgradePreset`), a visit to the upgrade panel (`upgradeVisit`) and each upgrade bought on it (`upgradeBought`), what the game's export said of the battle (`gameExport`, every five minutes under `--upgrades`: the perks picked, the game's own count of waves skipped, every stat's level, its clocks), a look behind the modal at a wave that stood (`stallCheck`, with the speed it saw and whether it set it; until 2026-12-05), a Mac that slept (`slept`), an upgrade's info pop-up read (`upgradeInfo`: its `level`, `maxLevel`, the `wave`, the OTHER DETAILS rows as `details`, each figure with the recogniser's lookalikes put right ("x5,47" is x5.47, "xб.16" x6.16), a row whose figure is still none a card writes in `detailsMisread` as read, and `why` it was opened: "before buying", "found open", or "survey" for the schedule and `--info-survey`; see "Buying upgrades"), a perk taken (`perkBar`: the `wave` it was seen at, the wave it was due at as `before`, the wave the `next` comes at, and `taken`, the battle's count so far) and, with `--perk-list`, the game's list of the battle's perks (`perks`: `active`, each with the catalog's `perk`, `index` and `pool` and the row as it was `raw`; `carried`, since 2026-12-22, the names of those this read did not see and kept from the one before; `new`, what the read before did not have or had with another value, then with `was`, and `by`, `auto` or `player`; and `autoPick`, the panel's box). In a tournament (see "Tournaments"): `tournament` once, when the battle is known to be one (its `tier`, "5+", and what showed it, `by`); `heatBar` for each step of the heat (the wave the `next` step comes at, and the one `before`); and with `--perk-list`, `tournamentHeat`, the heat modal as it was read (`heat`, each condition's `name`, `level` and `text`; `overheat`, each `name`, `wave` and `text`; `changed`, the conditions new since the last read or at another level, with `was`). Each time Second Wind or Demon Mode fires (see "Second Wind and Demon Mode"): `secondWind` and `demonMode`, with the battle's `count`, the `wave` of the reading that first showed it and the wave of the one before (`since`), `beforeWatching` for one the battle's first reading already showed, and for Demon Mode `byTool`; and with `--demon-on-second-wind`, `demonModeArmed` (Second Wind seen, the health watched from then), `demonModeTap` (each tap of the button, or the watch giving up, with how it showed before and after, the `reason`, the `health` read and `waitedSeconds`), `demonModeWaiting` (due, and the button disabled), `secondWindOnBar` (Second Wind seen on the health bar, ahead of the count), `demonModeGuard` (a tournament's overheal gone: no wave filmed from this `wave` until the tap), `demonModeSpeed` (the game slowed to x1 for the watch and set back, `from`, `to` and `why`), `demonModeButton` (the button changed while it was watched: `button` enabled, disabled or none, with the `wave` and `health`) and `demonModeOff` (the card preset in use lacks a card). When a battle ends on its GAME STATS box, `roundStats` has the game's own account of it: every section of the ROUND STATS panel as `sections` (Battle Report with the game and real time, coins and cells earned and per hour; Records; Damage; and the rest), with `wave`, `tier` and the kept pictures. A figure there that the recogniser read with its letter as a digit (`542.789` for `542.78q`: three decimals, which the panel never writes) is spelled from its glyphs instead; one the drawings cannot spell is left unread (`""`) and listed in `misread` with the text as read, since a letter guessed wrong is a figure a thousand times off. Every line says its `battle`. A `statsSweep` or `upgradeVisit` line has `pausedSeconds`, the part of its `seconds` the game stood paused for. A pause of yours (`p` to `u` on the dashboard) is `playerPause`: its `seconds`, whether the game was `paused` (then `pausedSeconds` too) and whether its speed was set again (`speedSet`). A `statsSweep` line's `rows` counts the rows under the game's own names (144 when the list is whole); `rowsRead` counts them as the recogniser wrote them, a misread name twice; and `missing` names the rows of the list the sweep lacks (in its line of `stats-sections.jsonl` too). A `statsSweep` line also has `wavesNotShown` (wave numbers the title has jumped over this battle, seen as it happened) and `wavesUnseen` (those that went by while the tool was away) beside `wavesSkipped` (the game's own count): the game's lies between the first and the two together. The tool's two are as of `wavesCountedTo`, the title it saw when the sweep was made, and the game's as of `sweepWave`, the sweep's own title, which can be a wave or two on. A visit to the upgrade panel made because the cash at the top left buys something is `upgradeVisit` with `why` "cash". Until 2026-12-05, `--health-trace` marked each window's start and end with `healthTrace`, and `survivalOff` said the survival rows were given up. The tower's stats as the upgrade cards showed them: `towerStats` (`why`: "set-up", "visit", "export", "battle end" or "stop"; `stats`, each upgrade by name with its `value` as written, its `number` and `unit`, `level` with `levelBy`, `counted`, `maxed`, `tab`, `wave` and `at`; see "The tower's stats"). Before a Dissonant run the tool starts, `cardsSet` says how its cards came out (since 2026-12-15: the card `preset`, the tab `disabled`, the cards `put` in and taken `out`, those `missing`, whether it is `done` and `why` not, `seconds`), and `cardPreset` a change of the preset itself (`to`, and `by`: "remote", "Dissonant run" or "after a Dissonant run"). A switch of the Workshop preset is `workshopPreset` (since 2026-12-17: `to`, `by` "remote"). Where an upgrade preset asks for a card to be swapped after Demon Mode (since 2026-12-16), `cardSwap` is each try (the card `out` and the one `in`, whether it is `done`, how the cards stand at its `end`: "swapped", "putBack", "unchanged" or "empty"; `why`, the card `preset`, the `wave`, the `demonModeWave` it is counted from, `tries`, `pausedSeconds`, and a picture as `file` where a slot may be empty or the screen would not close), `cardSwapOff` says once why none is made, and `cardSwapUndone` how the card was put back after the battle (`done`, `why`). At each battle's set-up, `coinBonuses` has the All Coins Bonuses pop-up as it was read, and a coin multiplier that changes later in the battle is a `coinMultiplierChanged` line (see "The coin multiplier and All Coins Bonuses"). A battle the tool ended for a command is `surrendered` (`by`, and since 2026-12-15 `button`, the name the menu's button had: "EXIT BATTLE" or "END ROUND"). |
| `cash.csv` | Unless `--no-stats`: the cash and the coins at the top left of the screen, one line for every reading of them (see "The cash and the coins"): when, tier and wave, each as the game wrote it and as a number, how it was read (`crop` or `look`), and why a figure was set aside if it was. The wave's row in `readings.jsonl` has `cash`: the cash and coins at the wave's last reading (`cash`, `cashValue`, `coins`, `coinsValue`, `capturedAt`), `looks`, `setAside`, and `coinsGained` since the row before in the same battle. |
| `summary.json` | Every run: each battle of the folder in the figures a coach plans by, worked out from the files here the same way each time (`Summary.swift`). Written at each battle's end (after ROUND STATS, a rank found later, or the next battle's start), every ten minutes of a battle (at background priority, off the driver), and when the run stops; whole or not at all. It has `schema` (1), the run's `commit`, `gameVersion`, `startedAt`, `continues`, and `battles`, one entry each: `tier`, `tournament` (with `league` and `heat`), `firstWave`, `lastWaveRead`, `wavesRead`, `wavesPassedOver`, `metPartWay`, `collect`, `end` (`wave`, `killedBy`, `by`, `league`, `rank`, `playerEnded`), `report` (the Battle Report from ROUND STATS, else the last pass through STATS, with times in seconds and figures as numbers, and its `source`), `realGameSpeed` (from the export's clocks), `gameBuild`, `cash` (earned, and per real minute over the battle and between the last two exports), `waveSkip` (the game's own count), `coinBonus`, `deathWaveHealth`, `enemiesPerWave`, `towerStats` (the cards as the battle showed them), `perks`, `survival`, `cardPreset`, `upgradePreset`, `gems`, `upgrades` (levels and cash by stat), `secondWind`, `demonMode`, `gameSpeedRaised`, a `curve` (a point every 100 waves: time, cash, coins, maximum health, enemies, the skip counters, free upgrades) and `warnings` (what was not read). The names are those of the tower-pro-coach skill's `towercollect_runs.py --json`. A battle carried over several folders is a piece in each, and the first piece's folder is named by the next's `continues`. `./capture --summary-json out/<run>` (or `--summary-json out`, every run) writes it for a run made before, without the game. |
| `timings.json` | Every run: how long each part of the capture took (each label with its `count`, `seconds` in all, `meanMs` and `longestMs`), so runs can be set beside each other. See "How long things take". |
| `health.csv` | Unless `--no-stats`: the tower's health bar, one line for every look that showed it (see "The tower's health"): when, tier and wave, current and max as the game wrote them and as numbers, which reader, and why the reading is suspect if it is. |
| `health-trace.csv` (until 2026-12-05) | With `--health-trace K,M`: one line for each change of the tower's health bar while a window of the trace was open, read on every frame: `capturedAt`, the `wave` the perk bar said, `current` and `max` as the game wrote them and as numbers, and the `reader`. See "The health trace". |
| `stats-sections.jsonl` | Unless `--no-stats`: one line per wave's film of the whole STATS list, every section's rows as text, under the game's own names (see "Names"); `sectionsRaw` and `sectionsFlagged` when a name was changed. Since 2026-12-22 a running total is held to the battle's totals before it (see "Running totals"): `sectionsMended` maps a row whose figure was put right to what was read, and `sectionsMisread` one that nothing settled, whose figure is then `""`. |
| `corrections.jsonl` | A run that `--mend` or `--repair` went through: a line for every figure changed, with what it was, the rule and the evidence. The originals of a repair are in `out/repair-backup/<day>/<run>/`. See "Repairing a finished run". |
| `exports/` | Copies of the game's own export (`tool_export.json`), so the run carries the account it was played with. See below. |
| `capture.log` | Every line the tool said, without colour. |
| `*.png` | Screenshots. With `--save-all`, one per wave cut down to the panel, and the STATS screenshot each wave's count was read from. An incomplete reading's screenshot is always kept. `round-stats-<time>.png` (and `-2`, `-3`, …) are the screens of ROUND STATS at a battle's end. `perk-bar-<time>.png` is the top of the window as it was when a perk was seen taken, and `perks-<time>.png` the list of perks as it was read. In a tournament, `heat-<time>.png` and `overheat-<time>.png` are the two tabs of the heat modal as they were read. `tournament-unknown-<time>.png` is a screen the tool did not know on its way into a tournament (its `tournamentEntry` line names it as `file`). `end-battle-unknown-<time>.png` is what showed when the menu's EXIT BATTLE or END ROUND was tapped and no box with Surrender was read, and `menu-not-open-<time>.png` what showed when the game's menu was not recognised. `coin-bonuses-<time>.png` is the All Coins Bonuses pop-up as it was read at a battle's set-up. `coin-multiplier-not-read-<time>.png` is the battle screen when the coin multiplier was read on neither of the set-up's two looks. `failed-<time>.png` is the game's window when the run gave up (the set-up could not do a step it needs, say). |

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
`statsCapturedAt` and `waveSeconds` are in the row for anyone who wants to allow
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
length, and the speed is looked at and set (at once, or, with no picture of the window yet, as soon as there
is one: a `speedSet` line "after a sleep", since 2026-12-16). A Mac on battery sleeps when the battery runs low:
plug it in for a long run (the tool says so at the start). Since 2026-12-16 it says so again at 25% and at 15%, to the phone
too (`batteryLow`: the `charge`, and the `level` passed), and `startCheck` has the `charge` and `onBattery`.

**A request to the recogniser that went wrong** is a `recogniserTrouble` line (since 2026-12-16). `what` is `hung` (others
gave up waiting on it), `failed` (with its `error`) or `slow` (it answered, after 3 s or more). One that hung has a
second line when it comes back. With it: the `seconds` it had taken, the `picture`'s size, whether only a `part` was
asked for, the `asker` (driver, hud or lane), and how the Mac stood: `charge`, `onBattery`, `load` (the last minute's),
`heat` (the system's word) and `lowPowerMode`. For the first, and one ten minutes on,
`recogniser-<time>.txt` has the busiest processes as it was noted and the system's log of the minute before and after
(the tool, the Neural Engine's services, the power). It is written two minutes later, by a process of
its own at background priority, also when the run has ended by then.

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

- Every such reading is a line of `health.csv`. The history (`--history-json`) has it by the wave, a point in every fifty, for the Mac
  app's Performance (since 2026-12-18), up to the battle's own `battleEnded` (since 2026-12-21).
- Once a battle has ended, the bar shows the next battle's health while the driver is still on the old wave. Since 2026-12-21 such a
  reading is written to `health.csv` with no wave, and goes to no row and to no `maxHealthChanged` event, until the next battle's first wave.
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
