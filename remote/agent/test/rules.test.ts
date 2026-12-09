import assert from 'node:assert/strict';
import { test } from 'node:test';
import { LineSplitter, Throttle, captureArguments, refusal, safeKey, speedAsked, tierAsked, toolCommandName } from '../src/rules.ts';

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
