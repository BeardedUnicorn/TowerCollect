/**
 * Why one battle earned more an hour at one wave than at another, or its health stood higher: what the
 * run's own files say of it, as one line of JSON for the agent (`machine.ts` `causes`), which asks for one
 * battle at a time as it is picked in the Mac app's Performance. The battle of 2026-12-20 19:23 went from
 * 8B to 17B coins an hour at wave 3,312, and nothing the app showed said it was a perk.
 *
 * It says the battle's running totals at each fifty waves (the graphs' own points), the perks it took with
 * what each multiplies, the levels of its upgrades with what they are worth, and what else happened.
 * `remote/protocol/causes.ts` splits a difference among them.
 *
 * What a perk or a level is worth is TheTowerSDK's word, with the labs, cards and relics of the export kept
 * in the battle. The Golden Tower Bonus perk alone is worked out here: it multiplies only the coins under
 * Golden Tower, so its worth is 1 + (1.5 - 1) x the part of the coins STATS credits to it in the waves
 * before. (That part should then go from 0.49 to 0.59, and did in most of the 28 battles looked at on
 * 2026-12-21.) The other rows of Coins overlap, and are not added up.
 *
 * It reads the files and nothing else, and writes nothing.
 *
 *   tsx causes.ts <out> '<CausesAsked as JSON>'
 */
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'

import { computeInRunCardValue, computePerkBenefitDown, computePerkBenefitUp, eliteSpawnChanceAtWave, expectedEliteKillsPerWave, standardPerkBonusPctFromLabLevel } from '@beardedunicorn/thetowersdk/mechanics'
import { computeLabValueAtLevel, findToolLabBySlug } from '@beardedunicorn/thetowersdk/data'
import { decodePlayerInfoSaveBytes } from '@beardedunicorn/thetowersdk/node'
import { PERK_IMPORT_CATALOG, readLabLevelsBySlugFromSaveRoot, workshopStatOrder } from '@beardedunicorn/thetowersdk/save'

import { madeAt } from './builds.ts'
import type { CauseHealth, CauseMeasure, CausePerk, CausePoint, Causes, CausesAsked, CauseUpgrade } from './remote/protocol/causes.ts'
import { runFile } from './run-battles.ts'
import { parseShown, workshopScreenAccountFromRoot } from './sdk-compare.ts'

type Root = Record<string, unknown>
type Line = Record<string, any>
type Sections = Record<string, Record<string, string> | undefined>

/** How many waves apart the points are, as the tool keeps a battle's course (`courseStep`). */
const step = 50

/** A stamp of the tool's ("2026-12-21T00-59-38-749") as a time, by this Mac's clock. */
export function timeOf(stamp: unknown): number {
  const said = typeof stamp === 'string' ? /^(\d{4})-(\d\d)-(\d\d)T(\d\d)-(\d\d)-(\d\d)(?:-(\d{1,3}))?/.exec(stamp) : null
  if (!said) return Number.NaN
  const [year, month, day, hour, minute, second] = said.slice(1, 7).map(Number)
  return new Date(year!, month! - 1, day, hour, minute, second, Number((said[7] ?? '0').padEnd(3, '0'))).getTime()
}

/** "5h 10m 1s" in seconds. */
export function secondsOf(text: string | undefined): number | null {
  const parts = [...(text ?? '').matchAll(/(\d+)\s*([dhms])/g)]
  if (parts.length === 0) return null
  return parts.reduce((sum, [, count, unit]) => sum + Number(count) * ({ d: 86400, h: 3600, m: 60, s: 1 } as Record<string, number>)[unit!]!, 0)
}

const figure = (text: string | undefined) => parseShown(text)?.value ?? null
const waveOf = (line: Line): number | null => {
  if (typeof line.wave === 'number') return line.wave
  const said = /Wave(\d+)/.exec(String(line.title ?? ''))
  return said ? Number(said[1]) : null
}
const lines = (file: string, kinds?: RegExp): Line[] => {
  if (!existsSync(file)) return []
  // (Most of events.jsonl is the screen changing: only the lines that count are parsed.)
  return readFileSync(file, 'utf8').split('\n').filter(line => line && (!kinds || kinds.test(line))).flatMap((line) => {
    try { return [JSON.parse(line) as Line] } catch { return [] }
  })
}

// ── The running totals ────────────────────────────────────────────────────────────────────────

/** One pass through STATS as a point; null for one that does not say its coins' time. */
export function pointOf(wave: number, sections: Sections): Omit<CausePoint, 'elitesDue'> | null {
  const report = sections['Battle Report'], killed = sections['Total Enemies'], under = sections['Killed With Effect Active']
  const seconds = secondsOf(report?.['Real Time'])
  if (!seconds) return null
  const elites = ['Vampires', 'Rays', 'Scatters'].map(name => figure(killed?.[name]))
  return {
    wave, seconds, game: secondsOf(report?.['Game Time']), coins: figure(report?.['Coins Earned']), cells: figure(report?.['Cells Earned']),
    enemies: figure(killed?.['Total Enemies']),
    elites: elites.some(each => each == null) ? null : elites.reduce((sum, each) => sum! + each!, 0),
    under: { goldenTower: figure(under?.['Golden Tower']), spotlight: figure(under?.Spotlight), deathWave: figure(under?.['Death Wave']) },
    credited: { goldenTower: figure(sections.Coins?.['Golden Tower']), spotlight: figure(sections.Coins?.Spotlight) },
    taken: figure(sections['Damage Taken']?.Tower), packages: figure(sections.Utility?.['Recovery Packages']),
  }
}

interface Pass { at: number, wave: number, sections: Sections }

/** The battle's own passes: a pass after its last row at a lower wave is the next battle's, and one before its first at a higher is the last's. */
export function passesOf(all: Pass[], asked: Pick<CausesAsked, 'began' | 'lastAt' | 'from' | 'to' | 'lastWave'>): Pass[] {
  let last = 0
  return all.filter(pass => pass.at >= asked.from && pass.at <= asked.to).sort((a, b) => a.at - b.at).filter((pass, index, some) => {
    if (pass.wave > asked.lastWave + step) return false
    if (pass.at < asked.began && some.slice(index + 1).some(later => later.wave < pass.wave)) return false
    if (pass.wave < last) return false
    last = pass.wave
    return true
  })
}

/** The first pass in every fifty waves, and the last one: as the tool keeps a battle's course (`chart`). */
export function thinned<T extends { wave: number }>(all: T[]): T[] {
  const kept: T[] = []
  for (const each of all) {
    const last = kept[kept.length - 1], before = kept[kept.length - 2]
    const newestOnly = last && before && Math.floor(before.wave / step) === Math.floor(last.wave / step)
    if (last && (newestOnly || each.wave === last.wave)) kept[kept.length - 1] = each
    else kept.push(each)
  }
  return kept
}

/** The elites a tier's spawn chances come to by each wave; null for a tier or league the SDK has none of. */
function elitesDueBy({ tier, tournament, league }: CausesAsked): (wave: number) => number | null {
  const due = [0]
  return (wave) => {
    try {
      for (let next = due.length; next <= wave; next += 1) {
        // (A league has its own waves for them, which the count of expected kills does not take.)
        const chance = tournament ? eliteSpawnChanceAtWave(tier, next, { tournament: true, league: league as never }) : null
        due.push(due[next - 1]! + (chance ? (chance.singleSpawnPct + chance.doubleSpawnPct) / 100 : expectedEliteKillsPerWave(tier, next)))
      }
      return Number.isFinite(due[wave]!) ? due[wave]! : null
    } catch { return null }
  }
}

/**
 * The health by the wave, a point in every fifty, off health.csv: as the tool's own `healthByWave`, but for what was
 * read once the battle had `ended`. The bar shows the next battle's health some ten seconds before the tile its
 * wave: battle 1 of 2026-12-06 15:45 ended at wave 3,478 with 137.86B, and was given 1.82B there.
 */
function healthOf(files: string[], asked: CausesAsked, ended: number): CauseHealth[] {
  const points: CauseHealth[] = []
  for (const file of files) {
    if (!existsSync(file)) continue
    for (const line of readFileSync(file, 'utf8').split('\n')) {
      // capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect
      const fields = line.split(',')
      if (fields.length < 9 || fields.slice(8).join('') !== '') continue
      const [at, wave, last, total] = [timeOf(fields[0]), Number(fields[2]), Number(fields[5]), Number(fields[6])]
      if (!(at >= asked.from && at <= Math.min(asked.to, ended)) || !(total > 0) || !Number.isFinite(last) || !(wave <= asked.lastWave + step)) continue
      const before = points[points.length - 1]
      // (Read before the battle's first row, at a wave past it: the battle before's.)
      if (at < asked.began && wave > step) continue
      if (before && Math.floor(before.wave / step) === Math.floor(wave / step)) Object.assign(before, { wave: Math.max(before.wave, wave), total, last, lowest: Math.min(before.lowest, last) })
      else if (!before || wave > before.wave) points.push({ wave, total, last, lowest: last })
    }
  }
  return points
}

// ── The perks ─────────────────────────────────────────────────────────────────────────────────

/** A perk's name as the game writes it, with its signs: "x1.75 Health Regen" is "×1.75 Health Regen". */
const perkName = (index: number) => (PERK_IMPORT_CATALOG.find(each => each.index === index)?.name ?? `Perk ${index}`).replace(/\bx(?=\d)/g, '×').replace(/-(?=\d)/g, '−').replace(/\.0+(?=\D|$)/g, '')
const times = (value: number) => `×${Number(value.toFixed(2))}`

const maxHealth = 0, allCoins = 3, goldenTower = 24, coinTradeOff = 41, regenTradeOff = 47
/** What each perk moves: the graphs it is marked on. Those that change the damage taken move the health the tower keeps. */
const acting: Record<number, CauseMeasure[]> = {
  [allCoins]: ['coins'], [goldenTower]: ['coins'], [coinTradeOff]: ['coins', 'total', 'current'], 12: ['coins', 'cells'],
  [maxHealth]: ['total', 'current'], [regenTradeOff]: ['total', 'current'], 43: ['current', 'margin'], 44: ['current', 'margin'], 45: ['current', 'margin'],
}

/** The perks in the order they were taken, each with what that pick multiplied. `share` is the part of the coins under Golden Tower before a wave. */
export function perksOf(picks: Array<{ perk: number, wave: number }>, labs: { standard: number, tradeOff: number }, share: (wave: number) => number | null): CausePerk[] {
  const taken = new Map<number, number>()
  const up = (index: number, quantity: number) => (quantity === 0 ? 1 : computePerkBenefitUp({ index, quantity, standardPerksBonus: labs.standard, improveTradeOffPerks: labs.tradeOff }) ?? 1)
  return picks.map(({ perk, wave }) => {
    const before = taken.get(perk) ?? 0, on: CausePerk['on'] = {}
    taken.set(perk, before + 1)
    let name = perkName(perk), about = false
    const step = up(perk, before + 1) / up(perk, before), down = computePerkBenefitDown(perk) ?? 1
    if (perk === allCoins) { on.coins = step; name = 'All Coin Bonuses perk' }
    if (perk === maxHealth) { on.total = step; name = 'Max Health perk' }
    if (perk === coinTradeOff) { on.coins = step; on.total = down; name = `${times(step)} coins, max health −${Math.round((1 - down) * 100)}% perk` }
    if (perk === regenTradeOff) { on.total = down; name = `${times(step)} health regen, max health −${Math.round((1 - down) * 100)}% perk` }
    if (perk === goldenTower) {
      const part = share(wave)
      name = `Golden Tower Bonus ${times(step)} perk`
      if (part) { on.coins = 1 + (step - 1) * Math.min(1, part); about = true }
    }
    return { perk, name, wave, on, ...(about ? { about: true as const } : {}), acts: acting[perk] ?? [] }
  })
}

// ── The levels, and the rest ──────────────────────────────────────────────────────────────────

const tabs = { attack: 'attackLevels', defense: 'defenseLevels', utility: 'utilityLevels' } as const

/** Every in-run level an export says, by the upgrade's name. */
export function levelsIn(line: Line): Record<string, number> {
  const levels: Record<string, number> = {}
  for (const [tab, names] of Object.entries(workshopStatOrder())) {
    names.forEach((name, index) => {
      const level = (line[tabs[tab as keyof typeof tabs]] as unknown[] | undefined)?.[index]
      if (typeof level === 'number') levels[name] = level
    })
  }
  return levels
}

/** What an event says of itself in the list of what else happened; null for one that says nothing there. */
export function saidOf(line: Line): string | null {
  switch (line.kind) {
    case 'gameSpeedRaised': return `Game speed set from ×${line.from} to ×${line.to}`
    case 'speedSet': return typeof line.speed === 'number' ? `Game speed set to ×${line.speed}` : null
    case 'cardSwap': return line.done ? `${line.in} card put in for ${line.out}` : null
    case 'cardSwapUndone': return line.done ? `${line.in} card put back for ${line.out}` : null
    case 'demonMode': return 'Demon Mode'
    case 'secondWind': return 'Second Wind'
    // (A tap its button was still there after was not taken, and is made once more.)
    case 'nukeTap': return line.buttonAfter === 'ready' ? null : 'Nuke'
    case 'playerPause': return line.paused ? `Paused for ${Math.round(line.pausedSeconds ?? line.seconds)} s` : null
    case 'slept': return `The Mac slept for ${Math.max(1, Math.round(line.seconds / 60))} min`
    case 'surrendered': return 'The battle was ended for a command'
    default: return null
  }
}
const heard = /"kind":"(gameExport|upgradeInfo|gameSpeedRaised|speedSet|cardSwap|cardSwapUndone|demonMode|secondWind|nukeTap|playerPause|slept|surrendered|battleEnded)"/

/** The account the battle was played with: the first copy of the export the game wrote in it, else any. */
function accountOf(out: string, asked: CausesAsked): Root | null {
  const copies = asked.folders.flatMap((folder) => {
    const place = path.join(out, folder, 'exports')
    return existsSync(place) ? readdirSync(place).map(file => ({ file: path.join(place, file), at: madeAt(file), start: file.endsWith('-start.json') })) : []
  }).filter(each => each.at >= asked.from && each.at <= asked.to).sort((a, b) => Number(a.start) - Number(b.start) || a.at - b.at)
  for (const { file } of copies.slice(0, 3)) {
    // (A copy being written as it is read cannot be decoded: the next is as good.)
    try { return decodePlayerInfoSaveBytes(readFileSync(file)).parsedRoot as Root } catch { continue }
  }
  return null
}

export function causesOf(out: string, asked: CausesAsked): Causes {
  const at = Date.now()
  const events = asked.folders.flatMap(folder => lines(runFile(path.join(out, folder), 'events.jsonl'), heard)).map(line => ({ line, at: timeOf(line.at) })).filter(each => each.at >= asked.from && each.at <= asked.to).sort((a, b) => a.at - b.at)
  // A battle asked for while it was in hand may have ended since, and the next begun.
  const ended = events.find(each => each.line.kind === 'battleEnded' && each.at >= asked.began)?.at ?? Infinity
  asked = { ...asked, to: Math.min(asked.to, ended + 30_000) }
  const inside = (time: number) => time >= asked.from && time <= asked.to
  const passes = passesOf(asked.folders.flatMap(folder => lines(runFile(path.join(out, folder), 'stats-sections.jsonl'))).flatMap((line): Pass[] => {
    const wave = waveOf(line)
    return wave == null || !line.sections ? [] : [{ at: timeOf(line.at), wave, sections: line.sections as Sections }]
  }), asked)
  const due = elitesDueBy(asked)
  const read = passes.flatMap((pass) => {
    const point = pointOf(pass.wave, pass.sections)
    // (A pass whose coins were not read is no point of the graph's either.)
    return point && point.coins != null ? [point] : []
  })
  const kept = thinned(read)
  const points = kept.map((point): CausePoint => ({ ...point, elitesDue: due(point.wave) }))

  // An export written before the battle began is of the battle before: its wave says so, being past any read here.
  const exports = events.filter(({ line, at: time }) => line.kind === 'gameExport' && time >= asked.began - 60_000 && inside(time) && typeof line.wave === 'number' && line.wave <= asked.lastWave + step).map(each => each.line)
    .filter((line, index, all) => !all.slice(index + 1).some(later => later.wave < line.wave))

  const root = accountOf(out, asked), labs = root ? readLabLevelsBySlugFromSaveRoot(root) : null
  const tradeOffLab = findToolLabBySlug('improve_trade_off_perks')
  const lab = {
    standard: standardPerkBonusPctFromLabLevel(labs?.standard_perks_bonus ?? 0) / 100,
    tradeOff: (tradeOffLab ? Number(computeLabValueAtLevel(tradeOffLab, labs?.improve_trade_off_perks ?? 0)) || 0 : 0) / 100,
  }
  const share = (wave: number) => {
    const before = kept.filter(point => point.wave < wave && point.wave >= wave - 5 * step), first = before[0], last = before[before.length - 1]
    // (The perk may be the battle's first: what it had earned by then is all there is.)
    const [coins, credited] = !last ? [0, 0] : first === last ? [last.coins!, last.credited.goldenTower ?? 0] : [last.coins! - first!.coins!, (last.credited.goldenTower ?? 0) - (first!.credited.goldenTower ?? 0)]
    return coins > 0 ? Math.max(0, credited / coins) : null
  }
  const picks = exports.reduce<Array<{ perk: number, wave: number }> | null>((most, line) => (Array.isArray(line.perksPicked) && line.perksPicked.length >= (most?.length ?? 0) ? line.perksPicked : most), null)

  const levels: Causes['levels'] = []
  let had: Record<string, number> = {}
  for (const line of exports) {
    const all = levelsIn(line), set = Object.fromEntries(Object.entries(all).filter(([name, level]) => had[name] !== level))
    if (Object.keys(set).length > 0) levels.push({ wave: line.wave, set })
    had = { ...had, ...all }
  }
  const account = root ? workshopScreenAccountFromRoot(root, asked.tier, asked.tournament === true, () => {}) : null
  const worthOf = (name: string): CauseUpgrade | undefined => {
    if (!account || typeof account === 'string') return undefined
    const found: CauseUpgrade['at'] = []
    for (const line of exports) {
      const level = levelsIn(line)[name]
      if (level == null || found[found.length - 1]?.[1] === level) continue
      const worth = computeInRunCardValue({ ...account, stat: name, level })?.value
      if (worth) found.push([line.wave, level, worth])
    }
    return found.length > 0 ? { name, at: found } : undefined
  }
  const worth = { coins: worthOf('Coins / Kill Bonus'), total: worthOf('Health'), margin: worthOf('Max Recovery') }

  const deathWave = events.flatMap(({ line }): Array<[number, number]> => {
    const said = line.kind === 'upgradeInfo' && Array.isArray(line.details) ? (line.details as Array<{ label?: string, value?: string }>).find(each => each.label?.startsWith('Bonus from Death Wave')) : undefined
    const bonus = figure(said?.value), wave = waveOf(line)
    return bonus && bonus >= 1 && wave != null ? [[wave, bonus]] : []
  }).filter(([wave, bonus], index, all) => index === 0 || (wave > all[index - 1]![0] && bonus >= all[index - 1]![1]))

  return {
    run: asked.run, battle: asked.battle, at, points, health: healthOf(asked.folders.map(folder => path.join(out, folder, 'health.csv')), asked, ended),
    perks: picks ? perksOf(picks, lab, share) : null, worth: JSON.parse(JSON.stringify(worth)) as Causes['worth'], deathWave, levels,
    happened: events.flatMap(({ line, at: time }) => { const said = inside(time) ? saidOf(line) : null, wave = waveOf(line); return said && wave != null ? [{ wave, said }] : [] }),
  }
}

if (process.argv[1] && import.meta.url.endsWith(encodeURI(process.argv[1].split('/').pop()!))) {
  const [out, asked] = process.argv.slice(2)
  if (!out || !asked) throw new Error('causes.ts <out> \'<the battle asked for, as JSON>\'')
  process.stdout.write(`${JSON.stringify(causesOf(out, JSON.parse(asked) as CausesAsked))}\n`)
}
