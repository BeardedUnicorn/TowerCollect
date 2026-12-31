# How TowerCollect is put together

For someone about to change the code. [README.md](README.md) says how to run it, and the pages under `docs/` what it writes and
does; this says what the parts are, how they talk, and where a change belongs. Every name here
is a file, a type or a function in this repository.

## The parts, and how they talk

```mermaid
flowchart LR
  game["The game's window<br/>(the iOS app on this Mac)"]
  script["./capture<br/>builds, keeps awake,<br/>starts again"]
  tool["towercollect<br/>(Swift, Sources/towercollect)"]
  worker["towercollect --recogniser-worker<br/>(optional)"]
  out[("out/&lt;start time&gt;/<br/>readings, events, pictures")]
  agent["The Mac agent<br/>(Node, remote/agent)"]
  mac["The Mac app<br/>(Tauri, remote/app)"]
  db[("Firebase<br/>Realtime Database")]
  fn["Cloud Function<br/>(remote/firebase/functions)"]
  phone["The phone app<br/>(Tauri Android, remote/app)"]

  script -- "starts; status 75 or a crash: again" --> tool
  tool -- "screenshots in, taps out" --- game
  tool -- "pictures down a pipe, words back" --- worker
  tool -- "appends" --> out
  tool -- "Unix socket remote.sock:<br/>status, events, frames; commands back" --- agent
  agent -- "starts ./capture, a viewer of past runs" --> script
  agent -- "WebSocket on 127.0.0.1, with a token" --- mac
  mac -- "starts the agent" --> agent
  agent -- "phone link on: the run, its history, commands" --- db
  db -- "an alert left in the outbox" --> fn
  fn -- "push message" --> phone
  phone -- "reads the run, writes commands" --- db
```

- **The tool** is one process and makes no network requests. It finds the game's window, takes its
  picture, reads it, taps it, and appends what it read to a folder under `out/`.
- **`./capture`** (a shell script) builds the tool when its sources changed, writes the tables it
  takes from TheTowerSDK (`in-run-upgrades.ts`, `perks.ts`, `names.ts`), keeps the Mac awake, and
  starts the tool again when it crashes or ends itself with status 75 (its text recognition
  stopped). It waits a recognition outage out; three crashes in ten minutes end it.
- **The agent** is what everything else talks to. The tool connects to its Unix socket
  (`~/Library/Application Support/towercollect/remote.sock`, `toolSocket.ts`) and tells it the run
  in plain figures (`RemoteStatus`), events, and the dashboard's frames; the agent sends commands
  back. The agent keeps a tree of its own on this Mac (`localStore.ts`), which the Mac app watches
  over a WebSocket on 127.0.0.1 (`macLink.ts`: a random port and a token in `ui.json`). With the
  phone link on (`phoneLink.ts`), part of that tree is copied to a Firebase Realtime Database for
  the phone, and the phone's commands are read from it.
- **The apps** are one codebase (`remote/app`): `src/mac` is the Mac window, `src/screens` the
  phone, and `src/blocks` draws the tool's frames for both. Neither works anything out about the
  game: they draw what the tool says.

## Inside the tool

One thread drives the game. Everything else reads or writes for it.

| Thread | What it does | Where |
|---|---|---|
| The capture thread | Looks, taps, and decides: the set-up, each wave's cycle, upgrades, perks, gems, the battle's end. | `Run.swift` `runStats`; `Home.swift` `watchHome`, `waveCycle`; `GameDriver.swift` |
| The camera | A ScreenCaptureKit stream of the window, always on: a picture is the newest frame. | `GameWindow.swift` `WindowCamera` |
| The Wave Info lane, the STATS lane | Read the screenshots the driver sends, in order. | `Pipeline.swift` `ReadPipeline` |
| The writer | Puts a wave's reading and its count together and writes the row. | `Pipeline.swift`, `Records.swift` |
| The sweep reader, the cash reader, the picture writer | The whole STATS list each wave; the cash and coins; PNGs to disk. | `StatsSections.swift`, `Cash.swift`, `GameWindow.swift` |
| The main thread | Keeps the model the dashboard is drawn from, and the line to the agent. | `CaptureModel.swift`, `RemoteLink.swift` |

- **Reading.** A panel is read by the glyph matcher first (`GlyphMatcher.swift`: the game's own
  typeface, matched against kept drawings, about 0.02 s) and by the system's text recogniser
  where the matcher is not sure (`VoteReader.swift`: several preparations of the picture vote, about
  1.3 s). What the vote reads teaches the matcher (`GlyphLearner.swift`). A reading is `complete`
  only if the panel agrees with itself and follows on from the one before.
- **One request to the recogniser at a time** (`RecognitionGate`), the driver's before a lane's.
  The recogniser can hang for the life of its process: `Recogniser` keeps why it last failed,
  `RecogniserOutage` says when the run ends itself for `./capture`. With
  `TOWER_RECOGNISER_WORKER=1` the request is made by a worker process that is ended and replaced
  instead (`RecogniserWorker.swift`).
- **State** is in six groups, each one object with one owner, a thread or a lock, written on it
  (`State.swift`): `Settings`, `ReaderMemory`, `StatsMemory`, `Learning`, `Recording`, and the
  driver's. The compiler does not check the ownership (the classes are `@unchecked Sendable`):
  a change that touches one from another thread has to take its lock or go through its lane.
- **Options** are parsed once (`Options.swift` `parseOptions`); the list `--help` prints is
  `Usage.swift`, and a test holds the two together. A start by `./capture` after a crash is given
  the first start's options again: `optionsOnRelaunch` takes out what they asked for once.

## A wave's path

1. At home on the battle screen (`watchHome`), the capture thread reads the health bar on every
   frame and watches the Tier / Wave tile for the wave to turn.
2. At the turn (`waveCycle`): the modal is opened, the STATS list filmed from top to end
   (`ListFilm.swift`), WAVE INFO screenshotted, the modal closed.
3. The film's stop frames go to the STATS lane, the whole film to the sweep reader, the WAVE INFO
   screenshot to the Wave Info lane (`Pipeline.swift`).
4. The writer holds the wave's row until its count has come (ninety seconds at most), then
   appends it: `readings.jsonl`, `readings.csv`, `stats.csv` (`Records.swift`). Everything that
   is not a wave's reading is a line of `events.jsonl` (`recordEvent`, `Screen.swift`).
5. The model is told (`CaptureModel`), on the main thread, and what changed goes to the agent.

A figure's path to a screen: `CaptureModel` → a view's blocks (`DashboardSnapshot.swift`
`dashView`: text, tables, series for charts) → a frame, one JSON object to a line
(`DashboardProtocol.swift`) → the agent → the Mac app or the phone, which draws the blocks
(`remote/app/src/blocks`). A new view is a case of `DashView` and its blocks; the apps need nothing
new. A view is drawn of another battle by `withBattle`, and of a range of its waves by `withWaves`.

## Runs, folders and battles

- Every start of the tool writes its own folder, `out/<start time>/` (`run.json` says what it was
  started with). A folder nothing was written into is taken away as the tool ends.
- A **run** is one sitting: folders are joined into runs (`RunLibrary.swift` `stitchRuns`) when a
  folder says what it carries on (`continues`, after a start by `./capture`) or its first battle
  is plainly the last folder's, met part-way.
- A **battle** is counted where a wave lower than the last one is read. The driver counts
  (`driver.battles`), and the writer, the model and the quick reading of a folder each work it
  out again from the rows; a warning says when they differ (`battlesApart`, `Records.swift`).
- A folder is read quickly into a `FolderDigest` (its battles in figures, with each battle's
  `course` and its `health` by the wave), kept in `~/Library/Caches/towercollect/` by the sizes and dates of its files
  (`DigestCache`; its `version` goes up when a folder comes to be read otherwise, and `healthReading` when only health.csv does).
  `--history-json` prints every run for the agent.
- The runs by the day (what was earned in each, and when a capture was recording) are worked
  out from the runs' summaries in `remote/protocol/days.ts`, for the agent's totals and the Mac
  app's All time view alike.

## What may tap the game

Every look comes in and everything sent goes out by one door (`GameIO.swift`). The driver's code
calls `look()`, `tap`, `burst`, `drag` and `scrollWheel`; those end in `screenMouse`,
`backgroundMouse` and one posting of the wheel, which send nothing under `--observe` or to a test's
scripted game. Each is written to `taps.jsonl` with what it was for (`TapPurpose`).

What stands between a misread screen and a tap that costs something:

| | Guard | Where |
|---|---|---|
| Any tap | A screen is named from its words before it is acted on; the battle screen needs two signs of itself; an unknown screen is not tapped. | `Screen.swift` `classify`, `battleWitnesses` |
| A tournament ticket (gems) | Only from a box the tool opened, at a price read the same twice, within the gems allowed (200 at most) and held. | `Tournament.swift` `ticketVerdict`, `enterTournament` |
| Surrender | Only under the exit box's own title (EXIT BATTLE's Surrender; END ROUND's Yes, with its question read too); a box not known is not answered; never a tournament's battle, nor a battle the command was not sent in. At an end wave: only a Dissonant run's, only where the tile and the modal's title both say the wave or a later one, and on three waves at most. | `GameMenu.swift`; `RemoteCommands.swift`; `EndWave.swift` |
| In-run upgrades (the battle's cash) | The game paused, each price read before and after, a floor of cash kept, no card with an unread price; at x10 and x100 only on a card seen at that multiplier and at the price of that many levels. | `UpgradePanel.swift` `buyLevels`, `buyBySteps` |
| Nuke's button | Only its yellow frame found in the same picture, once Second Wind has fired and Demon Mode is spent and over; twice a battle at the most, a picture kept before and after. | `NukeWatch.swift` `nukeFrame` |
| Missile Barrage's button | Only its pale green frame found in the same picture, with a boss alive whose one hit would end the tower, the Defense % read and an earlier boss outlasted; twice a battle at the most, a picture kept before and after. Off unless `--barrage-on-boss`. | `MissileBarrage.swift` `barrageFrame` |
| A card in the player's presets | Only with the preset they are for (a Dissonant run's own, or the one `--cards-set` was asked for) seen in use in the same look, under the INVENTORY heading, once, its tick looked at after. | `CardLoadout.swift` `equipCards` |
| A card in a battle | Only where the upgrade preset asks, with no boss bar on two looks of the paused battle, both cards seen as they should be, written down first to be put back; each tapped once. | `CardSwap.swift` `swapCardsPaused`, `swapCards` |
| A perk banned, or its row moved in the ranking | Only in the main menu's PERKS box with no battle in hand, on the tab whose own sentence is read in the look just taken; one at a time, what it did read off the screen before the next; a perk tapped twice at most. | `PerkLoadout.swift` `setPerks` |
| The Workshop survey | A verdict for each tap, with zones nothing may tap. | `WorkshopGuard.swift` |
| A Workshop preset | Only with no battle in hand (the main menu looked at first), on the button of that name read on the look just taken, through the Workshop's guard (the presets' row is a zone no other tap reaches), with exactly one button edged green; twice at most. | `WorkshopPresets.swift` `workshopPresetStep`; `WorkshopGuard.swift` |
| A start after a crash | What the options asked for once is not done again. | `Options.swift` `optionsOnRelaunch`; `RunLibrary.swift` `doneBefore` |
| A count of clicks | Forty at the most, whatever figure it was worked out from. | `GameWindow.swift` `burstLimit` |

## Commands from the phone and the Mac

A button writes a command (`remote/protocol/protocol.ts` `Command`) into the database, or, from
the Mac app, into the agent's own tree. The agent takes it (`agent.ts`), refuses one that is over
a minute old by when it was tapped, already taken, or of the wrong shape (`rules.ts` `refusal`),
and sends the rest to the tool by name with the time it gives it up (`notAfter`). In the tool the
link answers what is a flag (pause, stop) at once and queues what the capture thread must do
(`RemoteLink.swift`, `RemoteCommands.swift` `doDriverCommands`); the capture thread does them
between its steps, not after their time, and each is answered. A viewer's step to another battle
or run is one of six names (`rules.ts` `viewSteps`) and is not a command.

Some commands never reach the tool (since 2026-12-21): the saved setups, the queue's order, the goal and the alerts wanted are the
agent's to keep (`remote/protocol/plans.ts`). It hands the tool the queue's next battle as a start like any other, always for after
the battle in hand (`queue.ts`). Start describes a battle and sends nothing until it is queued or started; what changes the battle in hand is with the run's controls (`RunDoes.tsx`; since 2026-12-23). The upgrade presets are read and written over the Mac app's link alone (`ask`; `presets.ts`), and
each new file is read through by the tool before it takes the old one's place.

The agent also watches the capture: by its heartbeat (`beat`, every ten seconds; `rules.ts`
`stallOf`), and by a recognition outage, which it tells the phone once (`outageNews`, in
`remote/protocol/outage.ts`: the Mac app's own alerts go by it too).

## The shared shapes

| What | Swift | TypeScript | Held together by |
|---|---|---|---|
| The dashboard's frames | `DashboardProtocol.swift`, `DashboardSnapshot.swift` | `remote/protocol/protocol.ts` (`Dash…`) | `remote/protocol/fixtures/play320.ndjson`: written by `ProtocolTests`, drawn by the app's tests |
| The tool's lines to the agent | `RemoteProtocol.swift` | `protocol.ts` (`Socket…`, `RemoteStatus`, `RemoteEvent`) | `fixtures/remote-messages.ndjson`: written by `ProtocolTests`, read by `remote/agent/test/messages.test.ts` |
| Runs and battles | `DashboardData.swift` `BattleSummary`, `RemoteProtocol.swift` `RemoteBattle` | `protocol.ts` `RunSummary`, `BattleSummary` | the agent's and the app's own tests |

`TOWER_UPDATE_FIXTURES=1 swift test --filter ProtocolTests` writes both fixtures again. Each
protocol has a version (`remoteProtocolVersion`, `dashboardProtocolVersion`, `macLinkVersion`) that
goes up when a field changes its meaning; a field added is optional and needs none.

## Tests

| Runner | What | Needs |
|---|---|---|
| `swift test` | The tool: readers, screens, the writer, planning, the scripted game. | `pnpm install` (the SDK's tables). Some suites read a run's folder (`TOWER_FIXTURES`, `TOWER_FIXTURES_ROOT`) and are passed over without one. |
| `pnpm --filter @towercollect/agent test` | The agent and its rules, the days, the tool's lines. | The database's emulator for the rules' tests, which are passed over without it. |
| `pnpm --filter @towercollect/app test` | The Mac window, the phone's screens, the blocks. | |
| `node --test` in `remote/firebase/functions` | The function that sends alerts. | `npm install` there. |
| `tools/capture-loop-test.sh` | `./capture`'s restart loop, against a stand-in tool. | |
| `tools/version-test.sh` | The version worked out from git, in a repository made for it. | |
| `cargo test` in `remote/app/src-tauri` | The Mac app's own side. | `pnpm --filter @towercollect/app build` first. |

`pnpm check` (`tools/check.sh`) runs them one after another, and `.github/workflows/check.yml`
runs the same on GitHub, but for `swift test` where GitHub's Mac has a Swift older than 6.4: that step
is then skipped and the check still passes (docs/development.md). A Swift build at full speed has
stalled a live capture's text recognition: while one runs, build at background priority
(`taskpolicy -b`, as `./capture` does), and leave the whole of `swift test` until it has ended.

## Where to change what

| To | Touch |
|---|---|
| Read a new row of the game's STATS list | `StatsNames.swift` (its name), `StatsSections.swift` or the section's own reader; a column in `Records.swift` if it is written every wave; `docs/files.md`. |
| Know a new screen of the game | `Screen.swift` `classify` and `HomeScreens.swift`, with a kept picture's words in `Tests/Fixtures/screens` and a case in `ScreenTests` or `HomeScreensTests`. |
| Add a view to the dashboard | A case of `DashView` (`CaptureModel.swift`) with its group, and its blocks in `DashboardSnapshot.swift`. Then `TOWER_UPDATE_FIXTURES=1` and the app's tests. |
| Add a command | `protocol.ts` `CommandType` and `CommandArgs`; `rules.ts` (its arguments); `RemoteCommands.swift` `driverCommandNames` and `perform`; the button in `src/screens` and `src/mac`, offered by `standing.ts` `offered`. |
| Add a field the tool tells the agent | `RemoteProtocol.swift` and `protocol.ts` (and its list of fields there), then the fixture. |
| Tap something new | Through `tap` with a `TapPurpose`, from a look just taken, with a test on a scripted game where it spends or ends something. |
| Add an option | `Options.swift` and `Usage.swift` (the test fails until both have it). |

## The files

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
| `EndWave.swift` | A Dissonant run ended at the wave it was asked for with: when it is due, the two readings that must agree, and which battle the wave belongs to. |
| `CardLoadout.swift` | The cards of a Dissonant run: the Cards screen's list read, the run's card preset made up for the tab it goes without, and the preset gone back to after. Also the cards any other preset names, put in when asked (`--cards-set`). |
| `NukeWatch.swift` | Nuke: its yellow button found on the battle screen, Demon Mode told over by the ring its button shows, and the tap once the tower is about to fall again. |
| `MissileBarrage.swift` | Missile Barrage (a lab's ability, once a battle): its pale green button found on the battle screen, and tapped at the first boss whose hit would end the tower; `--barrage-on-boss`. |
| `PerkLoadout.swift` | The perks banned and the Auto Pick ranking an upgrade preset asks for (`"perks"`): the main menu's PERKS box read, what is to be changed worked out, and set before a battle; `--perks-set`. |
| `EnergyShield.swift` | Whether the Energy Shield has a charge ready, off the bar at the top left of the battle screen: a tap that only one hit asks for waits while it has. |
| `LifeSaves.swift` | The life saves as the game's export says them: the order they are taken in, the Energy Shield's restriction, and the Vault's automations, with which Demon Mode's or Nuke's button is left to the game. |
| `CardSwap.swift` | A card swapped in a battle after Demon Mode (`"afterDemonMode"`) or from a wave on (`"lateSwap"`): whether a boss is alive, the Cards screen of a battle, the swap, and the card put back after; `--card-swap`, `--cards-probe`. |
| `Upgrades.swift` | `--upgrades`: the export, each stat's level, presets, and what to buy. |
| `UpgradePanel.swift` | `--upgrades`: the upgrade panel read and worked, and its probes. |
| `UpgradeInfoPopUp.swift` | An upgrade's info pop-up (a tap on a card's name): its level, max level and OTHER DETAILS read, logged and closed. |
| `WorkshopPage.swift`, `WorkshopUltimate.swift` | `--workshop-survey`: the Workshop page read (its tabs, cards, prices, the multiplier, the locked groups' buttons), and the Ultimate tab and a weapon's info. |
| `WorkshopGuard.swift` | What the Workshop survey may tap: the purposes, the zones nothing may tap, the verdict, and the checks that nothing was bought. |
| `WorkshopPresets.swift` | The Workshop preset switched from the apps and by `--workshop-preset`: its buttons' green edge, the switch from a home screen, the one waiting for the main menu, and the levels a switch leaves until the next export. |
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
| `GameIO.swift` | The one door to the game: what a tap is for, `taps.jsonl`, `--observe`, and a scripted game for tests. |
| `StartCheck.swift` | What is looked at once before a run drives the game: disk, the recogniser, the window, the game's build. |
| `RecogniserWorker.swift` | Text recognition asked of a process of its own (`--recogniser-worker`), ended and replaced when it hangs. |
| `RecogniserTrouble.swift` | What is kept of a request to the recogniser that hung, failed or was slow, with the system's log of those minutes. |
| `Power.swift` | The battery: said when it is low, and a tournament held back on one that is running out. |
| `Prune.swift` | `--prune`: the pictures of complete readings taken out of finished runs. |
| `Summary.swift`, `Audit.swift`, `Mend.swift` | `summary.json`; a run's figures held against its own witnesses; `--mend`. |
| `Repair.swift` | `--repair`: a finished run's own files put right by its records, the originals kept and every change listed. |
| `RunningTotals.swift` | What a STATS total can be, by the totals of its battle before it (live) or on both sides (a repair): the letter read as a digit. |
| `capture` (beside `Package.swift`) | Builds the tool and the dashboard, writes the upgrade table and the perk catalog, keeps the Mac awake, and starts the tool again after a crash. |
| `in-run-upgrades.ts` | Writes the in-run upgrade table from TheTowerSDK. |
| `perks.ts` | Writes the perk catalog from TheTowerSDK. |
| `sdk-fixtures.ts` | Writes TheTowerSDK's fixtures from runs (`pnpm sdk-fixtures`): the Wave Info panel, the STATS counts, and the kinds in `sdk-fixture-kinds.ts`. |
| `sdk-fixture-kinds.ts` | The fixture kinds beside the panel and the counts: tower stats, coin bonuses, upgrade info, STATS sweeps, survival rows, round stats, perk reads and the game's clocks. |
| `sdk-handoff.ts` | Hands every run to TheTowerSDK's `fixtures/mechanics` the same way each time, and keeps its manifest (`pnpm sdk-handoff`). |
| `sdk-check.ts` | Puts a run's figures beside what TheTowerSDK predicts for them (`pnpm sdk-check`). |
| `workshop-check.ts` | Puts a Workshop survey beside TheTowerSDK (`pnpm workshop-check`): max levels, prices, values, weapon stone prices and values. |
| `sdk-compare.ts` | What the two checks share: a figure as the screen writes it, whether a prediction is it, and the account a Workshop row is worked out with. |
| `account.ts` | What the account has under way and what is worth doing next, from the game's export by TheTowerSDK: the lab slots, the Dissonant runs' boosts, the labs and other buys worth most, what goes in each slot as it comes free, what opens next, the milestones nearest to be had, the next levels of the weapons, the tournament leagues' prizes, what was not ranked, the speed-ups the cells keep up. The agent runs it (`machine.ts` `account`) and keeps its answer in the catalog. |
| `changes.ts` | What was raised in the account from one battle to the next (labs, cards, weapons, the Workshop), from the copies of the export the runs keep. The agent runs it (`machine.ts` `changes`) and keeps its answer on this Mac, for the Mac app's All time. |
| `builds.ts` | What each battle was played with (the cards in use, the Workshop, the relics, the labs, the weapons, the modules, the bots, the guardian's chips, the Extra Orbs' range), from one copy of the export kept of it. The agent runs it (`machine.ts` `battleBuilds`) and keeps its answer on this Mac, for the Mac app's Performance. |
| `causes.ts` | Why one battle's figures went as they did: its running totals by the wave, its perks and upgrade levels with what each is worth, and what else happened. The agent runs it (`machine.ts` `causes`) for the battle pinned in the Mac app's Performance. |
| `run-battles.ts` | Which battle each event of a run is of, for the two above: by time, for a run whose events do not name every battle its readings have. |
| `tools/check.sh`, `tools/capture-loop-test.sh` | Every check, one after another (`pnpm check`); `./capture`'s restart loop against a stand-in tool. |
| `tools/version.sh`, `tools/version-test.sh` | Which version this checkout is, for the apps, the agent and the tool (docs/development.md, "Versions"). |
| `remote/protocol/` | `protocol.ts`: the shapes the agent and the apps share. `days.ts`: the runs by the day. `outage.ts`: when a recognition outage is said. `sleep.ts`: when a sleep of the Mac is. `account.ts`: the labs, what follows in each slot, the next moves and unlocks, Dissonant runs, and when a lab or a speed-up is news. `tournament.ts`: the tournament now open, whether it has been entered, and when that is told. `stakes.ts`: who goes up and down in a league, and what a rank is paid. `figures.ts`: how a figure is written. `idle.ts`: when a tower stands idle. `changes.ts`: what was raised in the account, and what the farm earned before and after. `builds.ts`: what each battle was played with, and what is other from one to another. `causes.ts`: a difference between two of a battle's waves split among its causes. `plans.ts`: the saved setups, the queue, the goal and the alerts wanted. `presets.ts`: the upgrade presets as the Mac app's editor has them, and what a past battle would have bought by one. `fixtures/`: kept lines the Swift tests and the others both read. |
| `remote/agent/` | The Mac agent (Node, TypeScript): `agent.ts`, its rules (`rules.ts`), the tool's socket, the Mac app's link, the phone link; `queue.ts` the queue of battles, `presets.ts` the upgrade presets read, checked and saved. |
| `remote/app/` | The Mac app and the Android app (Tauri, React): `src/mac` the window (`likeRuns.ts` the arithmetic of Performance, `WaveGraph.tsx` its graphs, `Why.tsx` its pinned battle, `Overview.tsx` the dashboard's first view, `RunPicker.tsx` which run it shows, `Compare.tsx` two runs side by side, `PresetEditor.tsx` and `presetEdit.ts` the upgrade presets, `Settings.tsx`), `src/screens` the phone and the Start screen of both (`Setups.tsx`, `Queue.tsx`, `Presets.tsx`), and beside them what both have: `away.ts` (what happened meanwhile), `runFilter.ts` (which runs are listed), `AlertSettings.tsx`, `GoalCard.tsx`; `src/blocks` what both draw frames with, `src-tauri` the app's own side. |
| `remote/firebase/` | The database's rules, the function that sends a phone its alerts (`deliver.js`), and the one that tells it the Mac is gone (`gone.js`). |
