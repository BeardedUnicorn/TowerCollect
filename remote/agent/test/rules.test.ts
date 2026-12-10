import { connect, createServer } from 'node:net';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { BattleSummary, RemoteStatus, RunSummary } from '@towercollect/protocol';
import { LineSplitter, PushPace, Throttle, captureArguments, cardSwitchSaid, dissonantAsked, someoneListens, withoutAsked, periodTotals, refusal, safeKey, speedAsked, tierAsked, toolCommandName, widgetKey, widgetSummary } from '../src/rules.ts';

test('a line may come in pieces, and several at once', () => {
  const splitter = new LineSplitter();
  assert.deepEqual(splitter.push('{"a":1}\n{"b"'), ['{"a":1}']);
  assert.deepEqual(splitter.push(':2}\n\n{"c":3}\n'), ['{"b":2}', '{"c":3}']);
  assert.deepEqual(splitter.push(''), []);
});

test('a command older than a minute is refused, and one already taken', () => {
  const now = 1_000_000;
  assert.equal(refusal({ type: 'pause', state: 'pending', createdAt: now - 5_000 }, now), null);
  assert.equal(refusal({ type: 'pause', state: 'pending', createdAt: now - 60_000 }, now), null);
  assert.match(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 61_000 }, now) ?? '', /61 seconds ago/);
  assert.equal(refusal({ type: 'pause', state: 'done', createdAt: now }, now), 'already taken');
  assert.equal(refusal({ type: 'pause', state: 'pending' }, now), 'the command does not say when it was sent');
  assert.equal(refusal(null, now), 'not a command');
});

test("the tool's names for the commands", () => {
  assert.equal(toolCommandName('stopTool'), 'stop');
  assert.equal(toolCommandName('pause'), 'pause');
  assert.equal(toolCommandName('setSpeed'), 'setSpeed');
});

test('a key the database takes', () => {
  assert.equal(safeKey('2026-12-09T00-13-55'), '2026-12-09T00-13-55');
  assert.equal(safeKey('my.run/one#[2]$'), 'my_run_one__2__');
});

test('what a command may ask for', () => {
  assert.equal(speedAsked(5), 5);
  assert.equal(speedAsked(3.26), 3.5);
  assert.equal(speedAsked(0), null);
  assert.equal(speedAsked('5'), null);
  assert.equal(tierAsked(7), 7);
  assert.equal(tierAsked(0), null);
  assert.equal(tierAsked(7.5), null);
  assert.equal(tierAsked(100), null);
});

test('what ./capture is started with', () => {
  assert.deepEqual(captureArguments('/s', { tier: 9, autoRestart: true, speed: 4.5 }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '9', '--auto-restart', '--speed', '4.5']);
  assert.deepEqual(captureArguments('/s', { tier: 1, autoRestart: false, speed: null }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '1']);
  // A Dissonant run, with a tab and with the game's own; a monitor starts nothing and keeps the speed.
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: true, speed: 5, dissonant: 'utility' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7', '--dissonant', 'utility', '--auto-restart', '--speed', '5']);
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, dissonant: 'keep' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7', '--dissonant']);
  assert.deepEqual(captureArguments('/s', { tier: null, autoRestart: false, speed: 9 }), ['--remote', '/s', '--plain', '--keep-speed']);
  assert.deepEqual(captureArguments('/s', { tier: null, autoRestart: true, speed: null }), ['--remote', '/s', '--plain', '--keep-speed', '--auto-restart']);
  // What the phone's switches leave out, for a run and for a monitor, in the tool's own order.
  assert.deepEqual(captureArguments('/s', { tier: 3, autoRestart: false, speed: null, without: ['gems', 'upgrades'] }), ['--remote', '/s', '--plain', '--no-gems', '--no-upgrades', '--auto-start', '--tier', '3']);
  assert.deepEqual(captureArguments('/s', { tier: null, autoRestart: false, speed: null, without: ['demon'] }), ['--remote', '/s', '--plain', '--no-demon', '--keep-speed']);
  assert.deepEqual(withoutAsked(undefined), []);
  assert.deepEqual(withoutAsked(['upgrades', 'gems', 'gems']), ['gems', 'upgrades']);
  assert.equal(withoutAsked(['stats']), null);
  assert.equal(withoutAsked('gems'), null);
  assert.equal(dissonantAsked(undefined), undefined);
  assert.equal(dissonantAsked('weapons'), 'weapons');
  assert.equal(dissonantAsked('labs'), null);
});

test('the newest value is written, at most once an interval', async () => {
  const written: string[] = [];
  const throttle = new Throttle(40, (key, value) => written.push(`${key}=${value}`));
  throttle.set('view', 'a');
  throttle.set('view', 'b');
  await new Promise((done) => setTimeout(done, 10));
  assert.deepEqual(written, ['view=b']);
  throttle.set('view', 'c');
  throttle.set('view', 'd');
  throttle.set('panels', 'p');
  await new Promise((done) => setTimeout(done, 10));
  assert.deepEqual(written, ['view=b', 'panels=p']);
  await new Promise((done) => setTimeout(done, 60));
  assert.deepEqual(written, ['view=b', 'panels=p', 'view=d']);
  // The same value again is not written again.
  throttle.set('view', 'd');
  await new Promise((done) => setTimeout(done, 60));
  assert.equal(written.length, 3);
  throttle.clear();
});

// MARK: - The widgets' figures

const hour = 60 * 60_000;
const day = 24 * hour;
/// A fixed "now" and the midnight before it, ten hours earlier (no clock of the machine's is asked).
const now = 1_800_000_000_000;
const midnight = now - 10 * hour;

function battle(began: number, lastAt: number, more: Partial<BattleSummary> = {}): BattleSummary {
  return { id: 1, tier: 7, firstWave: 1, lastWave: 100, rows: 100, skipped: 0, began, lastAt, gems: 0, upgradeLevels: 0, upgradeCost: 0, ...more };
}

function run(battles: BattleSummary[], live = false): RunSummary {
  return { id: `run-${battles[0]?.began ?? 0}`, folders: [], started: battles[0]?.began ?? 0, lastAt: battles.at(-1)?.lastAt ?? 0, battles, restarts: 0, live };
}

function status(more: Partial<RemoteStatus> = {}): RemoteStatus {
  return {
    v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', startedAt: now - hour, updatedAt: now, tier: 7, wave: 320, battle: 1,
    cashText: null, coinsText: null, coinsPerHour: 1000, wavesPerHour: 400, gameSpeed: 5, autoRestart: true, cardPreset: null, upgradePreset: null,
    gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, ...more,
  };
}

test('no history gives totals of nothing', () => {
  const empty = { coins: 0, cells: 0, gems: 0, capturedMs: 0, battles: 0 };
  assert.deepEqual(periodTotals([], null, now, midnight), { today: empty, week: empty });
});

test('a battle counts toward the day it was last seen in, and its time is clipped to the period', () => {
  const runs = [
    // Yesterday's, wholly: the week's only.
    run([battle(midnight - 5 * hour, midnight - 3 * hour, { coinsValue: 100, cellsValue: 10, gems: 2 })]),
    // Over midnight: today's, whole in coins, and only its two hours after midnight in time.
    run([battle(midnight - hour, midnight + 2 * hour, { coinsValue: 1000, cellsValue: 50, gems: 5 })]),
    // Eight days ago: nobody's.
    run([battle(now - 8 * day, now - 8 * day + hour, { coinsValue: 7, cellsValue: 7, gems: 7 })]),
    // Over the week's edge: the week's, with only its part inside.
    run([battle(now - 7 * day - hour, now - 7 * day + hour, { coinsValue: 10, gems: 1 })]),
  ];
  const { today, week } = periodTotals(runs, null, now, midnight);
  assert.deepEqual(today, { coins: 1000, cells: 50, gems: 5, capturedMs: 2 * hour, battles: 1 });
  assert.deepEqual(week, { coins: 1110, cells: 60, gems: 8, capturedMs: 2 * hour + 3 * hour + hour, battles: 3 });
});

test('a battle with no figures read counts as a battle and adds nothing', () => {
  const { today } = periodTotals([run([battle(midnight + hour, midnight + 2 * hour, { coinsValue: null, cells: '12' })])], null, now, midnight);
  assert.deepEqual(today, { coins: 0, cells: 0, gems: 0, capturedMs: hour, battles: 1 });
});

test('the battle in hand lasts until now and earns what the status says, when that is more', () => {
  const runs = [
    run([battle(midnight + hour, midnight + 2 * hour, { coinsValue: 500 }), battle(now - 2 * hour, now - 2 * hour, { coinsValue: 40, cellsValue: 9 })], true),
    // Not the live run: its last battle is as the history has it.
    run([battle(midnight + 3 * hour, midnight + 4 * hour, { coinsValue: 1 })]),
  ];
  const live = periodTotals(runs, { coinsEarned: 300, cellsEarned: 4 }, now, midnight).today;
  assert.deepEqual(live, { coins: 500 + 300 + 1, cells: 9, gems: 0, capturedMs: hour + 2 * hour + hour, battles: 3 });
  // With no capture running the history stands alone.
  const still = periodTotals(runs, null, now, midnight).today;
  assert.deepEqual(still, { coins: 541, cells: 9, gems: 0, capturedMs: 2 * hour, battles: 3 });
});

test('the widget has a run only while a capture runs', () => {
  const runs = [run([battle(now - hour, now - hour)], true)];
  const told = widgetSummary(status({ coinsEarnedText: '544.82M', coinsEarned: 544_820_000 }), 'running', runs, now, midnight);
  assert.deepEqual(told.run, { state: 'capturing', tier: 7, wave: 320, battle: 1, coinsEarnedText: '544.82M', coinsPerHour: 1000 });
  assert.equal(told.today.coins, 544_820_000);
  assert.equal(told.at, now);
  assert.equal(widgetSummary(status(), 'none', runs, now, midnight).run, null);
  assert.equal(widgetSummary(status({ mode: 'replay' }), 'running', runs, now, midnight).run, null);
  assert.equal(widgetSummary(status({ state: 'stopped' }), 'running', runs, now, midnight).run, null);
  assert.equal(widgetSummary(null, 'running', [], now, midnight).run, null);
  // A status from an older tool says nothing of what was earned.
  assert.equal(widgetSummary(status(), 'running', runs, now, midnight).run?.coinsEarnedText, null);
});

test('a summary is the same until something but its time changes', () => {
  const runs = [run([battle(now - hour, now - hour)], true)];
  const first = widgetSummary(status(), 'running', runs, now, midnight);
  const later = widgetSummary(status(), 'running', runs, now + 20_000, midnight);
  assert.equal(widgetKey(first), widgetKey(later));
  assert.notEqual(widgetKey(first), widgetKey(widgetSummary(status({ wave: 321 }), 'running', runs, now + 20_000, midnight)));
});

test('a summary is pushed at most once a minute, unless it is urgent', () => {
  const pace = new PushPace(60_000);
  assert.equal(pace.take('a', 0), true);
  assert.equal(pace.take('b', 30_000), false);
  assert.equal(pace.take('b', 59_999), false);
  assert.equal(pace.take('b', 60_000), true);
  // Nothing new is not sent again, however long it has been.
  assert.equal(pace.take('b', 500_000), false);
  // A battle's end goes at once, changed or not, and the minute starts again from it.
  assert.equal(pace.take('b', 500_001, true), true);
  assert.equal(pace.take('c', 500_002), false);
  assert.equal(pace.take('c', 560_001), true);
});

test('what the one-off card switch printed is what the phone is told', () => {
  assert.deepEqual(cardSwitchSaid('{"cardPreset":"Farm","done":true,"message":"the game is on the card preset Farm","presets":["Farm","DISSONANT"]}\n'), {
    done: true, message: 'the game is on the card preset Farm', cardPreset: 'Farm', presets: ['Farm', 'DISSONANT'],
  });
  // What the tool says before its answer is passed over; the last line of JSON is the answer.
  assert.deepEqual(cardSwitchSaid('a warning\n{"done":false,"message":"a battle is in progress: the game changes cards only between battles","presets":[]}'), {
    done: false, message: 'a battle is in progress: the game changes cards only between battles', presets: [],
  });
  assert.equal(cardSwitchSaid('').done, false);
  assert.equal(cardSwitchSaid('not json').message, 'the tool did not say how the switch went');
});

test('an agent already listening is found, and a socket file nobody answers on is not', async () => {
  const path = `${mkdtempSync(`${tmpdir()}/tc-agent-`)}/remote.sock`;
  assert.equal(await someoneListens(path, (at) => connect(at)), false);
  const server = createServer(() => {});
  await new Promise<void>((up) => server.listen(path, up));
  assert.equal(await someoneListens(path, (at) => connect(at)), true);
  await new Promise<void>((down) => server.close(() => down()));
  assert.equal(await someoneListens(path, (at) => connect(at)), false);
});
