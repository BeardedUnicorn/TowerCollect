/**
 * Hands TowerCollect's runs to TheTowerSDK as fixtures, the same way every time:
 *
 *   pnpm sdk-handoff --sdk-repo ../TheTowerSDK            # what would change, nothing written
 *   pnpm sdk-handoff --sdk-repo ../TheTowerSDK --apply    # add the new files
 *   pnpm sdk-handoff --sdk-repo ../TheTowerSDK --apply --update   # and replace the ones that differ
 *
 * With no runs named it takes every run under `out/`, so a battle that carries on over several
 * runs is joined as sdk-fixtures.ts joins it. It writes every fixture kind into a staging folder
 * (`out/sdk-handoff`, emptied first), compares each file with the one of the same name in the
 * SDK's `fixtures/mechanics`, and says which are new, the same, or different. A file that differs
 * is only replaced with `--update`, because the SDK's tests pin row counts and values of the ones
 * they read: the plan names those tests.
 *
 * What it applies is listed in `fixtures/mechanics/towercollect-fixtures.manifest.json`: each
 * battle by its key (its first run, and battle number), with its tag and its files. The next
 * handoff names a battle already there as it was named before, so it updates the files rather
 * than adding a second copy; the SDK's `towercollect-fixtures` test checks every file the
 * manifest lists.
 *
 *   options: [<run>…] --sdk-repo <folder> [--apply] [--update] [--out <folder>]
 *            [--sweep-every <waves>] [--min-waves <waves>]
 *
 * TheTowerSDK is public, so a file is handed over trimmed: its description, provenance and notes,
 * a `trimmed` summary (how many rows, which waves), and of its rows only the fields the SDK's
 * tests declared they read, in the manifest's `keep`:
 *
 *   "keep": { "game-clock": ["gameplayTime", "realTime"], "upgrade-info": ["stat", "details"] }
 *
 * `wave` is always kept with a field; a kind `keep` does not name hands over no rows. A dotted
 * path keeps one part of a row (`sections.Damage`). The full files stay in the staging folder on
 * this machine. A file already in the SDK that one of its tests names is left as it is.
 *
 * `--min-waves` leaves out a battle whose panel readings span fewer waves (default 10, so a battle
 * the capture met for a wave or two is not handed off).
 */
import { spawnSync } from 'node:child_process'
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { EXTRA_ROW_ARRAYS, MANIFEST } from './sdk-fixture-kinds.ts'

type Json = Record<string, any>

const here = path.dirname(fileURLToPath(import.meta.url))

// ---- Arguments

const args = process.argv.slice(2)
const runDirs: string[] = []
let repo: string | undefined
let staging = path.join(here, 'out', 'sdk-handoff')
let apply = false
let update = false
let minWaves = 10
const passOn: string[] = []
for (let i = 0; i < args.length; i++) {
  const arg = args[i]!
  if (arg === '--sdk-repo') repo = args[++i]
  else if (arg === '--out') staging = path.resolve(args[++i]!)
  else if (arg === '--apply') apply = true
  else if (arg === '--update') update = true
  else if (arg === '--min-waves') minWaves = Number(args[++i])
  else if (arg === '--sweep-every') passOn.push(arg, args[++i]!)
  else runDirs.push(arg)
}
if (!repo || !(minWaves >= 0)) {
  process.stderr.write('usage: sdk-handoff.ts [<run>…] --sdk-repo <TheTowerSDK folder> [--apply] [--update] [--out <folder>] [--sweep-every <waves>] [--min-waves <waves>]\n')
  process.exit(1)
}
const fixtures = path.join(path.resolve(repo), 'fixtures', 'mechanics')
if (!existsSync(fixtures)) {
  process.stderr.write(`${fixtures} does not exist: --sdk-repo is the root of a TheTowerSDK checkout\n`)
  process.exit(1)
}
if (!runDirs.length) {
  const outDir = path.join(here, 'out')
  for (const name of existsSync(outDir) ? readdirSync(outDir).sort() : []) {
    const dir = path.join(outDir, name)
    if (statSync(dir).isDirectory() && existsSync(path.join(dir, 'readings.jsonl')) && existsSync(path.join(dir, 'run.json'))) runDirs.push(dir)
  }
}
if (!runDirs.length) {
  process.stderr.write('No runs: name them, or record some under out/\n')
  process.exit(1)
}

// ---- Writing every kind into the staging folder

rmSync(staging, { recursive: true, force: true })
mkdirSync(staging, { recursive: true })
const written = spawnSync(process.execPath, [path.join(here, 'node_modules', 'tsx', 'dist', 'cli.mjs'), path.join(here, 'sdk-fixtures.ts'), ...runDirs, '--out', staging, '--sdk', fixtures, ...passOn], { encoding: 'utf8' })
if (written.status !== 0) {
  process.stderr.write(written.stdout + written.stderr)
  process.stderr.write('sdk-fixtures.ts failed; nothing was handed off\n')
  process.exit(written.status ?? 1)
}
const handoff = JSON.parse(readFileSync(path.join(staging, 'handoff.json'), 'utf8')) as Json

// ---- Comparing with the SDK

/** The SDK's tests that name a file, so a changed fixture's pinned counts can be looked at. */
function testsNaming(file: string): string[] {
  const found: string[] = []
  const walk = (dir: string) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name)
      if (entry.isDirectory()) walk(full)
      else if (/\.test\.ts$/.test(entry.name) && readFileSync(full, 'utf8').includes(file)) found.push(path.relative(path.resolve(repo!), full))
    }
  }
  const tests = path.join(path.resolve(repo!), 'tests')
  if (existsSync(tests)) walk(tests)
  return found
}

// ---- Trimming

const manifestFile = path.join(fixtures, MANIFEST)
const ABOUT = 'The fixtures TowerCollect handed to this folder (its sdk-handoff.ts), by battle. key names the battle across handoffs (its first capture run, and battle number); tag is the suffix of its file names (null for the plain name). keep names, by kind, the row fields this package\'s tests read: a handoff writes only those (with wave), so a file holds a summary and no more of the player\'s runs than a test needs. tests/mechanics/towercollect-fixtures.test.ts checks every file listed.'
const read: Json = existsSync(manifestFile) ? JSON.parse(readFileSync(manifestFile, 'utf8')) as Json : {}
const manifest: Json = { about: ABOUT, keep: read.keep ?? {}, battles: read.battles ?? [] }
const keep = (manifest.keep ?? {}) as Record<string, string[]>

/** The array of rows of each kind. */
const ROWS: Record<string, string> = { 'wave-info-panel': 'readings', 'enemy-counts': 'waves', ...EXTRA_ROW_ARRAYS }

/** Copies `from`'s value at a dotted path into `to`, where it has one. */
function pick(from: Json, to: Json, dotted: string) {
  const keys = dotted.split('.')
  let source: any = from
  for (const key of keys) {
    if (source == null || typeof source !== 'object' || !(key in source)) return
    source = source[key]
  }
  let target = to
  for (const key of keys.slice(0, -1)) target = (target[key] ??= {}) as Json
  target[keys.at(-1)!] = source
}

/** The fixture as handed over: its summary, and of its rows only the fields `keep` names. */
function trim(fixture: Json, kind: string): Json {
  const rows = (fixture[ROWS[kind]!] ?? []) as Json[]
  const fields = keep[kind] ?? []
  const waves = rows.map(row => row.wave).filter((wave): wave is number => typeof wave === 'number')
  const out: Json = {
    description: fixture.description,
    provenance: fixture.provenance,
    notes: fixture.notes,
    trimmed: {
      note: `Handed over by TowerCollect's sdk-handoff with only the row fields this package's tests read (the manifest's keep for ${kind}${fields.length ? `: ${fields.join(', ')}` : ': none, so no rows'}). The full file stays with the runs.`,
      rows: rows.length,
      waves: waves.length ? [Math.min(...waves), Math.max(...waves)] : null,
      kept: fields,
    },
  }
  if (fields.length) {
    out[ROWS[kind]!] = rows.map((row) => {
      const kept: Json = {}
      for (const dotted of ['wave', ...fields]) pick(row, kept, dotted)
      return kept
    })
  }
  return out
}

/** Two-space JSON with each row on a line of its own, as the SDK's fixtures are. */
function serialize(fixture: Json, rowsKey: string): string {
  const lines = Object.entries(fixture).map(([key, value]) => key === rowsKey && Array.isArray(value)
    ? `  ${JSON.stringify(key)}: [\n${value.map(row => `    ${JSON.stringify(row)}`).join(',\n')}\n  ]`
    : `  ${JSON.stringify(key)}: ${JSON.stringify(value, null, 2).replace(/\n/g, '\n  ')}`)
  return `{\n${lines.join(',\n')}\n}\n`
}

const handing = path.join(staging, 'trimmed')
mkdirSync(handing, { recursive: true })

type Status = 'new' | 'same' | 'differs' | 'tested'
interface Planned { battle: Json, kind: string, file: string, status: Status }

const planned: Planned[] = []
const skipped: Json[] = []
for (const battle of handoff.battles as Json[]) {
  if (battle.waves[1] - battle.waves[0] + 1 < minWaves) { skipped.push(battle); continue }
  for (const [kind, file] of Object.entries(battle.files as Record<string, string>)) {
    const target = path.join(fixtures, file)
    writeFileSync(path.join(handing, file), serialize(trim(JSON.parse(readFileSync(path.join(staging, file), 'utf8')) as Json, kind), ROWS[kind]!))
    // A file a test reads is kept whole: trimming it is the test's owner's call.
    const status: Status = !existsSync(target)
      ? 'new'
      : readFileSync(target).equals(readFileSync(path.join(handing, file)))
        ? 'same'
        : testsNaming(file).length ? 'tested' : 'differs'
    planned.push({ battle, kind, file, status })
  }
}

const label = (battle: Json) => `T${battle.tier}${battle.tournament ? ' tournament' : ''} ${battle.key} (waves ${battle.waves[0]} to ${battle.waves[1]})`
const lines: string[] = [`${runDirs.length} runs, ${handoff.battles.length} battles; staged in ${staging}`]
for (const battle of handoff.battles as Json[]) {
  const mine = planned.filter(p => p.battle === battle)
  if (!mine.length) continue
  const count = (status: Status) => mine.filter(p => p.status === status).length
  lines.push(`\n${label(battle)}: ${count('new')} new, ${count('differs')} differ, ${count('same')} the same${count('tested') ? `, ${count('tested')} read by tests and left as they are` : ''}`)
  for (const p of mine.filter(p => p.status !== 'same')) {
    const tests = p.status === 'tested' ? testsNaming(p.file) : []
    lines.push(`  ${p.status === 'new' ? '+' : p.status === 'tested' ? '=' : '~'} ${p.file}${tests.length ? `  (read by ${tests.join(', ')})` : ''}`)
  }
}
if (skipped.length) lines.push(`\nLeft out by --min-waves ${minWaves}: ${skipped.map(label).join('; ')}`)
process.stdout.write(`${lines.join('\n')}\n`)

// ---- Applying

const copying = planned.filter(p => p.status === 'new' || (update && p.status === 'differs'))
if (!apply) {
  const differ = planned.filter(p => p.status === 'differs').length
  process.stdout.write(`\nNothing written. --apply adds ${planned.filter(p => p.status === 'new').length} new files${differ ? `; --apply --update also replaces ${differ} that differ` : ''}.\n`)
  process.exit(0)
}
for (const p of copying) copyFileSync(path.join(handing, p.file), path.join(fixtures, p.file))
const now = new Date().toISOString()
for (const battle of handoff.battles as Json[]) {
  // Every file of the battle now in the SDK, including one that differs and was kept as it was.
  const mine = planned.filter(p => p.battle === battle && existsSync(path.join(fixtures, p.file)))
  if (!mine.length) continue
  const before = (manifest.battles as Json[]).find(entry => entry.key === battle.key)
  const files = { ...before?.files, ...Object.fromEntries(mine.map(p => [p.kind, p.file])) }
  const touched = mine.some(p => copying.includes(p))
  const entry = {
    key: battle.key,
    tag: battle.tag,
    tier: battle.tier,
    tournament: battle.tournament,
    waves: battle.waves,
    gameBuild: battle.gameBuild,
    toolCommits: battle.toolCommits,
    runs: battle.runs,
    files,
    handedOffAt: touched ? now : before?.handedOffAt ?? now,
  }
  if (before) manifest.battles[manifest.battles.indexOf(before)] = entry
  else manifest.battles.push(entry)
}
manifest.battles.sort((a: Json, b: Json) => Number(a.tournament) - Number(b.tournament) || a.tier - b.tier || a.key.localeCompare(b.key))
writeFileSync(manifestFile, `${JSON.stringify(manifest, null, 2)}\n`)
process.stdout.write(`\nCopied ${copying.length} files into ${fixtures} and wrote ${MANIFEST}. Next, in the SDK: pnpm vitest run tests/mechanics/towercollect-fixtures.test.ts\n`)
