// What a tournament is played for: who goes up and who goes down in a league, and what a rank is paid. The rules and
// the prizes are TheTowerSDK's, sent with the account (`leagues`); nothing here has a table of its own.
//
// Nothing said any of it until 2026-12-21. The account had gone up to Platinum on 2026-12-16, come 27th there on
// 2026-12-19 and gone back down to Gold, and the app showed three ranks in a line.

import type { AccountLeague } from './account.ts';
import { tournamentOpenSince, type TournamentStanding } from './protocol.ts';

type Result = NonNullable<TournamentStanding['results']>[number];

/// What a result came to. `moved` is absent where the rank stays in its league.
export interface Outcome { stones?: number; gems?: number; keys?: number; moved?: { way: 'up' | 'down'; to: string } }

/// What a rank in a league is paid, and where it goes from there. Null for a league nothing is known of.
export function outcomeOf(league: AccountLeague | null | undefined, rank: number): Outcome | null {
  if (!league || !(rank > 0)) return null;
  const prize = league.prizes.find((each) => rank >= each.from && rank <= each.to);
  const moved = league.up && rank <= league.up.rank ? { way: 'up' as const, to: league.up.to }
    : league.down && rank >= league.down.rank ? { way: 'down' as const, to: league.down.to } : undefined;
  return { ...(prize ? { stones: prize.stones, gems: prize.gems, ...(prize.keys ? { keys: prize.keys } : {}) } : {}), ...(moved ? { moved } : {}) };
}

export const leagueOf = (leagues: AccountLeague[] | null | undefined, name: string | null | undefined) => leagues?.find((each) => each.name === name) ?? null;

/// Who goes up from a league and who goes down, in a sentence: "The top 4 go up to Platinum. Nobody goes down."
export function movesIn(league: AccountLeague): string {
  const last = Math.max(...league.prizes.map((each) => each.to));
  const up = league.up ? `The top ${league.up.rank} go up to ${league.up.to}.` : 'There is no league above it.';
  return `${up} ${league.down ? `Ranks ${league.down.rank} to ${last} go down to ${league.down.to}.` : 'Nobody goes down.'}`;
}

/// The results with their ranks settled, the newest last: not the one of a tournament still open, whose rank can yet
/// change, nor one never played.
export function settled(standing: TournamentStanding | null | undefined, now: number): Result[] {
  const open = tournamentOpenSince(now);
  return (standing?.results ?? []).filter((each) => each.wave > 1 && each.rank > 0 && Date.parse(each.date) !== open);
}

/// How many of the last results the prizes to come are guessed from.
const lastOf = 4;

/// About how many tournaments `stones` take, at the mean of the last ones' prizes; null with none to go by.
export function tournamentsFor(stones: number, standing: TournamentStanding | null | undefined, leagues: AccountLeague[] | null | undefined, now = Date.now()): { tournaments: number; of: number; each: number } | null {
  const prizes = settled(standing, now).slice(-lastOf)
    .map((each) => outcomeOf(leagueOf(leagues, each.league), each.rank)?.stones)
    .filter((each): each is number => each != null);
  const mean = prizes.reduce((sum, each) => sum + each, 0) / prizes.length;
  return prizes.length === 0 || !(mean > 0) ? null : { tournaments: Math.ceil(stones / mean), of: prizes.length, each: Math.round(mean) };
}
