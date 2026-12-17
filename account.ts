/**
 * What the account has under way and what is worth doing next, from the game's export, as one line
 * of JSON for the agent (`machine.ts` `account`): the lab slots, and what a Dissonant run of each
 * tab is worth on each tier, and which labs add the most coins a day.
 *
 * Every figure is TheTowerSDK's. Two kinds of them are not alike: the boosts of Dissonant runs are
 * the game's own formula (the Total Coin Bonus they are a row of matched on 187 of 187 readings),
 * and the coins a day are its estimate, from this account's last runs.
 *
 * It reads the export and nothing else, and writes nothing.
 *
 *   tsx account.ts [export.json]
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

import type { Account, AccountDissonant, AccountLab } from './remote/protocol/account.ts'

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
  const next = (made?.labQueue ?? []).filter((each) => each.lab && each.toLevel != null && each.gainPerDay.likely > 0)
    .map((each) => ({ name: each.lab!, level: each.toLevel!, coins: each.totalCoins, hours: Math.round(each.totalSlotHours / speed), gain: Math.round(each.gainPerDay.likely) }))
  if (next.length > 0) account.nextLabs = next
  const perDay = made?.forecast?.coinsPerDay?.median
  if (perDay) account.coinsPerDay = Math.round(perDay)
  return account
}

function round(value: number, digits: number): number {
  return Number(value.toFixed(digits))
}

if (process.argv[1] && import.meta.url.endsWith(encodeURI(process.argv[1].split('/').pop()!))) {
  const file = process.argv[2] ?? findToolExport().path
  if (!file) throw new Error('no export of the game was found')
  const account = accountOf(decodePlayerInfoSaveBytes(readFileSync(file)).parsedRoot, Intl.DateTimeFormat().resolvedOptions().timeZone)
  process.stdout.write(`${JSON.stringify(account)}\n`)
}
