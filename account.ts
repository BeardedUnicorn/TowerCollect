/**
 * What the account has under way and what is worth doing next, from the game's export, as one line
 * of JSON for the agent (`machine.ts` `account`): the lab slots, and what a Dissonant run of each
 * tab is worth on each tier, which labs and other buys add the most coins a day, and the speed-ups
 * the cells earned keep up.
 *
 * Every figure is TheTowerSDK's. Two kinds of them are not alike: the boosts of Dissonant runs are
 * the game's own formula (the Total Coin Bonus they are a row of matched on 187 of 187 readings),
 * and the coins a day are its estimate, from this account's last runs.
 *
 * It reads the export and nothing else, and writes nothing.
 *
 * The coins and cells in hand are said only when asked for (`--in-hand`): an agent of before
 * 2026-12-17 runs this file too when it is pulled under it, and sends the database all it is told.
 *
 *   tsx account.ts [--in-hand] [export.json]
 */
import { readFileSync } from 'node:fs'

import { dissonantBoostOfType } from '@beardedunicorn/thetowersdk/mechanics'
import { decodePlayerInfoSaveBytes, findToolExport } from '@beardedunicorn/thetowersdk/node'
import {
  planSpendingFromSave,
  priceDissonancePaybackFromSave,
  readDissonanceBoostWavesByType,
  readExportInfoFromSaveRoot,
  readLabLevelsBySlugFromSaveRoot,
  readLabsFromSaveRoot,
} from '@beardedunicorn/thetowersdk/save'

import { forPhones, type Account, type AccountBuy, type AccountDissonant, type AccountLab } from './remote/protocol/account.ts'

/** The tabs as a start names them, and as the SDK does. */
const tabs = [['attack', 'attack'], ['defense', 'defense'], ['utility', 'utility'], ['weapons', 'uw']] as const
const echoLabs = { attack: 'dissonant_echo_attack', defense: 'dissonant_echo_defense', utility: 'dissonant_echo_utility', uw: 'dissonant_echo_ultimate_weapons' } as const
/** The waves a Dissonant run is priced at: past 5,000 nothing more is gained. */
const waves = [1000, 1500, 2000, 2500, 3000, 3500, 4000, 4500, 5000]

export function accountOf(root: Record<string, unknown>, timeZone?: string): Account | null {
  const exportedAt = Date.parse(readExportInfoFromSaveRoot(root)?.exportedAt ?? '')
  if (!Number.isFinite(exportedAt)) return null
  const account: Account = { exportedAt }
  const after = (seconds: number) => Math.round((exportedAt + seconds * 1000) / 60_000) * 60_000

  const read = readLabsFromSaveRoot(root)
  // (An export that leaves the queue out says nothing of the slots: they are not said to be idle.)
  if (read && read.hasActiveQueueData !== false) {
    // The first slot is every account's, and is not counted in what was unlocked.
    const owned = (read.labsUnlocked ?? 0) + 1
    account.labs = read.activeQueue.filter((slot) => slot.slotIndex < owned).map((slot): AccountLab => {
      const name = slot.research?.displayName
      if (!slot.active || !name) return { slot: slot.slotIndex + 1 }
      const boosted = (slot.speedUp ?? 1) > 1 && (slot.speedUpRemainingSeconds ?? 0) > 0
      return {
        slot: slot.slotIndex + 1, name, level: (slot.research?.level ?? 0) + 1,
        ...(slot.remainingSecondsWithSpeedUp != null ? { endsAt: after(slot.remainingSecondsWithSpeedUp) } : {}),
        ...(boosted ? { boost: slot.speedUp!, boostEndsAt: after(slot.speedUpRemainingSeconds!) } : {}),
      }
    })
  }

  const levels = readLabLevelsBySlugFromSaveRoot(root)
  const bests = readDissonanceBoostWavesByType(root)
  if (bests) {
    const farmed = priceDissonancePaybackFromSave({ save: root, waves })
    const dissonant: AccountDissonant[] = []
    for (const [tab, type] of tabs) {
      const all = bests[type]
      for (let tier = 1; tier < all.length; tier++) {
        // The tiers a Dissonant run was made on, whatever its tab, and the one farmed.
        if (tier !== farmed?.tier && !tabs.some(([, each]) => (bests[each][tier] ?? 0) > 0)) continue
        const wave = all[tier] ?? 0
        const boostAt = (reached: number) => dissonantBoostOfType(type, reached, all.map((each, at) => (at === tier ? reached : each)), levels?.[echoLabs[type]] ?? 0)
        const boost = boostAt(wave)
        const rows = waves.filter((each) => each > wave).map((each) => {
          const days = type === 'utility' && tier === farmed?.tier ? farmed.rows.find((row) => row.wave === each)?.paybackDays : null
          return { wave: each, gain: round(boostAt(each) / boost - 1, 4), ...(days != null ? { days: round(days, 1) } : {}) }
        })
        dissonant.push({ tier, tab, wave, boost: round(boost, 3), ...(rows.length > 0 ? { rows } : {}) })
      }
    }
    if (dissonant.length > 0) account.dissonant = dissonant
  }

  const made = planSpendingFromSave({ save: root, includeSurvival: false, ...(timeZone ? { timeZone } : {}) })
  const speed = made?.labSchedule?.labSpeed || 1
  const inHand = made?.coins
  const paid = (each: { totalCoins: number; paybackDays: number | null }) => ({
    ...(each.paybackDays != null ? { paybackDays: round(each.paybackDays, 1) } : {}),
    ...(inHand != null ? { covered: inHand >= each.totalCoins } : {}),
  })
  const next = (made?.labQueue ?? []).filter((each) => each.lab && each.toLevel != null && each.gainPerDay.likely > 0)
    .map((each) => ({ name: each.lab!, level: each.toLevel!, coins: each.totalCoins, hours: Math.round(each.totalSlotHours / speed), gain: Math.round(each.gainPerDay.likely), ...paid(each) }))
  if (next.length > 0) account.nextLabs = next
  const buys = (made?.coinQueue ?? []).filter((each) => each.gainPerDay.likely > 0).map((each): AccountBuy => {
    // What must be had first: what the SDK prices in, and what it says of the buy that it does not check.
    const plain = each.candidate.replace(/ \d+ → \d+$/, '')
    const first = [...(each.gates ?? []).map((gate) => gate.name), ...(made?.warnings ?? []).filter((said) => said.includes(plain)).map((said) => said.replace(`the ${plain} also needs `, ''))]
    return { name: each.candidate, coins: each.totalCoins, gain: Math.round(each.gainPerDay.likely), ...paid(each), ...(first.length > 0 ? { first } : {}) }
  })
  if (buys.length > 0) account.nextBuys = buys
  const kept = made?.boostPolicy
  if (kept && kept.policy.length > 0) {
    account.boosts = { slots: kept.policy.map((each) => ({ slot: each.slot + 1, boost: each.multiplier })), cellsADay: Math.round(kept.cellsPerDay), earned: Math.round(kept.income.median) }
  }
  const perDay = made?.forecast?.coinsPerDay?.median
  if (perDay) account.coinsPerDay = Math.round(perDay)
  if (perDay && made?.forecast?.hoursPerDay) account.hoursPerDay = round(made.forecast.hoursPerDay, 1)
  if (inHand != null && made?.cells != null) account.balances = { coins: Math.round(inHand), cells: Math.round(made.cells) }
  return account
}

function round(value: number, digits: number): number {
  return Number(value.toFixed(digits))
}

if (process.argv[1] && import.meta.url.endsWith(encodeURI(process.argv[1].split('/').pop()!))) {
  const given = process.argv.slice(2)
  const file = given.find((each) => !each.startsWith('--')) ?? findToolExport().path
  if (!file) throw new Error('no export of the game was found')
  const account = accountOf(decodePlayerInfoSaveBytes(readFileSync(file)).parsedRoot, Intl.DateTimeFormat().resolvedOptions().timeZone)
  process.stdout.write(`${JSON.stringify(account && !given.includes('--in-hand') ? forPhones(account) : account)}\n`)
}
