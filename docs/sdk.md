# TowerCollect and TheTowerSDK

What comes from the SDK, and what goes to it: fixtures, the handoff, the checks. Part of [TowerCollect](../README.md); the other pages are listed there.

TowerCollect is a companion to [TheTowerSDK](https://github.com/BeardedUnicorn/TheTowerSDK), a
TypeScript SDK of The Tower's game data and save files. The tool's tables of the game come from the
published [`@beardedunicorn/thetowersdk`](https://www.npmjs.com/package/@beardedunicorn/thetowersdk)
package, written as JSON by `./capture`: the in-run upgrade table (each upgrade's name, tab, highest
level and cash prices, `in-run-upgrades.ts`), the perks (`perks.ts`), and the cards and battle
conditions (`names.ts`). The agent asks it what the labs are at and what a Dissonant run is worth (`account.ts`,
since 2026-12-17). So a value corrected in the SDK reaches the tool with the next `pnpm install`. In the other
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
read from the game's export: TheTowerSDK has every league's panel from 4.6.0, out of the game's own files
(only Gold's has been held to a panel read here). Its Boss row is compared only on a wave that follows the one before: the Intro Sprint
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

`pnpm tournament-recordings` writes the tournaments recorded under `out/` as one file,
`out/tournament-recordings.json`, for the SDK's tournament planner (since 2026-12-20): of each battle
seen to end, when and on what wave, its conditions, and wave by wave the running totals of enemies,
damage taken and damage blocked. The planner measures from them how much faster enemies hit as they
toughen. Give the file to `tournament_wave_plan` as `recordingsPath`. It reads the runs' files alone,
so it can be run beside a capture.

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
