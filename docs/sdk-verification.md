# What TowerCollect can check in TheTowerSDK

Report of 2026-12-05 against TheTowerSDK 3.10.0 and game build 1301 (the build every run of 2026-12-04 and -05 recorded).

TheTowerSDK's catalogs (labs, vault, relics, tier conditions, milestones) now rest on the game's own data in
`facts/v29.x`. Its simulations do not:

- the eDamage, eHP and eEcon models are tested only against values the Effective Paths sheet worked out;
- the survival model's hit curves are, in its own words, "a placeholder, not a measurement";
- the coin and cell income rests on the wiki's per-kill values and a fitted enemy mix;
- the uptime, tournament heat and wave-skip tables have no source, or come from the wiki or the sheet.

TowerCollect watches the game's own figures for hours at a time. This report sets out three things:

- what a run holds today;
- which SDK values a run can already test, and how they fare;
- what to check and capture next.

It is in two phases:

- **Phase 1:** new `sdk-check` checks on data runs already record.
- **Phase 2:** new capture.

The SDK's own fixes are left for later.

In this report a **Held** item is tested by data the runs already record. A **Capture** item needs a Phase 2 change
to TowerCollect. A **Play** item needs a battle that has not been recorded yet. SDK paths are under
`TheTowerSDK/src/`.

## 1. What a run holds today

### Checked against the SDK (`sdk-check.ts`)

| Check | What it compares | Latest result |
|---|---|---|
| `waveInfo` | Spawn rate, chances, elite, boss and fleet columns, speed, mass, Basic health and attack | Exact on T1–T12 and Gold tournaments: 13,896 of 13,896 speeds on the T5 run of 2026-12-04 15:08. Saboteur speed is 0.01 off in tournaments (5 of 516, 6 of 1,044). |
| `perkWaves` | The wave each perk falls due | 20 of 20 on the T5 run. |
| `prices` | Each upgrade bought against the in-run price table | 21 of 22 to 28 of 28. |
| `levelSkips` | Utility skip counts against `simulateEnemyLevelSkips` | 1,788 of 1,788. Tournaments are skipped, because their heat changes the chance as the battle goes. |
| `gameCounters` | STATS and Utility counts against the counters in the game's export | All agree except 2 of 49 waves-skipped comparisons on the T5 run, each off by one. STATS counts enemies destroyed, not spawned. |
| `rates` | Free upgrades, recovery packages and wave skips per wave | Wave Skip agrees: 19.1% of 1,129 steps (95% 16.9–21.5%) against the SDK's 17.0%. Free upgrades and packages have no SDK figure to compare against (see §4.3). |
| `gameSpeed` | Game seconds per real second; a wave's real length | Disagrees: see §2. |
| `enemiesPerWave` | Ordinary enemies a played wave, by band of 250 waves | Disagrees: see §2. |
| `towerStats` | Each upgrade card's value (2a) against `computeWorkshopScreenValue` at the card's level | 1,609 of 6,553 over every run of 2026-12-05 to -07. The table-only stats and Coins / Kill, Critical Factor, Damage / Meter, Free Upgrades, Max Recovery and Recovery Amount agree. The card adds what the Workshop screen leaves out (the formula's `unread`): Damage ×4 from the Damage card, Range from the Range card and Cannon substat, Cash Bonus from the Cash card, Death Defy, Orb Speed and Land Mine Damage from Armor substats. Health later in a battle carries Death Wave's bonus (a guess, not yet tested). Enemy Level Skip shows 0.00% at level 0 where the SDK has 0.05%. Land Mine Damage is shown as damage, not the SDK's percent. |
| `coinBonuses` | All Coins Bonuses (2c), row by row, against `readTotalCoinBonusFromSaveRoot` | 187 of 187, total included (x315.37 on T14, x133.97 to x194.25 on T7). |
| `deathWaveHealth` | The Health pop-up's "Bonus from Death Wave" (2b) against `deathWaveHealthMultiplier`, tagged kills from the sweeps either side | 44 of 44 on T7, where the SDK has a measured rate; every "(Maxed)" reading equals `deathWaveHealthCap` (x9.5 at lab 18). Against the eHP model's standing cap from wave 1: 44 of 230, the maxed ones only. T14 has no SDK rate; the check prints the measured one. |
| `survival` | The damage and healing rows (2d), cumulative at every 10th wave, against 20 seeded `simulateSurvivalRunFromSave` runs | 1,423 of 3,845. The uncalibrated simulation takes no damage where the game takes billions, heals 3.5 to 13 times less from packages, and has no Death Wave health. On T7 it dies near W1,300 where the battles reached W2,500 to W3,500. |
| `roundStats` | ROUND STATS against `buildRunData` of the battle record in the next export | 850 of 857. ROUND STATS shows Bonus Health Gained / From Death Wave as 0.00 at a battle's end while the record holds it (seen on the screenshot); Coins Per Hour is off by 2 in the last digit once. The SDK writes 1 field in 4 differently, rounding where the game cuts. |
| `damageAttribution` | Damage Dealt against the sum of its sources on ROUND STATS | 2 of 2 read whole. |

### Recorded, and read by no check

| File or event | What it holds | How often |
|---|---|---|
| `stats-sections.jsonl` (`statsSweep`) | All 16 STATS sections, 145 rows: Damage by source, Damage Taken, Bonus Health Gained, Health Regenerated, Damage Blocked by layer, Utility, Counts (Projectiles Count, Death Defy, …), Enemies Hit By, Killed With Effect Active (with its %), Total Enemies, Coins by source, Cash (Interest earned), Currencies, Enemies Destroyed By, Battle Report (Game Time, Real Time) | Every 10 waves; 141 sweeps on the T5 run |
| `readings.jsonl` `statsMore` | The first seven or eight rows of Coins: Coins Earned, Coins / Kill, Other Coin Bonuses, Critical Coin, Golden Tower, Golden Combo, Death Wave (Spotlight when in view) | Every wave |
| `readings.jsonl` `utility`, `counts` | Utility's six rows; Second Wind and Demon Mode | Every wave, or every 2nd to 8th wave when waves are short |
| `events.jsonl` `roundStats` | ROUND STATS at a battle's end: 145 rows in 16 sections, with the Tier, the Wave and Killed By | Once a battle |
| `health.csv`, `maxHealthChanged` | Current and max health | About one look a wave |
| `cash.csv`, `cash.coinsGained` | Cash and coins on screen; coins gained since the row before | Every look (runs since 2026-12-05 06:47) |
| `upgradeInfo` | Current and Max Level, and the OTHER DETAILS rows: "Bonus from Death Wave", Berserker's damage absorbed and bonus | At the first buy of each stat in a visit (45 readings so far) |
| `tournamentHeat`, `heatBar` | Each heat condition's level and each overheat condition's wave | At each step of the heat |
| `perks`, `perkBar` | Each perk with its value, and the wave it was taken | At each perk (with `--perk-list`) |
| `wavesSkippedBefore` | How many wave numbers each skip jumped | Every wave |

### Not captured at all

- **What each in-run upgrade card shows as its value.**
  - The panel's cards write it above the price. `UpgradePanel.swift` parses it (`UpgradeCard.value`), but only
    `--upgrades-probe` prints it.
  - There are 48 of them: 17 attack, 18 defense, 13 utility. They are the tower's stats as composed by the game, and
    every SDK model starts from them.
- **The coin multiplier on the battle screen and the All Coins Bonuses pop-up.**
  - The "x190.91" left of the Tier / Wave tile is read only so it is not taken for the speed.
  - The All Coins Bonuses pop-up it opens is known only so that it can be closed.
- **Damage Taken, Damage Blocked, Health Regenerated and Bonus Health Gained every wave.** They are read only by
  the sweeps, every 10 waves.
- **OTHER DETAILS on a schedule.** They are read only when a stat is bought, so Health's Death Wave bonus has
  gaps of hundreds of waves.
- **Health between waves.** One look a wave cannot show regen during the cooldown, a Vampire's drain, a Ray's
  hits or a package's heal.

## 2. What the runs already show

These come from runs already on disk. Each is the SDK's own figure against the game's.

- **Enemies per wave.**
  - The SDK is far under early in a battle and over late. On the T5 run of 2026-12-04 15:08 (Enemy Balance ×1),
    ordinary enemies a played wave:

    | Waves | Measured | 95% interval | SDK |
    |---|---|---|---|
    | 0+ | 58.3 | 54.5–62.1 | 12.3 |
    | 250+ | 80.5 | 77.2–83.8 | 38.4 |
    | 500+ | 86.5 | 82.6–90.3 | 65.8 |
    | 750+ | 94.2 | 89.9–98.5 | 92.9 |
    | 1000+ | 97.5 | 93.2–101.8 | 111 |
    | 1250+ | 100.8 | 95.9–105.8 | 111 |

  - Gold tournaments at W750+: 104–106 against 81.
  - The likely sources:
    - `WAVE_SPAWN_CALIBRATED_ENEMIES_PER_TICK = 3.25` (`mechanics/waves/spawn-yield.ts:27`), fitted to one save at
      wave 4875;
    - the double-spawn chance for ordinary enemies, which is taken from the *elite* chart
      (`mechanics/waves/resolve-wave-spawn-yield.ts:61`).
- **The game's real speed at x5.**
  - The SDK takes `realGameSpeed(5)` = 4.0 from the sheet's scale table (`mechanics/effective-paths/firing/compute.ts:14`).
  - The game's own clocks, between export copies:

    | Battle | Game seconds per real second | 95% interval | Intervals |
    |---|---|---|---|
    | T5 | 3.895 | 3.871–3.918 | 49 |
    | Gold tournament | 3.45 to 3.52 | — | — |

  - A T5 wave's real length (median 8.69 s) fits ×3.99 of the panel's 34.70 game seconds, so the wave clock and
    the export's clock do not quite agree.
  - Tournament waves (7.1 to 7.3 s against the panel's 17.35 game s) fit neither.
- **Death Wave health.**
  - The Health pop-up's "Bonus from Death Wave" grows through a battle. The account's Death Wave Health lab is
    level 18 in all three runs:

    | Run | Battle | Bonus from Death Wave |
    |---|---|---|
    | 2026-12-05 03:57 and 04:22 | One tournament | x1.16 at W170, x1.27 at W420, x1.45 at W730 |
    | 2026-12-05 03:08 | A tournament | x1.77 at W120, x2.12 at W700 |
    | 2026-12-05 06:47 | T7 | x5.23 at W1142 |

  - The eHP model applies `5 + 0.25·L` as a standing multiplier from the first wave
    (`mechanics/effective-paths/hp.ts:100`). That is ×9.5 here, four to eight times what the game showed.
  - The survival model sets the bonus to 0 (`save/survival/state.ts:166`, `maxHealthFractionPerWave: 0`) and
    leaves it to its fitted scale.
- **Wave Skip.**
  - The T5 run's 216 skips jumped 1, 2, 3, 4 and 5 wave numbers 178, 31, 5, 1 and 1 times: 1.22 a skip.
  - The SDK uses 1.235 without the mastery (`mechanics/enemies/drops-wave-context.ts:26`), and the rate and
    doubles agree with `waveSkipChance`.
  - So far this supports the SDK. Lengths beyond doubles have not been compared.
- **Perk Wave Requirement: multiply or add.**
  - The oracle lists this as a contradiction (`knowledge/known-contradictions.json`, needs in-game confirmation).
  - `perkWaves` matched 20 of 20 under the SDK's multiplying rule in a battle where the perk had reached −65.40%.
    That supports multiplying.
  - It is not proof until the check also shows that the adding rule predicts other waves.
- **Berserker.** "Bonus damage for Berserker card (Maxed) x8.00" agrees with the SDK's 8× ceiling. Its curve
  against "Damage absorbed this round" (x1.88 at 395.64M, x7.63 at 2.96B) has not been tested.

## 3. SDK values that rest on no game data, and what tests each

### 3.1 Waves and pacing

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `mechanics/uptime/compute.ts:117,120,123,127` | A wave is 26 s of combat (13 in a tournament); 4 s of cooldown at the most Wave Accelerator; the cooldown table `[0,.30,…,.54]` | None given | Real wave length (`gameSpeed/waveLength`, matched on T5); health rising during the cooldown | Held / Capture (2e) |
| `mechanics/effective-paths/firing/compute.ts:14` `realGameSpeed` | ×0.8 at x5, and the rest of the scale table | Sheet `TTG_GAME_SPEED` | `gameSpeed/clocks` | Held: disagrees (§2) |
| `mechanics/waves/spawn-yield.ts:27`, `spawn-tick-constants.ts:20` | 3.25 enemies a tick; double spawn 0.25 | Fitted to one save | `enemiesPerWave` | Held: disagrees (§2) |
| `mechanics/waves/resolve-wave-spawn-yield.ts:61` | Ordinary double spawn taken from the elite chart's Double% | None given | `enemiesPerWave` by band | Held |
| `mechanics/effective-paths/eecon-stats.ts:572` `WAVE_SKIP_CHANCES` (read through `waveSkipChance`) | How many waves a skip covers, by card level and mastery | Sheet `EP_HELPER` | The jump lengths in `wavesSkippedBefore` | Held (§2) |
| `mechanics/enemies/drops-wave-context.ts:26-27` | 1.235 to 2.85 expected skips per proc | Community chart | The same, for a battle with the mastery | Held / Play |
| `mechanics/enemies/drops-wave-context.ts:23` | ×1.10 on a skipped wave's coins and cells | Card text, wiki | Coins gained on a wave after a skip | Held |
| `mechanics/waves/info-panel-measured.ts:31` | Panel measured to T12 only; fitted tables above | Fit | Wave Info on T13–T24 | Play |
| `mechanics/waves/scaling-regression-profile.ts:46` | T22–T24 difficulty ×1200 a tier from T21 | Extrapolation | Basic health and attack on T22–T24 | Play |
| `mechanics/waves/info-panel-tournament.ts:24` | Only Gold read; other leagues take their tier's figures | — | Wave Info in other leagues | Play |
| `mechanics/waves/skip.ts:10` `getWavesToSkipForIntroSprint` | Intro Sprint's waves | None given | The tournament title's jumps of ten | Held |

### 3.2 Enemies, elites and bosses

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `data/charts/data.ts:45` `ELITE_SPAWN_CHANCE_ROWS` | Elite chances by tier and wave; the 1% row is `'undefined'` for T22–T24 | Community chart | The panel's elite rows (exact to T12) | Held to T12 / Play |
| `mechanics/enemies/elite-spawn-chance.ts:145` `expectedEliteKillsPerWave` | Elites a wave, slot model | Chart footer | Each wave's increase in Vampires, Rays and Scatters | Held |
| `save/survival/state.ts:117` | Elite split 1/3 each when there are no runs | Default | The same increases, by type | Held |
| `data/enemies/data.ts:105` `BOSS_WAVE_SPAWN_ROWS` | Boss every 9 / 8 / 7 / 6 / 5 waves on T14+ | Derived from More Bosses | The panel's Boss column on T14+ | Play |
| `mechanics/enemies/elite-spawn-chance.ts:192` and `data/enemies/data.ts:127` | Fleets from wave 15000 − 250·(tier−1), every 100 waves; the T14+ chart | Wiki | Fleet columns, long runs | Play |
| `mechanics/waves/main-spawn-type-chances-constants.ts:11-14` | Coin-mix fit 3.294 / 3.019 / 2.881 by tier | Fit | Each wave's increase by type, against the panel's chances | Held |
| `mechanics/resource-drops/wave-ordinary-coin-weight.ts:24` against `save/planning/coin-inputs.ts:39` | Protector worth 1 coin, or 3 | Disagree within the SDK | Coins gained on waves with and without Protectors | Held |
| `data/enemies/data.ts:18` | 50% coin decay after three waves alive; 4% mass a wave | Wiki | Not modelled | — |
| `mechanics/survival/constants.ts:59` | A Vampire drains 2% of max health a second | Wiki | Health trace with a Vampire alive | Capture (2e) |
| `mechanics/survival/constants.ts:56`; `incoming-damage.ts:45-54` | Melee heat-up 4% a hit; Scatter and Boss melee; Ranged, Ray and Vampire not | Wiki; a model choice | Health trace | Capture (2e) |

### 3.3 Survival and eHP

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `mechanics/survival/constants.ts:91-98` | Hit curves `log(0.02 / 0.05 / 0.5)`, exponent 0.5 | "A placeholder, not a measurement" | Damage Taken and each Damage Blocked layer per 10 waves (sweeps), then per wave | Held / Capture (2d) |
| `mechanics/survival/constants.ts:106-110` `SURVIVAL_DEFAULT_ASSUMPTIONS` | Damage taken is after mitigation; max-health growth heals current; no packages on skipped waves; lifesteal on | Model choices | Damage Taken against health lost; health around a max-health step; Recovery Packages on a skipped wave; Lifesteal row | Held / Capture (2e) |
| `mechanics/effective-paths/hp.ts:100` | Death Wave health a standing ×(5 + 0.25·L) | Sheet | Health pop-up's "Bonus from Death Wave"; Bonus Health Gained; max health | Held: disagrees (§2) |
| `save/survival/state.ts:166,169` | Death Wave health 0; kill speed from workshop Damage alone | Placeholders | As above; the Damage card's value | Held / Capture (2a) |
| `mechanics/survival/healing.ts:67` | Lifesteal estimated from the health of enemies projectiles kill | "An estimate" | Health Regenerated / Lifesteal per 10 waves | Held |
| `mechanics/combat/damage-reduction.ts:50` against the knowledge base `defensePercent` (wiki, unverified) | Multiplicative layers before Defense Absolute, or Chrono and Flame Bot after it | Game code against the wiki | The Damage Blocked rows' sizes against each other | Held |
| `mechanics/workshop/overcap.ts:15` | Health and Regen above in-run level 6000 scale by the Damage curve | None given | The Health and Health Regen cards above level 6000 | Capture (2a) |
| `mechanics/survival/simulate.ts:131` | Free upgrades land evenly on every uncapped upgrade of a tab | Model choice | Card levels between two snapshots | Capture (2a) |
| Knowledge caps (`knowledge/compartments/tower.ts:143-149`) | Free upgrade 0.9075, thorns 0.99, game speed 6.25 | Wiki | The cards' values at their caps | Capture (2a) |

### 3.4 Damage (eDamage)

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `mechanics/effective-paths/firing/compute.ts:33` `bulletsPerSecond` | ×0.375 from 42 attack speed; `0.505 − 0.005·⌊AS−16⌋` from 16 | Sheet | Projectiles Count per game second (sweeps) against the Attack Speed card | Held + Capture (2a) |
| `firing/compute.ts:56` | Rapid fire ×3.75 / 3.65 / 3.5 / 3.35 by attack speed | Sheet | The same, against the Rapid Fire cards | Held + Capture (2a) |
| `mechanics/effective-paths/damage-stats.ts:35,52,59` | Critical Chance mastery added to crit chance, to super-crit chance, and to the super-crit multiplier | Sheet | The Critical Chance, Super Crit Chance and Super Crit Mult cards | Capture (2a) |
| `damage-stats.ts:225` `attackSpeed` | Order of workshop, lab, card, substat, enhancement, relic and vault | Sheet (order unconfirmed) | The Attack Speed card, and its OTHER DETAILS | Capture (2a, 2b) |
| `damage-stats.ts:266` `effectiveRangeMetres` | Range past 80 m discounted up to 16% at 220 m | Sheet `FUDDSMATH_RANGE` | None in battle | — |
| `damage-stats.ts:465` `spotlightCoverage` | `min(1, q·(angle+4°)/360)` | Sheet | Killed With Effect Active / Spotlight share | Held |
| `damage-stats.ts:484` `superTowerEffectiveBonus` | Mastery adds `0.35·(bonus−1)` to bullets, scaled by Spotlight coverage | Sheet | — | — |
| `mechanics/effective-paths/damage-base.ts:134` `projectFundingMultiplier` | `1 + rate·log10(cash)` | Sheet; the module's text says "the number of digits" (`data/modules/templates.ts:287`) | Damage card or OTHER DETAILS read beside the cash | Capture (2a, 2b) |
| `mechanics/effective-paths/uw-dps.ts:37` `deathWaveDps` | `damage / cooldown × quantity × (5 + 1.5·amp lab)` | Sheet scenario | Damage / Death Wave, Enemies Hit By / Death Wave (sweeps) | Held |
| `mechanics/effective-paths/ultimate-weapons.ts:57` | Chain Lightning quantity `⌊base + sub⌋ + 0.6`; the game shows 2 at level 0 | Sheet | Enemies Hit By / Chain Lightning against procs | Held |
| `mechanics/effective-paths/edamage-config.ts:516-563` | Player guesses: 120 fps, 0 spawns a second, Amp Strike share 0, heat-up hits 1 | Defaults | Counts, Enemies Hit By and Total Enemies per game second | Held |
| `mechanics/combat/thorns.ts:19` against `mechanics/workshop/screen-value.ts:126` | Thorns relic multiplied (Reddit) or added as points (the Workshop screen) | Disagree within the SDK | The Thorn Damage card | Capture (2a) |
| `mechanics/combat/thorns.ts:47` | Protector penalty 30% (the wiki says 60) | Contradiction on record | Thorns damage on enemies inside a Protector aura | — (not separable from STATS) |

### 3.5 Economy

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `mechanics/effective-paths/eecon-stats.ts:95` and `mechanics/resource-drops/coin-multipliers.ts:323` | Coin Bonus enhancement squared on kill coins | Neither cites a source ("Why it is squared is not stated anywhere") | All Coins Bonuses' rows, and Coins / Kill per kill | Capture (2c) / Held |
| `mechanics/effective-paths/eecon-stats.ts:190` against `mechanics/resource-drops/coin-multipliers.ts:166` | Golden Tower coin multiplier: vault on the whole sum (native 29.1) or no vault at all (Reddit) | Disagree within the SDK | Coins / Golden Tower against Golden Tower's kills | Held |
| `eecon-stats.ts:264`, `coin-multipliers.ts:184` | Golden Combo `(1 + 0.0003·(L+1))^kills` | Sheet | Coins / Golden Combo, Largest Golden Combo | Held |
| `eecon-stats.ts:273` | Black Hole coins `1 + 0.5·lab × killShare` | Sheet | Killed With Effect Active / Black Hole share | Held |
| `mechanics/effective-paths/eecon-compute.ts:623-629` `SHEET_DEFAULT_ECONOMY_ESTIMATES` | 7 kills a second; Black Hole and Golden Bot kill shares 1; Extra Orb tag share 0.9 | Sheet defaults | Total Enemies per game second; Killed With Effect Active; Enemies Hit By / Orbs | Held |
| `eecon-compute.ts:328` | Death Wave's coin window is its quantity × 4 s | Sheet | Coins / Death Wave per wave | Held |
| `mechanics/resource-drops/coin-simulation.ts:138` against `coin-generator-modules.ts:85` | Golden Bot coverage: bot range / tower range, or its square | Disagree within the SDK | Killed With Effect Active / Golden Bot against the cards' ranges | Held + Capture (2a) |
| `mechanics/resource-drops/coin-fetch.ts:11` | Fetch pays 0.2% of coins a minute | Community / wiki | Coins Fetched | Held |
| `mechanics/enemies/drops-wave-context.ts:36-39`, `data/currency/data.ts:211` | Cells an elite: `(1+T)/2` to T13, a table from T14 | Wiki | Cells Earned against elite kills | Held |
| `mechanics/resource-drops/card-rewards.ts:30,45` | Critical Coin eligibility; the Cells card added after the multipliers | Community FAQ, Reddit | Coins / Critical Coin; Cells Earned | Held |
| `mechanics/uptime/compute.ts:184,189,410,431,437,444` | 0.31 + 0.69·chance packages a wave; Galaxy Compressor 10 / 13 / 17 / 20 s; Inner Land Mines cooldown ≥ 37; the tournament condition; Death Wave lasts waves × 4 s; Smart Missiles qty / 5 × 2 | None given | Recovery Packages per wave; the Coins / Golden Tower and Death Wave timelines | Held |
| `data/modules/templates.ts` | Module unique values by rarity (Project Funding, Black Hole Digestor, Galaxy Compressor, Multiverse Nexus, …) | No facts file | OTHER DETAILS where the game names them | Capture (2b) |
| `mechanics/coin-bonus/compute.ts:105` | Total Coin Bonus row by row; matched once (x30.07). The pack, enhancement and Coins+ rows were never seen active | Live screen, one account | All Coins Bonuses | Capture (2c) / Play |

### 3.6 Perks and heat

| SDK | Value | Source | Tested by | Status |
|---|---|---|---|---|
| `knowledge/known-contradictions.json` (`perk.perkWaveRequirement`) | Multiply or add | Code against the wiki | `perkWaves` (§2) | Held |
| `mechanics/battle-conditions/tournament-heat-bc.ts:48` `TOURNAMENT_HEAT_WAVE_TABLE` | Heat from 95% at wave 0 down to 5% or 20% at 1000 | Wiki | Each `tournamentHeat` condition's level by wave | Held |
| `mechanics/battle-conditions/conditions.ts:10`, `tournament-heat-bc.ts:135` | ELS Reduction divisors 315 and 366 | One tooltip at T20 W7324 | Level-skip counts on T14+ | Play |
| Tier Overheat (MAP Open) | Skip Decay 100 and More Fleets 1 from wave 10000+ | Game data, not in `TIER_DATA` | Long runs | Play |

## 4. Phase 1: checks on what runs already record

Each check is added to `sdk-check.ts` under its rules:

- every predicted figure is an SDK export, called with what the run recorded;
- where the SDK has no function, the check applies its stated rule and says so, or skips with the reason;
- export names are confirmed with the SDK's MCP tools when the check is written.

The names below are those found in the SDK on 2026-12-05.

| # | Check | Reads | Against | Agreement | Runs that have it |
|---|---|---|---|---|---|
| 1 | `deathWaveHealth` | `upgradeInfo` "Bonus from Death Wave"; sweeps' Bonus Health Gained / From Death Wave; `health.csv` max | `computeEffectiveHealth` (eHP, Death Wave term); the survival state's Death Wave fraction | Each reading against the model, by wave | 2026-12-05 03:08, 03:57, 04:22, 06:47 |
| 2 | `waveSkipChains` | Jump lengths in `wavesSkippedBefore`; Recovery Packages and coins on the wave after a skip | `waveSkipChance(k, …)` for every k; `waveSkipExpectedSkipsPerProc`; `WAVE_SKIP_SKIPPED_WAVE_MULT` | 95% interval per k | 2026-12-04 15:08 (1,129 steps) |
| 3 | `eliteSpawns`, `coinMix` | Each wave's increase in each type's count | `expectedEliteKillsPerWave`; `ordinarySpawnChancesForCoinMix`; the panel's own chances | 95% interval by band of 250 waves | 2026-12-04 15:08 and every run with `stats` |
| 4 | `coinsPerWave`, `coinSources` | `cash.coinsGained` and the `statsMore` coin rows each wave; sweeps' Coins and Killed With Effect Active | `simulateWaveCoinRows`; `spotlightCoverage`; `goldenBotRangeCoverageFraction`; `SHEET_DEFAULT_ECONOMY_ESTIMATES` | 95% interval; each share against its default | 2026-12-05 06:47 (coins); all sweep runs (sources) |
| 5 | `survivalBands` | Sweeps' change over 10 waves in Damage Taken, each Damage Blocked layer, Health Regenerated by source and Recovery Packages | `simulateSurvivalRunFromSave` over the same waves | Band totals within the simulation's spread; the order of the layers | 2026-12-04 15:08 (141 sweeps) |
| 6 | `tournamentHeat` | `tournamentHeat` levels by wave | `getHeatRampPercent`; `TOURNAMENT_HEAT_WAVE_TABLE` | Exact | 2026-12-05 03:08 (16), 03:57 (12), 04:22 (5) |
| 7 | `roundStatsVsExport` | `roundStats` rows | The export's battle record for the same battle (`save/battle`) | Exact, as written | 2026-12-05 03:08, 04:22 |
| 8 | `damageAttribution` | Damage Dealt and the source rows (sweeps, ROUND STATS) | Their sum | Exact, as written | Every sweep run |
| 9 | `berserker` | Berserker's damage absorbed and bonus (`upgradeInfo`) | The Berserker card's formula | Exact, as written | 2026-12-05 runs (6 readings with a bonus) |
| 10 | `firing` | Projectiles Count per Game Time (sweeps) | `bulletsPerSecond`, `realGameSpeed` | 95% interval | Every sweep run; complete only with Phase 2a's Attack Speed |

`perkWaves` also gets the adding rule as a second prediction, so its summary says which rule the game follows.

**Built 2026-12-07:** checks 1 (`deathWaveHealth`), 5 (`survival`), 7 (`roundStats`) and 8 (`damageAttribution`), with
`towerStats` and `coinBonuses` for Phase 2's capture (results in §1). Each marks the rules it chose for itself as
`GUESS` in the table and as `guesses` in its summary line. Checks 2, 3, 4, 6, 9 and 10, and the adding rule for
`perkWaves`, are still to build.

## 5. Phase 2: new capture

In order of what each settles for its cost:

### 2a. The tower's stats, from the upgrade cards (`towerStats`)

**Built.** A full pass of the three tabs measured about 15–20 s paused, not 2–4 s, so it runs once a battle at the set-up; every other look at the panel is read for free. The damage and regeneration beside the tile go on every row (`towerStrip`). See the README's "The tower's stats".

- **What it reads.** Every card's value, as the game writes it, with its in-run level.
  - On each upgrade visit, the cards the visit passes, which it has already parsed.
  - A full pass of the three tabs at the set-up, where the game is paused already.
  - The visit after each export rewrite.
- **What it writes.** A `towerStats` event: `wave` and `battle`, then `stats`, each `{value, level}` by the table's
  name.
- **Files.** `UpgradePanel.swift` (keep `UpgradeCard.value`), `GameDriver.swift` (the set-up pass),
  `Records.swift`.
- **Cost.** Nothing on a visit. The set-up pass is a few drags with the game paused, about 2 to 4 seconds a
  battle.
- **What it settles.**
  - The composed value every SDK model starts from.
  - The crit mastery counted three times; Attack Speed's order; Thorns relic multiplied or added; Health and
    Regen above level 6000; the dissonance boost on Knockback; the free-upgrade and package caps.
  - The free-upgrade and package-chance figures `rates` has no SDK value for today.
  - Attack Speed for `firing`.

### 2c. The coin multiplier and All Coins Bonuses (`coinBonuses`)

**Built.** The multiplier did not move through a whole battle, so it is read once at each battle's set-up (and watched for a change), not on every look. See the README's "The coin multiplier and All Coins Bonuses".

- **What it reads.**
  - The "xN" left of the Tier / Wave tile, on every look made with the modal closed.
  - Once a battle at the set-up, a tap on the multiplier opens All Coins Bonuses. Every row is read, and the
    pop-up is closed by its X.
- **What it writes.** `coinMultiplier` in `cash.csv` and the wave's row; a `coinBonuses` event with the rows as
  written; a kept `coin-bonuses-<time>.png`.
- **Files.** `Screen.swift` (the known pop-up), `GameDriver.swift`, `Cash.swift`.
- **Cost.** One tap and read a battle, with the game paused.
- **What it settles.**
  - `computeTotalCoinBonus` row by row.
  - The enhancement squared on kill coins, read against Coins / Kill.
  - Whether the multiplier moves with Golden Tower or a perk.

### 2b. Upgrade info pop-ups on a schedule

**Built.** A pop-up costs about 1.5 s, so the schedule is Health every 50 waves and Damage once a visit, inside pauses the tool makes anyway, and a one-off `./capture --info-survey` reads all 48 once per game version instead of every battle. See the README's "Buying upgrades".

- **What it reads.**
  - Health every 50 waves, for the Death Wave curve.
  - Damage at each visit, for Project Funding and Berserker.
  - Every stat once a battle, so its OTHER DETAILS list (which bonuses the game names) is on record.
- **What it writes.** `upgradeInfo` as now, with `why: "survey"`.
- **Files.** `UpgradeInfoPopUp.swift`, called from the visit.
- **Cost.** One tap, a read and a close for each, inside a visit's pause. The first-of-battle pass is the largest:
  48 pop-ups at roughly half a second each.
- **What it settles.** The Death Wave health curve (check 1); Project Funding as log10 or as digits; the
  module and relic bonuses the game names.

### 2d. Damage and healing rows every wave (`--survival-every N`)

**Built**, every wave as the user chose: the leg is taken after the Utility picture and returns to Utility's view, so the visit's tuned way back is unchanged, and it is left out of a wave too short for it before the visit is. See the README's "The survival rows, every wave".

- **What it reads.** Damage Taken, Bonus Health Gained, Health Regenerated and Damage Blocked, beside Utility.
  - Those four sections and Utility with Counts are more than one screenshot holds.
  - So the visit either takes a second screenshot after a short drag, or alternates the two views wave by wave.
- **What it writes.** `survival` in the wave's row, keyed like `utility`, with its time and reader; `survival.csv`.
- **Files.** `Utility.swift`, `StatsListMap.swift`.
- **Cost.** About 0.5 s a visit for the second screenshot. It is held to the visit's back-off for overruns and
  measured in `timings.json`.
- **What it settles.** The survival model's hit curves and layer order, wave by wave instead of 10 waves at a time
  (check 5).

### 2e. A health trace (`--health-trace`, experimental)

**Built**, off by default. The window runs its own short frame loop from the pieces the Demon Mode watch uses, rather than a factored-out shared loop, so the tuned watch is untouched. See the README's "The health trace".

- **What it reads.** For a window of K waves every M, the modal stays closed and the bar is read on every frame,
  by the watch Demon Mode already uses.
- **What it writes.** `health-trace.csv`, one line per change. The rows of the window say STATS was not read.
- **Files.** `DemonMode.swift` (the frame watch), `Run.swift`, `Options.swift`.
- **Cost.** STATS goes unread for the window.
- **What it settles.**
  - Regen during the cooldown.
  - A Vampire's drain.
  - A Ray's cadence.
  - Whether growth in max health heals current health.
  - Whether packages fall on skipped waves.

### Tests

- Unit tests for each new reader, on kept pictures in `Tests/Fixtures`:
  - card values, from `upgrades-<tab>.png` kept by `--upgrades-probe`;
  - the coin multiplier, from any kept battle screen;
  - All Coins Bonuses, from the first live run's `coin-bonuses-<time>.png`, since none is kept yet.
- `swift test` must pass.
- One short live battle (a bare `./capture`) must write `towerStats`, `coinBonuses` and the survival rows,
  and must show in `timings.json` what each costs.

## 6. Battles worth recording

These need no code:

- **T13 and T14.** The runs of 2026-12-04 (one T13 at 06:15; three T14 at 06:40, 07:46 and 08:11) through
  `pnpm sdk-fixtures`, so the SDK's panel tables reach past T12.
- **Higher tiers (T15–T24) when reached.** Boss intervals, fleets, the elite band between one and two certain
  elites, and the 1% elite row on T22–T24.
- **Leagues other than Gold.**
- **A battle past wave 10000.** Tier Overheat.
- **Accounts with a mastery the runs lack.** Wave Skip, Enemy Balance.
- **Accounts with coin rows never seen active.** Packs, ad ×1.5, Coins+, an assist Generator.
