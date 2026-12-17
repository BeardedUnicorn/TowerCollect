// What `changes.ts` (at the root) takes for a change in the account between two exports, and what the
// apps set beside it.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import { besideOf, farmBattles, type AccountChange } from '@towercollect/protocol/changes';
import { endsOf, levelsOf, raisedSince } from '../../../changes.ts';

type Levels = ReturnType<typeof levelsOf>;
const levels = (given: Array<[AccountChange['kind'], string, number]>): Levels => new Map(given.map(([kind, what, level]) => [`${kind}/${what}`, { kind, what, level }]));

test('the first export says where the account stood, and what is over it after is raised', () => {
  const first = raisedSince(null, levels([['lab', 'Labs Speed', 56], ['card', 'Cells', 5]]));
  assert.deepEqual(first.changes, []);
  const then = raisedSince(first.highest, levels([['lab', 'Labs Speed', 57], ['card', 'Cells', 5], ['lab', 'Orbs Boss Hit', 1], ['bonus', 'Relics', 1.21]]));
  // A lab no export had is from level 0, and a bonus from x1.
  assert.deepEqual(then.changes, [
    { kind: 'lab', what: 'Labs Speed', from: 56, to: 57 }, { kind: 'lab', what: 'Orbs Boss Hit', from: 0, to: 1 }, { kind: 'bonus', what: 'Relics', from: 1, to: 1.21 },
  ]);
  assert.deepEqual(raisedSince(then.highest, levels([['lab', 'Labs Speed', 57]])).changes, []);
});

test('a Workshop preset taken and put back is no purchase, and a tab is said in one line', () => {
  const farm = levels([['workshop', 'Defense/Health', 3000], ['workshop', 'Defense/Thorns', 90], ['workshop', 'Attack/Damage', 2000]]);
  const other = levels([['workshop', 'Defense/Health', 100], ['workshop', 'Defense/Thorns', 95], ['workshop', 'Attack/Damage', 0]]);
  let { highest } = raisedSince(null, farm);
  const swapped = raisedSince(highest, other);
  assert.deepEqual(swapped.changes, [{ kind: 'workshop', what: 'Defense', from: 0, to: 5 }]);
  assert.deepEqual(raisedSince(swapped.highest, farm).changes, []);
  highest = swapped.highest;
  const bought = raisedSince(highest, levels([['workshop', 'Defense/Health', 3100], ['workshop', 'Defense/Thorns', 99], ['workshop', 'Attack/Damage', 2000]]));
  assert.deepEqual(bought.changes, [{ kind: 'workshop', what: 'Defense', from: 0, to: 104 }]);
});

test('an export that says little says nothing was raised', () => {
  const { highest } = raisedSince(null, levels([['lab', 'Labs Speed', 56]]));
  assert.deepEqual(raisedSince(highest, levelsOf({})).changes, []);
});

test('the first and the last copy of each battle are read', () => {
  const files = ['b10-2026-12-14T09-00-00-000-start.json', 'b1-2026-12-14T01-05-00-000-start.json', 'b1-2026-12-14T01-10-00-000-rewrite.json', 'b1-2026-12-14T07-00-00-000-end.json', 'b2-2026-12-14T07-01-00-000-start.json', 'notes.txt'];
  assert.deepEqual(endsOf(files).sort(), [files[0], files[1], files[3], files[4]].sort());
});

const hour = 3_600_000, day = 24 * hour;
const battle = (began: number, perHour: number, more: Partial<BattleSummary> = {}): BattleSummary => ({ id: 1, tier: 7, firstWave: 1, lastWave: 4000, rows: 1, skipped: 0, began, lastAt: began + 6 * hour, coinsValue: perHour * 6, gems: 0, upgradeLevels: 0, upgradeCost: 0, ...more });
const run = (battles: BattleSummary[]): RunSummary => ({ id: 'r', folders: [], started: 0, lastAt: 0, battles, restarts: 0, live: false });

test('a day is set between the battles played out on the tier farmed, three on each side at least', () => {
  const history = [run([
    battle(1 * day, 100), battle(2 * day, 120), battle(3 * day, 110), battle(6 * day, 300), battle(7 * day, 310), battle(8 * day, 290),
    // None of these is like them: ended early, another tier, a Dissonant run, a tournament.
    battle(6.5 * day, 10, { lastWave: 300 }), battle(6.6 * day, 9, { tier: 14, lastWave: 60, lastAt: 6.6 * day + hour }), battle(6.7 * day, 1, { dissonant: 'Utility' }), battle(6.8 * day, 1, { tournament: true }),
  ])];
  const battles = farmBattles(history);
  assert.equal(battles.length, 6);
  assert.deepEqual(besideOf(battles, 5 * day, 6 * day), { tier: 7, before: 110, after: 300 });
  // Two battles after it: nothing is said yet.
  assert.equal(besideOf(battles, 6 * day, 7 * day), null);
  assert.deepEqual(farmBattles([]), []);
});
