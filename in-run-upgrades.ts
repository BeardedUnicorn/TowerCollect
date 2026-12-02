/**
 * Writes TowerCollect's in-run upgrade table from TheTowerSDK, which the tool buys upgrades by.
 *
 * Each upgrade's name, tab, place in the save's level arrays and highest level, and the cash
 * price of each level gained in a run.
 *
 * The tool is Swift and reads no TypeScript. This is how it gets the SDK's catalog and prices
 * instead of a copy of its own: `./capture` runs it through `tsx` when the table is missing or
 * older than this file or the installed SDK, and the table is kept out of git.
 *
 *   pnpm upgrades [out.json]
 *
 * A price is indexed by the levels the stat has gained in the run (free or bought), not by its
 * level: the first in-run level of Damage at Workshop 805 costs row 0. That was read off the
 * game's own buttons on 2026-12-02 (wave 1: Damage x12 for $375 = rows 0 to 11).
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import path from 'node:path'

import { workshopCashCostBetween } from '@beardedunicorn/thetowersdk/data'
import { WORKSHOP_IMPORT_CATALOG, workshopStatOrder } from '@beardedunicorn/thetowersdk/save'

interface UpgradeRow {
  tab: string
  index: number
  name: string
  stat: string
  maxLevel: number
  /** `prices[g]` is the cash for the level after `g` levels gained this run. */
  prices: number[]
}

const here = path.dirname(new URL(import.meta.url).pathname)
const out = process.argv[2] ?? path.join(here, 'in-run-upgrades.json')
const order = workshopStatOrder()

const rows: UpgradeRow[] = []
for (const entry of WORKSHOP_IMPORT_CATALOG) {
  const tab = entry.category
  const stat = order[tab]?.[entry.categoryIndex]
  if (!stat) throw new Error(`no workshop table key for ${tab} ${entry.categoryIndex} (${entry.name})`)
  const prices: number[] = []
  for (let gained = 0; gained < entry.maxLevel; gained += 1) {
    const price = workshopCashCostBetween(stat, gained, gained + 1)
    if (price == null) break
    prices.push(price)
  }
  rows.push({ tab, index: entry.categoryIndex, name: entry.name, stat, maxLevel: entry.maxLevel, prices })
}
rows.sort((a, b) => a.tab.localeCompare(b.tab) || a.index - b.index)

const sdkPackage = createRequire(import.meta.url).resolve('@beardedunicorn/thetowersdk/package.json')
const pkg = JSON.parse(readFileSync(sdkPackage, 'utf8')) as { name: string, version: string }
writeFileSync(out, `${JSON.stringify({ source: `${pkg.name} ${pkg.version}`, upgrades: rows })}\n`)
process.stdout.write(`wrote ${rows.length} upgrades to ${out}\n`)
