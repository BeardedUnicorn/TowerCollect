/**
 * Writes two small catalogs from TheTowerSDK, which the tool names what it reads by:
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
 *
 * The tool is Swift and reads no TypeScript: like perks.ts, `./capture` runs this through `tsx`
 * when a catalog is missing or older than this file or the installed SDK, and both are kept out
 * of git.
 *
 *   pnpm names [folder]
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { CARD_TEMPLATE_MAP, CARDS_ASSET_TABLE, TIER_BATTLE_CONDITION_DEFINITIONS, TOURNAMENT_BATTLE_CONDITION_DEFINITIONS, type CardTemplate } from '@beardedunicorn/thetowersdk/data'
import { BOSS_WAVE_INTERVAL_BY_TIER } from '@beardedunicorn/thetowersdk/mechanics'
import { findCardCatalogFromSaveIndex } from '@beardedunicorn/thetowersdk/save'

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

process.stdout.write(`wrote ${cards.length} cards and ${names.length} battle conditions to ${folder}\n`)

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
