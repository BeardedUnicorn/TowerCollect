// The Mac asleep with a run going, as a person is told of it. One rule for the phones' alerts (the
// agent's) and the Mac app's own.
//
// A Mac whose lid is closed wakes for some seconds every quarter of an hour or so, and the tool says
// each sleep between (eleven in the night of 2026-12-15, eight hours in which the farm stood): that
// is one sleep to whoever it belongs to, and is said once.

import type { RemoteEvent } from './protocol.ts';

/// How long the Mac must have been awake since a sleep before another is told as a new one.
export const awakeBetweenSleepsMs = 10 * 60_000;

/// Whether a `slept` event is told. `last` is when the last one was seen, told or not: the caller
/// keeps this one's `at` in its place.
export function sleepIsNews(last: number | null, event: Pick<RemoteEvent, 'at' | 'seconds'>): boolean {
  return last === null || event.at - (event.seconds ?? 0) * 1000 - last >= awakeBetweenSleepsMs;
}

export const sleptTitle = 'TowerCollect: the Mac went to sleep';
