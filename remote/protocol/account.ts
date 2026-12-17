// What the account has under way and what is worth doing next, as `account.ts` (at the root) reads it
// from the game's export with TheTowerSDK. In the catalog (`Catalog.account`): the apps draw it, and
// work none of it out.

import type { DissonantChoice } from './protocol.ts';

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
export interface AccountNextLab { name: string; level: number; coins: number; hours: number; gain: number }

export interface Account {
  /// When the game wrote the export it was read from.
  exportedAt: number;
  labs?: AccountLab[];
  dissonant?: AccountDissonant[];
  nextLabs?: AccountNextLab[];
  /// Coins the account makes a day at the hours it runs: what the figures above were reckoned with.
  coinsPerDay?: number;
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
