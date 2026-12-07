/**
 * Puts what a TowerCollect run recorded next to what TheTowerSDK predicts for the same inputs:
 * what the SDK predicts against what the game showed.
 *
 * The SDK models much of what the tool records (the Wave Info panel, when perks fall due, in-run
 * prices, enemy level skips, the spawn rate), and its knowledge oracle marks many of those models
 * unverified. A run is hours of the game's own figures, so it is a test of them. For each run
 * folder this writes `sdk-check.jsonl` there (or `<run>.sdk-check.jsonl` in the `--out` folder):
 * one line for each comparison that disagreed, then one `{"kind":"summary"}` line for each check. It prints a table per run: the check, how many
 * comparisons it made, how many agreed, the largest error, the first wave that disagreed, and a
 * word on what it found.
 *
 *   node node_modules/tsx/dist/cli.mjs sdk-check.ts out/<run> [out/<run> …] [--out <folder>]
 *
 * A run whose events do not name every battle its readings have (TowerCollect before 9c73688,
 * for a battle it did not start) has its events put in battles by time (run-battles.ts); the
 * table says so, and the file's first line is `{"kind":"battles"}` with the sentence.
 *
 * Every predicted figure is an SDK export called with what the run recorded: the panel's tier,
 * wave and skip counters, and the account in the game's own export copied beside the run (cards,
 * labs, in-run levels, perks picked). Nothing here works a game figure out for itself. What is
 * written here is how the game WRITES a number: the panel cuts health to two decimals and rounds
 * speeds through single precision (both from the SDK's own panel tests), and a button abbreviates
 * a price. One check has no SDK function to call: when a perk falls due, which the SDK gives as a
 * stated rule and its parts (`PERK_WAVE_REQUIREMENT_FORMULA`, `PERK_WAVES_REQUIRED_BY_COUNT`,
 * `computePerkBenefitUp`); that check applies the rule as stated and says so. A check that needs
 * an input the run and its exports do not give says so and is skipped, rather than standing in a
 * default.
 *
 * Exact checks: waveInfo, perkWaves, prices, levelSkips, gameCounters. Measured checks, a rate
 * with its 95% interval beside the SDK's figure where it has one: rates, gameSpeed,
 * enemiesPerWave.
 *
 * Checks on the Phase 2 capture (docs/sdk-verification.md): towerStats (each upgrade card's value
 * against `computeWorkshopScreenValue`), coinBonuses (All Coins Bonuses against
 * `readTotalCoinBonusFromSaveRoot`), deathWaveHealth (the Health pop-up's "Bonus from Death Wave"
 * against `deathWaveHealthMultiplier` and the eHP model's standing cap), survival (the damage and
 * healing rows by band of 10 waves against `simulateSurvivalRunFromSave`), roundStats (ROUND
 * STATS against `buildRunData` of the battle record in a later export) and damageAttribution
 * (Damage Dealt against its sources). Where a check has to choose a rule no SDK export or reading
 * settles, it says so as a GUESS in the table and as `guesses` in its summary line. A run that may still be being written (its log has no closing lines and was
 * touched in the last ten minutes) is left alone.
 */
import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import os from 'node:os'
import path from 'node:path'

import { computeLabValueAtLevel, findToolLabBySlug, PERK_WAVE_REQUIREMENT_FORMULA } from '@beardedunicorn/thetowersdk/data'
import { PERK_WAVES_REQUIRED_BY_COUNT } from '@beardedunicorn/thetowersdk/knowledge'
import {
  ATTACK_LEVEL_SKIP_UTILITY_INDEX,
  computeWorkshopScreenValue,
  deathWaveHealthBonusPerTaggedKill,
  deathWaveHealthCap,
  deathWaveHealthMultiplier,
  dissonantBoostOfType,
  totalRelicBenefitByStat,
  WORKSHOP_SCREEN_FORMULA_BY_STAT,
  computeElsTrackSkipChance,
  computePerkBenefitUp,
  computeWaveBaseDamage,
  computeWaveBaseHealthRaw,
  computeWaveInfoBossWaveInterval,
  computeWaveInfoPanelSummary,
  ELS_ATTACK_MODULE_SUBSTAT_LABEL,
  ELS_HEALTH_MODULE_SUBSTAT_LABEL,
  enemyBalanceSpawnMultiplier,
  enemyStatLevelFromSkipCounts,
  expectedEnemiesPerWaveFromAccount,
  HEALTH_LEVEL_SKIP_UTILITY_INDEX,
  isBossSpawnWave,
  isEliteEnemyType,
  isFleetEnemyType,
  levelSkipLabBenefitIncreaseActive,
  realGameSpeed,
  simulateEnemyLevelSkips,
  standardPerkBonusPctFromLabLevel,
  VAULT_ELS_ATTACK_NODE_ID,
  VAULT_ELS_HEALTH_NODE_ID,
  waveInfoEnemyMass,
  waveInfoEnemySpeed,
  waveInfoPanelWaveCooldownSeconds,
  waveInfoPanelWaveTimeSeconds,
  waveInfoSpawnChancePct,
  waveInfoSpawnChances,
  waveSkipChance,
} from '@beardedunicorn/thetowersdk/mechanics'
import type { TotalCoinBonusBreakdown, WorkshopScreenInput } from '@beardedunicorn/thetowersdk/mechanics'
import {
  buildEffectiveEconomyInputsFromSave,
  buildRunData,
  decodeModuleSaveSubstats,
  listImportableBattleRuns,
  listPerkCatalogRows,
  readCardsFromSaveRoot,
  readCurrentRunFromSaveRoot,
  readCurrentRunProgressFromSaveRoot,
  readDissonanceBoostWaveForTierType,
  readDissonanceBoostWavesByType,
  readInRunLevelsFromSaveRoot,
  readLabLevelsBySlugFromSaveRoot,
  readLabsFromSaveRoot,
  readModulesFromSaveRoot,
  readPerksPickedFromSaveRoot,
  readRelicsFromSaveRoot,
  readToolExportJson,
  readTotalCoinBonusFromSaveRoot,
  readTournamentsFromSaveRoot,
  readVaultFromSaveRoot,
  readWorkshopFromSaveRoot,
  simulateSurvivalRunFromSave,
} from '@beardedunicorn/thetowersdk/save'

import { battlesSentence, eventBattles, runFile } from './run-battles.ts'

const here = path.dirname(new URL(import.meta.url).pathname)

// ── What a run folder holds ──────────────────────────────────────────────────────────────────

interface EnemyCell { chance?: string, health?: string, attack?: string, speed?: string, mass?: string }

/** A line of `readings.jsonl` that is a wave's row (see README, "What it writes"). */
interface Reading {
  tier: number
  panelWave: number
  battle: number
  complete: boolean
  stale?: boolean
  attackSkips: number
  healthSkips: number
  spawnRate: number
  enemies: Record<string, EnemyCell>
  wavesSkippedBefore?: number
  wavesUnseenBefore?: number
  stats?: Record<string, string>
  statsCapturedAt?: string
  utility?: Record<string, string>
  utilityCapturedAt?: string
  waveSeconds?: number
  capturedAt: string
  /** When the row's wave was read, in ms since the epoch. */
  time: number
}

interface RunEvent { kind: string, at: string, battle?: number, time: number, [field: string]: unknown }

type Root = Record<string, unknown>
type League = NonNullable<ReturnType<typeof readTournamentsFromSaveRoot>>['league']
type CurrentRun = NonNullable<ReturnType<typeof readCurrentRunFromSaveRoot>>

/** The account a battle was played with, as one export copy has it. */
interface Account {
  /** Wave Accelerator card level, `null` when the card preset in use lacks it. */
  waveAcceleratorLevel: number | null
  waveAcceleratorMastery: number | null
  enemyBalanceMastery: number | null
  /** Enemy Balance card's spawn multiplier, 1 without the card. */
  enemyBalanceMult: number
  waveSkip: { equipped: boolean, level: number, mastery: number | null }
  labs: Map<string, number>
  league: League | null
  /** Why an input above could not be read, when one could not. */
  unreadable: string[]
}

/** One copy of the game's export in `exports/`, with what the SDK's readers make of it. */
interface ExportCopy {
  file: string
  why: string
  battle: number
  exportedAt: number
  root: Root
  run: CurrentRun | null
  account: Account
  /** Whether it is of the battle in progress (not the battle before, nor a finished one). */
  usable: boolean
}

interface Battle {
  number: number
  tier: number
  rows: Reading[]
  events: RunEvent[]
  /** Usable copies, by `exportedAt`. */
  exports: ExportCopy[]
  /** Every copy the tool made in this battle, usable or not, by `exportedAt`. */
  allExports: ExportCopy[]
  tournament: boolean
}

interface Run {
  dir: string
  name: string
  info: Record<string, unknown>
  /** The run's local clock, in minutes ahead of UTC. */
  offsetMinutes: number
  battles: Battle[]
  /** Said when the events were put in battles by time (run-battles.ts). */
  battlesNote?: string
}

/**
 * A run's times are local and carry no zone ("2026-12-04T15-44-15-221"); the export's own time
 * is UTC. `run.json` says when the run started with its offset, and that offset turns the one into
 * the other (a run that crossed a change of clocks would be off by the hour after it).
 */
function localTime(stamp: string | undefined, offsetMinutes: number): number {
  const match = stamp ? /^(\d{4})-(\d{2})-(\d{2})T(\d{2})-(\d{2})-(\d{2})(?:-(\d{1,3}))?$/.exec(stamp) : null
  if (!match) return Number.NaN
  const [, y, mo, d, h, mi, s, ms] = match
  return Date.UTC(+y!, +mo! - 1, +d!, +h!, +mi!, +s!, ms ? +ms.padEnd(3, '0') : 0) - offsetMinutes * 60_000
}

function readJsonLines(file: string): Record<string, unknown>[] {
  if (!existsSync(file)) return []
  return readFileSync(file, 'utf8').split('\n').filter(line => line.trim()).map(line => JSON.parse(line) as Record<string, unknown>)
}

/** The card's mastery level is its mastery lab's, once the card's mastery is unlocked (as the SDK's coin-bonus reader reads Coins mastery). */
const MASTERY_LAB: Record<string, string> = { wa: 'wave_accelerator_mastery', eb: 'enemy_balance_mastery', ws: 'wave_skip_mastery' }

function readAccount(root: Root): Account {
  const unreadable: string[] = []
  const labs = new Map<string, number>()
  for (const row of readLabsFromSaveRoot(root)?.researches ?? []) if (row.slug) labs.set(row.slug, row.level)
  const cards = readCardsFromSaveRoot(root)
  if (!cards) unreadable.push('the export has no cards')
  const card = (slug: string) => {
    const row = cards?.cards.find(c => c.slug === slug)
    const equipped = !!row && row.unlocked && row.active
    let mastery: number | null = null
    if (row?.masteryUnlocked) {
      const level = labs.get(MASTERY_LAB[slug]!)
      if (level == null) unreadable.push(`the ${row.name} card's mastery is unlocked but its lab is not in the export`)
      else mastery = level
    }
    return { equipped, level: row?.level ?? 0, mastery }
  }
  const wa = card('wa')
  const eb = card('eb')
  const ws = card('ws')
  return {
    waveAcceleratorLevel: wa.equipped ? wa.level : null,
    waveAcceleratorMastery: wa.equipped ? wa.mastery : null,
    enemyBalanceMastery: eb.equipped ? eb.mastery : null,
    enemyBalanceMult: eb.equipped ? enemyBalanceSpawnMultiplier(eb.level) : 1,
    waveSkip: { equipped: ws.equipped, level: ws.level, mastery: ws.equipped ? ws.mastery : null },
    labs,
    league: readTournamentsFromSaveRoot(root)?.league ?? null,
    unreadable,
  }
}

function loadRun(dir: string): Run {
  const info = JSON.parse(readFileSync(path.join(dir, 'run.json'), 'utf8')) as Record<string, unknown>
  const offset = /([+-])(\d{2}):(\d{2})$/.exec(String(info.startedAt ?? ''))
  if (!offset) throw new Error(`run.json has no start time with its offset: ${String(info.startedAt)}`)
  const offsetMinutes = (offset[1] === '-' ? -1 : 1) * (Number(offset[2]) * 60 + Number(offset[3]))

  // Rows, with a count read after its row was written ("lateStats") put back on its row.
  const rows: Reading[] = []
  const late: Record<string, unknown>[] = []
  for (const line of readJsonLines(runFile(dir, 'readings.jsonl'))) {
    if (line.kind === 'lateStats') late.push(line)
    if (line.kind) continue
    const row = line as unknown as Reading
    row.time = localTime(row.capturedAt, offsetMinutes)
    rows.push(row)
  }
  for (const line of late) {
    const row = rows.find(r => r.battle === line.battle && r.tier === line.tier && r.panelWave === line.wave)
    if (row && !row.stats) Object.assign(row, { stats: line.stats, statsCapturedAt: line.statsCapturedAt })
  }

  // A run whose events do not name every battle its readings have: they are put in battles by time.
  const written = readJsonLines(runFile(dir, 'events.jsonl'))
  const { events: lines, starts } = eventBattles(rows, written)
  const battlesNote = starts
    ? battlesSentence(path.basename(dir), info.commit, [...new Set(written.map(line => line.battle as number))].sort((a, b) => a - b), starts)
    : undefined
  const events = lines.map(line => ({ ...line, time: localTime(String(line.at), offsetMinutes) }) as RunEvent)

  const battles = new Map<number, Battle>()
  for (const row of rows) {
    let battle = battles.get(row.battle)
    if (!battle) {
      battle = { number: row.battle, tier: row.tier, rows: [], events: [], exports: [], allExports: [], tournament: false }
      battles.set(row.battle, battle)
    }
    battle.rows.push(row)
  }
  for (const event of events) {
    const battle = battles.get(Number(event.battle))
    if (!battle) continue
    battle.events.push(event)
    if (event.kind === 'tournament') battle.tournament = true
  }

  // The export copies. A copy is of the battle in progress when the round is active, on the
  // battle's tier, and (for the copy taken as the battle started, which can be up to five
  // minutes old and of the battle before) no further on than the battle's first row.
  for (const battle of battles.values()) {
    const firstWave = Math.min(...battle.rows.map(r => r.panelWave))
    for (const event of battle.events) {
      if (event.kind !== 'exportSaved' || typeof event.file !== 'string') continue
      const file = path.join(dir, event.file)
      if (!existsSync(file)) continue
      const root = readToolExportJson(new Uint8Array(readFileSync(file)))
      if (!root) continue
      const run = readCurrentRunFromSaveRoot(root)
      const exportedAt = Date.parse(String(event.exportedAt))
      const usable = !!run && run.roundActive === true && run.currentWave > 0 && run.currentTier === battle.tier
        && (event.why !== 'start' || run.currentWave <= firstWave)
      battle.allExports.push({ file: event.file, why: String(event.why), battle: battle.number, exportedAt, root, run, account: readAccount(root), usable })
    }
    battle.allExports.sort((a, b) => a.exportedAt - b.exportedAt)
    // A copy that goes back in waves is not of this battle.
    let lastWave = 0
    for (const copy of battle.allExports) {
      if (!copy.usable) continue
      if (copy.run!.currentWave < lastWave) { copy.usable = false; continue }
      lastWave = copy.run!.currentWave
      battle.exports.push(copy)
    }
  }
  return { dir, name: path.basename(dir), info, offsetMinutes, battles: [...battles.values()].sort((a, b) => a.number - b.number), battlesNote }
}

/** The usable copy nearest in time, or `null` when the battle has none. */
function nearestExport(battle: Battle, time: number): ExportCopy | null {
  let best: ExportCopy | null = null
  for (const copy of battle.exports) if (!best || Math.abs(copy.exportedAt - time) < Math.abs(best.exportedAt - time)) best = copy
  return best
}

// ── How the game writes a number (presentation, not game rules) ──────────────────────────────

/** The panel's suffixes; the SDK's panel test reads K to q, and the game goes on past them. */
const SUFFIX: Record<string, number> = { K: 1e3, M: 1e6, B: 1e9, T: 1e12, q: 1e15, Q: 1e18, s: 1e21, S: 1e24, O: 1e27, N: 1e30, D: 1e33 }

/** "21.35B" → the mantissa in hundredths (2135) and the unit (1e9). From the SDK's panel test. */
function parsePanelNumber(text: string): { hundredths: number, unit: number } | null {
  const match = /^(\d+)\.(\d{2})([A-Za-z]?)$/.exec(text)
  if (!match) return null
  const unit = match[3] ? SUFFIX[match[3]] : 1
  if (!unit) return null
  return { hundredths: Number(match[1]) * 100 + Number(match[2]), unit }
}

/** The panel cuts to two decimals; it does not round. From the SDK's panel test. */
function asPanelHundredths(value: number, unit: number): number {
  return Math.floor(value / (unit / 100))
}

/**
 * A speed as the panel writes it. The game holds it in single precision and shows it to seven
 * significant digits before rounding to two decimals: 1.05499995 is written 1.06. From the SDK's
 * panel test.
 */
function asPanelSpeed(value: number): number {
  return Math.round(Number((Number(value.toPrecision(7)) * 100).toPrecision(9))) / 100
}

/**
 * An elite row's chance as the panel writes it: two decimals below 2%, a whole percent cut down
 * from there (`waveInfoEliteSpawnChancePct`'s own description of the panel).
 */
function asPanelEliteChance(pct: number): number {
  return pct < 2 ? Math.floor(pct * 100 + 1e-9) / 100 : Math.floor(pct + 1e-9)
}

function parsePercent(text: string | undefined): number | null {
  const match = text ? /^(\d+(?:\.\d+)?)%$/.exec(text) : null
  return match ? Number(match[1]) : null
}

/**
 * A count as STATS or a button writes it: "11665" exactly, or "2.36K" to its last digit. `step`
 * is what that last digit is worth, so "2.36K" is 2360 give or take 10.
 */
function parseCount(text: string | number | undefined): { value: number, step: number } | null {
  if (typeof text === 'number') return Number.isFinite(text) ? { value: text, step: 1 } : null
  const match = text ? /^(\d+)(?:\.(\d+))?([A-Za-z]?)$/.exec(text.replace(/,/g, '')) : null
  if (!match) return null
  const unit = match[3] ? SUFFIX[match[3]] : 1
  if (!unit) return null
  const decimals = match[2]?.length ?? 0
  return { value: Number(`${match[1]}.${match[2] ?? '0'}`) * unit, step: unit / 10 ** decimals }
}

/** What the last digit of a price on a button is worth: whole cash below 1,000, else two decimals of K, M, B …. */
function priceStep(value: number): number {
  if (value < 1000) return 1
  return 10 ** (3 * Math.floor(Math.log10(value) / 3)) / 100
}

// ── Tallies ──────────────────────────────────────────────────────────────────────────────────

interface Where { battle: number, wave: number | null }

/** One check's comparisons: what it compared, what agreed, and each that did not. */
class Tally {
  compared = 0
  matched = 0
  largest = 0
  largestAt: Where | null = null
  first: Where | null = null
  detail: string[] = []
  skipped: string | null = null
  lines: Record<string, unknown>[] = []
  /** Rules this check had to choose for itself, with no SDK export or game reading to settle them. */
  guesses: string[] = []

  constructor(readonly check: string) {}

  add(where: Where, ok: boolean, error: number, fields: Record<string, unknown>): void {
    if (Math.abs(error) < 1e-9) error = 0
    this.compared += 1
    if (ok) this.matched += 1
    else {
      this.first ??= where
      this.lines.push({ kind: this.check, battle: where.battle, wave: where.wave, ...fields, error })
    }
    if (Number.isFinite(error) && Math.abs(error) > Math.abs(this.largest)) {
      this.largest = error
      this.largestAt = where
    }
  }

  skip(reason: string): this {
    this.skipped = reason
    return this
  }

  /** Records a rule the check chose itself; the table and the summary line mark it GUESS. */
  guess(rule: string): this {
    if (!this.guesses.includes(rule)) this.guesses.push(rule)
    return this
  }
}

function mean(values: readonly number[]): number {
  return values.reduce((a, b) => a + b, 0) / values.length
}

/** Mean with its 95% interval (normal, from the sample's own spread). */
function meanInterval(values: readonly number[]): { mean: number, low: number, high: number, n: number } {
  const n = values.length
  const m = mean(values)
  const sd = n > 1 ? Math.sqrt(values.reduce((a, v) => a + (v - m) ** 2, 0) / (n - 1)) : Number.NaN
  const half = 1.96 * sd / Math.sqrt(n)
  return { mean: m, low: m - half, high: m + half, n }
}

/** A share with its 95% Wilson interval. */
function shareInterval(k: number, n: number): { share: number, low: number, high: number } {
  const z = 1.96
  const p = k / n
  const d = 1 + z * z / n
  const c = (p + z * z / (2 * n)) / d
  const h = z * Math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
  return { share: p, low: c - h, high: c + h }
}

function median(values: readonly number[]): number {
  const sorted = [...values].sort((a, b) => a - b)
  const middle = Math.floor(sorted.length / 2)
  return sorted.length % 2 ? sorted[middle]! : (sorted[middle - 1]! + sorted[middle]!) / 2
}

/** Median with its 95% interval from the order statistics (no assumption about the spread's shape). */
function medianInterval(values: readonly number[]): { median: number, low: number, high: number, n: number } {
  const sorted = [...values].sort((a, b) => a - b)
  const n = sorted.length
  const half = 1.96 * Math.sqrt(n) / 2
  const lowRank = Math.max(1, Math.floor(n / 2 - half))
  const highRank = Math.min(n, Math.ceil(n / 2 + half + 1))
  return { median: median(sorted), low: sorted[lowRank - 1]!, high: sorted[highRank - 1]!, n }
}

function fmt(value: number, digits = 2): string {
  if (!Number.isFinite(value)) return String(value)
  return Number.isInteger(value) ? String(value) : value.toFixed(digits)
}

/** The previous row of the same battle when it is the wave just before, with no wave skipped or unseen between. */
function playedAfter(rows: readonly Reading[], index: number): Reading | null {
  const row = rows[index]!
  const previous = rows[index - 1]
  if (!previous) return null
  if ((row.wavesSkippedBefore ?? 0) > 0 || (row.wavesUnseenBefore ?? 0) > 0) return null
  return row.panelWave === previous.panelWave + 1 ? previous : null
}

// ── 1. waveInfo: the panel, row by row ───────────────────────────────────────────────────────

/**
 * Observed / SDK base, for Basic's health or attack. The panel cuts to two decimals, so a row says
 * only that the account's multiplier k lies in [low, high): k × base, cut, is what it showed.
 */
interface RatioRow { battle: number, wave: number, ratio: number, low: number, high: number, rounding: number, exact: boolean, observed: string, predicted: number }

function ratioRow(battle: number, wave: number, text: string, predicted: number): RatioRow | null {
  const panel = parsePanelNumber(text)
  if (!panel || panel.hundredths <= 0 || !(predicted > 0)) return null
  const step = panel.unit / 100
  return {
    battle, wave, observed: text, predicted,
    ratio: panel.hundredths * step / predicted,
    low: panel.hundredths * step / predicted,
    high: (panel.hundredths + 1) * step / predicted,
    rounding: 1 / panel.hundredths,
    exact: asPanelHundredths(predicted, panel.unit) === panel.hundredths,
  }
}

/**
 * Account multipliers are not read, but they do not change within a battle, so one k should fit
 * every row of it. The k that fits the most rows is found by sweeping the rows' ranges; a row
 * whose range misses it disagrees, by how far its ratio lies from k.
 */
function finishRatio(tally: Tally, rows: RatioRow[]): void {
  if (!rows.length) {
    tally.skip('no complete row with a readable figure')
    return
  }
  const byBattle = new Map<number, RatioRow[]>()
  for (const row of rows) byBattle.set(row.battle, [...byBattle.get(row.battle) ?? [], row])
  for (const [battle, list] of byBattle) {
    const edges = list.flatMap(r => [{ at: r.low, step: 1 }, { at: r.high, step: -1 }]).sort((a, b) => a.at - b.at || a.step - b.step)
    let count = 0
    let best = 0
    let k = list[0]!.ratio
    for (let i = 0; i < edges.length; i += 1) {
      count += edges[i]!.step
      const next = edges[i + 1]
      if (count > best && next && next.at > edges[i]!.at) {
        best = count
        k = (edges[i]!.at + next.at) / 2
      }
    }
    for (const row of list) {
      const fits = row.low <= k && k < row.high
      tally.add({ battle, wave: row.wave }, fits, fits ? 0 : row.ratio / k - 1, {
        observed: row.observed, predicted: row.predicted, ratio: row.ratio, bestK: k,
      })
    }
    const ratios = list.map(r => r.ratio)
    const low = Math.min(...ratios)
    const high = Math.max(...ratios)
    tally.detail.push(`b${battle}: observed/SDK ${low.toFixed(4)}–${high.toFixed(4)}, spread ${((high / low - 1) * 100).toFixed(2)}% against the panel's cut of ≤${(Math.max(...list.map(r => r.rounding)) * 100).toFixed(2)}%; one k=${k.toFixed(4)} fits ${best}/${list.length} rows; ${list.filter(r => r.exact).length}/${list.length} equal the SDK base itself after the cut`)
  }
}

function checkWaveInfo(run: Run): Tally[] {
  const spawn = new Tally('waveInfo/spawnRate')
  const chances = new Tally('waveInfo/chances')
  const elite = new Tally('waveInfo/eliteChance')
  const boss = new Tally('waveInfo/boss')
  const fleet = new Tally('waveInfo/fleetChance')
  const speed = new Tally('waveInfo/speed')
  const mass = new Tally('waveInfo/mass')
  const health = new Tally('waveInfo/basicHealthRatio')
  const attack = new Tally('waveInfo/basicAttackRatio')
  const healthRows: RatioRow[] = []
  const attackRows: RatioRow[] = []
  const speedOff = new Map<string, number>()
  const massOff = new Map<string, number>()
  const spawnPairs = new Map<string, number>()

  for (const battle of run.battles) {
    const tournament = battle.tournament
    let used = 0
    let sprintBosses = 0
    let lastWave: number | null = null
    for (const row of battle.rows) {
      if (!row.complete) continue
      if (row.stale && !tournament) continue
      used += 1
      const { tier, panelWave: wave } = row
      // Whether the wave before was this battle's last row: in a tournament only such a row is
      // surely past the Intro Sprint (below).
      const followsLast = lastWave === wave - 1
      lastWave = wave
      const where = { battle: battle.number, wave }
      const copy = nearestExport(battle, row.time)
      const account = copy?.account ?? null
      const league = tournament ? account?.league ?? null : null

      // Spawn rate: Wave Accelerator's level and mastery, and Enemy Balance's mastery, are the
      // card preset's in the export.
      if (account && !account.unreadable.length) {
        const predicted = computeWaveInfoPanelSummary(tier, wave, {
          healthSkips: row.healthSkips,
          attackSkips: row.attackSkips,
          tournament,
          league,
          waveAcceleratorLevel: account.waveAcceleratorLevel,
          waveAcceleratorMastery: account.waveAcceleratorMastery,
          enemyBalanceMastery: account.enemyBalanceMastery,
        }).spawnRateCap
        spawn.add(where, predicted === row.spawnRate, row.spawnRate - predicted, { observed: row.spawnRate, predicted })
        if (predicted !== row.spawnRate) {
          const key = `${predicted}→${row.spawnRate}`
          spawnPairs.set(key, (spawnPairs.get(key) ?? 0) + 1)
        }
      }

      // The five ordinary chances, as one comparison a row. A tournament's are its league's, where
      // the SDK has read it (Gold, from 3.10.0), and its tier's otherwise.
      const sdkChances = waveInfoSpawnChances(tier, wave, { tournament, league })
      const observedChances: Record<string, number | null> = {}
      let worst = 0
      let readable = true
      for (const type of ['Basic', 'Fast', 'Tank', 'Ranged', 'Protector'] as const) {
        const observed = parsePercent(row.enemies[type]?.chance)
        observedChances[type] = observed
        if (observed == null) readable = false
        else if (Math.abs(observed - sdkChances[type]) > Math.abs(worst)) worst = observed - sdkChances[type]
      }
      if (readable) chances.add(where, worst === 0, worst, { observed: observedChances, predicted: sdkChances })

      for (const [type, cell] of Object.entries(row.enemies)) {
        const enemyType = type as Parameters<typeof waveInfoEnemySpeed>[0]['enemyType']
        const input = {
          tier,
          wave,
          enemyType,
          tournament,
          league,
          enemyBalanceMastery: account?.enemyBalanceMastery ?? null,
          fastEnemySpeedLabLevel: account?.labs.get('fast_enemy_speed') ?? 0,
        }
        const observedChance = parsePercent(cell.chance)
        if (observedChance != null) {
          if (isEliteEnemyType(type)) {
            const predicted = asPanelEliteChance(waveInfoSpawnChancePct(input))
            elite.add(where, Math.round(predicted * 100) === Math.round(observedChance * 100), observedChance - predicted, { enemy: type, observed: cell.chance, predicted })
          }
          else if (isFleetEnemyType(type)) {
            const predicted = waveInfoSpawnChancePct(input)
            fleet.add(where, predicted === observedChance, observedChance - predicted, { enemy: type, observed: cell.chance, predicted })
          }
          else if (type === 'Boss' && tournament && !followsLast) {
            // A tournament's Intro Sprint shows a boss on every wave it shows, nine skipped
            // between (wave 1 among them); More Bosses' interval holds from the end of it. A row
            // that does not follow the wave before may be one of the sprint's, so its Boss row is
            // not compared.
            sprintBosses += 1
          }
          else if (type === 'Boss' && (!tournament || league)) {
            const interval = computeWaveInfoBossWaveInterval({ tier, tournament, league })
            const predicted = isBossSpawnWave(wave, interval) ? 100 : 0
            boss.add(where, predicted === observedChance, observedChance - predicted, { observed: cell.chance, predicted, bossInterval: interval })
          }
        }
        // Fast's speed takes the Fast Enemy Speed lab, so speeds wait for an export.
        const observedSpeed = Number(cell.speed)
        if (cell.speed && Number.isFinite(observedSpeed) && account) {
          const predicted = asPanelSpeed(waveInfoEnemySpeed(input))
          const ok = Math.round(predicted * 100) === Math.round(observedSpeed * 100)
          speed.add(where, ok, observedSpeed - predicted, { enemy: type, observed: cell.speed, predicted })
          if (!ok) speedOff.set(type, (speedOff.get(type) ?? 0) + 1)
        }
        const observedMass = Number(cell.mass)
        if (cell.mass && Number.isFinite(observedMass)) {
          const predicted = waveInfoEnemyMass(input)
          // The SDK's own test: within a hundredth of the panel's figure.
          const ok = Math.abs(predicted - observedMass) < 0.01
          mass.add(where, ok, ok ? 0 : observedMass - predicted, { enemy: type, observed: cell.mass, predicted })
          if (!ok) massOff.set(type, (massOff.get(type) ?? 0) + 1)
        }
      }

      // Basic's health and attack against the SDK's base at the level the skip counters leave.
      const basic = row.enemies.Basic
      if (basic?.health) {
        const predicted = computeWaveBaseHealthRaw({ tier, wave: enemyStatLevelFromSkipCounts(wave, row.healthSkips), tournament })
        const ratio = ratioRow(battle.number, wave, basic.health, predicted)
        if (ratio) healthRows.push(ratio)
      }
      if (basic?.attack) {
        const predicted = computeWaveBaseDamage({ tier, wave: enemyStatLevelFromSkipCounts(wave, row.attackSkips), tournament })
        const ratio = ratioRow(battle.number, wave, basic.attack, predicted)
        if (ratio) attackRows.push(ratio)
      }
    }
    if (!battle.exports.length && used) {
      spawn.detail.push(`b${battle.number}: not compared, no export copy of the battle to read its cards from`)
      speed.detail.push(`b${battle.number}: not compared, no export copy of the battle to read the Fast Enemy Speed lab from`)
    }
    const account = battle.exports[0]?.account
    if (account?.unreadable.length) spawn.detail.push(`b${battle.number}: not compared, ${account.unreadable.join('; ')}`)
    else if (account) {
      const wa = account.waveAcceleratorLevel == null ? 'not equipped' : `level ${account.waveAcceleratorLevel}, mastery ${account.waveAcceleratorMastery ?? 'none'}`
      spawn.detail.push(`b${battle.number}${tournament ? ` (tournament, ${account.league ?? 'league unknown'})` : ''}: Wave Accelerator ${wa}; Enemy Balance mastery ${account.enemyBalanceMastery ?? 'none'}`)
    }
    if (tournament && !account?.league) boss.detail.push(`b${battle.number}: not compared, the tournament's league is not in an export`)
    if (sprintBosses) boss.detail.push(`b${battle.number}: ${sprintBosses} row${sprintBosses === 1 ? '' : 's'} not following the wave before not compared (the Intro Sprint shows a boss on every wave it shows)`)
  }
  if (spawnPairs.size) spawn.detail.push(`SDK→game: ${[...spawnPairs].sort((a, b) => b[1] - a[1]).slice(0, 8).map(([k, n]) => `${k} ×${n}`).join(', ')}`)
  if (speedOff.size) speed.detail.push(`off by type: ${[...speedOff].map(([k, n]) => `${k} ${n}`).join(', ')}`)
  if (massOff.size) mass.detail.push(`off by type: ${[...massOff].map(([k, n]) => `${k} ${n}`).join(', ')}`)
  finishRatio(health, healthRows)
  finishRatio(attack, attackRows)
  for (const tally of [spawn, chances, elite, boss, fleet, speed, mass]) if (!tally.compared && !tally.skipped) tally.skip(tally.detail.join('; ') || 'no complete row to compare')
  return [spawn, chances, elite, boss, fleet, speed, mass, health, attack]
}

// ── 2. perkWaves: when perks fall due ────────────────────────────────────────────────────────

/** The Perk Wave Requirement perk's catalog index. */
const PERK_WAVE_REQUIREMENT = listPerkCatalogRows().find(row => row.name.startsWith('Perk Wave Requirement'))?.index

/**
 * The wave perk `k` falls due at, with `quantity` Perk Wave Requirement perks taken.
 *
 * The SDK has no function for this; it has the parts and the rule. The base for each perk is
 * `PERK_WAVES_REQUIRED_BY_COUNT` (by how many perks were taken before it), the perk's benefit is
 * `computePerkBenefitUp`, the lab's waves are its catalog value, and the rule is the SDK's
 * `PERK_WAVE_REQUIREMENT_FORMULA` in the order its oracle gives ("subtract the Waves Required lab
 * from the base wave; multiply by (1 - Perk Wave Requirement benefit); truncate toward zero").
 * How the intervals add up is the oracle's `perk.wavesRequired` entry: perk k falls due at k
 * intervals, a shorter interval reaches back, and past the 20th perk the 250 base counts on from
 * the 20th threshold.
 */
function perkDueWave(k: number, quantity: number, labWaves: number, standardPerksBonus: number): number {
  const benefit = computePerkBenefitUp({ index: PERK_WAVE_REQUIREMENT!, quantity, standardPerksBonus }) ?? 0
  let wave = 0
  for (let perk = 1; perk <= k; perk += 1) {
    const base = [...PERK_WAVES_REQUIRED_BY_COUNT].reverse().find(row => row.afterPerks <= perk - 1)!.waves
    wave += Math.trunc((1 - benefit) * (base - labWaves))
  }
  return wave
}

function checkPerkWaves(run: Run): Tally[] {
  const tally = new Tally('perkWaves')
  if (PERK_WAVE_REQUIREMENT == null) return [tally.skip('the SDK\'s perk catalog has no Perk Wave Requirement perk')]
  tally.detail.push(`SDK rule: ${PERK_WAVE_REQUIREMENT_FORMULA.formula}`)
  for (const battle of run.battles) {
    const bars = battle.events.filter(e => e.kind === 'perkBar')
    if (!bars.length) continue
    // The picks, with the wave of each, from the battle's last usable copy: they are kept in
    // order, so any later copy holds every pick an earlier one does.
    const copy = battle.exports.at(-1)
    const picks = copy ? readPerksPickedFromSaveRoot(copy.root)?.picks : null
    if (!copy || !picks) {
      tally.detail.push(`b${battle.number}: ${bars.length} perkBar events not compared, no export copy with the perks picked`)
      continue
    }
    const labLevel = (slug: string) => {
      const lab = findToolLabBySlug(slug)
      const level = copy.account.labs.get(slug)
      return lab && level != null ? computeLabValueAtLevel(lab, level) : null
    }
    const labWaves = labLevel('waves_required')
    const spbLevel = copy.account.labs.get('standard_perks_bonus')
    if (labWaves == null || spbLevel == null) {
      tally.detail.push(`b${battle.number}: not compared, the Waves Required or Standard Perk Bonus lab is not in the export`)
      continue
    }
    // computePerkBenefitUp takes the bonus as a fraction; the lab gives it in percent.
    const spb = standardPerkBonusPctFromLabLevel(spbLevel) / 100
    tally.detail.push(`b${battle.number}: Waves Required lab ${labWaves} waves, Standard Perk Bonus ${fmt(spb * 100)}%, ${picks.length} picks in the last export`)
    let afterLastExport = 0
    for (const bar of bars) {
      const seenAt = Number(bar.wave)
      if (bar.time > copy.exportedAt) { afterLastExport += 1; continue }
      const where = { battle: battle.number, wave: seenAt }
      const taken = picks.filter(p => p.wave <= seenAt)
      const quantity = taken.filter(p => p.perk === PERK_WAVE_REQUIREMENT).length
      if (typeof bar.next === 'number') {
        const predicted = perkDueWave(taken.length + 1, quantity, labWaves, spb)
        tally.add(where, predicted === bar.next, bar.next - predicted, {
          field: 'next', observed: bar.next, predicted, perksTaken: taken.length, perkWaveRequirementTaken: quantity, toolTaken: bar.taken,
        })
      }
      if (typeof bar.before === 'number') {
        const before = picks.filter(p => p.wave < (bar.before as number))
        const quantityBefore = before.filter(p => p.perk === PERK_WAVE_REQUIREMENT).length
        const predicted = perkDueWave(before.length + 1, quantityBefore, labWaves, spb)
        tally.add(where, predicted === bar.before, bar.before - predicted, {
          field: 'before', observed: bar.before, predicted, perksTakenBefore: before.length, perkWaveRequirementTaken: quantityBefore,
        })
      }
    }
    if (afterLastExport) tally.detail.push(`b${battle.number}: ${afterLastExport} perkBar events after the last export not compared (the picks after it are not known)`)
  }
  if (!tally.compared) tally.skip(tally.detail.slice(1).join('; ') || 'no perkBar event')
  return [tally]
}

// ── 3. prices: the cash on the upgrade buttons ───────────────────────────────────────────────

interface UpgradeTable { source: string, upgrades: { tab: string, index: number, name: string, stat: string, maxLevel: number, prices: number[] }[] }

/**
 * The table the tool buys by: `in-run-upgrades.json` beside this file, or, when that has not been
 * written, written now from in-run-upgrades.ts into a temporary folder.
 */
function loadUpgradeTable(): UpgradeTable {
  let file = path.join(here, 'in-run-upgrades.json')
  if (!existsSync(file)) {
    file = path.join(mkdtempSync(path.join(os.tmpdir(), 'sdk-check-')), 'in-run-upgrades.json')
    const tsx = createRequire(import.meta.url).resolve('tsx/cli')
    execFileSync(process.execPath, [tsx, path.join(here, 'in-run-upgrades.ts'), file], { stdio: 'ignore' })
  }
  return JSON.parse(readFileSync(file, 'utf8')) as UpgradeTable
}

function checkPrices(run: Run, table: UpgradeTable): Tally[] {
  const tally = new Tally('prices')
  tally.detail.push(`table: ${table.source}`)
  const offStats = new Map<string, number>()
  for (const battle of run.battles) {
    for (const event of battle.events) {
      if (event.kind !== 'upgradeBought') continue
      if (!(Number(event.taps) > 0 || Number(event.levels) > 0)) continue
      const stat = String(event.stat)
      const row = table.upgrades.find(u => u.name === stat || u.stat === stat)
      if (!row) {
        tally.detail.push(`"${stat}" is not in the table`)
        continue
      }
      // The workshop level, from the copy nearest before the buy; a battle's copies all carry the
      // same workshop, so the nearest after stands in when there is none before.
      const copies = battle.allExports
      const copy = [...copies].reverse().find(c => c.exportedAt <= event.time) ?? copies.find(c => c.exportedAt > event.time)
      const workshop = copy ? readInRunLevelsFromSaveRoot(copy.root)?.rows.find(r => r.stat === row.stat || r.stat === row.name)?.workshop : undefined
      if (workshop == null) {
        tally.detail.push(`${stat}: no export with its workshop level`)
        continue
      }
      const level = Number(event.level)
      const levelBefore = typeof event.levelBefore === 'number' ? event.levelBefore : level - Number(event.levels)
      const where = { battle: battle.number, wave: Number(/Wave(\d+)/.exec(String(event.title))?.[1] ?? Number.NaN) }
      const compare = (field: string, observed: unknown, gained: number) => {
        if (typeof observed !== 'number') return
        const predicted = row.prices[gained]
        if (predicted == null) return
        const step = priceStep(predicted)
        const ok = Math.abs(observed - predicted) < step
        tally.add(where, ok, (observed - predicted) / step, {
          stat, field, observed, predicted, gained, workshop, toolGained: event.gained, exportWhy: copy!.why, errorUnit: 'last digit on the button',
        })
        if (!ok) offStats.set(stat, (offStats.get(stat) ?? 0) + 1)
      }
      compare('priceBefore', event.priceBefore, levelBefore - workshop)
      compare('priceAfter', event.priceAfter, level - workshop)
    }
  }
  if (offStats.size) tally.detail.push(`off: ${[...offStats].map(([k, n]) => `${k} ×${n}`).join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.slice(1).join('; ') || 'no upgrade bought')
  return [tally]
}

// ── 4. levelSkips: enemy level skips against the SDK's counter ───────────────────────────────

const SKIP_KINDS = [
  { kind: 'attack', utility: 'Enemy Attack Levels Skipped', stat: 'Enemy Attack Level Skip', index: ATTACK_LEVEL_SKIP_UTILITY_INDEX, panel: 'attackSkips', saveField: 'enemyAttackLevelSkips', module: ELS_ATTACK_MODULE_SUBSTAT_LABEL, vault: VAULT_ELS_ATTACK_NODE_ID, lab: 'enemy_attack_level_skip' },
  { kind: 'health', utility: 'Enemy Health Levels Skipped', stat: 'Enemy Health Level Skip', index: HEALTH_LEVEL_SKIP_UTILITY_INDEX, panel: 'healthSkips', saveField: 'enemyHealthLevelSkips', module: ELS_HEALTH_MODULE_SUBSTAT_LABEL, vault: VAULT_ELS_HEALTH_NODE_ID, lab: 'enemy_health_level_skip' },
] as const

/**
 * The stored skip chance at each in-run level of one track, from what else the account adds: the
 * Enemy Level Skip+ enhancement, the power-vault stars and the lab. A module with an Enemy Level
 * Skip substat would add too; the SDK's save readers give its effect id but not its value, so an
 * account with one is not checked.
 */
function skipChanceReader(copy: ExportCopy, kind: (typeof SKIP_KINDS)[number]): ((level: number) => number) | string {
  for (const module of readModulesFromSaveRoot(copy.root)?.equipped ?? []) {
    const substats = decodeModuleSaveSubstats(module.category as Parameters<typeof decodeModuleSaveSubstats>[0], module.effects, module.effectLocked, { role: module.role })
    if (substats.some(s => s.label === kind.module)) return `an equipped ${module.category} carries ${kind.module}, whose value the SDK's readers do not give`
  }
  const enhancements = (readWorkshopFromSaveRoot(copy.root)?.active as { enhancementLevels?: Record<string, number> } | undefined)?.enhancementLevels
  const enhancementKey = enhancements ? Object.keys(enhancements).find(k => /ENEMY_LEVEL_SKIP/.test(k)) : undefined
  if (!enhancements || !enhancementKey) return 'the export has no Enemy Level Skip+ enhancement level'
  const node = readVaultFromSaveRoot(copy.root)?.powerNodes.find(n => n.id === kind.vault)
  const stars = node?.unlocked ? node.level : 0
  const labLevel = copy.account.labs.get(kind.lab)
  if (labLevel == null) return `the export has no ${kind.lab} lab`
  const sources = {
    primaryAttackPct: 0, assistAttackPct: 0, primaryHealthPct: 0, assistHealthPct: 0,
    ...(kind.kind === 'attack' ? { vaultAttackStars: stars, labAttackBenefitIncrease: labLevel ? levelSkipLabBenefitIncreaseActive(labLevel) : 0 } : { vaultHealthStars: stars, labHealthBenefitIncrease: labLevel ? levelSkipLabBenefitIncreaseActive(labLevel) : 0 }),
  }
  const enhancement = enhancements[enhancementKey]!
  return (level: number) => computeElsTrackSkipChance(kind.kind, level, enhancement, sources)
}

function checkLevelSkips(run: Run): Tally[] {
  const utilityTally = new Tally('levelSkips/utility')
  const exportTally = new Tally('levelSkips/export')
  const panelTally = new Tally('levelSkips/panelVsUtility')
  for (const battle of run.battles) {
    // The panel's counters against the utility list's, on the same row.
    for (const row of battle.rows) {
      if (!row.utility) continue
      for (const kind of SKIP_KINDS) {
        const counted = parseCount(row.utility[kind.utility])
        if (!counted || counted.step !== 1) continue
        const panel = row[kind.panel]
        panelTally.add({ battle: battle.number, wave: row.panelWave }, panel === counted.value, panel - counted.value, { track: kind.kind, panel, utility: counted.value })
      }
    }

    if (battle.tournament) {
      utilityTally.detail.push(`b${battle.number}: not simulated, a tournament's heat changes the skip chance as it goes and simulateEnemyLevelSkips takes one chance`)
      continue
    }
    if (!battle.exports.length) {
      utilityTally.detail.push(`b${battle.number}: not simulated, no export copy with the in-run levels`)
      continue
    }
    for (const kind of SKIP_KINDS) {
      const chanceAt = skipChanceReader(battle.exports.at(-1)!, kind)
      if (typeof chanceAt === 'string') {
        utilityTally.detail.push(`b${battle.number} ${kind.kind}: not simulated, ${chanceAt}`)
        continue
      }
      // The in-run level of the track is known at each copy, and only rises in a battle (free
      // upgrades and buys), so between two copies it lies between theirs. The chance at a wave
      // is the SDK's for that level; the counter adds it up wave by wave, and a counter that
      // adds a changing chance passes as many whole skips as one that adds their mean, so the
      // SDK's simulation is given the mean up to the wave, once at the lowest level each wave
      // could have had and once at the highest.
      const points = battle.exports.map(c => ({ wave: c.run!.currentWave, level: c.run!.upgradeUtilityLevel[kind.index] ?? Number.NaN }))
      const workshop = readInRunLevelsFromSaveRoot(battle.exports[0]!.root)?.rows.find(r => r.stat === kind.stat)?.workshop
      if (workshop == null || points.some(p => !Number.isFinite(p.level))) {
        utilityTally.detail.push(`b${battle.number} ${kind.kind}: not simulated, the export has no level for ${kind.stat}`)
        continue
      }
      const lastWave = points.at(-1)!.wave
      const low = [0]
      const high = [0]
      for (let wave = 1; wave <= lastWave; wave += 1) {
        const below = [...points].reverse().find(p => p.wave <= wave)
        const above = points.find(p => p.wave >= wave)!
        low.push(low[wave - 1]! + chanceAt(below ? below.level : workshop))
        high.push(high[wave - 1]! + chanceAt(above.level))
      }
      // A count read at wave W holds the waves before it, and perhaps W's own: the lowest it can
      // be is the counter through W − 1 at the lowest levels, the highest through W at the highest.
      const predict = (wave: number) => ({
        low: wave > 1 ? simulateEnemyLevelSkips(wave - 1, low[wave - 1]! / (wave - 1)).totalSkips : 0,
        high: simulateEnemyLevelSkips(wave, high[wave]! / wave).totalSkips,
      })
      const compare = (tally: Tally, wave: number, observed: number, extra: Record<string, unknown>) => {
        const { low: lo, high: hi } = predict(wave)
        const error = observed < lo ? observed - lo : observed > hi ? observed - hi : 0
        tally.add({ battle: battle.number, wave }, error === 0, error, { track: kind.kind, observed, predictedLow: lo, predictedHigh: hi, ...extra })
      }
      let beyond = 0
      for (const row of battle.rows) {
        const counted = row.utility ? parseCount(row.utility[kind.utility]) : null
        if (!counted || counted.step !== 1 || row.panelWave < 1) continue
        if (row.panelWave > lastWave) { beyond += 1; continue }
        compare(utilityTally, row.panelWave, counted.value, {})
      }
      for (const copy of battle.exports) {
        const observed = copy.root[kind.saveField]
        if (typeof observed === 'number') compare(exportTally, copy.run!.currentWave, observed, { file: copy.file })
      }
      const last = predict(lastWave)
      const naive = simulateEnemyLevelSkips(lastWave, chanceAt(points.at(-1)!.level)).totalSkips
      const gameCount = battle.exports.at(-1)!.root[kind.saveField]
      utilityTally.detail.push(`b${battle.number} ${kind.kind}: in-run level ${workshop}→${points.at(-1)!.level}; at W${lastWave} the game counts ${String(gameCount)}, the SDK ${last.low}–${last.high} (${naive} with the last chance held all battle)${beyond ? `; ${beyond} rows after the last copy not compared` : ''}`)
    }
  }
  if (!utilityTally.compared && !utilityTally.skipped) utilityTally.skip(utilityTally.detail.join('; ') || 'no row with the utility list read')
  if (!exportTally.compared) exportTally.skip(utilityTally.detail.join('; ') || 'no usable export copy')
  if (!panelTally.compared) panelTally.skip('no row with the utility list read')
  return [utilityTally, exportTally, panelTally]
}

// ── 5. gameCounters: STATS and the tool's own counts against the export's ────────────────────

/** STATS rows and the export fields that count the same enemies this round. */
const COUNTER_FIELDS: [stats: string, field: string][] = [
  ['Basic', 'totalEnemiesDestroyedNormalThisRound'],
  ['Fast', 'totalEnemiesDestroyedFastThisRound'],
  ['Tank', 'totalEnemiesDestroyedTankThisRound'],
  ['Ranged', 'totalEnemiesDestroyedRangedThisRound'],
  ['Boss', 'totalEnemiesDestroyedBossThisRound'],
  ['Protector', 'totalEnemiesDestroyedProtectorThisRound'],
  ['Vampires', 'totalEnemiesDestroyedVampiresThisRound'],
  ['Rays', 'totalEnemiesDestroyedRaysThisRound'],
  ['Scatters', 'totalEnemiesDestroyedScattersThisRound'],
  ['Saboteur', 'totalEnemiesDestroyedSaboteursThisRound'],
  ['Commander', 'totalEnemiesDestroyedCommandersThisRound'],
  ['Overcharge', 'totalEnemiesDestroyedOverchargesThisRound'],
  ['Total Enemies', 'totalEnemiesDestroyedThisRound'],
]

const FREE_UPGRADES: [utility: string, key: 'attack' | 'defense' | 'utility'][] = [
  ['Free Attack Upgrade', 'attack'],
  ['Free Defense Upgrade', 'defense'],
  ['Free Utility Upgrade', 'utility'],
]

/**
 * The tool's reading of a running count either side of the export's time: the reading just before
 * it and the one just after (the count can only have risen between them), and the value between
 * them in proportion to the time. `null` without a reading on both sides: past the last reading
 * the count has risen by an unknown amount.
 */
function bracket(battle: Battle, time: number, read: (row: Reading) => { value: number, step: number, time: number } | null) {
  let before: { value: number, step: number, time: number } | null = null
  let after: { value: number, step: number, time: number } | null = null
  for (const row of battle.rows) {
    const reading = read(row)
    if (!reading || !Number.isFinite(reading.time)) continue
    if (reading.time <= time && (!before || reading.time >= before.time)) before = reading
    if (reading.time > time && (!after || reading.time < after.time)) after = reading
  }
  if (!before || !after) return null
  const between = before.value + (after.value - before.value) * (time - before.time) / (after.time - before.time)
  return { before, after, between }
}

function checkGameCounters(run: Run): Tally[] {
  const { offsetMinutes } = run
  const byType = new Tally('gameCounters/byType')
  const total = new Tally('gameCounters/total')
  const free = new Tally('gameCounters/freeUpgrades')
  const skips = new Tally('gameCounters/wavesSkipped')
  const signed = new Map<string, number[]>()
  for (const battle of run.battles) {
    if (!battle.exports.length) {
      byType.detail.push(`b${battle.number}: no usable export copy`)
      continue
    }
    for (const copy of battle.exports) {
      const where = { battle: battle.number, wave: copy.run!.currentWave }
      for (const [statsName, field] of COUNTER_FIELDS) {
        const game = copy.root[field]
        if (typeof game !== 'number') continue
        const reading = bracket(battle, copy.exportedAt, row => {
          const counted = row.stats ? parseCount(row.stats[statsName]) : null
          return counted ? { ...counted, time: localTime(row.statsCapturedAt, offsetMinutes) } : null
        })
        if (!reading) continue
        // The game's count agrees when it lies between the STATS counts read either side of it.
        const below = game < reading.before.value - reading.before.step
        const above = game > reading.after.value + reading.after.step
        const tally = statsName === 'Total Enemies' ? total : byType
        const difference = reading.between - game
        // The error is how far outside the two readings the game's count lies.
        const outside = below ? game - reading.before.value : above ? game - reading.after.value : 0
        tally.add(where, !below && !above, outside, {
          stats: statsName, field, game, statsBefore: reading.before.value, statsAfter: reading.after.value,
          statsAtExport: Math.round(reading.between), secondsFromStatsBefore: (copy.exportedAt - reading.before.time) / 1000,
        })
        signed.set(statsName, [...signed.get(statsName) ?? [], difference])
      }
      for (const [name, key] of FREE_UPGRADES) {
        const game = copy.run!.freeUpgrades?.[key]
        if (typeof game !== 'number') continue
        const reading = bracket(battle, copy.exportedAt, row => {
          const counted = row.utility ? parseCount(row.utility[name]) : null
          return counted ? { ...counted, time: localTime(row.utilityCapturedAt, offsetMinutes) } : null
        })
        if (!reading) continue
        const ok = game >= reading.before.value - reading.before.step && game <= reading.after.value + reading.after.step
        free.add(where, ok, ok ? 0 : game < reading.before.value ? game - reading.before.value : game - reading.after.value, { utility: name, game, utilityBefore: reading.before.value, utilityAfter: reading.after.value })
      }
    }

    // Waves skipped: the game's own count against the tool's, both as gained since the battle's
    // first usable copy taken once the tool was watching (it may have joined the battle late).
    // The tool sees a skip as wave numbers the title jumped over; wave numbers that went by while
    // it was away were skipped or played unseen, so the game's count should lie between the first
    // and the two together.
    const firstWave = Math.min(...battle.rows.map(r => r.panelWave))
    const watched = battle.exports.filter(c => c.run!.currentWave >= firstWave)
    const first = watched[0]
    const gameStart = first?.root.wavesSkippedThisRound
    if (!first || typeof gameStart !== 'number') {
      skips.detail.push(`b${battle.number}: no export copy with the game's count taken while the tool was watching`)
      continue
    }
    const toolUpTo = (wave: number) => {
      let shown = 0
      let unseen = 0
      for (const row of battle.rows) {
        if (row.panelWave > wave) {
          // Waves gone by unseen before the next row may be below this wave.
          unseen += Math.min(row.wavesUnseenBefore ?? 0, Math.max(0, wave - (row.panelWave - (row.wavesUnseenBefore ?? 0)) + 1))
          break
        }
        shown += row.wavesSkippedBefore ?? 0
        unseen += row.wavesUnseenBefore ?? 0
      }
      return { shown, unseen }
    }
    const startTool = toolUpTo(first.run!.currentWave)
    for (const copy of watched.slice(1)) {
      const game = copy.root.wavesSkippedThisRound
      if (typeof game !== 'number') continue
      const tool = toolUpTo(copy.run!.currentWave)
      const gained = game - gameStart
      const low = tool.shown - startTool.shown - startTool.unseen
      const high = tool.shown + tool.unseen - startTool.shown
      const error = gained < low ? gained - low : gained > high ? gained - high : 0
      skips.add({ battle: battle.number, wave: copy.run!.currentWave }, error === 0, error, {
        gameGained: gained, toolShownGained: tool.shown - startTool.shown, toolUnseenGained: tool.unseen - startTool.unseen, sinceWave: first.run!.currentWave,
      })
    }
  }
  // Which way they lean. The export counts enemies destroyed. If STATS counted what spawned it
  // would run ahead by the enemies still alive, a good part of a wave's worth; level with the
  // export, it counts what was destroyed.
  const perWave: number[] = []
  for (const battle of run.battles) {
    for (let i = 1; i < battle.rows.length; i += 1) {
      const previous = playedAfter(battle.rows, i)
      const a = previous?.stats ? parseCount(previous.stats['Total Enemies']) : null
      const b = battle.rows[i]!.stats ? parseCount(battle.rows[i]!.stats!['Total Enemies']) : null
      if (a && b && b.value >= a.value) perWave.push(b.value - a.value)
    }
  }
  for (const tally of [byType, total]) {
    const parts: string[] = []
    for (const [name, values] of signed) {
      if ((name === 'Total Enemies') !== (tally === total)) continue
      const m = mean(values)
      parts.push(`${name} ${m >= 0 ? '+' : ''}${fmt(m, 1)}`)
    }
    if (parts.length) tally.detail.push(`STATS − game at the export's time, mean: ${parts.join(', ')}`)
  }
  const totals = signed.get('Total Enemies')
  if (totals?.length && perWave.length) {
    const lean = mean(totals)
    const wave = mean(perWave)
    total.detail.push(Math.abs(lean) < 0.1 * wave
      ? `a played wave adds ${fmt(wave, 0)}, so STATS is level with the game's count of enemies destroyed: it counts destroyed, not spawned`
      : lean > 0
        ? `a played wave adds ${fmt(wave, 0)}; STATS runs ahead of the game's destroyed count, which fits STATS counting enemies spawned`
        : `a played wave adds ${fmt(wave, 0)}; STATS runs behind the game's destroyed count`)
  }
  const none = run.battles.every(b => !b.exports.length) ? 'no usable export copy' : null
  if (!byType.compared) byType.skip(none ?? 'no STATS reading on both sides of an export copy')
  if (!total.compared) total.skip(none ?? 'no STATS Total Enemies reading on both sides of an export copy')
  if (!free.compared) free.skip(none ?? 'no utility list read on both sides of an export copy')
  if (!skips.compared) skips.skip(none ?? (skips.detail.join('; ') || 'fewer than two export copies while the tool was watching'))
  return [byType, total, free, skips]
}

// ── 6. rates: free upgrades, recovery packages and wave skips per wave ───────────────────────

function checkRates(run: Run): Tally[] {
  const freeTally = new Tally('rates/freeUpgrades')
  const recoveryTally = new Tally('rates/recoveryPackages')
  const skipTally = new Tally('rates/waveSkip')

  // The SDK's chances of a free upgrade or a recovery package need values its save readers say
  // they do not fill; its own list of what it leaves unfilled is the reason given.
  const anyCopy = run.battles.flatMap(b => b.exports)[0]
  const unfilled = anyCopy ? buildEffectiveEconomyInputsFromSave(anyCopy.root).unfilledConfig : []
  const reason = (pattern: RegExp) => unfilled.filter(u => pattern.test(u.input)).map(u => u.reason).join('; ')

  for (const battle of run.battles) {
    const increments = new Map<string, number[]>()
    for (let i = 1; i < battle.rows.length; i += 1) {
      const previous = playedAfter(battle.rows, i)
      const row = battle.rows[i]!
      if (!previous?.utility || !row.utility) continue
      for (const name of ['Free Attack Upgrade', 'Free Defense Upgrade', 'Free Utility Upgrade', 'Recovery Packages']) {
        const a = parseCount(previous.utility[name])
        const b = parseCount(row.utility[name])
        if (!a || !b || a.step !== 1 || b.step !== 1 || b.value < a.value) continue
        increments.set(name, [...increments.get(name) ?? [], b.value - a.value])
      }
    }
    for (const [name, values] of increments) {
      if (values.length < 2) continue
      const interval = meanInterval(values)
      const tally = name === 'Recovery Packages' ? recoveryTally : freeTally
      tally.detail.push(`b${battle.number} ${name}: ${interval.mean.toFixed(3)} per played wave (95% ${interval.low.toFixed(3)}–${interval.high.toFixed(3)}, n=${interval.n})`)
    }

    // Wave skips: each step from one row to the next that the tool saw whole (nothing unseen,
    // no row missing), and how many wave numbers the title jumped.
    let steps = 0
    const jumps = new Map<number, number>()
    for (let i = 1; i < battle.rows.length; i += 1) {
      const row = battle.rows[i]!
      const previous = battle.rows[i - 1]!
      if ((row.wavesUnseenBefore ?? 0) > 0) continue
      const skipped = row.wavesSkippedBefore ?? 0
      if (row.panelWave - previous.panelWave - 1 !== skipped) continue
      steps += 1
      if (skipped > 0) jumps.set(skipped, (jumps.get(skipped) ?? 0) + 1)
    }
    if (!steps) continue
    const skipping = [...jumps.values()].reduce((a, b) => a + b, 0)
    const frequency = shareInterval(skipping, steps)
    const doubles = jumps.get(2) ?? 0
    const double = skipping ? shareInterval(doubles, skipping) : null
    const copy = battle.exports.at(-1)
    let sdk = ''
    if (copy && !copy.account.unreadable.length) {
      const ws = copy.account.waveSkip
      const none = waveSkipChance(0, ws.equipped, ws.level, ws.mastery != null, ws.mastery ?? 0)
      const sdkFrequency = 1 - none
      const sdkDouble = sdkFrequency > 0 ? waveSkipChance(2, ws.equipped, ws.level, ws.mastery != null, ws.mastery ?? 0) / sdkFrequency : 0
      const where = { battle: battle.number, wave: null }
      const frequencyOk = sdkFrequency >= frequency.low && sdkFrequency <= frequency.high
      skipTally.add(where, frequencyOk, frequency.share - sdkFrequency, { field: 'skip share of steps', measured: frequency, sdk: sdkFrequency, steps })
      if (double) {
        const doubleOk = sdkDouble >= double.low && sdkDouble <= double.high
        skipTally.add(where, doubleOk, double.share - sdkDouble, { field: 'double share of skips', measured: double, sdk: sdkDouble, skips: skipping })
      }
      sdk = ` against the SDK's ${(sdkFrequency * 100).toFixed(1)}% and ${(sdkDouble * 100).toFixed(1)}% (Wave Skip card ${ws.equipped ? `level ${ws.level}${ws.mastery != null ? `, mastery ${ws.mastery}` : ''}` : 'not equipped'})`
    }
    else sdk = ' (no SDK figure: no export copy to read the Wave Skip card from)'
    skipTally.detail.push(`b${battle.number}: skipped on ${(frequency.share * 100).toFixed(1)}% of ${steps} steps (95% ${(frequency.low * 100).toFixed(1)}–${(frequency.high * 100).toFixed(1)}%), doubles ${double ? `${(double.share * 100).toFixed(1)}% of ${skipping} (95% ${(double.low * 100).toFixed(1)}–${(double.high * 100).toFixed(1)}%)` : 'none'}; jumps ${[...jumps].sort((a, b) => a[0] - b[0]).map(([k, n]) => `${k}:${n}`).join(' ')}${sdk}`)
  }
  freeTally.detail.push(`no SDK figure: ${reason(/freeUpgrade|cards|substats|perks/) || 'its save readers do not give the inputs'}`)
  recoveryTally.detail.push(`no SDK figure: ${reason(/recoveryPackage|cards|substats/) || 'its save readers do not give the inputs'}`)
  for (const tally of [freeTally, recoveryTally]) {
    if (tally.detail.length === 1) tally.skip(`no two consecutive played waves with the utility list read; ${tally.detail[0]}`)
  }
  if (!skipTally.compared && !skipTally.skipped) skipTally.skip(skipTally.detail.join('; ') || 'no step between rows seen whole')
  return [freeTally, recoveryTally, skipTally]
}

// ── 7. gameSpeed: game seconds per real second, and a wave's real length ──────────────────────

function checkGameSpeed(run: Run): Tally[] {
  const clockTally = new Tally('gameSpeed/clocks')
  const waveTally = new Tally('gameSpeed/waveLength')
  // The speed the tool set: run.json's, else --speed, else the tool's default of 5.
  const args = (run.info.arguments as string[] | undefined) ?? []
  const speedArg = args.indexOf('--speed')
  const nominal = typeof run.info.gameSpeed === 'number' ? run.info.gameSpeed : speedArg >= 0 ? Number(args[speedArg + 1]) : 5
  const sdkSpeed = realGameSpeed(nominal)
  clockTally.detail.push(`speed set x${nominal}; the SDK's real speed for it ${fmt(sdkSpeed)}`)

  for (const battle of run.battles) {
    const raw: number[] = []
    const adjusted: number[] = []
    for (let i = 1; i < battle.exports.length; i += 1) {
      const a = readCurrentRunProgressFromSaveRoot(battle.exports[i - 1]!.root)
      const b = readCurrentRunProgressFromSaveRoot(battle.exports[i]!.root)
      if (!a || !b || a.realSeconds == null || b.realSeconds == null || a.gameSeconds == null || b.gameSeconds == null) continue
      const from = battle.exports[i - 1]!.exportedAt
      const to = battle.exports[i]!.exportedAt
      const real = b.realSeconds - a.realSeconds
      const game = b.gameSeconds - a.gameSeconds
      if (real <= 0 || game <= 0) continue
      // A Mac that slept in between is left out; the tool's own pauses are taken off real time
      // for the second figure, since the game's real clock may run through them.
      if (battle.events.some(e => e.kind === 'slept' && e.time > from && e.time <= to)) continue
      const paused = battle.events
        .filter(e => e.paused === true && typeof e.seconds === 'number' && e.time > from && e.time <= to)
        .reduce((sum, e) => sum + (e.seconds as number), 0)
      raw.push(game / real)
      if (real - paused > 0) adjusted.push(game / (real - paused))
    }
    if (raw.length >= 2) {
      const all = meanInterval(raw)
      const less = meanInterval(adjusted)
      const ok = sdkSpeed >= all.low && sdkSpeed <= all.high
      clockTally.add({ battle: battle.number, wave: null }, ok, all.mean - sdkSpeed, { measured: all, measuredLessToolPauses: less, sdk: sdkSpeed, nominal })
      // Taking the tool's pauses off real time can only raise the figure; if that overshoots the
      // speed set, the game's real clock stood still through them and the plain figure is the one.
      const reading = less.mean > nominal
        ? `taking the tool's pauses off gives ${fmt(less.mean, 2)}, above the x${nominal} set, so the game's real clock stops while paused and ${fmt(all.mean, 3)} is the measured factor`
        : `less the tool's pauses ${fmt(less.mean, 3)}${less.n > 1 ? ` (95% ${fmt(less.low, 3)}–${fmt(less.high, 3)})` : ''}`
      clockTally.detail.push(`b${battle.number}: ${fmt(all.mean, 3)} game s per real s (95% ${fmt(all.low, 3)}–${fmt(all.high, 3)}, median ${fmt(median(raw), 3)}, ${raw.length} intervals between export copies); ${reading}`)
    }

    // Real seconds a played wave showed, against the panel's wave and cooldown at the set speed.
    const seconds: number[] = []
    for (let i = 1; i < battle.rows.length; i += 1) {
      const row = battle.rows[i]!
      if (playedAfter(battle.rows, i) && typeof row.waveSeconds === 'number' && row.waveSeconds > 0) seconds.push(row.waveSeconds)
    }
    const copy = battle.exports.at(-1)
    if (seconds.length < 2) continue
    if (!copy || copy.account.unreadable.length) {
      waveTally.detail.push(`b${battle.number}: not compared, no export copy to read the Wave Accelerator card from`)
      continue
    }
    const timing = { tournament: battle.tournament, waveAcceleratorLevel: copy.account.waveAcceleratorLevel }
    const gameSeconds = waveInfoPanelWaveTimeSeconds(timing) + waveInfoPanelWaveCooldownSeconds(timing)
    // A wave's length is skewed by the odd short or long one (a wave the tool was late or early
    // to see turn), so its median is the figure, with an interval from the order statistics.
    const measured = medianInterval(seconds)
    const average = meanInterval(seconds)
    const atSdkSpeed = gameSeconds / sdkSpeed
    const ok = atSdkSpeed >= measured.low && atSdkSpeed <= measured.high
    waveTally.add({ battle: battle.number, wave: null }, ok, measured.median - atSdkSpeed, { measuredMedian: measured, measuredMean: average, panelGameSeconds: gameSeconds, atNominal: gameSeconds / nominal, atSdkSpeed })
    waveTally.detail.push(`b${battle.number}: median ${fmt(measured.median, 2)} s a wave (95% ${fmt(measured.low, 2)}–${fmt(measured.high, 2)}, n=${seconds.length}; mean ${fmt(average.mean, 2)}); panel wave + cooldown ${fmt(gameSeconds, 2)} game s is ${fmt(gameSeconds / nominal, 2)} s at x${nominal} and ${fmt(atSdkSpeed, 2)} s at the SDK's x${fmt(sdkSpeed)}; measured factor x${fmt(gameSeconds / measured.median, 2)} (95% x${fmt(gameSeconds / measured.high, 2)}–x${fmt(gameSeconds / measured.low, 2)})`)
  }
  if (!clockTally.compared) clockTally.skip(`${clockTally.detail.join('; ')}; fewer than two intervals between export copies`)
  if (!waveTally.compared) waveTally.skip(waveTally.detail.join('; ') || 'fewer than two played waves with their length')
  return [clockTally, waveTally]
}

// ── 8. enemiesPerWave: what STATS gains in a played wave ─────────────────────────────────────

const BAND = 250

function checkEnemiesPerWave(run: Run): Tally[] {
  const tally = new Tally('enemiesPerWave')
  const ordinaryTypes = ['Basic', 'Fast', 'Tank', 'Ranged', 'Protector']
  for (const battle of run.battles) {
    const copy = battle.exports.at(-1)
    const bands = new Map<number, { ordinary: number[], total: number[], sdk: number[] }>()
    for (let i = 1; i < battle.rows.length; i += 1) {
      const previous = playedAfter(battle.rows, i)
      const row = battle.rows[i]!
      if (!previous?.stats || !row.stats) continue
      const exact = (stats: Record<string, string>, name: string) => {
        const counted = parseCount(stats[name])
        return counted && counted.step === 1 ? counted.value : null
      }
      const totalGain = (exact(row.stats, 'Total Enemies') ?? Number.NaN) - (exact(previous.stats, 'Total Enemies') ?? Number.NaN)
      let ordinaryGain = 0
      for (const type of ordinaryTypes) ordinaryGain += (exact(row.stats, type) ?? Number.NaN) - (exact(previous.stats, type) ?? Number.NaN)
      if (!Number.isFinite(ordinaryGain) || ordinaryGain < 0) continue
      const band = Math.floor(row.panelWave / BAND) * BAND
      const entry = bands.get(band) ?? { ordinary: [], total: [], sdk: [] }
      entry.ordinary.push(ordinaryGain)
      if (Number.isFinite(totalGain) && totalGain >= 0) entry.total.push(totalGain)
      if (copy && !copy.account.unreadable.length) {
        entry.sdk.push(expectedEnemiesPerWaveFromAccount({
          tier: row.tier,
          wave: row.panelWave,
          enemyBalanceMastery: copy.account.enemyBalanceMastery,
          waveAcceleratorMastery: copy.account.waveAcceleratorMastery,
          enemyBalanceMult: copy.account.enemyBalanceMult,
          ...(battle.tournament ? { waveLengthSeconds: waveInfoPanelWaveTimeSeconds({ tournament: true }) } : {}),
        }))
      }
      bands.set(band, entry)
    }
    if (!bands.size) continue
    if (!copy || copy.account.unreadable.length) tally.detail.push(`b${battle.number}: no SDK figure, no export copy to read Enemy Balance and Wave Accelerator from`)
    const parts: string[] = []
    for (const [band, entry] of [...bands].sort((a, b) => a[0] - b[0])) {
      if (entry.ordinary.length < 2) continue
      const measured = meanInterval(entry.ordinary)
      const totals = entry.total.length >= 2 ? meanInterval(entry.total) : null
      if (entry.sdk.length) {
        const sdk = mean(entry.sdk)
        const ok = sdk >= measured.low && sdk <= measured.high
        tally.add({ battle: battle.number, wave: band }, ok, measured.mean / sdk - 1, { band: `${band}-${band + BAND - 1}`, measured, sdk, totalEnemies: totals, errorUnit: 'measured / SDK − 1' })
        parts.push(`W${band}+ ${fmt(measured.mean, 1)} (${fmt(measured.low, 1)}–${fmt(measured.high, 1)}, n=${measured.n}) vs SDK ${fmt(sdk, 1)}`)
      }
      else parts.push(`W${band}+ ${fmt(measured.mean, 1)} (${fmt(measured.low, 1)}–${fmt(measured.high, 1)}, n=${measured.n})`)
    }
    tally.detail.push(`b${battle.number} ordinary enemies a played wave: ${parts.join('; ')}${copy ? ` (Enemy Balance x${fmt(copy.account.enemyBalanceMult)})` : ''}`)
  }
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no two consecutive played waves with STATS read')
  return [tally]
}

// ── Shared by the checks on Phase 2 capture ───────────────────────────────────────────────────

/**
 * The copy to read the account (cards, labs, relics, modules) from: the usable copy nearest in
 * time, else the nearest of any this battle made. The copy taken at the start can be of the
 * battle before, with another card preset.
 */
function nearestAccountCopy(battle: Battle, time: number): ExportCopy | null {
  let best: ExportCopy | null = null
  for (const copy of battle.exports.length ? battle.exports : battle.allExports) if (!best || Math.abs(copy.exportedAt - time) < Math.abs(best.exportedAt - time)) best = copy
  return best
}

/**
 * A number as a card, a pop-up or a STATS row writes it, and what its last digit is worth:
 * "4.03M", "x1.0877 / m", "$163.05k", "31.50%", "346 [24.7%]". The first number in the text is
 * the one read; a lower-case k is the game's own spelling of K on the Cash rows.
 */
function parseShown(text: string | undefined): { value: number, step: number } | null {
  if (text == null) return null
  const match = /(\d[\d,]*)(?:\.(\d+))?([KMBTqQsSOND]|k)?/.exec(text)
  if (!match) return null
  // Anything else straight after the number ("199.98฿") is a misreading, not a unit the game writes.
  const next = text[match.index + match[0].length]
  if (next != null && !/[\s%\])/]/.test(next)) return null
  const unit = match[3] ? SUFFIX[match[3] === 'k' ? 'K' : match[3]] : 1
  if (!unit) return null
  const decimals = match[2]?.length ?? 0
  return { value: Number(`${match[1]!.replace(/,/g, '')}.${match[2] ?? '0'}`) * unit, step: unit / 10 ** decimals }
}

/** "20m 46s", "1h 2m 3s", "0h20m47s" in seconds, to the second. */
function parseDuration(text: string | undefined): number | null {
  if (!text) return null
  const match = /^(?:(\d+)d\s*)?(?:(\d+)h\s*)?(?:(\d+)m\s*)?(?:(\d+)s)?$/.exec(text.trim())
  if (!match || !match.slice(1).some(Boolean)) return null
  return Number(match[1] ?? 0) * 86400 + Number(match[2] ?? 0) * 3600 + Number(match[3] ?? 0) * 60 + Number(match[4] ?? 0)
}

/**
 * Whether a predicted value is what the game wrote, cut or rounded to the digits it showed. The
 * game cuts the Wave Info panel; on cards, pop-ups and STATS it is not settled which, so either is
 * taken and the one that fits is said.
 */
function shownAgrees(predicted: number, shown: { value: number, step: number }): { ok: boolean, how: 'cut' | 'round' | 'both' | null, error: number } {
  const tolerance = shown.step * 1e-6
  const cut = predicted >= shown.value - tolerance && predicted < shown.value + shown.step - tolerance
  const round = Math.abs(predicted - shown.value) <= shown.step / 2 + tolerance
  return { ok: cut || round, how: cut && round ? 'both' : cut ? 'cut' : round ? 'round' : null, error: (predicted - shown.value) / shown.step }
}

/** The STATS sweeps of a run (`stats-sections.jsonl`), with their time and wave. */
interface Sweep { battle: number, time: number, wave: number | null, sections: Record<string, Record<string, string>> }

function loadSweeps(run: Run): Sweep[] {
  return readJsonLines(runFile(run.dir, 'stats-sections.jsonl'))
    .filter(line => line.kind === 'statsSweep' && line.sections)
    .map(line => ({
      battle: Number(line.battle),
      time: localTime(String(line.at), run.offsetMinutes),
      wave: Number(/Wave(\d+)/.exec(String(line.title ?? ''))?.[1] ?? Number.NaN) || null,
      sections: line.sections as Sweep['sections'],
    }))
}

// ── 9. towerStats: the in-run upgrade cards against the Workshop screen's formula ────────────

/** Cards whose name is not the `WORKSHOP_DATA` key. */
const CARD_TO_WORKSHOP: Record<string, string> = {
  'Attack Range': 'Range',
  'Defense %': 'Defense Percent',
  'Thorn Damage': 'Thorns',
}

/**
 * What the account adds to a Workshop row, from one export copy, in the shape
 * `computeWorkshopScreenValue` takes. `null` with the reason when a part cannot be read.
 */
function workshopScreenAccount(copy: ExportCopy, tier: number, tournament: boolean, tally: Tally): Omit<WorkshopScreenInput, 'stat' | 'level'> | string {
  const cards = readCardsFromSaveRoot(copy.root)
  const relics = readRelicsFromSaveRoot(copy.root)
  const modules = readModulesFromSaveRoot(copy.root)
  if (!cards || !relics || !modules) return 'the export has no cards, relics or modules'
  const labLevels = readLabLevelsBySlugFromSaveRoot(copy.root)
  tally.guess('modules: every effect id the save lists for an equipped primary module is passed as in effect; the SDK has no export of the levels that open a slot')
  const boostWaves = readDissonanceBoostWavesByType(copy.root)
  const boost = (type: 'attack' | 'defense') => tournament
    ? 1
    : dissonantBoostOfType(type, readDissonanceBoostWaveForTierType(boostWaves, tier, type), boostWaves[type], labLevels[`dissonant_echo_${type}`] ?? 0)
  if (tournament) tally.guess('a tournament battle is given no dissonant boost')
  return {
    labLevels,
    relicBenefitByStat: totalRelicBenefitByStat(relics.relics.filter(r => r.state === 'unlocked' || (r.state == null && r.unlocked)).map(r => r.index)),
    cards: cards.equippedCards.filter(c => c.slug).map(c => ({ slug: c.slug!, level: c.level, active: c.active })),
    modules: modules.equipped
      .filter(m => m.role === 'primary' && m.rarityLabel && m.level != null)
      .map(m => ({ category: m.category, rarityLabel: m.rarityLabel!, level: m.level!, substatEffectIds: m.effects.filter(id => id >= 0), role: m.role })),
    dissonantBoost: { attack: boost('attack'), defense: boost('defense') },
  }
}

interface CardReading { at?: string, level?: number, number?: number, value?: string, unit?: string, maxed?: boolean, levelBy?: string }

function checkTowerStats(run: Run): Tally[] {
  const tally = new Tally('towerStats')
  tally.guess('an in-run card shows computeWorkshopScreenValue at the card\'s in-run level (the SDK checked the formula on the Workshop screen, at bought levels)')
  const perStat = new Map<string, { compared: number, matched: number, first?: string, how: Set<string> }>()
  const noFormula = new Set<string>()
  const noRow = new Map<string, number[]>()
  for (const battle of run.battles) {
    const seen = new Set<string>()
    const accounts = new Map<ExportCopy, Omit<WorkshopScreenInput, 'stat' | 'level'> | string>()
    for (const event of battle.events) {
      if (event.kind !== 'towerStats') continue
      const copy = nearestAccountCopy(battle, event.time)
      if (!copy) {
        tally.detail.push(`b${battle.number}: no export copy to read the account from`)
        break
      }
      if (!accounts.has(copy)) accounts.set(copy, workshopScreenAccount(copy, battle.tier, battle.tournament, tally))
      const account = accounts.get(copy)!
      if (typeof account === 'string') {
        tally.detail.push(`b${battle.number}: ${account}`)
        break
      }
      for (const [name, card] of Object.entries(event.stats as Record<string, CardReading>)) {
        const stat = CARD_TO_WORKSHOP[name] ?? name
        if (!WORKSHOP_SCREEN_FORMULA_BY_STAT[stat]) { noFormula.add(name); continue }
        if (typeof card.level !== 'number' || !card.value) continue
        // Each card at each level and value once a battle: a visit shows the same card many times.
        const key = `${name}|${card.level}|${card.value}`
        if (seen.has(key)) continue
        seen.add(key)
        // The card's own unit ("98.38m", "14.00s") is not a suffix; only a unitless card is compact ("4.03M").
        const digits = /(\d[\d,]*)(?:\.(\d+))?/.exec(card.value)
        const shown = card.unit && typeof card.number === 'number' && digits
          ? { value: card.number, step: 10 ** -(digits[2]?.length ?? 0) }
          : parseShown(card.value)
        if (!shown) continue
        const result = computeWorkshopScreenValue({ ...account, stat, level: card.level })
        if (!result) { noRow.set(name, [...noRow.get(name) ?? [], card.level]); continue }
        const agree = shownAgrees(result.value, shown)
        const wave = Number(/Wave(\d+)/.exec(String(event.title ?? ''))?.[1] ?? Number.NaN)
        tally.add({ battle: battle.number, wave: Number.isFinite(wave) ? wave : null }, agree.ok, agree.error, {
          card: name, stat, level: card.level, levelBy: card.levelBy, observed: card.value, predicted: result.value, unit: result.unit,
          formula: result.formula, unread: result.unread, file: copy.file, errorUnit: 'last digit shown',
        })
        const entry = perStat.get(name) ?? { compared: 0, matched: 0, how: new Set<string>() }
        entry.compared += 1
        if (agree.ok) { entry.matched += 1; if (agree.how) entry.how.add(agree.how) }
        else entry.first ??= `L${card.level} card ${card.value}, SDK ${fmt(result.value, 4)}${result.unread.length ? `, SDK leaves out ${result.unread.join(' and ')}` : ''}`
        perStat.set(name, entry)
      }
    }
  }
  const parts = [...perStat].sort((a, b) => a[0].localeCompare(b[0])).map(([name, e]) =>
    `${name} ${e.matched}/${e.compared}${e.first ? ` (first off: ${e.first})` : ''}${e.how.size && !e.how.has('both') ? ` [${[...e.how].join('/')}]` : ''}`)
  if (parts.length) tally.detail.push(parts.join(', '))
  if (noFormula.size) tally.detail.push(`no SDK formula for: ${[...noFormula].sort().join(', ')}`)
  if (noRow.size) tally.detail.push(`level past the SDK's table: ${[...noRow].map(([k, v]) => `${k} L${Math.min(...v)}+`).join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no towerStats event')
  return [tally]
}

// ── 10. coinBonuses: All Coins Bonuses, row by row ──────────────────────────────────────────

/** The pop-up's rows and the key `readTotalCoinBonusFromSaveRoot` gives each. */
const COIN_BONUS_ROWS: Record<string, keyof TotalCoinBonusBreakdown> = {
  'Disable ads': 'disableAds',
  'Starter pack': 'starterPack',
  'Epic pack': 'epicPack',
  'Active cards': 'activeCards',
  'Modules': 'modules',
  'Difficulty Tier': 'difficultyTier',
  'Themes Bonus': 'themes',
  'Relics Bonus': 'relics',
  'Enhancement Bonus': 'enhancement',
  'Dissonant Coin Bonus': 'dissonance',
}

function checkCoinBonuses(run: Run): Tally[] {
  const tally = new Tally('coinBonuses')
  const offRows = new Map<string, string>()
  for (const battle of run.battles) {
    for (const event of battle.events) {
      if (event.kind !== 'coinBonuses' || !Array.isArray(event.rows)) continue
      const tier = Number(/Tier(\d+)/.exec(String(event.title ?? ''))?.[1] ?? battle.tier)
      const copy = nearestAccountCopy(battle, event.time)
      if (!copy) { tally.detail.push(`b${battle.number}: no export copy`); continue }
      let sdk: ReturnType<typeof readTotalCoinBonusFromSaveRoot>
      try { sdk = readTotalCoinBonusFromSaveRoot(copy.root, tier) }
      catch (error) { tally.detail.push(`b${battle.number}: ${error instanceof Error ? error.message : String(error)}`); continue }
      if (!sdk) { tally.detail.push(`b${battle.number}: the SDK reads no coin bonus from ${copy.file}`); continue }
      if (sdk.warnings.length) tally.detail.push(`b${battle.number} SDK warnings: ${sdk.warnings.join('; ')}`)
      const where = { battle: battle.number, wave: Number(/Wave(\d+)/.exec(String(event.title ?? ''))?.[1] ?? Number.NaN) || null }
      const rows = [...(event.rows as { label: string, value: string }[]), { label: 'Total', value: String(event.total ?? event.multiplier ?? '') }]
      for (const row of rows) {
        const key = row.label === 'Total' ? 'total' : COIN_BONUS_ROWS[row.label]
        if (!key) { tally.detail.push(`row "${row.label}" has no SDK field`); continue }
        const predicted = sdk.bonus[key]
        const shown = /inactive/i.test(row.value) ? { value: 1, step: 1e-9 } : parseShown(row.value)
        if (!shown) continue
        const agree = shownAgrees(predicted, shown)
        tally.add(where, agree.ok, agree.error, { row: row.label, observed: row.value, predicted, tier, file: copy.file, errorUnit: 'last digit shown' })
        if (!agree.ok) offRows.set(row.label, `${row.value} vs SDK ${fmt(predicted, 4)}`)
      }
    }
  }
  if (offRows.size) tally.detail.push(`off: ${[...offRows].map(([k, v]) => `${k} ${v}`).join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no coinBonuses event')
  return [tally]
}

// ── 11. deathWaveHealth: the Health pop-up's "Bonus from Death Wave" ─────────────────────────

/** The Death Wave tagged-kill count in a sweep: Killed With Effect Active, else Enemies Hit By. */
function taggedKills(sweep: Sweep): number | null {
  const text = sweep.sections['Killed With Effect Active']?.['Death Wave'] ?? sweep.sections['Enemies Hit By']?.['Death Wave']
  const shown = parseShown(text)
  return shown && shown.step === 1 ? shown.value : null
}

function checkDeathWaveHealth(run: Run, sweeps: Sweep[]): Tally[] {
  const model = new Tally('deathWaveHealth/model')
  const standing = new Tally('deathWaveHealth/eHPStanding')
  standing.detail.push('the eHP model\'s standing multiplier, deathWaveHealthCap(lab), from the first wave')
  model.guess('tagged kills at the pop-up are taken between the Death Wave count of the sweep before it and the sweep after it')
  const implied = new Map<string, number[]>()
  for (const battle of run.battles) {
    const battleSweeps = sweeps.filter(s => s.battle === battle.number).sort((a, b) => a.time - b.time)
    for (const event of battle.events) {
      if (event.kind !== 'upgradeInfo' || !Array.isArray(event.details)) continue
      const detail = (event.details as { label: string, value: string }[]).find(d => d.label.startsWith('Bonus from Death Wave'))
      const shown = detail ? parseShown(detail.value) : null
      if (!detail || !shown) continue
      const maxed = /Maxed/.test(detail.label)
      const copy = nearestAccountCopy(battle, event.time)
      const labLevel = copy?.account.labs.get('death_wave_health')
      const wave = typeof event.wave === 'number' ? event.wave : Number(/Wave(\d+)/.exec(String(event.title ?? ''))?.[1] ?? Number.NaN)
      const where = { battle: battle.number, wave: Number.isFinite(wave) ? wave : null }
      if (labLevel == null) { model.detail.push(`b${battle.number}: no export with the Death Wave Health lab`); continue }
      const cap = deathWaveHealthCap(labLevel)
      const capAgree = shownAgrees(cap, shown)
      standing.add(where, capAgree.ok, shown.value / cap - 1, { observed: detail.value, maxed, predicted: cap, labLevel, errorUnit: 'observed / SDK − 1' })
      const key = battle.tournament ? (copy!.account.league ?? 'tournament') : battle.tier
      const before = [...battleSweeps].reverse().find(s => s.time <= event.time && taggedKills(s) != null)
      const after = battleSweeps.find(s => s.time > event.time && taggedKills(s) != null)
      if (maxed) {
        // At the cap the reading tests the cap itself, whatever the rate.
        model.add(where, capAgree.ok, capAgree.error, { observed: detail.value, maxed, predicted: cap, labLevel, field: 'cap', errorUnit: 'last digit shown' })
        continue
      }
      const low = before ? taggedKills(before)! : null
      const high = after ? taggedKills(after)! : null
      if (low != null && high != null && low > 0) {
        implied.set(String(key), [...implied.get(String(key)) ?? [], (shown.value - 1) / ((low + high) / 2)])
      }
      const rate = deathWaveHealthBonusPerTaggedKill(battle.tournament ? (copy!.account.league ?? 'Gold') as never : battle.tier)
      if (rate == null) continue
      if (low == null || high == null) continue
      const lo = deathWaveHealthMultiplier({ labLevel, taggedKills: low, bonusPerTaggedKill: rate }).multiplier
      const hi = deathWaveHealthMultiplier({ labLevel, taggedKills: high, bonusPerTaggedKill: rate }).multiplier
      const ok = shown.value + shown.step >= lo - 1e-9 && shown.value - shown.step <= hi + 1e-9
      model.add(where, ok, ok ? 0 : (shown.value < lo ? shown.value - lo : shown.value - hi) / shown.step, {
        observed: detail.value, predictedLow: lo, predictedHigh: hi, taggedLow: low, taggedHigh: high, rate, labLevel, errorUnit: 'last digit shown',
      })
    }
  }
  for (const [key, rates] of implied) {
    const m = medianInterval(rates)
    const sdk = deathWaveHealthBonusPerTaggedKill(Number.isFinite(Number(key)) ? Number(key) : key as never)
    model.detail.push(`${Number.isFinite(Number(key)) ? `T${key}` : key}: measured bonus per tagged kill ${(m.median * 100).toFixed(4)}% (95% ${(m.low * 100).toFixed(4)}–${(m.high * 100).toFixed(4)}%, n=${m.n}); SDK ${sdk == null ? 'has none' : `${(sdk * 100).toFixed(4)}%`}`)
  }
  if (!model.compared) model.skip(model.detail.join('; ') || 'no "Bonus from Death Wave" reading')
  if (!standing.compared) standing.skip('no "Bonus from Death Wave" reading with the lab in an export')
  return [model, standing]
}

// ── 12. survival: the damage and healing rows against the survival simulation ────────────────

/** A wave's survival rows (README "The survival rows, every wave") and the simulation row each is compared with. */
const SURVIVAL_ROWS: { name: string, rows: string[], sim: 'damageTaken' | 'damageMitigated' | 'packageHeal' | 'lifestealHeal' | 'regenHeal' | 'deathWaveHeal' }[] = [
  { name: 'damageTaken', rows: ['Damage Taken/Tower'], sim: 'damageTaken' },
  { name: 'damageBlocked', rows: ['Damage Blocked/Defense %', 'Damage Blocked/Defense Absolute', 'Damage Blocked/Chrono Field', 'Damage Blocked/Chain Thunder', 'Damage Blocked/Flame Bot', 'Damage Blocked/Primordial Collapse', 'Damage Blocked/Negative Mass Projector'], sim: 'damageMitigated' },
  { name: 'recoveryPackages', rows: ['Health Regenerated/Recovery Packages'], sim: 'packageHeal' },
  { name: 'lifesteal', rows: ['Health Regenerated/Lifesteal'], sim: 'lifestealHeal' },
  { name: 'towerRegen', rows: ['Health Regenerated/Tower Health Regen'], sim: 'regenHeal' },
  { name: 'deathWaveHealth', rows: ['Bonus Health Gained/From Death Wave'], sim: 'deathWaveHeal' },
]
const SURVIVAL_BAND = 10
const SURVIVAL_SEEDS = 20

function checkSurvival(run: Run): Tally[] {
  const tally = new Tally('survival')
  tally.guess(`a band passes when the run's total lies within the lowest and highest of ${SURVIVAL_SEEDS} seeded simulations (seeds 1–${SURVIVAL_SEEDS}, one run each)`)
  tally.guess('the simulation starts from the battle\'s first export copy, with no calibration, as simulateSurvivalRunFromSave does for a save')
  const byRow = new Map<string, { n: number, ok: number, ratios: number[] }>()
  for (const battle of run.battles) {
    const rows = battle.rows.filter(r => (r as Reading & { survival?: Record<string, string> }).survival)
    if (!rows.length) continue
    if (battle.tournament) { tally.detail.push(`b${battle.number}: not simulated, simulateSurvivalRunFromSave models a farming tier, not a tournament`); continue }
    const copy = battle.allExports[0]
    if (!copy) { tally.detail.push(`b${battle.number}: no export copy`); continue }
    const sims = []
    for (let seed = 1; seed <= SURVIVAL_SEEDS; seed += 1) {
      const sim = simulateSurvivalRunFromSave({ save: copy.root, tier: battle.tier, seeds: 1, baseSeed: seed, rows: true })
      if (sim?.rows) sims.push(sim)
    }
    if (!sims.length) { tally.detail.push(`b${battle.number}: the SDK gives no simulation for ${copy.file}`); continue }
    if (battle === run.battles.find(b => b.allExports.length)) tally.detail.push(`SDK warnings: ${sims[0]!.warnings.join('; ')}`)
    // Cumulative totals by wave in each simulation.
    const cumulative = sims.map(sim => {
      const totals = new Map<number, Record<string, number>>()
      const sum: Record<string, number> = {}
      for (const row of sim.rows!) {
        for (const r of SURVIVAL_ROWS) sum[r.name] = (sum[r.name] ?? 0) + row[r.sim]
        totals.set(row.wave, { ...sum })
      }
      return { totals, deathWave: sim.rows!.at(-1)!.wave }
    })
    const lastByBand = new Map<number, Reading & { survival: Record<string, string> }>()
    for (const row of rows) {
      const band = Math.ceil(row.panelWave / SURVIVAL_BAND) * SURVIVAL_BAND
      lastByBand.set(band, row as Reading & { survival: Record<string, string> })
    }
    let beyondAll = 0
    for (const [band, row] of [...lastByBand].sort((a, b) => a[0] - b[0])) {
      const alive = cumulative.filter(c => c.deathWave >= row.panelWave)
      if (!alive.length) { beyondAll += 1; continue }
      for (const r of SURVIVAL_ROWS) {
        let measured = 0
        let readable = true
        for (const name of r.rows) {
          const shown = parseShown(row.survival[name])
          if (!shown) { readable = false; break }
          measured += shown.value
        }
        if (!readable) continue
        const predicted = alive.map(c => c.totals.get(row.panelWave)?.[r.name] ?? 0).sort((a, b) => a - b)
        const low = predicted[0]!
        const high = predicted.at(-1)!
        const mid = median(predicted)
        const ok = measured >= low * 0.995 && measured <= high * 1.005 + 1
        const entry = byRow.get(r.name) ?? { n: 0, ok: 0, ratios: [] }
        entry.n += 1
        if (ok) entry.ok += 1
        if (mid > 0) entry.ratios.push(measured / mid)
        byRow.set(r.name, entry)
        tally.add({ battle: battle.number, wave: row.panelWave }, ok, mid > 0 ? measured / mid - 1 : measured > 0 ? Number.POSITIVE_INFINITY : 0, {
          row: r.name, band, observed: measured, predictedMedian: mid, predictedLow: low, predictedHigh: high, seedsAlive: alive.length, errorUnit: 'observed / SDK median − 1',
        })
      }
    }
    const deaths = cumulative.map(c => c.deathWave).sort((a, b) => a - b)
    const lastWave = Math.max(...battle.rows.map(r => r.panelWave))
    tally.detail.push(`b${battle.number} T${battle.tier}: reached W${lastWave}; the simulation dies at W${median(deaths)} (W${deaths[0]}–W${deaths.at(-1)} over ${deaths.length} seeds)${beyondAll ? `; ${beyondAll} bands past every simulated death not compared` : ''}`)
  }
  if (byRow.size) tally.detail.push(`by row, bands within the seeds' spread, and observed / SDK median: ${[...byRow].map(([k, e]) => `${k} ${e.ok}/${e.n} (${e.ratios.length ? `median ×${fmt(median(e.ratios), 2)}` : 'SDK median 0'})`).join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no wave row with the survival rows read')
  return [tally]
}

// ── 13. roundStats: ROUND STATS against the export's battle record ───────────────────────────

/**
 * ROUND STATS rows (section/row) and the field `buildRunData` gives for the same thing. A row
 * missing here has no field the SDK reads; a field the SDK gives no value for is said.
 */
const ROUND_STATS_FIELDS: Record<string, string> = {
  'Battle Report/Coins Earned': 'coins', 'Battle Report/Cells Earned': 'cells', 'Battle Report/Game Time': 'gameTime',
  'Battle Report/Real Time': 'duration', 'Battle Report/Killed By': 'killedBy', 'Battle Report/Tier': 'tier', 'Battle Report/Wave': 'wave',
  'Battle Report/Coins Per Hour': 'coinsPerHour',
  'Bonus Health Gained/From Death Wave': 'hpFromDeathWave',
  'Cash/Cash Earned': 'cashEarned', 'Cash/Golden Tower': 'cashFromGoldenTower', 'Cash/Interest earned': 'interestEarned',
  'Coins/Black Hole': 'coinsFromBlackhole', 'Coins/Bounty Coins': 'guardianCoinsStolen', 'Coins/Coins / Kill': 'coinsFromCoinUpgrade',
  'Coins/Coins / Wave': 'coinsPerWave', 'Coins/Coins Earned': 'coins', 'Coins/Coins Fetched': 'coinsFetched', 'Coins/Critical Coin': 'criticalCoinCoins',
  'Coins/Death Wave': 'coinsFromDeathWave', 'Coins/Golden Bot': 'goldenBotCoinsEarned', 'Coins/Golden Combo': 'coinsFromGoldenCombo',
  'Coins/Golden Tower': 'coinsFromGoldenTower', 'Coins/Orbs': 'coinsFromOrbs', 'Coins/Other Coin Bonuses': 'coinsFromCoinBonuses',
  'Coins/Spotlight': 'coinsFromSpotlight', 'Coins/Wave Skip': 'coinsFromWaveSkip',
  'Counts/Death Defy': 'deathDefy', 'Counts/Demon Mode': 'demonModeCount', 'Counts/Hits Absorbed By Energy Shield': 'hitsAbsorbedByEnergyShield',
  'Counts/Land Mines Spawned': 'landMinesSpawned', 'Counts/Nuke': 'nukeCount', 'Counts/Projectiles Count': 'projectilesCount',
  'Counts/Second Wind': 'secondWindCount', 'Counts/Thunder Bot Stuns': 'thunderBotStuns', 'Counts/Waves Skipped': 'wavesSkipped',
  'Currencies/Ad Gems': 'adGemsEarned', 'Currencies/Armor Shards': 'armorShardsFetched', 'Currencies/Cannon Shards': 'cannonShardsFetched',
  'Currencies/Cells Earned': 'cells', 'Currencies/Common Modules': 'commonModulesFetched', 'Currencies/Core Shards': 'coreShardsFetched',
  'Currencies/Fetch Gems': 'fetchGems', 'Currencies/Gem Blocks Tapped': 'gemBlocksTapped', 'Currencies/Gems': 'gemsEarned',
  'Currencies/Generator Shards': 'generatorShardsFetched', 'Currencies/Medals': 'medalsEarned', 'Currencies/Rare Modules': 'rareModulesFetched',
  'Currencies/Reroll Shards Earned': 'rerollShards', 'Currencies/Reroll Shards Fetched': 'rerollShardsFetched',
  'Damage/Attack Chip': 'attackChipDamage', 'Damage/Black Hole': 'blackHoleDamage', 'Damage/Chain Lightning': 'chainLightningDamage',
  'Damage/Damage Dealt': 'damageDealt', 'Damage/Death Ray': 'deathRayDamage', 'Damage/Death Wave': 'deathWaveDamage',
  'Damage/Electrons': 'electronsDamage', 'Damage/Flame Bot': 'flameBotDamage', 'Damage/Inner Land Mines': 'innerLandMineDamage',
  'Damage/Land Mines': 'landMineDamage', 'Damage/Orbs': 'orbDamage', 'Damage/Poison Swamp': 'swampDamage', 'Damage/Projectiles': 'projectilesDamage',
  'Damage/Rend Armor': 'rendArmorDamage', 'Damage/Smart Missiles': 'smartMissileDamage', 'Damage/Thorns': 'thornDamage',
  'Damage Blocked/Chain Thunder': 'chainThunderBlocked', 'Damage Blocked/Chrono Field': 'chronoFieldBlocked', 'Damage Blocked/Defense %': 'defensePercentBlocked',
  'Damage Blocked/Defense Absolute': 'defenseAbsoluteBlocked', 'Damage Blocked/Flame Bot': 'flameBotBlocked',
  'Damage Blocked/Negative Mass Projector': 'negativeMassProjectorBlocked', 'Damage Blocked/Primordial Collapse': 'primordialCollapseBlocked',
  'Damage Taken/Tower': 'damageTaken', 'Damage Taken/Wall': 'damageTakenWall',
  'Enemies Destroyed By/Black Hole': 'destroyedByBlackHole', 'Enemies Destroyed By/Chain Lightning': 'destroyedByChainLightning',
  'Enemies Destroyed By/Death Ray': 'destroyedByDeathRay', 'Enemies Destroyed By/Death Wave': 'killsWithDeathWave',
  'Enemies Destroyed By/Flame Bot': 'destroyedByFlameBot', 'Enemies Destroyed By/Inner Land Mines': 'destroyedByInnerLandMines',
  'Enemies Destroyed By/Land Mines': 'destroyedByLandMine', 'Enemies Destroyed By/Orbs': 'destroyedByOrbs', 'Enemies Destroyed By/Other': 'destroyedByOther',
  'Enemies Destroyed By/Poison Swamp': 'destroyedByPoisonSwamp', 'Enemies Destroyed By/Projectiles': 'destroyedByProjectiles',
  'Enemies Destroyed By/Smart Missiles': 'destroyedBySmartMissiles', 'Enemies Destroyed By/Thorns': 'destroyedByThorns',
  'Enemies Hit By/Attack Chip': 'enemiesHitByAttackChip', 'Enemies Hit By/Black Hole': 'enemiesHitByBlackHole',
  'Enemies Hit By/Chain Lightning': 'enemiesHitByChainLightning', 'Enemies Hit By/Chrono Field': 'enemiesHitByChronoField',
  'Enemies Hit By/Death Ray': 'enemiesHitByDeathRay', 'Enemies Hit By/Death Wave': 'taggedByDeathWave', 'Enemies Hit By/Flame Bot': 'enemiesHitByFlameBot',
  'Enemies Hit By/Inner Land Mines': 'enemiesHitByInnerLandMines', 'Enemies Hit By/Land Mines': 'enemiesHitByLandMines',
  'Enemies Hit By/Orbital Augment': 'enemiesHitByOrbitalAugment', 'Enemies Hit By/Orbs': 'enemiesHitByOrbs',
  'Enemies Hit By/Poison Swamp': 'enemiesHitByPoisonSwamp', 'Enemies Hit By/Projectiles': 'enemiesHitByProjectiles',
  'Enemies Hit By/Smart Missiles': 'enemiesHitBySmartMissiles', 'Enemies Hit By/Thorns': 'enemiesHitByThorns', 'Enemies Hit By/Thunder Bot': 'enemiesHitByThunderBot',
  'Health Regenerated/Lifesteal': 'lifesteal', 'Health Regenerated/Recovery Packages': 'healthFromRecoveryPackages',
  'Health Regenerated/Tower Health Regen': 'towerHealthRegen', 'Health Regenerated/Wall Health Regen': 'wallHealthRegen',
  'Killed With Effect Active/Amplify Bot': 'killsWithAmplifyBot', 'Killed With Effect Active/Black Hole': 'killsWithBlackHole',
  'Killed With Effect Active/Death Penalty': 'killsWithDeathPenalty', 'Killed With Effect Active/Death Wave': 'taggedByDeathWave',
  'Killed With Effect Active/Golden Bot': 'destroyedInGoldenBot', 'Killed With Effect Active/Golden Tower': 'killsWithGoldenTower',
  'Killed With Effect Active/Orbs': 'killsWithOrbs', 'Killed With Effect Active/Spotlight': 'destroyedInSpotlight',
  'Records/Highest Coins / Minute': 'highestCoinsPerMinute', 'Records/Largest Golden Combo': 'largestGoldenCombo',
  'Records/Largest Inner Landmine Charge': 'largestInnerLandmineCharge', 'Records/Largest Smart Missile Stack': 'largestSmartMissileStack',
  'Records/Largest Wave Skip': 'largestWaveSkip', 'Records/Most Cells From Wave Skip': 'mostCellsFromWaveSkip',
  'Records/Most Coins From Golden Combo': 'mostCoinsFromGoldenCombo', 'Records/Most Coins From Wave Skip': 'mostCoinsFromWaveSkip',
  'Total Enemies/Basic': 'basic', 'Total Enemies/Boss': 'boss', 'Total Enemies/Commander': 'commanders', 'Total Enemies/Fast': 'fast',
  'Total Enemies/Overcharge': 'overcharges', 'Total Enemies/Protector': 'protector', 'Total Enemies/Ranged': 'ranged', 'Total Enemies/Rays': 'rays',
  'Total Enemies/Saboteur': 'saboteurs', 'Total Enemies/Scatters': 'scatters', 'Total Enemies/Summoned Enemies': 'guardianSummonedEnemies',
  'Total Enemies/Tank': 'tank', 'Total Enemies/Total Enemies': 'totalEnemies', 'Total Enemies/Vampires': 'vampires',
  'Utility/Enemy Attack Levels Skipped': 'enemyAttackLevelsSkipped', 'Utility/Enemy Health Levels Skipped': 'enemyHealthLevelsSkipped',
  'Utility/Free Attack Upgrade': 'freeAttackUpgrade', 'Utility/Free Defense Upgrade': 'freeDefenseUpgrade',
  'Utility/Free Utility Upgrade': 'freeUtilityUpgrade', 'Utility/Recovery Packages': 'recoveryPackages',
}

/** A field of `buildRunData` as a number with its own rounding: it writes compact numbers rounded to two decimals, durations to the second. */
function parseSdkField(field: string, text: unknown): { value: number, step: number, rounded: boolean } | null {
  if (typeof text === 'number') return { value: text, step: 1, rounded: true }
  if (typeof text !== 'string') return null
  if (field === 'gameTime' || field === 'duration') {
    const seconds = parseDuration(text)
    return seconds == null ? null : { value: seconds, step: 1, rounded: true }
  }
  const shown = parseShown(text)
  return shown ? { ...shown, rounded: true } : null
}

function checkRoundStats(run: Run): Tally[] {
  const tally = new Tally('roundStats')
  const attribution = new Tally('damageAttribution')
  tally.guess('a ROUND STATS row and an SDK field agree when the ranges their shown digits allow overlap (the game\'s cut or rounded, the SDK\'s rounded)')
  tally.guess('the ROUND STATS row → buildRunData field table in sdk-check.ts is TowerCollect\'s own, from the names on both sides')
  const allCopies = run.battles.flatMap(b => b.allExports).sort((a, b) => a.exportedAt - b.exportedAt)
  const unmapped = new Set<string>()
  const noValue = new Set<string>()
  const off = new Map<string, string>()
  const textDiffers = { n: 0, of: 0 }
  for (const battle of run.battles) {
    for (const event of battle.events) {
      if (event.kind !== 'roundStats' || !event.sections) continue
      const sections = event.sections as Record<string, Record<string, string>>
      const report = sections['Battle Report'] ?? {}
      const tier = Number(report.Tier)
      const wave = Number(report.Wave)
      const where = { battle: battle.number, wave: Number.isFinite(wave) ? wave : null }

      // The game's own sum: Damage Dealt against its sources.
      const damage = sections.Damage ?? {}
      const dealt = parseShown(damage['Damage Dealt'])
      if (dealt) {
        let sum = 0
        let slack = 0
        const unread: string[] = []
        for (const [name, text] of Object.entries(damage)) {
          if (name === 'Damage Dealt') continue
          const shown = parseShown(text)
          if (!shown) { unread.push(name); continue }
          sum += shown.value
          slack += shown.step
        }
        if (unread.length) attribution.detail.push(`b${battle.number} W${wave}: not summed, ${unread.join(', ')} not read`)
        else {
        const ok = dealt.value + dealt.step >= sum - slack / 2 && dealt.value - dealt.step / 2 <= sum + slack
        attribution.add(where, ok, (sum - dealt.value) / dealt.value, { observed: damage['Damage Dealt'], sumOfSources: sum, slack, errorUnit: 'sum / Damage Dealt − 1' })
        }
      }

      // The battle record: the first export copy after ROUND STATS that holds this battle.
      let entry: Record<string, unknown> | null = null
      let source: ExportCopy | null = null
      for (const copy of allCopies) {
        if (copy.exportedAt < event.time - 60_000) continue
        const found = listImportableBattleRuns(copy.root).find(r => Number(r.tier) === tier && Number(r.wave) === wave
          && Math.abs(Date.parse(String(r.battleDate)) - event.time) < 15 * 60_000)
        if (found) { entry = found; source = copy; break }
      }
      if (!entry || !source) { tally.detail.push(`b${battle.number} T${tier} W${wave}: no export copy after it holds the battle`); continue }
      const sdk = buildRunData(entry) as Record<string, unknown>
      for (const [section, rows] of Object.entries(sections)) {
        for (const [name, text] of Object.entries(rows)) {
          const key = `${section}/${name}`
          const field = ROUND_STATS_FIELDS[key]
          if (!field) { unmapped.add(key); continue }
          if (sdk[field] == null) { noValue.add(`${key} (${field})`); continue }
          if (field === 'killedBy') {
            tally.add(where, String(sdk[field]) === text, String(sdk[field]) === text ? 0 : 1, { row: key, field, observed: text, predicted: sdk[field] })
            continue
          }
          const game = field === 'gameTime' || field === 'duration'
            ? (() => { const s = parseDuration(text); return s == null ? null : { value: s, step: 1 } })()
            : parseShown(text)
          const theirs = parseSdkField(field, sdk[field])
          if (!game || !theirs) continue
          // The game's figure lies in [shown − step/2, shown + step); the SDK's in [its − step/2, its + step/2].
          const gameLow = game.value - game.step / 2
          const gameHigh = game.value + game.step
          const sdkLow = theirs.value - theirs.step / 2
          const sdkHigh = theirs.value + theirs.step / 2
          const ok = gameLow <= sdkHigh + 1e-9 && sdkLow <= gameHigh + 1e-9
          textDiffers.of += 1
          if (String(sdk[field]) !== text) textDiffers.n += 1
          const error = ok ? 0 : (theirs.value - game.value) / Math.max(game.step, theirs.step)
          tally.add(where, ok, error, { row: key, field, observed: text, predicted: sdk[field], file: source.file, errorUnit: 'larger last digit of the two' })
          if (!ok) off.set(key, `${text} vs SDK ${String(sdk[field])}`)
        }
      }
    }
  }
  if (off.size) tally.detail.push(`off: ${[...off].map(([k, v]) => `${k} ${v}`).join(', ')}`)
  if (textDiffers.of) tally.detail.push(`${textDiffers.n} of ${textDiffers.of} SDK fields are written differently from the screen (the SDK rounds compact numbers; the game mostly cuts)`)
  if (unmapped.size) tally.detail.push(`rows with no SDK field (or misread): ${[...unmapped].join(', ')}`)
  if (noValue.size) tally.detail.push(`SDK field with no value: ${[...noValue].join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no roundStats event')
  if (!attribution.compared) attribution.skip(attribution.detail.join('; ') || 'no roundStats event with Damage Dealt')
  return [tally, attribution]
}

// ── Running it ───────────────────────────────────────────────────────────────────────────────

/** A run whose log has no closing lines and was written to in the last ten minutes may be live. */
function mayBeLive(dir: string): boolean {
  const log = path.join(dir, 'capture.log')
  if (!existsSync(log)) return false
  if (/^Stopped\./m.test(readFileSync(log, 'utf8'))) return false
  return Date.now() - statSync(log).mtimeMs < 10 * 60_000
}

function printTable(run: Run, tallies: Tally[]): void {
  const head = ['check', 'compared', 'matched', 'largest error', 'first off', 'detail']
  const body = tallies.map(t => t.skipped
    ? [t.check, '', '', '', '', `skipped: ${t.skipped}`]
    : [
        t.check,
        String(t.compared),
        String(t.matched),
        t.compared ? `${fmt(t.largest, 3)}${t.largestAt && t.largestAt.wave != null ? ` @W${t.largestAt.wave}` : ''}` : '',
        t.first ? (t.first.wave != null ? `b${t.first.battle} W${t.first.wave}` : `b${t.first.battle}`) : '—',
        [...t.detail, ...t.guesses.map(g => `GUESS: ${g}`)].join(' | '),
      ])
  const widths = head.slice(0, 5).map((h, i) => Math.max(h.length, ...body.map(r => r[i]!.length)))
  const line = (cells: string[]) => cells.map((c, i) => i < 5 ? c.padEnd(widths[i]!) : c).join('  ')
  process.stdout.write(`\n${run.name}  (${run.battles.length} battle${run.battles.length === 1 ? '' : 's'}, ${run.battles.reduce((a, b) => a + b.rows.length, 0)} rows, ${run.battles.reduce((a, b) => a + b.exports.length, 0)} usable export copies)\n`)
  if (run.battlesNote) process.stdout.write(`${run.battlesNote}\n`)
  process.stdout.write(`${line(head)}\n`)
  for (const row of body) process.stdout.write(`${line(row)}\n`)
}

const runDirs: string[] = []
/** Where the files go: beside each run unless `--out` names a folder. */
let outDir: string | undefined
for (let i = 2; i < process.argv.length; i++) {
  if (process.argv[i] === '--out') outDir = process.argv[++i]
  else runDirs.push(process.argv[i]!)
}
if (!runDirs.length || (process.argv.includes('--out') && !outDir)) {
  process.stderr.write('usage: node node_modules/tsx/dist/cli.mjs sdk-check.ts <runDir> [<runDir>…] [--out <folder>]\n')
  process.exit(2)
}
if (outDir) mkdirSync(outDir, { recursive: true })

let table: UpgradeTable | null = null
for (const dir of runDirs) {
  if (!existsSync(path.join(dir, 'readings.jsonl'))) {
    process.stderr.write(`${dir}: no readings.jsonl, not a run folder\n`)
    continue
  }
  if (mayBeLive(dir)) {
    process.stderr.write(`${dir}: its log has no closing lines and was written to in the last ten minutes; it may still be running, so it is left alone\n`)
    continue
  }
  const run = loadRun(dir)
  let sweeps: Sweep[] | undefined

  // Each check stands alone: one that fails says why and the others still run.
  const checks: [string, () => Tally[]][] = [
    ['waveInfo', () => checkWaveInfo(run)],
    ['perkWaves', () => checkPerkWaves(run)],
    ['prices', () => checkPrices(run, table ??= loadUpgradeTable())],
    ['levelSkips', () => checkLevelSkips(run)],
    ['gameCounters', () => checkGameCounters(run)],
    ['rates', () => checkRates(run)],
    ['gameSpeed', () => checkGameSpeed(run)],
    ['enemiesPerWave', () => checkEnemiesPerWave(run)],
    ['towerStats', () => checkTowerStats(run)],
    ['coinBonuses', () => checkCoinBonuses(run)],
    ['deathWaveHealth', () => checkDeathWaveHealth(run, sweeps ??= loadSweeps(run))],
    ['survival', () => checkSurvival(run)],
    ['roundStats', () => checkRoundStats(run)],
  ]
  const tallies: Tally[] = []
  for (const [name, check] of checks) {
    try {
      tallies.push(...check())
    }
    catch (error) {
      tallies.push(new Tally(name).skip(`failed: ${error instanceof Error ? error.message : String(error)}`))
    }
  }

  const lines: string[] = []
  if (run.battlesNote) lines.push(JSON.stringify({ kind: 'battles', note: run.battlesNote }))
  for (const tally of tallies) for (const line of tally.lines) lines.push(JSON.stringify(line))
  for (const tally of tallies) {
    lines.push(JSON.stringify(tally.skipped
      ? { kind: 'summary', check: tally.check, skipped: tally.skipped, ...(tally.guesses.length ? { guesses: tally.guesses } : {}) }
      : {
          kind: 'summary',
          check: tally.check,
          compared: tally.compared,
          matched: tally.matched,
          largestError: tally.largest,
          largestErrorAt: tally.largestAt,
          firstDisagreed: tally.first,
          detail: tally.detail,
          ...(tally.guesses.length ? { guesses: tally.guesses } : {}),
        }))
  }
  writeFileSync(outDir ? path.join(outDir, `${path.basename(path.resolve(dir))}.sdk-check.jsonl`) : path.join(dir, 'sdk-check.jsonl'), `${lines.join('\n')}\n`)
  printTable(run, tallies)
}
