/**
 * Writes two small catalogs from TheTowerSDK, which the tool names what it reads by:
 *
 * - `cards.json`: each card's index in the save's card arrays (`CardActive`,
 *   `SlotPresetCardInt`) and its name. The tool looks up Second Wind and Demon Mode there, to
 *   know whether the card preset in use has them.
 * - `battle-conditions.json`: the names of the battle conditions (tournament heat and tier
 *   conditions) as the game writes them. The rows of the TOURNAMENT HEAT modal are folded onto
 *   these, so a misread letter does not make a new condition.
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

import { CARDS_ASSET_TABLE, TIER_BATTLE_CONDITION_DEFINITIONS, TOURNAMENT_BATTLE_CONDITION_DEFINITIONS } from '@beardedunicorn/thetowersdk/data'
import { findCardCatalogFromSaveIndex } from '@beardedunicorn/thetowersdk/save'

const here = path.dirname(new URL(import.meta.url).pathname)
const folder = process.argv[2] ?? here

const sdkPackage = createRequire(import.meta.url).resolve('@beardedunicorn/thetowersdk/package.json')
const pkg = JSON.parse(readFileSync(sdkPackage, 'utf8')) as { name: string, version: string }
const source = `${pkg.name} ${pkg.version}`

const cards: { index: number, name: string }[] = []
for (let index = 0; index < CARDS_ASSET_TABLE.cardNames.length; index++) {
  const name = findCardCatalogFromSaveIndex(index).name?.trim()
  if (name) cards.push({ index, name })
}
writeFileSync(path.join(folder, 'cards.json'), `${JSON.stringify({ source, cards })}\n`)

// The tournament's own list first, then the tier conditions it does not have.
const names: string[] = []
for (const definition of [...TOURNAMENT_BATTLE_CONDITION_DEFINITIONS, ...TIER_BATTLE_CONDITION_DEFINITIONS]) {
  if (!names.includes(definition.name)) names.push(definition.name)
}
writeFileSync(path.join(folder, 'battle-conditions.json'), `${JSON.stringify({ source, conditions: names })}\n`)

process.stdout.write(`wrote ${cards.length} cards and ${names.length} battle conditions to ${folder}\n`)
