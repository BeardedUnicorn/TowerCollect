/**
 * Which battle of a run each event of `events.jsonl` is of, for `sdk-fixtures.ts` and
 * `sdk-check.ts`.
 *
 * A row of `readings.jsonl` says its battle by its own count: a wave lower than the row before is
 * a new battle's. An event says the driver's count. Before commit 9c73688 the driver counted only
 * a battle it started itself (RETRY clicked by `--auto-restart`), so a battle started outside the
 * tool went on as the one before in every event, every sweep and every export copy's name (run
 * 2026-12-05T23-51-42: 8,003 events said battle 1, its readings 1 and 2).
 *
 * When some battle of the readings is named by no event, the events are put in battles by time:
 * battle k from the earlier of its first row and the first event after battle k−1's last row
 * whose title is at or below the wave of battle k's first row (the new battle's first sweep is
 * made before its first row is taken). Otherwise the events are left as written.
 */

import { existsSync } from 'node:fs'
import path from 'node:path'

/**
 * A run's record file as the checks should read it: `<name>.mended.jsonl` when `./capture --mend`
 * has written one beside it, else the file as captured. A mended file holds every line of the
 * original, the figures the witnesses settle put right (docs/development.md, "Mending a finished run").
 */
export function runFile(dir: string, name: 'readings.jsonl' | 'events.jsonl' | 'stats-sections.jsonl'): string {
  const mended = path.join(dir, name.replace(/\.jsonl$/, '.mended.jsonl'))
  return existsSync(mended) ? mended : path.join(dir, name)
}

/** A row as far as its battle goes. */
export interface BattleRow { battle?: number, panelWave: number, capturedAt: string }

/** Where a battle was taken to begin, when the events were put in battles by time. */
export interface BattleStart {
  battle: number
  /** The stamp it begins at ("2026-12-06T03-43-16-046"). */
  from: string
  /** The event it begins at, when one came before the battle's first row. */
  event?: { kind: string, title: string }
  /** The battle before: its last row's wave and stamp. */
  before: { battle: number, wave: number, at: string }
  /** The battle's first row's wave. */
  firstWave: number
}

/** A run's stamp ("2026-12-06T03-43-18", "2026-12-06T03-43-16-046") as a number to order by. */
export function stampOrder(stamp: unknown): number {
  const match = typeof stamp === 'string' ? /^(\d{4})-(\d{2})-(\d{2})T(\d{2})-(\d{2})-(\d{2})(?:-(\d{1,3}))?$/.exec(stamp) : null
  if (!match) return Number.NaN
  const [, y, mo, d, h, mi, s, ms] = match
  return Date.UTC(+y!, +mo! - 1, +d!, +h!, +mi!, +s!, ms ? +ms.padEnd(3, '0') : 0)
}

const titleWave = (title: unknown) => {
  const match = typeof title === 'string' ? /Wave(\d+)/.exec(title) : null
  return match ? Number(match[1]) : null
}

/**
 * The events with the battle each is of. `starts` is null when they were left as written, else
 * where each battle after the first was taken to begin.
 */
export function eventBattles<E extends Record<string, unknown>>(rows: BattleRow[], events: E[]): { events: E[], starts: BattleStart[] | null } {
  const counted = rows.filter(row => typeof row.battle === 'number')
  const battles = [...new Set(counted.map(row => row.battle!))]
  const named = new Set(events.map(event => event.battle))
  if (battles.length < 2 || battles.every(battle => named.has(battle))) return { events, starts: null }

  const starts: (BattleStart & { time: number })[] = []
  for (let i = 1; i < battles.length; i++) {
    const before = counted.filter(row => row.battle === battles[i - 1])
    const last = before.at(-1)!
    const first = counted.find(row => row.battle === battles[i])!
    const from = stampOrder(last.capturedAt)
    let start = { time: stampOrder(first.capturedAt), from: first.capturedAt, event: undefined as BattleStart['event'] }
    for (const event of events) {
      const time = stampOrder(event.at)
      const wave = titleWave(event.title)
      if (!(time > from && time < start.time) || wave == null || wave > first.panelWave) continue
      start = { time, from: String(event.at), event: { kind: String(event.kind), title: String(event.title) } }
    }
    starts.push({
      battle: battles[i]!,
      from: start.from,
      time: start.time,
      ...(start.event ? { event: start.event } : {}),
      before: { battle: battles[i - 1]!, wave: last.panelWave, at: last.capturedAt },
      firstWave: first.panelWave,
    })
  }
  const battleAt = (time: number, written: unknown) => {
    if (Number.isNaN(time)) return written
    let battle = battles[0]
    for (const start of starts) if (time >= start.time) battle = start.battle
    return battle
  }
  return {
    events: events.map(event => ({ ...event, battle: battleAt(stampOrder(event.at), event.battle) })),
    starts: starts.map(({ time: _, ...start }) => start),
  }
}

/** What was done, as a sentence, for a fixture's provenance and the scripts' output. */
export function battlesSentence(run: string, commit: unknown, written: number[], starts: BattleStart[]): string {
  const wrote = written.length === 1 ? `wrote battle ${written[0]} on every event` : `named only battles ${written.join(', ')} on the events`
  const each = starts.map(start => {
    const at = start.from.slice(0, 19)
    const last = `battle ${start.before.battle}'s last reading, wave ${start.before.wave} at ${start.before.at.slice(0, 19)}`
    const why = start.event
      ? `a ${start.event.kind} titled ${start.event.title}, the first event at or below wave ${start.firstWave} after ${last}`
      : `its first reading; ${last}`
    return `battle ${start.battle}'s from ${at} (${why})`
  })
  return `TowerCollect${commit ? ` commit ${String(commit)}` : ''} ${wrote} of run ${run}, though its readings have ${starts.length + 1} battles: before commit 9c73688 a battle the tool did not start went on as the one before. Its events are put in battles here by time: ${each.join('; ')}.`
}
