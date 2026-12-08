/**
 * What sdk-check.ts and workshop-check.ts both use to hold what the game showed against the SDK:
 * a number as the screen writes it, whether a prediction is that number, the Workshop names that
 * are not the SDK's keys, and the account a Workshop row's value is computed with.
 */
import { dissonantBoostOfType, totalRelicBenefitByStat } from '@beardedunicorn/thetowersdk/mechanics'
import type { WorkshopScreenInput } from '@beardedunicorn/thetowersdk/mechanics'
import {
  readCardsFromSaveRoot,
  readDissonanceBoostWaveForTierType,
  readDissonanceBoostWavesByType,
  readLabLevelsBySlugFromSaveRoot,
  readModulesFromSaveRoot,
  readRelicsFromSaveRoot,
} from '@beardedunicorn/thetowersdk/save'

export const SUFFIX: Record<string, number> = { K: 1e3, M: 1e6, B: 1e9, T: 1e12, q: 1e15, Q: 1e18, s: 1e21, S: 1e24, O: 1e27, N: 1e30, D: 1e33 }

/**
 * A number as a card, a pop-up or a STATS row writes it, and what its last digit is worth:
 * "4.03M", "x1.0877 / m", "$163.05k", "31.50%", "346 [24.7%]". The first number in the text is
 * the one read; a lower-case k is the game's own spelling of K on the Cash rows.
 */
export function parseShown(text: string | undefined): { value: number, step: number } | null {
  if (text == null) return null
  const match = /(\d[\d,]*)(?:\.(\d+))?([KMBTqQsSOND]|k)?/.exec(text)
  if (!match) return null
  // Anything else straight after the number ("199.98฿") is a misreading, not a unit the game writes.
  const next = text[match.index + match[0].length]
  if (next != null && !/[\s%\])/]/.test(next)) return null
  const unit = match[3] ? SUFFIX[match[3] === 'k' ? 'K' : match[3]] : 1
  if (!unit) return null
  const decimals = match[2]?.length ?? 0
  return { value: Number(`${match[1]!.replace(/,/g, '')}.${match[2] ?? '0'}`) * unit, step: unit / 10 ** decimals }
}

/**
 * Whether a predicted value is what the game wrote, cut or rounded to the digits it showed. The
 * game cuts the Wave Info panel; on cards, pop-ups and STATS it is not settled which, so either is
 * taken and the one that fits is said.
 */
export function shownAgrees(predicted: number, shown: { value: number, step: number }): { ok: boolean, how: 'cut' | 'round' | 'both' | null, error: number } {
  const tolerance = shown.step * 1e-6
  const cut = predicted >= shown.value - tolerance && predicted < shown.value + shown.step - tolerance
  const round = Math.abs(predicted - shown.value) <= shown.step / 2 + tolerance
  return { ok: cut || round, how: cut && round ? 'both' : cut ? 'cut' : round ? 'round' : null, error: (predicted - shown.value) / shown.step }
}

/** Cards whose name is not the `WORKSHOP_DATA` key. */
export const CARD_TO_WORKSHOP: Record<string, string> = {
  'Attack Range': 'Range',
  'Defense %': 'Defense Percent',
  'Thorn Damage': 'Thorns',
}

/**
 * What the account adds to a Workshop row, from an export's root, in the shape
 * `computeWorkshopScreenValue` takes; a string saying why when a part cannot be read. `guess`
 * is told each rule chosen here that no SDK export settles.
 */
export function workshopScreenAccountFromRoot(root: Record<string, unknown>, tier: number, tournament: boolean,
                                              guess: (rule: string) => void): Omit<WorkshopScreenInput, 'stat' | 'level'> | string {
  const cards = readCardsFromSaveRoot(root)
  const relics = readRelicsFromSaveRoot(root)
  const modules = readModulesFromSaveRoot(root)
  if (!cards || !relics || !modules) return 'the export has no cards, relics or modules'
  const labLevels = readLabLevelsBySlugFromSaveRoot(root)
  guess('modules: every effect id the save lists for an equipped primary module is passed as in effect; the SDK has no export of the levels that open a slot')
  const boostWaves = readDissonanceBoostWavesByType(root)
  const boost = (type: 'attack' | 'defense') => tournament
    ? 1
    : dissonantBoostOfType(type, readDissonanceBoostWaveForTierType(boostWaves, tier, type), boostWaves[type], labLevels[`dissonant_echo_${type}`] ?? 0)
  if (tournament) guess('a tournament battle is given no dissonant boost')
  return {
    labLevels,
    relicBenefitByStat: totalRelicBenefitByStat(relics.relics.filter(r => r.state === 'unlocked' || (r.state == null && r.unlocked)).map(r => r.index)),
    cards: cards.equippedCards.filter(c => c.slug).map(c => ({ slug: c.slug!, level: c.level, active: c.active })),
    modules: modules.equipped
      .filter(m => m.role === 'primary' && m.rarityLabel && m.level != null)
      .map(m => ({ category: m.category, rarityLabel: m.rarityLabel!, level: m.level!, substatEffectIds: m.effects.filter(id => id >= 0), role: m.role })),
    dissonantBoost: { attack: boost('attack'), defense: boost('defense') },
  }
}
