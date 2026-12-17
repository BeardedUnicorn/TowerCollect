// What the account has under way and what is worth doing next, as `account.ts` (at the root) reads it
// from the game's export with TheTowerSDK. In the catalog (`Catalog.account`): the apps draw it, and
// work none of it out.

import type { DissonantChoice } from './protocol.ts';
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

/// Something else the coins could buy (an enhancement, say): what it costs in all, with what must be
/// had first counted in, and what that is. Kept apart from the labs: a lab is held back by its slot's
/// time, and these by coins alone.
export interface AccountBuy { name: string; coins: number; gain: number; paybackDays?: number; covered?: boolean; first?: string[] }

/// The speed-up each slot can be kept at by the cells the account earns, what that costs a day, and the
/// cells a day it was set against. By the wiki's prices: none is read in the game.
export interface AccountBoosts { slots: Array<{ slot: number; boost: number }>; cellsADay: number; earned: number }

export interface Account {
  /// When the game wrote the export it was read from.
  exportedAt: number;
  labs?: AccountLab[];
  dissonant?: AccountDissonant[];
  nextLabs?: AccountNextLab[];
  /// Coins the account makes a day at the hours it runs: what the figures above were reckoned with.
  coinsPerDay?: number;
  /// The hours a day of battle that is reckoned at: the last day's.
  hoursPerDay?: number;
  nextBuys?: AccountBuy[];
  boosts?: AccountBoosts;
  /// The coins and cells in hand. This Mac's alone: `forPhones` takes them out.
  balances?: { coins: number; cells: number };
}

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
    if (was?.name && (was.name !== slot.name || was.level !== slot.level) && was.endsAt != null && was.endsAt <= now!.exportedAt + doneWithin) {
      news.push({ title: 'TowerCollect: a lab is done', body: `${was.name} ${was.level} is done. ` + (slot.name ? `Slot ${slot.slot} goes on with ${slot.name} ${slot.level}.` : `Slot ${slot.slot} stands idle.`) });
    } else if (!slot.name && (!was || was.name)) {
      news.push({ title: 'TowerCollect: a lab slot stands idle', body: `Lab slot ${slot.slot} has nothing in it.` });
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
      title: `TowerCollect: ${one ? 'a lab speed-up ends' : `${ending.length} lab speed-ups end`} soon`,
      body: `${ending.map((each) => `x${each.boost} on ${each.name} at ${clockOf(each.endsAt)}`).join(', ')}.`,
    },
    told: [...kept, ...ending.map(({ slot, endsAt }) => ({ slot, endsAt }))],
  };
}
