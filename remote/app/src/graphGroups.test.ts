import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { expect, test } from 'vitest';
import type { DashGroupName } from '@towercollect/protocol';
import { readFixture } from './fixtureFrames';
import { arranged } from './graphGroups';

const group = (long: string, ...views: string[]): DashGroupName => ({ long, short: long, views: views.map((view, id) => ({ id, long: view, mid: view, short: view, inner: 1 })) });

test('what a run earned comes first, and what is kept for the record is one group at the end', () => {
  const groups = readFixture(readFileSync(resolve(process.cwd(), '../../dashboard/testdata/play320.ndjson'), 'utf8')).hello.groups;
  const now = arranged(groups);
  expect(now.map((each) => each.long)).toEqual(['Economy', 'Battle', 'Cards and Perks', 'Run', 'Wave data']);
  expect(now[0].views[0].long).toBe('Coins');
  // No view is lost but the list of runs, which is History.
  const ids = (list: DashGroupName[]) => list.flatMap((each) => each.views.map((view) => view.long)).sort();
  expect([...ids(now), 'All runs'].sort()).toEqual(ids(groups));
});

test('a group the app does not know is kept, and one with nothing in it is not', () => {
  expect(arranged([group('Enemies', 'Per wave'), group('Cards', 'Cards'), group('Run', 'All runs'), group('Economy', 'Coins')]).map((each) => each.long)).toEqual(['Economy', 'Cards', 'Wave data']);
  expect(arranged([])).toEqual([]);
});
