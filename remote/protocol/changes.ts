// What has been raised in the account between one battle and the next, as `changes.ts` (at the root)
// reads it from the copies of the game's export that every run keeps. This Mac's alone: it goes to no
// database. The Mac app sets it beside what the farm earned, and works none of it out.

import type { BattleSummary, RunSummary } from './protocol.ts';
import { gameLength } from './days.ts';

/// Something raised: a lab's level, a card's, a weapon's stat, a Workshop tab's levels (how many of
/// them, in `to`, with `from` nought), a Dissonant run's best wave, or a row of the Total Coin Bonus.
export interface AccountChange {
  kind: 'lab' | 'card' | 'weapon' | 'workshop' | 'dissonant' | 'bonus';
  what: string;
  from: number;
  to: number;
}

/// The changes first seen in one export, by when it was written: each was made since the one before.
export interface ChangesAt { at: number; changes: AccountChange[] }

/// How many battles on each side of a day are looked at, and how many there must be to say anything.
const besideMost = 5, besideLeast = 3;

const middleOf = (values: number[]) => {
  const sorted = [...values].sort((a, b) => a - b), middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
};

/// What the farm earned an hour before a day and from it on: the middle one of the battles nearest to
/// it on each side, five at most. Null with under three on a side.
export interface Beside { tier: number; before: number; after: number }

/// The battles a day is set between: usual ones of the tier most of them are on, that got at least half
/// as far as its best. (A battle earns most an hour in its last waves: one ended early is not like one
/// played out.) It says what went before and what came after, and not that one made the other: two like
/// battles can differ two- or threefold by their perks.
export function farmBattles(history: RunSummary[]): Array<{ tier: number; began: number; perHour: number }> {
  const usual = history.flatMap((run) => (run.live ? run.battles.slice(0, -1) : run.battles)).filter((battle) => !battle.tournament && !battle.dissonant);
  const time = (battle: BattleSummary) => gameLength(battle.realTime) ?? Math.max(0, battle.lastAt - battle.began);
  const spent = new Map<number, number>();
  for (const battle of usual) spent.set(battle.tier, (spent.get(battle.tier) ?? 0) + time(battle));
  const tier = [...spent].sort((a, b) => b[1] - a[1])[0]?.[0];
  if (tier === undefined) return [];
  const on = usual.filter((battle) => battle.tier === tier), best = Math.max(...on.map((battle) => battle.lastWave));
  return on.filter((battle) => battle.lastWave >= best / 2 && battle.coinsValue != null && time(battle) > 0)
    .map((battle) => ({ tier, began: battle.began, perHour: battle.coinsValue! / (time(battle) / 3_600_000) }))
    .sort((a, b) => a.began - b.began);
}

export function besideOf(battles: ReturnType<typeof farmBattles>, from: number, to: number): Beside | null {
  const before = battles.filter((battle) => battle.began < from).slice(-besideMost), after = battles.filter((battle) => battle.began >= to).slice(0, besideMost);
  if (before.length < besideLeast || after.length < besideLeast) return null;
  return { tier: battles[0].tier, before: middleOf(before.map((battle) => battle.perHour)), after: middleOf(after.map((battle) => battle.perHour)) };
}
