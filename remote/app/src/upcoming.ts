// What waits to be done now, and what is coming up in the order it comes: the battle in hand's likely end, each lab
// done, the lab speed-ups ending, and the tournaments. From the game's export and the history, with nothing drawn
// here, for the Mac's Upcoming screen.

import { doneAt, noLabLeft, worthWords, type Account, type AccountLab, type AccountPlannedLab } from '@towercollect/protocol/account';
import { clockOf } from '@towercollect/protocol/idle';
import type { GoalStanding } from '@towercollect/protocol/plans';
import { tournamentNow } from '@towercollect/protocol/tournament';
import { nextTournamentOpening, type TournamentStanding } from '@towercollect/protocol';
import { count, figure } from './blocks/format';

export type ComingKind = 'battle' | 'lab' | 'boost' | 'tournament';
export interface Coming { at: number; kind: ComingKind; title: string; detail?: string; about?: boolean }

/// Something that waits to be done now: what it is, and the one fact to do it by. `start`: it is done on Start.
export interface ToDo { kind: 'idle' | 'tournament' | 'buy' | 'goal'; title: string; detail?: string; start?: boolean }

/// How far ahead is listed.
export const aheadMs = 7 * 24 * 3_600_000;

/// The battle in hand, and when the ones like it have ended (`usualEnd`, in mac/runs.ts).
export interface BattleEnding { words: string; leftMs: number; wave: number; battles: number }

/// The slots with nothing in them, which is what the screen's mark in the header says.
export const idleSlots = (account: Account | null | undefined): AccountLab[] => (account?.labs ?? []).filter((lab) => !lab.name);

const planWords = (plan: AccountPlannedLab) => `${plan.name} ${plan.level} · ${figure(plan.coins)} coins · ${worthWords(plan)}`;

/// What waits to be done now, the most pressing first: lab slots with nothing in them, a tournament that is open, a
/// goal whose coins are there, and a buy the coins in hand pay for that waits on nothing else.
export function toDoNow({ account, standing, goal, now }: { account: Account | null | undefined; standing?: TournamentStanding | null; goal?: GoalStanding | null; now: number }): ToDo[] {
  const list: ToDo[] = idleSlots(account).map((lab) => {
    const plan = account!.labPlan?.find((each) => each.slot === lab.slot), none = noLabLeft(account!, lab);
    return { kind: 'idle', title: `Lab slot ${lab.slot} stands idle`, ...(plan ? { detail: `Worth most there: ${planWords(plan)}` } : none ? { detail: none.replace(/^./, (letter) => letter.toUpperCase()) } : {}) };
  });
  const tournament = tournamentNow(standing, now);
  if (tournament.open && !tournament.entered) list.push({ kind: 'tournament', title: 'A tournament is open', detail: `Not entered yet · closes ${dayAhead(tournament.at, now).toLowerCase()} at ${clockOf(tournament.at)}`, start: true });
  if (goal?.reached) list.push({ kind: 'goal', title: `You have the coins for ${goal.name}`, ...(goal.coins ? { detail: `${figure(goal.coins)} coins` } : {}) });
  const buy = (account?.nextBuys ?? []).find((each) => each.covered && !each.afterLab && (each.first ?? []).length === 0);
  if (buy) list.push({ kind: 'buy', title: `Buy ${buy.name}`, detail: `${figure(buy.coins)} coins, in hand · adds ${figure(buy.gain)} a day` });
  return list;
}

/// When a lab is done if its speed-ups are let end, where that is not what is said already.
export function lapsedWords(lab: AccountLab, now: number): string | null {
  if (lab.endsAt == null || doneAt(lab, now) === lab.endsAt) return null;
  const days = daysAhead(lab.endsAt, now);
  return `${days < 7 ? dayAhead(lab.endsAt, now) : new Date(lab.endsAt).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })} ${clockOf(lab.endsAt)} if the speed-ups lapse`.replace(/^(Today|Tomorrow)/, (day) => day.toLowerCase());
}

export function comingUp({ account, battle, standing, now }: {
  account: Account | null | undefined; battle?: BattleEnding | null; standing?: TournamentStanding | null; now: number;
}): Coming[] {
  const coming: Coming[] = [];
  if (battle) {
    coming.push({ at: now + battle.leftMs, kind: 'battle', about: true, title: `${battle.words} battle ends`, detail: `as a rule: the last ${battle.battles} like it fell at wave ${count(battle.wave)} or so` });
  }
  for (const lab of account?.labs ?? []) {
    if (!lab.name) continue;
    const done = doneAt(lab, now);
    if (done != null) {
      // (What it opens is said with it: the Coin Bonus enhancement waited for a lab of 2026-12-17, and its line was of the next lab alone.)
      const opens = (account!.nextBuys ?? []).find((each) => each.afterLab === lab.name);
      const lapsed = lapsedWords(lab, now);
      coming.push({
        at: done, kind: 'lab', title: `${lab.name} ${lab.level ?? ''} is done`.replace('  ', ' '),
        detail: [
          `slot ${lab.slot} is free`,
          opens && `it opens ${opens.name}: ${figure(opens.coins)} coins in all, +${figure(opens.gain)} a day`,
          lapsed,
        ].filter(Boolean).join(' · '),
      });
    }
    if (lab.boost && lab.boostEndsAt != null) coming.push({ at: lab.boostEndsAt, kind: 'boost', title: `The x${lab.boost} in slot ${lab.slot} ends`, ...(done == null || done > lab.boostEndsAt ? { detail: `on ${lab.name}` } : {}) });
  }
  // (What follows a lab is said once, with its slot under Labs: until 2026-12-21 it was told here twice as well.)
  const tournament = tournamentNow(standing, now), league = standing?.league ? { detail: `${standing.league} League` } : {};
  if (tournament.open) coming.push({ at: tournament.at, kind: 'tournament', title: 'The tournament closes', detail: tournament.entered ? 'you have entered it' : 'not entered yet' });
  // (Two open in a week: until 2026-12-17 the first alone was listed.)
  for (let at = nextTournamentOpening(now); at <= now + aheadMs; at = nextTournamentOpening(at)) coming.push({ at, kind: 'tournament', title: 'A tournament opens', ...league });
  return coming.filter((each) => each.at > now && each.at <= now + aheadMs).sort((a, b) => a.at - b.at);
}

/// How many midnights lie between now and then.
function daysAhead(at: number, now: number): number {
  const midnight = (time: number) => { const date = new Date(time); date.setHours(0, 0, 0, 0); return date.getTime(); };
  return Math.round((midnight(at) - midnight(now)) / 86_400_000);
}

/// The day something comes on, said from now: "Today", "Tomorrow", then its weekday.
export function dayAhead(at: number, now: number): string {
  const days = daysAhead(at, now);
  return days <= 0 ? 'Today' : days === 1 ? 'Tomorrow' : new Date(at).toLocaleDateString('en-US', { weekday: 'long' });
}
