// What is coming up, in the order it comes: the battle in hand's likely end, each lab done and what is worth
// most in its slot then, the lab speed-ups ending, and the tournament. From the game's export and the history,
// with nothing drawn here, for the Mac's Upcoming screen.

import { noLabLeft, paybackWords, type Account } from '@towercollect/protocol/account';
import { tournamentNow } from '@towercollect/protocol/tournament';
import type { TournamentStanding } from '@towercollect/protocol';
import { count, figure } from './blocks/format';

export type ComingKind = 'battle' | 'lab' | 'boost' | 'tournament';
export interface Coming { at: number; kind: ComingKind; title: string; detail?: string; about?: boolean }

/// How far ahead is listed.
export const aheadMs = 7 * 24 * 3_600_000;

/// The battle in hand, and when the ones like it have ended (`usualEnd`, in mac/runs.ts).
export interface BattleEnding { words: string; leftMs: number; wave: number; battles: number }

export function comingUp({ account, battle, standing, now }: {
  account: Account | null | undefined; battle?: BattleEnding | null; standing?: TournamentStanding | null; now: number;
}): Coming[] {
  const coming: Coming[] = [];
  if (battle) {
    coming.push({ at: now + battle.leftMs, kind: 'battle', about: true, title: `${battle.words} battle ends`, detail: `as a rule: the last ${battle.battles} like it fell at wave ${count(battle.wave)} or so` });
  }
  for (const lab of account?.labs ?? []) {
    if (!lab.name) continue;
    if (lab.endsAt != null) {
      const plan = account!.labPlan?.find((each) => each.slot === lab.slot), none = noLabLeft(account!, lab);
      coming.push({
        at: lab.endsAt, kind: 'lab', title: `${lab.name} ${lab.level ?? ''} is done`.replace('  ', ' '),
        detail: plan ? `then ${plan.name} ${plan.level}: have ${figure(plan.coins)} coins ready, ${paybackWords(plan.paybackDays)}` : `slot ${lab.slot} is free${none ? `: ${none}` : ''}`,
      });
    }
    if (lab.boost && lab.boostEndsAt != null) coming.push({ at: lab.boostEndsAt, kind: 'boost', title: `The x${lab.boost} in slot ${lab.slot} ends`, ...(lab.endsAt == null || lab.endsAt > lab.boostEndsAt ? { detail: `on ${lab.name}` } : {}) });
  }
  const tournament = tournamentNow(standing, now);
  coming.push(tournament.open
    ? { at: tournament.at, kind: 'tournament', title: 'The tournament closes', detail: tournament.entered ? 'you have entered it' : 'not entered yet' }
    : { at: tournament.at, kind: 'tournament', title: 'A tournament opens', ...(standing?.league ? { detail: `${standing.league} League` } : {}) });
  return coming.filter((each) => each.at > now && each.at <= now + aheadMs).sort((a, b) => a.at - b.at);
}

/// The day something comes on, said from now: "Today", "Tomorrow", then its weekday.
export function dayAhead(at: number, now: number): string {
  const midnight = (time: number) => { const date = new Date(time); date.setHours(0, 0, 0, 0); return date.getTime(); };
  const days = Math.round((midnight(at) - midnight(now)) / 86_400_000);
  return days <= 0 ? 'Today' : days === 1 ? 'Tomorrow' : new Date(at).toLocaleDateString('en-US', { weekday: 'long' });
}
