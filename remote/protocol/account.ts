// What the account has under way and what is worth doing next, as `account.ts` (at the root) reads it
// from the game's export with TheTowerSDK. In the catalog (`Catalog.account`): the apps draw it, and
// work none of it out.

import type { DissonantChoice } from './protocol.ts';
import { figure } from './figures.ts';
import { clockOf } from './idle.ts';

/// A lab slot the account has. With no `name` it stands idle.
export interface AccountLab {
  /// From 1, as the game's Labs screen has them.
  slot: number;
  name?: string;
  /// The level it is at work on.
  level?: number;
  /// When that level is done (ms since 1970), its speed-up counted for as long as it runs.
  endsAt?: number;
  /// When it is done with the speed-ups the cells earned keep up bought again as they end, where that is
  /// sooner (since 2026-12-17). `endsAt` is with the one there is now left to end.
  keptEndsAt?: number;
  /// The speed-up on the slot (2 for x2), and when it ends.
  boost?: number;
  boostEndsAt?: number;
}

/// What Dissonant runs without a tab have given on a tier, and what one that gets further would.
export interface AccountDissonant {
  tier: number;
  tab: Exclude<DissonantChoice, 'keep'>;
  /// The best wave such a run has reached on the tier (0: none was made), and the boost it gave.
  wave: number;
  boost: number;
  /// The boost beside today's for a run that reaches each wave: 0.13 for 13% more. `days` is how long
  /// the coins take to make up for the farm's battle given up: for Utility, on the tier farmed. Absent
  /// at wave 5,000 and past it, where nothing more is gained.
  rows?: Array<{ wave: number; gain: number; days?: number }>;
}

/// A lab level worth its slot's time: what it costs, the hours it takes at the account's lab speed with
/// no speed-up on the slot, and the coins a day it is worked out to add. Research cannot be undone.
export interface AccountNextLab {
  name: string; level: number; coins: number; hours: number; gain: number;
  /// In how many days the gain makes up for the coins, and whether the coins in hand pay for it.
  paybackDays?: number;
  covered?: boolean;
}

/// A lab that takes more days than this to make up for its coins is slow: it is listed after the others, and
/// put into no slot. Gold Bot Duration stood first on 2026-12-17 for 86.8B coins of the 106.6B in hand and 82
/// days, and TheTowerSDK's own schedule gave it the next slot, and its second level 130.2B three days later.
export const slowDays = 30;

/// What is worth most in a slot once it is free: the first lab of the schedule TheTowerSDK makes of the labs
/// that are not slow. `paybackDays` is counted from when the level is done, and absent where the SDK
/// has not worked it out (it ranks each lab's next level alone). The times have the speed-ups the cells earned
/// keep up bought again as they end, as `keptEndsAt` has.
export interface AccountPlannedLab {
  slot: number; name: string; level: number;
  startsAt: number; endsAt: number;
  coins: number; gain?: number; paybackDays?: number;
  /// Of Labs Speed alone, which goes where no lab that pays back in coins is left: how much faster every lab
  /// goes with it (0.009 for 0.9%).
  faster?: number;
}

/// The next thing a currency opens, and whether what is in hand pays for it. What opening it would add is
/// not worked out by anybody.
export interface AccountUnlock { kind: 'weapon' | 'workshop'; currency: 'stones' | 'coins'; name: string; price: number; covered?: boolean }

/// Something else the coins could buy (an enhancement, say): what it costs in all, with what must be
/// had first counted in, and what that is. Kept apart from the labs: a lab is held back by its slot's
/// time, and these by coins alone. `paybackDaysAtMost` is by the least the SDK reckons it adds. `afterLab` is
/// a lab it waits for that is in a slot now, and so paid for: it is in neither `coins` nor `first`.
export interface AccountBuy { name: string; coins: number; gain: number; paybackDays?: number; paybackDaysAtMost?: number; covered?: boolean; first?: string[]; afterLab?: string }

/// The speed-up each slot can be kept at by the cells the account earns, what that costs a day, and the
/// cells a day it was set against. By the wiki's prices: none is read in the game.
///
/// `earned` is by the middle run of the latest ones. `earnedLow` is by a lean one (a quarter of them earn less), and
/// `leanSlots` is what that keeps up. (Both since 2026-12-21: that day's speed-ups took 83,040 of the 84,161 cells
/// the middle run makes a day, and were said to be kept up. By a lean run it is 38,305.)
export interface AccountBoosts {
  slots: Array<{ slot: number; boost: number }>; cellsADay: number; earned: number;
  earnedLow?: number; leanSlots?: Array<{ slot: number; boost: number }>;
}

/// A reward of a tier's milestones not claimed yet, of those every account has (a premium pass's are not said): the
/// wave it is for, the best wave reached on the tier, and what it is, in TheTowerSDK's words ("15 Stones").
/// `reached`: the best wave is there already, and it only waits to be claimed in the game.
export interface AccountMilestone { tier: number; wave: number; best: number; reward: string; reached?: true }

/// An ultimate weapon the account has, and what the next level of each of its stats costs in stones.
export interface AccountWeapon { name: string; stats: Array<{ name: string; level: number; stones: number }> }

/// A tournament league: the last rank that goes up from it and the first that goes down, where any does, and what
/// each rank is paid.
export interface AccountLeague {
  name: string;
  up?: { to: string; rank: number };
  down?: { to: string; rank: number };
  prizes: Array<{ from: number; to: number; stones: number; gems: number; keys?: number }>;
}

/// Something TheTowerSDK has no worth for, and why, in its words.
export interface AccountUnranked { name: string; why: string }

export interface Account {
  /// When the game wrote the export it was read from.
  exportedAt: number;
  labs?: AccountLab[];
  dissonant?: AccountDissonant[];
  nextLabs?: AccountNextLab[];
  /// Coins the account makes a day at the hours it runs: what the figures above were reckoned with.
  coinsPerDay?: number;
  /// The same by a lean run and by a good one: a quarter of the latest runs earn less than the first, and a quarter
  /// more than the second.
  coinsPerDayBand?: [number, number];
  /// The hours a day of battle that is reckoned at, and over how many days they were counted (up to a week; absent
  /// from an agent of before 2026-12-21, which counted the last day).
  hoursPerDay?: number;
  hoursOverDays?: number;
  nextBuys?: AccountBuy[];
  /// What is worth most in each slot as it comes free, for the slots that do within two weeks.
  labPlan?: AccountPlannedLab[];
  unlocks?: AccountUnlock[];
  weapons?: AccountWeapon[];
  /// The milestones nearest to be had (since 2026-12-26): those to claim, then those that pay stones, then the rest.
  milestones?: AccountMilestone[];
  leagues?: AccountLeague[];
  unranked?: AccountUnranked[];
  /// The game is of a build newer than any TheTowerSDK was checked against: its prices may have changed.
  sdkBehind?: boolean;
  boosts?: AccountBoosts;
  /// The highest tier the export says is unlocked: by the wave reached on the one before, as TheTowerSDK has the
  /// game's rule (100 waves, 300 from Tier 16), and never less than a tier a battle was begun on (since 2026-12-24).
  topTier?: number;
  /// What is in hand. This Mac's alone: `forPhones` takes it out.
  balances?: { coins: number; cells: number; stones?: number; gems?: number; medals?: number; bits?: number; keys?: number };
}

/// How soon a lab has made up for its coins. It is counted from when the level is done (its coins over what
/// it adds a day), and said so: the research comes on top.
export function paybackWords(days: number | null | undefined): string {
  if (days == null) return 'payback not worked out';
  if (days < 1) return 'paid back within a day of finishing';
  const whole = Math.round(days);
  return `paid back ${whole.toLocaleString('en-US')} ${whole === 1 ? 'day' : 'days'} after it finishes`;
}

/// When a lab is done, as far as is known: with its speed-ups bought again, or without where that time has gone by
/// and it is still at work.
export function doneAt(lab: AccountLab, now: number): number | undefined {
  return lab.keptEndsAt != null && lab.keptEndsAt > now ? lab.keptEndsAt : lab.endsAt;
}

/// Said wherever a lab is named to be begun: until 2026-12-21 only the Next moves said it, and not the plan,
/// Upcoming or the alerts.
export const forGood = 'cannot be undone';

/// What a planned lab is good for: how soon it is paid back or, of Labs Speed, what it does.
export function worthWords(plan: AccountPlannedLab): string {
  return plan.faster != null ? `makes every lab ${Number((plan.faster * 100).toFixed(1))}% faster, which nobody has worked out in coins` : paybackWords(plan.paybackDays);
}

/// How far ahead the plan looks (`account.ts`).
const planAheadMs = 14 * 24 * 60 * 60_000;

/// What is said of a slot the plan has nothing for, or null where that is not known: from an agent of before the
/// plan, and of a slot that comes free after the days it looks ahead.
export function noLabLeft(account: Account, lab: AccountLab): string | null {
  if (!account.labPlan || account.labPlan.some((each) => each.slot === lab.slot) || (lab.keptEndsAt ?? lab.endsAt ?? 0) > account.exportedAt + planAheadMs) return null;
  return `no lab is left for it that pays back in coins within ${slowDays} days`;
}

/// A lab of the plan in a line: "Death Wave Coin Bonus 14, 1.32B coins, paid back 3 days after it finishes".
const plannedWords = (lab: AccountPlannedLab) => `${lab.name} ${lab.level}, ${figure(lab.coins)} coins, ${worthWords(lab)}; it ${forGood}`;

/// The account as it may leave this Mac: without what is in hand (the player's choice of 2026-12-17).
/// Everything that goes to the database goes through here.
export function forPhones(account: Account): Account {
  const { balances: _balances, ...rest } = account;
  return rest;
}

/// A lab whose time was up this long before an export said another in its place was finished; one whose
/// time was not was taken out by the player, which is no news to them.
const doneWithin = 10 * 60_000;

export interface LabNews { title: string; body: string }

/// What has become of the lab slots between two exports, as a person is told it: a level done, and
/// what its slot does now; and a slot that stands idle, once, from an export that shows it empty.
/// (Whether the game goes on to a lab's next level by itself is not taken for granted: it is read.)
/// One rule for the phones' alerts and the Mac app's own.
export function labNews(before: Account | null | undefined, now: Account | null | undefined): LabNews[] {
  const news: LabNews[] = [];
  for (const slot of now?.labs ?? []) {
    const was = before?.labs?.find((each) => each.slot === slot.slot);
    // What is worth most there: now where it stands idle, else once what is in it is done.
    const plan = now!.labPlan?.find((each) => each.slot === slot.slot);
    const worth = !plan ? '' : slot.name ? ` After that, worth most there: ${plannedWords(plan)}.` : ` Worth most there: ${plannedWords(plan)}.`;
    if (was?.name && (was.name !== slot.name || was.level !== slot.level) && was.endsAt != null && was.endsAt <= now!.exportedAt + doneWithin) {
      news.push({ title: 'A lab is done', body: `${was.name} ${was.level} is done. ` + (slot.name ? `Slot ${slot.slot} goes on with ${slot.name} ${slot.level}.` : `Slot ${slot.slot} stands idle.`) + worth });
    } else if (!slot.name && (!was || was.name)) {
      news.push({ title: 'A lab slot stands idle', body: `Lab slot ${slot.slot} has nothing in it` + (worth ? `.${worth}` : '') });
    }
  }
  return news;
}

/// How long before the first of them ends the speed-ups are told of, how far ahead the others are
/// named with it, how old an export may be and still be gone by, and how far apart two readings may
/// put one end (each is worked out from its own export's seconds).
const boostTimes = { aheadMs: 60 * 60_000, withinMs: 10 * 60 * 60_000, freshMs: 60 * 60_000, sameMs: 10 * 60_000 };

/// A speed-up that has been told of: one bought again ends later, and is another.
export interface BoostTold { slot: number; endsAt: number }

/// The lab speed-ups about to end, told once: an hour before the first, with every other that ends in
/// the ten hours after, so that a night's five are one message and not five (with eight, the fifth of
/// 2026-12-17 would have been told at 04:47). Nothing on this Mac or
/// the phone said so until 2026-12-17, when the five of that day were to end between 22:10 and 05:46.
/// `told` is what was told before; the caller keeps what comes back.
export function boostNews(account: Account | null | undefined, told: BoostTold[], now: number): { news: LabNews | null; told: BoostTold[] } {
  const kept = told.filter((each) => each.endsAt > now - boostTimes.sameMs);
  // (An old export: the game is closed, or played on the phone, where they may have been bought again.)
  if (!account || now - account.exportedAt > boostTimes.freshMs) return { news: null, told: kept };
  const ending = (account.labs ?? [])
    .filter((lab) => lab.name && lab.boost && lab.boostEndsAt != null && lab.boostEndsAt > now && lab.boostEndsAt <= now + boostTimes.withinMs)
    .map((lab) => ({ slot: lab.slot, name: lab.name!, boost: lab.boost!, endsAt: lab.boostEndsAt! }))
    .filter((each) => !kept.some((other) => other.slot === each.slot && Math.abs(other.endsAt - each.endsAt) <= boostTimes.sameMs))
    .sort((a, b) => a.endsAt - b.endsAt);
  if (ending.length === 0 || ending[0].endsAt > now + boostTimes.aheadMs) return { news: null, told: kept };
  const one = ending.length === 1;
  return {
    news: {
      title: one ? 'A lab speed-up ends soon' : 'Lab speed-ups end soon',
      body: ending.map((each, at) => `${at === 0 ? 'The' : 'the'} x${each.boost} on ${each.name}${at === 0 ? ' ends' : ''} at ${clockOf(each.endsAt)}`).join(', '),
    },
    told: [...kept, ...ending.map(({ slot, endsAt }) => ({ slot, endsAt }))],
  };
}
