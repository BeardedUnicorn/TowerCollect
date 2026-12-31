import assert from 'node:assert/strict';
import { test } from 'node:test';
import { defaultShow, outboxLimits, type DashStatus, type OutboxNote, type RunSummary } from '@towercollect/protocol';
import { LocalStore } from '../src/localStore.ts';
import { FakeMachine, FakeStore, aTool, anAgent, pause, status, watchingStatus } from './fakes.ts';

const allRuns = { type: 'hello', v: 3, groups: [{ long: 'Run', short: 'Run', views: [{ id: 18, long: 'All runs', mid: 'Runs', short: 'Runs', inner: 1 }, { id: 9, long: 'Coins', mid: 'Coins', short: 'Coins', inner: 1 }] }], captureNames: [] };
const dashStatus = (scope: string, title = scope): Partial<DashStatus> => ({ type: 'status', scope, title });
const panels = (modeNote: string) => ({ type: 'panels', modeNote, notes: [], events: [] });
const show = (view: number) => ({ ...defaultShow, view });
const frame = (store: FakeStore, name: string) => JSON.parse((store.at(`dash/${name}`) as string | undefined) ?? 'null');

// MARK: - Live and Graphs

test('the Live screen is told of the battle being captured, whatever is open in Graphs', async () => {
  const { agent, store, phone, look, leaveGraphs, socketFile } = await anAgent();
  await phone(true);
  const tool = await aTool(socketFile, 'capture');
  await tool.say(dashStatus('', 'Tier 7'));
  await tool.say(panels('the run in hand'));
  assert.equal(frame(store, 'panels').modeNote, 'the run in hand');
  await pause(2050);
  // A past run is opened: the same frames are now of it, and are the viewer's alone.
  await look({ show: show(9), scope: 'open', run: '2026-12-01', scopeSeq: 5 });
  await tool.say(dashStatus('2026-12-01', 'Tier 3'));
  await tool.say(panels('a run of last week'));
  await pause(2050);
  assert.equal(frame(store, 'panels').modeNote, 'the run in hand');
  assert.equal(frame(store, 'status').title, 'Tier 7');
  assert.match(store.at('views/dk3j9x0a1/frame/panels') as string, /a run of last week/);
  // The phone goes back to Live: the tool is sent back to the run in hand.
  await leaveGraphs();
  assert.equal(tool.heard.some((each) => each.name === 'home'), false);
  await pause(1600);
  assert.equal(tool.heard.at(-1)?.name, 'home');
  await agent.leave();
});

test('a phone put down in Graphs and taken up again finds the run it had open', async () => {
  const { agent, phone, look, leaveGraphs, socketFile } = await anAgent();
  await phone(true);
  const tool = await aTool(socketFile, 'capture');
  await look({ show: show(9), scope: 'open', run: '2026-12-01', scopeSeq: 5 });
  await tool.say(dashStatus('2026-12-01'));
  await phone(false);
  await leaveGraphs();
  await pause(1700);
  await phone(true);
  await look({ show: show(9) });
  await pause(1700);
  assert.equal(tool.heard.some((each) => each.name === 'home'), false);
  await agent.leave();
});

test('a run opened with no tool there yet is opened when the viewer comes', async () => {
  const { agent, machine, phone, look, socketFile } = await anAgent();
  await phone(true);
  await look({ show: show(9), scope: 'open', run: '2026-12-01', scopeSeq: 5 });
  assert.equal(machine.viewers.length, 1);
  const viewer = await aTool(socketFile, 'browse');
  assert.deepEqual(viewer.heard.map((each) => each.name ?? each.type), ['ready', 'show', 'openRun']);
  assert.deepEqual(viewer.heard[2].args, { name: '2026-12-01' });
  await agent.leave();
});

test('the first step a phone asks for after the agent starts is taken, and an old one is not', async () => {
  const fresh = await anAgent();
  const tool = await aTool(fresh.socketFile, 'capture');
  await fresh.look({ show: show(9), scope: 'battleBefore', scopeSeq: 5 });
  assert.equal(tool.heard.at(-1)?.name, 'battleBefore');
  // Looking at another view is not another step.
  await fresh.look({ show: show(18) });
  assert.equal(tool.heard.filter((each) => each.name === 'battleBefore').length, 1);
  await fresh.agent.leave();

  const old = await anAgent(({ store }) => { void store.set('views/dk3j9x0a1/request', { show: show(9), scope: 'battleBefore', scopeSeq: 5, updatedAt: Date.now() - 3_600_000 }); });
  const later = await aTool(old.socketFile, 'capture');
  assert.equal(later.heard.some((each) => each.name === 'battleBefore'), false);
  await old.agent.leave();
});

test('a row picked is opened in the table it was picked from, though another view is shown next', async () => {
  const { agent, look, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await look({ show: show(9), scope: 'open', scopeSeq: 5, at: { ...show(18), pick: 3 } });
  const step = tool.heard.at(-1)!;
  assert.deepEqual([step.name, step.show?.view, step.show?.pick], ['open', 18, 3]);
  await agent.leave();
});

test('a viewer that ends by itself says why, and is not started over and over', async () => {
  const { agent, machine, said, phone, look } = await anAgent();
  await phone(true);
  await look({ show: show(9) });
  machine.viewers[0].end({ code: 1, words: 'unknown option: --remote' });
  await pause(10);
  for (let view = 0; view < 5; view++) await look({ show: show(view) });
  assert.equal(machine.viewers.length, 1);
  assert.equal(said.filter((line) => /Starting a viewer/.test(line)).length, 1);
  assert.ok(said.some((line) => /^! viewer .*The viewer ended by itself: Unknown option: --remote\. Trying again/.test(line)));
  await agent.leave();
});

// MARK: - Two tools

test('a viewer left over does not disturb a capture, its commands or the phone', async () => {
  const all = await anAgent();
  const { agent, store, said, phone, tap, command, socketFile } = all;
  await phone(true);
  const capture = await aTool(socketFile, 'capture', 1);
  const id = await tap('pause');
  const pushes = all.pushed.length;
  for (let turn = 0; turn < 20; turn++) await aTool(socketFile, 'browse', 2);
  assert.equal(command(id).state, 'accepted');
  assert.equal(all.pushed.length, pushes);
  assert.equal(said.filter((line) => /left out/.test(line)).length, 1);
  assert.equal(said.filter((line) => /tool +A (capture|viewer of past runs) is connected/.test(line)).length, 1);
  assert.equal(store.at('agent/capture'), 'running');
  await capture.gone();
  await agent.leave();
});

test('a tool of another version of the remote protocol is said once, and is still heard', async () => {
  const { agent, store, said, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture', 9, 1);
  await tool.gone();
  await aTool(socketFile, 'capture', 9, 1);
  assert.equal(said.filter((line) => /^! tool .*A capture speaks version 1 of the link to the agent, and the agent version 2/.test(line)).length, 1);
  assert.equal(store.at('agent/capture'), 'running');
  await aTool(socketFile, 'capture', 10);
  assert.equal(said.filter((line) => /speaks version/.test(line)).length, 1);
  await agent.leave();
});

test("the agent's screen is told which tool has the line, and is passed the frames it sends for it", async () => {
  const shown: Array<string | null> = [];
  const frames: object[] = [];
  const { agent, socketFile } = await anAgent(() => {}, {
    terminal: { shown: (tool) => shown.push(tool ? `${tool.mode} ${tool.hello.pid}` : null), frame: (frame, from) => frames.push({ ...frame, from: from.hello.pid }) },
  });
  const viewer = await aTool(socketFile, 'browse', 2);
  const capture = await aTool(socketFile, 'capture', 3);
  await capture.say({ type: 'terminal', frame: { type: 'hello', v: 3, folder: '/out/x' } });
  await capture.say({ type: 'terminal', frame: { type: 'log', lines: [{ id: 1, kind: 'note', text: 'Waiting for a battle' }] } });
  assert.deepEqual(frames, [{ type: 'hello', v: 3, folder: '/out/x', from: 3 }, { type: 'log', lines: [{ id: 1, kind: 'note', text: 'Waiting for a battle' }], from: 3 }]);
  // A capture that takes the line from a viewer is shown at once, without going to nothing between.
  assert.deepEqual(shown, ['browse 2', 'capture 3']);
  await capture.gone();
  assert.deepEqual(shown, ['browse 2', 'capture 3', null]);
  assert.equal(viewer.closed, true);
  assert.deepEqual(agent.standing(), { phonesOnline: 0, databaseUp: true, capture: 'none', startedCapture: false, tool: null });
  await agent.leave();
});

// MARK: - Commands

test('a command is logged as it comes, and as it ends', async () => {
  const { agent, said, tap, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  const id = await tap('setSpeed', { speed: 4.5 });
  await tool.say({ type: 'reply', id, state: 'running' });
  await tool.say({ type: 'reply', id, state: 'done', message: 'the game is at x4.5' });
  const lines = said.filter((line) => line.includes('command'));
  assert.equal(lines.length, 2);
  assert.match(lines[0], /^ {2}command {3}Game speed x4\.5, from the phone dk3j9$/);
  assert.match(lines[1], /^ {2}command {3}Game speed x4\.5: done in 0\.\ds\. The game is at x4\.5\.$/);
  await agent.leave();
});

test('a command refused, or that fails, is marked', async () => {
  const { agent, said, tap, command } = await anAgent();
  const old = await tap('endBattle', undefined, { askedAt: Date.now() - 73_000 });
  assert.equal(command(old).state, 'failed');
  assert.ok(said.some((line) => /^! command {3}End battle, from the phone dk3j9: refused\. Not done: this was sent 73 seconds ago/.test(line)));
  await tap('pause');
  assert.ok(said.some((line) => /^! command {3}Pause: failed in 0\.0s\. No capture is running/.test(line)));
  await agent.leave();
});

test('a reply that comes after the command was given up does not undo that, unless it says how it ended', async () => {
  const { agent, store, tap, command, socketFile } = await anAgent(undefined, { toolWaitMs: 50 });
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  const id = await tap('setSpeed', { speed: 6 });
  await pause(80);
  assert.equal(command(id).state, 'failed');
  assert.match(command(id).message ?? '', /did not answer/);
  // Too late to say it is under way: the phone has been told it failed.
  await tool.say({ type: 'reply', id, state: 'running' });
  assert.equal(command(id).state, 'failed');
  // How it ended is news, and the speed widget that waits hears it too.
  await tool.say({ type: 'reply', id, state: 'done', message: 'the game is at x6.0' });
  assert.deepEqual([command(id).state, command(id).message], ['done', 'the game is at x6.0']);
  await pause(1600);
  assert.deepEqual(store.at('widget/asked'), { id, done: true });
  // Said once: another reply is not heard.
  await tool.say({ type: 'reply', id, state: 'failed', message: 'again' });
  assert.equal(command(id).state, 'done');
  // Nor is one for a command the agent never sent.
  await tool.say({ type: 'reply', id: 'unknown', state: 'done' });
  assert.equal(store.at('commands/unknown'), undefined);
  await agent.leave();
});

test('a command whose arguments the tool could not read is refused, and not sent to it', async () => {
  const { agent, tap, command, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  const id = await tap('setSpeed', { speed: '6' as never });
  assert.equal(command(id).state, 'failed');
  assert.match(command(id).message ?? '', /speed/);
  assert.equal(tool.heard.some((each) => each.id === id), false);
  await agent.leave();
});

test('a command an agent before this one took is said to have failed, not left as it was', async () => {
  const { agent, command } = await anAgent(({ store }) => {
    void store.set('commands/old', { type: 'setCollect', state: 'running', createdAt: Date.now() - 600_000, device: 'd' });
    void store.set('commands/done', { type: 'pause', state: 'done', createdAt: Date.now() - 600_000, device: 'd' });
  });
  assert.equal(command('old').state, 'failed');
  assert.match(command('old').message ?? '', /started again/);
  assert.equal(command('done').state, 'done');
  await agent.leave();
});

test('a command still in hand as the agent leaves is said to have failed', async () => {
  const { agent, tap, command, store, socketFile } = await anAgent();
  await aTool(socketFile, 'capture');
  const id = await tap('endBattle');
  await agent.leave();
  assert.equal(command(id).state, 'failed');
  assert.equal(store.at('agent/online'), false);
});

test('a run asked for while one is starting is told so', async () => {
  const { agent, tap, command } = await anAgent();
  await tap('startRun', { tier: 7 });
  assert.match(command(await tap('startRun', { tier: 7 })).message ?? '', /already starting/);
  assert.match(command(await tap('pause')).message ?? '', /still starting/);
  await agent.leave();
});

// MARK: - A start that waits for the build

test('a start waits for the tool to be built, says since when, and is launched when it is', async () => {
  const { agent, machine, store, tap, command } = await anAgent(({ machine }) => { machine.buildMs = 60; });
  const id = await tap('start', { kind: 'battle', tier: 7 });
  assert.equal(machine.captures.length, 0);
  assert.equal(command(id).state, 'running');
  assert.equal(store.at('agent/capture'), 'starting');
  assert.equal(typeof store.at('agent/buildingSince'), 'number');
  // It is on its way: another is told so, a preset is kept for it, and nothing else taps the game.
  assert.match(command(await tap('start', { kind: 'battle', tier: 9 })).message ?? '', /already starting/);
  assert.equal(command(await tap('setUpgradePreset', { name: 'Push' })).state, 'done');
  assert.match(command(await tap('setCardPreset', { name: 'Farm' })).message ?? '', /still starting/);
  await pause(80);
  assert.equal(machine.captures.length, 1);
  assert.equal(store.at('agent/buildingSince'), undefined);
  await agent.leave();
});

test('a start that begins a capture is answered when the capture has reached the game, with what it found there', async () => {
  const event = (kind: string, title: string) => ({ type: 'event', event: { at: Date.now(), kind, title, ...(kind === 'battleStarted' ? { by: 'BATTLE', tier: 7 } : {}) } });
  const reaches: Array<[unknown, RegExp]> = [
    [event('battleStarted', 'A battle was started by BATTLE'), /^A battle was started by BATTLE$/],
    [event('waitingForBattle', 'No battle is showing in the game: the capture waits for one'), /reached the game\. No battle is showing/],
    [{ type: 'remoteStatus', status: { ...status, tier: 7, wave: 120 } }, /reached the game, and is recording Tier 7 at wave 120/],
  ];
  for (const [said, answer] of reaches) {
    const { agent, tap, command, socketFile } = await anAgent();
    const id = await tap('start', { kind: 'battle', tier: 7 });
    await pause(20);
    const tool = await aTool(socketFile, 'capture');
    await pause(20);
    // Up, and not at the game yet: the start is still on its way.
    assert.equal(command(id).state, 'running');
    assert.match(command(id).message ?? '', /is looking for the game/);
    await tool.say(said as never);
    await pause(20);
    assert.equal(command(id).state, 'done');
    assert.match(command(id).message ?? '', answer);
    await agent.leave();
  }
});

test('a capture that ends before it reaches the game fails the start that began it', async () => {
  const { agent, machine, tap, command, socketFile } = await anAgent();
  const id = await tap('start', { kind: 'battle', tier: 7 });
  await pause(20);
  const tool = await aTool(socketFile, 'capture');
  await pause(20);
  await tool.gone();
  machine.captures[0].end({ code: 1, words: 'Tier 7 did not come up: the main menu stays on Tier 6, so it may not be unlocked. No battle was started' });
  await pause(20);
  assert.equal(command(id).state, 'failed');
  assert.match(command(id).message ?? '', /Tier 7 did not come up/);
  await agent.leave();
});

test('Stop tool calls off a start that waits for the build', async () => {
  const { agent, machine, store, tap, command } = await anAgent(({ machine }) => { machine.buildMs = 60; });
  const start = await tap('start', { kind: 'battle', tier: 7 });
  const stop = await tap('stopTool');
  assert.equal(command(stop).state, 'done');
  assert.match(command(start).message ?? '', /called off/);
  assert.equal(store.at('agent/capture'), 'none');
  await pause(80);
  assert.equal(machine.captures.length, 0);
  await agent.leave();
});

test('a battle is not ended by a start that waited long for the build, and one that ends none goes on', async () => {
  const late = await anAgent(({ machine }) => { machine.buildMs = 60; }, { endsWithinMs: 20 });
  const now = await late.tap('start', { kind: 'battle', tier: 7, when: 'now' });
  await pause(80);
  assert.equal(late.machine.captures.length, 0);
  assert.equal(late.command(now).state, 'failed');
  assert.match(late.command(now).message ?? '', /ask again/);
  assert.equal(late.store.at('agent/capture'), 'none');
  await late.tap('start', { kind: 'battle', tier: 7, when: 'next' });
  await pause(80);
  assert.equal(late.machine.captures.length, 1);
  await late.agent.leave();
});

test('a tool that does not build is gone on without, and that is said', async () => {
  const { agent, machine, said, tap } = await anAgent(({ machine }) => { machine.whyNotBuilt = 'error: no such module'; });
  await tap('start', { kind: 'battle', tier: 7 });
  assert.equal(machine.captures.length, 1);
  assert.ok(said.some((line) => /^! capture .*did not build: error: no such module/.test(line)));
  await agent.leave();
});

// MARK: - The upgrade preset

test('a run is started with the upgrade preset chosen on the phone', async () => {
  const { agent, machine, tap } = await anAgent();
  await tap('startRun', { tier: 7, upgrades: 'Push' });
  assert.deepEqual(machine.captures[0].args.slice(2), ['--plain', '--upgrades', 'Push', '--auto-start', '--tier', '7']);
  await agent.leave();
  const monitor = await anAgent();
  await monitor.tap('startMonitor', { upgrades: 'auto' });
  assert.deepEqual(monitor.machine.captures[0].args.slice(2), ['--plain', '--keep-speed']);
  await monitor.agent.leave();
});

test('a preset no longer in the file does not stop a run from starting', async () => {
  const { agent, machine, said, tap } = await anAgent();
  await tap('startRun', { tier: 7, upgrades: 'Gone' });
  assert.equal(machine.captures[0].args.includes('--upgrades'), false);
  assert.ok(said.some((line) => /^! capture .*no upgrade preset named Gone/.test(line)));
  await agent.leave();
});

test('a preset chosen while the capture is launching is its preset, and is again after a crash', async () => {
  const { agent, tap, command, socketFile } = await anAgent();
  await tap('startRun', { tier: 7 });
  const id = await tap('setUpgradePreset', { name: 'Push' });
  assert.equal(command(id).state, 'done');
  const tool = await aTool(socketFile, 'capture', 1);
  assert.deepEqual(tool.heard[0], { type: 'cmd', name: 'setUpgradePreset', args: { name: 'Push' } });
  await tool.gone();
  const again = await aTool(socketFile, 'capture', 2);
  assert.deepEqual(again.heard[0].args, { name: 'Push' });
  await agent.leave();
});

test('a run started in place of the one in hand takes the preset chosen', async () => {
  const { agent, tap, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tap('startRun', { tier: 7, upgrades: 'push' });
  await pause(20);
  // The preset goes with the start, by the name the file has it under: the tool keeps it for the battle it is for.
  assert.deepEqual(tool.heard.slice(-1).map((each) => [each.name, each.args?.tier, each.args?.upgrades]), [['start', 7, 'Push']]);
  assert.deepEqual(tool.heard.filter((each) => each.name === 'setUpgradePreset'), []);
  // The older name, with a capture there, ends the battle in hand first, as the phone's confirm said.
  assert.equal(tool.heard.at(-1)?.args?.when, 'now');
  await agent.leave();
});

test('a battle asked for after the one in hand leaves what the one in hand buys by alone', async () => {
  const { agent, tap, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tap('start', { kind: 'battle', tier: 12, when: 'next', upgrades: 'Push' });
  await pause(20);
  // (Until 2026-12-27 the preset was sent on its own, at once, and the farm in hand was bought by Push's list.)
  assert.deepEqual(tool.heard.filter((each) => each.name === 'setUpgradePreset'), []);
  assert.deepEqual(tool.heard.filter((each) => each.name === 'start').map((each) => [each.args?.when, each.args?.upgrades]), [['next', 'Push']]);
  // The battle in hand, recorded as it stands, is the one a preset is for: it is told at once.
  await tap('start', { kind: 'inHand', upgrades: 'Farm' });
  await pause(20);
  assert.deepEqual(tool.heard.filter((each) => each.name === 'setUpgradePreset').map((each) => each.args?.name), ['Farm']);
  assert.equal(tool.heard.at(-1)?.args?.upgrades, undefined);
  await agent.leave();
});

test('what was switched in a capture is switched again in the tool ./capture starts after a crash', async () => {
  const { agent, tap, socketFile } = await anAgent();
  await tap('start', { kind: 'battle', tier: 7, on: true });
  const tool = await aTool(socketFile, 'capture', 1);
  // The first start said nothing of these, so the tool that comes up first is sent nothing.
  assert.deepEqual(tool.heard.filter((each) => each.name === 'setCollect' || each.name === 'setSpeed'), []);
  await tap('setCollect', { what: 'demon', on: false });
  await tap('setCollect', { what: 'upgrades', on: false });
  await tap('setCollect', { what: 'upgrades', on: true });
  await tap('setSpeed', { speed: 4 });
  await tap('setAutoRestart', { on: false });
  await tool.say({ type: 'remoteStatus', status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', battle: 1, autoRestart: false, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true } });
  await tool.gone();
  // ./capture starts the tool again with the options of the first start: Demon Mode on, x5.0, auto-restart on.
  // (Until 2026-12-27 only the preset and the auto-restart were put back.)
  const again = await aTool(socketFile, 'capture', 2);
  const sent = (name: string) => again.heard.filter((each) => each.name === name).map((each) => each.args);
  assert.deepEqual(sent('setCollect'), [{ what: 'demon', on: false }, { what: 'upgrades', on: true }]);
  assert.deepEqual(sent('setSpeed'), [{ speed: 4 }]);
  assert.deepEqual(sent('setAutoRestart'), [{ on: false }]);
  // Its first status is of the options it was started with, before it has done what it was sent: that is not what
  // is wanted, and a tool that goes away again there is not sent its own first option the next time.
  await again.say({ type: 'remoteStatus', status: { v: 1, mode: 'capture', state: 'starting', folder: 'out/y', battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 1, quiet: 0, driving: true } });
  await again.gone();
  const third = await aTool(socketFile, 'capture', 3);
  assert.deepEqual(third.heard.filter((each) => each.name === 'setAutoRestart').map((each) => each.args), [{ on: false }]);
  await agent.leave();
});

test('what Start shows of gems, Demon Mode and buying is switched in the capture in hand as its start is taken', async () => {
  const { agent, tap, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tap('start', { kind: 'battle', tier: 9, when: 'next', without: ['gems'], withSwitches: true });
  await pause(20);
  const heard = tool.heard.map((each) => [each.name, each.args?.what ?? each.args?.name ?? each.args?.tier, each.args?.on]);
  // Each of the three, and how much is filmed, and then the start. (None left out is said by leaving it out.)
  assert.deepEqual(heard.slice(-5, -1), [['setCollect', 'gems', false], ['setCollect', 'demon', true], ['setCollect', 'upgrades', true], ['setCollection', 'auto', undefined]]);
  assert.equal(heard.at(-1)?.[0], 'start');
  // A start that says nothing of them (an app of before 2026-12-27, which sent them itself) leaves them alone.
  const before = tool.heard.length;
  await tap('start', { kind: 'battle', tier: 9, when: 'next' });
  await pause(20);
  assert.deepEqual(tool.heard.slice(before).map((each) => each.name), ['start']);
  await agent.leave();
});

test('a preset given with a start to the capture in hand is its preset again after a crash', async () => {
  const { agent, tap, socketFile } = await anAgent();
  await tap('start', { kind: 'battle', tier: 7, upgrades: 'Farm' });
  const tool = await aTool(socketFile, 'capture', 1);
  await tap('start', { kind: 'battle', tier: 9, upgrades: 'Push' });
  await tool.gone();
  // ./capture starts the tool again with the options of the first start, which said Farm.
  const again = await aTool(socketFile, 'capture', 2);
  assert.deepEqual(again.heard.filter((each) => each.name === 'setUpgradePreset').map((each) => each.args?.name), ['Push']);
  await agent.leave();
});

test('every start is one command to the tool: the battle asked for, after the battle in hand or in its place', async () => {
  const { agent, tap, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tap('start', { kind: 'battle', tier: 9, on: true });
  await tap('start', { kind: 'dissonant', tier: 7, dissonant: 'utility', endWave: 5000, when: 'now', speed: 6 });
  await tap('startMonitor', {});
  await pause(20);
  const starts = tool.heard.filter((each) => each.name === 'start').map((each) => each.args);
  assert.deepEqual(starts, [
    { kind: 'battle', when: 'next', on: true, tier: 9 },
    { kind: 'dissonant', when: 'now', on: false, tier: 7, speed: 6, dissonant: 'utility', endWave: 5000 },
    { kind: 'inHand', when: 'next', on: false },
  ]);
  await agent.leave();
});

test('with no capture, a start starts one: the tier asked for, or the battle in hand', async () => {
  const { agent, machine, tap, command } = await anAgent();
  await tap('start', { kind: 'battle', tier: 7, on: true, when: 'now' });
  assert.deepEqual(machine.captures[0].args.slice(3), ['--auto-start', '--tier', '7', '--start-when', 'now', '--auto-restart']);
  machine.captures[0].end({ code: 0 });
  await pause(10);
  // The older name with no capture: an older app said nothing of a battle in hand, so it is recorded first.
  await tap('startRun', { tier: 5 });
  assert.deepEqual(machine.captures[1].args.slice(3), ['--auto-start', '--tier', '5']);
  machine.captures[1].end({ code: 0 });
  await pause(10);
  const key = await tap('start', { kind: 'inHand', on: true });
  assert.deepEqual(machine.captures[2].args.slice(3), ['--keep-speed', '--auto-restart']);
  assert.equal(command(key).state, 'running');
  const wrong = await tap('start', { kind: 'battle' });
  assert.match(command(wrong).message ?? '', /a tier from 1 to 99/);
  await agent.leave();
});

test('the game is opened for every start but the battle in hand', async () => {
  for (const [args, opened] of [[{ kind: 'battle', tier: 7 }, 1], [{ kind: 'tournament' }, 1], [{ kind: 'inHand' }, 0]] as const) {
    const { agent, machine, tap } = await anAgent();
    await tap('start', args);
    assert.equal(machine.captures.length, 1);
    assert.equal(machine.gameOpened, opened, args.kind);
    await agent.leave();
  }
});

test('the phone is told the presets there are, before any battle', async () => {
  const { agent, store, socketFile } = await anAgent(({ store }) => { void store.set('catalog', { cardPresets: ['Farm', 'DISSONANT'], cardPreset: 'Farm', tier: 7 }); });
  assert.deepEqual(store.at('catalog/upgradePresets'), ['Farm', 'Push']);
  // A capture waiting for a battle knows nothing yet, and takes nothing away.
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'catalog', cardPresets: [], upgradePresets: [] });
  assert.deepEqual(store.at('catalog/cardPresets'), ['Farm', 'DISSONANT']);
  assert.deepEqual(store.at('catalog/upgradePresets'), ['Farm', 'Push']);
  assert.equal(store.at('catalog/tier'), 7);
  await agent.leave();
});

test('the perks of the upgrade presets are kept as the tool says them, and taken away when no preset has any', async () => {
  const { agent, store, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  const perks = [{ preset: 'Farm', ban: ['x1.80 Coins, but Tower Max Health -70%'], rank: ['Perk Wave Requirement -20.00%', 'x1.15 All Coin Bonuses'] }];
  await tool.say({ type: 'catalog', cardPresets: ['Farm'], upgradePresets: ['Farm', 'Push'], upgradePresetPerks: perks });
  assert.deepEqual(store.at('catalog/upgradePresetPerks'), perks);
  // A tool that has read no presets yet says none, and what is kept stays.
  await tool.say({ type: 'catalog', cardPresets: ['Farm'], upgradePresets: [], upgradePresetPerks: [] });
  assert.deepEqual(store.at('catalog/upgradePresetPerks'), perks);
  await tool.say({ type: 'catalog', cardPresets: ['Farm'], upgradePresets: ['Farm', 'Push'], upgradePresetPerks: [] });
  assert.equal(store.at('catalog/upgradePresetPerks') ?? null, null);
  await agent.leave();
});

test('the phone is told what each kind of Dissonant run is bought for by and played with', async () => {
  const attack = { upgrades: 'No attack', cards: { in: 'DISSONANT', equip: ['Health'] } };
  const { agent, store } = await anAgent(({ machine }) => { machine.forDissonant = { attack }; });
  assert.deepEqual(store.at('catalog/dissonantPresets'), { attack });
  await agent.leave();
});

test('the card presets and the one in use are read from the game\'s export when the agent starts', async () => {
  const { agent, store, machine } = await anAgent(({ machine }) => {
    machine.exported = { found: true, refused: false, ageSeconds: 120, cardPresets: ['Push', 'Farm', 'Tournament'], cardPreset: 'Farm', tournament: { league: 'Gold', joined: false }, gameVersion: 1320 };
  });
  // Read at the start, and again as the phone link comes on (the database is written then too).
  assert.ok(machine.exportAsks >= 1);
  assert.deepEqual(store.at('catalog/cardPresets'), ['Push', 'Farm', 'Tournament']);
  assert.equal(store.at('catalog/cardPreset'), 'Farm');
  assert.equal(store.at('catalog/tournament/league'), 'Gold');
  assert.deepEqual(store.at('catalog/upgradePresets'), ['Farm', 'Push']);
  await agent.leave();
});

test('a capture attached sends its own presets: the export is not read over it', async () => {
  const { agent, store, machine, socketFile } = await anAgent(({ machine }) => {
    machine.exported = { found: true, refused: false, cardPresets: ['Push', 'Farm'], cardPreset: 'Push' };
  });
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'catalog', cardPresets: ['Push', 'Farm'], cardPreset: 'Farm', upgradePresets: [] });
  const asked = machine.exportAsks;
  agent.macChanged();
  await pause(5);
  assert.equal(machine.exportAsks, asked);
  assert.equal(store.at('catalog/cardPreset'), 'Farm');
  await agent.leave();
});

test('a card preset gone back to after a capture is told again, though the export says what it said before', async () => {
  const { agent, store, machine, socketFile } = await anAgent(({ machine }) => {
    machine.exported = { found: true, refused: false, cardPresets: ['Push', 'Farm'], cardPreset: 'Farm' };
  });
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'catalog', cardPresets: ['Push', 'Farm'], cardPreset: 'Push', upgradePresets: [] });
  assert.equal(store.at('catalog/cardPreset'), 'Push');
  await tool.gone();
  // The player takes Farm again in the game: the export reads as it did when the agent started.
  agent.toolBuilt();
  await pause(5);
  assert.ok(machine.exportAsks > 1);
  assert.equal(store.at('catalog/cardPreset'), 'Farm');
  await agent.leave();
});

test('with no capture, the tool says it can enter a tournament: with an export, with none, and once it is built', async () => {
  const { agent, store, machine } = await anAgent(({ machine }) => {
    // As the last build said it, before 2026-12-15: nothing of tournaments.
    machine.exported = { found: true, refused: false, cardPresets: ['Push', 'Farm'], cardPreset: 'Farm' };
  });
  assert.equal(store.at('catalog/tournamentEntry') ?? null, null);
  machine.exported = { ...machine.exported, tournamentEntry: true };
  agent.toolBuilt();
  await pause(5);
  assert.equal(store.at('catalog/tournamentEntry'), true);
  await agent.leave();
  // An export macOS refuses has no say in it.
  const other = await anAgent(({ machine: refused }) => { refused.exported = { found: false, refused: true, cardPresets: [], tournamentEntry: true }; });
  assert.equal(other.store.at('catalog/tournamentEntry'), true);
  await other.agent.leave();
});

test('an export macOS refuses is said once, and takes nothing away', async () => {
  const { agent, store, said } = await anAgent(({ store, machine }) => {
    void store.set('catalog', { cardPresets: ['Farm', 'Push'], cardPreset: 'Farm' });
    machine.exported = { found: false, refused: true, cardPresets: [] };
  });
  assert.equal(said.filter((line) => line.includes('macOS refuses it')).length, 1);
  assert.equal(store.at('catalog/cardPreset'), 'Farm');
  await agent.leave();
});

test('the Mac app opening reads the export again, at most once a minute', async () => {
  const terminal = { watched: false, shown() {}, frame() {} };
  const { agent, store, machine } = await anAgent(({ machine }) => {
    machine.exported = { found: true, refused: false, cardPresets: ['Push', 'Farm'], cardPreset: 'Farm' };
  }, { terminal });
  const atStart = machine.exportAsks;
  assert.ok(atStart >= 1);
  // Within the minute of the start's read: not again.
  terminal.watched = true;
  agent.macChanged();
  await pause(5);
  assert.equal(machine.exportAsks, atStart);
  // Closed, a minute on, opened again with the game switched to Push meanwhile.
  terminal.watched = false;
  agent.macChanged();
  (agent as unknown as { exportReadAt: number }).exportReadAt -= 61_000;
  machine.exported = { ...machine.exported, cardPreset: 'Push' };
  terminal.watched = true;
  agent.macChanged();
  await pause(5);
  assert.equal(machine.exportAsks, atStart + 1);
  assert.equal(store.at('catalog/cardPreset'), 'Push');
  await agent.leave();
});

// MARK: - Figures

const runOf = (id: string, more: object = {}): RunSummary => ({
  id, folders: [id], started: Date.now() - 60_000, lastAt: Date.now(), restarts: 0, live: false,
  battles: [{ id: 1, tier: 7, firstWave: 1, lastWave: 9, rows: 9, skipped: 0, began: Date.now() - 30_000, lastAt: Date.now() - 20_000, gems: 0, upgradeLevels: 0, upgradeCost: 0, coinsValue: 10, ...more }],
});

test('the history asked for while it is being read is read again, and is answered when it has been', async () => {
  const { agent, store, machine } = await anAgent();
  machine.historyMs = 30;
  machine.runs = [runOf('2026-12-08T00-00-00')];
  const first = agent.refreshHistory();
  // A battle ends while the history is read: what is asked for now is the history with it.
  machine.runs = [runOf('2026-12-08T00-00-00'), runOf('2026-12-09T19-42-43')];
  const again = agent.refreshHistory();
  const third = agent.refreshHistory(true);
  assert.equal(await again, null);
  assert.equal(store.at('history/2026-12-09T19-42-43/id'), '2026-12-09T19-42-43');
  assert.equal(await first, null);
  // Those that ask while a reading waits share it.
  assert.equal(third, again);
  await agent.leave();
});

test('a history the database cannot hear holds up no later one', async () => {
  const { agent, store, machine } = await anAgent();
  const local = (agent as unknown as { local: { get(path: string): unknown } }).local;
  machine.runs = [runOf('2026-12-08T00-00-00')];
  // The line drops in the middle of the write, which is then never answered.
  store.unheard.add('history');
  const held = agent.refreshHistory();
  await pause(5);
  store.reach(false);
  assert.equal(await Promise.race([held, pause(200).then(() => 'still held')]), null);
  // With the line down from the start it is not waited for at all, and the Mac app has its runs.
  machine.runs = [runOf('2026-12-08T00-00-00'), runOf('2026-12-09T19-42-43')];
  assert.equal(await Promise.race([agent.refreshHistory(true), pause(200).then(() => 'still held')]), null);
  assert.equal(local.get('history/2026-12-09T19-42-43/id'), '2026-12-09T19-42-43');
  await agent.leave();
});

test("the battle in hand counts toward today's totals as it goes", async () => {
  const { agent, store, machine, socketFile } = await anAgent();
  machine.runs = [runOf('2026-12-09T19-42-43'), runOf('2026-12-08T00-00-00')];
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status: { ...status, coinsEarned: 500 } });
  await agent.refreshHistory();
  assert.equal(store.at('widget/today/coins'), 510);
  assert.equal(store.at('history/2026-12-09T19-42-43/live'), true);
  assert.equal(store.at('history/2026-12-08T00-00-00/live'), false);
  await tool.say({ type: 'remoteStatus', status: { ...status, coinsEarned: 900 } });
  assert.equal(store.at('widget/today/coins'), 910);
  await tool.gone();
  await pause(20);
  assert.equal(store.at('history/2026-12-09T19-42-43/live'), false);
  await agent.leave();
});

test('a capture under --no-stats, which knows no game speed, has its widget written', async () => {
  const { agent, store, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status: watchingStatus });
  assert.equal(store.at('widget/run/state'), 'capturing');
  assert.equal(store.at('widget/run/speed'), undefined);
  assert.equal(store.at('widget/run/driving'), undefined);
  await agent.leave();
});

test('a widget that could not be written is written again, though nothing has changed', async () => {
  const { agent, store, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  store.failWrites.add('widget');
  await tool.say({ type: 'remoteStatus', status });
  assert.equal(store.at('widget/run'), undefined);
  store.failWrites.delete('widget');
  // The same status again: the figures are those that were not written.
  await tool.say({ type: 'remoteStatus', status });
  assert.equal(store.at('widget/run/wave'), 320);
  await agent.leave();
});

test('a run that is paused or stuck is told of at once, and its waves once a minute', async () => {
  const all = await anAgent();
  const { agent, socketFile, phone } = all;
  await phone(true);
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  const before = all.pushed.length;
  await tool.say({ type: 'remoteStatus', status: { ...status, wave: 321 } });
  assert.equal(all.pushed.length, before);
  await tool.say({ type: 'remoteStatus', status: { ...status, wave: 321, state: 'paused' } });
  await tool.say({ type: 'remoteStatus', status: { ...status, wave: 321, quiet: 2 } });
  const told = all.pushed.slice(before);
  assert.deepEqual(told.map((each) => each.priority), ['high', 'high']);
  assert.deepEqual(told.map((each) => { const { state, trouble } = JSON.parse(each.widget).run; return [state, trouble]; }), [['paused', undefined], ['capturing', 'stalled']]);
  await agent.leave();
});

test('a game speed changed, set or refused is told of at once', async () => {
  const all = await anAgent();
  const { agent, socketFile, phone, tap } = all;
  await phone(true);
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  let before = all.pushed.length;
  const told = () => all.pushed.slice(before).map((each) => { const { run, asked } = JSON.parse(each.widget); return [each.priority, run.speed, asked]; });
  // The tool slows the game by itself.
  await tool.say({ type: 'remoteStatus', status: { ...status, gameSpeed: 4.5 } });
  assert.deepEqual(told(), [['high', 4.5, undefined]]);
  // The phone asks for a speed: the tool says it is done, and its status has it a moment later.
  before = all.pushed.length;
  const done = await tap('setSpeed', { speed: 6 });
  await tool.say({ type: 'reply', id: done, state: 'done', message: 'the game is at x6.0' });
  assert.deepEqual(told(), []);
  await tool.say({ type: 'remoteStatus', status: { ...status, gameSpeed: 6 } });
  assert.deepEqual(told(), [['high', 6, { id: done, done: true }]]);
  // One the tool could not set: the speed is as it was, and the phone that waits hears so.
  await pause(1600);
  before = all.pushed.length;
  const failed = await tap('setSpeed', { speed: 5 });
  await tool.say({ type: 'reply', id: failed, state: 'failed', message: 'the battle has ended' });
  assert.deepEqual(told(), [['high', 6, { id: failed, done: false }]]);
  // And one that came too late to be done at all.
  before = all.pushed.length;
  const late = await tap('setSpeed', { speed: 5 }, { createdAt: Date.now() - 120_000 });
  await pause(5);
  assert.deepEqual(told(), [['high', 6, { id: late, done: false }]]);
  assert.equal(tool.heard.filter((each) => each.name === 'setSpeed').length, 2);
  await agent.leave();
});

// MARK: - Coming and going

test('a capture that fails says why in its own words, on the phone and in the log', async () => {
  const all = await anAgent();
  const { agent, store, machine, said, phone, tap, command } = all;
  await phone(true);
  const id = await tap('startRun', { tier: 7 });
  machine.captures[0].end({ code: 1, words: "The tool could not read the game's speed." });
  await pause(20);
  assert.equal(store.at('agent/lastExit'), "The capture stopped: the tool could not read the game's speed");
  assert.equal(command(id).message, "The tool could not read the game's speed.");
  assert.ok(said.some((line) => /^! capture .*could not read the game's speed/.test(line)));
  assert.ok(all.pushed.some((each) => each.title === 'The capture stopped'));
  // Nothing is left half started: another can be asked for.
  await tap('startRun', { tier: 7 });
  assert.equal(machine.captures.length, 2);
  await agent.leave();
});

test('the capture it started is stopped with the agent, and that is no alarm', async () => {
  const all = await anAgent();
  const { agent, store, machine, said, phone, tap } = all;
  await phone(true);
  await tap('startRun', { tier: 7 });
  assert.equal(agent.startedCapture, true);
  // (One that ends by a signal has a status that would be trouble at any other time.)
  machine.captures[0].stop = () => machine.captures[0].end({ code: 130, words: 'Stopped.' });
  assert.equal(await agent.stopCapture(), true);
  assert.equal(agent.startedCapture, false);
  await pause(10);
  assert.equal(all.pushed.some((each) => each.title), false);
  assert.equal(store.at('agent/lastExit'), undefined);
  assert.ok(said.some((line) => /^ {2}capture .*The capture ended after/.test(line)));
  await agent.leave();
});

test('a capture that will not stop is not waited for for ever', async () => {
  const { agent, machine, tap } = await anAgent();
  await tap('startRun', { tier: 7 });
  machine.captures[0].stop = () => {};
  assert.equal(await agent.stopCapture(40), false);
  await agent.leave();
});

test('a capture somebody else started goes on, and that is said', async () => {
  const { agent, said, socketFile } = await anAgent();
  await aTool(socketFile, 'capture', 4242);
  assert.equal(agent.startedCapture, false);
  assert.equal(await agent.stopCapture(), true);
  await agent.leave();
  assert.ok(said.some((line) => /^! capture .*The capture goes on without the agent/.test(line)));
});

test('a capture that cannot be started at all does not end the agent', async () => {
  const { agent, machine, tap, command } = await anAgent();
  const id = await tap('startRun', { tier: 7 });
  machine.captures[0].end({ error: 'spawn ./capture ENOENT' });
  await pause(20);
  assert.match(command(id).message ?? '', /could not be started: spawn/);
  await agent.leave();
});

test('a capture whose start fails at once is said to have failed, and another can be asked for', async () => {
  const { agent, machine, store, tap, command } = await anAgent();
  machine.whyNoCapture = 'ENOSPC: no space left on device';
  const id = await tap('start', { kind: 'battle', tier: 7 });
  assert.equal(command(id).state, 'failed');
  assert.match(command(id).message ?? '', /no space left/);
  assert.equal(store.at('agent/capture'), 'none');
  machine.whyNoCapture = null;
  await tap('start', { kind: 'battle', tier: 7 });
  assert.equal(machine.captures.length, 1);
  await agent.leave();
});

test('what goes on at the phone is logged', async () => {
  const { agent, said, phone, look, leaveGraphs, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say(allRuns);
  await phone(true);
  await look({ show: show(9) });
  await look({ show: { ...show(9), seq: 4 } });
  await look({ show: show(18) });
  await look({ show: show(9), scope: 'open', run: '2026-12-01', scopeSeq: 9 });
  await leaveGraphs();
  await phone(false);
  const lines = said.filter((line) => /^ {2}phone/.test(line)).map((line) => line.slice(12));
  assert.deepEqual(lines, [
    'No phone has signed up for notifications yet',
    'Phone dk3j9 opened the app',
    'Phone dk3j9 can be sent notifications',
    'Phone dk3j9 is looking at the graph "Coins"',
    'Phone dk3j9 is looking at the graph "All runs"',
    'Phone dk3j9 is looking at the graph "Coins"',
    'Phone dk3j9 asks for the run 2026-12-01',
    'Phone dk3j9 left the graphs',
    'Phone dk3j9 left the app after 0.0s',
  ]);
  await agent.leave();
});

test('an alert is left for the phone, and said to be sent to nobody when there is none', async () => {
  const all = await anAgent();
  await all.phone(true, 'dk3j9x0a1', null);
  await all.tap('startRun', { tier: 7 });
  all.machine.captures[0].end({ code: 1, words: 'no' });
  await pause(20);
  assert.equal(all.pushed.length, 0);
  assert.ok(all.said.some((line) => /^! push .*sent to nobody/.test(line)));
  await all.phone(true);
  await all.tap('startRun', { tier: 7 });
  all.machine.captures[1].end({ code: 1, words: 'no' });
  await pause(20);
  const alert = all.pushed.find((each) => each.title)!;
  assert.deepEqual([alert.title, alert.body, alert.priority], ['The capture stopped', 'No', 'high']);
  assert.equal(typeof JSON.parse(alert.widget).at, 'number');
  assert.ok(all.said.some((line) => /^ {2}push .*sent on to 1 phone/.test(line)));
  await all.agent.leave();
});

test('an alert is cut to the lengths the database takes', async () => {
  const all = await anAgent();
  await all.phone(true);
  await all.tap('startRun', { tier: 7 });
  all.machine.captures[0].end({ code: 1, words: 'x'.repeat(5000) });
  await pause(20);
  const alert = all.pushed.find((each) => each.title)!;
  assert.equal(alert.body!.length, outboxLimits.body);
  await all.agent.leave();
});

test('messages the Cloud Function does not take are said once, and when they are taken again, with the alerts lost', async () => {
  const all = await anAgent(undefined, { pushWaitMs: 40 });
  await all.phone(true);
  // Nothing takes the outbox: the function is down. The capture's start and its end, and the alert.
  await all.tap('startRun', { tier: 7 });
  all.machine.captures[0].end({ code: 1, words: 'no' });
  await pause(100);
  const warnings = all.said.filter((line) => /^! push/.test(line));
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /billing/);
  assert.equal(all.pushed.length, 0);
  const since = all.store.at('agent/pushFailingSince');
  assert.equal(typeof since, 'number');
  // It is kept through a connection that drops and comes back.
  all.store.reach(false);
  all.store.reach(true);
  await pause(10);
  assert.equal(all.store.at('agent/pushFailingSince'), since);
  // The function takes the next one.
  await all.tap('startRun', { tier: 7 });
  assert.ok(all.pushed.length > 0);
  await all.store.remove('outbox');
  await pause(100);
  assert.equal(all.said.filter((line) => /^! push/.test(line)).length, 1);
  assert.ok(all.said.some((line) => /^ {2}push +Messages reach the phone again, after .*; this alert did not: "The capture stopped"$/.test(line)));
  assert.equal(all.store.at('agent/pushFailingSince'), undefined);
  await all.agent.leave();
});

test('a note that could not be looked at is not taken for one the Cloud Function took', async () => {
  const all = await anAgent(undefined, { pushWaitMs: 40 });
  await all.phone(true);
  await all.tap('startRun', { tier: 7 });
  await pause(100);
  const since = all.store.at('agent/pushFailingSince');
  assert.equal(typeof since, 'number');
  // The outbox cannot be read (the line is bad): what became of the next note is not known.
  all.store.failReads.add('outbox');
  all.machine.captures[0].end({ code: 1, words: 'no' });
  await pause(100);
  assert.equal(all.store.at('agent/pushFailingSince'), since);
  assert.equal(all.said.some((line) => /reach the phone again/.test(line)), false);
  await all.agent.leave();
});

test('with no phone left to send to, the messages are no longer said to be failing', async () => {
  const all = await anAgent(undefined, { pushWaitMs: 40 });
  await all.phone(true);
  await all.tap('startRun', { tier: 7 });
  await pause(100);
  assert.equal(typeof all.store.at('agent/pushFailingSince'), 'number');
  // The phone signs out of notifications: there is nothing left to fail.
  await all.phone(true, 'dk3j9x0a1', null);
  assert.equal(all.store.at('agent/pushFailingSince'), undefined);
  // And a phone that signs up again starts afresh.
  await all.phone(true);
  all.machine.captures[0].end({ code: 1, words: 'no' });
  await pause(100);
  assert.equal(typeof all.store.at('agent/pushFailingSince'), 'number');
  await all.agent.leave();
});

test('a note left in the outbox while the database was away is taken back when it is back', async () => {
  const all = await anAgent(undefined, { pushWaitMs: 40 });
  await all.phone(true);
  await all.tap('startRun', { tier: 7 });
  // The line drops before the note can be taken back.
  all.store.reach(false);
  await pause(100);
  assert.ok(all.pushed.length > 0);
  all.store.reach(true);
  await pause(20);
  assert.equal(all.pushed.length, 0);
  await all.agent.leave();
});

test('a Mac leaves an account that another is at work for, and does not say the other has gone', async () => {
  const { agent, store, elsewhere } = await anAgent(({ store }) => { void store.set('agent', { online: true, machine: 'another', host: 'studio.local', lastSeen: Date.now() }); void store.set('commands/theirs', { type: 'endBattle', state: 'running', createdAt: Date.now(), device: 'd' }); });
  await pause(5);
  assert.deepEqual(elsewhere, ['studio.local']);
  // Nor does it touch what the other has in hand.
  assert.equal(store.at('commands/theirs/state'), 'running');
  await agent.leave();
  assert.equal(store.at('agent/online'), true);
  assert.equal(store.at('agent/machine'), 'another');
});

test('a Mac that comes back to find another at work does not say the other has gone', async () => {
  const { agent, store, elsewhere } = await anAgent();
  store.reach(false);
  await store.set('agent', { online: true, machine: 'another', host: 'studio.local', lastSeen: Date.now() });
  store.reach(true);
  await pause(5);
  assert.deepEqual(elsewhere, ['studio.local']);
  // (What main.ts does of it: the phone link is turned off.)
  await agent.dropCloud();
  assert.equal(store.at('agent/online'), true);
  assert.equal(store.at('agent/machine'), 'another');
  await agent.leave();
});

test('while the database is away the run is not written, and is when it is back as it then stands', async () => {
  const { agent, store, said, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  store.reach(false);
  const before = store.writes.length;
  for (let wave = 321; wave < 340; wave++) await tool.say({ type: 'remoteStatus', status: { ...status, wave } });
  assert.equal(store.writes.slice(before).filter((path) => path === 'status' || path === 'widget').length, 0);
  store.reach(true);
  await pause(10);
  assert.equal(store.at('status/wave'), 339);
  assert.ok(said.some((line) => /^! database .*The connection is lost/.test(line)));
  assert.ok(said.some((line) => /database {2}Connected again after/.test(line)));
  await agent.leave();
});

test("the widgets' figures due while the database is away are sent when it is back", async () => {
  const all = await anAgent();
  const { agent, store, socketFile } = all;
  await all.phone(true);
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  store.reach(false);
  const before = all.pushed.length;
  await tool.say({ type: 'remoteStatus', status: { ...status, state: 'stopped' } });
  await tool.gone();
  assert.equal(all.pushed.length, before);
  store.reach(true);
  await pause(10);
  assert.ok(all.pushed.length > before, 'nothing was sent of the run having stopped');
  await agent.leave();
});

test('a capture that goes leaves the past runs open to a dashboard still looking', async () => {
  const { agent, machine, said, socketFile } = await anAgent(() => {}, { terminal: { watched: true, shown: () => {}, frame: () => {} } });
  const capture = await aTool(socketFile, 'capture', 7);
  const before = machine.viewers.length;
  await capture.gone();
  // (Stop tool, from the Mac app: until now a run clicked in its strip opened nothing.)
  assert.equal(machine.viewers.length, before + 1);
  assert.ok(said.some((line) => /Starting a viewer of the past runs/.test(line)));
  await agent.leave();
});

test("a battle's course and its health by the wave are kept for the Mac app, and left out of what the phones are sent", async () => {
  const { agent, store, machine } = await anAgent();
  machine.runs = [runOf('2026-12-08T00-00-00', { cardPreset: 'Farm', course: [[1, 0, 2], [50, 5e6, 100], [62, 6e6, 124]], health: [[49, 100, 1600, 90]] })];
  assert.equal(await agent.refreshHistory(), null);
  const local = (agent as unknown as { local: { get(path: string): unknown } }).local;
  assert.deepEqual(local.get('history/2026-12-08T00-00-00/battles/0/course'), [[1, 0, 2], [50, 5e6, 100], [62, 6e6, 124]]);
  assert.equal(store.at('history/2026-12-08T00-00-00/battles/0/course'), undefined);
  assert.deepEqual(local.get('history/2026-12-08T00-00-00/battles/0/health'), [[49, 100, 1600, 90]]);
  assert.equal(store.at('history/2026-12-08T00-00-00/battles/0/health'), undefined);
  // (The card preset is a word: the phones have it too.)
  assert.equal(store.at('history/2026-12-08T00-00-00/battles/0/cardPreset'), 'Farm');
  await agent.leave();
});

test('the Mac app has every run there is, and the phones the newest two hundred', async () => {
  const { agent, store, machine } = await anAgent();
  // 205 runs, the oldest first, a minute apart.
  const name = (index: number) => `2026-11-01T${String(Math.floor(index / 60)).padStart(2, '0')}-${String(index % 60).padStart(2, '0')}-00`;
  machine.runs = Array.from({ length: 205 }, (_, index) => runOf(name(index)));
  assert.equal(await agent.refreshHistory(), null);
  const local = (agent as unknown as { local: { get(path: string): unknown } }).local;
  assert.equal(Object.keys(local.get('history') as object).length, 205);
  assert.equal(Object.keys(store.at('history') as object).length, 200);
  // The oldest five are the Mac's alone.
  assert.equal(store.at(`history/${name(4)}`), undefined);
  assert.equal(store.at(`history/${name(5)}/id`), name(5));
  assert.equal((local.get(`history/${name(0)}`) as { id: string }).id, name(0));
  await agent.leave();
});

test('a capture that stops answering is said once, and one the agent started is stopped and started again', async () => {
  // (The times of the watch, made short: silent after 80 ms, started again after 150 ms of it.)
  const stallTimes = { silentMs: 80, stuckMs: 400, restartMs: 150, stopMs: 60, everyMs: 20 };
  const all = await anAgent(() => {}, { stallTimes });
  const { agent, machine, said, socketFile, tap } = all;
  // (What is left for the phones is read afresh each time: `all.pushed`.)
  const alerts = (title: RegExp) => all.pushed.filter((note) => title.test(note.title ?? '')).length;
  await all.phone(true);
  await tap('start', { kind: 'battle', tier: 7, when: 'now', on: true });
  assert.equal(machine.captures.length, 1);
  const tool = await aTool(socketFile, 'capture', 77);
  await tool.say({ type: 'remoteStatus', status });
  // It beats, and is watched from its first heartbeat; while they come nothing is said.
  for (let beats = 0; beats < 4; beats += 1) await tool.say({ type: 'beat', loopAge: 0.2 });
  assert.ok(!said.some((line) => /stopped answering/.test(line)));
  // The heartbeat stops (the tool has hung: it does not hear a stop either).
  machine.captures[0].deaf = true;
  await pause(140);
  assert.equal(said.filter((line) => /The capture has stopped answering: nothing has been heard/.test(line)).length, 1);
  assert.equal(alerts(/stopped answering/), 1);
  // Still silent: it is asked to stop, does not, is ended, and a capture is started in its place,
  // told that it is a start again so that it does not end the battle it finds for the one asked for.
  await pause(400);
  assert.ok(machine.captures[0].stopped && machine.captures[0].killed);
  assert.equal(machine.captures.length, 2);
  assert.deepEqual(machine.captures[1].args, machine.captures[0].args);
  assert.deepEqual(machine.captures[1].again, { starts: 1, reason: 'stalled' });
  // The alert was the one: the stop it made itself is not "the capture stopped".
  assert.equal(alerts(/The capture stopped/), 0);
  assert.equal(alerts(/stopped answering/), 1);
  await tool.gone();
  await agent.leave();
});

test('a Mac that slept does not say the capture has stopped answering', async () => {
  const stallTimes = { silentMs: 200, stuckMs: 2000, restartMs: 5000, stopMs: 60, everyMs: 20 };
  const { agent, said, socketFile } = await anAgent(() => {}, { stallTimes });
  const tool = await aTool(socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  await tool.say({ type: 'beat', loopAge: 0.2 });
  // Asleep, the agent looks at nothing either: this process held still is the same to it.
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 400);
  await pause(60);
  assert.ok(!said.some((line) => /stopped answering/.test(line)));
  // From there it is watched as before.
  await pause(400);
  assert.ok(said.some((line) => /stopped answering/.test(line)));
  await tool.gone();
  await agent.leave();
});

test('a capture started in a terminal that stops answering is said, and left to its player', async () => {
  const stallTimes = { silentMs: 150, stuckMs: 400, restartMs: 100, stopMs: 60, everyMs: 20 };
  const { agent, machine, said, socketFile } = await anAgent(() => {}, { stallTimes });
  const tool = await aTool(socketFile, 'capture', 78);
  await tool.say({ type: 'remoteStatus', status });
  await tool.say({ type: 'beat', loopAge: 0.2 });
  await pause(400);
  assert.equal(said.filter((line) => /The capture has stopped answering: /.test(line)).length, 1);
  assert.equal(machine.captures.length, 0);
  // It answers again: said, and watched afresh.
  await tool.say({ type: 'beat', loopAge: 0.2 });
  await pause(40);
  assert.ok(said.some((line) => /The capture answers again/.test(line)));
  // A tool that never beats (an older one) is never said to have stopped.
  await tool.gone();
  const old = await aTool(socketFile, 'capture', 79);
  await old.say({ type: 'remoteStatus', status });
  await pause(300);
  assert.equal(said.filter((line) => /The capture has stopped answering: /.test(line)).length, 1);
  await old.gone();
  await agent.leave();
});

// MARK: - A Mac that sleeps, or is gone

test('a sleep of the Mac is told to the phones once, however often it wakes for a moment inside it', async () => {
  const all = await anAgent();
  const { agent, socketFile } = all;
  await all.phone(true);
  const tool = await aTool(socketFile, 'capture');
  const minute = 60_000, began = Date.now();
  const slept = (at: number, minutes: number) => tool.say({ type: 'event', event: { at, kind: 'slept', title: `The Mac slept for ${minutes}m`, tier: 7, wave: 895, seconds: minutes * 60 } });
  const titles = () => all.pushed.filter((each) => each.title).map((each) => [each.title, each.body]);
  await slept(began, 17);
  // It woke for a minute, and slept on: the same sleep.
  await slept(began + 54 * minute, 53);
  assert.deepEqual(titles(), [['The Mac went to sleep', 'The Mac slept for 17m']]);
  // Awake for hours, and asleep again: another.
  await slept(began + 400 * minute, 30);
  assert.equal(titles().length, 2);
  await tool.gone();
  await agent.leave();
});

test('the database is left word that the line was lost, and an agent that is stopped says that it was', async () => {
  const { agent, store } = await anAgent();
  assert.deepEqual(store.away.at(-1), { path: 'agent', value: { online: false, away: 'lost', lastSeen: store.stamp } });
  assert.equal(store.at('agent/quit'), undefined);
  // The line drops and is back: the word is gone with what the agent writes of itself again.
  await store.update('agent', { online: false, away: 'lost' });
  store.reach(false);
  store.reach(true);
  await pause(10);
  assert.equal(store.at('agent/away'), undefined);
  assert.equal(store.at('agent/online'), true);
  await agent.leave();
  assert.equal(store.at('agent/quit'), true);
  assert.equal(store.at('agent/online'), false);
});

test('what the Mac runs on is told with how the agent stands', async () => {
  const { agent, store } = await anAgent(({ machine }) => { machine.powered = { onBattery: true, charge: 58 }; });
  assert.deepEqual(store.at('agent/power'), { onBattery: true, charge: 58 });
  await agent.leave();
});

test('a lab that is done is told with what its slot does now, and one swapped by the player is not', async () => {
  const minute = 60_000, at = Date.now();
  const labs = (exportedAt: number, ...slots: Array<[string, number, number] | null>) => ({ exportedAt, labs: slots.map((each, index) => (each ? { slot: index + 1, name: each[0], level: each[1], endsAt: each[2] } : { slot: index + 1 })) });
  const all = await anAgent(({ machine }) => {
    machine.accounts = [
      labs(at, ['Damage', 5, at + 20 * minute], ['Health', 9, at + 5 * minute], ['Coins', 3, at + 900 * minute]),
      labs(at + 21 * minute, ['Damage', 6, at + 600 * minute], null, ['Game Speed', 7, at + 60 * minute]),
    ];
  });
  await all.phone(true);
  const tool = await aTool(all.socketFile, 'capture');
  await tool.say({ type: 'event', event: { at, kind: 'battleEnded', title: 'The battle ended at wave 3000' } });
  const told = all.pushed.filter((each) => /lab/.test(each.title ?? '')).map((each) => [each.title, each.body]);
  assert.deepEqual(told, [
    ['A lab is done', 'Damage 5 is done. Slot 1 goes on with Damage 6.'],
    ['A lab is done', 'Health 9 is done. Slot 2 stands idle.'],
  ]);
  assert.equal((all.store.at('catalog/account') as { exportedAt: number }).exportedAt, at + 21 * minute);
  // The same export again is nothing new; the idle slot was told of.
  await tool.say({ type: 'event', event: { at: at + 1, kind: 'battleEnded', title: 'The battle ended at wave 10' } });
  assert.equal(all.pushed.filter((each) => /lab/.test(each.title ?? '')).length, 2);
  await tool.gone();
  await all.agent.leave();
});

test('an idle lab slot an agent before this one told of is not told again as the agent starts', async () => {
  const at = Date.now();
  const account = { exportedAt: at, labs: [{ slot: 1, name: 'Damage', level: 5, endsAt: at + 3_600_000 }, { slot: 2 }] };
  let kept: unknown = null;
  const told = (from: unknown) => ({ read: () => from, write: (value: unknown) => { kept = value; } });
  // The first agent has nothing kept: the slot is news, and what it read is kept.
  const first = await anAgent(({ machine }) => { machine.accounts = [account]; }, { accountTold: told(null) });
  await pause(30);
  // (Read as the agent starts, before a phone is there to be told: the log has it.)
  const idle = (all: typeof first) => all.said.filter((line) => /Lab slot 2 has nothing in it/.test(line)).length;
  assert.equal(idle(first), 1);
  assert.deepEqual((kept as { labs: unknown }).labs, account.labs);
  await first.agent.leave();
  // The agent after it reads the same slots. (Until 2026-12-27 each start told of the slot again.)
  const second = await anAgent(({ machine }) => { machine.accounts = [{ ...account, exportedAt: at + 1 }]; }, { accountTold: told(kept) });
  await pause(30);
  assert.equal(idle(second), 0);
  await second.agent.leave();
});

test('a capture the agent did not start is waited for when its tool goes, and has what was switched in it put back', async () => {
  const all = await anAgent(() => {}, { adoptedGoneMs: 150 });
  await all.phone(true);
  const stopped = () => all.pushed.filter((each) => each.title === 'The capture stopped').length;
  // One started in a terminal, or one that outlived the agent before this.
  const tool = await aTool(all.socketFile, 'capture', 1);
  await all.tap('setCollect', { what: 'demon', on: false });
  await tool.gone();
  await pause(40);
  // ./capture starts its tool again within the wait: nothing is said, and Demon Mode is switched off in it again.
  // (Until 2026-12-27 "The capture stopped" was told at each such start, and nothing was put back.)
  assert.equal(stopped(), 0);
  const again = await aTool(all.socketFile, 'capture', 2);
  await pause(200);
  assert.equal(stopped(), 0);
  assert.deepEqual(again.heard.filter((each) => each.name === 'setCollect').map((each) => each.args), [{ what: 'demon', on: false }]);
  // Gone and not back: it has stopped, and what was switched in it is another capture's no longer.
  await again.gone();
  await pause(250);
  assert.equal(stopped(), 1);
  const other = await aTool(all.socketFile, 'capture', 3);
  assert.deepEqual(other.heard.filter((each) => each.name === 'setCollect'), []);
  await all.agent.leave();
});

test('a tower that stands idle is told once, and is over with a capture', async () => {
  const idle = { found: true, refused: false, cardPresets: ['Farm'], ageSeconds: 1, roundActive: false };
  const all = await anAgent(({ machine }) => { machine.exported = { ...idle, roundActive: true }; }, { idleTimes: { afterMs: 1000, freshMs: 600_000 } });
  await all.phone(true);
  const told = () => all.pushed.filter((each) => /idle/.test(each.title ?? '')).length;
  const look = async (exported: object) => { all.machine.exported = { ...idle, ...exported }; all.agent.toolBuilt(); await pause(10); };
  // A battle is on; then none, for under the second asked; and an export ten minutes old says nothing.
  await look({ roundActive: true });
  await look({ ageSeconds: 0 });
  await look({ ageSeconds: 4000 });
  assert.equal(told(), 0);
  assert.equal(all.store.at('agent/idleSince'), undefined);
  await look({ ageSeconds: 2 });
  assert.equal(told(), 1);
  const since = all.store.at('agent/idleSince') as number;
  assert.ok(Math.abs(Date.now() - 2000 - since) < 500);
  assert.match(all.pushed.find((each) => /idle/.test(each.title ?? ''))!.body!, /^No battle has been on since .+, and no capture is running$/);
  await look({ ageSeconds: 3 });
  assert.equal(told(), 1);
  // A capture comes: the tower is not idle, whatever the last export said.
  const tool = await aTool(all.socketFile, 'capture');
  assert.equal(all.store.at('agent/idleSince'), undefined);
  await tool.gone();
  await look({ ageSeconds: 2 });
  assert.equal(told(), 2);
  await all.agent.leave();
});

test('the lab speed-ups about to end are told in one message', async () => {
  const minute = 60_000, at = Date.now();
  const all = await anAgent(({ machine }) => {
    machine.accounts = [
      { exportedAt: at, labs: [{ slot: 1, name: 'Damage', level: 5, endsAt: at + 900 * minute, boost: 2, boostEndsAt: at + 300 * minute }] },
      { exportedAt: at + 1, labs: [{ slot: 1, name: 'Damage', level: 5, endsAt: at + 900 * minute, boost: 2, boostEndsAt: at + 50 * minute }, { slot: 2, name: 'Health', level: 9, boost: 3, boostEndsAt: at + 400 * minute }] },
    ];
  });
  await all.phone(true);
  const told = () => all.pushed.filter((each) => /speed-up/.test(each.title ?? ''));
  assert.equal(told().length, 0);
  const tool = await aTool(all.socketFile, 'capture');
  await tool.say({ type: 'event', event: { at, kind: 'battleEnded', title: 'The battle ended at wave 3000' } });
  await tool.say({ type: 'event', event: { at: at + 1, kind: 'battleEnded', title: 'The battle ended at wave 10' } });
  assert.deepEqual(told().map((each) => each.title), ['Lab speed-ups end soon']);
  assert.match(told()[0].body!, /^The x2 on Damage ends at .+, the x3 on Health at .+$/);
  await tool.gone();
  await all.agent.leave();
});

test('an open tournament is told to the phones once, though the agent is started again', async (context) => {
  const at = Date.parse('2026-12-19T01:00:00.000Z');
  context.mock.timers.enable({ apis: ['Date'], now: at });
  let kept: unknown = null;
  const told = { read: () => kept, write: (value: unknown) => { kept = value; } };
  const prepare = ({ machine }: { machine: FakeMachine }) => {
    machine.exported = { found: true, refused: false, cardPresets: [], tournament: { league: 'Platinum', joined: false }, tournamentEntry: true };
    machine.accounts = [{ exportedAt: at - 60_000 }];
  };
  const titles = (all: { pushed: OutboxNote[] }) => all.pushed.filter((each) => /tournament/.test(each.title ?? '')).map((each) => each.title);
  const local = new LocalStore();
  void local.update('catalog', { tournament: { league: 'Platinum', joined: false }, tournamentEntry: true });
  const first = await anAgent((parts) => { prepare(parts); void parts.store.set('devices/dk3j9x0a1', { online: true, token: 'token' }); }, { told, local });
  await pause(20);
  assert.deepEqual(titles(first), ['A tournament is open']);
  assert.equal((local.get('mac/agent') as { tournamentNews?: { title: string } }).tournamentNews?.title, 'A tournament is open');
  await first.agent.leave();
  const again = await anAgent((parts) => { prepare(parts); void parts.store.set('devices/dk3j9x0a1', { online: true, token: 'token' }); }, { told, local });
  await pause(20);
  assert.deepEqual(titles(again), []);
  await again.agent.leave();
});

test('the coins and cells in hand stay on this Mac, by either way the account goes to the database', async () => {
  const account = (exportedAt: number) => ({ exportedAt, coinsPerDay: 5, balances: { coins: 99, cells: 7 } });
  const at = Date.now(), local = new LocalStore();
  const all = await anAgent(({ machine }) => { machine.accounts = [account(at), account(at + 1)]; }, { local });
  await pause(10);
  const kept = () => local.get('catalog/account') as { balances?: object; coinsPerDay?: number };
  // As it is read.
  assert.deepEqual(kept().balances, { coins: 99, cells: 7 });
  assert.equal(all.store.at('catalog/account/coinsPerDay'), 5);
  assert.equal(all.store.at('catalog/account/balances'), undefined);
  // And as the phone link comes on, when the catalog this Mac holds is said whole.
  await all.agent.dropCloud();
  const other = new FakeStore();
  await all.agent.useCloud(other);
  await pause(20);
  assert.equal(other.at('catalog/account/coinsPerDay'), 5);
  assert.equal(other.at('catalog/account/balances'), undefined);
  assert.deepEqual(kept().balances, { coins: 99, cells: 7 });
  await all.agent.leave();
});

test('what was raised between the battles, and what each was played with, is read as the agent starts and as a battle ends, and stays on this Mac', async () => {
  const local = new LocalStore();
  const raised = [{ at: 1, changes: [{ kind: 'lab' as const, what: 'Labs Speed', from: 56, to: 57 }] }];
  const played = [{ folder: '2026-12-08T00-00-00', at: 1, set: { 'card/Cells': 7 } }];
  const all = await anAgent(({ machine }) => { machine.raised = raised; machine.played = played; }, { local });
  await pause(10);
  assert.equal(all.machine.changesAsks, 1);
  assert.deepEqual(local.get('mac/changes'), raised);
  assert.equal(all.machine.buildsAsks, 1);
  assert.deepEqual(local.get('mac/builds'), played);
  assert.equal(all.store.writes.some((each) => /changes|builds/.test(each)), false);
  const tool = await aTool(all.socketFile, 'capture');
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'battleEnded', title: 'The battle ended at wave 3000' } });
  assert.equal(all.machine.changesAsks, 2);
  await pause(5);
  assert.equal(all.machine.buildsAsks, 2);
  await tool.gone();
  await all.agent.leave();
});

test('a battle\'s causes are read from its own run\'s folders and time, once until it has gone on, and only of a battle the agent knows', async () => {
  const minute = 60_000, began = Date.now() - 300 * minute;
  const battle = (id: number, from: number, to: number, more: object = {}) => ({ id, tier: 7, firstWave: 1, lastWave: 100 * id, rows: 1, skipped: 0, began: began + from * minute, lastAt: began + to * minute, gems: 0, upgradeLevels: 0, upgradeCost: 0, ...more });
  const run = { id: '2026-12-20T19-23-26', folders: ['2026-12-20T19-23-26', '2026-12-20T23-28-52'], started: began, lastAt: began + 200 * minute, battles: [battle(1, 0, 90, { endedAt: 104 }), battle(2, 95, 200)], restarts: 1, live: false };
  const all = await anAgent(({ machine }) => { machine.runs = [run]; });
  await pause(10);
  const { agent, machine } = all;
  assert.equal((await agent.causes(run.id, 1)).battle, 1);
  await agent.causes(run.id, 1);
  assert.equal(machine.causesAsked.length, 1);
  assert.deepEqual(machine.causesAsked[0], { run: run.id, battle: 1, folders: run.folders, began, lastAt: began + 90 * minute, from: began - 15 * minute, to: began + 95 * minute, lastWave: 104, tier: 7 });
  // The second is from the first's last row on, and past its own by what an end takes.
  await agent.causes(run.id, 2);
  assert.deepEqual([machine.causesAsked[1].from, machine.causesAsked[1].to], [began + 90 * minute, began + 205 * minute]);
  await assert.rejects(agent.causes(run.id, 3), /not among the runs/);
  await assert.rejects(agent.causes('../../secrets', 1), /not among the runs/);
  assert.equal(machine.causesAsked.length, 2);
  await agent.leave();
  // One that failed is asked again.
  const other = await anAgent(({ machine: its }) => { its.runs = [run]; its.whyNoCauses = 'no such folder'; });
  await pause(10);
  await assert.rejects(other.agent.causes(run.id, 1), /no such folder/);
  other.machine.whyNoCauses = null;
  assert.equal((await other.agent.causes(run.id, 1)).run, run.id);
  await other.agent.leave();
});

test('the battle in hand is read up to now, and again a minute on', async () => {
  const began = Date.now() - 60 * 60_000;
  const run = { id: '2026-12-09T19-42-43', folders: ['2026-12-09T19-42-43'], started: began, lastAt: began + 60_000, battles: [{ id: 1, tier: 7, firstWave: 1, lastWave: 12, rows: 1, skipped: 0, began, lastAt: began + 60_000, gems: 0, upgradeLevels: 0, upgradeCost: 0 }], restarts: 0, live: false };
  const all = await anAgent(({ machine }) => { machine.runs = [run]; });
  const tool = await aTool(all.socketFile, 'capture');
  await tool.say({ type: 'remoteStatus', status });
  await all.agent.causes(run.id, 1);
  const asked = all.machine.causesAsked[0];
  assert.ok(asked.to > Date.now() - 5000 && asked.lastWave > 10_000);
  await tool.gone();
  await all.agent.leave();
});
