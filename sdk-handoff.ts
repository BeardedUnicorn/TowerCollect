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
 * `--min-waves` leaves out a battle whose panel readings span fewer waves (default 10, so a battle
 * the capture met for a wave or two is not handed off).
 */
import { spawnSync } from 'node:child_process'
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { MANIFEST } from './sdk-fixture-kinds.ts'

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

type Status = 'new' | 'same' | 'differs'
interface Planned { battle: Json, kind: string, file: string, status: Status }

const planned: Planned[] = []
const skipped: Json[] = []
for (const battle of handoff.battles as Json[]) {
  if (battle.waves[1] - battle.waves[0] + 1 < minWaves) { skipped.push(battle); continue }
  for (const [kind, file] of Object.entries(battle.files as Record<string, string>)) {
    const target = path.join(fixtures, file)
    const status: Status = !existsSync(target)
      ? 'new'
      : readFileSync(target).equals(readFileSync(path.join(staging, file))) ? 'same' : 'differs'
    planned.push({ battle, kind, file, status })
  }
}

const label = (battle: Json) => `T${battle.tier}${battle.tournament ? ' tournament' : ''} ${battle.key} (waves ${battle.waves[0]} to ${battle.waves[1]})`
const lines: string[] = [`${runDirs.length} runs, ${handoff.battles.length} battles; staged in ${staging}`]
for (const battle of handoff.battles as Json[]) {
  const mine = planned.filter(p => p.battle === battle)
  if (!mine.length) continue
  const count = (status: Status) => mine.filter(p => p.status === status).length
  lines.push(`\n${label(battle)}: ${count('new')} new, ${count('differs')} differ, ${count('same')} the same`)
  for (const p of mine.filter(p => p.status !== 'same')) {
    const tests = p.status === 'differs' ? testsNaming(p.file) : []
    lines.push(`  ${p.status === 'new' ? '+' : '~'} ${p.file}${tests.length ? `  (read by ${tests.join(', ')})` : ''}`)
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
for (const p of copying) copyFileSync(path.join(staging, p.file), path.join(fixtures, p.file))

const manifestFile = path.join(fixtures, MANIFEST)
const manifest: Json = existsSync(manifestFile)
  ? JSON.parse(readFileSync(manifestFile, 'utf8')) as Json
  : {
      about: 'The fixtures TowerCollect handed to this folder (its sdk-handoff.ts), by battle. key names the battle across handoffs (its first capture run, and battle number); tag is the suffix of its file names (null for the plain name). tests/mechanics/towercollect-fixtures.test.ts checks every file listed.',
      battles: [],
    }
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
