/**
 * Writes TheTowerSDK's Wave Info panel fixtures from TowerCollect runs, two files per battle, in
 * the shape of the SDK's own `fixtures/mechanics/wave-info-panel-t8-readings.fixtures.json`:
 *
 * - `wave-info-panel-[tournament-]t<tier>-readings[-<time>].fixtures.json`: the panel as read at
 *   each wave (`readings`), the waves of the battle's range that have no reading and were not
 *   skipped by the game (`missingWaves`), the Mass column, the account the battle was played with
 *   (from the export copies, read with the SDK), its perks, and notes. A tournament also has `heat`.
 * - `enemy-counts-t<tier>[-tournament][-<time>].fixtures.json`: the STATS tab's running count of
 *   each enemy type as each wave ended, and what the wave added.
 *
 * - one file of each kind in sdk-fixture-kinds.ts the battle has rows of (tower stats, coin
 *   bonuses, upgrade info, STATS sweeps, survival rows, round stats, perk reads, the game's clocks),
 *   unless `--panel-only`. `--sweep-every` sets how often a STATS sweep is kept (default 10 waves).
 *
 * It also writes `handoff.json`: each battle by its key, with its tag and files, for sdk-handoff.ts.
 * With `--sdk`, a battle the SDK already has (by its manifest, or the run its panel fixture names)
 * keeps the name it has there.
 *
 * The SDK checks its wave formulas against panel fixtures read with TowerCollect, and has none for
 * a long Tier 5 battle or a tournament. This turns a run's `readings.jsonl`, `events.jsonl`,
 * `stats.csv` and `exports/` into those files, so a battle can be dropped into
 * `fixtures/mechanics/` as it is. Every value is what the game showed; nothing is computed but
 * the checks the notes report.
 *
 *   node node_modules/tsx/dist/cli.mjs sdk-fixtures.ts <run> [<run>…] [--out <folder>] [--sdk <folder>]
 *
 * `--out` defaults to `sdk-fixtures` beside the first run. `--sdk` is the SDK's
 * `fixtures/mechanics` folder: a name already there gets a time instead, and the mass is compared
 * with the Tier 8 fixture's. It is only read.
 *
 * Runs are taken in the order they were started. A run's first battle carries on the battle
 * before when it is the same tier and kind (tournament or not), it was met part way (the log says
 * "paused at wave N: waves 1 to N-1 of this battle were over", or nothing saw it start and its
 * first wave is past 1), and its first wave is not below the last one read before (a run stopped
 * as a wave began can share that wave with the next; the later row is kept). The battle with the
 * most readings of each tier and kind gets the plain name; the others are named by when they were
 * first met: the run's name, or for a later battle of a run its first reading's time.
 *
 * A run whose events do not name every battle its readings have (TowerCollect before 9c73688,
 * for a battle it did not start) has its events put in battles by time (run-battles.ts), and the
 * fixtures' provenance says so.
 */
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'

import { findLabResearchByDisplayName } from '@beardedunicorn/thetowersdk/data'
import { waveInfoEnemyLabSlugForRow } from '@beardedunicorn/thetowersdk/mechanics'
import { readCardsFromSaveRoot, readCurrentRunFromSaveRoot, readLabLevelsBySlugFromSaveRoot, readToolExportJson } from '@beardedunicorn/thetowersdk/save'

import { battlesSentence, eventBattles, runFile } from './run-battles.ts'
import { EXTRA_KINDS, EXTRA_ROW_ARRAYS, extraFixtureName, extraFixtures, type ExtraKind, MANIFEST } from './sdk-fixture-kinds.ts'

type Json = Record<string, any>

/** One enemy row of the panel, as written. */
interface Cell { chance: string, health: string, attack: string, speed: string, mass: string }

/**
 * A row whose panel did not show the two skip counters (`skipCountersShown` false: a Dissonant run
 * without Utility on game build 1326, 2026-12-17) has them from its Utility section, which counts
 * the same two, where that writes them in full ("0", not "1.09K"). Otherwise they are NaN, and the
 * row is left out of what needs them.
 */
function skipsFromUtility(row: { skipCountersShown?: boolean, attackSkips: number, healthSkips: number, utility?: Record<string, string> }) {
  if (row.skipCountersShown !== false) return
  const count = (name: string) => /^\d+$/.test(row.utility?.[name] ?? '') ? Number(row.utility![name]) : NaN
  row.attackSkips = count('Enemy Attack Levels Skipped')
  row.healthSkips = count('Enemy Health Levels Skipped')
}

/** A wave's line of `readings.jsonl`. */
interface Row {
  tier: number
  panelWave: number
  battle: number
  complete: boolean
  stale?: boolean
  attackSkips: number
  healthSkips: number
  /** False where the panel did not show the two counters (since 2026-12-17): see `skipsFromUtility`. */
  skipCountersShown?: boolean
  utility?: Record<string, string>
  activeEnemies: number
  spawnRate: number
  enemies: Record<string, Cell>
  wavesSkippedBefore?: number
  wavesUnseenBefore?: number
  wavesPassedOver?: number
  stats?: Record<string, string>
  statsAt?: string
  waveSeconds?: number | null
  capturedAt: string
  reader?: string
}

interface Run {
  dir: string
  name: string
  info: Json
  rows: Row[]
  events: Json[]
  log: string
  /** stats.csv's verdict on the count written with each wave, by `battle:wave`. */
  counts: Map<string, { complete: boolean, total: string }>
  /** Said when the events were put in battles by time (run-battles.ts). */
  battlesNote?: string
}

/** The rows of one battle in one run. */
interface Part {
  run: Run
  battle: number
  rows: Row[]
  events: Json[]
  tier: number
  tournament: boolean
  metPartWay: boolean
  first: number
  last: number
}

interface Battle { parts: Part[], tier: number, tournament: boolean }

/** A reading kept for the fixture, with the row it came from. */
interface Kept { wave: number, reading: Json, row: Row, part: Part }

const TYPES = ['Basic', 'Fast', 'Tank', 'Ranged', 'Boss', 'Protector', 'Vampire', 'Scatter', 'Ray', 'Saboteur', 'Commander', 'Overcharge']
const ORDINARY = ['Basic', 'Fast', 'Tank', 'Ranged', 'Protector']
/** The STATS rows that add up to Total Enemies, under the game's names. */
const COUNTED = ['Basic', 'Fast', 'Tank', 'Ranged', 'Boss', 'Protector', 'Vampires', 'Rays', 'Scatters', 'Saboteur', 'Commander', 'Overcharge']
/** Arrays written one row to a line, as the SDK's fixtures are. */
const ROW_ARRAYS = new Set(['readings', 'heat', 'waves', ...Object.values(EXTRA_ROW_ARRAYS)])
/** The panel's suffixes, from the Tier 1 fixture's notes. */
const SUFFIX: Record<string, number> = { '': 1, K: 1e3, M: 1e6, B: 1e9, T: 1e12, q: 1e15, Q: 1e18, s: 1e21, S: 1e24, O: 1e27 }

/** The labs that change a Wave Info row, as the SDK names them. */
const ENEMY_LABS = [...new Set(TYPES.flatMap(type => (['hp', 'attack'] as const)
  .map(stat => waveInfoEnemyLabSlugForRow(type as never, stat))))].filter((slug): slug is string => !!slug)
const WAVE_ACCELERATOR_MASTERY_LAB = findLabResearchByDisplayName('Wave Accelerator Mastery')?.slug

// ---- Arguments

const args = process.argv.slice(2)
const runDirs: string[] = []
let out: string | undefined
let sdk: string | undefined
let sweepEvery = 10
let panelOnly = false
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--out') out = args[++i]
  else if (args[i] === '--sdk') sdk = args[++i]
  else if (args[i] === '--sweep-every') sweepEvery = Number(args[++i])
  else if (args[i] === '--panel-only') panelOnly = true
  else runDirs.push(args[i]!)
}
if (!runDirs.length || !(sweepEvery >= 1)) {
  process.stderr.write('usage: sdk-fixtures.ts <run> [<run>…] [--out <folder>] [--sdk <folder>] [--sweep-every <waves>] [--panel-only]\n')
  process.exit(1)
}
out = path.resolve(out ?? path.join(path.dirname(path.resolve(runDirs[0]!)), 'sdk-fixtures'))

// ---- Reading runs

function readLines(file: string): Json[] {
  if (!existsSync(file)) return []
  return readFileSync(file, 'utf8').split('\n').filter(line => line.trim()).map(line => JSON.parse(line) as Json)
}

function loadRun(dir: string): Run {
  const lines = readLines(runFile(dir, 'readings.jsonl'))
  const rows = lines.filter(line => !('kind' in line)) as Row[]
  for (const row of rows) skipsFromUtility(row)
  // A count read after its wave's row was written is a line of its own: put it back on its row.
  for (const late of lines.filter(line => line.kind === 'lateStats')) {
    const row = rows.find(r => r.battle === late.battle && r.panelWave === late.wave)
    if (!row || row.stats) continue
    for (const [key, value] of Object.entries(late)) if (key.startsWith('stats') || key === 'wavesPassedOver') (row as Json)[key] = value
  }
  const counts = new Map<string, { complete: boolean, total: string }>()
  const csv = path.join(dir, 'stats.csv')
  if (existsSync(csv)) {
    const [header, ...body] = readFileSync(csv, 'utf8').split('\n').filter(line => line.trim())
    const columns = header!.split(',')
    for (const line of body) {
      const cell = Object.fromEntries(line.split(',').map((value, i) => [columns[i], value]))
      counts.set(`${cell.battle}:${cell.wave}`, { complete: cell.complete === 'yes', total: cell.TotalEnemies! })
    }
  }
  const log = path.join(dir, 'capture.log')
  const info = JSON.parse(readFileSync(path.join(dir, 'run.json'), 'utf8')) as Json
  // A run whose events do not name every battle its readings have: they are put in battles by time.
  const written = readLines(runFile(dir, 'events.jsonl'))
  const { events, starts } = eventBattles(rows, written)
  const battlesNote = starts
    ? battlesSentence(path.basename(dir), info.commit, [...new Set(written.map(event => event.battle as number))].sort((a, b) => a - b), starts)
    : undefined
  if (battlesNote) process.stdout.write(`${battlesNote}\n`)
  return {
    dir,
    name: path.basename(dir),
    info,
    rows,
    events,
    log: existsSync(log) ? readFileSync(log, 'utf8') : '',
    counts,
    battlesNote,
  }
}

function partsOf(run: Run): Part[] {
  const battles = [...new Set(run.rows.map(row => row.battle))]
  return battles.map((battle, i) => {
    const rows = run.rows.filter(row => row.battle === battle)
    const events = run.events.filter(event => event.battle === battle)
    const tiers = new Set(rows.map(row => row.tier))
    if (tiers.size !== 1) throw new Error(`${run.name} battle ${battle} has rows of tiers ${[...tiers].join(', ')}`)
    const first = rows[0]!.panelWave
    const paused = /paused at wave \d+: waves 1 to \d+ of this battle were over/.test(run.log)
    const unseenStart = !events.some(event => event.kind === 'battleStarted') && first > 1
    return {
      run,
      battle,
      rows,
      events,
      tier: rows[0]!.tier,
      tournament: events.some(event => event.kind === 'tournament'),
      metPartWay: i === 0 && (paused || unseenStart),
      first,
      last: rows.at(-1)!.panelWave,
    }
  })
}

const runs = runDirs.map(dir => loadRun(path.resolve(dir))).sort((a, b) => a.name.localeCompare(b.name))
const battles: Battle[] = []
for (const part of runs.flatMap(partsOf)) {
  const before = battles.at(-1)
  const last = before?.parts.at(-1)
  if (before && last && part.metPartWay && part.tier === before.tier && part.tournament === before.tournament && part.first >= last.last) {
    before.parts.push(part)
  } else {
    battles.push({ parts: [part], tier: part.tier, tournament: part.tournament })
  }
}

// ---- Small helpers

const range = (from: number, to: number) => Array.from({ length: Math.max(0, to - from + 1) }, (_, i) => from + i)
const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`
const count = <T>(items: T[]) => {
  const map = new Map<T, number>()
  for (const item of items) map.set(item, (map.get(item) ?? 0) + 1)
  return map
}
const listed = (items: string[]) => items.length < 2 ? items.join('') : `${items.slice(0, -1).join(', ')} and ${items.at(-1)}`

/** Waves as runs: "1458 to 1478, 2440". */
function spans(waves: number[]): string {
  const sorted = [...waves].sort((a, b) => a - b)
  const parts: string[] = []
  for (let i = 0; i < sorted.length;) {
    let j = i
    while (j + 1 < sorted.length && sorted[j + 1] === sorted[j]! + 1) j++
    parts.push(i === j ? `${sorted[i]}` : `${sorted[i]} to ${sorted[j]}`)
    i = j + 1
  }
  return parts.join(', ')
}

/** "21.35B" as a number; null for text the panel's format does not allow. */
function panelValue(text: string): number | null {
  const match = /^(\d+\.\d{2})([A-Za-z]?)$/.exec(text)
  const unit = match ? SUFFIX[match[2]!] : undefined
  return match && unit ? Number(match[1]) * unit : null
}

// ---- The panel's readings

function toReading(row: Row): Json | null {
  const e = row.enemies
  const percent = (text: string) => /^\d+(\.\d+)?%$/.test(text) ? Number(text.slice(0, -1)) : NaN
  const decimal = (text: string) => /^\d+\.\d{2}$/.test(text) ? Number(text) : NaN
  const reading = {
    wave: row.panelWave,
    attackSkips: row.attackSkips,
    healthSkips: row.healthSkips,
    chance: Object.fromEntries(ORDINARY.map(type => [type, percent(e[type]!.chance)])),
    eliteEach: percent(e.Vampire!.chance),
    boss: percent(e.Boss!.chance),
    basicHealth: e.Basic!.health,
    basicAttack: e.Basic!.attack,
    basicSpeed: decimal(e.Basic!.speed),
    fastSpeed: decimal(e.Fast!.speed),
    tankSpeed: decimal(e.Tank!.speed),
    rangedSpeed: decimal(e.Ranged!.speed),
    protectorSpeed: decimal(e.Protector!.speed),
    bossSpeed: decimal(e.Boss!.speed),
    vampireSpeed: decimal(e.Vampire!.speed),
    scatterSpeed: decimal(e.Scatter!.speed),
    raySpeed: decimal(e.Ray!.speed),
    saboteurSpeed: decimal(e.Saboteur!.speed),
    commanderSpeed: decimal(e.Commander!.speed),
    overchargeSpeed: decimal(e.Overcharge!.speed),
    bossHealth: e.Boss!.health,
    activeEnemies: row.activeEnemies,
    spawnRate: row.spawnRate,
  }
  const numbers = [...Object.values(reading.chance), ...Object.values(reading).filter(v => typeof v === 'number')] as number[]
  return numbers.some(Number.isNaN) ? null : reading
}

const LEFT_OUT: Record<string, string> = {
  incomplete: 'the reading was not complete',
  stale: 'the panel was marked stale',
  elites: 'the Vampire, Scatter and Ray chances disagreed',
  unreadable: 'a cell was not a number',
  order: 'its wave was not above the one before',
}

function readingsOf(battle: Battle) {
  const kept = new Map<number, Kept>()
  const leftOut: { wave: number, why: string }[] = []
  const overlaps: { wave: number, differ: string[] }[] = []
  for (const part of battle.parts) {
    let previous = -Infinity
    for (const row of part.rows) {
      const wave = row.panelWave
      if (wave <= previous) { leftOut.push({ wave, why: 'order' }); continue }
      previous = wave
      if (!row.complete) { leftOut.push({ wave, why: 'incomplete' }); continue }
      // In a tournament the header the panel is held to is the heat bar, so `stale` says nothing.
      if (row.stale && !battle.tournament) { leftOut.push({ wave, why: 'stale' }); continue }
      if (new Set(['Vampire', 'Scatter', 'Ray'].map(type => row.enemies[type]!.chance)).size !== 1) { leftOut.push({ wave, why: 'elites' }); continue }
      const reading = toReading(row)
      if (!reading) { leftOut.push({ wave, why: 'unreadable' }); continue }
      const earlier = kept.get(wave)
      if (earlier) {
        const differ = Object.keys(reading).filter(key => JSON.stringify(earlier.reading[key]) !== JSON.stringify(reading[key]))
        overlaps.push({ wave, differ: differ.map(key => `${key} ${JSON.stringify(earlier.reading[key])} then ${JSON.stringify(reading[key])}`) })
      }
      kept.set(wave, { wave, reading, row, part })
    }
  }
  return {
    kept: [...kept.values()].sort((a, b) => a.wave - b.wave),
    leftOut: leftOut.filter(entry => !kept.has(entry.wave)),
    overlaps,
  }
}

/**
 * Which waves of the range have no reading, and why. A wave the next row's `wavesSkippedBefore`
 * covers was skipped by the game and is not missing; one its `wavesUnseenBefore` covers went by
 * while the tool was away, skipped or played, and is, as is one the row before's `wavesPassedOver`
 * covers, which the tool let by. A gap the counts do not account for has
 * waves the game showed and the tool did not record, and which they are is not known: all of it
 * is listed.
 */
function gapsOf(battle: Battle, kept: Map<number, Kept>, leftOut: { wave: number, why: string }[]) {
  const skipped = new Set<number>()
  const why = new Map<number, string>()
  const unclear: string[] = []
  /** How many gaps between two rows of a run were skipped, unseen, passed over, or none wholly. */
  const gaps = { skipped: 0, unseen: 0, passed: 0, unclear: 0 }
  let before: Part | undefined
  for (const part of battle.parts) {
    if (before) for (const wave of range(before.last + 1, part.first - 1)) why.set(wave, 'between')
    let previous: Row | undefined
    for (const row of part.rows) {
      if (previous && row.panelWave > previous.panelWave + 1) {
        const gap = range(previous.panelWave + 1, row.panelWave - 1)
        const s = row.wavesSkippedBefore ?? 0
        const u = row.wavesUnseenBefore ?? 0
        const p = previous.wavesPassedOver ?? 0
        if (s === gap.length && u === 0 && p === 0) {
          for (const wave of gap) skipped.add(wave)
          gaps.skipped++
        } else if (u === gap.length && s === 0 && p === 0) {
          for (const wave of gap) why.set(wave, 'unseen')
          gaps.unseen++
        } else if (p === gap.length && s === 0 && u === 0) {
          for (const wave of gap) why.set(wave, 'passed')
          gaps.passed++
        } else {
          for (const wave of gap) why.set(wave, 'unclear')
          gaps.unclear++
          const counted = [s ? `${s} skipped` : '', u ? `${u} unseen` : '', p ? `${p} passed over` : ''].filter(Boolean).join(' and ')
          unclear.push(`${spans(gap)}, ${counted || 'none counted'} of ${gap.length}`)
        }
      }
      if (!previous || row.panelWave > previous.panelWave) previous = row
    }
    before = part
  }
  for (const entry of leftOut) why.set(entry.wave, entry.why)
  const waves = [...kept.keys()]
  const missing = range(Math.min(...waves), Math.max(...waves)).filter(wave => !kept.has(wave) && !skipped.has(wave))
  return { skipped, missing, why, unclear, gaps }
}

/** The trade-off perks of a battle's reads of its list of perks, each with the wave of the read that first lists it. */
function tradeOffsFirstListed(reads: Json[]): Map<string, number> {
  const firstSeen = new Map<string, number>()
  for (const read of reads) {
    for (const perk of [...(read.active ?? []), ...(read.new ?? [])] as Json[]) {
      if (perk.pool !== 'trade_off' || !perk.perk) continue
      firstSeen.set(perk.perk, Math.min(firstSeen.get(perk.perk) ?? Infinity, read.wave as number))
    }
  }
  return firstSeen
}

/** How far apart two readings may be for a step between them to be looked for. */
const STEP_WAVES = 3

/**
 * Steps in Basic health and Basic attack from one reading to the next: within a battle the two
 * only rise, by at most half again from one wave to the next (the first waves, and wave 2081 of
 * Tier 7, rise most), except where a trade-off perk scales them ("Enemies Have -50% Health",
 * "Enemies Damage -50%", "Enemies Speed -40%, but Enemies Damage x2.5"). A perk that scales Boss
 * as Basic leaves the Boss-to-Basic check as it was, so it is looked for here: between readings
 * at most STEP_WAVES apart, a value below three quarters of the one before, or more than twice
 * it. Each is told with the perks a read of the list between the two first shows; `reads` is null
 * in a tournament, which has none.
 */
function panelSteps(kept: Kept[], reads: Json[] | null): string[] {
  const firstListed = reads ? tradeOffsFirstListed(reads) : null
  const steps: string[] = []
  for (let i = 1; i < kept.length; i++) {
    const before = kept[i - 1]!
    const after = kept[i]!
    if (after.wave - before.wave > STEP_WAVES) continue
    for (const [label, key] of [['health', 'basicHealth'], ['attack', 'basicAttack']] as const) {
      const from = panelValue(before.reading[key])
      const to = panelValue(after.reading[key])
      if (from == null || to == null || (to >= from * 0.75 && to <= from * 2)) continue
      const between = range(before.wave + 1, after.wave - 1)
      const gap = between.length ? ` (no reading of wave${between.length > 1 ? 's' : ''} ${spans(between)})` : ''
      let perks = ''
      if (firstListed && reads) {
        const readsThere = reads.filter(read => (read.wave as number) > before.wave && (read.wave as number) <= after.wave)
        const named = [...firstListed].filter(([, wave]) => wave > before.wave && wave <= after.wave).map(([perk]) => `"${perk}"`)
        perks = named.length
          ? `, where the list of perks first shows ${listed(named)}`
          : readsThere.length
            ? `; the list of perks read at wave ${listed(readsThere.map(read => String(read.wave)))} shows no trade-off perk it did not show before`
            : '; the list of perks was not read between the two'
      }
      const how = to < from ? 'falls' : 'more than doubles'
      steps.push(`Basic ${label} ${how} from ${before.reading[key]} at wave ${before.wave} to ${after.reading[key]} at wave ${after.wave}${gap}${perks}.`)
    }
  }
  return steps
}

/** Facts the panel shows of trade-off perks, held to every reading. */
function panelChecks(kept: Kept[], reads: Json[] | null): { holds: boolean, text: string } {
  const failed: string[] = []
  const check = (label: string, ok: (k: Kept) => boolean | null) => {
    const bad = kept.filter(k => ok(k) === false)
    if (bad.length) failed.push(`${label} at ${plural(bad.length, 'reading')}, the first at wave ${bad[0]!.wave}`)
  }
  check('Boss health is not 20 times Basic', k => {
    const basic = panelValue(k.reading.basicHealth)
    const boss = panelValue(k.reading.bossHealth)
    return basic && boss ? Math.abs(boss / basic / 20 - 1) < 0.01 : null
  })
  check('Boss speed is not the Protector\'s', k => k.reading.bossSpeed === k.reading.protectorSpeed)
  check('Ranged attack is not Basic attack', k => k.row.enemies.Ranged!.attack === k.row.enemies.Basic!.attack)
  const steps = panelSteps(kept, reads)
  const ratios = 'Boss health is 20 times Basic, Boss speed equals the Protector\'s and Ranged attack equals Basic attack at every reading'
  if (!failed.length && !steps.length) {
    return {
      holds: true,
      text: `${ratios}, and between readings at most ${STEP_WAVES} waves apart Basic health and attack neither fall below three quarters of the reading before nor more than double it.`,
    }
  }
  return { holds: false, text: [failed.length ? `${failed.join('; ')}.` : '', ...steps, failed.length ? '' : `${ratios}.`].filter(Boolean).join(' ') }
}

// ---- The account, from the export copies

function accountOf(battle: Battle) {
  const copies: { why: string, at: string, values: Json }[] = []
  for (const part of battle.parts) {
    for (const saved of part.events.filter(event => event.kind === 'exportSaved')) {
      const file = path.join(part.run.dir, String(saved.file))
      if (!existsSync(file)) continue
      const root = readToolExportJson(new Uint8Array(readFileSync(file)))
      const current = readCurrentRunFromSaveRoot(root)
      // A copy taken outside the battle (before it, or after its end) does not speak for it.
      if (!root || current?.roundActive !== true || current.currentTier !== battle.tier) continue
      const labs = readLabLevelsBySlugFromSaveRoot(root)
      const cards = readCardsFromSaveRoot(root)
      const card = (name: string) => cards?.cards.find(c => c.name === name)
      const accelerator = card('Wave Accelerator')
      const mastery = accelerator == null || WAVE_ACCELERATOR_MASTERY_LAB == null
        ? undefined
        : accelerator.masteryUnlocked ? (labs[WAVE_ACCELERATOR_MASTERY_LAB] ?? 0) : null
      const preset = cards && cards.currentPreset != null ? cards.presetNames[cards.currentPreset] ?? null : null
      copies.push({
        why: String(saved.why),
        at: String(root.exportedAt ?? ''),
        values: {
          researched: ENEMY_LABS.filter(slug => (labs[slug] ?? 0) > 0).map(slug => `${slug} ${labs[slug]}`),
          mastery,
          preset,
          cards: cards ? cards.equippedCards.map(c => ({ name: c.name ?? `card ${c.index}`, level: c.level })) : undefined,
        },
      })
    }
  }
  // The first copies of a run are a few minutes old, and may be of the battle before.
  const during = copies.filter(copy => copy.why !== 'start')
  const used = during.length ? during : copies
  if (!used.length) {
    return {
      account: { enemyStatLabsResearched: null, waveAcceleratorMastery: null, cardPreset: null, waveAcceleratorLevel: null },
      note: 'No copy of the game\'s export taken during the battle was found, so the account is not known and every value here is null.',
      waveSkipCard: undefined as boolean | undefined,
    }
  }
  const agreed = (key: string) => {
    const values = new Set(used.map(copy => JSON.stringify(copy.values[key])))
    return values.size === 1 ? used[0]!.values[key] : undefined
  }
  const differ = ['researched', 'mastery', 'preset', 'cards'].filter(key => agreed(key) === undefined && used.some(c => c.values[key] !== undefined))
  const researched = agreed('researched') as string[] | undefined
  const mastery = agreed('mastery') as number | null | undefined
  const preset = agreed('preset') as string | null | undefined
  const equipped = agreed('cards') as { name: string, level: number }[] | undefined
  const inPreset = (name: string) => equipped?.find(c => c.name === name)

  const times = used.map(copy => copy.at).filter(Boolean).sort()
  const when = times.length > 1 && times[0] !== times.at(-1) ? `exported ${times[0]} to ${times.at(-1)}` : `exported ${times[0]}`
  const sentences = [
    `Read with TheTowerSDK (readToolExportJson, readLabLevelsBySlugFromSaveRoot, readCardsFromSaveRoot) from ${plural(used.length, 'copy', 'copies')} of the game's export taken during the battle (${when}).`,
  ]
  if (researched) {
    sentences.push(researched.length
      ? `Researched among the labs that change a Wave Info row (waveInfoEnemyLabSlugForRow): ${researched.join(', ')}.`
      : `None of the ${ENEMY_LABS.length} labs that change a Wave Info row (waveInfoEnemyLabSlugForRow) is researched.`)
  }
  if (mastery === null) sentences.push('The Wave Accelerator card\'s mastery is not unlocked.')
  else if (typeof mastery === 'number') sentences.push(`The Wave Accelerator card's mastery is unlocked; its lab (${WAVE_ACCELERATOR_MASTERY_LAB}) is at level ${mastery}.`)
  if (preset != null && equipped) {
    const named = ['Wave Accelerator', 'Wave Skip', 'Enemy Balance']
    const has = named.filter(inPreset).map(name => `${name} (level ${inPreset(name)!.level})`)
    const lacks = named.filter(name => !inPreset(name))
    const parts = [has.length ? `it has ${listed(has)}` : '', lacks.length ? `${has.length ? 'and ' : 'it has '}no ${listed(lacks).replace(/ and /g, ' or ')}` : '']
    sentences.push(`The card preset in use is ${preset}: ${parts.filter(Boolean).join(', ')}.`)
  }
  if (differ.length) sentences.push(`The copies did not agree on ${differ.join(', ')}, so ${differ.length === 1 ? 'it is' : 'those are'} null here.`)
  const accelerator = inPreset('Wave Accelerator')
  return {
    account: {
      enemyStatLabsResearched: researched ? researched.length > 0 : null,
      waveAcceleratorMastery: mastery ?? null,
      cardPreset: preset ?? null,
      waveAcceleratorLevel: equipped ? accelerator?.level ?? null : null,
    },
    note: sentences.join(' '),
    waveSkipCard: equipped ? !!inPreset('Wave Skip') : undefined,
  }
}

// ---- Perks and heat

/** The battle's reads of its list of perks (`perks` events). */
const perkReads = (battle: Battle) => battle.parts.flatMap(part => part.events.filter(event => event.kind === 'perks'))

function perksNote(battle: Battle, checks: { holds: boolean, text: string }): string {
  if (battle.tournament) return `A tournament battle has no perks: the bar at the top of the screen is the heat's (see heat). ${checks.text}`
  const reads = perkReads(battle)
  const panel = checks.holds ? `No trade-off perk shows in the panel: ${checks.text}` : checks.text
  if (!reads.length) return `TowerCollect did not read the battle's list of perks, so the perks taken and Auto Pick Perks are not known. ${panel}`
  const sentences: string[] = []
  const waves = reads.map(read => read.wave as number)
  const ticked = reads.filter(read => read.autoPick === true).length
  const clear = reads.filter(read => read.autoPick === false).length
  const span = `waves ${Math.min(...waves)} to ${Math.max(...waves)}`
  if (ticked === reads.length) sentences.push(`Auto Pick Perks was on for this battle: its box was ticked at each of the ${reads.length} reads of the battle's list of perks (${span}).`)
  else if (clear === reads.length) sentences.push(`Auto Pick Perks was off for this battle: its box was clear at each of the ${reads.length} reads of the battle's list of perks (${span}).`)
  else sentences.push(`The Auto Pick Perks box was ticked at ${ticked} of the ${reads.length} reads of the battle's list of perks and clear at ${clear} (${span}).`)
  const offs = [...tradeOffsFirstListed(reads)].sort((a, b) => a[1] - b[1])
  if (!offs.length) sentences.push('No trade-off perk was taken.')
  else if (offs.length === 1) sentences.push(`One trade-off perk was taken: "${offs[0]![0]}", first in the list at wave ${offs[0]![1]}.`)
  else sentences.push(`Trade-off perks taken, each with the wave it was first in the list at: ${offs.map(([perk, wave]) => `"${perk}" (${wave})`).join(', ')}.`)
  if (battle.parts[0]!.metPartWay) sentences.push(`The first read, at wave ${Math.min(...waves)}, lists the perks taken before TowerCollect was watching too.`)
  sentences.push(panel)
  return sentences.join(' ')
}

function heatOf(battle: Battle) {
  return battle.parts
    .flatMap(part => part.events.filter(event => event.kind === 'tournamentHeat'))
    .map(event => ({ wave: event.wave as number, conditions: ((event.heat ?? []) as Json[]).map(h => ({ name: h.name, level: h.level })) }))
}

// ---- The STATS counts

function countsOf(battle: Battle, kept: Map<number, Kept>) {
  const waves: Json[] = []
  const left = { stop: 0, notAtEnd: 0, notComplete: 0, abbreviated: 0 }
  let untyped = 0
  let before: { wave: number, total: number, byType: Record<string, number> } | undefined
  for (const part of battle.parts) {
    part.rows.forEach((row, i) => {
      if (before && row.panelWave <= before.wave) return
      if (i === part.rows.length - 1 && row.waveSeconds == null) { left.stop++; return }
      if (!row.stats || row.statsAt !== 'end') { left.notAtEnd++; return }
      const verdict = part.run.counts.get(`${row.battle}:${row.panelWave}`)
      if (!verdict?.complete || verdict.total !== row.stats['Total Enemies']) { left.notComplete++; return }
      const texts = ['Total Enemies', ...COUNTED].map(name => row.stats![name] ?? '')
      if (!texts.every(text => /^\d+$/.test(text))) { left.abbreviated++; return }
      const total = Number(row.stats['Total Enemies'])
      const byType = Object.fromEntries(COUNTED.map(name => [name, Number(row.stats![name])]))
      untyped = Math.max(untyped, total - Object.values(byType).reduce((a, b) => a + b, 0))
      const gap = before ? row.panelWave - before.wave - 1 : -1
      // A row that covers waves passed over after its own has their enemies in its count.
      const explained = before && !row.wavesPassedOver && (gap === 0 || (gap === (row.wavesSkippedBefore ?? 0) && !row.wavesUnseenBefore))
      const gain = explained
        ? { total: total - before!.total, byType: Object.fromEntries(COUNTED.map(name => [name, byType[name]! - before!.byType[name]!])) }
        : null
      waves.push({
        wave: row.panelWave,
        wavesSkippedBefore: row.wavesSkippedBefore ?? 0,
        wavesUnseenBefore: row.wavesUnseenBefore ?? 0,
        ...(row.wavesPassedOver ? { wavesPassedOver: row.wavesPassedOver } : {}),
        spawnRate: kept.get(row.panelWave)?.row === row ? row.spawnRate : null,
        waveSeconds: row.waveSeconds ?? null,
        total,
        byType,
        gain,
      })
      before = { wave: row.panelWave, total, byType }
    })
  }
  return { waves, left, untyped }
}

// ---- Writing

/**
 * JSON as the SDK's fixtures are written: two-space indents, a row of `readings` (`heat`, `waves`)
 * on one line with spaces inside its braces, and a speed or a mass always with a decimal point
 * (1.0, 13.0), as the files written by Python have them.
 */
function serialize(value: unknown, indent = 0, key?: string, parent?: string): string {
  if (value === null || typeof value !== 'object') {
    const float = typeof value === 'number' && Number.isInteger(value) && (/Speed$/.test(key ?? '') || parent === 'mass')
    return float ? (value as number).toFixed(1) : JSON.stringify(value)
  }
  const pad = ' '.repeat(indent + 2)
  if (Array.isArray(value)) {
    if (!value.length) return '[]'
    const items = value.map(item => pad + (ROW_ARRAYS.has(key ?? '') ? inline(item) : serialize(item, indent + 2, undefined, key)))
    return `[\n${items.join(',\n')}\n${' '.repeat(indent)}]`
  }
  const entries = Object.entries(value)
  if (!entries.length) return '{}'
  const lines = entries.map(([k, v]) => `${pad}${JSON.stringify(k)}: ${serialize(v, indent + 2, k, key)}`)
  return `{\n${lines.join(',\n')}\n${' '.repeat(indent)}}`
}

function inline(value: unknown, key?: string, parent?: string): string {
  if (value === null || typeof value !== 'object') return serialize(value, 0, key, parent)
  if (Array.isArray(value)) return `[${value.map(item => inline(item, undefined, key)).join(', ')}]`
  const entries = Object.entries(value)
  return entries.length ? `{ ${entries.map(([k, v]) => `${JSON.stringify(k)}: ${inline(v, k, key)}`).join(', ')} }` : '{}'
}

const READERS: Record<string, string> = { match: 'glyph matching', vote: 'text recognition with a five-way vote', glyph: 'glyph matching' }

let sdkMass: Json | undefined
if (sdk) {
  const t8 = path.join(sdk, 'wave-info-panel-t8-readings.fixtures.json')
  if (existsSync(t8)) sdkMass = (JSON.parse(readFileSync(t8, 'utf8')) as Json).mass
}

interface Built { battle: Battle, panel: Json, counts: Json, first: number, last: number, readings: number, missing: number, leftOut: number, countRows: number, gains: number, met: string, key: string }

function build(battle: Battle): Built {
  const { kept, leftOut, overlaps } = readingsOf(battle)
  if (!kept.length) throw new Error(`${battle.parts[0]!.run.name}: no reading to keep`)
  const keptByWave = new Map(kept.map(k => [k.wave, k]))
  const { skipped, missing, why, unclear, gaps } = gapsOf(battle, keptByWave, leftOut)
  const first = kept[0]!.wave
  const last = kept.at(-1)!.wave
  const tierLabel = battle.tournament
    ? String(battle.parts.flatMap(p => p.events).find(e => e.kind === 'tournament')?.tier ?? `${battle.tier}+`)
    : `${battle.tier}`
  const steps = kept.slice(1).map((k, i) => k.wave - kept[i]!.wave)
  const stepCounts = [...count(steps)].sort((a, b) => b[1] - a[1])
  const usualStep = stepCounts[0]?.[0] ?? 1

  // Provenance
  const builds = new Set(battle.parts.map(part => part.run.info.gameVersion ?? null))
  const readers = [...new Set(kept.map(k => READERS[k.row.reader ?? ''] ?? k.row.reader ?? 'an unnamed reader'))]
  const runsText = battle.parts.map(part => `${part.run.name}${part.run.rows.some(r => r.battle !== part.battle) ? ` battle ${part.battle}` : ''} (tool commit ${part.run.info.commit ?? 'not recorded'}; waves ${part.first} to ${part.last})`)
  const start = battle.parts[0]!
  const ended = battle.parts.flatMap(part => part.events).find(event => event.kind === 'battleEnded' && event.wave != null)
  const runSentences = [
    `TowerCollect ${battle.parts.length === 1 ? 'run' : 'runs'} ${listed(runsText)}: one ${battle.tournament ? 'tournament ' : ''}battle.`,
    start.metPartWay
      ? `${battle.parts.length > 1 ? 'The first run' : 'It'} met the battle part way, at wave ${start.first}: waves 1 to ${start.first - 1} were over before TowerCollect could pause it.`
      : `It was started at wave 1${battle.parts.length > 1 ? ' with the first run' : ''}.`,
    ...battle.parts.slice(1).map(part => `${part.run.name} met it again at wave ${part.first}.`),
    ended
      ? `It ended at wave ${ended.wave}${ended.killedBy ? `, killed by ${ended.killedBy}` : ''}, per the game's ${ended.by} box.`
      : `The capture was stopped at wave ${battle.parts.at(-1)!.last}.`,
  ]
  for (const note of new Set(battle.parts.map(part => part.run.battlesNote))) if (note) runSentences.push(note)
  if (builds.size !== 1 || [...builds][0] == null) runSentences.push('The runs do not record one game build.')
  const provenance = {
    source: `Screenshots of the game's Wave Info panel, read by TowerCollect (${listed(readers)}, each reading validated by format, chance total and repeated cells)`,
    capturedOn: [...new Set(kept.map(k => k.row.capturedAt.slice(0, 10)))].sort(),
    gameBuild: builds.size === 1 ? [...builds][0] : null,
    tier: battle.tier,
    tournament: battle.tournament,
    runs: runSentences.join(' '),
  }

  // Account
  const derived = accountOf(battle)
  const account: Json = {
    note: derived.note,
    enemyStatLabsResearched: derived.account.enemyStatLabsResearched,
    waveAcceleratorMastery: derived.account.waveAcceleratorMastery,
  }
  if (battle.tournament) {
    account.cardPreset = derived.account.cardPreset
    account.waveAcceleratorLevel = derived.account.waveAcceleratorLevel
  }

  // Mass: one set when every reading shows the same, else each reading carries its own.
  const massOf = (k: Kept) => Object.fromEntries(TYPES.map(type => [type, Number(k.row.enemies[type]!.mass)]))
  const masses = kept.map(massOf)
  const varies = TYPES.filter(type => new Set(masses.map(m => m[type])).size > 1)
  let mass: Json
  if (!varies.length) {
    const same = sdkMass && TYPES.every(type => sdkMass![type] === masses[0]![type])
    mass = { note: `Identical in every reading${same ? ', and identical to the other tier fixtures' : ''}.`, ...masses[0] }
  } else {
    const rises = TYPES.every(type => masses.every((m, i) => i === 0 || m[type]! >= masses[i - 1]![type]!))
    const text = (k: Kept, type: string) => k.row.enemies[type]!.mass
    const ends = (type: string) => `${type} ${text(kept[0]!, type)} at wave ${first}, ${text(kept.at(-1)!, type)} at wave ${last}`
    mass = {
      note: `Not the same in every reading${rises ? ': every row rises with the wave' : ''} (${ends('Basic')}; ${ends('Commander')}). Each reading carries the panel's Mass column for all twelve rows as mass.`,
    }
    kept.forEach((k, i) => { k.reading.mass = masses[i] })
  }

  // Notes
  const checks = panelChecks(kept, battle.tournament ? null : perkReads(battle))
  const elites = [...new Set(kept.map(k => k.reading.eliteEach as number))].sort((a, b) => a - b)
  const notes = [
    'Health and attack are the panel\'s text: a mantissa cut (not rounded) to two decimals, and a suffix from 1,000 up. A speed is rounded to two decimals.',
    'attackSkips and healthSkips are the panel\'s Enemy Attack / Health Level Skip counters. The enemy level for a stat is the wave less that counter.',
    `eliteEach is the chance shown on each of the Vampire, Scatter and Ray rows, which agree at every reading kept. The values it took: ${elites.join(', ')}.`,
    'The speed of every row (Fast, Tank, Ranged, Protector, Boss, Vampire, Scatter, Ray, Saboteur, Commander, Overcharge) is recorded beside Basic so the per-type ratios can be checked.',
  ]
  if (varies.length) notes.push(`Each reading carries mass, the panel's Mass column for all twelve rows, because ${listed(varies.length === TYPES.length ? ['every row'] : varies)} changed from one reading to another (see mass).`)
  if (battle.tournament) {
    const stale = kept.filter(k => k.row.stale).length
    if (stale) notes.push(`TowerCollect marked ${stale} of these readings stale, because the number on the bar above the modal was not the panel's wave. In a tournament that bar is the heat's and its first number is not always the wave, so ${stale === 1 ? 'it is' : 'they are'} kept as read.`)
    notes.push('heat is the TOURNAMENT HEAT modal\'s Heat tab as TowerCollect read it, by the wave of the read: each condition in force with its level.')
    const overheat = battle.parts.flatMap(part => part.events).find(event => event.kind === 'tournamentHeat' && Array.isArray(event.overheat) && event.overheat.length)
    if (overheat) {
      const rows = overheat.overheat as Json[]
      const oneWave = new Set(rows.map(row => row.wave)).size === 1
      notes.push(`The modal's Overheat tab listed ${listed(rows.map(row => oneWave ? row.name : `${row.name} (from wave ${row.wave})`))}${oneWave ? `, each from wave ${rows[0]!.wave}` : ''}.`)
    }
  }
  if (usualStep > 1) {
    const others = stepCounts.slice(1).map(([step, n]) => `${step} at ${n}`)
    const told = [
      gaps.skipped ? `as skipped at ${gaps.skipped} (wavesSkippedBefore: TowerCollect saw the title jump)` : '',
      gaps.unseen ? `as unseen at ${gaps.unseen} (wavesUnseenBefore: it was away from the title)` : '',
      gaps.passed ? `as passed over at ${gaps.passed} (wavesPassedOver on the row before: TowerCollect let the wave by)` : '',
      gaps.unclear ? `as none of them wholly at ${gaps.unclear}` : '',
    ].filter(Boolean)
    notes.push(`From one reading to the next the wave moves by ${usualStep} at ${stepCounts[0]![1]} of the ${steps.length} steps${others.length ? ` (by ${listed(others)})` : ''}. Of the gaps between two rows of one run, the rows count the whole gap ${listed(told)}.${derived.waveSkipCard === false ? ' The card preset in use has no Wave Skip card.' : ''}`)
  }
  if (kept.every(k => k.reading.boss === 100)) notes.push('Every reading shows the Boss row at 100%.')
  if (overlaps.length) {
    const same = overlaps.filter(o => !o.differ.length).map(o => o.wave)
    if (same.length) notes.push(`Where two runs recorded the same wave (${spans(same)}) they showed the same values; the later run's row is kept.`)
    for (const o of overlaps.filter(o => o.differ.length)) {
      notes.push(`Two runs recorded wave ${o.wave}: they differ only in ${o.differ.join(', ')}. The later run's row is kept.`)
    }
  }
  if (skipped.size) notes.push(`${plural(skipped.size, 'wave number')} in the range ${skipped.size === 1 ? 'was' : 'were'} never shown: TowerCollect saw the title jump over ${skipped.size === 1 ? 'it' : 'them'} (wavesSkippedBefore on the next row). ${skipped.size === 1 ? 'It is' : 'They are'} not in missingWaves.`)
  if (missing.length) {
    const reasons: string[] = []
    const of = (kind: string) => missing.filter(wave => why.get(wave) === kind)
    const between = of('between')
    if (between.length) reasons.push(`${between.length} fell between two capture runs (${spans(between)})`)
    const unseen = of('unseen')
    if (unseen.length) reasons.push(`${unseen.length} went by while TowerCollect was away from the title (wavesUnseenBefore on the next row: skipped or played unseen, which the title cannot say)`)
    const passed = of('passed')
    if (passed.length) reasons.push(`${passed.length} TowerCollect let by unread, to keep the game at its speed (wavesPassedOver on the row before)`)
    const vague = of('unclear')
    if (vague.length) reasons.push(`${vague.length} are in gaps the rows' counts do not wholly account for (${unclear.join('; ')}), whose other waves were shown and not recorded, and which waves those were is not known`)
    for (const [key, text] of Object.entries(LEFT_OUT)) {
      const waves = of(key)
      if (waves.length) reasons.push(`${waves.length} ${waves.length === 1 ? 'was' : 'were'} read and left out because ${text} (${spans(waves)})`)
    }
    const other = missing.filter(wave => !why.has(wave))
    if (other.length) reasons.push(`${other.length} for no reason the runs record (${spans(other)})`)
    notes.push(`${plural(missing.length, 'wave')} ${missing.length === 1 ? 'has' : 'have'} no reading: ${reasons.join('; ')}. The list is in missingWaves.`)
  }

  const description = battle.tournament
    ? `In-game Wave Info panel readings from one Tier ${tierLabel} tournament battle, waves ${first} to ${last}: ${kept.length} readings${usualStep > 1 ? `, most of them ${usualStep} waves apart` : ', one per wave'}. Every value is what the panel displayed; nothing is derived.`
    : `In-game Wave Info panel readings from one Tier ${battle.tier} campaign run, waves ${first} to ${last}, one reading per wave${skipped.size ? ' the game showed' : ''}. Every value is what the panel displayed; nothing is derived.`

  const panel: Json = { description, provenance, account, perks: { note: perksNote(battle, checks) } }
  if (battle.tournament) panel.heat = heatOf(battle)
  Object.assign(panel, { notes, mass, missingWaves: missing, readings: kept.map(k => k.reading) })

  // The companion: STATS counts
  const counted = countsOf(battle, keptByWave)
  const left = counted.left
  const leftText = [
    left.stop ? `${plural(left.stop, 'row')} written when a capture stopped (the last of a run, whose wave had not ended)` : '',
    left.notAtEnd ? `${plural(left.notAtEnd, 'row')} without a count read as the wave ended (statsAt)` : '',
    left.notComplete ? `${plural(left.notComplete, 'row')} whose count TowerCollect did not find complete (stats.csv)` : '',
    left.abbreviated ? `${plural(left.abbreviated, 'row')} with a type row the game abbreviated` : '',
  ].filter(Boolean)
  const lookSeconds = [...new Set(battle.parts.map(part => part.run.info.lookSeconds))].filter(v => v != null)
  const countNotes = [
    `total and byType are the battle's running counts on the STATS tab: Total Enemies and the twelve type rows, under the game's names. Each is the last count read before the wave's title turned, so it includes the wave's own enemies and is short of the wave's end by up to one look${lookSeconds.length === 1 ? ` (${lookSeconds[0]} s)` : ''}. total can be more than the twelve rows together: by ${counted.untyped} at most here.`,
    'gain is the change from the row before: given only where that row is the wave before, or every wave between was skipped (wavesSkippedBefore); otherwise null, as it is for a row with wavesPassedOver.',
    'wavesSkippedBefore and wavesUnseenBefore are TowerCollect\'s: wave numbers it saw the title jump over to reach this wave, and wave numbers that went by while it was away from the title (skipped or played unseen). spawnRate is the panel\'s for the wave (null where that reading was left out); waveSeconds is how long the wave\'s title showed, less any pause the tool made. wavesPassedOver, on a row that has it, is how many waves after its own TowerCollect let by unread: the row\'s total, byType and waveSeconds cover them too.',
  ]
  if (leftText.length) countNotes.push(`Left out: ${leftText.join('; ')}.`)

  return {
    battle,
    panel,
    counts: { description: '', provenance: { ...provenance, source: 'Screenshots of the game\'s STATS tab (Total Enemies section), read by TowerCollect, each count kept only when its type rows add up to Total Enemies' }, notes: countNotes, waves: counted.waves },
    first,
    last,
    readings: kept.length,
    missing: missing.length,
    leftOut: leftOut.length,
    countRows: counted.waves.length,
    gains: counted.waves.filter(w => w.gain).length,
    met: firstMet(battle),
    key: battleKey(battle),
  }
}

/**
 * When the battle was first met, to the second: the run's name when it is the first battle of
 * the run that first met it, else its first row's time (a later battle of a run, under
 * --auto-restart, is not named by the run, nor by its date alone).
 */
function firstMet(battle: Battle): string {
  const start = battle.parts[0]!
  const runFirst = start.run.rows.find(row => typeof row.battle === 'number')?.battle
  return start.battle === runFirst || runFirst == null ? start.run.name : start.rows[0]!.capturedAt.slice(0, 19)
}

/**
 * The battle's name across handoffs: its first run, and the battle number where that run has
 * more than one. It is how the panel's provenance begins ("TowerCollect run <key> (tool commit…"),
 * so a fixture written before the handoff manifest existed is still known by it.
 */
function battleKey(battle: Battle): string {
  const start = battle.parts[0]!
  return `${start.run.name}${start.run.rows.some(r => r.battle !== start.battle) ? ` battle ${start.battle}` : ''}`
}

/**
 * The tag each battle already in the SDK was written under (null for the plain name), by its key:
 * from the handoff manifest, else from the provenance of the panel fixtures TowerCollect wrote.
 */
function knownTags(folder: string): Map<string, string | null> {
  const known = new Map<string, string | null>()
  if (!existsSync(folder)) return known
  for (const file of readdirSync(folder)) {
    const match = /^wave-info-panel-(?:tournament-)?t\d+-readings(?:-(.+))?\.fixtures\.json$/.exec(file)
    if (!match) continue
    const runs = String((JSON.parse(readFileSync(path.join(folder, file), 'utf8')) as Json).provenance?.runs ?? '')
    const key = /^TowerCollect runs? (\S+(?: battle \d+)?) \(/.exec(runs)?.[1]
    if (key && !known.has(key)) known.set(key, match[1] ?? null)
  }
  const manifest = path.join(folder, MANIFEST)
  if (existsSync(manifest)) {
    for (const entry of (JSON.parse(readFileSync(manifest, 'utf8')) as Json).battles ?? []) known.set(entry.key, entry.tag ?? null)
  }
  return known
}

// ---- Naming and writing

const built = battles.map(build)
const names = new Map<Built, { panel: string, counts: string }>()
const nameFor = (b: Built, label: string | null) => {
  const tag = label ? `-${label}` : ''
  return {
    panel: `wave-info-panel-${b.battle.tournament ? 'tournament-' : ''}t${b.battle.tier}-readings${tag}.fixtures.json`,
    counts: `enemy-counts-t${b.battle.tier}${b.battle.tournament ? '-tournament' : ''}${tag}.fixtures.json`,
  }
}
const known = sdk ? knownTags(sdk) : new Map<string, string | null>()
const tags = new Map<Built, string | null>()
// A battle the SDK already has keeps its name, so a second handoff updates it rather than adding it again.
for (const b of built) if (known.has(b.key)) tags.set(b, known.get(b.key)!)
for (const kind of new Set(built.map(b => `${b.battle.tournament}:${b.battle.tier}`))) {
  const group = built.filter(b => `${b.battle.tournament}:${b.battle.tier}` === kind && !tags.has(b))
    .sort((a, b) => b.readings - a.readings || (b.last - b.first) - (a.last - a.first))
  const plainTaken = built.some(b => tags.get(b) === null && `${b.battle.tournament}:${b.battle.tier}` === kind)
  // The others are named by when each was first met.
  group.forEach((b, i) => tags.set(b, i === 0 && !plainTaken && !(sdk && existsSync(path.join(sdk, nameFor(b, null).panel))) ? null : b.met))
}
for (const b of built) names.set(b, nameFor(b, tags.get(b)!))

mkdirSync(out, { recursive: true })
const handoff: Json[] = []
for (const b of built) {
  const name = names.get(b)!
  b.counts.description = `Enemy counts from the game's STATS tab for the battle in ${name.panel}: the running count of each enemy type as each wave ended, and what the wave added. Every count is what the tab displayed.`
  const kind = `tier ${b.battle.tier}${b.battle.tournament ? ' tournament' : ''}`
  writeFileSync(path.join(out, name.panel), `${serialize(b.panel)}\n`)
  process.stdout.write(`${path.join(out, name.panel)}: ${kind}, waves ${b.first} to ${b.last}, ${b.readings} readings, ${b.missing} missing${b.leftOut ? `, ${b.leftOut} left out` : ''}\n`)
  writeFileSync(path.join(out, name.counts), `${serialize(b.counts)}\n`)
  const waves = b.counts.waves as Json[]
  const span = waves.length ? `waves ${waves[0]!.wave} to ${waves.at(-1)!.wave}` : 'no waves'
  process.stdout.write(`${path.join(out, name.counts)}: ${kind}, ${span}, ${b.countRows} counts, ${b.gains} with a gain\n`)
  const files: Record<string, string> = { 'wave-info-panel': name.panel, 'enemy-counts': name.counts }
  if (!panelOnly) {
    const tag = tags.get(b)!
    const label = `the battle in ${name.panel}`
    for (const [extra, fixture] of extraFixtures(b.battle.parts, b.panel.provenance, label, { sweepEvery })) {
      const file = extraFixtureName(extra, b.battle.tier, b.battle.tournament, tag)
      files[extra] = file
      writeFileSync(path.join(out, file), `${serialize(fixture)}\n`)
      const rows = fixture[EXTRA_ROW_ARRAYS[extra as ExtraKind]] as Json[]
      process.stdout.write(`${path.join(out, file)}: ${kind}, ${rows.length} ${EXTRA_ROW_ARRAYS[extra as ExtraKind]}\n`)
    }
  }
  handoff.push({
    key: b.key,
    tag: tags.get(b),
    tier: b.battle.tier,
    tournament: b.battle.tournament,
    waves: [b.first, b.last],
    gameBuild: b.panel.provenance.gameBuild,
    toolCommits: [...new Set(b.battle.parts.map(part => part.run.info.commit ?? null))],
    runs: [...new Set(b.battle.parts.map(part => part.run.name))],
    files,
  })
}
// What sdk-handoff.ts reads: each battle written, by the key that names it across handoffs.
writeFileSync(path.join(out, 'handoff.json'), `${JSON.stringify({ kinds: ['wave-info-panel', 'enemy-counts', ...(panelOnly ? [] : EXTRA_KINDS)], battles: handoff }, null, 2)}\n`)
