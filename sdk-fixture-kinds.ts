/**
 * The fixture kinds sdk-fixtures.ts writes beside the Wave Info panel and the STATS counts, one
 * file of each per battle, from what a run already records:
 *
 * | Kind             | From                                          | Rows        |
 * |------------------|-----------------------------------------------|-------------|
 * | `tower-stats`    | `towerStats` events (the upgrade cards)        | `snapshots` |
 * | `coin-bonuses`   | `coinBonuses` events (All Coins Bonuses)       | `reads`     |
 * | `upgrade-info`   | `upgradeInfo` events (an upgrade's info pop-up) | `reads`     |
 * | `stats-sweeps`   | `stats-sections.jsonl` (every STATS section)   | `sweeps`    |
 * | `survival-rows`  | the `survival` of each wave's row              | `waves`     |
 * | `round-stats`    | `roundStats` and `battleEnded` events          | `reports`   |
 * | `perk-reads`     | `perks` events (the battle's list of perks)    | `reads`     |
 * | `game-clock`     | `gameExport` events (the game's own export)    | `reads`     |
 *
 * As with the panel, every value is the game's text as TowerCollect read it. Nothing is parsed
 * into a number or a unit, and nothing is computed: the SDK's tests decide what a value means.
 * A kind the battle has no rows of is not written.
 */
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { runFile } from './run-battles.ts'

type Json = Record<string, any>

/** One battle in one run, as sdk-fixtures.ts holds it. */
export interface KindPart {
  run: { dir: string, name: string }
  battle: number
  rows: Json[]
  events: Json[]
}

export interface KindOptions {
  /** Keep a STATS sweep only at waves divisible by this, and the battle's last. */
  sweepEvery: number
}

/** The manifest the handoff keeps in the SDK's `fixtures/mechanics` (sdk-handoff.ts). */
export const MANIFEST = 'towercollect-fixtures.manifest.json'

/** The fixture kinds, in the order they are written. */
export const EXTRA_KINDS = ['tower-stats', 'coin-bonuses', 'upgrade-info', 'stats-sweeps', 'survival-rows', 'round-stats', 'perk-reads', 'game-clock'] as const
export type ExtraKind = typeof EXTRA_KINDS[number]

/** The array of each kind written one row to a line. */
export const EXTRA_ROW_ARRAYS: Record<ExtraKind, string> = {
  'tower-stats': 'snapshots',
  'coin-bonuses': 'reads',
  'upgrade-info': 'reads',
  'stats-sweeps': 'sweeps',
  'survival-rows': 'waves',
  'round-stats': 'reports',
  'perk-reads': 'reads',
  'game-clock': 'reads',
}

const SOURCES: Record<ExtraKind, string> = {
  'tower-stats': 'The value each in-run upgrade card writes above its price, with its level, read by TowerCollect on the upgrade panel (towerStats)',
  'coin-bonuses': 'The coin multiplier beside the Tier / Wave tile and the All Coins Bonuses pop-up it opens, read by TowerCollect (coinBonuses)',
  'upgrade-info': 'An in-run upgrade\'s info pop-up (level, max level and OTHER DETAILS), read by TowerCollect (upgradeInfo)',
  'stats-sweeps': 'Every section of the game\'s STATS tab, read by TowerCollect in one sweep (stats-sections.jsonl)',
  'survival-rows': 'The STATS tab\'s Damage Taken, Bonus Health Gained, Health Regenerated and Damage Blocked rows, read by TowerCollect as each wave ended (survival)',
  'round-stats': 'The ROUND STATS screen at the battle\'s end, read by TowerCollect (roundStats), with the end box\'s wave and Killed By (battleEnded)',
  'perk-reads': 'The battle\'s list of perks, read by TowerCollect from the Perks pop-up (perks)',
  'game-clock': 'The game\'s own export file as it was rewritten through the battle, read by TowerCollect (gameExport): its battle clocks and counters',
}

/** What a fixture of each kind holds, for its description. */
const SUBJECTS: Record<ExtraKind, string> = {
  'tower-stats': 'The in-run upgrade cards\' values and levels',
  'coin-bonuses': 'The coin multiplier and the All Coins Bonuses pop-up',
  'upgrade-info': 'In-run upgrade info pop-ups',
  'stats-sweeps': 'Every section of the STATS tab',
  'survival-rows': 'The STATS tab\'s damage and healing rows at each wave\'s end',
  'round-stats': 'The ROUND STATS screen at the battle\'s end',
  'perk-reads': 'The battle\'s list of perks',
  'game-clock': 'The game\'s export, as it was rewritten through the battle',
}

/** "Tier14-Wave36" → 36. */
function titleWave(title: unknown): number | null {
  const match = /Wave(\d+)/.exec(String(title ?? ''))
  return match ? Number(match[1]) : null
}

const of = (parts: KindPart[], kind: string) => parts.flatMap(part => part.events.filter(event => event.kind === kind))

/** Drops the keys whose value is undefined, so a row lists only what was read. */
function defined(object: Json): Json {
  return Object.fromEntries(Object.entries(object).filter(([, value]) => value !== undefined))
}

// ---- Each kind

function towerStats(parts: KindPart[]) {
  const snapshots = of(parts, 'towerStats').map((event) => {
    const wave = event.wave ?? titleWave(event.title)
    const stats = Object.fromEntries(Object.entries(event.stats as Json).sort(([a], [b]) => a.localeCompare(b)).map(([name, stat]) => [name, defined({
      value: stat.value,
      level: stat.level ?? null,
      levelBy: stat.levelBy,
      maxed: stat.maxed === true ? true : undefined,
      // A card read on an earlier wave of the same pass says so.
      wave: stat.wave != null && stat.wave !== wave ? stat.wave : undefined,
    })]))
    return defined({ wave, why: event.why, stats })
  })
  const full = snapshots.filter(snapshot => Object.keys(snapshot.stats).length >= 40).length
  return {
    rows: snapshots,
    notes: [
      'value is the card\'s text as the game writes it above the price (a unit or an x is part of the text). level is the in-run level, null where TowerCollect could not tell it; levelBy says how it knew it: "max" from the card\'s MAX, "price" from its price against the in-run price table, absent where the panel showed it.',
      `A snapshot lists the cards one look of the panel passed: a set-up pass reads every card, a visit only the ones it scrolled by. ${full} of the ${snapshots.length} snapshots hold 40 cards or more.`,
      'wave on a card is given only where it was read on an earlier wave than its snapshot\'s.',
    ],
  }
}

function coinBonuses(parts: KindPart[]) {
  const reads = of(parts, 'coinBonuses').map(event => defined({
    wave: event.wave ?? titleWave(event.title),
    multiplier: event.multiplier,
    opened: event.opened,
    total: event.total,
    rows: event.rows,
  }))
  return {
    rows: reads,
    notes: [
      'multiplier is the "xN" left of the Tier / Wave tile; total and rows are the All Coins Bonuses pop-up it opens, each row as written ("Inactive" where the game says so).',
    ],
  }
}

function upgradeInfo(parts: KindPart[]) {
  const events = of(parts, 'upgradeInfo')
  const descriptions: Json = {}
  // A level above the pop-up's own Max Level was misread; the read is left out.
  const misread = events.filter(event => event.level != null && event.maxLevel != null && event.level > event.maxLevel)
  const reads = events.filter(event => !misread.includes(event)).map((event) => {
    const stat = event.stat ?? event.name
    if (event.description && !descriptions[stat]) descriptions[stat] = event.description
    return defined({
      wave: event.wave ?? titleWave(event.title),
      stat,
      why: event.why,
      level: event.level,
      maxLevel: event.maxLevel,
      details: event.details,
    })
  })
  return {
    rows: reads,
    extra: { descriptions },
    notes: [
      'level and maxLevel are the pop-up\'s Current and Max Level. details are its OTHER DETAILS rows as written, such as "Bonus from Death Wave". why is "survey" for a read on TowerCollect\'s schedule and "before buying" for one at a buy.',
      'descriptions holds each upgrade\'s description text once.',
      ...(misread.length ? [`${misread.length === 1 ? 'One read is' : `${misread.length} reads are`} left out because the level read was above the pop-up's Max Level (${misread.map(event => `${event.stat ?? event.name} ${event.level} of ${event.maxLevel} at wave ${event.wave}`).join('; ')}).`] : []),
    ],
  }
}

function statsSweeps(parts: KindPart[], options: KindOptions) {
  const all: Json[] = []
  for (const part of parts) {
    const file = runFile(part.run.dir, 'stats-sections.jsonl')
    if (!existsSync(file) || !part.rows.length) continue
    // A run before TowerCollect 9c73688 wrote battle 1 on every line of a battle it did not
    // start, so a sweep is the part's only when it was taken while the part's rows were.
    const from = String(part.rows[0]!.capturedAt)
    const to = String(part.rows.at(-1)!.capturedAt)
    for (const line of readFileSync(file, 'utf8').split('\n')) {
      if (!line.trim()) continue
      const sweep = JSON.parse(line) as Json
      if (sweep.battle !== part.battle || !sweep.sections || String(sweep.at) < from || String(sweep.at) > to) continue
      all.push(sweep)
    }
  }
  const lastWave = Math.max(...all.map(sweep => sweep.sweepWave ?? titleWave(sweep.title) ?? 0))
  const seen = new Set<number>()
  const sweeps: Json[] = []
  for (const sweep of all) {
    const wave = sweep.sweepWave ?? titleWave(sweep.title)
    if (wave == null || seen.has(wave) || wave < Math.max(0, ...seen)) continue
    if (wave % options.sweepEvery !== 0 && wave !== lastWave && wave !== 1) continue
    seen.add(wave)
    sweeps.push(defined({ wave, sections: sweep.sections }))
  }
  return {
    rows: sweeps,
    notes: [
      `sections is every STATS section as one sweep read it, each row the game's text. Of the ${all.length} sweeps of the battle, one is kept at wave 1, at each wave divisible by ${options.sweepEvery} and at the battle's last swept wave (${lastWave}), the first sweep of each wave where there were more.`,
      'Coins Per Hour and Cells Per Hour read "NaN" where the game wrote that, before any time had passed.',
    ],
  }
}

function survivalRows(parts: KindPart[]) {
  let leftOut = 0
  const waves: Json[] = []
  let before = -Infinity
  for (const part of parts) {
    for (const row of part.rows) {
      if (!row.survival) continue
      if (row.survivalComplete === false) { leftOut++; continue }
      if (row.panelWave <= before) continue
      before = row.panelWave
      waves.push({ wave: row.panelWave, rows: row.survival })
    }
  }
  return {
    rows: waves,
    notes: [
      'rows are the running totals of the four sections, under "Section/Row" as the game names them, read as the wave ended. A wave a run did not read them on has no entry.',
      ...(leftOut ? [`${leftOut} reads TowerCollect did not find complete are left out.`] : []),
    ],
  }
}

function roundStats(parts: KindPart[]) {
  const ended = of(parts, 'battleEnded')
  const reports = of(parts, 'roundStats').map((event) => {
    const end = ended.find(e => e.battle === event.battle) ?? {}
    return defined({ wave: end.wave ?? null, killedBy: end.killedBy, endedBy: end.by, sections: event.sections })
  })
  return {
    rows: reports,
    notes: ['sections is the ROUND STATS screen as read at the battle\'s end, each row the game\'s text; wave, killedBy and endedBy are the end box\'s.'],
  }
}

function perkReads(parts: KindPart[]) {
  const reads = of(parts, 'perks').map(event => defined({
    wave: event.wave ?? titleWave(event.title),
    autoPick: event.autoPick,
    where: event.where,
    active: event.active,
    new: event.new,
    carried: event.carried,
  }))
  return {
    rows: reads,
    notes: [
      'active is the list of perks as read; new is the perks it lists that the read before did not. raw is the perk\'s text as the game wrote it, perk the SDK\'s name TowerCollect matched it to (with the base value), pool its pool. carried names the perks of active the read did not see, kept from the read before (since 2026-12-22).',
    ],
  }
}

function gameClock(parts: KindPart[]) {
  const reads = of(parts, 'gameExport').map(event => defined({
    wave: event.wave,
    writtenAt: event.writtenAt,
    gameplayTime: event.gameplayTime,
    realTime: event.realTime,
    wavesSkipped: event.wavesSkipped,
    attackFree: event.attackFree,
    defenseFree: event.defenseFree,
    utilityFree: event.utilityFree,
    gameVersion: event.gameVersion,
  }))
  return {
    rows: reads,
    notes: [
      'Each read is one rewrite of the game\'s export during the battle: writtenAt is when the file was written (the Mac\'s local time), gameplayTime and realTime the battle\'s two clocks in seconds, wavesSkipped and the free upgrades the battle\'s counters, as the export stores them.',
    ],
  }
}

const BUILDERS: Record<ExtraKind, (parts: KindPart[], options: KindOptions) => { rows: Json[], notes: string[], extra?: Json }> = {
  'tower-stats': towerStats,
  'coin-bonuses': coinBonuses,
  'upgrade-info': upgradeInfo,
  'stats-sweeps': statsSweeps,
  'survival-rows': survivalRows,
  'round-stats': roundStats,
  'perk-reads': perkReads,
  'game-clock': gameClock,
}

/**
 * Every extra kind the battle has rows of, each a fixture: a description, the panel's provenance
 * with this kind's source, notes, and its rows.
 */
export function extraFixtures(parts: KindPart[], provenance: Json, label: string, options: KindOptions): Map<ExtraKind, Json> {
  const fixtures = new Map<ExtraKind, Json>()
  for (const kind of EXTRA_KINDS) {
    const { rows, notes, extra } = BUILDERS[kind](parts, options)
    if (!rows.length) continue
    const waves = rows.map(row => row.wave).filter((wave): wave is number => typeof wave === 'number')
    const span = waves.length ? `, waves ${Math.min(...waves)} to ${Math.max(...waves)}` : ''
    fixtures.set(kind, {
      description: `${SUBJECTS[kind]}, from ${label}${span}: ${rows.length} ${rows.length === 1 ? EXTRA_ROW_ARRAYS[kind].replace(/s$/, '') : EXTRA_ROW_ARRAYS[kind]}. Every value is what the game showed.`,
      provenance: { ...provenance, source: SOURCES[kind] },
      notes,
      ...extra,
      [EXTRA_ROW_ARRAYS[kind]]: rows,
    })
  }
  return fixtures
}

/** The fixture's file name: `<kind>-t<tier>[-tournament][-<tag>].fixtures.json`, as enemy-counts. */
export function extraFixtureName(kind: ExtraKind, tier: number, tournament: boolean, tag: string | null): string {
  return `${kind}-t${tier}${tournament ? '-tournament' : ''}${tag ? `-${tag}` : ''}.fixtures.json`
}
