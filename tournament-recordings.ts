/**
 * Writes the tournaments recorded under `out/` as one file for TheTowerSDK's tournament planner:
 *
 *   pnpm tournament-recordings                        # every run, to out/tournament-recordings.json
 *   pnpm tournament-recordings out/<run>… --out <file>
 *
 * A finished run in the game's own record says only where it ended. The planner fits its hit curve to
 * the damage thrown at the tower wave by wave, which only a recording has (tried 2026-12-20 on nine
 * runs: tournaments left out of the fit were missed by 3.2% where they had been missed by 7.2%).
 *
 * One entry a battle that was seen to end: when, on what wave, the conditions its heat named, and of
 * each film of the STATS list the running totals the planner reads. A film with a figure that does not
 * read as a number is left out, not guessed. Nothing of the account goes in. The file is read by
 * `planTournamentWaveFromSave` (`recordings`) and the SDK's `tournament_wave_plan` (`recordingsPath`).
 * It only reads finished lines of the run's files, so it can be run while a capture goes on.
 */
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { runFile } from './run-battles.ts'

type Json = Record<string, any>

const here = path.dirname(fileURLToPath(import.meta.url))
const SUFFIX: Record<string, number> = { K: 1e3, M: 1e6, B: 1e9, T: 1e12, q: 1e15, Q: 1e18, s: 1e21, S: 1e24 }

const args = process.argv.slice(2)
const runDirs: string[] = []
let out = path.join(here, 'out', 'tournament-recordings.json')
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--out' && args[i + 1]) out = path.resolve(args[++i]!)
  else if (args[i]!.startsWith('--')) {
    process.stderr.write('usage: tournament-recordings.ts [<run>…] [--out <file>]\n')
    process.exit(1)
  }
  else runDirs.push(path.resolve(args[i]!))
}
if (!runDirs.length) {
  const all = path.join(here, 'out')
  for (const name of existsSync(all) ? readdirSync(all).sort() : []) {
    if (/^\d{4}-\d{2}-\d{2}T/.test(name)) runDirs.push(path.join(all, name))
  }
}

/** The lines of a file as objects. The last one may still be being written, and is passed over. */
function lines(file: string): Json[] {
  if (!existsSync(file)) return []
  return readFileSync(file, 'utf8').split('\n').flatMap((line) => {
    try { return line ? [JSON.parse(line) as Json] : [] } catch { return [] }
  })
}

/** A figure as the game writes it ("1.61T", "9,701", "0"), or null. */
function figure(text: unknown): number | null {
  const match = typeof text === 'string' ? /^\$?([\d,]+(?:\.\d+)?)([A-Za-z]?)$/.exec(text.trim()) : null
  if (!match) return null
  const unit = match[2] ? SUFFIX[match[2]] : 1
  return unit ? Number(match[1]!.replace(/,/g, '')) * unit : null
}

const titleWave = (title: unknown) => {
  const match = typeof title === 'string' ? /Wave(\d+)/.exec(title) : null
  return match ? Number(match[1]) : null
}

/** A stamp ("2026-12-18T19-54-47-231") in the zone the run was started in, as a UTC time. */
function utc(stamp: string, zone: string): string | null {
  const match = /^(\d{4}-\d{2}-\d{2})T(\d{2})-(\d{2})-(\d{2})/.exec(stamp)
  const time = match ? Date.parse(`${match[1]}T${match[2]}:${match[3]}:${match[4]}${zone}`) : Number.NaN
  return Number.isNaN(time) ? null : new Date(time).toISOString()
}

const recordings: Json[] = []
for (const dir of runDirs) {
  const events = lines(runFile(dir, 'events.jsonl'))
  const ends = events.filter(event => event.kind === 'battleEnded' && event.tournament)
  if (!ends.length) continue
  const run = path.basename(dir)
  const startedAt = existsSync(path.join(dir, 'run.json')) ? String(JSON.parse(readFileSync(path.join(dir, 'run.json'), 'utf8')).startedAt ?? '') : ''
  const zone = /(Z|[+-]\d{2}:\d{2})$/.exec(startedAt)?.[1]
  if (!zone) { process.stderr.write(`${run}: run.json does not say its time zone: left out\n`); continue }
  const films = lines(runFile(dir, 'stats-sections.jsonl'))
  for (const end of ends) {
    const endedAt = utc(String(end.at), zone)
    if (!endedAt || !(end.wave > 0)) continue
    let asides = 0
    const waves = films.filter(film => film.battle === end.battle).flatMap((film) => {
      const wave = titleWave(film.title)
      const s = film.sections ?? {}
      const enemies = figure(s['Total Enemies']?.['Total Enemies'])
      const damageTaken = figure(s['Damage Taken']?.Tower)
      const damageBlocked = figure(s['Damage Blocked']?.['Defense %'])
      if (wave == null || enemies == null || damageTaken == null || damageBlocked == null) { asides++; return [] }
      const saveUsed = (figure(s.Counts?.['Second Wind']) ?? 0) > 0 || (figure(s.Counts?.['Demon Mode']) ?? 0) > 0
      return [{ wave, enemies, damageTaken, damageBlocked, ...(saveUsed ? { saveUsed } : {}) }]
    })
    const conditions = [...new Set(events
      .filter(event => event.kind === 'tournamentHeat' && event.battle === end.battle)
      .flatMap(event => (event.heat ?? []).map((row: Json) => String(row.name))))]
    if (!waves.length) { process.stderr.write(`${run}: battle ${end.battle} has no film that reads whole: left out\n`); continue }
    recordings.push({ run, endedAt, endWave: end.wave, league: end.league ?? null, ...(conditions.length ? { conditions } : {}), waves })
    process.stdout.write(`${run}: ${end.league ?? 'tournament'} to wave ${end.wave}, ${waves.length} waves${asides ? ` (${asides} films did not read whole)` : ''}${conditions.length ? `, ${conditions.join(', ')}` : ', no conditions read'}\n`)
  }
}
recordings.sort((a, b) => a.endedAt.localeCompare(b.endedAt))
writeFileSync(out, `${JSON.stringify({ schema: 1, tool: 'towercollect', recordings }, null, 1)}\n`)
process.stdout.write(`${recordings.length} recorded tournament runs in ${out}\n`)
