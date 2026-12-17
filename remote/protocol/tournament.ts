// The tournament now open, and whether the account has entered it: one rule, for the Upcoming screen
// and for the alerts.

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
