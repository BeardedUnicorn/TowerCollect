import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { CommandArgs, ToTool } from '@towercollect/protocol';
import { alertWanted, everyAlert, goalStanding, goalForPhones, queueBehindStart, queueWords, type PlansSaid } from '@towercollect/protocol/plans';
import { setupAsked } from '../src/rules.ts';
import { aTool, anAgent, pause, status } from './fakes.ts';

type Tool = Awaited<ReturnType<typeof aTool>>;
type Cmd = ToTool & { name: string; id?: string; args?: CommandArgs };

/// A tool that answers what it is asked, as `how` says (done, unless it says why not), and keeps what it was asked.
function answering(tool: Tool, how: (name: string, args: Record<string, unknown>) => string | null = () => null) {
  let at = 0;
  const work = (async () => {
    for (;;) {
      await pause(2);
      if (tool.closed) return;
      for (; at < tool.heard.length; at += 1) {
        const each = tool.heard[at] as Cmd;
        if (each.type !== 'cmd' || !each.id) continue;
        const why = how(each.name, (each.args ?? {}) as Record<string, unknown>);
        void tool.say({ type: 'reply', id: each.id, state: why === null ? 'done' : 'failed', message: why ?? 'as asked' });
      }
    }
  })();
  void work;
}
const asked = (tool: Tool, name: string) => tool.heard.filter((each): each is Cmd => each.type === 'cmd' && each.name === name).map((each) => each.args);
const plans = (store: { at(path: string): unknown }) => (store.at('agent/plans') ?? {}) as PlansSaid;
const running = (more: object = {}) => ({ type: 'remoteStatus', status: { ...status, cardPreset: 'Farm', workshopPreset: 'Farm', ...more } });
const started = (by: string) => ({ type: 'event', event: { at: Date.now(), kind: 'battleStarted', title: `A battle was started (${by})` } });
const tier = (id: string, of: number, more: object = {}) => ({ setup: { id, name: '', start: { kind: 'battle' as const, tier: of, ...more } } });
const kept = (value: unknown = null) => { const box = { value }; return { box, plans: { read: () => box.value, write: (next: unknown) => { box.value = JSON.parse(JSON.stringify(next)); } } }; };

// MARK: - Setups

test('a setup is kept over a start of the agent, and is held to what a start is held to', async () => {
  const { box, plans: keep } = kept();
  const first = await anAgent(undefined, { plans: keep });
  await first.tap('saveSetup', { setup: { id: 's1', name: 'Night farm', start: { kind: 'battle', tier: 7, cards: 'Farm', speed: 5, on: true } } });
  const wrong = await first.tap('saveSetup', { setup: { id: 's2', name: 'No tier', start: { kind: 'battle' } } });
  assert.match(first.command(wrong).message ?? '', /a tier from 1 to 99/);
  await first.agent.leave();
  assert.deepEqual((box.value as { setups: unknown }).setups, [{ id: 's1', name: 'Night farm', start: { kind: 'battle', tier: 7, cards: 'Farm', speed: 5, on: true } }]);
  const second = await anAgent(undefined, { plans: keep });
  await pause(10);
  assert.equal(plans(second.store).setups?.[0].name, 'Night farm');
  await second.tap('removeSetup', { id: 's1' });
  assert.equal(plans(second.store).setups, undefined);
  await second.agent.leave();
});

test('of a setup that is sent only what is known of one is kept', () => {
  assert.deepEqual(setupAsked({ id: 'a', name: '  Push ', start: { kind: 'tournament', ticketGems: 50, tier: 9, shell: 'rm' } }), { id: 'a', name: 'Push', start: { kind: 'tournament', ticketGems: 50 } });
  assert.match(setupAsked({ id: 'a', name: 'x', start: { kind: 'inHand' } }) as string, /A setup is of a battle/);
  assert.match(setupAsked({ id: '../a', name: 'x', start: { kind: 'battle', tier: 1 } }) as string, /no id/);
});

test('with no capture the presets of a start are set in the game first, and then it is started', async () => {
  const { agent, machine, tap, command } = await anAgent();
  const id = await tap('start', { kind: 'battle', tier: 9, cards: 'Push', workshop: 'Dissonant' });
  await pause(10);
  assert.deepEqual(machine.switches, ['cards Push', 'workshop Dissonant']);
  assert.equal(machine.captures.length, 1);
  assert.equal(command(id).state, 'running');
  // The capture is told what was set for it, and when: the export it reads is from before, for up to five minutes.
  const set = (machine.captures[0] as unknown as { set: { cards?: string; workshop?: string; at: number } | null }).set;
  assert.deepEqual([set?.cards, set?.workshop], ['Push', 'Dissonant']);
  assert.ok(set !== null && Date.now() - set.at < 5000);
  await agent.leave();
});

test('a start whose preset is refused starts nothing, and says why', async () => {
  const { agent, machine, store, tap, command } = await anAgent(({ machine: each }) => { each.refuses = { Dissonant: 'the preset costs more coins than there are' }; });
  const id = await tap('start', { kind: 'battle', tier: 9, workshop: 'Dissonant' });
  await pause(10);
  assert.equal(machine.captures.length, 0);
  assert.match(command(id).message ?? '', /Nothing was started: the Workshop preset Dissonant could not be set\. The preset costs more coins/);
  assert.equal((store.at('agent') as { capture: string }).capture, 'none');
  await agent.leave();
});

test('a start the capture in hand takes has its presets asked for first, and is not asked for when one is refused', async () => {
  const { agent, tap, command, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say(running());
  answering(tool, (name, args) => (name === 'setWorkshopPreset' && args.name === 'Gone' ? 'there is no such preset' : null));
  await tap('start', { kind: 'battle', tier: 9, cards: 'Push' });
  await pause(80);
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }]);
  assert.equal(asked(tool, 'start').length, 1);
  const id = await tap('start', { kind: 'battle', tier: 9, cards: 'Push', workshop: 'Gone' });
  await pause(200);
  assert.equal(command(id).state, 'failed');
  assert.equal(asked(tool, 'start').length, 1);
  // The cards it had asked for are asked back.
  assert.deepEqual(asked(tool, 'setCardPreset').at(-1), { name: 'Farm' });
  await agent.leave();
});

test('a start the capture in hand refuses has its presets asked back to what stood for the next battle', async () => {
  const { agent, tap, command, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say(running({ workshopPresetNext: 'Push' }));
  answering(tool, (name) => (name === 'start' ? 'The current battle is a tournament\'s' : null));
  const id = await tap('start', { kind: 'battle', tier: 9, when: 'now', cards: 'Push', workshop: 'Dissonant' });
  await pause(200);
  assert.equal(command(id).state, 'failed');
  // The cards go back to the ones in use, the Workshop to the one a battle of the queue had asked for.
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }, { name: 'Farm' }]);
  assert.deepEqual(asked(tool, 'setWorkshopPreset'), [{ name: 'Dissonant' }, { name: 'Push' }]);
  await agent.leave();
});

test('a start the capture in hand takes leaves the presets it asked for', async () => {
  const { agent, tap, command, socketFile } = await anAgent();
  const tool = await aTool(socketFile, 'capture');
  await tool.say(running());
  answering(tool);
  const id = await tap('start', { kind: 'battle', tier: 9, when: 'now', cards: 'Push' });
  await pause(200);
  assert.equal(command(id).state, 'done');
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }]);
  await agent.leave();
});

// MARK: - The queue

test('a battle the tool says began on another tier leaves the entry in the queue, which stands still and says why', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  await tool.say(running());
  answering(tool);
  await tap('queueAdd', tier('a', 9));
  await pause(80);
  assert.equal(plans(store).queue?.next, 'a');
  const began = (on: number) => ({ type: 'event', event: { at: Date.now(), kind: 'battleStarted', title: 'A battle was started by BATTLE', by: 'BATTLE', tier: on } });
  await tool.say(began(8));
  await pause(40);
  assert.deepEqual(plans(store).queue?.entries.map((each) => each.id), ['a']);
  assert.match(plans(store).queue?.waiting ?? '', /Tier 9 was asked for, and the battle began on Tier 8/);
  await agent.leave();
});

test('a battle that began on the entry\'s tier, or says none, takes the entry', async () => {
  for (const said of [{ tier: 9 }, {}]) {
    const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
    const tool = await aTool(socketFile, 'capture');
    await tool.say(running());
    answering(tool);
    await tap('queueAdd', tier('a', 9));
    await pause(80);
    await tool.say({ type: 'event', event: { at: Date.now(), kind: 'battleStarted', title: 'A battle was started by BATTLE', by: 'BATTLE', ...said } });
    await pause(40);
    assert.equal(plans(store).queue ?? null, null);
    await agent.leave();
  }
});

test('a Dissonant run of the queue is handed over with the wave it is ended at', async () => {
  const { agent, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', { setup: { id: 'a', name: '', start: { kind: 'dissonant', tier: 6, dissonant: 'attack', endWave: 5000 } } });
  await pause(120);
  assert.deepEqual(asked(tool, 'start'), [{ kind: 'dissonant', when: 'next', tier: 6, dissonant: 'attack', endWave: 5000, upgrades: 'auto' }]);
  await agent.leave();
});

test('an entry of the queue never ends a battle: each is asked for after the one in hand, and the next once it has started', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9, { cards: 'Push', upgrades: 'Push', on: true }));
  await tap('queueAdd', tier('b', 3));
  await pause(120);
  // Its upgrade preset goes with it, for the perks the tool sets before the battle begins.
  assert.deepEqual(asked(tool, 'start'), [{ kind: 'battle', when: 'next', tier: 9, upgrades: 'Push' }]);
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }]);
  // What it buys is not changed under the battle in hand.
  assert.deepEqual(asked(tool, 'setUpgradePreset'), []);
  assert.equal(plans(store).queue?.next, 'a');
  await tool.say(started('BATTLE'));
  assert.deepEqual(asked(tool, 'setUpgradePreset'), [{ name: 'Push' }]);
  await tool.say(running({ battle: 2, tier: 9, wave: 1 }));
  await pause(60);
  // One that names none is on the card preset's own, said so: the entry before it named Push.
  assert.deepEqual(asked(tool, 'start').at(-1), { kind: 'battle', when: 'next', tier: 3, upgrades: 'auto' });
  assert.ok(asked(tool, 'start').every((args) => args?.when === 'next'));
  await tool.say(started('BATTLE'));
  assert.equal(plans(store).queue, undefined);
  await agent.leave();
});

test('a tournament in the queue is entered with the free ticket alone, and one not entered makes the queue wait', async () => {
  const { agent, store, tap, socketFile, pushed, phone } = await anAgent(undefined, { queueSettleMs: 0 });
  await phone(false);
  void pushed;
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', { setup: { id: 't', name: '', start: { kind: 'tournament', ticketGems: 100 } } });
  await pause(60);
  assert.deepEqual(asked(tool, 'start'), [{ kind: 'tournament', when: 'next' }]);
  // Held back for the battery, the tool keeps it for the next battle's end.
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'tournamentHeld', title: 'The tournament waits' } });
  await tool.say(started('RETRY'));
  assert.equal(plans(store).queue?.next, 't');
  await tool.say(started('BATTLE'));
  assert.equal(plans(store).queue?.waiting, 'The tournament was not entered');
  await agent.leave();
});

test('the queue waits for Continue after the capture has ended, and Continue starts one with its first battle', async () => {
  const { agent, store, machine, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  await tap('queueAdd', tier('a', 9, { on: true }));
  assert.equal(plans(store).queue?.waiting, 'no capture is running');
  assert.equal(machine.captures.length, 0);
  await tap('queueGo');
  assert.deepEqual(machine.captures[0].args.slice(3), ['--auto-start', '--tier', '9']);
  assert.equal(plans(store).queue?.next, 'a');
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  // (It reaches the game, and so Continue has its answer: a capture that ends before that was not started.)
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'waitingForBattle', title: 'No battle is showing in the game: the capture waits for one' } });
  await tap('queueAdd', tier('b', 3));
  await tool.gone();
  machine.captures[0].end({ code: 0 });
  await pause(10);
  assert.equal(plans(store).queue?.waiting, 'The capture ended');
  assert.deepEqual(plans(store).queue?.entries.map((each) => each.id), ['a', 'b']);
  await agent.leave();
});

test('auto-restart is turned off once, when the tool has the battle that is queued, and stays off after the last', async () => {
  const { agent, store, tap, command, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  // With no wave read yet the tool is not given the battle: turned off now, the run could end with it unplayed.
  await tool.say(running({ autoRestart: true, wave: null }));
  await tap('queueAdd', tier('a', 9, { on: true }));
  await pause(40);
  assert.deepEqual(asked(tool, 'start'), []);
  assert.deepEqual(asked(tool, 'setAutoRestart'), []);
  await tool.say(running({ autoRestart: true }));
  await pause(60);
  await tool.say(running({ autoRestart: true, wave: 101 }));
  await pause(20);
  assert.equal(plans(store).queue?.next, 'a');
  assert.deepEqual(asked(tool, 'setAutoRestart'), [{ on: false }]);
  await tool.say(running({ autoRestart: false }));
  // It is not turned on while a battle is queued.
  const refused = await tap('setAutoRestart', { on: true });
  assert.equal(command(refused).state, 'failed');
  assert.match(command(refused).message ?? '', /Battles are queued/);
  await tool.say(started('BATTLE'));
  await tool.say(running({ autoRestart: false, battle: 2, tier: 9, wave: 1 }));
  await pause(20);
  assert.equal(plans(store).queue, undefined);
  assert.deepEqual(asked(tool, 'setAutoRestart'), [{ on: false }]);
  // With the queue empty it is the player's again.
  await tap('setAutoRestart', { on: true });
  await pause(20);
  await tool.say(running({ autoRestart: true, battle: 2, tier: 9, wave: 2 }));
  await pause(20);
  assert.deepEqual(asked(tool, 'setAutoRestart'), [{ on: false }, { on: true }]);
  await agent.leave();
});

test('auto-restart is turned off where the queue stands still too', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool, (name) => (name === 'start' ? 'it cannot be' : null));
  await tool.say(running({ autoRestart: true }));
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  assert.match(plans(store).queue?.waiting ?? '', /could not be asked for/);
  assert.deepEqual(asked(tool, 'setAutoRestart'), [{ on: false }]);
  await agent.leave();
});

test('a tool back after a crash with the --auto-restart of its first start has it turned off again', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  await tap('start', { kind: 'battle', tier: 7, on: true });
  const first = await aTool(socketFile, 'capture');
  answering(first);
  await first.say(running({ autoRestart: true }));
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  assert.deepEqual(asked(first, 'setAutoRestart'), [{ on: false }]);
  await first.say(running({ autoRestart: false }));
  await first.gone();
  // The battle is still queued: it is given to the tool again, and then auto-restart is turned off.
  const second = await aTool(socketFile, 'capture', 2);
  answering(second);
  assert.deepEqual(asked(second, 'setAutoRestart'), []);
  await second.say(running({ autoRestart: true }));
  await pause(60);
  assert.equal(plans(store).queue?.next, 'a');
  assert.deepEqual(asked(second, 'setAutoRestart'), [{ on: false }]);
  await second.say(running({ autoRestart: false }));
  await second.say(started('BATTLE'));
  assert.equal(plans(store).queue, undefined);
  await second.say(running({ autoRestart: false, battle: 2, tier: 9, wave: 1 }));
  await second.gone();
  // In the last battle of the queue nothing is queued any more, and it is off all the same.
  const third = await aTool(socketFile, 'capture', 3);
  await pause(20);
  assert.deepEqual(asked(third, 'setAutoRestart'), [{ on: false }]);
  await agent.leave();
});

test('a start by hand is made with auto-restart off while battles are queued', async () => {
  const idle = await anAgent(undefined, { queueSettleMs: 0 });
  await idle.tap('queueAdd', tier('a', 9));
  await idle.tap('start', { kind: 'battle', tier: 7, on: true });
  await pause(10);
  assert.deepEqual(idle.machine.captures[0].args.slice(3), ['--auto-start', '--tier', '7']);
  await idle.agent.leave();
  const { agent, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running({ autoRestart: false }));
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  await tap('start', { kind: 'battle', tier: 7, on: true });
  await pause(20);
  assert.deepEqual(asked(tool, 'start').at(-1), { kind: 'battle', when: 'next', on: false, tier: 7 });
  await agent.leave();
});

test('Continue hands the first entry over though it was with a tool before the agent was started again', async () => {
  const { plans: keep } = kept({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: 'a', waiting: null } });
  const { agent, store, socketFile, tap } = await anAgent(undefined, { plans: keep, queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await pause(30);
  assert.equal(plans(store).queue?.waiting, 'The agent was started again');
  await tap('queueGo');
  await pause(40);
  assert.deepEqual(asked(tool, 'start'), [{ kind: 'battle', when: 'next', tier: 9, upgrades: 'auto' }]);
  assert.equal(plans(store).queue?.next, 'a');
  await agent.leave();
});

test('a tool started again between two battles of the queue, and waiting for one, is given the next', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  await tap('start', { kind: 'battle', tier: 7, on: true });
  const first = await aTool(socketFile, 'capture');
  answering(first);
  await first.say(running());
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  assert.equal(plans(store).queue?.next, 'a');
  await first.gone();
  // ./capture starts the tool again with the game at its main menu: it is in the game, and no battle shows.
  const second = await aTool(socketFile, 'capture', 2);
  answering(second);
  await second.say(running({ state: 'starting', wave: null }));
  await pause(40);
  assert.deepEqual(asked(second, 'start'), []);
  await second.say({ type: 'event', event: { at: Date.now(), kind: 'waitingForBattle', title: 'Waiting for a battle' } });
  await pause(60);
  // (Until 2026-12-27 it waited for a battle, the queue for one to be recorded, and nothing was said.)
  assert.deepEqual(asked(second, 'start'), [{ kind: 'battle', when: 'next', tier: 9, upgrades: 'auto' }]);
  assert.equal(plans(store).queue?.next, 'a');
  await agent.leave();
  // A capture that has had nothing of the queue yet, and says it waits a moment before it starts the battle it was
  // started for, is not given the queue's in that battle's place.
  const other = await anAgent(undefined, { queueSettleMs: 0 });
  const fresh = await aTool(other.socketFile, 'capture');
  answering(fresh);
  await fresh.say(running({ state: 'starting', wave: null }));
  await other.tap('queueAdd', tier('b', 9));
  await fresh.say({ type: 'event', event: { at: Date.now(), kind: 'waitingForBattle', title: 'Waiting for a battle' } });
  await pause(60);
  assert.deepEqual(asked(fresh, 'start'), []);
  // Once it records a battle, the queue's is asked for after it, as ever.
  await fresh.say(running());
  await pause(60);
  assert.equal(asked(fresh, 'start').length, 1);
  await other.agent.leave();
});

test('a queue kept over a start of the agent waits', async () => {
  const { plans: keep } = kept({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: null, waiting: null } });
  const { agent, store, socketFile, tap } = await anAgent(undefined, { plans: keep, queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await pause(30);
  assert.equal(plans(store).queue?.waiting, 'The agent was started again');
  assert.deepEqual(asked(tool, 'start'), []);
  await tap('queueGo');
  await pause(40);
  assert.equal(asked(tool, 'start').length, 1);
  await agent.leave();
});

test('a tool started again by ./capture is given the next battle again, with no Continue', async () => {
  const { agent, store, machine, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  await tap('start', { kind: 'battle', tier: 7, on: true });
  const first = await aTool(socketFile, 'capture');
  answering(first);
  await first.say(running());
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  assert.equal(plans(store).queue?.next, 'a');
  await first.gone();
  assert.equal(machine.captures[0].stopped, false);
  const second = await aTool(socketFile, 'capture', 2);
  answering(second);
  await second.say(running());
  await pause(60);
  assert.deepEqual(asked(second, 'start'), [{ kind: 'battle', when: 'next', tier: 9, upgrades: 'auto' }]);
  await agent.leave();
});

test('an entry the tool will not take makes the queue wait, says why, and its cards are asked back', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool, (name) => (name === 'start' ? 'a battle the tool starts has to be set up' : null));
  await tool.say(running());
  await tap('queueAdd', tier('a', 9, { cards: 'Push' }));
  await pause(150);
  assert.match(plans(store).queue?.waiting ?? '', /Tier 9 could not be asked for: a battle the tool starts/);
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }, { name: 'Farm' }]);
  await agent.leave();
});

test('the battle the tool has is taken back when it is taken out of the queue, and another put first is given in its place', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9));
  await tap('queueAdd', tier('b', 3));
  await pause(60);
  await tap('queueMove', { id: 'b', to: 0 });
  await pause(60);
  assert.equal(plans(store).queue?.next, 'b');
  await tap('queueRemove', { id: 'a' });
  await tap('queueRemove', { id: 'b' });
  await pause(60);
  assert.deepEqual(asked(tool, 'start').map((args) => args?.tier ?? args?.kind), [9, 3, 'inHand']);
  assert.equal(plans(store).queue, undefined);
  await agent.leave();
});

test('a battle put first is given to the tool in place of the one it has, and that one comes after it', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9, { cards: 'Push' }));
  await pause(60);
  await tap('queueAdd', { ...tier('b', 3, { cards: 'Farm' }), to: 0 });
  await pause(60);
  assert.deepEqual(plans(store).queue?.entries.map((each) => each.id), ['b', 'a']);
  assert.equal(plans(store).queue?.next, 'b');
  assert.deepEqual(asked(tool, 'start').map((args) => args?.tier), [9, 3]);
  // The cards asked for the other are asked back: this one is played with the ones in use.
  assert.deepEqual(asked(tool, 'setCardPreset').map((args) => args?.name), ['Push', 'Farm']);
  await agent.leave();
});

test('a battle of the queue is changed in its place, and given to the tool again when it has it already', async () => {
  const { agent, store, tap, command, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9));
  await tap('queueAdd', tier('b', 3));
  await pause(60);
  // One that waits its turn: the tool hears nothing of it.
  await tap('queueEdit', tier('b', 4, { upgrades: 'Push' }));
  await pause(40);
  assert.equal(asked(tool, 'start').length, 1);
  assert.deepEqual(plans(store).queue?.entries.map((each) => [each.id, each.start.tier]), [['a', 9], ['b', 4]]);
  // The one it has: asked for again, with the cards it now names.
  await tap('queueEdit', tier('a', 8, { cards: 'Push' }));
  await pause(60);
  assert.deepEqual(asked(tool, 'start').map((args) => args?.tier), [9, 8]);
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }]);
  assert.equal(plans(store).queue?.next, 'a');
  // One that has begun meanwhile is in the queue no more.
  await tool.say(started('BATTLE'));
  const late = await tap('queueEdit', tier('a', 7));
  await pause(20);
  assert.match(command(late).message ?? '', /not in the queue any more/);
  await agent.leave();
});

test('behind a tournament a battle with another Workshop preset does not take the place of the one the tool has', async () => {
  const { agent, store, tap, command, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running({ tournament: true }));
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  await tap('queueAdd', { ...tier('b', 3, { workshop: 'Dissonant' }), to: 0 });
  await pause(60);
  assert.equal(plans(store).queue?.next, 'a');
  const refused = await tap('queueEdit', tier('a', 9, { workshop: 'Dissonant' }));
  await pause(20);
  assert.match(command(refused).message ?? '', /a tournament battle is on/);
  // The one it has is what begins, and is what goes out of the queue.
  await tool.say(started('BATTLE'));
  assert.deepEqual(plans(store).queue?.entries.map((each) => each.id), ['b']);
  await agent.leave();
});

test('what a battle switched off is on again for the next, which leaves nothing out', async () => {
  const { agent, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9, { without: ['gems'] }));
  // (As it comes from a phone: the database keeps no empty list.)
  await tap('queueAdd', tier('b', 3));
  await pause(60);
  assert.deepEqual(asked(tool, 'setCollect'), []);
  await tool.say(started('BATTLE'));
  assert.deepEqual(asked(tool, 'setCollect'), [{ what: 'gems', on: false }, { what: 'demon', on: true }, { what: 'upgrades', on: true }]);
  await tool.say(running({ battle: 2 }));
  await pause(60);
  await tool.say(started('BATTLE'));
  assert.deepEqual(asked(tool, 'setCollect').slice(3), [{ what: 'gems', on: true }, { what: 'demon', on: true }, { what: 'upgrades', on: true }]);
  await agent.leave();
});

test('a battle started without a preset it was asked for with is told', async () => {
  const one = await anAgent();
  await one.phone(true);
  const tool = await aTool(one.socketFile, 'capture');
  await tool.say(running());
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'presetNotSet', title: 'The Workshop preset Dissonant was not set' } });
  await pause(20);
  assert.ok(one.pushed.some((note) => note.title === 'A preset was not set' && /Dissonant/.test(note.body ?? '')));
  await one.agent.leave();
});

test('a battle that was to come and did not is told, and what the tool held from hours ago is not', async () => {
  const one = await anAgent();
  await one.phone(true);
  const tool = await aTool(one.socketFile, 'capture');
  await tool.say(running());
  // RETRY's box stayed: the run ends with nothing wrong by its status. (Until 2026-12-27 nothing was said of it.)
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'battleNotStarted', title: 'The next battle was not started: RETRY was tapped on the box the battle ended on, and the box stayed' } });
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'tierNotAsAsked', title: 'The battle is on Tier 7, and Tier 9 was asked for' } });
  await pause(20);
  assert.ok(one.pushed.some((note) => note.title === 'The next battle was not started' && /RETRY/.test(note.body ?? '')));
  assert.ok(one.pushed.some((note) => note.title === 'The battle is not on the tier asked for'));
  // An end of a battle of the night before, held by the tool while the agent was away: kept, and no news.
  const before = one.pushed.length;
  await tool.say({ type: 'event', event: { at: Date.now() - 3 * 3600_000, kind: 'battleEnded', title: 'The battle ended at wave 4,500', tier: 7 } });
  await pause(20);
  assert.equal(one.pushed.slice(before).filter((note) => note.title).length, 0);
  await one.agent.leave();
});

test('behind a tournament the cards in use are asked for too: the tool would go back to the farm\'s', async () => {
  const { agent, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running({ tournament: true, cardPreset: 'Push' }));
  await tap('queueAdd', tier('a', 9, { cards: 'Push' }));
  await pause(60);
  assert.deepEqual(asked(tool, 'setCardPreset'), [{ name: 'Push' }]);
  await agent.leave();
});

test('a battle asked for by hand comes before the queue, which goes on behind it', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running());
  await tap('queueAdd', tier('a', 9));
  await pause(60);
  await tap('start', { kind: 'battle', tier: 5, on: true });
  await pause(60);
  await tool.say(running());
  assert.equal(plans(store).queue?.next, undefined);
  assert.equal(asked(tool, 'start').at(-1)?.tier, 5);
  await tool.say(started('BATTLE'));
  assert.equal(plans(store).queue?.entries.length, 1);
  await tool.say(running({ battle: 2 }));
  await pause(60);
  assert.equal(asked(tool, 'start').at(-1)?.tier, 9);
  await agent.leave();
});

// 2026-12-28: a capture was started for "Tier 7 next" and found a Tier 7 battle in hand, so Start's battle waited in
// the tool. Tier 15 and Tier 7 were then queued, the queue's Tier 15 was handed over in its place, and Start's
// Tier 7 was never played.
test('a battle the tool says is waiting, and the queue did not give it, is played before the queue', async () => {
  const { agent, store, tap, socketFile } = await anAgent(undefined, { queueSettleMs: 0 });
  const tool = await aTool(socketFile, 'capture');
  answering(tool);
  await tool.say(running({ tier: 7, wave: 1056, startNext: true }));
  await tap('queueAdd', tier('a', 15));
  await tap('queueAdd', tier('b', 7));
  await pause(120);
  assert.deepEqual(asked(tool, 'start'), []);
  assert.equal(plans(store).queue?.entries.length, 2);
  assert.equal(plans(store).queue?.next ?? null, null);
  // Start's battle begins: nothing waits in the tool now, and the queue's first is asked for behind it.
  await tool.say(started('BATTLE'));
  await tool.say(running({ battle: 2, tier: 7, wave: 1 }));
  await pause(60);
  assert.deepEqual(asked(tool, 'start'), [{ kind: 'battle', when: 'next', tier: 15, upgrades: 'auto' }]);
  assert.equal(plans(store).queue?.next, 'a');
  // The tool now says one waits, and it is the queue's own: changed in the queue, it is given again.
  await tool.say(running({ battle: 2, tier: 7, wave: 40, startNext: true }));
  await tap('queueEdit', tier('a', 16));
  await pause(120);
  assert.equal(asked(tool, 'start').at(-1)?.tier, 16);
  await agent.leave();
});

test('the queue\'s line says so while a battle asked for from Start comes before its first', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 15 } }, { id: 'b', start: { kind: 'battle' as const, tier: 7 } }], next: null, waiting: null };
  assert.equal(queueWords(queue), 'Next: Tier 15 · 1 more');
  assert.equal(queueBehindStart(queue, { startNext: true }), true);
  assert.equal(queueWords(queue, queueBehindStart(queue, { startNext: true })), 'After the battle asked for: Tier 15 · 1 more');
  // The one that waits is the queue's own, or none waits, or the tool is one from before it said: as it was.
  assert.equal(queueBehindStart({ ...queue, next: 'a' }, { startNext: true }), false);
  assert.equal(queueBehindStart(queue, {}), false);
  assert.equal(queueBehindStart(queue, null), false);
  assert.equal(queueBehindStart({ entries: [], next: null, waiting: null }, { startNext: true }), false);
});

// MARK: - The goal, and the alerts

test('a goal is told to the phones by its name and its days, and what is in hand stays on this Mac', () => {
  const day = 86_400_000, at = 1_000 * day;
  const account = { exportedAt: at, balances: { coins: 40e9, cells: 1 }, coinsPerDay: 10e9, coinsPerDayBand: [5e9, 20e9] as [number, number] };
  const goal = goalStanding({ name: 'Golden Tower', coins: 60e9, setAt: at }, account);
  assert.deepEqual(goal, { name: 'Golden Tower', reached: false, from: at + day, to: at + 4 * day, coins: 60e9, part: 40 / 60 });
  assert.deepEqual(goalForPhones(goal), { name: 'Golden Tower', reached: false, from: at + day, to: at + 4 * day });
  assert.equal(goalStanding({ name: 'x', coins: 40e9, setAt: at }, account).reached, true);
});

test('a muted alert still updates the widgets', async () => {
  const one = await anAgent();
  await one.phone(true);
  await one.tap('setAlerts', { alerts: { off: ['battle'], quiet: null, urgentToo: false } });
  const tool = await aTool(one.socketFile, 'capture');
  await tool.say(running());
  await tool.say({ type: 'event', event: { at: Date.now(), kind: 'battleEnded', title: 'The battle ended at wave 900', tier: 7 } });
  await pause(20);
  assert.equal(one.pushed.some((note) => /battle ended/.test(note.title ?? '')), false);
  assert.ok(one.pushed.some((note) => note.title === undefined && note.priority === 'high'));
  await one.agent.leave();
});

test('in the quiet hours only the capture and the battery are told of, unless they are to be quiet too', () => {
  const night = { ...everyAlert, quiet: { from: 23 * 60, to: 7 * 60 } };
  const at = (hour: number) => new Date(2026, 11, 21, hour, 30);
  assert.equal(alertWanted(night, 'battle', at(2)), false);
  assert.equal(alertWanted(night, 'battle', at(12)), true);
  assert.equal(alertWanted(night, 'battle', at(23)), false);
  assert.equal(alertWanted(night, 'capture', at(2)), true);
  assert.equal(alertWanted({ ...night, urgentToo: true }, 'capture', at(2)), false);
  assert.equal(alertWanted({ ...night, off: ['capture'] }, 'capture', at(12)), false);
});
