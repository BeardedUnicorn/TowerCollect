// What the player has asked to be kept for the runs to come (since 2026-12-21): the saved start setups, the
// queue of battles, a goal in coins, and which alerts are wanted. The agent keeps them, so the Mac app and
// every phone show the same, and both apps and the agent reckon with them by what is here.

import type { Account } from './account.ts';
import type { Collect, CollectAsked, DissonantChoice, StartKind } from './protocol.ts';

// MARK: - Setups and the queue

/// A battle as it is to be started, with all it is played with. What is left out is left as it stands.
export interface SetupStart {
  kind: Exclude<StartKind, 'inHand'>;
  tier?: number;
  dissonant?: DissonantChoice;
  /// A Dissonant run's: the wave it is ended at (since 2026-12-30).
  endWave?: number;
  /// The card preset and the Workshop preset set first, in the game.
  cards?: string;
  workshop?: string;
  upgrades?: string;
  speed?: number;
  /// Auto-restart, for a start and a saved setup. In the queue it counts for nothing (since 2026-12-23): it is off
  /// while battles are queued, and the tool stops after the last.
  on?: boolean;
  collect?: CollectAsked;
  without?: Collect[];
  /// A tournament's: the most gems a ticket may cost. Never kept in the queue, which enters by the free one alone.
  ticketGems?: number;
}

export interface StartSetup { id: string; name: string; start: SetupStart }
export interface QueueEntry { id: string; start: SetupStart }

/// The battles to come, in their order. `next` is the one the tool has been given already, by its id;
/// `waiting` is why the queue stands still until Continue is pressed.
export interface StartQueue { entries: QueueEntry[]; next?: string | null; waiting?: string | null }

/// The alert of a battle started without a preset it was asked for with (the tool's `presetNotSet`; since 2026-12-23).
export const presetNotSetTitle = 'A preset was not set';
/// The alerts of a battle that was to come and did not, and of one that began on another tier than was asked for
/// (since 2026-12-27): the run ends on either.
export const battleNotStartedTitle = 'The next battle was not started';
export const tierNotAsAskedTitle = 'The battle is not on the tier asked for';

export const mostSetups = 24, mostQueued = 20, longestName = 40;

const tabWords: Record<string, string> = { attack: 'Attack', defense: 'Defense', utility: 'Utility', weapons: 'UW' };

/// A setup's battle in a few words: "Tier 9", "Dissonant Tier 7 · no Utility", "Tournament".
export function battleOf(start: SetupStart): string {
  if (start.kind === 'tournament') return 'Tournament';
  if (start.kind === 'battle') return `Tier ${start.tier ?? '?'}`;
  const tab = start.dissonant && tabWords[start.dissonant];
  return `Dissonant Tier ${start.tier ?? '?'}${tab ? ` · no ${tab}` : ''}`;
}

/// The wave a Dissonant run is ended at, in words: "ends at wave 5,000".
export function endsAt(wave: number): string {
  return `ends at wave ${wave.toLocaleString('en-US')}`;
}

/// What it is played with, where it says: "Farming cards", "Farm upgrades", "x5".
export function playedWith(start: SetupStart): string[] {
  return [
    start.kind === 'dissonant' && start.endWave != null ? endsAt(start.endWave) : null,
    start.cards ? `${start.cards} cards` : null,
    start.workshop ? `${start.workshop} Workshop` : null,
    start.without?.includes('upgrades') ? 'no upgrades' : start.upgrades && start.upgrades !== 'auto' ? `${start.upgrades} upgrades` : null,
    start.speed != null ? `x${start.speed}` : null,
    start.collect === 'full' ? 'every wave filmed' : null,
  ].filter((each): each is string => each !== null);
}

/// The queue in a line: "Next: Tier 9 · 2 more", or null with nothing in it. `behind`: a battle asked for from
/// Start waits in the tool and is played first (`queueBehindStart`), so the queue's first is not what is next.
export function queueWords(queue: StartQueue | null | undefined, behind = false): string | null {
  const entries = queue?.entries ?? [];
  if (entries.length === 0) return null;
  return `${behind ? 'After the battle asked for' : 'Next'}: ${battleOf(entries[0].start)}${entries.length > 1 ? ` · ${entries.length - 1} more` : ''}`;
}

/// Whether the queue's first battle comes after one asked for from Start: the tool says a battle waits for the one
/// in hand to end (`startNext`), and it is none the queue has handed over (since 2026-12-28).
export function queueBehindStart(queue: StartQueue | null | undefined, status: { startNext?: boolean | null } | null | undefined): boolean {
  return status?.startNext === true && (queue?.entries ?? []).length > 0 && queue?.next == null;
}

// MARK: - A goal

/// Coins saved for something: what it is called, and how many.
export interface Goal { name: string; coins: number; setAt: number }

/// How a goal stands: the day it is likely reached, by a good stretch of days (`from`) and by a lean one
/// (`to`), in milliseconds since 1970. `coins` and `part` (how much of it is there, 0 to 1) are this Mac's
/// alone: with them a phone's database would say what is in hand, which it is never told.
export interface GoalStanding { name: string; reached: boolean; from?: number | null; to?: number | null; coins?: number; part?: number }

const day = 86_400_000;

export function goalStanding(goal: Goal, account: Account | null): GoalStanding {
  const have = account?.balances?.coins;
  if (have === undefined || !account) return { name: goal.name, reached: false, from: null, to: null, coins: goal.coins };
  const part = Math.min(1, Math.max(0, have / goal.coins));
  if (have >= goal.coins) return { name: goal.name, reached: true, from: null, to: null, coins: goal.coins, part: 1 };
  const [lean, good] = account.coinsPerDayBand ?? [account.coinsPerDay ?? 0, account.coinsPerDay ?? 0];
  const at = (perDay: number) => (perDay > 0 ? Math.round(account.exportedAt + ((goal.coins - have) / perDay) * day) : null);
  return { name: goal.name, reached: false, from: at(good), to: at(lean), coins: goal.coins, part };
}

/// A goal's standing as it may leave this Mac: its name and its days, and nothing of what is in hand.
export function goalForPhones(goal: GoalStanding): GoalStanding {
  return { name: goal.name, reached: goal.reached, from: goal.from ?? null, to: goal.to ?? null };
}

// MARK: - Alerts

export type AlertKind = 'battle' | 'capture' | 'reading' | 'power' | 'labs' | 'tournament' | 'idle';
export const alertRows: Array<{ id: AlertKind; label: string; hint: string }> = [
  { id: 'battle', label: 'Battle ended', hint: 'Its tier, wave and coins' },
  { id: 'capture', label: 'Capture stopped or stuck', hint: 'And when it is started again, the queue waits, or a preset was not set' },
  { id: 'reading', label: 'Text recognition', hint: 'When it goes out, and when it is back' },
  { id: 'power', label: 'Battery and sleep', hint: 'The Mac is low, or slept while a battle was on' },
  { id: 'labs', label: 'Labs and speed-ups', hint: 'A lab is done, or a speed-up is about to end' },
  { id: 'tournament', label: 'Tournaments', hint: 'One is open and not entered, or waits for power' },
  { id: 'idle', label: 'Idle tower', hint: 'No battle has been on for a while' },
];

/// The alerts wanted. `quiet` is a stretch of the day, in minutes after midnight by the Mac's clock, in which
/// none is given but the urgent ones (the capture, the battery), and with `urgentToo` not those either.
export interface AlertChoices { off: AlertKind[]; quiet: { from: number; to: number } | null; urgentToo: boolean }
export const everyAlert: AlertChoices = { off: [], quiet: null, urgentToo: false };
export const urgentAlerts: AlertKind[] = ['capture', 'power'];

export function alertWanted(choices: AlertChoices | null | undefined, kind: AlertKind, at = new Date()): boolean {
  if (!choices) return true;
  if ((choices.off ?? []).includes(kind)) return false;
  const quiet = choices.quiet;
  if (!quiet || quiet.from === quiet.to) return true;
  const now = at.getHours() * 60 + at.getMinutes();
  // (A night goes over midnight: from 23:00 to 7:00 is after the one or before the other.)
  const within = quiet.from < quiet.to ? now >= quiet.from && now < quiet.to : now >= quiet.from || now < quiet.to;
  return !within || (urgentAlerts.includes(kind) && !choices.urgentToo);
}

/// Everything of these as the agent tells it, on the Mac and in the database.
export interface PlansSaid {
  setups?: StartSetup[] | null;
  queue?: StartQueue | null;
  goal?: GoalStanding | null;
  alerts?: AlertChoices | null;
}
