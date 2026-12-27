/**
 * What each battle was played with, from the copies of the game's export that every run keeps
 * (`out/<run>/exports`), as one line of JSON for the agent (`machine.ts` `builds`): the cards in use, the
 * Workshop's levels, the relics held, the labs, the weapons' stats, the modules worn, the bots, the guardian's
 * chips and how far out the Extra Orbs go. `changes.ts` says what was raised in the account, and by which day; this says which battle was played with what, so that
 * like battles can be set beside each other by it (the Mac app's Performance).
 *
 * One copy is read for a battle: the first the game wrote in it. The copy made as a battle starts is up to
 * five minutes old and may be of the battle before, so it is read only where there is no other.
 *
 * It reads the copies and nothing else, and writes nothing.
 *
 *   tsx builds.ts [out]
 */
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { findBotByName, findGuardianDefinition, getBotPlusStatNames, getBotStatNames, getGuardianStatNames } from '@beardedunicorn/thetowersdk/data'
import { decodePlayerInfoSaveBytes } from '@beardedunicorn/thetowersdk/node'
import {
  readBotsFromSaveRoot,
  readCardsFromSaveRoot,
  readGuardiansFromSaveRoot,
  readModulesFromSaveRoot,
  readRelicsFromSaveRoot,
  readWorkshopFromSaveRoot,
  WORKSHOP_ENHANCEMENT_IMPORT_CATALOG,
} from '@beardedunicorn/thetowersdk/save'

import { levelsOf } from './changes.ts'
import { buildSteps, inUse, type Build, type BuildAt } from './remote/protocol/builds.ts'

type Root = Record<string, unknown>

/** Everything a battle is played with that an export says, by a key of its own (`Build`). */
export function buildIn(root: Root): Build {
  const build: Build = {}
  const put = (key: string, level: number | null | undefined) => {
    if (typeof level === 'number' && Number.isFinite(level) && level !== 0) build[key] = level
  }
  // The labs, the weapons and the active Workshop preset's levels are as `changes.ts` reads them. (Its cards are
  // every one owned, and its Relics one figure for the coins alone.)
  for (const { kind, what, level } of levelsOf(root).values()) if (kind === 'lab' || kind === 'weapon' || kind === 'workshop') put(`${kind}/${what}`, level)
  const enhanced = readWorkshopFromSaveRoot(root)?.active.enhancementLevels
  for (const row of WORKSHOP_ENHANCEMENT_IMPORT_CATALOG) put(`workshop/Enhancement/${row.name}`, enhanced?.[row.targetKey])
  for (const card of readCardsFromSaveRoot(root)?.equippedCards ?? []) if (card.name) put(`card/${card.name}`, card.level)
  // (A relic mailed and not yet claimed adds nothing. An older save has a plain flag, and no state.)
  for (const relic of readRelicsFromSaveRoot(root)?.relics ?? []) {
    if (relic.unlocked && relic.state !== 'mailed') put(`relic/${relic.stat ?? 'Unknown'}/${relic.label}`, relic.benefit)
  }
  for (const module of readModulesFromSaveRoot(root)?.equipped ?? []) {
    if (module.mappedName) put(`module/${module.mappedName} (${module.rarityLabel}${module.role === 'assist' ? ', assist' : ''})`, module.level)
  }
  // The bots and the guardian's chips that are in use, by their stats (since 2026-12-26). `in use` is a thing of
  // its own: a bot just bought has every stat at nought. (The SDK's reader puts a bot's levels, which the save
  // has in another order, into the order of its stats; a chip's are saved in that order.)
  for (const bot of readBotsFromSaveRoot(root)?.bots ?? []) {
    const known = bot.name ? findBotByName(bot.name) : null
    if (!bot.active || !known) continue
    put(`bot/${bot.name}/${inUse}`, 1)
    getBotStatNames(known).forEach((stat, index) => put(`bot/${bot.name}/${stat}`, bot.statLevels[index]))
    if (bot.plusUnlocked) put(`bot/${bot.name}/${getBotPlusStatNames(known)[0] ?? 'Bot+'}`, bot.plusLevel)
  }
  // (Out of a guild the guardian does not come into a battle, whatever chips it holds.)
  const guardian = readGuardiansFromSaveRoot(root)
  for (const chip of guardian?.activeInBattle === false ? [] : guardian?.equippedChips ?? []) {
    const known = findGuardianDefinition(chip.label)
    put(`guardian/${chip.label}/${inUse}`, 1)
    if (known) getGuardianStatNames(known).forEach((stat, index) => put(`guardian/${chip.label}/${stat}`, chip.statLevels[index]))
  }
  // How far out the Extra Orbs are set to go, in the save's own measure: what that is in metres is not known.
  const orbs = root.innerOrbDistance
  put('setting/Extra Orb range', typeof orbs === 'number' ? Number(orbs.toFixed(2)) : null)
  return build
}

/** When a copy was made, from its name ("b2-2026-12-14T06-14-26-001-end.json"), by this Mac's clock. */
export function madeAt(file: string): number {
  const said = /^b\d+-(\d{4})-(\d\d)-(\d\d)T(\d\d)-(\d\d)-(\d\d)-(\d{3})-/.exec(file)
  if (!said) return Number.NaN
  const [year, month, day, hour, minute, second, ms] = said.slice(1).map(Number)
  return new Date(year, month - 1, day, hour, minute, second, ms).getTime()
}

/** The copy to read for each battle of a folder: the first rewrite, else the one at its end, else at its start. */
export function copiesOf(files: string[]): string[] {
  const battles = new Map<string, string[]>()
  for (const file of files.filter((each) => Number.isFinite(madeAt(each))).sort()) {
    const battle = file.slice(0, file.indexOf('-'))
    battles.set(battle, [...(battles.get(battle) ?? []), file])
  }
  return [...battles.values()].map((each) => each.find((file) => file.endsWith('-rewrite.json')) ?? each.find((file) => file.endsWith('-end.json')) ?? each[0])
}

export function buildsUnder(out: string): BuildAt[] {
  const builds: BuildAt[] = []
  for (const folder of readdirSync(out).filter((each) => /^\d{4}-\d\d-\d\dT/.test(each)).sort()) {
    const exports = path.join(out, folder, 'exports')
    if (!existsSync(exports)) continue
    for (const file of copiesOf(readdirSync(exports))) {
      // (A copy that cannot be read is passed over: its battle is then one whose build is not known.)
      try {
        builds.push({ folder, at: madeAt(file), ...(file.endsWith('-start.json') ? { start: true as const } : {}), build: buildIn(decodePlayerInfoSaveBytes(readFileSync(path.join(exports, file))).parsedRoot as Root) })
      } catch { continue }
    }
  }
  return builds.sort((a, b) => a.at - b.at)
}

if (process.argv[1] && import.meta.url.endsWith(encodeURI(process.argv[1].split('/').pop()!))) {
  const out = process.argv[2] ?? path.join(path.dirname(fileURLToPath(import.meta.url)), 'out')
  process.stdout.write(`${JSON.stringify(existsSync(out) ? buildSteps(buildsUnder(out)) : [])}\n`)
}
