import { connect, createServer } from 'node:net';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { defaultShow, type BattleSummary, type RemoteStatus, type RunSummary } from '@towercollect/protocol';
import {
  LineSplitter, PushPace, Throttle, askedFor, captureArguments, setupAsked, startAsked, cardSwitchSaid, workshopSwitchSaid, dissonantAsked, dissonantPresets, filled, lastWords, markLive, mayAttach, otherMac, periodTotals,
  argsProblem, phoneName, presetAsked, presetNames, refusal, safeKey, someoneListens, speedAsked, statusNews, stepIsNew, tierAsked, toolCommandName, troubleOf,
  battleMs, stallOf, stallTimes, widgetBattles, widgetKey, widgetSummary, withoutAsked, powerSaid, commandWords, launchWords, senderWords,
} from '../src/rules.ts';
import { outageNews, outageOverMs } from '@towercollect/protocol/outage';

test('a line may come in pieces, and several at once', () => {
  const splitter = new LineSplitter();
  assert.deepEqual(splitter.push('{"a":1}\n{"b"'), ['{"a":1}']);
  assert.deepEqual(splitter.push(':2}\n\n{"c":3}\n'), ['{"b":2}', '{"c":3}']);
  assert.deepEqual(splitter.push(''), []);
});

test('a command older than a minute is refused, and one already taken', () => {
  const now = 1_000_000;
  assert.equal(refusal({ type: 'pause', state: 'pending', createdAt: now - 5_000, askedAt: now - 5_000 }, now), null);
  assert.equal(refusal({ type: 'pause', state: 'pending', createdAt: now - 60_000, askedAt: now - 60_000 }, now), null);
  assert.match(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 61_000, askedAt: now - 61_000 }, now) ?? '', /61 seconds ago/);
  assert.equal(refusal({ type: 'pause', state: 'done', createdAt: now, askedAt: now }, now), 'This command was already taken');
  assert.equal(refusal({ type: 'pause', state: 'pending' }, now), 'The command does not say when it was sent');
  assert.equal(refusal(null, now), 'This is not a command');
});

test('a command is as old as its tap, however late the phone could send it', () => {
  const now = 10_000_000;
  // Tapped in a tunnel an hour ago, and sent by the phone as it came out of it.
  assert.match(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 200, askedAt: now - 3_600_000 }, now) ?? '', /3600 seconds ago/);
  assert.equal(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 200, askedAt: now - 900 }, now), null);
  // A phone whose clock runs ahead does not make a command any newer than the database had it.
  assert.match(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 90_000, askedAt: now + 50_000 }, now) ?? '', /90 seconds ago/);
  // A command that does not say when it was tapped is not done: queued on a phone that was cut
  // off, it would be stamped as new when the phone came back.
  assert.match(refusal({ type: 'endBattle', state: 'pending', createdAt: now - 200 }, now) ?? '', /does not say when it was asked for/);
});

test('one tool at a time: a capture before a replay before a viewer, and the first of two alike', () => {
  const tool = (mode: 'capture' | 'replay' | 'browse', pid: number) => ({ mode, pid });
  assert.equal(mayAttach(null, tool('browse', 1)), true);
  assert.equal(mayAttach(tool('browse', 1), tool('capture', 2)), true);
  assert.equal(mayAttach(tool('browse', 1), tool('replay', 2)), true);
  assert.equal(mayAttach(tool('capture', 2), tool('browse', 1)), false);
  assert.equal(mayAttach(tool('capture', 2), tool('replay', 1)), false);
  // Two captures of one game: the first stays, so they do not take turns.
  assert.equal(mayAttach(tool('capture', 2), tool('capture', 3)), false);
  assert.equal(mayAttach(tool('browse', 1), tool('browse', 2)), false);
  // The same tool come back is always let in.
  assert.equal(mayAttach(tool('capture', 2), tool('capture', 2)), true);
});

test("the upgrade presets' names, from the file as the tool reads it", () => {
  // An object by name; what begins with _ or $ is a note (Upgrades.swift's parsePresets).
  assert.deepEqual(presetNames('{"_about":"x","$schema":"y","Farm":{"buy":[]},"Push":{"buy":[]}}'), ['Farm', 'Push']);
  assert.deepEqual(presetNames('not json'), []);
  assert.deepEqual(presetNames('[]'), []);
  assert.deepEqual(presetNames('null'), []);
});

test('the presets for Dissonant runs are known by the tab each goes without, with their cards', () => {
  const file = { _about: 'x', Farm: { buy: [] }, 'No attack': { dissonant: 'Attack', cards: { preset: 'DISSONANT', equip: ['Health', 'Coins'] }, buy: [] }, 'No utility': { dissonant: 'utility', buy: [] }, Odd: { dissonant: 'orbs', buy: [] } };
  assert.deepEqual(dissonantPresets(JSON.stringify(file)), { attack: { upgrades: 'No attack', cards: { in: 'DISSONANT', equip: ['Health', 'Coins'] } }, utility: { upgrades: 'No utility' } });
  assert.equal(dissonantPresets('{"Farm":{"buy":[]}}'), null);
  assert.equal(dissonantPresets('not json'), null);
});

test('the upgrade preset a run asks for: one there is, or the card preset decides', () => {
  const names = ['Farm', 'Push'];
  assert.deepEqual(presetAsked(undefined, names), { name: null });
  assert.deepEqual(presetAsked('auto', names), { name: null });
  assert.deepEqual(presetAsked('Push', names), { name: 'Push' });
  // As the tool compares them: without case, or the spaces around them.
  assert.deepEqual(presetAsked(' push ', names), { name: 'Push' });
  // One since taken out of the file would end the run as it starts: it goes by the card preset, and that is said.
  assert.deepEqual(presetAsked('Old', names), { name: null, missing: 'Old' });
  assert.deepEqual(presetAsked(7, names), { name: null });
});

test('a run is started with its upgrade preset, unless it buys nothing', () => {
  const run = { tier: 7, autoRestart: false, speed: null };
  assert.deepEqual(captureArguments('/s', { ...run, upgrades: 'Push' }), ['--remote', '/s', '--plain', '--upgrades', 'Push', '--auto-start', '--tier', '7']);
  assert.deepEqual(captureArguments('/s', { ...run, tier: null, upgrades: 'Push' }), ['--remote', '/s', '--plain', '--upgrades', 'Push', '--keep-speed']);
  // (--no-upgrades with --upgrades would buy.)
  assert.deepEqual(captureArguments('/s', { ...run, upgrades: 'Push', without: ['upgrades'] }), ['--remote', '/s', '--plain', '--no-upgrades', '--auto-start', '--tier', '7']);
  assert.deepEqual(captureArguments('/s', { ...run, upgrades: null }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7']);
});

test('a step to another battle or run is taken once, and an old one is not', () => {
  const now = 5_000_000;
  const request = { show: defaultShow, scope: 'open' as const, run: 'r', scopeSeq: 12, updatedAt: now - 300 };
  // The first thing this phone has asked since the agent started: new by the clock.
  assert.equal(stepIsNew(request, undefined, now), true);
  assert.equal(stepIsNew({ ...request, updatedAt: now - 120_000 }, undefined, now), false);
  assert.equal(stepIsNew(request, 11, now), true);
  assert.equal(stepIsNew(request, 12, now), false);
  assert.equal(stepIsNew({ show: defaultShow, updatedAt: now }, 11, now), false);
  // A step is one of the viewer's own and nothing else: its name goes to the tool as a command's.
  for (const scope of ['endBattle', 'stop', 'pause', 'resume', 'setSpeed', 'start']) {
    assert.equal(stepIsNew({ ...request, scope: scope as never }, undefined, now), false, scope);
    assert.equal(stepIsNew({ ...request, scope: scope as never }, 11, now), false, scope);
  }
  // The first is not one from the future: the time is the phone's own word.
  assert.equal(stepIsNew({ ...request, updatedAt: now + 3_600_000 }, undefined, now), false);
});

test('what the catalog does not know yet takes nothing away', () => {
  assert.deepEqual(filled({ cardPresets: [], cardPreset: null, upgradePresets: ['Farm'], tier: undefined }), { upgradePresets: ['Farm'] });
  assert.deepEqual(filled({ cardPresets: ['A'], cardPreset: 'A', tier: 7 }), { cardPresets: ['A'], cardPreset: 'A', tier: 7 });
});

test('the run being captured is the one whose folder the tool names', () => {
  const runs = [run([battle(1, 2)]), { ...run([battle(3, 4)]), folders: ['2026-12-09T19-42-43', '2026-12-09T19-50-00'] }];
  assert.deepEqual(markLive(runs, '/Users/m/out/2026-12-09T19-50-00').map((each) => each.live), [false, true]);
  assert.deepEqual(markLive(runs, 'out/2026-12-09T19-50-00/').map((each) => each.live), [false, true]);
  assert.deepEqual(markLive(runs, null).map((each) => each.live), [false, false]);
  assert.deepEqual(markLive(runs, '').map((each) => each.live), [false, false]);
  // And it is no longer once nothing is captured, whatever was said of it before.
  assert.deepEqual(markLive([{ ...runs[1], live: true }], null).map((each) => each.live), [false]);
});

test("a capture's last words are why it ended", () => {
  assert.equal(
    lastWords("Build complete! (0.22 sec)\nThe tool could not read the game's speed. (The game's window as it was is kept as failed-2026.png.)\n\n"),
    "The tool could not read the game's speed.",
  );
  assert.equal(lastWords('Building…\n/x/y.swift:3:1: error: cannot find x in scope\nerror: emit-module command failed\n'), 'error: emit-module command failed');
  assert.equal(lastWords('\x1b[31mred\x1b[0m\n'), 'red');
  assert.equal(lastWords('  \n\n'), null);
  assert.equal(lastWords('x'.repeat(900))!.length, 300);
});

test("what is news in a run's status", () => {
  const before = status({ state: 'starting', tier: null, wave: null });
  const said = (now: RemoteStatus, was: RemoteStatus | null = before) => statusNews(was, now).map((each) => (each.warning ? '! ' : '') + each.text);
  assert.deepEqual(said(before, null), ['Waiting for a battle']);
  assert.deepEqual(said(status({ tier: 7, wave: 1 })), ['Capturing: Tier 7, wave 1']);
  // A new wave, or more coins, is not news.
  assert.deepEqual(said(status({ wave: 321, coinsPerHour: 5 }), status({ wave: 320 })), []);
  assert.deepEqual(said(status({ state: 'paused' }), status()), ['Paused']);
  assert.deepEqual(said(status({ state: 'stopping' }), status()), ['Stopping']);
  assert.deepEqual(said(status({ recogniserFailing: true }), status()), ['! Text recognition is failing']);
  assert.deepEqual(said(status(), status({ recogniserFailing: true })), ['Text recognition is working again']);
  assert.deepEqual(said(status({ quiet: 1 }), status()), ['! No new wave for a while']);
  assert.deepEqual(said(status({ quiet: 2 }), status({ quiet: 1 })), ['! Stalled: no new wave']);
  assert.deepEqual(said(status(), status({ quiet: 2 })), ['Waves are coming again']);
});

test('an account has one Mac at work at a time', () => {
  const now = 10_000_000;
  const other = { online: true, machine: 'a', host: 'studio.local', lastSeen: now - 30_000 };
  assert.equal(otherMac(other, 'b', now), 'studio.local');
  assert.equal(otherMac(other, 'a', now), null, 'itself, come back');
  assert.equal(otherMac({ ...other, online: false }, 'b', now), null);
  // One that went without a word, long ago, has not got the account for ever.
  assert.equal(otherMac({ ...other, lastSeen: now - 600_000 }, 'b', now), null);
  assert.equal(otherMac(null, 'b', now), null);
  // An agent from before there was a word for it.
  assert.equal(otherMac({ ...other, machine: undefined }, 'b', now), null);
});

test('what the agent is asked on its command line', () => {
  assert.deepEqual(askedFor([]), { what: 'run', login: false, plain: false });
  assert.deepEqual(askedFor(['--login']), { what: 'run', login: true, plain: false });
  assert.deepEqual(askedFor(['--', '--login']), { what: 'run', login: true, plain: false });
  // The log as lines, as before the agent had a screen.
  assert.deepEqual(askedFor(['--plain']), { what: 'run', login: false, plain: true });
  assert.deepEqual(askedFor(['--login', '--plain']), { what: 'run', login: true, plain: true });
  assert.deepEqual(askedFor(['--plain', '--login']), { what: 'run', login: true, plain: true });
  assert.equal(askedFor(['--plain', '--logout']).what, 'wrong');
  assert.deepEqual(askedFor(['--logout']), { what: 'logout' });
  assert.deepEqual(askedFor(['--invite', 'a.friend@example.com']), { what: 'invite', email: 'a.friend@example.com' });
  assert.deepEqual(askedFor(['--uninvite', 'a@example.com']), { what: 'uninvite', email: 'a@example.com' });
  for (const wrong of [['--invite'], ['--invite', '--login'], ['--invite', 'nobody'], ['--invite', 'a@b', 'c@d'], ['--login', 'me'], ['--frobnicate']]) assert.equal(askedFor(wrong).what, 'wrong', wrong.join(' '));
});

test('a phone is named by a few letters of its id', () => {
  assert.equal(phoneName('dk3j9x0a1mabcd'), 'phone dk3j9');
  assert.equal(phoneName(undefined), 'a phone');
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
  // Over the fastest by halves it is the control's top, which is no half: x6.1 on 2026-12-27, and x6.0 here until then.
  assert.equal(speedAsked(6), 6);
  assert.equal(speedAsked(6.1), 6.1);
  assert.equal(speedAsked(6.14), 6.1);
  assert.equal(speedAsked(6.5), 6.5);
  assert.equal(speedAsked(0), null);
  assert.equal(speedAsked('5'), null);
  assert.equal(tierAsked(7), 7);
  assert.equal(tierAsked(0), null);
  assert.equal(tierAsked(7.5), null);
  assert.equal(tierAsked(100), null);
});

test("a command's arguments are of the types the tool reads them as", () => {
  assert.equal(argsProblem(undefined), null);
  assert.equal(argsProblem({ speed: 4.5, on: true, name: 'Farm', what: 'gems', tier: 7, dissonant: 'keep', without: ['gems'], upgrades: 'auto' }), null);
  // The tool reads a command whose arguments it cannot decode as no command at all.
  assert.match(argsProblem({ speed: '6' }) ?? '', /speed/);
  assert.match(argsProblem({ tier: 7.5 }) ?? '', /tier/);
  assert.match(argsProblem({ on: 'yes' }) ?? '', /on/);
  assert.match(argsProblem({ name: 5 }) ?? '', /name/);
  assert.match(argsProblem({ without: 'gems' }) ?? '', /without/);
  assert.match(argsProblem([1]) ?? '', /details of the command/);
  assert.match(refusal({ type: 'setSpeed', args: { speed: '6' } as never, state: 'pending', createdAt: now, askedAt: now }, now) ?? '', /speed/);
});

test('what ./capture is started with', () => {
  assert.deepEqual(captureArguments('/s', { tier: 9, autoRestart: true, speed: 4.5 }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '9', '--auto-restart', '--speed', '4.5']);
  assert.deepEqual(captureArguments('/s', { tier: 1, autoRestart: false, speed: null }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '1']);
  // A Dissonant run, with a tab and with the game's own; a monitor starts nothing and keeps the speed.
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: true, speed: 5, dissonant: 'utility' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7', '--dissonant', 'utility', '--auto-restart', '--speed', '5']);
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, dissonant: 'keep' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7', '--dissonant']);
  assert.deepEqual(captureArguments('/s', { tier: null, autoRestart: false, speed: 9 }), ['--remote', '/s', '--plain', '--keep-speed']);
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, when: 'now' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7', '--start-when', 'now']);
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, when: 'next' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7']);
  // A tournament: entered from the main menu, the league its tier; the free ticket, or a capped price.
  assert.deepEqual(captureArguments('/s', { kind: 'tournament', tier: null, autoRestart: true, speed: null, ticketGems: 20 }), ['--remote', '/s', '--plain', '--auto-start', '--tournament', '--ticket-gems', '20', '--auto-restart']);
  assert.deepEqual(captureArguments('/s', { kind: 'tournament', tier: null, autoRestart: false, speed: null, ticketGems: 0, when: 'now' }), ['--remote', '/s', '--plain', '--auto-start', '--tournament', '--start-when', 'now']);
  // Every wave, asked for: --collect full; auto is the tool's own choice, and said by nothing.
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, collect: 'full' }), ['--remote', '/s', '--plain', '--collect', 'full', '--auto-start', '--tier', '7']);
  assert.deepEqual(captureArguments('/s', { tier: 7, autoRestart: false, speed: null, collect: 'auto' }), ['--remote', '/s', '--plain', '--auto-start', '--tier', '7']);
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
  assert.deepEqual(periodTotals([], null, now, midnight), { today: empty, yesterday: empty, week: empty });
});

/// Two figures the same to a millionth part: what is earned in a part of a battle is a fraction of it.
const near = (got: number, wanted: number) => assert.ok(Math.abs(got - wanted) <= 1e-6 * Math.max(1, Math.abs(wanted)), `${got} is not ${wanted}`);

test('coins and cells are a period\'s when they were earned in it, and a battle\'s time is clipped to the period', () => {
  const runs = [
    // Yesterday's, wholly: the week's too.
    run([battle(midnight - 5 * hour, midnight - 3 * hour, { coinsValue: 100, cellsValue: 10, gems: 2 })]),
    // Over midnight, an hour before and two after, with no course: a third is yesterday's and two
    // thirds today's. Its gems are whole, and today's, as its count is: it was last seen today.
    run([battle(midnight - hour, midnight + 2 * hour, { coinsValue: 1000, cellsValue: 50, gems: 5 })]),
    // Eight days ago: nobody's.
    run([battle(now - 8 * day, now - 8 * day + hour, { coinsValue: 7, cellsValue: 7, gems: 7 })]),
    // Over the week's edge: the half earned inside it is the week's.
    run([battle(now - 7 * day - hour, now - 7 * day + hour, { coinsValue: 10, gems: 1 })]),
  ];
  const { today, yesterday, week } = periodTotals(runs, null, now, midnight, midnight - day);
  near(today.coins, 2000 / 3);
  near(today.cells, 100 / 3);
  assert.deepEqual([today.gems, today.capturedMs, today.battles], [5, 2 * hour, 1]);
  near(yesterday.coins, 100 + 1000 / 3);
  near(yesterday.cells, 10 + 50 / 3);
  // Yesterday has its own battle, and the hour before midnight of the one that is today's.
  assert.deepEqual([yesterday.gems, yesterday.capturedMs, yesterday.battles], [2, 2 * hour + hour, 1]);
  near(week.coins, 100 + 1000 + 5);
  near(week.cells, 60);
  assert.deepEqual([week.gems, week.capturedMs, week.battles], [8, 2 * hour + 3 * hour + hour, 3]);
});

test('a battle with a course has each day\'s part of it by what the game said it had earned by then', () => {
  // Four hours over midnight, two each side. By the game's clock it had 200 coins and 20 cells at
  // two hours (midnight), and 1,000 and 400 at its end: most of both came after midnight.
  const long = battle(midnight - 2 * hour, midnight + 2 * hour, {
    coinsValue: 1000, cellsValue: 400, realTime: '4h 0m 0s',
    course: [[50, 100, 3600, 10], [100, 200, 7200, 20], [150, 1000, 14400, 400]],
  });
  const { today, yesterday } = periodTotals([run([long])], null, now, midnight, midnight - day);
  near(yesterday.coins, 200);
  near(today.coins, 800);
  near(yesterday.cells, 20);
  near(today.cells, 380);
  // A course from a tool that did not yet say the cells: the coins by the course, the cells evenly.
  const older = { ...long, course: long.course!.map(([wave, coins, seconds]) => [wave, coins, seconds] as [number, number, number]) };
  const before = periodTotals([run([older])], null, now, midnight, midnight - day);
  near(before.yesterday.coins, 200);
  near(before.yesterday.cells, 200);
  near(before.today.cells, 200);
  // A battle the capture took over an hour before midnight, which the game says began three hours
  // earlier: what it earned before the capture was there is yesterday's all the same.
  const taken = battle(midnight - hour, midnight + hour, { coinsValue: 500, realTime: '4h 0m 0s' });
  const over = periodTotals([run([taken])], null, now, midnight, midnight - day);
  near(over.yesterday.coins, 375);
  near(over.today.coins, 125);
  assert.deepEqual([over.yesterday.capturedMs, over.today.capturedMs], [hour, hour]);
});

test('yesterday is the day before, from its midnight to today\'s', () => {
  const at = (from: number, coinsValue: number) => run([battle(from, from + hour, { coinsValue })]);
  const runs = [at(midnight - day - 2 * hour, 1), at(midnight - day, 10), at(midnight - 2 * hour, 100), at(midnight - hour, 1000)];
  // The last was last seen at midnight itself: it is counted among today's battles, and all it
  // earned was earned yesterday. The first ended before yesterday began.
  const { today, yesterday } = periodTotals(runs, null, now, midnight, midnight - day);
  near(yesterday.coins, 1110);
  assert.deepEqual([yesterday.cells, yesterday.gems, yesterday.capturedMs, yesterday.battles], [0, 0, 3 * hour, 2]);
  assert.deepEqual([today.coins, today.battles, today.capturedMs], [0, 1, 0]);
});

test('a change in yesterday alone is a change', () => {
  const summary = widgetSummary(null, 'none', [], now, midnight);
  assert.notEqual(widgetKey(summary), widgetKey({ ...summary, yesterday: { ...summary.yesterday!, gems: 5 } }));
});

test('time with nothing recorded is not time captured', () => {
  // Nine hours over midnight, the Mac asleep for four of them: from two before midnight to two after.
  const asleep = battle(midnight - 5 * hour, midnight + 4 * hour, { coinsValue: 7, gaps: [[midnight - 2 * hour, midnight + 2 * hour]] });
  const { today, yesterday, week } = periodTotals([run([asleep])], null, now, midnight, midnight - day);
  assert.deepEqual([yesterday.capturedMs, today.capturedMs, week.capturedMs], [3 * hour, 2 * hour, 5 * hour]);
  // (The game went on while nothing was recorded: five ninths of what it earned was yesterday's.)
  near(yesterday.coins, 7 * 5 / 9);
  near(today.coins, 7 * 4 / 9);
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
  // A battle that has ended earns no more and lasts no longer, though its run goes on.
  const ended = runs.map((each) => ({ ...each, battles: each.battles.map((one) => ({ ...one, endedAt: 100 })) }));
  assert.deepEqual(periodTotals(ended, { coinsEarned: 300, cellsEarned: 4 }, now, midnight).today, { coins: 541, cells: 9, gems: 0, capturedMs: 2 * hour, battles: 3 });
  // With no capture running the history stands alone.
  const still = periodTotals(runs, null, now, midnight).today;
  assert.deepEqual(still, { coins: 541, cells: 9, gems: 0, capturedMs: 2 * hour, battles: 3 });
});

test('the widget has a run only while a capture runs', () => {
  const runs = [run([battle(now - hour, now - hour)], true)];
  const told = widgetSummary(status({ coinsEarnedText: '544.82M', coinsEarned: 544_820_000 }), 'running', runs, now, midnight);
  assert.deepEqual(told.run, { state: 'capturing', tier: 7, wave: 320, battle: 1, coinsEarnedText: '544.82M', coinsPerHour: 1000, key: 'x#1', speed: 5, driving: true });
  assert.equal(told.today.coins, 544_820_000);
  assert.equal(told.at, now);
  assert.equal(widgetSummary(status(), 'none', runs, now, midnight).run, null);
  assert.equal(widgetSummary(status({ mode: 'replay' }), 'running', runs, now, midnight).run, null);
  assert.equal(widgetSummary(status({ state: 'stopped' }), 'running', runs, now, midnight).run, null);
  assert.equal(widgetSummary(null, 'running', [], now, midnight).run, null);
  // A status from an older tool says nothing of what was earned.
  assert.equal(widgetSummary(status(), 'running', runs, now, midnight).run?.coinsEarnedText, null);
});

test('the speed widget is told the speed, whether it may be changed, and what became of one asked for', () => {
  const told = (more: Partial<RemoteStatus>, asked: { id: string; done: boolean } | null = null) => widgetSummary(status(more), 'running', [], now, midnight, asked);
  assert.equal(told({ gameSpeed: 4.5 }).run?.speed, 4.5);
  assert.equal('speed' in told({ gameSpeed: null }).run!, false);
  // A run that only watches takes no speed.
  assert.equal('driving' in told({ driving: false }).run!, false);
  assert.deepEqual(told({}, { id: 'c1', done: true }).asked, { id: 'c1', done: true });
  assert.equal('asked' in widgetSummary(null, 'none', [], now, midnight, { id: 'c1', done: true }), false);
  assert.notEqual(widgetKey(told({})), widgetKey(told({ gameSpeed: 4.5 })));
  assert.notEqual(widgetKey(told({}, { id: 'c1', done: true })), widgetKey(told({}, { id: 'c1', done: false })));
});

test('a summary is the same until something but its time changes', () => {
  const runs = [run([battle(now - hour, now - hour)], true)];
  const first = widgetSummary(status(), 'running', runs, now, midnight);
  const later = widgetSummary(status(), 'running', runs, now + 20_000, midnight);
  assert.equal(widgetKey(first), widgetKey(later));
  assert.notEqual(widgetKey(first), widgetKey(widgetSummary(status({ wave: 321 }), 'running', runs, now + 20_000, midnight)));
});

test('a run says what is wrong with it, and nothing when nothing is', () => {
  assert.equal(troubleOf(status()), null);
  assert.equal(troubleOf(status({ quiet: 1 })), null);
  assert.equal(troubleOf(status({ quiet: 2 })), 'stalled');
  // No wave is to come while it is paused.
  assert.equal(troubleOf(status({ quiet: 2, state: 'paused' })), null);
  assert.equal(troubleOf(status({ recogniserFailing: true, state: 'paused' })), 'reader');
  const summary = (more: Partial<RemoteStatus>) => widgetSummary(status(more), 'running', [], now, midnight);
  assert.equal(summary({ quiet: 2 }).run?.trouble, 'stalled');
  assert.equal('trouble' in summary({}).run!, false);
  assert.notEqual(widgetKey(summary({})), widgetKey(summary({ quiet: 2 })));
});

test('the best wave is of the tier the run is on, and not its own', () => {
  const past = run([battle(now - 9 * hour, now - 8 * hour, { lastWave: 3600 }), battle(now - 7 * hour, now - 6 * hour, { tier: 14, lastWave: 91 }), battle(now - 5 * hour, now - 4 * hour, { lastWave: 3250 })]);
  const going = run([battle(now - hour, now, { lastWave: 4100 })], true);
  const best = (more: Partial<RemoteStatus>, runs = [past, going]) => widgetSummary(status(more), 'running', runs, now, midnight).run?.best;
  assert.equal(best({ wave: 4100 }), 3600);
  assert.equal(best({ tier: 14, wave: 12 }, [past]), 91);
  // A tier never played before has none.
  assert.equal(best({ tier: 3 }), undefined);
  assert.equal(best({ tier: null }), undefined);
});

test('the last battles are listed newest first, the one in hand before them', () => {
  const over = (hours: number, more: Partial<BattleSummary> = {}) => battle(now - (hours + 1) * hour, now - hours * hour, { endedAt: 100, coins: '9.88B', coinsPerHourGame: '1.65B', realTime: '5h 59m', ...more });
  const runs = [run([over(30, { lastWave: 3600 }), over(20, { lastWave: 3250 })]), run([over(3, { tier: 14, lastWave: 8 }), battle(now - hour, now - 60_000, { lastWave: 2300, coins: '5.40B' })], true)];
  const live = status({ wave: 2331, coinsEarnedText: '5.53B' });
  assert.deepEqual(widgetBattles(runs, live), [
    { tier: 7, wave: 2331, coins: '5.53B', best: 3600, began: now - hour },
    { tier: 14, wave: 8, coins: '9.88B', perHour: '1.65B', best: 8, at: now - 3 * hour, ms: 5 * hour + 59 * 60_000 },
    { tier: 7, wave: 3250, coins: '9.88B', perHour: '1.65B', best: 3600, at: now - 20 * hour, ms: 5 * hour + 59 * 60_000 },
    { tier: 7, wave: 3600, coins: '9.88B', perHour: '1.65B', best: 3600, at: now - 30 * hour, ms: 5 * hour + 59 * 60_000 },
  ]);
  // With no capture running the last is a battle like the others.
  assert.equal(widgetBattles(runs, null)[0].began, undefined);
  assert.equal(widgetBattles(runs, null)[0].wave, 2300);
  // Nothing is said of none.
  assert.equal('battles' in widgetSummary(null, 'none', [], now, midnight), false);
});

test('a battle stopped as it began is not listed, nor a figure misread', () => {
  const runs = [run([battle(now - 4 * hour, now - 3 * hour, { lastWave: 1 }), battle(now - 2 * hour, now - hour, { coins: '13.68B', coinsPerHourGame: '2.19฿' })])];
  const [only, ...more] = widgetBattles(runs, null);
  assert.equal(more.length, 0);
  assert.deepEqual([only.coins, only.perHour], ['13.68B', undefined]);
});

test("a battle's length is the game's word for it, or how long it was seen for", () => {
  const seen = (more: Partial<BattleSummary>) => battleMs(battle(now - 4 * hour, now, more));
  assert.equal(seen({ realTime: '18h 2m' }), 18 * hour + 2 * 60_000);
  assert.equal(seen({ realTime: '41m 0s' }), 41 * 60_000);
  assert.equal(seen({ realTime: '535' }), 4 * hour);
  assert.equal(seen({ realTime: null, gaps: [[now - 2 * hour, now - hour]] }), 3 * hour);
});

test('a summary at its fullest leaves room in a push for an alert', () => {
  const last = (index: number) => battle(now - (index + 2) * hour, now - (index + 1) * hour, { tier: 18, lastWave: 12_483, endedAt: 12_483, coins: '544.82M', coinsPerHourGame: '446.51M', coinsValue: 123456789012345, cellsValue: 1234567, gems: 12345 });
  const runs = [run(Array.from({ length: 12 }, (_, index) => last(index)))];
  const full = widgetSummary(status({ tier: 18, wave: 12_483, battle: 14, folder: 'out/2026-12-09T21-39-22-2', coinsEarnedText: '544.82M', coinsPerHour: 342000000000000000, quiet: 2 }), 'running', runs, now, midnight);
  assert.equal(full.battles?.length, 6);
  // FCM takes 4,096 bytes, and an alert's own words may be 1,200 of them.
  assert.ok(Buffer.byteLength(JSON.stringify(full)) < 2500, `${Buffer.byteLength(JSON.stringify(full))} bytes`);
});

test('time going by in the battle in hand is not news', () => {
  const runs = (lastAt: number) => [run([battle(now - hour, lastAt)], true)];
  assert.equal(widgetKey(widgetSummary(status(), 'running', runs(now), now, midnight)), widgetKey(widgetSummary(status(), 'running', runs(now + 5_000), now + 5_000, midnight)));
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
  assert.equal(cardSwitchSaid('not json').message, 'The capture did not say how the switch went');
});

test('what the one-off Workshop switch printed is what the phone is told', () => {
  assert.deepEqual(workshopSwitchSaid('{"done":true,"message":"the game is on the Workshop preset Dissonant","presets":["Farm","Dissonant"],"workshopPreset":"Dissonant"}\n'), {
    done: true, message: 'the game is on the Workshop preset Dissonant', workshopPreset: 'Dissonant', presets: ['Farm', 'Dissonant'],
  });
  // A card preset's word is not the Workshop's.
  assert.equal(workshopSwitchSaid('{"done":true,"message":"x","cardPreset":"Farm","presets":[]}').workshopPreset, undefined);
  assert.deepEqual(workshopSwitchSaid('{"done":false,"message":"a battle is in hand (the main menu says RESUME BATTLE): the Workshop preset is changed only between battles","presets":[]}'), {
    done: false, message: 'a battle is in hand (the main menu says RESUME BATTLE): the Workshop preset is changed only between battles', presets: [],
  });
  assert.equal(workshopSwitchSaid('').done, false);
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


test('a start of every kind is read the same way, whatever name it came by', () => {
  assert.deepEqual(startAsked('start', { kind: 'tournament', ticketGems: 30, when: 'now' }), { kind: 'tournament', when: 'now', autoRestart: false, without: [], upgrades: undefined, tier: null, speed: null, ticketGems: 30 });
  assert.deepEqual(startAsked('startMonitor', { on: true }), { kind: 'inHand', when: 'next', autoRestart: true, without: [], upgrades: undefined, tier: null, speed: null });
  assert.equal((startAsked('startRun', { tier: 7 }, true) as { when: string }).when, 'now');
  assert.equal((startAsked('startRun', { tier: 7 }, false) as { when: string }).when, 'next');
  assert.match(startAsked('start', { kind: 'weekly' as never }) as string, /not "weekly"/);
});

test('a tournament battle\'s widget has its tier as the game writes it, and its league', () => {
  const live = { v: 1, mode: 'capture', state: 'capturing', folder: '/out/x', startedAt: 1, updatedAt: 1, tier: 5, wave: 700, battle: 1, autoRestart: false, tournament: true, league: 'Gold', recogniserFailing: false, relaunches: 0, quiet: 0, driving: true } as never;
  const summary = widgetSummary(live, 'running', [], 2_000_000_000_000);
  assert.equal(summary.run?.tierLabel, '5+');
  assert.equal(summary.run?.league, 'Gold');
  const farm = widgetSummary({ ...(live as object), tournament: false } as never, 'running', [], 2_000_000_000_000);
  assert.equal(farm.run?.tierLabel, undefined);
});

test('a recognition outage is news when it begins and when it is over, not at each start inside it', () => {
  const t0 = 1_000_000;
  // It begins: the recogniser fails.
  const began = outageNews(null, 'failing', t0);
  assert.deepEqual(began, { outage: { since: t0, lastBad: t0 }, say: 'out' });
  // The tool is started again for it, and fails again: nothing more is said.
  const again = outageNews(began.outage, 'relaunched', t0 + 70_000);
  assert.deepEqual(again, { outage: { since: t0, lastBad: t0 + 70_000 }, say: null });
  const failing = outageNews(again.outage, 'failing', t0 + 90_000);
  assert.equal(failing.say, null);
  assert.equal(failing.outage?.lastBad, t0 + 90_000);
  // It reads, but not yet for long enough since the outage last showed.
  const soon = outageNews(failing.outage, 'reading', t0 + 90_000 + outageOverMs - 1);
  assert.deepEqual(soon, { outage: failing.outage, say: null });
  // Long enough: it is over, and said so once.
  const over = outageNews(failing.outage, 'reading', t0 + 90_000 + outageOverMs);
  assert.deepEqual(over, { outage: null, say: 'back' });
  assert.deepEqual(outageNews(over.outage, 'reading', t0 + 500_000), { outage: null, say: null });
  // A start after an outage the agent never saw begin (it was started meanwhile) is its beginning.
  assert.equal(outageNews(null, 'relaunched', t0).say, 'out');
});

test('no more gems may be allowed for a ticket than the limit, whoever asks', () => {
  assert.equal(argsProblem({ kind: 'tournament', ticketGems: 200 }), null);
  assert.match(argsProblem({ kind: 'tournament', ticketGems: 201 }) ?? '', /sent as ticketGems is not of the kind/);
  assert.match(argsProblem({ kind: 'tournament', ticketGems: 5000 }) ?? '', /ticketGems/);
  const asked = startAsked('start', { kind: 'tournament', ticketGems: 200 }, false);
  assert.equal(typeof asked === 'string' ? null : asked.ticketGems, 200);
  assert.match(String(startAsked('start', { kind: 'tournament', ticketGems: 500 }, false)), /no more than 200 gems/);
});

test('a capture has stopped answering when its heartbeat stops, or its capture thread does not move', () => {
  const t0 = 5_000_000;
  // Before its first heartbeat nothing is said of it: an older tool sends none.
  assert.equal(stallOf(null, true, t0), null);
  // A heartbeat ten seconds ago, the capture thread a second old then: it answers.
  assert.equal(stallOf({ at: t0, loopAge: 1 }, true, t0 + 10_000), null);
  // None for half a minute: silent.
  assert.deepEqual(stallOf({ at: t0, loopAge: 1 }, true, t0 + stallTimes.silentMs), { kind: 'silent', forMs: stallTimes.silentMs });
  // They come, and the capture thread has not moved for three minutes: stuck.
  assert.deepEqual(stallOf({ at: t0, loopAge: 175 }, true, t0 + 5_000), { kind: 'stuck', forMs: 180_000 });
  assert.equal(stallOf({ at: t0, loopAge: 170 }, true, t0 + 5_000), null);
  // A run that is paused, starting or stopping waits: it is not stuck, though it is silent if its heartbeat stops.
  assert.equal(stallOf({ at: t0, loopAge: 900 }, false, t0 + 5_000), null);
  assert.equal(stallOf({ at: t0, loopAge: 900 }, false, t0 + 60_000)?.kind, 'silent');
  // A replay or a viewer says no age: only silence is judged.
  assert.equal(stallOf({ at: t0, loopAge: null }, true, t0 + 20_000), null);
});

test('what the Mac runs on is read from what the system says', () => {
  assert.deepEqual(powerSaid("Now drawing from 'Battery Power'\n -InternalBattery-0 (id=37748835)\t58%; discharging; 2:15 remaining present: true\n"), { onBattery: true, charge: 58 });
  assert.deepEqual(powerSaid("Now drawing from 'AC Power'\n -InternalBattery-0 (id=37748835)\t100%; charged; 0:00 remaining present: true\n"), { onBattery: false, charge: 100 });
  // A Mac with no battery, and words that are none of it.
  assert.deepEqual(powerSaid("Now drawing from 'AC Power'\n"), { onBattery: false, charge: null });
  assert.equal(powerSaid(''), null);
});

// MARK: - Words (since 2026-12-24)

test('the log says a start by what was asked for, and the arguments say the same', () => {
  const asked = startAsked('start', { kind: 'battle', tier: 1, on: true });
  assert.ok(typeof asked !== 'string');
  assert.deepEqual(captureArguments('/tmp/s', { ...asked, upgrades: null }).slice(2), ['--plain', '--auto-start', '--tier', '1', '--auto-restart']);
  assert.equal(launchWords({ ...asked, upgrades: null }), 'Tier 1, Auto-restart on');
  // Ending a battle, and what may be spent, are never left out.
  const now = startAsked('start', { kind: 'tournament', when: 'now', ticketGems: 50, speed: 5 });
  assert.ok(typeof now !== 'string');
  assert.equal(launchWords({ ...now, upgrades: 'Tournament' }), 'Tournament, a ticket for up to 50 gems, ending the current battle first, Auto-restart off, Game speed x5, upgrade preset Tournament');
  // The current battle is recorded as it stands: no speed is set, and a preset beside "no upgrades" buys nothing.
  const inHand = startAsked('startMonitor', { without: ['upgrades'], speed: 5 });
  assert.ok(typeof inHand !== 'string');
  assert.equal(launchWords({ ...inHand, upgrades: 'Farm' }), 'the current battle, as it stands, Auto-restart off, Upgrade buying off');
});

test('the log says a command by its button and the few details that matter, and who sent it', () => {
  assert.equal(commandWords('endBattle', { x: 1 }), 'End battle');
  assert.equal(commandWords('setSpeed', { speed: 4.5 }), 'Game speed x4.5');
  assert.equal(commandWords('setCardPreset', { name: 'Farm' }), 'Card preset Farm');
  assert.equal(commandWords('setCollect', { what: 'gems', on: true }), 'Gems on');
  assert.equal(commandWords('start', { kind: 'dissonant', tier: 7, dissonant: 'utility' }), 'Start Dissonant Tier 7 next');
  assert.equal(commandWords('start', {}), 'Record the current battle');
  assert.equal(commandWords('queueAdd', { setup: { id: 'a', start: { kind: 'tournament' } } }), 'Add Tournament to the queue');
  // One the agent does not know, or with details of no shape, is still a line.
  assert.equal(commandWords('dance', [1, 2]), 'Command dance');
  assert.equal(commandWords('setSpeed', null), 'Game speed');
  assert.equal(senderWords('mac', undefined), 'the Mac app');
  assert.equal(senderWords('phone', 'mac'), 'a phone calling itself the Mac app');
  assert.equal(senderWords('phone', 'dk3j9x0a1'), 'the phone dk3j9');
  assert.equal(senderWords('phone', undefined), 'a phone');
});

test('a Dissonant run is ended at the wave asked for, and no other battle is', () => {
  const run = { kind: 'dissonant' as const, tier: 6, dissonant: 'attack' as const, endWave: 5000 };
  const asked = startAsked('start', run);
  assert.ok(typeof asked !== 'string');
  assert.equal(asked.endWave, 5000);
  assert.deepEqual(captureArguments('/s', { ...asked, upgrades: null }).slice(3), ['--auto-start', '--tier', '6', '--dissonant', 'attack', '--end-at-wave', '5000']);
  assert.match(launchWords({ ...asked, upgrades: null }), /^Dissonant Tier 6, no Attack, ends at wave 5,000, /);
  assert.equal(commandWords('start', run), 'Start Dissonant Tier 6 next, ends at wave 5,000');
  // Kept with a setup and a battle of the queue, and left out where it is said of a battle of another kind.
  const setup = setupAsked({ id: 'a', name: 'Boost', start: run });
  assert.ok(typeof setup !== 'string');
  assert.equal(setup.start.endWave, 5000);
  for (const kind of ['battle', 'tournament'] as const) {
    const other = setupAsked({ id: 'a', name: 'Farm', start: { ...run, kind } });
    assert.ok(typeof other !== 'string');
    assert.equal(other.start.endWave, undefined);
  }
  for (const wave of [0, 1, 4999.5, 100_000, '5000']) assert.match(argsProblem({ ...run, endWave: wave }) ?? '', /sent as endWave is not of the kind/);
  assert.equal(argsProblem({ endWave: null }), null);
});
