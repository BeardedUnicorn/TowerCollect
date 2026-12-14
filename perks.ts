/**
 * Writes TowerCollect's perk catalog from TheTowerSDK, which the tool names the perks it reads by.
 *
 * Each perk's index in the save, its pool (standard, ultimate_weapon, trade_off), its name as
 * the game writes it, and how many times it can be taken in a battle. And the lines the game's
 * list writes for a perk once taken that are not its name: "Chrono Field unlocked" for perk 11,
 * "Unlock a Random Ultimate Weapon", one per weapon (listPerkUnlockTexts).
 *
 * The tool is Swift and reads no TypeScript: like in-run-upgrades.ts, `./capture` runs this
 * through `tsx` when the catalog is missing or older than this file or the installed SDK, and
 * the catalog is kept out of git.
 *
 *   pnpm perks [out.json]
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

import { listPerkUnlockTexts, PERK_IMPORT_CATALOG } from '@beardedunicorn/thetowersdk/save'

// (fileURLToPath: a URL's pathname keeps "%20" for a space, and a folder with one was not found.)
const here = path.dirname(fileURLToPath(import.meta.url))
const out = process.argv[2] ?? path.join(here, 'perks.json')

const perks = PERK_IMPORT_CATALOG
  .map(({ index, pool, name, maxLevel }) => ({ index, pool, name, maxLevel }))
  .sort((a, b) => a.index - b.index)

const unlocks = listPerkUnlockTexts()
  .map(({ text, perkIndex, ultimateWeaponIndex }) => ({ text, perkIndex, ultimateWeaponIndex }))

const sdkPackage = createRequire(import.meta.url).resolve('@beardedunicorn/thetowersdk/package.json')
const pkg = JSON.parse(readFileSync(sdkPackage, 'utf8')) as { name: string, version: string }
writeFileSync(out, `${JSON.stringify({ source: `${pkg.name} ${pkg.version}`, perks, unlocks })}\n`)
process.stdout.write(`wrote ${perks.length} perks and ${unlocks.length} unlock lines to ${out}\n`)
