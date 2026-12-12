import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { DashShow, SocketHello, ToTool } from '@towercollect/protocol';
import { Log } from '../src/log.ts';
import { Screen, type Dashboard } from '../src/screen.ts';
import type { AttachedTool } from '../src/toolSocket.ts';
import { pause } from './fakes.ts';

/// The dashboard's program: what it was told, and saying what its keys ask.
class FakeDashboard implements Dashboard {
  told: Array<Record<string, unknown>> = [];
  stopped = false;
  private listeners: Array<(line: string) => void> = [];
  private over!: (how: { clean: boolean }) => void;
  ended = new Promise<{ clean: boolean }>((done) => { this.over = done; });
  heard(each: (line: string) => void) { this.listeners.push(each); }
  send(line: string) {
    const message = JSON.parse(line) as Record<string, unknown>;
    this.told.push(message);
    // It leaves in good order when it is told to.
    if (message.type === 'bye') this.end(true);
  }
  stop() { this.stopped = true; this.end(false); }
  end(clean: boolean) { this.over({ clean }); }
  says(request: object) { for (const each of this.listeners) each(JSON.stringify(request)); }
  last(type: string) { return this.told.filter((message) => message.type === type).at(-1); }
}

function aTool(mode: SocketHello['mode'], v = 2, pid = 1): AttachedTool & { sent: ToTool[] } {
  const sent: ToTool[] = [];
  return { hello: { type: 'remoteHello', v, pid, mode, folder: '/out/2026-12-12T12-00-00' }, mode, send: (message) => { sent.push(message); }, sent };
}

const show: DashShow = { view: 3, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, seq: 2 };

function aScreen() {
  const printed: string[] = [];
  const log = new Log({ verbose: false, colour: false, print: (line) => printed.push(line.slice(9)) });
  const dashes: FakeDashboard[] = [];
  let stops = 0;
  let restored = 0;
  const screen = new Screen({
    log,
    start: () => { const dash = new FakeDashboard(); dashes.push(dash); return dash; },
    standing: () => ({ mark: '○', word: 'no capture running', tone: 'muted', facts: ['signed in as a@b.example'] }),
    nothingToStop: () => { stops += 1; },
    logFile: '~/agent.log',
    errorLog: '~/agent-dash.log',
    restoreTerminal: () => { restored += 1; },
    print: (line) => printed.push(line.slice(9)),
    everyMs: 60_000,
  });
  return {
    screen, log, printed, dashes,
    get dash() { return dashes.at(-1)!; },
    get stops() { return stops; },
    get restored() { return restored; },
  };
}

test('a capture is shown: what the screen asks goes to it as the screen\'s, and its frames come back as they are', async () => {
  const at = aScreen();
  assert.ok(at.screen.start());
  const dash = at.dash;
  assert.deepEqual(dash.told[0], { type: 'agentState', tool: false, title: 'TowerCollect agent', mark: '○', word: 'no capture running', tone: 'muted', facts: ['signed in as a@b.example'], logFile: '~/agent.log' });
  // Ready before there is a tool: kept for the one that comes.
  dash.says({ type: 'ready', v: 3, w: 120, h: 40 });
  const capture = aTool('capture');
  at.screen.shown(capture);
  assert.equal(dash.last('agentState')?.tool, true);
  assert.deepEqual(capture.sent, [{ type: 'ready', v: 3, viewer: 'terminal' }]);
  dash.says({ type: 'show', show });
  dash.says({ type: 'cmd', name: 'pause' });
  dash.says({ type: 'cmd', name: 'open', show });
  assert.deepEqual(capture.sent.slice(1), [
    { type: 'show', show, viewer: 'terminal' },
    { type: 'cmd', name: 'pause', viewer: 'terminal' },
    { type: 'cmd', name: 'open', show, viewer: 'terminal' },
  ]);
  // Its frames for the screen go to the dashboard as they are; another tool's do not.
  at.screen.frame({ type: 'hello', v: 3, folder: '/out/x' }, capture);
  at.screen.frame({ type: 'status', title: 'not this one' }, aTool('capture', 2, 7));
  assert.deepEqual(dash.last('hello'), { type: 'hello', v: 3, folder: '/out/x' });
  assert.equal(dash.last('status'), undefined);
  await at.screen.close();
});

test('a capture that comes later is told the view the screen shows', async () => {
  const at = aScreen();
  at.screen.start();
  at.dash.says({ type: 'ready', v: 3 });
  at.dash.says({ type: 'show', show });
  const capture = aTool('capture');
  at.screen.shown(capture);
  assert.deepEqual(capture.sent, [{ type: 'ready', v: 3, viewer: 'terminal' }, { type: 'show', show, viewer: 'terminal' }]);
  // It goes: the screen lets go of what it sent, and the next is told again.
  at.screen.shown(null);
  assert.equal(at.dash.last('agentState')?.tool, false);
  const replay = aTool('replay', 2, 2);
  at.screen.shown(replay);
  assert.deepEqual(replay.sent, [{ type: 'ready', v: 3, viewer: 'terminal' }, { type: 'show', show, viewer: 'terminal' }]);
  await at.screen.close();
});

test('a viewer of past runs is not shown, nor a tool from before the screen', async () => {
  const at = aScreen();
  at.screen.start();
  at.dash.says({ type: 'ready', v: 3 });
  for (const tool of [aTool('browse'), aTool('capture', 1)]) {
    at.screen.shown(tool);
    assert.deepEqual(tool.sent, []);
    assert.equal(at.screen.showing, null);
    assert.equal(at.dash.last('agentState')?.tool, false);
  }
  await at.screen.close();
});

test('q stops the capture shown, once, and the agent goes on; with none shown it is the agent\'s', async () => {
  const at = aScreen();
  at.screen.start();
  const capture = aTool('capture');
  at.screen.shown(capture);
  at.dash.says({ type: 'cmd', name: 'stop' });
  at.dash.says({ type: 'cmd', name: 'stop' });
  assert.deepEqual(capture.sent, [{ type: 'cmd', name: 'stop', viewer: 'terminal' }]);
  assert.equal(at.stops, 0);
  const said = at.dash.told.filter((message) => message.type === 'agentLog').flatMap((message) => (message.lines as Array<{ text: string }>).map((line) => line.text));
  assert.ok(said.some((text) => /^stopping the capture \(q\).*the agent goes on/.test(text)), said.join('\n'));
  assert.ok(said.some((text) => /^the capture is stopping already/.test(text)), said.join('\n'));
  at.screen.shown(null);
  at.dash.says({ type: 'cmd', name: 'stop' });
  assert.equal(at.stops, 1);
  await at.screen.close();
});

test('the agent\'s log goes to the screen, with what was said before it, and the terminal has it back after', async () => {
  const at = aScreen();
  at.log.event('sign-in', 'signed in as a@b.example');
  assert.equal(at.printed.length, 1);
  at.screen.start();
  at.log.warn('database', 'not reached yet:\n is this Mac online?');
  // Nothing is printed over the screen: not the log, not what else would print.
  console.log('a stray word');
  assert.equal(at.printed.length, 1);
  const lines = at.dash.told.filter((message) => message.type === 'agentLog').flatMap((message) => message.lines as Array<Record<string, unknown>>);
  assert.deepEqual(lines.map(({ area, text, warn }) => [area, text, warn]), [
    ['sign-in', 'signed in as a@b.example', undefined],
    ['database', 'not reached yet: | is this Mac online?', true],
    ['agent', 'a stray word', undefined],
  ]);
  assert.match(String(lines[0].at), /^\d\d:\d\d:\d\d$/);
  await at.screen.close();
  assert.equal(at.dash.last('bye')?.type, 'bye');
  assert.equal(at.restored, 0);
  // The last lines are printed as the screen goes, and the log prints again.
  assert.deepEqual(at.printed.slice(1), ['  sign-in   signed in as a@b.example', '! database  not reached yet: | is this Mac online?', '  agent     a stray word']);
  at.log.say('agent', 'leaving');
  assert.equal(at.printed.at(-1), '  agent     leaving');
});

test('a dashboard that dies is started again and told everything; a second death gives the log back', async () => {
  const at = aScreen();
  at.screen.start();
  at.dash.says({ type: 'ready', v: 3 });
  const capture = aTool('capture');
  at.screen.shown(capture);
  at.log.say('tool', 'a capture is here');
  at.dashes[0].end(false);
  await pause(5);
  assert.equal(at.dashes.length, 2);
  assert.equal(at.restored, 1);
  const again = at.dashes[1];
  assert.equal(again.told[0].type, 'agentState');
  assert.equal(again.told[0].tool, true);
  assert.ok((again.told[1].lines as Array<{ text: string }>).some((line) => line.text === 'a capture is here'));
  // It says it is ready, as a dashboard does at its start: the tool sends everything again.
  again.says({ type: 'ready', v: 3 });
  assert.deepEqual(capture.sent.at(-1), { type: 'ready', v: 3, viewer: 'terminal' });
  again.end(false);
  await pause(5);
  assert.equal(at.dashes.length, 2);
  assert.equal(at.screen.up, false);
  // The tool no longer draws for it, and the log is lines in the terminal again.
  assert.deepEqual(capture.sent.at(-1), { type: 'ready', v: 0, viewer: 'terminal' });
  assert.match(at.printed.at(-1)!, /^! agent {5}the screen stopped twice \(its complaints, if it made any, are in ~\/agent-dash\.log\): the log goes on as plain lines$/);
  await at.screen.close();
});

test('a dashboard that will not leave is stopped, and the terminal put back', async () => {
  const at = aScreen();
  at.screen.start();
  const dash = at.dash;
  dash.send = (line) => { dash.told.push(JSON.parse(line)); };
  await at.screen.close();
  assert.ok(dash.stopped);
  assert.equal(at.restored, 1);
});
