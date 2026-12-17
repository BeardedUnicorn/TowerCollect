/**
 * What has been raised in the account from one battle to the next, from the copies of the game's export
 * that every run keeps (`out/<run>/exports`), as one line of JSON for the agent (`machine.ts`
 * `changes`). The Tier 7 farm went from some 2B coins an hour to 7B between 2026-12-10 and -17, and
 * nothing the app showed said what had been bought meanwhile.
 *
 * The first and the last copy of each battle are read. A level counts as raised once it is over every
 * one seen before it: the Workshop has five presets, and a swap of them and back is not a purchase.
 *
 * It reads the copies and nothing else, and writes nothing.
 *
 *   tsx changes.ts [out]
 */
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { ultimateWeaponStats } from '@beardedunicorn/thetowersdk/mechanics'
import { decodePlayerInfoSaveBytes } from '@beardedunicorn/thetowersdk/node'
import {
  readCardsFromSaveRoot,
  readDissonanceBoostWavesByType,
  readExportInfoFromSaveRoot,
  readLabsFromSaveRoot,
  readTotalCoinBonusFromSaveRoot,
  readUltimateWeaponsFromSaveRoot,
  readWorkshopFromSaveRoot,
  UW_SAVE_SLOT_WEAPON_NAMES,
  WORKSHOP_IMPORT_CATALOG,
} from '@beardedunicorn/thetowersdk/save'

import type { AccountChange, ChangesAt } from './remote/protocol/changes.ts'

type Root = Record<string, unknown>
type Levels = Map<string, { kind: AccountChange['kind'], what: string, level: number }>

const tabs = { attack: 'Attack', defense: 'Defense', utility: 'Utility' } as const
const without = { attack: 'Attack', defense: 'Defense', utility: 'Utility', uw: 'Ultimate Weapons' } as const
/** The rows of the Total Coin Bonus that only a purchase or a find moves (the others go by the tier
 * the menu shows, and by the cards and modules in use). */
const bonusRows = { starterPack: 'Starter pack', epicPack: 'Epic pack', themes: 'Themes', relics: 'Relics', enhancement: 'Coin enhancement' } as const

/** Every level an export has, by a key of its own. */
export function levelsOf(root: Root): Levels {
  const levels: Levels = new Map()
  const put = (kind: AccountChange['kind'], what: string, level: number | null | undefined) => {
    if (typeof level === 'number' && Number.isFinite(level)) levels.set(`${kind}/${what}`, { kind, what, level })
  }
  for (const lab of readLabsFromSaveRoot(root)?.researches ?? []) if (lab.displayName) put('lab', lab.displayName, lab.level)
  for (const card of readCardsFromSaveRoot(root)?.cards ?? []) if (card.unlocked && card.name) put('card', card.name, card.level)
  for (const slot of readUltimateWeaponsFromSaveRoot(root)?.slots ?? []) {
    const weapon = UW_SAVE_SLOT_WEAPON_NAMES[slot.slotIndex]
    if (!weapon || !slot.unlocked) continue
    put('weapon', `${weapon} unlocked`, 1)
    const stats = ultimateWeaponStats(weapon)
    slot.baseStatLevels.forEach((level, index) => put('weapon', `${weapon} ${stats[index] ?? index + 1}`, level))
  }
  const workshop = readWorkshopFromSaveRoot(root)?.active.levels as Record<string, number> | undefined
  for (const row of WORKSHOP_IMPORT_CATALOG) {
    const tab = tabs[row.category as keyof typeof tabs]
    if (tab && workshop) put('workshop', `${tab}/${row.targetKey}`, workshop[row.targetKey])
  }
  const runs = readDissonanceBoostWavesByType(root) as Record<string, readonly number[]> | null
  for (const [type, name] of Object.entries(without)) runs?.[type]?.forEach((wave, tier) => put('dissonant', `Tier ${tier} without ${name}`, wave))
  const bonus = readTotalCoinBonusFromSaveRoot(root)?.bonus as Record<string, number> | undefined
  for (const [row, name] of Object.entries(bonusRows)) put('bonus', name, bonus?.[row])
  return levels
}

/** What is over the highest seen before it, which is then the highest. One not seen before was at
 * level 0 (a bonus at x1), but for what the first export of all has: that is where the account stood. */
export function raisedSince(highest: Levels | null, now: Levels): { changes: AccountChange[], highest: Levels } {
  const next: Levels = new Map(highest ?? [])
  const changes: AccountChange[] = []
  const bought = new Map<string, number>()
  for (const [key, { kind, what, level }] of now) {
    const was = next.get(key)?.level ?? (kind === 'bonus' ? 1 : 0)
    if (level <= was) { if (!next.has(key)) next.set(key, { kind, what, level }); continue }
    next.set(key, { kind, what, level })
    if (!highest) continue
    if (kind === 'workshop') {
      const tab = what.split('/')[0]
      bought.set(tab, (bought.get(tab) ?? 0) + level - was)
    } else changes.push({ kind, what, from: was, to: level })
  }
  for (const [tab, levels] of bought) changes.push({ kind: 'workshop', what: tab, from: 0, to: levels })
  return { changes, highest: next }
}

/** The first and the last copy of each battle of a run ("b2-2026-12-14T06-14-26-001-end.json"). */
export function endsOf(files: string[]): string[] {
  const battles = new Map<string, string[]>()
  for (const file of files.filter((each) => /^b\d+-.+\.json$/.test(each)).sort()) {
    const battle = file.slice(0, file.indexOf('-'))
    battles.set(battle, [...(battles.get(battle) ?? []), file])
  }
  return [...battles.values()].flatMap((each) => (each.length > 1 ? [each[0], each[each.length - 1]] : each))
}

export function changesUnder(out: string): ChangesAt[] {
  const exports: Array<{ at: number, levels: Levels }> = []
  for (const run of readdirSync(out).filter((each) => /^\d{4}-\d\d-\d\dT/.test(each)).sort()) {
    const folder = path.join(out, run, 'exports')
    if (!existsSync(folder)) continue
    for (const file of endsOf(readdirSync(folder))) {
      // (A copy that cannot be read is passed over: the next says the same, and more.)
      try {
        const root = decodePlayerInfoSaveBytes(readFileSync(path.join(folder, file))).parsedRoot
        const at = Date.parse(readExportInfoFromSaveRoot(root)?.exportedAt ?? '')
        if (Number.isFinite(at)) exports.push({ at, levels: levelsOf(root) })
      } catch { continue }
    }
  }
  const said: ChangesAt[] = []
  let highest: Levels | null = null
  for (const { at, levels } of exports.sort((a, b) => a.at - b.at)) {
    const raised = raisedSince(highest, levels)
    highest = raised.highest
    if (raised.changes.length > 0) said.push({ at, changes: raised.changes })
  }
  return said
}

if (process.argv[1] && import.meta.url.endsWith(encodeURI(process.argv[1].split('/').pop()!))) {
  const out = process.argv[2] ?? path.join(path.dirname(fileURLToPath(import.meta.url)), 'out')
  process.stdout.write(`${JSON.stringify(existsSync(out) ? changesUnder(out) : [])}\n`)
}
