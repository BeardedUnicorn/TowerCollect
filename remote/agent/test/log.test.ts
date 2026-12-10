import { mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Log, RepeatFolder, logLine } from '../src/log.ts';

const at = new Date(2026, 11, 9, 19, 42, 43);

test('a line says when, where and what, and a warning is marked', () => {
  assert.equal(logLine(at, 'tool', 'a capture is attached', false), '19:42:43   tool      a capture is attached');
  assert.equal(logLine(at, 'command', 'pause refused', true), '19:42:43 ! command   pause refused');
  // One event to a line, whatever was in what it quotes.
  assert.equal(logLine(at, 'capture', 'first\n  second\n', false), '19:42:43   capture   first | second');
});

test('a line said again within a minute is folded, and how often is said when the minute is up', () => {
  const folder = new RepeatFolder(60_000);
  assert.deepEqual(folder.take('tool', 'here', 0), ['here']);
  for (let second = 1; second <= 47; second++) assert.deepEqual(folder.take('tool', 'here', second * 1000), []);
  assert.deepEqual(folder.due(59_000), []);
  assert.deepEqual(folder.due(60_000), [{ key: 'tool', text: 'here (47 more times in the last minute)' }]);
  // It is then forgotten: said again, it is news again.
  assert.deepEqual(folder.take('tool', 'here', 61_000), ['here']);
  // Said once and not again: nothing to add.
  assert.deepEqual(folder.due(200_000), []);
});

test('two lines taking turns are both folded', () => {
  const folder = new RepeatFolder(60_000);
  const printed = [0, 1, 2, 3, 4, 5].flatMap((second) => folder.take('tool', second % 2 ? 'gone' : 'here', second * 1000));
  assert.deepEqual(printed, ['here', 'gone']);
});

function logged(verbose = false) {
  const file = `${mkdtempSync(`${tmpdir()}/tc-log-`)}/agent.log`;
  const out: string[] = [];
  const log = new Log({ file, verbose, print: (line) => out.push(line), colour: false, clock: () => at, maxBytes: 400 });
  return { log, out, file };
}

test('what is said is printed and kept in the file with its day', () => {
  const { log, out, file } = logged();
  log.say('agent', 'up');
  log.warn('push', 'not sent');
  assert.deepEqual(out, ['19:42:43   agent     up', '19:42:43 ! push      not sent']);
  assert.equal(readFileSync(file, 'utf8'), '2026-12-09 19:42:43   agent     up\n2026-12-09 19:42:43 ! push      not sent\n');
});

test('an event is said each time it happens; detail only when asked for', () => {
  const { log, out } = logged();
  log.event('command', 'pause from phone d3f2');
  log.event('command', 'pause from phone d3f2');
  log.detail('push', 'widgets');
  assert.equal(out.length, 2);
  const chatty = logged(true);
  chatty.log.detail('push', 'widgets');
  assert.equal(chatty.out.length, 1);
});

test('the file is started again when it has grown, and one old copy is kept', () => {
  const { log, file } = logged();
  writeFileSync(file, 'x'.repeat(500));
  log.say('agent', 'up');
  assert.equal(statSync(`${file}.1`).size, 500);
  assert.match(readFileSync(file, 'utf8'), /up\n$/);
});

test('a file that cannot be written does not stop the agent', () => {
  const out: string[] = [];
  const log = new Log({ file: '/nowhere/at/all/agent.log', verbose: false, print: (line) => out.push(line), colour: false, clock: () => at });
  log.say('agent', 'up');
  log.say('agent', 'still up');
  assert.equal(out.filter((line) => /up$/.test(line)).length, 2);
  assert.equal(out.filter((line) => /could not be written/.test(line)).length, 1);
});
