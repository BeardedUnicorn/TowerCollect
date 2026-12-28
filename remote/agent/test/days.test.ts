// The runs by the day (remote/protocol/days.ts): what each day earned, how long a capture was
// recording in it, and when. The agent's totals and the Mac app's All time view both come from it.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import { daysOf, earnedBetween, earnedBy, earnedIn, folderTime, gameLength, localMidnight, nextMidnight, recordedStretches } from '@towercollect/protocol/days';

const hour = 3_600_000;
/// Noon on 14 December 2026, by this machine's clock, and that day's midnight.
const now = new Date(2026, 11, 14, 12, 0, 0).getTime();
const midnight = localMidnight(now);
const yesterday = localMidnight(midnight - 1);

const battle = (began: number, lastAt: number, more: Partial<BattleSummary> = {}): BattleSummary => ({
  id: 1, tier: 7, firstWave: 1, lastWave: 100, rows: 100, skipped: 0, began, lastAt, gems: 0, upgradeLevels: 0, upgradeCost: 0, endedAt: 100, ...more,
});
const run = (battles: BattleSummary[], more: Partial<RunSummary> = {}): RunSummary => ({
  id: 'r', folders: ['r'], started: battles[0]?.began ?? 0, lastAt: battles.at(-1)?.lastAt ?? 0, battles, restarts: 0, live: false, ...more,
});
const near = (got: number, wanted: number) => assert.ok(Math.abs(got - wanted) <= 1e-6 * Math.max(1, Math.abs(wanted)), `${got} is not ${wanted}`);

test('a battle the Mac slept through has its coins after the sleep, and one the tool was stopped in has them through it', () => {
  // From 22:00, the Mac asleep from 23:00 to 07:00, ended at 09:00: three hours by the game's clock, which stands
  // while the Mac sleeps (2026-12-22: 17,033.27 s before a sleep of five hours, 17,033.67 after).
  const began = midnight - 2 * hour, slept: [number, number] = [midnight - hour, midnight + 7 * hour], end = midnight + 9 * hour;
  const course: Array<[number, number, number]> = [[100, 100, 1800], [200, 400, 2 * 3600], [300, 900, 3 * 3600]];
  const asleep = earnedBy(battle(began, end, { coinsValue: 900, realTime: '3h 0m 0s', gaps: [slept], course }));
  // Two hours in is an hour after the sleep, at 08:00. (It was 00:00, in the middle of it.)
  assert.equal(asleep.coins.find(([, coins]) => coins === 400)?.[0], midnight + 8 * hour);
  // Nothing was earned while the Mac slept, and the last hour's 500 are the morning's.
  near(earnedBetween(asleep, midnight, midnight + 7 * hour).coins, 0);
  near(earnedBetween(asleep, midnight + 8 * hour, midnight + 9 * hour + 1).coins, 500);
  // The tool stopped for those hours, and the game went on: eleven hours by its clock. Nothing is moved.
  const longer: Array<[number, number, number]> = [[100, 100, 1800], [200, 400, 6 * 3600], [300, 900, 11 * 3600]];
  const stopped = earnedBy(battle(began, end, { coinsValue: 900, realTime: '11h 0m 0s', gaps: [slept], course: longer }));
  assert.equal(stopped.coins.find(([, coins]) => coins === 400)?.[0], began + 6 * hour);
});

test('a day is from this machine\'s midnight to the next, whatever its length', () => {
  assert.equal(new Date(midnight).getHours(), 0);
  assert.equal(nextMidnight(yesterday), midnight);
  // The days the clocks change in the United States in 2026 are 23 and 25 hours long where they
  // are kept; a day is still one day of the calendar. (Where they are not kept, each is 24.)
  for (const [month, date] of [[2, 8], [10, 1]]) {
    const start = new Date(2026, month, date).getTime(), end = nextMidnight(start);
    assert.equal(new Date(end).getDate(), new Date(2026, month, date + 1).getDate());
    assert.ok([23, 24, 25].includes((end - start) / hour));
  }
});

test('the game\'s lengths and a folder\'s name are read as times', () => {
  assert.equal(gameLength('2h 15m 53s'), ((2 * 60 + 15) * 60 + 53) * 1000);
  assert.equal(gameLength('1d 2h'), 26 * hour);
  assert.equal(gameLength('soon'), null);
  assert.equal(gameLength(''), null);
  assert.equal(folderTime('2026-12-13T20-04-37'), new Date(2026, 11, 13, 20, 4, 37).getTime());
  assert.equal(folderTime('play320'), null);
});

test('no runs are no days', () => {
  assert.deepEqual(daysOf([], null, now), { days: [], cellsSpread: 0, battles: 0 });
});

test('every day from the first battle to today is there, with what was earned and recorded in it', () => {
  // Two days ago, three hours: 300 coins. Yesterday nothing at all. Today, an hour so far.
  const runs = [
    run([battle(yesterday - 20 * hour, yesterday - 17 * hour, { coinsValue: 300, cellsValue: 30, gems: 4 })]),
    run([battle(midnight + 2 * hour, midnight + 3 * hour, { coinsValue: 50, cellsValue: 5, gems: 1 })]),
  ];
  const { days, battles } = daysOf(runs, null, now);
  assert.equal(battles, 2);
  assert.deepEqual(days.map((day) => day.start), [localMidnight(yesterday - 1), yesterday, midnight]);
  assert.deepEqual(days.map((day) => [day.coins, day.cells, day.gems, day.recordedMs, day.battleMs, day.ended]), [
    [300, 30, 4, 3 * hour, 3 * hour, 1], [0, 0, 0, 0, 0, 0], [50, 5, 1, hour, hour, 1],
  ]);
  assert.deepEqual(days[2].stretches, [[midnight + 2 * hour, midnight + 3 * hour]]);
  // Each stretch says the run it is of.
  assert.deepEqual(days.map((day) => day.stretchRuns), [['r'], [], ['r']]);
});

test('a battle over midnight has each day\'s part: its coins and cells by its course, its time by the clock', () => {
  // From ten at night to four in the morning. The game says 100 coins and 1 cell by midnight
  // (two hours in), and 900 and 90 by its end.
  const long = battle(midnight - 2 * hour, midnight + 4 * hour, {
    coinsValue: 900, cellsValue: 90, gems: 6, realTime: '6h 0m 0s',
    course: [[50, 100, 7200, 1], [200, 900, 21600, 90]],
  });
  const { days, cellsSpread } = daysOf([run([long])], null, now);
  assert.equal(cellsSpread, 0);
  const [before, today] = days;
  near(before.coins, 100);
  near(today.coins, 800);
  near(before.cells, 1);
  near(today.cells, 89);
  // Gems are whole, and the day's the battle was last seen in.
  assert.deepEqual([before.gems, today.gems], [0, 6]);
  assert.deepEqual([before.recordedMs, today.recordedMs], [2 * hour, 4 * hour]);
  assert.deepEqual([before.battleMs, today.battleMs], [2 * hour, 4 * hour]);
  assert.deepEqual([before.ended, today.ended], [0, 1]);
  assert.deepEqual(before.stretches, [[midnight - 2 * hour, midnight]]);
  assert.deepEqual(today.stretches, [[midnight, midnight + 4 * hour]]);
  // The same between any two moments: the hour either side of midnight. (Fifty an hour before
  // it, and two hundred an hour after: 800 in four hours.)
  near(earnedIn([run([long])], null, now, midnight - hour, midnight + hour).coins, 50 + 200);
});

test('a battle with no course earned evenly, and one whose course has no cells has them evenly', () => {
  const plain = battle(midnight - hour, midnight + 3 * hour, { coinsValue: 400, cellsValue: 40 });
  const { days, cellsSpread } = daysOf([run([plain])], null, now);
  near(days[0].coins, 100);
  near(days[1].coins, 300);
  near(days[0].cells, 10);
  assert.equal(cellsSpread, 1);
  const older = battle(midnight - 2 * hour, midnight + 2 * hour, { coinsValue: 400, cellsValue: 40, realTime: '4h 0m 0s', course: [[50, 40, 7200], [100, 400, 14400]] });
  const kept = daysOf([run([older])], null, now);
  near(kept.days[0].coins, 40);
  near(kept.days[0].cells, 20);
  assert.equal(kept.cellsSpread, 1);
  // A battle with no cells at all is not one whose cells were spread.
  assert.equal(daysOf([run([battle(midnight + hour, midnight + 2 * hour, { coinsValue: 5 })])], null, now).cellsSpread, 0);
});

test('time with nothing recorded is not recorded, and the battle went on through it', () => {
  // Nine hours over midnight, the tool stopped from two before midnight to two after.
  const stopped = battle(midnight - 5 * hour, midnight + 4 * hour, { coinsValue: 900, gaps: [[midnight - 2 * hour, midnight + 2 * hour]] });
  assert.deepEqual(recordedStretches(stopped), [[midnight - 5 * hour, midnight - 2 * hour], [midnight + 2 * hour, midnight + 4 * hour]]);
  const { days } = daysOf([run([stopped])], null, now);
  assert.deepEqual([days[0].recordedMs, days[1].recordedMs], [3 * hour, 2 * hour]);
  assert.deepEqual([days[0].battleMs, days[1].battleMs], [5 * hour, 4 * hour]);
  assert.deepEqual(days[0].stretches, [[midnight - 5 * hour, midnight - 2 * hour]]);
  assert.deepEqual(days[1].stretches, [[midnight + 2 * hour, midnight + 4 * hour]]);
  near(days[0].coins, 500);
});

test('a battle the capture took over part-way began when the game says it did', () => {
  // Seen from eleven at night; the game says it had run three hours by one in the morning.
  const taken = battle(midnight - hour, midnight + hour, { coinsValue: 300, realTime: '3h 0m 0s' });
  const earned = earnedBy(taken);
  assert.equal(earned.began, midnight - 2 * hour);
  const { days } = daysOf([run([taken])], null, now);
  near(days[0].coins, 200);
  assert.deepEqual([days[0].recordedMs, days[0].battleMs], [hour, 2 * hour]);
  // A length the game cannot have said (misread) is not gone by.
  assert.equal(earnedBy(battle(midnight - hour, midnight + hour, { coinsValue: 300, realTime: '900d 3h' })).began, midnight - hour);
});

test('the battle in hand goes on until now, and has earned what the status says', () => {
  // Begun at nine this morning; the history last read it at ten, with 100 coins. It is noon, and
  // the capture says 400.
  const going = battle(midnight + 9 * hour, midnight + 10 * hour, { coinsValue: 100, endedAt: null });
  const runs = [run([going], { live: true })];
  const live = daysOf(runs, { coinsEarned: 400, cellsEarned: 12 }, now).days.at(-1)!;
  near(live.coins, 400);
  near(live.cells, 12);
  assert.deepEqual([live.recordedMs, live.ended], [3 * hour, 0]);
  assert.deepEqual(live.stretches, [[midnight + 9 * hour, now]]);
  // With no capture running it is as the history has it.
  const still = daysOf(runs, null, now).days.at(-1)!;
  assert.deepEqual([still.coins, still.recordedMs], [100, hour]);
});

test('a recording started again is marked on its day, by its folder\'s name', () => {
  const stamp = (at: number) => { const d = new Date(at), two = (n: number) => String(n).padStart(2, '0'); return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}T${two(d.getHours())}-${two(d.getMinutes())}-${two(d.getSeconds())}`; };
  const first = midnight - 3 * hour, second = midnight - hour, third = midnight + 2 * hour;
  const restarted = run([battle(first, midnight + 4 * hour, { coinsValue: 10 })], { folders: [stamp(first), stamp(second), stamp(third), 'not-a-time'] });
  const { days } = daysOf([restarted], null, now);
  assert.deepEqual(days.map((day) => day.restarts), [[second], [third]]);
});
