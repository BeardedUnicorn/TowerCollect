/**
 * Writes three small catalogs from TheTowerSDK, which the tool names what it reads by:
 *
 * - `cards.json`: each card's index in the save's card arrays (`CardActive`, `CardLevel`,
 *   `SlotPresetCardInt`) and its name. The tool looks up Second Wind and Demon Mode there, to
 *   know whether the card preset in use has them. Each card also has its template's id, rarity
 *   and mastery's name, and `effects`: what it does at levels 1 to 7, the template's text with
 *   its value put in (the Cards and Perks view shows the equipped cards by them).
 * - `battle-conditions.json`: the names of the battle conditions (tournament heat and tier
 *   conditions) as the game writes them. The rows of the TOURNAMENT HEAT modal are folded onto
 *   these, so a misread letter does not make a new condition. With them, `bossSpacing`: how many
 *   waves apart the bosses come, by the tier (the first is Tier 0, which there is not). Tier 14 and
 *   up have the condition More Bosses, and each of them up to 18 a spacing of its own.
 * - `life-saves.json`: the life saves' names by the ids the export's `LifeSavingOrder` is written
 *   in, the Vault's ids of the automations, the ordering and the shield's restriction, and the
 *   research indices of the Missile Barrage labs.
 *
 * The tool is Swift and reads no TypeScript: like perks.ts, `./capture` runs this through `tsx`
 * when a catalog is missing or older than this file or the installed SDK, and all are kept out
 * of git.
 *
 *   pnpm names [folder]
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { CARD_TEMPLATE_MAP, CARDS_ASSET_TABLE, LAB_RESEARCH_SLUG_TO_INDEX, TIER_BATTLE_CONDITION_DEFINITIONS, TOURNAMENT_BATTLE_CONDITION_DEFINITIONS, VAULT_V29_HARMONY, type CardTemplate } from '@beardedunicorn/thetowersdk/data'
import { BOSS_WAVE_INTERVAL_BY_TIER } from '@beardedunicorn/thetowersdk/mechanics'
import { findCardCatalogFromSaveIndex, LIFE_SAVING_EFFECT_NAMES_BY_ID } from '@beardedunicorn/thetowersdk/save'

// (fileURLToPath: a URL's pathname keeps "%20" for a space, and a folder with one was not found.)
const here = path.dirname(fileURLToPath(import.meta.url))
const folder = process.argv[2] ?? here

const sdkPackage = createRequire(import.meta.url).resolve('@beardedunicorn/thetowersdk/package.json')
const pkg = JSON.parse(readFileSync(sdkPackage, 'utf8')) as { name: string, version: string }
const source = `${pkg.name} ${pkg.version}`

interface CardRow { index: number, name: string, id?: string, rarity?: string, mastery?: string, values?: string[], effects?: string[] }

const cards: CardRow[] = []
for (let index = 0; index < CARDS_ASSET_TABLE.cardNames.length; index++) {
  const found = findCardCatalogFromSaveIndex(index)
  const name = found.name?.trim()
  if (!name) continue
  const template = found.slug ? CARD_TEMPLATE_MAP[found.slug] : undefined
  cards.push(template ? { index, name, ...cardEffects(template) } : { index, name })
}
writeFileSync(path.join(folder, 'cards.json'), `${JSON.stringify({ source, cards })}\n`)

// The tournament's own list first, then the tier conditions it does not have.
const names: string[] = []
for (const definition of [...TOURNAMENT_BATTLE_CONDITION_DEFINITIONS, ...TIER_BATTLE_CONDITION_DEFINITIONS]) {
  if (!names.includes(definition.name)) names.push(definition.name)
}
writeFileSync(path.join(folder, 'battle-conditions.json'), `${JSON.stringify({ source, conditions: names, bossSpacing: BOSS_WAVE_INTERVAL_BY_TIER })}\n`)

// The life saves, as the export's LifeSavingOrder numbers them ("DeathDefy" written as the game's
// list writes it, "Death Defy"); the Vault's ids of the upgrades that bear on them (its Cards
// category); and the research indices of the labs the tool asks after (LifeSaves.swift,
// MissileBarrage.swift).
const order: Record<string, string> = {}
for (const [id, name] of Object.entries(LIFE_SAVING_EFFECT_NAMES_BY_ID)) order[id] = name.replace(/([a-z])([A-Z])/g, '$1 $2')
const vaultWanted = {
  demonAuto: 'Demon Mode Automation', smartDemon: 'Smart Demon Mode Automation', nukeAuto: 'Nuke Automation', smartNuke: 'Smart Nuke Automation',
  ordering: 'Life Saving Ordering', shieldRestriction: 'Energy Shield Restriction',
}
const vault: Record<string, number> = {}
for (const [key, name] of Object.entries(vaultWanted)) {
  const upgrade = VAULT_V29_HARMONY.upgrades.find((each) => each.category === 'Cards' && each.name === name)
  if (upgrade) vault[key] = upgrade.vaultId
}
const labs: Record<string, number> = {}
for (const [key, slug] of Object.entries({ missileBarrage: 'missile_barrage', rechargeMissileBarrage: 'recharge_missile_barrage' })) {
  const index = (LAB_RESEARCH_SLUG_TO_INDEX as Record<string, number>)[slug]
  if (index !== undefined) labs[key] = index
}
writeFileSync(path.join(folder, 'life-saves.json'), `${JSON.stringify({ source, order, vault, labs })}\n`)

process.stdout.write(`wrote ${cards.length} cards, ${names.length} battle conditions and ${Object.keys(order).length} life saves to ${folder}\n`)

/**
 * A card's effect at each level. The template's text has a bare `x` where the value goes ("by x",
 * "x% chance", "after x min"); `levelValues` is indexed from level 1. A factor written in the text
 * itself ("x1.10", "x3", "x8") is not the value and is left alone.
 */
export function cardEffects(template: CardTemplate): Pick<CardRow, 'id' | 'rarity' | 'mastery' | 'values' | 'effects'> {
  const figures = template.levelValues.map((value) => {
    const figure = String(Number(value.toFixed(2)))
    return template.levelType === 'multi' ? `x${figure}` : figure
  })
  const effects = figures.map((figure) => fillCardText(template.description, figure))
  // The value alone, with the sign and unit the text gives it ("+11", "31%", "3.8 sec", "8 min").
  const unit = template.description.match(/(\+?)x(?![\w.])(%| sec\b| min\b)?/)
  const values = figures.map((figure) => unit ? `${unit[1]}${figure}${unit[2] ?? ''}` : figure)
  return { id: template.id, rarity: template.rarity, mastery: template.masteryName, values, effects }
}

/** The text with its bare `x` (not part of a word or a figure) made the value. */
export function fillCardText(text: string, value: string): string {
  // A multiplier's value carries its own x: "by x" becomes "by x4", not "by xx4".
  return text.replace(/(?<![\w.])x(?![\w.])/g, value)
}
