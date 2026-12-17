// The tournament now open, and whether the account has entered it: one rule, for the Upcoming screen
// and for the alerts.

import { clockOf } from './idle.ts';
import { nextTournamentOpening, tournamentOpenSince, type TournamentStanding } from './protocol.ts';

/// How long one is open, by the game's timetable: its day, by UTC.
export const tournamentLastsMs = 24 * 60 * 60_000;

/// Whether the tournament that opened at `opened` has been entered: the export says so, or has a result of it.
export function enteredIn(standing: TournamentStanding | null | undefined, opened: number): boolean {
  if (standing?.joined === true) return true;
  return (standing?.results ?? []).some((result) => Date.parse(result.date) === opened);
}

export interface TournamentNow { open: boolean; at: number; entered: boolean }

/// The tournament next to think of: the one open (`at`, when it closes), or the next to open.
export function tournamentNow(standing: TournamentStanding | null | undefined, now: number): TournamentNow {
  const opened = tournamentOpenSince(now);
  return opened === null ? { open: false, at: nextTournamentOpening(now), entered: false } : { open: true, at: opened + tournamentLastsMs, entered: enteredIn(standing, opened) };
}

/// How long before it closes an open one is told of again, and how old an export may be and still say whether
/// it has been entered: older, the game is closed, or played on the phone.
const times = { closingMs: 4 * 60 * 60_000, freshMs: 60 * 60_000 };

/// What has been told of a tournament: which (by when it opened), and that it is open, or closing.
export interface TournamentTold { opened: number; said: 'open' | 'closing' }
export interface TournamentNews { title: string; body: string }

/// How it stands as an alert is thought of. `asked`: one was asked for on Start since this one opened.
/// `battle` is the battle in hand, in a few words ("Tier 7, wave 3,079").
export interface TournamentLook {
  standing: TournamentStanding | null | undefined;
  exportedAt: number | null | undefined;
  asked: boolean;
  playing: boolean;
  battle: string | null;
  canEnter: boolean;
}

/// An open tournament that has not been entered: told once as it opens, and once four hours before it
/// closes. Nothing said so until 2026-12-17: its two days a week are the main source of stones. The caller keeps
/// what comes back, past its own end: the agent is started again several times a day.
export function tournamentNews(look: TournamentLook, told: TournamentTold | null, now: number): { news: TournamentNews | null; told: TournamentTold | null } {
  const opened = tournamentOpenSince(now);
  // (With nothing read of the account's tournaments yet, as an agent starts, whether it has been entered is not known.)
  if (opened === null || !look.standing || look.asked || look.playing || enteredIn(look.standing, opened)) return { news: null, told };
  // (One written before it opened says nothing of it.)
  if (look.exportedAt == null || look.exportedAt < opened || now - look.exportedAt > times.freshMs) return { news: null, told };
  const closes = opened + tournamentLastsMs, closing = now >= closes - times.closingMs;
  if (told?.opened === opened && (told.said === 'closing' || !closing)) return { news: null, told };
  const league = look.standing.league ? `${look.standing.league} League: you` : 'You';
  const day = new Date(closes).toLocaleDateString('en-US', { weekday: 'long' });
  const how = !look.canEnter ? 'Enter it in the game.' : look.battle ? `The farm is at ${look.battle}: Start enters the tournament after it.` : 'Start enters it.';
  return {
    news: {
      title: closing ? 'TowerCollect: the tournament closes soon' : 'TowerCollect: a tournament is open',
      body: `${league} have not entered it yet, and it closes at ${clockOf(closes)} on ${day}. ${how}`,
    },
    told: { opened, said: closing ? 'closing' : 'open' },
  };
}
