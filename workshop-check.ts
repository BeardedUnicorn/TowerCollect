/**
 * pnpm workshop-check <survey folder> [<survey folder>…] [--out <folder>]
 *
 * Holds a Workshop survey (`./capture --workshop-survey`: its workshop.json, and the copy of the
 * game's export it kept in exports/) against TheTowerSDK. Every predicted figure is an SDK export
 * called with what the survey read off the screen; the export copy only gives the account (the
 * tab's discount lab, and what adds to a row's value).
 *
 *   maxLevel   each info's Max Level against WORKSHOP_IMPORT_CATALOG's maxLevel
 *   price      each card's x1 price against computeWorkshopUpgradePrice at the info's level, with the
 *              tab's Workshop Discount lab from the export
 *   maxed      a card that shows Max is at its info's max level, where the SDK sells no level
 *   value      each card's value against computeWorkshopScreenValue at the info's level
 *   uwCost     each weapon box's stone price against uwStoneChartData: the level it is the next price
 *              of (which is the level the box is at), or none
 *   uwValue    each weapon box's value against the chart's at that level (the chart is the bare ladder:
 *              labs, relics and modules that add to a weapon's stat are not applied)
 *   newWeapon  the New Ultimate Weapon price against getNextUltimateWeaponStoneCost(weapons shown)
 *
 * The SDK has no workshop description table: every description read is written out as a
 * `description` line, to be put in one.
 *
 * Writes <folder>/workshop-check.jsonl (or into --out): a line for each disagreement, a summary line
 * for each check, and prints a table. A rule the check had to choose, with no SDK export to settle
 * it, is marked GUESS.
 */
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'

import {
  computeWorkshopUpgradePrice,
  getNextUltimateWeaponStoneCost,
  uwStoneChartData,
  workshopLabLevelToSectionDiscountPercent,
} from '@beardedunicorn/thetowersdk/data'
import { computeWorkshopScreenValue, WORKSHOP_SCREEN_FORMULA_BY_STAT } from '@beardedunicorn/thetowersdk/mechanics'
import type { WorkshopScreenInput } from '@beardedunicorn/thetowersdk/mechanics'
import { readLabLevelsBySlugFromSaveRoot, readToolExportJson, WORKSHOP_IMPORT_CATALOG } from '@beardedunicorn/thetowersdk/save'

import { CARD_TO_WORKSHOP, parseShown, shownAgrees, workshopScreenAccountFromRoot } from './sdk-compare.ts'

// ── What the survey wrote ────────────────────────────────────────────────────────────────────

interface SurveyUpgrade {
  name: string
  stat?: string
  categoryIndex?: number
  tapped: boolean
  card: { read: string, value?: string, valueNumber?: number, valueUnit?: string, price?: string, priceCoins?: number, maxed: boolean }
  info?: { title?: string, level?: number, maxLevel?: number, description?: string, file?: string }
}
interface SurveyWeapon {
  name: string
  slot: number
  stats: { order: number, label?: string, value?: string, cost?: string, costStones?: number, maxed: boolean }[]
  info?: { title: string, description?: string, stats: { label: string, value?: string }[], file?: string }
}
interface SurveyTab {
  tab: 'attack' | 'defense' | 'utility' | 'ultimate'
  upgrades?: SurveyUpgrade[]
  weapons?: SurveyWeapon[]
  newWeapon?: { stones: number }
}
interface Survey {
  kind: string
  at: string
  tabs: SurveyTab[]
  export?: { copyBefore?: string }
  aborted: string | null
}

// ── Tallies ──────────────────────────────────────────────────────────────────────────────────

/** One check's comparisons: what it compared, what agreed, and each that did not. */
class Tally {
  compared = 0
  matched = 0
  largest = 0
  first: string | null = null
  detail: string[] = []
  skipped: string | null = null
  lines: Record<string, unknown>[] = []
  guesses: string[] = []

  constructor(readonly check: string) {}

  add(where: string, ok: boolean, error: number, fields: Record<string, unknown>): void {
    if (Math.abs(error) < 1e-9) error = 0
    this.compared += 1
    if (ok) this.matched += 1
    else {
      this.first ??= where
      this.lines.push({ kind: this.check, where, ...fields, error })
    }
    if (Number.isFinite(error) && Math.abs(error) > Math.abs(this.largest)) this.largest = error
  }

  skip(reason: string): this {
    this.skipped = reason
    return this
  }

  guess(rule: string): this {
    if (!this.guesses.includes(rule)) this.guesses.push(rule)
    return this
  }
}

function fmt(value: number, digits = 2): string {
  if (!Number.isFinite(value)) return String(value)
  return Number.isInteger(value) ? String(value) : value.toFixed(digits)
}

// ── The account ──────────────────────────────────────────────────────────────────────────────

/** The export copy the survey kept, read as the SDK's readers take it. */
function exportRoot(dir: string, survey: Survey): Record<string, unknown> | null {
  const file = survey.export?.copyBefore
  if (!file || !existsSync(path.join(dir, file))) return null
  return readToolExportJson(new Uint8Array(readFileSync(path.join(dir, file))))
}

/** Each tab's Workshop Discount lab, as a percentage. */
const DISCOUNT_LAB: Record<string, string> = { attack: 'workshop_attack_discount', defense: 'workshop_defense_discount', utility: 'workshop_utility_discount' }

const catalogRow = (tab: string, index: number) => WORKSHOP_IMPORT_CATALOG.find(row => row.category === tab && row.categoryIndex === index) ?? null

// ── The checks ───────────────────────────────────────────────────────────────────────────────

function upgradesOf(survey: Survey): { tab: string, upgrade: SurveyUpgrade }[] {
  return survey.tabs.filter(t => t.tab !== 'ultimate').flatMap(t => (t.upgrades ?? []).map(upgrade => ({ tab: t.tab, upgrade })))
}

function checkMaxLevels(survey: Survey): Tally {
  const tally = new Tally('maxLevel')
  for (const { tab, upgrade } of upgradesOf(survey)) {
    if (upgrade.categoryIndex == null || upgrade.info?.maxLevel == null) continue
    const row = catalogRow(tab, upgrade.categoryIndex)
    if (!row) { tally.detail.push(`${upgrade.name}: not in WORKSHOP_IMPORT_CATALOG`); continue }
    tally.add(upgrade.name, row.maxLevel === upgrade.info.maxLevel, upgrade.info.maxLevel - row.maxLevel,
      { upgrade: upgrade.name, stat: upgrade.stat, observed: upgrade.info.maxLevel, predicted: row.maxLevel, file: upgrade.info.file, errorUnit: 'levels' })
  }
  if (!tally.compared) tally.skip('no info with a max level read')
  return tally
}

function checkPrices(survey: Survey, root: Record<string, unknown> | null): Tally[] {
  const price = new Tally('price')
  const maxed = new Tally('maxed')
  if (!root) return [price.skip('no export copy to read the discount labs from'), maxed.skip('no export copy')]
  const labs = readLabLevelsBySlugFromSaveRoot(root)
  const discounts: string[] = []
  for (const [tab, slug] of Object.entries(DISCOUNT_LAB)) discounts.push(`${tab} ${fmt(workshopLabLevelToSectionDiscountPercent(labs[slug] ?? 0), 1)}% (lab ${labs[slug] ?? 0})`)
  price.detail.push(`discounts: ${discounts.join(', ')}`)
  for (const { tab, upgrade } of upgradesOf(survey)) {
    const level = upgrade.info?.level
    if (!upgrade.stat || level == null) continue
    const discount = workshopLabLevelToSectionDiscountPercent(labs[DISCOUNT_LAB[tab]!] ?? 0)
    const sdk = computeWorkshopUpgradePrice(upgrade.stat, level, 1, discount)
    if (upgrade.card.maxed) {
      const atMax = upgrade.info?.maxLevel != null && level === upgrade.info.maxLevel
      maxed.add(upgrade.name, atMax && sdk != null && sdk.levels === 0, atMax ? 0 : level - (upgrade.info?.maxLevel ?? level),
        { upgrade: upgrade.name, stat: upgrade.stat, level, maxLevel: upgrade.info?.maxLevel, sdkLevelsSold: sdk?.levels ?? null, file: upgrade.info?.file })
      continue
    }
    const shown = parseShown(upgrade.card.price)
    if (!shown || !sdk) { price.detail.push(`${upgrade.name}: ${shown ? `no SDK price at level ${level}` : `price "${upgrade.card.price ?? ''}" not read`}`); continue }
    const agree = shownAgrees(sdk.coins, shown)
    price.add(upgrade.name, agree.ok, agree.error, {
      upgrade: upgrade.name, stat: upgrade.stat, level, observed: upgrade.card.price, predicted: sdk.coins, discountPct: discount, how: agree.how,
      file: upgrade.info?.file, errorUnit: 'last digit on the button',
    })
  }
  if (!price.compared) price.skip(price.detail.join('; ') || 'no card with a price and a level')
  if (!maxed.compared) maxed.skip('no card showing Max')
  return [price, maxed]
}

function checkValues(survey: Survey, root: Record<string, unknown> | null): Tally {
  const tally = new Tally('value')
  if (!root) return tally.skip('no export copy to read the account from')
  const tier = Number(root.currentTier ?? Number.NaN)
  if (!Number.isFinite(tier)) return tally.skip('the export has no CurrentTier')
  tally.guess(`the Workshop shows each row with the dissonant boost of the tier the main menu has (the export's CurrentTier, ${tier}); a value that agrees only without it is said`)
  const account = workshopScreenAccountFromRoot(root, tier, false, rule => tally.guess(rule))
  if (typeof account === 'string') return tally.skip(account)
  const noFormula: string[] = []
  const withoutBoost: string[] = []
  for (const { upgrade } of upgradesOf(survey)) {
    const level = upgrade.info?.level
    const stat = upgrade.stat ?? CARD_TO_WORKSHOP[upgrade.name] ?? upgrade.name
    if (level == null || !upgrade.card.value) continue
    if (!WORKSHOP_SCREEN_FORMULA_BY_STAT[stat]) { noFormula.push(upgrade.name); continue }
    // The card's own unit ("69.50m", "5.55 sec") is not a suffix; only a unitless card is compact ("4.10M").
    const digits = /(\d[\d,]*)(?:\.(\d+))?/.exec(upgrade.card.value)
    const shown = upgrade.card.valueUnit && typeof upgrade.card.valueNumber === 'number' && digits
      ? { value: upgrade.card.valueNumber, step: 10 ** -(digits[2]?.length ?? 0) }
      : parseShown(upgrade.card.value)
    if (!shown) continue
    const input: WorkshopScreenInput = { ...account, stat, level }
    const result = computeWorkshopScreenValue(input)
    if (!result) { tally.detail.push(`${upgrade.name}: no SDK row at level ${level}`); continue }
    let agree = shownAgrees(result.value, shown)
    if (!agree.ok) {
      const bare = computeWorkshopScreenValue({ ...input, dissonantBoost: { attack: 1, defense: 1 } })
      if (bare && shownAgrees(bare.value, shown).ok) withoutBoost.push(upgrade.name)
    }
    tally.add(upgrade.name, agree.ok, agree.error, {
      upgrade: upgrade.name, stat, level, observed: upgrade.card.value, predicted: result.value, unit: result.unit, how: agree.how,
      formula: result.formula, unread: result.unread, file: upgrade.info?.file, errorUnit: 'last digit shown',
    })
  }
  if (noFormula.length) tally.detail.push(`no SDK formula for: ${noFormula.join(', ')}`)
  if (withoutBoost.length) tally.detail.push(`agree without the dissonant boost: ${withoutBoost.join(', ')}`)
  if (!tally.compared) tally.skip(tally.detail.join('; ') || 'no card with a value and a level')
  return tally
}

/** A weapon value as a number: "x16.4", "5.00%", "3m 0s" (the recogniser's "3m Os"), "39s", "33°", "180s", "30m", "0.50/s". */
function weaponNumber(text: string | undefined): { value: number, step: number } | null {
  if (!text) return null
  // The recogniser's O for a 0: "3m Os", "1O".
  const clean = text.trim().replace(/O(?=s\b)/g, '0').replace(/(\d)O/g, '$10').replace(/,/g, '')
  const duration = /^(\d+)m\s*(\d+)s\b/.exec(clean)
  if (duration) return { value: Number(duration[1]) * 60 + Number(duration[2]), step: 1 }
  const match = /(\d+)(?:\.(\d+))?/.exec(clean)
  if (!match) return null
  return { value: Number(`${match[1]}.${match[2] ?? '0'}`), step: 10 ** -(match[2]?.length ?? 0) }
}

/** The chart's weapon for a name: "Chain Lightning" is `chain_lightning`. */
function chartWeapon(name: string) {
  const key = name.toLowerCase().replace(/[^a-z]+/g, '_') as keyof typeof uwStoneChartData
  return (uwStoneChartData as Record<string, { name: string, stats: { name: string, levels: { level: number, value: string, cost: number | string }[] }[] }>)[key] ?? null
}

function checkWeapons(survey: Survey): Tally[] {
  const cost = new Tally('uwCost')
  const value = new Tally('uwValue')
  const newWeapon = new Tally('newWeapon')
  const tab = survey.tabs.find(t => t.tab === 'ultimate')
  if (!tab) return [cost.skip('the survey has no Ultimate tab'), value.skip('the survey has no Ultimate tab'), newWeapon.skip('the survey has no Ultimate tab')]
  cost.guess('a box\'s stones are the price of the level after the one it is at (as a Workshop card\'s price is)')
  value.guess('the chart is the bare ladder: a box whose value takes in a lab, relic or module shows more than the chart\'s value at its level')
  const weapons = tab.weapons ?? []
  const differs: string[] = []
  for (const weapon of weapons) {
    const chart = chartWeapon(weapon.name)
    if (!chart) { cost.detail.push(`${weapon.name}: not in uwStoneChartData`); continue }
    for (const box of weapon.stats) {
      const ladder = chart.stats[box.order]
      if (!ladder) continue
      const where = `${weapon.name} ${box.label ?? ladder.name}`
      const last = ladder.levels[ladder.levels.length - 1]!.level
      const byCost = box.maxed
        ? [last]
        : box.costStones == null ? [] : ladder.levels.filter(row => ladder.levels.find(next => next.level === row.level + 1)?.cost === box.costStones).map(row => row.level)
      const popUp = weapon.info?.stats[box.order]?.value
      if (popUp != null && box.value != null && weaponNumber(popUp)?.value !== weaponNumber(box.value)?.value) differs.push(`${where} ${box.value} (info ${popUp})`)
      if (box.maxed || box.costStones != null) {
        cost.add(where, byCost.length > 0, byCost.length > 0 ? 0 : Number.NaN, {
          weapon: weapon.name, stat: ladder.name, label: box.label, observed: box.maxed ? 'Max' : box.costStones, levels: byCost, file: weapon.info?.file,
        })
      }
      const shown = weaponNumber(box.value)
      if (byCost.length !== 1 || !shown) continue
      const row = ladder.levels.find(r => r.level === byCost[0])!
      const sdk = weaponNumber(row.value)
      if (!sdk) continue
      const agree = Math.abs(sdk.value - shown.value) <= shown.step / 2 + 1e-9
      value.add(where, agree, (sdk.value - shown.value) / shown.step, {
        weapon: weapon.name, stat: ladder.name, label: box.label, level: row.level, observed: box.value, predicted: row.value, popUpValue: popUp,
        levelsByValue: ladder.levels.filter(r => { const n = weaponNumber(r.value); return n != null && Math.abs(n.value - shown.value) <= shown.step / 2 + 1e-9 }).map(r => r.level),
        file: weapon.info?.file, errorUnit: 'last digit shown',
      })
    }
  }
  if (differs.length) value.detail.push(`the box and its weapon's info differ: ${differs.join(', ')}`)
  if (!cost.compared) cost.skip(cost.detail.join('; ') || 'no weapon box read')
  if (!value.compared) value.skip('no weapon box whose level its price settles')
  if (tab.newWeapon?.stones != null) {
    const sdk = getNextUltimateWeaponStoneCost(weapons.length)
    newWeapon.add(`after ${weapons.length} weapons`, sdk === tab.newWeapon.stones, sdk == null ? Number.NaN : tab.newWeapon.stones - sdk,
      { owned: weapons.length, observed: tab.newWeapon.stones, predicted: sdk, errorUnit: 'stones' })
  } else newWeapon.skip('the New Ultimate Weapon price was not read')
  return [cost, value, newWeapon]
}

function descriptionLines(survey: Survey): Record<string, unknown>[] {
  const lines: Record<string, unknown>[] = []
  for (const { tab, upgrade } of upgradesOf(survey)) {
    if (upgrade.info?.description) lines.push({ kind: 'description', tab, upgrade: upgrade.name, stat: upgrade.stat, text: upgrade.info.description })
  }
  for (const weapon of survey.tabs.find(t => t.tab === 'ultimate')?.weapons ?? []) {
    if (weapon.info?.description) lines.push({ kind: 'description', tab: 'ultimate', weapon: weapon.name, text: weapon.info.description })
  }
  return lines
}

// ── The table ────────────────────────────────────────────────────────────────────────────────

function printTable(name: string, tallies: Tally[], descriptions: number): void {
  const head = ['check', 'compared', 'matched', 'largest error', 'first off', 'detail']
  const body = tallies.map(t => t.skipped
    ? [t.check, '', '', '', '', `skipped: ${t.skipped}`]
    : [t.check, String(t.compared), String(t.matched), t.compared ? fmt(t.largest, 3) : '', t.first ?? '—', [...t.detail, ...t.guesses.map(g => `GUESS: ${g}`)].join(' | ')])
  const widths = head.slice(0, 5).map((h, i) => Math.max(h.length, ...body.map(r => r[i]!.length)))
  const line = (cells: string[]) => cells.map((c, i) => i < 5 ? c.padEnd(widths[i]!) : c).join('  ')
  process.stdout.write(`\n${name}  (${descriptions} descriptions written out: the SDK has no table of them)\n${line(head)}\n`)
  for (const row of body) process.stdout.write(`${line(row)}\n`)
}

// ── The command line ─────────────────────────────────────────────────────────────────────────

const dirs: string[] = []
let outDir: string | undefined
for (let i = 2; i < process.argv.length; i++) {
  if (process.argv[i] === '--out') outDir = process.argv[++i]
  else dirs.push(process.argv[i]!)
}
if (!dirs.length || (process.argv.includes('--out') && !outDir)) {
  process.stderr.write('usage: pnpm workshop-check <survey folder> [<survey folder>…] [--out <folder>]\n')
  process.exit(2)
}
if (outDir) mkdirSync(outDir, { recursive: true })

for (const dir of dirs) {
  const file = path.join(dir, 'workshop.json')
  if (!existsSync(file)) {
    process.stderr.write(`${dir}: no workshop.json, not a Workshop survey's folder${existsSync(dir) && readdirSync(dir).some(f => f === 'readings.jsonl') ? ' (it is a run: pnpm sdk-check)' : ''}\n`)
    continue
  }
  const survey = JSON.parse(readFileSync(file, 'utf8')) as Survey
  const root = exportRoot(dir, survey)
  const tallies: Tally[] = []
  const checks: [string, () => Tally[]][] = [
    ['maxLevel', () => [checkMaxLevels(survey)]],
    ['price', () => checkPrices(survey, root)],
    ['value', () => [checkValues(survey, root)]],
    ['uwCost', () => checkWeapons(survey)],
  ]
  for (const [name, check] of checks) {
    try {
      tallies.push(...check())
    }
    catch (error) {
      tallies.push(new Tally(name).skip(`failed: ${error instanceof Error ? error.message : String(error)}`))
    }
  }
  const descriptions = descriptionLines(survey)
  const lines: string[] = []
  if (survey.aborted) lines.push(JSON.stringify({ kind: 'survey', note: `the survey stopped early: ${survey.aborted}` }))
  for (const tally of tallies) for (const entry of tally.lines) lines.push(JSON.stringify(entry))
  for (const entry of descriptions) lines.push(JSON.stringify(entry))
  for (const tally of tallies) {
    lines.push(JSON.stringify(tally.skipped
      ? { kind: 'summary', check: tally.check, skipped: tally.skipped, ...(tally.guesses.length ? { guesses: tally.guesses } : {}) }
      : {
          kind: 'summary', check: tally.check, compared: tally.compared, matched: tally.matched, largestError: tally.largest,
          firstDisagreed: tally.first, detail: tally.detail, ...(tally.guesses.length ? { guesses: tally.guesses } : {}),
        }))
  }
  const target = outDir ? path.join(outDir, `${path.basename(path.resolve(dir))}-workshop-check.jsonl`) : path.join(dir, 'workshop-check.jsonl')
  writeFileSync(target, lines.join('\n') + '\n')
  printTable(path.basename(path.resolve(dir)), tallies, descriptions.length)
  process.stdout.write(`Written to ${target}\n`)
}
