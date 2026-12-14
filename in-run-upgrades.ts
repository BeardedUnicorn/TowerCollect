/**
 * Writes TowerCollect's in-run upgrade table from TheTowerSDK, which the tool buys upgrades by.
 *
 * Each upgrade's name, tab, place in the save's level arrays and highest level, and the cash
 * price of each level gained in a run. And what the tool needs to hold enough cash for the most
 * interest a wave pays (`interest`, below).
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
import { fileURLToPath } from 'node:url'

import { LAB_CATALOG, LAB_RESEARCH_SLUG_TO_INDEX, WORKSHOP_DATA, workshopCashCostBetween } from '@beardedunicorn/thetowersdk/data'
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

// (fileURLToPath: a URL's pathname keeps "%20" for a space, and a folder with one was not found.)
const here = path.dirname(fileURLToPath(import.meta.url))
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

/**
 * Interest: a wave pays `rate` of the cash held at its end, up to `max`.
 *
 * - The rate is the Interest / Wave table's value at the stat's level (a percent, 0.06 a level:
 *   written here as a fraction) times 1 + `lab.step` a level of the Interest lab (wiki
 *   "Lab/Interest"; the SDK's computeWorkshopScreenValue, "table × Interest lab").
 * - The most a wave pays is the Max Interest lab's, by its level: $50 with none. These are the
 *   wiki's ("Lab/Max Interest"), not the SDK's LAB_CATALOG, which has the lab as $100 a level. That
 *   is wrong: at level 11 the game paid exactly $5,000 on every wave played (the export's
 *   CashEarnedFromInterestThisRound, 2026-12-05), where the catalog would cap it at $1,100.
 *
 * The labs' levels are the export's ResearchLevel, by research index.
 */
const interestStat = 'Interest / Wave'
const interestRow = rows.find(row => row.name === interestStat)
if (!interestRow) throw new Error(`no in-run upgrade is called ${interestStat}`)
const interestTable = WORKSHOP_DATA[interestStat] as Record<string, { value: number }> | undefined
if (!interestTable) throw new Error(`WORKSHOP_DATA has no ${interestStat}`)
const rates: number[] = []
for (let level = 0; level <= interestRow.maxLevel; level += 1) {
  const value = interestTable[String(level)]?.value
  if (typeof value !== 'number') throw new Error(`WORKSHOP_DATA has no ${interestStat} at level ${level}`)
  rates.push(value / 100)
}
const interestLab = LAB_CATALOG.find((lab: { slug: string }) => lab.slug === 'interest') as { value: number } | undefined
const labIndex = LAB_RESEARCH_SLUG_TO_INDEX.interest
const maxLabIndex = LAB_RESEARCH_SLUG_TO_INDEX.max_interest
if (!interestLab || labIndex == null || maxLabIndex == null) throw new Error('the SDK has no Interest or Max Interest lab')
const interest = {
  upgrade: interestStat,
  rates,
  lab: { index: labIndex, step: interestLab.value },
  maxLab: { index: maxLabIndex, values: [50, 100, 200, 300, 500, 700, 1000, 1500, 2000, 2500, 3500, 5000, 7500, 10000, 12500, 15000] },
}

const sdkPackage = createRequire(import.meta.url).resolve('@beardedunicorn/thetowersdk/package.json')
const pkg = JSON.parse(readFileSync(sdkPackage, 'utf8')) as { name: string, version: string }
writeFileSync(out, `${JSON.stringify({ source: `${pkg.name} ${pkg.version}`, upgrades: rows, interest })}\n`)
process.stdout.write(`wrote ${rows.length} upgrades to ${out}\n`)
