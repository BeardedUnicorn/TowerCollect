# Working on TowerCollect

TowerCollect records the mobile game The Tower from its window on a Mac, and plays it while it
records. [ARCHITECTURE.md](ARCHITECTURE.md) is the map of the code: read it before changing
anything. `README.md` says how to run it; the reference is under `docs/`, a page to a subject
(`files.md`, `reading.md`, `driving.md`, `remote.md`, `dashboard.md`, `development.md`, `sdk.md`):
read the page for the part you are changing.

## Rules that are not in the code

- **Ask before anything touches the live game.** A capture is often running, for hours, on the
  player's own account. Do not start `./capture`, restart the agent, send the game a tap, or run a
  change against live game data without asking first, each time. `./capture --observe` and the
  one-off modes that only read a file (`--replay`, `--history-json`, `--prune --dry-run`,
  `--ocr-file`) are safe.
- **Build gently while a capture runs.** A Swift build at full speed has stalled a live capture's
  text recognition. Check with `pgrep -x towercollect`; while one runs, build with
  `taskpolicy -b swift build --build-tests -j 2` and run only the tests you need
  (`swift test --skip-build --filter <Suite>`). A few timing tests fail at background priority and
  pass at normal priority (`WaitingTests`, two in `RunLibraryTests`, and `RecogniserWorkerTests`
  when the whole suite runs beside it): run those without `taskpolicy`. The full suite
  waits until no capture runs, and is then run here (`swift test`).
- **A green check on GitHub does not say the Swift tests passed.** They need Swift 6.4; where
  GitHub's Mac has an older one the step "The tool's tests" is skipped and the job still passes, as
  in every run looked at up to 2026-12-16. Look at that step before saying they ran there.
- **Never install on the phone that is attached.** The Android app is tried on the emulator
  (`pnpm --filter @towercollect/app dev:emulator`) or in the fixture build.
- **Sign the Mac app only with the identity in `APPLE_SIGNING_IDENTITY`.** No name or team id
  belongs in a file here: the repository is public.
- **No version is typed into a file.** `tools/version.sh` works it out from git for every build; a release is
  a tag (docs/development.md, "Versions"), and a tag is the player's to make.
- **In the game:** pause before opening its menu; card presets change only with no battle in
  hand; a tap on an inventory card toggles it in the preset.
- **Deleting a player's runs** (`out/`, `--prune` without `--dry-run`) and deploying
  (`firebase deploy`) are the player's to say.

## Checking a change

```bash
pnpm check              # everything (tools/check.sh)
pnpm check --no-swift   # all but the Swift tests: use this while a capture runs
```

The parts, each alone:

```bash
taskpolicy -b swift build --build-tests -j 2 && swift test --skip-build --filter <Suite>
pnpm --filter @towercollect/agent typecheck && pnpm --filter @towercollect/agent test
pnpm --filter @towercollect/app exec tsc --noEmit && pnpm --filter @towercollect/app test
tools/capture-loop-test.sh
tools/version-test.sh
```

- The Mac app and the phone app are looked at in a browser on kept frames, with no agent and no
  game: `.claude/launch.json` has `mac-app-fixture` (then `#scene=mac&tab=dashboard`, `history`,
  `start`, `agent`, `setup`) and `remote-app-fixture`.
- What the tool tells the dashboard and the agent is pinned by two kept files
  (`remote/protocol/fixtures`). When a frame or a message changes on purpose:
  `TOWER_UPDATE_FIXTURES=1 swift test --skip-build --filter ProtocolTests`, then the agent's and
  the app's tests.
- A new option goes in `Options.swift` and `Usage.swift`; a test fails until both have it.
- Anything that taps goes through `tap` with a `TapPurpose` (`GameIO.swift`), and where it spends
  or ends something it has a test on a scripted game (`GameIOTests`).

## How things are written here

- Comments say why, in plain sentences, and name the day and the run a thing was learned from.
  Keep to that voice in code, tests and commit messages.
- Test names are sentences that say what holds (`aTicketIsBoughtOnlyAtAPriceReadTwiceTheSame`).
- A commit says what was wrong and what is now so, and what was not verified.
- Dates of behaviour changes go in the docs beside the behaviour ("since 2026-12-14"); how it was
  before goes in `docs/changelog.md`, under the day.

## Game facts

Before modelling or changing any mechanic of the game (prices, perk waves, enemy values), look it
up with the TheTowerSDK tools rather than from memory. The tool's own tables come from the
published SDK package (`in-run-upgrades.ts`, `perks.ts`, `names.ts`).
