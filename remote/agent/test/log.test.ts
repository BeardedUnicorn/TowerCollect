import { mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Log, RepeatFolder, colourful, logLine, paintedLine, type LogEntry } from '../src/log.ts';

const at = new Date(2026, 11, 9, 19, 42, 43);

test('a line says when, where and what, and a warning is marked', () => {
  assert.equal(logLine(at, 'tool', 'a capture is attached', false), '19:42:43   tool      a capture is attached');
  assert.equal(logLine(at, 'command', 'Pause: refused', true), '19:42:43 ! command   Pause: refused');
  // One event to a line, whatever was in what it quotes.
  assert.equal(logLine(at, 'capture', 'first\n  second\n', false), '19:42:43   capture   first | second');
});

const plain = (line: string) => line.replace(/\x1b\[[0-9;]*m/g, '');
/// What of a line is in a colour: each stretch, by its codes.
const stretches = (line: string) => [...line.matchAll(/\x1b\[([0-9;]+)m([^\x1b]+)/g)].filter(([, codes]) => codes !== '0').map(([, codes, text]) => `${codes}:${text.trim()}`).filter((each) => !/:$/.test(each));

test('a coloured line says what the plain one does, to the letter', () => {
  for (const [area, text, warning] of [
    ['command', 'Game speed x4.5, from the phone dk3j9', false], ['command', 'End battle: failed in 4.1s. The menu failed to open.', true],
    ['tool', 'A capture is connected', false], ['phone', 'Phone dk3j9 left the app after 4m 12s', false], ['push', 'The alert "Battle ended on Tier 7" was sent on to 1 phone', false],
  ] as const) assert.equal(plain(paintedLine(at, area, text, warning)), logLine(at, area, text, warning));
});

test('a colour says which part of the agent it is', () => {
  const area = (name: Parameters<typeof paintedLine>[1]) => stretches(paintedLine(at, name, 'x', false))[1];
  // What a phone does, the game and its tool, and the cloud.
  assert.deepEqual([area('phone'), area('command')], ['1;36:phone', '1;36:command']);
  assert.deepEqual([area('tool'), area('run'), area('capture'), area('viewer')], ['1;32:tool', '1;32:run', '1;32:capture', '1;32:viewer']);
  assert.deepEqual([area('database'), area('push'), area('history'), area('sign-in')], ['1;35:database', '1;35:push', '1;35:history', '1;35:sign-in']);
  assert.equal(area('agent'), '1:agent');
});

test('how a command ended, and who sent it, stand out', () => {
  const line = (text: string, warning = false) => stretches(paintedLine(at, 'command', text, warning)).slice(2);
  assert.deepEqual(line('Game speed x4.5, from the phone dk3j9'), ['1:Game speed x4.5', '36:phone dk3j9']);
  assert.deepEqual(line('Game speed x4.5: done in 0.7s. The game is done at x4.5.'), ['1:Game speed x4.5', '32:done']);
  // A warning is yellow throughout, but for the word that says what it is.
  assert.deepEqual(stretches(paintedLine(at, 'command', 'End battle: failed in 4.1s. No.', true)), ['2:19:42:43', '1;33:!', '1;36:command', '1;33:End battle', '1;31:failed', '33:in 4.1s. No.']);
  assert.deepEqual(line('Pause, from the phone dk3j9: refused. Too old.', true).slice(-3), ['36:phone dk3j9', '1;31:refused', '33:. Too old.']);
});

test('colours are for a terminal that wants them', () => {
  assert.equal(colourful({}, true), true);
  assert.equal(colourful({}, false), false);
  assert.equal(colourful({ NO_COLOR: '1' }, true), false);
  assert.equal(colourful({ NO_COLOR: '' }, true), true, 'set to nothing is not set');
  assert.equal(colourful({ TERM: 'dumb' }, true), false);
  assert.equal(colourful({ FORCE_COLOR: '1' }, false), true);
  assert.equal(colourful({ FORCE_COLOR: '0' }, true), false);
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
  log.event('command', 'Pause, from the phone d3f2');
  log.event('command', 'Pause, from the phone d3f2');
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

test('the file has no colours, whatever the terminal has', () => {
  const file = `${mkdtempSync(`${tmpdir()}/tc-log-`)}/agent.log`;
  const out: string[] = [];
  const log = new Log({ file, verbose: false, print: (line) => out.push(line), colour: true, clock: () => at });
  log.event('command', 'Pause: done in 0.1s');
  assert.match(out[0], /\x1b\[/);
  assert.doesNotMatch(readFileSync(file, 'utf8'), /\x1b/);
});

test('a file that cannot be written does not stop the agent', () => {
  const out: string[] = [];
  const log = new Log({ file: '/nowhere/at/all/agent.log', verbose: false, print: (line) => out.push(line), colour: false, clock: () => at });
  log.say('agent', 'up');
  log.say('agent', 'still up');
  assert.equal(out.filter((line) => /up$/.test(line)).length, 2);
  assert.equal(out.filter((line) => /could not be written/.test(line)).length, 1);
});

test("while the agent's screen has the terminal, the lines go to it, those said before it first, and the file has them all", () => {
  const folder = mkdtempSync(`${tmpdir()}/tc-log-`);
  const printed: string[] = [];
  let now = at;
  const log = new Log({ file: `${folder}/agent.log`, verbose: false, colour: true, print: (line) => printed.push(line), clock: () => now });
  log.event('sign-in', 'signed in as a@b.example');
  const sunk: LogEntry[] = [];
  log.divert((entry) => sunk.push(entry));
  now = new Date(at.getTime() + 1000);
  log.warn('database', 'The connection is lost:\n phones see the Mac as offline');
  assert.equal(printed.length, 1);
  assert.deepEqual(sunk.map(({ area, text, warning }) => [area, text, warning]), [
    ['sign-in', 'signed in as a@b.example', false],
    ['database', 'The connection is lost: | phones see the Mac as offline', true],
  ]);
  // What the terminal is given when it has the lines back is what it would have had: in colour here.
  assert.equal(log.printed(sunk[1]), paintedLine(sunk[1].at, 'database', sunk[1].text, true));
  log.divert(null);
  log.say('agent', 'leaving');
  assert.equal(printed.length, 2);
  assert.equal(readFileSync(`${folder}/agent.log`, 'utf8').trim().split('\n').length, 3);
});
