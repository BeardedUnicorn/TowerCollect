/**
 * What the account has under way and what is worth doing next, from the game's export, as one line
 * of JSON for the agent (`machine.ts` `account`): the lab slots, and what a Dissonant run of each
 * tab is worth on each tier, which labs and other buys add the most coins a day, and the speed-ups
 * the cells earned keep up, what is worth most in each slot as it comes free, and what opens next.
 *
 * Every figure is TheTowerSDK's. Two kinds of them are not alike: the boosts of Dissonant runs are
 * the game's own formula (the Total Coin Bonus they are a row of matched on 187 of 187 readings),
 * and the coins a day are its estimate, from this account's last runs.
 *
 * It reads the export and nothing else, and writes nothing.
 *
 * The coins, cells, stones and the rest in hand are said only when asked for (`--in-hand`): an agent of before
 * 2026-12-17 runs this file too when it is pulled under it, and sends the database all it is told.
 *
 *   tsx account.ts [--in-hand] [export.json]
 */
import { readFileSync } from 'node:fs'

import { getTournamentRewardsForLeague, MILESTONE_REWARD_ROWS, MILESTONE_WAVES, TIER_UNLOCK_REQUIREMENT_ROWS, TOURNAMENT_PROMOTION_RULES } from '@beardedunicorn/thetowersdk/data'
import { dissonantBoostOfType, labCoinCostToReachLevel, labDurationDaysToReachLevel, ultimateWeaponStats, ultimateWeaponStoneCost } from '@beardedunicorn/thetowersdk/mechanics'
import { decodePlayerInfoSaveBytes, findToolExport } from '@beardedunicorn/thetowersdk/node'
import {
  checkCoinModelFromSave,
  forecastIncomeFromSave,
  planCellBudgetFromSave,
  priceDissonancePaybackFromSave,
  rankSpendsFromSave,
  readDissonanceBoostWavesByType,
  readExportInfoFromSaveRoot,
  readLabLevelsBySlugFromSaveRoot,
  readLabsFromSaveRoot,
  readMilestonesFromSaveRoot,
  readTierRecordsFromSaveRoot,
  readTournamentsFromSaveRoot,
  readUltimateWeaponsFromSaveRoot,
  readWorkshopUnlocksFromSaveRoot,
  readCurrenciesFromSaveRoot,
  scheduleLabsFromSave,
  UW_SAVE_SLOT_WEAPON_NAMES,
} from '@beardedunicorn/thetowersdk/save'

import { forPhones, slowDays, type Account, type AccountBuy, type AccountDissonant, type AccountLab, type AccountLeague, type AccountMilestone, type AccountNextLab, type AccountPlannedLab, type AccountUnlock, type AccountUnranked, type AccountWeapon } from './remote/protocol/account.ts'

/** The tabs as a start names them, and as the SDK does. */
const tabs = [['attack', 'attack'], ['defense', 'defense'], ['utility', 'utility'], ['weapons', 'uw']] as const
const echoLabs = { attack: 'dissonant_echo_attack', defense: 'dissonant_echo_defense', utility: 'dissonant_echo_utility', uw: 'dissonant_echo_ultimate_weapons' } as const
/** The waves a Dissonant run is priced at: past 5,000 nothing more is gained. */
const waves = [1000, 1500, 2000, 2500, 3000, 3500, 4000, 4500, 5000]

export function accountOf(root: Record<string, unknown>, timeZone?: string): Account | null {
  const info = readExportInfoFromSaveRoot(root)
  const exportedAt = Date.parse(info?.exportedAt ?? '')
  if (!Number.isFinite(exportedAt)) return null
  const account: Account = { exportedAt, ...(info?.versionNumber != null && !info.checked ? { sdkBehind: true } : {}) }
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

  const top = topTierOf(readTierRecordsFromSaveRoot(root)?.tiers ?? [])
  if (top !== null) account.topTier = top

  const made = spendingOf(root)
  const levels = readLabLevelsBySlugFromSaveRoot(root)
  const bests = readDissonanceBoostWavesByType(root)
  if (bests) {
    const farmed = priceDissonancePaybackFromSave({ save: root, waves, ...(made ? { forecast: made.forecast } : {}) })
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

  const inHand = made?.forecast.coins
  const next = nextLabsOf(made?.labQueue ?? [], inHand ?? undefined)
  if (next.length > 0) account.nextLabs = next
  const buys = (made?.coinQueue ?? []).filter((each) => each.gainPerDay.likely > 0).map((each) => buyOf(each, made?.warnings ?? [], root, account.labs ?? [], inHand ?? undefined))
  if (buys.length > 0) account.nextBuys = buys
  if (made) {
    const { plan, keptUp } = planOf(root, made, timeZone)
    if (plan.length > 0) account.labPlan = plan
    for (const lab of account.labs ?? []) {
      const at = keptUp.get(lab.slot)
      if (lab.endsAt != null && at != null && at < lab.endsAt - 5 * 60_000) lab.keptEndsAt = at
    }
  }
  const unranked = made ? [...unrankedOf(made.notRanked), { name: 'Workshop survival levels', why: 'reckoning the waves they add takes a minute of this Mac at work, with a capture running' }] : []
  if (unranked.length > 0) account.unranked = unranked
  const { stones, gems, medals, bits, keys } = readCurrenciesFromSaveRoot(root)?.balances ?? {}
  const unlocks = unlocksOf(root, inHand ?? undefined, stones)
  if (unlocks.length > 0) account.unlocks = unlocks
  const weapons = weaponsOf(root)
  if (weapons.length > 0) account.weapons = weapons
  const milestones = milestonesOf(root, account.topTier)
  if (milestones.length > 0) account.milestones = milestones
  const leagues = leaguesOf(root)
  if (leagues.length > 0) account.leagues = leagues
  const kept = made?.boostPolicy
  if (kept && kept.policy.length > 0) {
    const slots = (policy: typeof kept.policy) => policy.map((each) => ({ slot: each.slot + 1, boost: each.multiplier }))
    account.boosts = {
      slots: slots(kept.policy), cellsADay: Math.round(kept.cellsPerDay), earned: Math.round(kept.income.median),
      earnedLow: Math.round(kept.income.p25), ...(made.leanPolicy ? { leanSlots: slots(made.leanPolicy) } : {}),
    }
  }
  const perDay = made?.forecast.coinsPerDay
  if (made && perDay?.median) {
    account.coinsPerDay = Math.round(perDay.median)
    account.coinsPerDayBand = [Math.round(perDay.p25), Math.round(perDay.p75)]
    if (made.forecast.hoursPerDay) account.hoursPerDay = round(made.forecast.hoursPerDay, 1)
    account.hoursOverDays = round(made.days, 1)
  }
  if (inHand != null && made?.forecast.cells != null) {
    const more = Object.entries({ stones, gems, medals, bits, keys }).filter((each): each is [string, number] => each[1] != null).map(([name, value]) => [name, Math.round(value)])
    account.balances = { coins: Math.round(inHand), cells: Math.round(made.forecast.cells), ...Object.fromEntries(more) }
  }
  return account
}

/** The hours a day are counted over the last week, or the days the export's runs go back where that is less. */
const mostDays = 7

/** What the account earns, and what is worth buying with it: TheTowerSDK's planner in its parts, with the
 * hours a day of battle counted over more than the last day.
 *
 * `planSpendingFromSave` does the same by the last day alone, which one night with the game closed halves. And its own
 * figure over a week is not to be used: it is over seven days whatever the runs cover, and an export keeps
 * thirty. Those of 2026-12-21 went back 4.95 days, and it said 13.2 hours a day of an account that had run 18.7. */
export function spendingOf(root: Record<string, unknown>) {
  const first = forecastIncomeFromSave({ save: root })
  if (!first) return null
  const days = Math.min(mostDays, Math.max(1, first.uptime.at(-1)?.days ?? 1))
  const forecast = forecastIncomeFromSave({ save: root, uptimeDays: days }) ?? first
  const coinModel = checkCoinModelFromSave({ save: root })
  // (The Workshop's survival levels are left out: fitting them takes a minute, with a capture running.)
  const ranking = rankSpendsFromSave({
    save: root, forecast, coinModel, passThrough: coinModel?.passThrough ?? 1, include: ['lab', 'enhancement', 'module', 'unlock', 'dissonant-run'],
  })
  const budget = (cellsPerDay: typeof forecast.cellsPerDay) => planCellBudgetFromSave({ save: root, forecast: { ...forecast, cellsPerDay }, labValues: ranking?.runningGainPerSlotHour })
  const low = forecast.cellsPerDay?.p25
  return {
    days, forecast, labQueue: ranking?.labQueue ?? [], coinQueue: ranking?.coinQueue ?? [], notRanked: ranking?.notRanked ?? [], warnings: ranking?.warnings ?? [],
    boostPolicy: budget(forecast.cellsPerDay),
    // What the cells of a lean run keep up: a quarter of them earn less.
    leanPolicy: low == null ? null : budget({ p25: low, median: low, p75: low })?.policy ?? null,
  }
}

type Made = NonNullable<ReturnType<typeof spendingOf>>

/** The labs worth most next, as the SDK ranks them. Its slot hours are at the account's lab speed already: until
 * 2026-12-18 they were divided by it once more, and Spotlight Coin Bonus 19, which takes 288 hours, stood at 123. */
export function nextLabsOf(labQueue: Made['labQueue'], inHand?: number): AccountNextLab[] {
  return labQueue.filter((each) => each.lab && each.toLevel != null && each.gainPerDay.likely > 0).map((each) => ({
    name: each.lab!, level: each.toLevel!, coins: each.totalCoins, hours: Math.round(each.totalSlotHours), gain: Math.round(each.gainPerDay.likely),
    ...(each.paybackDays != null ? { paybackDays: round(each.paybackDays, 1) } : {}),
    ...(inHand != null ? { covered: inHand >= each.totalCoins } : {}),
  }))
}

/** Something coins buy, with what must be had first. The SDK counts a lab that stands in its way at its full
 * price, though it is in a slot and paid for (4.34B of the 59.34B of 2026-12-17), and names a milestone
 * without looking whether it is claimed: both are looked at here. */
export function buyOf(each: Pick<Made['coinQueue'][number], 'candidate' | 'totalCoins' | 'gainPerDay' | 'gates'>, warnings: readonly string[], root: Record<string, unknown>, labs: readonly AccountLab[], inHand?: number): AccountBuy {
  const gates = each.gates ?? []
  const paid = gates.filter((gate) => labs.some((lab) => lab.name && gate.name === `${lab.name} lab`))
  const coins = each.totalCoins - paid.reduce((sum, gate) => sum + (gate.coins ?? 0), 0)
  // What the SDK says of the buy that it does not check, but for a milestone the export has as claimed.
  const plain = each.candidate.replace(/ \d+ → \d+$/, '')
  const said = warnings.filter((one) => one.includes(plain) && !claimed(root, one)).map((one) => one.replace(`the ${plain} also needs `, ''))
  const first = [...gates.filter((gate) => !paid.includes(gate)).map((gate) => gate.name), ...said]
  const { low, likely } = each.gainPerDay
  return {
    name: each.candidate, coins, gain: Math.round(likely), paybackDays: round(coins / likely, 1),
    ...(low > 0 && low < likely ? { paybackDaysAtMost: round(coins / low, 1) } : {}),
    ...(inHand != null ? { covered: inHand >= coins } : {}),
    ...(first.length > 0 ? { first } : {}),
    ...(paid.length > 0 ? { afterLab: paid[0].name.replace(/ lab$/, '') } : {}),
  }
}

/** Whether a warning is of a milestone that the export has as claimed. */
function claimed(root: Record<string, unknown>, warning: string): boolean {
  const named = /Tier (\d+) wave (\d+) milestone/.exec(warning)
  if (!named) return false
  const slot = MILESTONE_WAVES.indexOf(Number(named[2]))
  return slot >= 0 && (readMilestonesFromSaveRoot(root)?.tiers.find((each) => each.tier === Number(named[1]))?.claimedSlots.includes(slot) ?? false)
}

/** What is worth most in each slot as it comes free, within two weeks: TheTowerSDK's schedule, made of the
 * labs that make up for their coins in a month (`slowDays`). Its own has the slow ones too, by the coins
 * each hour of a slot adds, whatever they cost. And when the lab in each slot is done (`keptUp`), by slot.
 *
 * Both with the speed-ups the cells earned keep up bought again as they end. Until 2026-12-17 none was: but in the
 * 2,617 exports kept from 2026-12-05 on, four slots of five always had one and the fifth in 93 of 100, and Coins /
 * Kill Bonus 67, put at the 15th, was done on the 11th.
 *
 * Last in the queue is the next level of Labs Speed: nobody has worked it out in coins, so it goes only where
 * no lab that has been is left. */
export function planOf(root: Record<string, unknown>, made: Pick<Made, 'labQueue'> & { boostPolicy: { policy: Array<{ slot: number; multiplier: number }> } | null }, timeZone?: string): { plan: AccountPlannedLab[]; keptUp: Map<number, number> } {
  const ranked = made.labQueue.flatMap((each) => (each.lab && each.toLevel != null ? [{ ...each, lab: each.lab, toLevel: each.toLevel }] : []))
  const queue = ranked.filter((each) => each.gainPerDay.likely > 0 && each.paybackDays != null && each.paybackDays <= slowDays)
  const speed = labsSpeedOf(root)
  const policy = made.boostPolicy?.policy ?? []
  const schedule = scheduleLabsFromSave({
    save: root, horizonDays: 14, ...(timeZone ? { timeZone } : {}), labQueue: [...queue.map(({ lab, toLevel }) => ({ lab, toLevel })), ...(speed ? [{ lab: speed.lab, toLevel: speed.level }] : [])],
    ...(policy.length > 0 ? { boostPolicy: policy } : {}),
  })
  const first = new Map<number, AccountPlannedLab>(), keptUp = new Map<number, number>()
  const minute = (time: string) => Math.round(Date.parse(time) / 60_000) * 60_000
  for (const row of schedule?.rows ?? []) {
    if (row.start === null) {
      if (policy.length > 0) keptUp.set(row.slot + 1, minute(row.finish))
      continue
    }
    if (first.has(row.slot + 1)) continue
    const known = queue.find((each) => each.lab === row.lab && each.toLevel === row.toLevel)
    // (A lab left with nothing queued goes on with its own next level, which may be a slow one.)
    const slow = ranked.find((each) => each.lab === row.lab && each.toLevel === row.toLevel && each !== known && (each.paybackDays ?? Infinity) > slowDays)
    if (slow) continue
    first.set(row.slot + 1, {
      slot: row.slot + 1, name: row.lab, level: row.toLevel, startsAt: minute(row.start), endsAt: minute(row.finish), coins: Math.round(row.coinsNeeded),
      ...(known ? { gain: Math.round(known.gainPerDay.likely), paybackDays: round(known.paybackDays!, 1) } : {}),
      ...(speed && row.lab === speed.lab && row.toLevel === speed.level ? { faster: speed.faster } : {}),
    })
  }
  return { plan: [...first.values()].sort((a, b) => a.slot - b.slot), keptUp }
}

/** The next level of Labs Speed that is in no slot, and how much faster every lab goes with it (0.009 for 0.9%). Null
 * with none left, or where the export does not say what level it is at. */
function labsSpeedOf(root: Record<string, unknown>): { lab: string; level: number; faster: number } | null {
  const lab = 'Labs Speed'
  const has = readLabLevelsBySlugFromSaveRoot(root)?.labs_speed
  if (has == null) return null
  const running = readLabsFromSaveRoot(root)?.activeQueue.some((slot) => slot.active && slot.research?.displayName === lab) ?? false
  const level = has + (running ? 2 : 1)
  // (One lab's time at each speed: the SDK's own, and the same share of any other's.)
  const days = (at: number) => labDurationDaysToReachLevel('Coins / Kill Bonus', 1, { labSpeedLabLevel: at })
  const before = days(level - 1), after = days(level)
  return labCoinCostToReachLevel(lab, level) == null || !before || !after ? null : { lab, level, faster: round(before / after - 1, 4) }
}

/** The next ultimate weapon, and the next button of each Workshop tab that opens something. */
function unlocksOf(root: Record<string, unknown>, coins: number | undefined, stones: number | null | undefined): AccountUnlock[] {
  const unlocks: AccountUnlock[] = []
  const weapons = readUltimateWeaponsFromSaveRoot(root)
  if (weapons?.nextUnlockStoneCost != null) {
    unlocks.push({ kind: 'weapon', currency: 'stones', name: `Ultimate Weapon ${(weapons.ownedCount ?? 0) + 1}`, price: weapons.nextUnlockStoneCost, ...(stones != null ? { covered: stones >= weapons.nextUnlockStoneCost } : {}) })
  }
  const next = Object.values(readWorkshopUnlocksFromSaveRoot(root)?.nextUnlock ?? {}).filter((each) => each !== null).sort((a, b) => a.coins - b.coins)
  for (const each of next) unlocks.push({ kind: 'workshop', currency: 'coins', name: each.stats.join(', '), price: each.coins, ...(coins != null ? { covered: coins >= each.coins } : {}) })
  return unlocks
}

/** What the next level of each stat of the weapons owned costs in stones. None is said to be better than another:
 * nobody has worked out what a level adds. */
function weaponsOf(root: Record<string, unknown>): AccountWeapon[] {
  return (readUltimateWeaponsFromSaveRoot(root)?.slots ?? []).filter((slot) => slot.unlocked).flatMap((slot) => {
    const name = UW_SAVE_SLOT_WEAPON_NAMES[slot.slotIndex]
    if (!name) return []
    // (The last of a weapon's stats is its Plus, which the export has apart and which is priced otherwise.)
    const names = ultimateWeaponStats(name)
    const stats = slot.baseStatLevels.flatMap((level, index) => {
      const stones = names[index] == null ? null : ultimateWeaponStoneCost(name, names[index], level + 1)
      return stones == null ? [] : [{ name: names[index], level: level + 1, stones }]
    })
    return stats.length > 0 ? [{ name, stats }] : []
  })
}

/** The most milestones that are said. */
const mostMilestones = 5

/** The milestones nearest to be had: of each tier unlocked (`top` the highest) the next one not claimed, and the next
 * that pays stones where that is another. First those the best wave has reached and that only wait to be claimed,
 * then those that pay stones, then the rest; and in each the one the best wave is nearest to, by its share of the way.
 *
 * Stones come before the rest because they are what the next Ultimate Weapon waits for. On 2026-12-26 Tier 12's
 * wave 750 (15 Stones) stood three waves past the best of 747, and nothing here said so. Whether a run would get
 * there is not worked out: the share of the way says nothing of how much harder the last of it is. */
export function milestonesOf(root: Record<string, unknown>, top: number | undefined): AccountMilestone[] {
  const read = readMilestonesFromSaveRoot(root)
  // (With another number of rewards to a tier than TheTowerSDK's table has, a slot is not known to be its wave.)
  if (!read || read.slotsPerTier !== MILESTONE_WAVES.length || top == null) return []
  const bests = new Map((readTierRecordsFromSaveRoot(root)?.tiers ?? []).map((each) => [each.tier, each.highestWave ?? 0]))
  const found: Array<AccountMilestone & { stones: boolean }> = []
  for (let tier = 1; tier <= top; tier++) {
    const has = read.tiers.find((each) => each.tier === tier)?.claimedSlots ?? []
    const best = bests.get(tier) ?? 0
    const open = MILESTONE_WAVES.filter((_, slot) => !has.includes(slot)).flatMap((wave) => {
      const rewards = MILESTONE_REWARD_ROWS.filter((row) => row.tier === tier && row.track === 'standard' && row.wave === wave).map((row) => row.reward)
      if (rewards.length === 0) return []
      return [{ tier, wave, best, reward: rewards.join(' and '), stones: rewards.some((each) => / Stones$/.test(each)), ...(best >= wave ? { reached: true as const } : {}) }]
    })
    found.push(...new Set([open[0], open.find((each) => each.stones)].filter((each) => each !== undefined)))
  }
  const place = (each: (typeof found)[number]) => (each.reached ? 0 : each.stones ? 1 : 2)
  return found.sort((a, b) => place(a) - place(b) || b.best / b.wave - a.best / a.wave || a.tier - b.tier).slice(0, mostMilestones).map(({ stones: _stones, ...each }) => each)
}

/** The league played in and those of the last results: who goes up and down in each, and what each rank is paid. */
function leaguesOf(root: Record<string, unknown>): AccountLeague[] {
  const read = readTournamentsFromSaveRoot(root)
  const names = new Set([read?.league, ...(read?.records ?? []).slice(-8).map((each) => each.league)])
  return TOURNAMENT_PROMOTION_RULES.filter((rule) => names.has(rule.league)).map((rule): AccountLeague => ({
    name: rule.league,
    ...(rule.promotesTo ? { up: { to: rule.promotesTo, rank: rule.promotedRankMax } } : {}),
    ...(rule.demotesTo && rule.demotedRankMin != null ? { down: { to: rule.demotesTo, rank: rule.demotedRankMin } } : {}),
    prizes: getTournamentRewardsForLeague(rule.league).map((row) => {
      const [from, to = from] = row.rank.split('-').map(Number)
      return { from, to, stones: row.stones, gems: row.gems, ...(row.keys > 0 ? { keys: row.keys } : {}) }
    }),
  }))
}

/** What the SDK gave no worth, with its reason: but for what the account cannot buy (not opened yet, or at its last
 * level), and what is said elsewhere here. */
export function unrankedOf(notRanked: ReadonlyArray<{ candidate: string; reason: string }>): AccountUnranked[] {
  return notRanked
    .filter(({ candidate, reason }) => !/^already at|milestone|not unlocked|no assist module|no Galaxy Compressor/.test(reason) && !/^(Dissonant run|In-run upgrades)/.test(candidate))
    // (The perks are left out by the way it is asked, and not by anything in the account: its own words say they "are off".)
    .map(({ candidate, reason }) => ({ name: candidate, why: /perks are off/.test(reason) ? 'it goes by the perks a run takes, which this reckoning leaves out' : reason }))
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

/**
 * The highest tier the export says is unlocked: each tier by the wave its row asks of the one before
 * (TIER_UNLOCK_REQUIREMENT_ROWS: 100 waves, 300 from Tier 16), as far as that holds without a break, and never less
 * than a tier a battle was begun on. Null for an export with no record of any tier. (Start says of a tier past it
 * that it may not come up: the capture ends with no battle started when one does not.)
 */
export function topTierOf(records: Array<{ tier: number; highestWave: number | null; roundsStarted?: number | null }>): number | null {
  if (records.length === 0) return null
  const best = new Map(records.map((each) => [each.tier, each.highestWave ?? 0]))
  let open = 1
  for (const row of TIER_UNLOCK_REQUIREMENT_ROWS) {
    if (row.requiredPreviousTier === null || row.requiredWave === null) continue
    if (row.tier !== open + 1 || (best.get(row.requiredPreviousTier) ?? 0) < row.requiredWave) continue
    open = row.tier
  }
  const begun = records.filter((each) => (each.roundsStarted ?? 0) > 0).reduce((most, each) => Math.max(most, each.tier), 0)
  return Math.max(open, begun)
}
