// The tower standing idle: the game open on this Mac, with no battle on and no capture running. One
// rule, and one way to say it, for the phones' alerts (the agent's) and the Mac app's own.
//
// On 2026-12-16 a capture stopped itself at 06:59 in the first wave of a battle, and the next battle
// was begun at 11:35. All that was said was that the capture had stopped, at the time.

export interface IdleTimes { afterMs: number; freshMs: number }
/// How long no battle must have been on before it is told, and how old an export may be and still
/// say what the game is at: it writes one every five minutes while it runs, in a battle or out.
export const idleTimes: IdleTimes = { afterMs: 15 * 60_000, freshMs: 10 * 60_000 };

/// Since when no battle has been on, as far as is known, and whether it has been told.
export interface Idle { since: number | null; told: boolean }
export const notIdle: Idle = { since: null, told: false };

/// What one reading of the game's export says: how old it was, and whether a battle was on (absent
/// from an export that does not say).
export interface IdleLook { ageMs: number | null; battle?: boolean }

/// How it stands after a reading, and whether it is to be told now (once, until there has been a
/// battle or a capture). An export too old says nothing: the game may be closed, or the player may be
/// at it on the phone, which this Mac's export knows nothing of.
export function idleAfter(was: Idle, capturing: boolean, look: IdleLook, now: number, times: IdleTimes = idleTimes): { idle: Idle; tell: boolean } {
  if (capturing) return { idle: notIdle, tell: false };
  if (look.ageMs == null || look.ageMs > times.freshMs || look.battle === undefined) return { idle: { since: null, told: was.told }, tell: false };
  if (look.battle) return { idle: notIdle, tell: false };
  const since = was.since ?? now - look.ageMs;
  const tell = !was.told && now - since >= times.afterMs;
  return { idle: { since, told: was.told || tell }, tell };
}

export const idleTitle = 'TowerCollect: the tower stands idle';
/// (It is told once, so it gives the time it began and not how long it has been.)
export const idleBody = (since: number) => `No battle has been on since ${clockOf(since)}, and no capture is running.`;

/// A moment by the clock of whoever says it ("10:10 PM").
export const clockOf = (at: number) => new Date(at).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
