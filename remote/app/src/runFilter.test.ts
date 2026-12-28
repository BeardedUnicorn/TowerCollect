// Which runs History lists, in what order, and where a chart's tallest bars are cut.

import { expect, test } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { capOf, everyRun, filterAsOffered, filterChoices, filtering, filterRuns, filterWords, isRunFilter, type RunFilter } from './runFilter';

const now = new Date(2026, 11, 21, 15).getTime(), day = 86_400_000, hour = 3_600_000;
const run = (id: string, daysAgo: number, coins: number | undefined, more: object = {}): RunSummary => {
  const started = now - daysAgo * day;
  return { id, folders: [id], started, lastAt: started + 4 * hour, restarts: 0, live: false, battles: [{ id: 1, tier: 7, firstWave: 1, lastWave: 1000, rows: 1, skipped: 0, began: started, lastAt: started + 4 * hour, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset: 'Farming', ...(coins == null ? {} : { coinsValue: coins }), ...more }] };
};
const runs = [run('a', 0.2, 100), run('b', 3, 500, { tier: 9, cardPreset: 'Push' }), run('c', 10, undefined, { dissonant: 'Utility' }), run('d', 40, 300, { tournament: true })];
const ids = (more: Partial<RunFilter>) => filterRuns(runs, { ...everyRun, ...more }, now).map((each) => each.id);

test('runs are kept to by when, kind, tier and cards, each beside the others', () => {
  expect(ids({})).toEqual(['a', 'b', 'c', 'd']);
  expect(ids({ since: 'today' })).toEqual(['a']);
  expect(ids({ since: 'week' })).toEqual(['a', 'b']);
  expect(ids({ since: 'month' })).toEqual(['a', 'b', 'c']);
  expect(ids({ kind: 'dissonant' })).toEqual(['c']);
  expect(ids({ kind: 'battle', tier: 7 })).toEqual(['a']);
  expect(ids({ cards: 'Push' })).toEqual(['b']);
  expect(ids({ cards: 'Push', tier: 7 })).toEqual([]);
});

test('the last of two days is in it to its end, and a day left open is no end on that side', () => {
  expect(ids({ since: 'between', from: '2026-12-11', to: '2026-12-18' })).toEqual(['b', 'c']);
  expect(ids({ since: 'between', from: null, to: '2026-12-11' })).toEqual(['c', 'd']);
  expect(ids({ since: 'between', from: '2026-12-18', to: null })).toEqual(['a', 'b']);
});

test('the most stands first, and a run it is not known of last', () => {
  expect(ids({ sort: 'coins' })).toEqual(['b', 'd', 'a', 'c']);
  expect(ids({ sort: 'perHour' })).toEqual(['b', 'd', 'a', 'c']);
  expect(ids({ sort: 'wave' })).toEqual(['a', 'b', 'c', 'd']);
});

test('what is kept to is said, and an order alone keeps nothing out', () => {
  expect(filterWords({ ...everyRun, since: 'week', tier: 7, cards: 'Farming' })).toBe('Last 7 days · Tier 7 · Farming cards');
  expect(filtering({ ...everyRun, sort: 'coins' })).toBe(false);
  expect(filterChoices(runs)).toEqual({ kinds: ['battle', 'dissonant', 'tournament'], tiers: [7, 9], cards: ['Farming', 'Push'] });
  // What an older build kept in another form is let go.
  expect([everyRun, null, 7, { ...everyRun, sort: 'best' }].map(isRunFilter)).toEqual([true, false, false, false]);
});

test('a few bars far above the rest are cut, and a chart with none such is left whole', () => {
  expect(capOf([4, 5, 6, 5, 4, 5, 6, 4, 5, 446])).toBe(7.5);
  expect(capOf([4, 5, 6, 12])).toBeNull();
  // Half of them high is no outlier.
  expect(capOf([4, 5, 400, 410])).toBeNull();
  expect(capOf([])).toBeNull();
});

// A filter is kept from one opening of the app to the next, and the runs it was chosen among may be gone by then.
test('a kept filter lets go of a tier, a kind or cards that no run has any more', () => {
  const kept: RunFilter = { ...everyRun, since: 'week', tier: 12, kind: 'dissonant', cards: 'Rush' };
  // Tier 12 and Rush cards are in no run; a Dissonant run is.
  expect(filterAsOffered(kept, runs)).toEqual({ ...everyRun, since: 'week', tier: null, kind: 'dissonant', cards: null });
  // What can still be chosen is left as it is, the very same filter.
  const good: RunFilter = { ...everyRun, tier: 9, cards: 'Push' };
  expect(filterAsOffered(good, runs)).toBe(good);
  // With no run read yet nothing is known to be gone.
  expect(filterAsOffered(kept, [])).toBe(kept);
});
