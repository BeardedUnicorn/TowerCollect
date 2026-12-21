// How a battle ended: by an enemy, by hand, or not known. One rule for the runs' cards, the usual figures and All time.

import type { BattleSummary } from '@towercollect/protocol';

/// What stands in `endedBy` when the end box named no enemy. Held on 2026-12-21 against the 30 runs in the game's own
/// export: each it has as ended by the player, and that was recorded, is GAME STATS here, and each of the others has its enemy.
const byHand = /^(GAME STATS|TOURNAMENT STATS|Apathy)$/i;
/// The battle was over before the tool saw how.
const unseen = /^(main menu|nothing known\b.*)$/i;

/// The enemy that ended it, or null where none did or none was seen to.
export function killer(battle: Pick<BattleSummary, 'endedBy'>): string | null {
  const by = battle.endedBy ?? '';
  return by === '' || byHand.test(by) || unseen.test(by) ? null : by;
}

/// Ended by an enemy: the wave it got to is as far as the tower gets.
export const killed = (battle: BattleSummary) => battle.endedAt != null && killer(battle) !== null;

/// Ended by the player, or by the tool as it was asked to: its wave says when, and not how far the tower gets.
export const endedByHand = (battle: BattleSummary) => battle.endedAt != null && byHand.test(battle.endedBy ?? '');
