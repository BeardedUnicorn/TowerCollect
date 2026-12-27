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
  the tower's health falls under half, when a live boss would end it in one hit, or on Tier 14 and
  up at the wave before the next boss, with the game at x1 meanwhile (`--demon-on-second-wind`);
- tap Missile Barrage at the first boss that would end the tower in one hit (`--barrage-on-boss`,
  off unless asked for);
- buy in-run upgrades by a preset of your own (`--upgrades`).
- swap one card for another once Demon Mode has fired or from a wave on, and put it back after the
  battle, where that preset asks for it (`"afterDemonMode"`, `"lateSwap"`).

The Mac app shows the run as it goes on a dashboard, with every run before it, and starts and
steers it; an Android companion app does so from a phone
([The Mac app, and the remote](docs/remote.md)). In a terminal a
run is a log, a coloured line a wave.

How the parts fit together, for changing the code: [ARCHITECTURE.md](ARCHITECTURE.md).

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
begins the waits again), and the start after an outage asks for the CPU
(`TOWER_RECOGNISER_CPU=1`). On macOS 27.3 that changes nothing: the system's log showed the Neural
Engine used all the same (2026-12-16). The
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
(`--gems --no-gems`) is refused, and so is `--dry-run` without `--mend`, `--repair`, `--fold-names` or `--prune`.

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

## The rest

What was one long page is now these, each whole (moved on 2026-12-14, nothing rewritten):

| Page | What is in it |
|---|---|
| [What a run writes](docs/files.md) | Every file of a run's folder, `out/<start time>/`, and what is in it. |
| [The dashboard](docs/dashboard.md) | The views of a run, as the Mac app (and the phone's Graphs) draws them. |
| [The Mac app, the agent and the phone](docs/remote.md) | Setting them up, what each shows and does, the commands, and what the agent says. |
| [How the game is read](docs/reading.md) | The readers and their checks, what is read each wave, how long things take, and what happens when a reading is incomplete. |
| [What the tool does to the game](docs/driving.md) | Everything it taps and why: each wave's cycle, gems, starting battles, upgrades, the Workshop survey, perks, tournaments, Demon Mode. |
| [What it did before](docs/changelog.md) | How things were before a change, by the day it was made. |
| [Working on it](docs/development.md) | Running it without the game, the tests, what the tool tapped, making room, mending a run. |
| [TowerCollect and TheTowerSDK](docs/sdk.md) | What comes from the SDK, and what goes to it: fixtures, the handoff, the checks. |
| [How it is put together](ARCHITECTURE.md) | The parts, how they talk, who owns what, and where a change belongs. |
| [What TowerCollect can check in TheTowerSDK](docs/sdk-verification.md) | The report of 2026-12-05. |

Where a page says "see" and a heading in quotes, the heading is on one of these pages.

## Privacy

Everything the tool writes stays on your Mac, in `out/` beside this file: screenshots and readings
of your own game. `.gitignore` keeps them out of git, with the drawings learned from your runs, your
upgrade presets and the generated upgrade table. The tool makes no network requests (the first
`swift build` and `pnpm install` fetch their packages).

The phone link is the one exception, and only while it is on: the agent sends the run's figures,
its graphs' data, the summaries of your past runs, and what your labs are at and your Dissonant runs have
reached, with what is worth buying next and whether you have the coins for it (since 2026-12-17; the
coins and cells in hand themselves stay on the Mac), to a Firebase database, which only the account
you sign in with can read, and whoever owns the Firebase project. No screenshot leaves the Mac.
With the link off (the Mac app's switch), the agent serves the Mac app on 127.0.0.1 alone, and
nothing leaves the Mac.

## License

MIT. See [LICENSE](LICENSE).
