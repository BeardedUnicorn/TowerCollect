// The Mac app's side of the agent: its own tree (localStore.ts), the link that serves it
// (macLink.ts), the tool's terminal viewer it is (macViewer.ts), and the agent with the phone link
// off and on (agent.ts).

import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { test } from 'node:test';
import WebSocket from 'ws';
import { macLinkVersion, type Build, type MacAgentState, type MacLinkPlace, type PhoneLinkState, type ToMac } from '@towercollect/protocol';
import { Agent } from '../src/agent.ts';
import { LocalStore } from '../src/localStore.ts';
import { Log } from '../src/log.ts';
import { MacLink, originAllowed } from '../src/macLink.ts';
import { FakeMachine, FakeStore, aTool, pause, status } from './fakes.ts';

// MARK: - The tree

test('a watcher is told the value now and at each change under or over it, and no more', async () => {
  const tree = new LocalStore();
  const seen: unknown[] = [];
  const stop = tree.watch('status', (value) => seen.push(value));
  await tree.set('status', { tier: 7 });
  await tree.update('status', { wave: 3 });
  await tree.set('history', { a: 1 });
  await tree.set('status/wave', 4);
  stop();
  await tree.set('status/wave', 5);
  assert.deepEqual(seen, [null, { tier: 7 }, { tier: 7, wave: 3 }, { tier: 7, wave: 4 }]);
});

test('the stamp is the time of the write, and null takes a value away', async () => {
  const tree = new LocalStore();
  const before = Date.now();
  await tree.set('mac/agent', { updatedAt: tree.stamp, gone: null, kept: 1 });
  const kept = tree.get('mac/agent') as Record<string, unknown>;
  assert.ok((kept.updatedAt as number) >= before);
  assert.equal('gone' in kept, false);
  await tree.remove('mac/agent');
  assert.equal(tree.get('mac'), null);
});

test('children are told as they are added, in order, and trimmed to the newest', async () => {
  const tree = new LocalStore();
  const added: string[] = [];
  await tree.push('events', { title: 'one' });
  tree.watchAdded('events', (_key, value) => added.push((value as { title: string }).title));
  for (const title of ['two', 'three', 'four']) await tree.push('events', { title });
  tree.trim('events', 2);
  assert.deepEqual(added, ['one', 'two', 'three', 'four']);
  assert.deepEqual(Object.values(tree.get('events') as object).map((each) => each.title), ['three', 'four']);
});

// MARK: - The link

const folder = () => mkdtempSync(`${tmpdir()}/tc-mac-`);

async function aLink() {
  const local = new LocalStore();
  const said: string[] = [];
  const log = new Log({ verbose: false, colour: false, print: (line) => said.push(line.slice(9)) });
  const file = `${folder()}/ui.json`;
  let changes = 0;
  const link = new MacLink({ local, log, file, changed: () => { changes += 1; } });
  const port = await link.listen();
  const place = JSON.parse(readFileSync(file, 'utf8')) as MacLinkPlace;
  return { link, local, log, said, file, port, place, get changes() { return changes; } };
}

/// The Mac app, as a WebSocket: what it has been sent, and saying things.
async function anApp(port: number, origin?: string) {
  const heard: ToMac[] = [];
  const socket = new WebSocket(`ws://127.0.0.1:${port}`, origin ? { origin } : {});
  socket.on('message', (data) => heard.push(JSON.parse(String(data)) as ToMac));
  const opened = await new Promise<boolean>((done) => {
    socket.once('open', () => done(true));
    socket.once('error', () => done(false));
  });
  const closed = new Promise<number>((done) => socket.once('close', (code) => done(code)));
  // What was sent has been read at the other end, and what that end had sent before has come: a ping goes behind the
  // one, and its answer behind the other. (25 ms alone was too short on a busy Mac, 2026-12-22.)
  const settled = async () => {
    const answered = new Promise((done) => socket.once('pong', done));
    socket.ping();
    await Promise.race([answered, closed]);
    await pause(25);
  };
  const say = async (message: object) => { socket.send(JSON.stringify(message)); await settled(); };
  return { socket, heard, say, settled, opened, closed, close: async () => { socket.close(); await pause(25); } };
}

test('the link is written where the app finds it, for this user alone', async () => {
  const { link, file, port, place } = await aLink();
  assert.equal(place.port, port);
  assert.equal(place.v, macLinkVersion);
  assert.equal(place.pid, process.pid);
  assert.equal(place.token.length, 48);
  assert.equal(statSync(file).mode & 0o777, 0o600);
  await link.close();
  assert.throws(() => statSync(file));
});

test('only this Mac\'s own pages may connect, and only with the token', async () => {
  assert.equal(originAllowed('tauri://localhost'), true);
  assert.equal(originAllowed('http://tauri.localhost'), true);
  assert.equal(originAllowed('http://localhost:5185'), true);
  assert.equal(originAllowed(undefined), true);
  assert.equal(originAllowed('https://evil.example'), false);
  assert.equal(originAllowed('http://localhost.evil.example'), false);
  const { link, port } = await aLink();
  const elsewhere = await anApp(port, 'https://evil.example');
  assert.equal(elsewhere.opened, false);
  const guess = await anApp(port);
  await guess.say({ op: 'hello', token: 'not-the-token', v: macLinkVersion });
  assert.equal(await guess.closed, 4003);
  assert.equal(guess.heard[0]?.op, 'refused');
  await link.close();
});

test('a message that is not an object, or a watch with no path, is let go and the agent goes on', async () => {
  const { link, port, place } = await aLink();
  // Before the token: "null" once threw in the agent and ended it.
  const stranger = await anApp(port);
  stranger.socket.send('null');
  stranger.socket.send('[1]');
  await pause(25);
  await stranger.say({ op: 'hello', token: 'not-the-token', v: macLinkVersion });
  assert.equal(await stranger.closed, 4003);
  // After it: a watch with no path.
  const app = await anApp(port);
  await app.say({ op: 'hello', token: place.token, v: macLinkVersion });
  await app.say({ op: 'watch', id: 1 });
  await app.say({ op: 'watch', id: 2, path: 'status' });
  assert.ok(app.heard.some((message) => message.op === 'value' && message.id === 2));
  await app.close();
  await link.close();
});

test('the app watches the tree, adds its commands as the Mac\'s, and is told the agent\'s log', async () => {
  const { link, local, log, port, place } = await aLink();
  log.event('agent', 'said before the app came');
  const app = await anApp(port, 'tauri://localhost');
  await app.say({ op: 'hello', token: place.token, v: macLinkVersion });
  assert.equal(app.heard[0]?.op, 'welcome');
  const lines = app.heard.find((each) => each.op === 'agentLog');
  assert.ok(lines && lines.op === 'agentLog' && lines.lines.some((line) => line.text === 'said before the app came'));
  await app.say({ op: 'watch', id: 1, path: 'status' });
  await local.set('status', { tier: 7 });
  await app.settled();
  const values = app.heard.filter((each) => each.op === 'value').map((each) => each.op === 'value' && each.value);
  assert.deepEqual(values, [null, { tier: 7 }]);
  // A command: the Mac's, pending, stamped now, whatever the app said of it.
  await app.say({ op: 'write', rid: 3, kind: 'push', path: 'commands', value: { type: 'pause', device: 'dk3j9', state: 'done', createdAt: 1 } });
  const written = app.heard.find((each) => each.op === 'written');
  assert.ok(written && written.op === 'written' && written.ok && written.key);
  const command = (local.get('commands') as Record<string, { device: string; state: string; createdAt: number }>)[written.key!];
  assert.equal(command.device, 'mac');
  assert.equal(command.state, 'pending');
  assert.ok(Date.now() - command.createdAt < 1000);
  // Nothing else may be written.
  await app.say({ op: 'write', rid: 4, kind: 'push', path: 'status', value: { tier: 1 } });
  const refused = app.heard.find((each) => each.op === 'written' && each.rid === 4);
  assert.ok(refused && refused.op === 'written' && !refused.ok);
  log.event('run', 'said while the app is there');
  await app.settled();
  assert.ok(app.heard.some((each) => each.op === 'agentLog' && each.lines.some((line) => line.text === 'said while the app is there')));
  await app.close();
  await link.close();
});

test('the app is the tool\'s terminal viewer: its requests go to the tool as that viewer\'s, and the frames come back', async () => {
  const { link, port, place } = await aLink();
  const agentLog = new Log({ verbose: false, colour: false, print: () => {} });
  const socketFile = `${folder()}/remote.sock`;
  const agent = new Agent({ store: null, machine: new FakeMachine(), log: agentLog, socketFile, machineId: 'this-mac', elsewhere: () => {}, terminal: link.viewer });
  await agent.start();
  const tool = await aTool(socketFile, 'capture');
  const app = await anApp(port, 'tauri://localhost');
  await app.say({ op: 'hello', token: place.token, v: macLinkVersion });
  await app.say({ op: 'viewer', message: { type: 'ready', v: 3 } });
  await app.say({ op: 'viewer', message: { type: 'cmd', name: 'battleBefore' } });
  // Nothing that taps the game is taken from the viewer: those are commands.
  await app.say({ op: 'viewer', message: { type: 'cmd', name: 'stop' } });
  await pause(25);
  const asked = tool.heard.filter((each) => each.viewer === 'terminal').map((each) => each.name ?? each.type);
  assert.deepEqual(asked, ['ready', 'battleBefore']);
  await tool.say({ type: 'terminal', frame: { type: 'status', title: 'Tier 7' } });
  await pause(25);
  assert.ok(app.heard.some((each) => each.op === 'frame' && (each.frame as { title?: string }).title === 'Tier 7'));
  // The app closes: the tool draws for that viewer no more.
  await app.close();
  await pause(25);
  assert.deepEqual(tool.heard.at(-1), { type: 'ready', v: 0, viewer: 'terminal' });
  await agent.leave();
  await link.close();
});

// MARK: - The agent with the phone link off, and on

async function anAgentOnTheMac(link: PhoneLinkState = { status: 'off' }, build?: Build) {
  const local = new LocalStore();
  const machine = new FakeMachine();
  const said: string[] = [];
  const log = new Log({ verbose: false, colour: false, print: (line) => said.push(line.slice(9)) });
  const socketFile = `${folder()}/remote.sock`;
  const switched: boolean[] = [];
  let state = link;
  const agent = new Agent({
    store: null, local, machine, log, socketFile, machineId: 'this-mac', build, elsewhere: () => {},
    phoneLink: { state: () => state, set: async (on) => { switched.push(on); state = { status: on ? 'on' : 'off' }; return null; } },
  });
  await agent.start();
  await pause(5);
  let sent = 0;
  return {
    agent, local, machine, said, socketFile, switched,
    async tap(type: string, args?: object) {
      const key = await local.push('commands', { type, ...(args ? { args } : {}), createdAt: Date.now(), askedAt: Date.now(), state: 'pending', device: 'mac', n: ++sent });
      await pause(10);
      return key!;
    },
    command: (key: string) => (local.get('commands') as Record<string, { state: string; message?: string }>)[key],
    mac: () => local.get('mac/agent') as MacAgentState,
  };
}

test('with the phone link off, the Mac app\'s commands start a capture and are answered on this Mac', async () => {
  const { agent, machine, tap, command, mac } = await anAgentOnTheMac();
  assert.equal(mac().phoneLink.status, 'off');
  assert.equal(mac().capture, 'none');
  const key = await tap('startRun', { tier: 7, on: true });
  assert.equal(machine.captures.length, 1);
  assert.equal(command(key).state, 'running');
  await agent.leave();
});

test('the run, the history and the events are kept on this Mac, link or no link', async () => {
  const { agent, local, machine, socketFile } = await anAgentOnTheMac();
  machine.runs = [{ id: '2026-12-09T19-42-43', started: 1, battles: [] } as never];
  await agent.refreshHistory();
  assert.ok(local.get('history'));
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  await tool.say({ type: 'event', event: { at: 1, kind: 'battleEnded', title: 'Battle ended at wave 3000', battle: 1, wave: 3000, tier: 7 } });
  assert.equal((local.get('status') as { wave: number }).wave, 320);
  assert.equal(Object.values(local.get('events') as object).length, 1);
  assert.equal((local.get('mac/agent') as MacAgentState).capture, 'running');
  await agent.leave();
});

test('the Mac app is told which build the agent is, and which the tool on the line is', async () => {
  const { agent, mac, said, socketFile } = await anAgentOnTheMac({ status: 'off' }, { version: '0.2.7', commit: 'a5ced3c' });
  assert.deepEqual(mac().build, { version: '0.2.7', commit: 'a5ced3c' });
  // (What is null is not kept in the tree.)
  assert.equal(mac().toolBuild ?? null, null);
  const tool = await aTool(socketFile, 'browse', 1, undefined, { version: '0.2.5', commit: 'b0b0b0b-dirty' });
  assert.deepEqual(mac().toolBuild, { version: '0.2.5', commit: 'b0b0b0b-dirty' });
  assert.ok(said.some((line) => line.includes('A viewer of past runs is connected (build 0.2.5 (b0b0b0b, with changes))')), said.join('\n'));
  await tool.gone();
  // One from before builds said what they are is on the line all the same.
  const old = await aTool(socketFile, 'browse', 2);
  assert.equal(mac().tool, 'browse');
  assert.equal(mac().toolBuild?.version ?? null, null);
  await old.gone();
  await agent.leave();
});

test('the phone link is switched from the Mac app alone', async () => {
  const { agent, tap, command, switched, mac } = await anAgentOnTheMac();
  const key = await tap('setPhoneLink', { on: true });
  assert.deepEqual(switched, [true]);
  assert.equal(command(key).state, 'done');
  assert.equal(mac().phoneLink.status, 'on');
  await agent.leave();
});

test('a phone may not switch the link, nor speak as the Mac app', async () => {
  const store = new FakeStore();
  const local = new LocalStore();
  const log = new Log({ verbose: false, colour: false, print: () => {} });
  const socketFile = `${folder()}/remote.sock`;
  const switched: boolean[] = [];
  const agent = new Agent({
    store, local, machine: new FakeMachine(), log, socketFile, machineId: 'this-mac', elsewhere: () => {},
    phoneLink: { state: () => ({ status: 'on' }), set: async (on) => { switched.push(on); return null; } },
  });
  await agent.start();
  await pause(5);
  await store.set('commands/c1', { type: 'setPhoneLink', args: { on: false }, createdAt: Date.now(), askedAt: Date.now(), state: 'pending', device: 'dk3j9' });
  await store.set('commands/c2', { type: 'pause', createdAt: Date.now(), askedAt: Date.now(), state: 'pending', device: 'mac' });
  await pause(10);
  assert.deepEqual(switched, []);
  assert.equal((store.at('commands/c1') as { state: string }).state, 'failed');
  assert.match((store.at('commands/c2') as { message: string }).message, /may not send commands as the Mac app/);
  // (Neither is written on the Mac.)
  assert.equal(local.get('commands'), null);
  await agent.leave();
});

test('the database is spoken to only while the link is on, and is told this Mac has gone when it goes off', async () => {
  const { agent, local, socketFile } = await anAgentOnTheMac();
  const store = new FakeStore();
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  assert.equal(store.at('status'), undefined);
  await agent.useCloud(store);
  await pause(10);
  assert.equal((store.at('agent') as { online: boolean }).online, true);
  await tool.say({ type: 'remoteStatus', status: { ...status, wave: 321 } });
  assert.equal((store.at('status') as { wave: number }).wave, 321);
  await agent.dropCloud();
  assert.equal((store.at('agent') as { online: boolean }).online, false);
  await tool.say({ type: 'remoteStatus', status: { ...status, wave: 322 } });
  assert.equal((store.at('status') as { wave: number }).wave, 321);
  assert.equal((local.get('status') as { wave: number }).wave, 322);
  await agent.leave();
});

test('the link turned on is told at once what was said before it: the status, the catalog and the runs', async () => {
  const { agent, local, machine, socketFile } = await anAgentOnTheMac();
  machine.runs = [{ id: '2026-12-09T19-42-43', started: 1, battles: [] } as never];
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  await local.update('catalog', { cardPresets: ['Farm', 'Push'], cardPreset: 'Farm' });
  const store = new FakeStore();
  await agent.useCloud(store);
  await pause(20);
  // (The tool says nothing new: a paused capture's status stands as it was.)
  assert.equal((store.at('status') as { wave: number } | undefined)?.wave, 320);
  assert.deepEqual((store.at('catalog') as { cardPresets: string[] } | undefined)?.cardPresets, ['Farm', 'Push']);
  assert.ok(store.at('history'));
  await agent.leave();
});

test('a start is refused while the card preset is being switched with no capture', async () => {
  const { agent, machine, tap, command } = await anAgentOnTheMac();
  let release: () => void = () => {};
  machine.switchCards = () => new Promise((done) => { release = () => done({ done: true, message: 'switched', cardPreset: 'Push', presets: [] }); });
  const switching = await tap('setCardPreset', { name: 'Push' });
  assert.equal(command(switching).state, 'running');
  const start = await tap('startRun', { tier: 7, on: true });
  assert.equal(command(start).state, 'failed');
  assert.match(command(start).message ?? '', /card preset is being switched/);
  assert.equal(machine.captures.length, 0);
  release();
  await pause(10);
  assert.equal(command(switching).state, 'done');
  await agent.leave();
});

test('the Workshop preset is switched with no capture, one switch at a time, and no start meanwhile', async () => {
  const { agent, machine, tap, command } = await anAgentOnTheMac();
  let release: () => void = () => {};
  machine.switchWorkshop = () => new Promise((done) => { release = () => done({ done: true, message: 'the game is on the Workshop preset Dissonant', workshopPreset: 'Dissonant', presets: ['Farm', 'Dissonant'] }); });
  const switching = await tap('setWorkshopPreset', { name: 'Dissonant' });
  assert.equal(command(switching).state, 'running');
  const cards = await tap('setCardPreset', { name: 'Push' });
  assert.equal(command(cards).state, 'failed');
  assert.match(command(cards).message ?? '', /Workshop preset is being switched/);
  const start = await tap('startRun', { tier: 7, on: true });
  assert.match(command(start).message ?? '', /Workshop preset is being switched/);
  assert.equal(machine.captures.length, 0);
  release();
  await pause(10);
  assert.equal(command(switching).state, 'done');
  assert.equal(command(switching).message, 'the game is on the Workshop preset Dissonant');
  await agent.leave();
});

test('a phone\'s command is answered in the database, and the Mac app\'s on this Mac', async () => {
  const { agent, local, tap, command, socketFile } = await anAgentOnTheMac();
  const store = new FakeStore();
  await agent.useCloud(store);
  await pause(10);
  const tool = await aTool(socketFile, 'capture');
  await store.set('commands/c1', { type: 'pause', createdAt: Date.now(), askedAt: Date.now(), state: 'pending', device: 'dk3j9' });
  const key = await tap('resume');
  await pause(10);
  const sent = tool.heard.filter((each) => each.type === 'cmd' && each.id);
  assert.deepEqual(sent.map((each) => each.name), ['pause', 'resume']);
  await tool.say({ type: 'reply', id: 'c1', state: 'done' });
  await tool.say({ type: 'reply', id: key, state: 'done', message: 'going on' });
  assert.equal((store.at('commands/c1') as { state: string }).state, 'done');
  assert.equal(command(key).state, 'done');
  assert.equal((local.get('commands') as Record<string, unknown>).c1, undefined);
  assert.equal(store.at(`commands/${key}`), undefined);
  await agent.leave();
});

test('with the Mac app open and no capture, a viewer of past runs is started for its dashboard', async () => {
  const { link } = await aLink();
  const local = new LocalStore();
  const machine = new FakeMachine();
  const log = new Log({ verbose: false, colour: false, print: () => {} });
  const socketFile = `${folder()}/remote.sock`;
  const agent = new Agent({ store: null, local, machine, log, socketFile, machineId: 'this-mac', elsewhere: () => {}, terminal: link.viewer });
  await agent.start();
  link.viewer.ask({ type: 'ready', v: 3 });
  agent.macChanged();
  assert.equal(machine.viewers.length, 1);
  await agent.leave();
  await link.close();
});

test('the Mac app asks why a battle went as it did, by its run and number, and is told or told why not', async () => {
  const { local, log, file } = await aLink();
  const asked: Array<[string, number]> = [];
  const link = new MacLink({ local, log, file, causes: async (run, battle) => { asked.push([run, battle]); if (battle === 9) throw new Error('That battle is not among the runs the agent knows'); return { run, battle }; } });
  const port = await link.listen();
  const app = await anApp(port);
  await app.say({ op: 'hello', token: (JSON.parse(readFileSync(file, 'utf8')) as MacLinkPlace).token, v: macLinkVersion });
  await app.say({ op: 'ask', rid: 1, what: 'causes', run: '2026-12-20T19-23-26', battle: 1 });
  await app.say({ op: 'ask', rid: 2, what: 'causes', run: 'x', battle: 9 });
  // (A message of the wrong shape is answered too, and the line stands.)
  await app.say({ op: 'ask', rid: 3, what: 'causes', run: null });
  await app.say({ op: 'ask', rid: 4, what: '../../etc', run: 'x', battle: 1 });
  const answers = app.heard.filter((each) => each.op === 'answer');
  assert.deepEqual(answers[0], { op: 'answer', rid: 1, value: { run: '2026-12-20T19-23-26', battle: 1 } });
  assert.deepEqual(answers.slice(1).map((each) => [each.rid, each.why]), [[2, 'That battle is not among the runs the agent knows'], [3, 'The agent does not know what was asked for'], [4, 'The agent does not know what was asked for']]);
  assert.deepEqual(asked, [['2026-12-20T19-23-26', 1], ['x', 9]]);
  await app.close();
  await link.close();
});
