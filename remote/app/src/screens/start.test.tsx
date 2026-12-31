// Start's setups, its queue, and the battle in hand (since 2026-12-21).
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, expect, test } from 'vitest';
import type { AgentState, Catalog, CommandArgs, CommandType, RemoteStatus } from '@towercollect/protocol';
import type { PlansSaid } from '@towercollect/protocol/plans';
import { emptyData, RemoteContext, type RemoteActions, type RemoteData } from '../remote';
import { Start, tiersPlayed } from './Start';
import { keepWithout, readWithout } from '../collect';

let sent: Array<[CommandType, CommandArgs | undefined]> = [];
beforeEach(() => { sent = []; localStorage.clear(); });
afterEach(cleanup);
const actions: RemoteActions = {
  send: (type, args) => { sent.push([type, args]); }, requestView() {}, leaveView() {}, verifyAgain() {}, allowSpeedWidget: async () => {}, stopSpeedWidget: async () => {}, signOut() {},
};
const now = Date.now();
const catalog: Catalog = { cardPresets: ['Farm', 'Push'], cardPreset: 'Farm', workshopPresets: ['Farm', 'Dissonant'], workshopPreset: 'Farm', upgradePresets: ['Push'], tier: 7, updatedAt: now };
const agentWith = (plans: PlansSaid | null, more: Partial<AgentState> = {}): AgentState => ({ online: true, lastSeen: now, host: 'studio', version: 2, capture: 'none', plans, plansKept: true, ...more });
const status = { v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', updatedAt: now, tier: 7, wave: 100, battle: 1, autoRestart: true, cardPreset: 'Farm', workshopPreset: 'Farm', gameSpeed: 5, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true } as RemoteStatus;
const show = (data: Partial<RemoteData>, roomy = true) => render(
  <RemoteContext.Provider value={{ data: { ...emptyData, access: 'ok', connected: true, catalog, ...data }, actions, user: null }}><Start roomy={roomy} /></RemoteContext.Provider>,
);
const press = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }));
const push = { id: 's1', name: 'Milestone push', start: { kind: 'battle' as const, tier: 9, cards: 'Push', workshop: 'Farm', upgrades: 'Push', speed: 4, on: false } };

test('a setup picked fills Start in and starts nothing, and its cards are set first when it is started', () => {
  show({ agent: agentWith({ setups: [push] }) });
  press('Milestone push');
  expect(sent).toEqual([]);
  const summary = screen.getByLabelText('what the button starts').textContent;
  expect(summary).toContain('Tier 9');
  expect(summary).toContain('Push cards');
  expect(summary).toContain('one battle');
  expect(screen.getByText('Set first, as the run is started')).toBeTruthy();
  press('Start Tier 9');
  // (With no capture the Workshop it names is set too, though the last export read said it is in use: the game may
  // have been put on another by hand since, and the tool taps nothing where it is not.)
  expect(sent).toEqual([['start', { kind: 'battle', tier: 9, when: 'next', on: false, speed: 4, upgrades: 'Push', cards: 'Push', workshop: 'Farm' }]]);
});

test('a setup saved with every switch on turns this device\'s switches on again', () => {
  // (The database keeps no empty list: such a setup comes back saying nothing of what it leaves out.)
  keepWithout(['upgrades', 'gems']);
  show({ agent: agentWith({ setups: [push] }) });
  press('Milestone push');
  expect(readWithout()).toEqual([]);
  press('Start Tier 9');
  expect((sent[0][1] as { without?: string[] }).without ?? []).toEqual([]);
});

test('a setup changed on Start says so, and is saved over itself', () => {
  show({ agent: agentWith({ setups: [push] }) });
  press('Milestone push');
  expect(screen.queryByRole('button', { name: 'Save changes' })).toBeNull();
  press('more tier');
  expect(screen.getByText('Changed since it was saved as Milestone push.')).toBeTruthy();
  press('Save changes');
  expect(sent[0][0]).toBe('saveSetup');
  expect(sent[0][1]?.setup).toMatchObject({ id: 's1', name: 'Milestone push', start: { tier: 10, cards: 'Push' } });
});

test('what Start stands at is saved under a name', () => {
  show({ agent: agentWith(null) });
  press('+ Save as a setup');
  const sheet = within(screen.getByRole('dialog'));
  expect((sheet.getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(true);
  fireEvent.change(sheet.getByLabelText('Name'), { target: { value: ' Night farm ' } });
  fireEvent.click(sheet.getByRole('button', { name: 'Save' }));
  expect(sent[0][1]?.setup).toMatchObject({ name: 'Night farm', start: { kind: 'battle', tier: 7, cards: 'Farm', workshop: 'Farm', on: true } });
});

test('the queue is added to, moved, taken from, and says why it waits', () => {
  const entries = [{ id: 'a', start: { kind: 'battle' as const, tier: 9 } }, { id: 'b', start: { kind: 'tournament' as const } }];
  const waiting = show({ agent: agentWith({ queue: { entries, next: null, waiting: 'The capture ended' } }) });
  expect(screen.getByText(/The queue is waiting. The capture ended/)).toBeTruthy();
  // With no capture the button starts one, whatever the queue waits for, and says so.
  expect(screen.queryByRole('button', { name: 'Continue' })).toBeNull();
  press('Start the queue');
  press('Tier 9 later');
  // Taking one out is asked first, by its name.
  press('take Tournament out');
  expect(sent.length).toBe(2);
  expect(within(screen.getByRole('dialog')).getByText('Take Tournament out?')).toBeTruthy();
  press('Take it out');
  press('Add to queue');
  expect(sent.map(([type, args]) => [type, args?.id, args?.to])).toEqual([['queueGo', undefined, undefined], ['queueMove', 'a', 1], ['queueRemove', 'b', undefined], ['queueAdd', undefined, undefined]]);
  expect(sent[2][1]?.name).toBe('Tournament');
  expect(sent[3][1]?.setup?.start).toMatchObject({ kind: 'battle', tier: 7, cards: 'Farm' });
  waiting.unmount();
  show({ agent: agentWith({ queue: { entries, next: 'a', waiting: null } }, { capture: 'running' }), status });
  expect(screen.getByText('next battle')).toBeTruthy();
  expect(screen.getByText('being recorded')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Continue' })).toBeNull();
  // With a capture that has the game, a queue that waits is gone on with.
  cleanup();
  show({ agent: agentWith({ queue: { entries, next: null, waiting: 'The tournament was not entered' } }, { capture: 'running' }), status });
  expect(screen.getByRole('button', { name: 'Continue' })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Start the queue' })).toBeNull();
});

test('auto-restart is off on Start while battles are queued, and is as it was chosen once none is', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 9 } }], next: null, waiting: 'The capture ended' };
  localStorage.setItem('towercollect.startAutoRestart', '1');
  const page = show({ agent: agentWith({ queue }) });
  const restart = () => screen.getByRole('switch', { name: 'auto-restart' }) as HTMLButtonElement;
  expect([restart().disabled, restart().getAttribute('aria-checked')]).toEqual([true, 'false']);
  expect(screen.getByText('Off while battles are queued')).toBeTruthy();
  expect(screen.getByText(/After the last, the capture stops: auto-restart is off/)).toBeTruthy();
  expect(screen.getByLabelText('what the button starts').textContent).toContain('one battle');
  press('Start Tier 7');
  expect(sent[0][1]?.on).toBe(false);
  page.unmount();
  // A run whose auto-restart the queue has turned off is not taken for the player's choice.
  show({ agent: agentWith({ queue: { ...queue, next: 'a', waiting: null } }, { capture: 'running' }), status: { ...status, autoRestart: false } }).unmount();
  expect(localStorage.getItem('towercollect.startAutoRestart')).toBe('1');
  show({ agent: agentWith(null) });
  expect([restart().disabled, restart().getAttribute('aria-checked')]).toEqual([false, 'true']);
});

test('the queue says what comes after a tournament that is its last', () => {
  const cup = { id: 't', start: { kind: 'tournament' as const } };
  const behind = show({ agent: agentWith({ queue: { entries: [cup], next: 't', waiting: null } }, { capture: 'running' }), status });
  expect(screen.getByText(/After the tournament the farm has one more battle, and the capture stops/)).toBeTruthy();
  behind.unmount();
  // Entered first of all, it breaks into no farm.
  show({ agent: agentWith({ queue: { entries: [cup], next: null, waiting: 'no capture is running' } }) });
  expect(screen.getByText(/After the last, the capture stops/)).toBeTruthy();
});

// MARK: - With a battle being recorded

const choice = (of: string, name: string) => {
  const fold = screen.getByRole('button', { name: new RegExp(`^${of}`) });
  if (fold.getAttribute('aria-expanded') === 'false') fireEvent.click(fold);
  return [...document.querySelectorAll('.choices button')].find((each) => each.querySelector('span')?.textContent === name) as HTMLButtonElement;
};
const recording = (plans: PlansSaid | null = null, more: Partial<RemoteStatus> = {}) => ({ agent: agentWith(plans, { capture: 'running' }), status: { ...status, gems: true, demon: true, buying: true, upgradePreset: 'Farm', ...more } });

test('a battle is queued with presets of its own while another is recorded, and nothing else is sent', () => {
  show(recording());
  // The start beside the queue is offered no more: what is described here is queued.
  expect(screen.queryByRole('button', { name: 'Start Tier 7' })).toBeNull();
  expect(screen.queryByRole('button', { name: 'Play next' })).toBeNull();
  expect(screen.getByText(/Nothing is queued: when it ends, auto-restart goes on/)).toBeTruthy();
  press('more tier');
  fireEvent.click(choice('Cards', 'Push'));
  fireEvent.click(choice('Workshop', 'Dissonant'));
  fireEvent.click(choice('Upgrades', 'Push'));
  fireEvent.click(screen.getByRole('button', { name: /^What the capture does/ }));
  fireEvent.click(screen.getByRole('switch', { name: 'collect gems' }));
  expect(sent).toEqual([]);
  press('Add to queue');
  expect(sent.length).toBe(1);
  expect(sent[0][0]).toBe('queueAdd');
  expect(sent[0][1]).not.toHaveProperty('to');
  expect(sent[0][1]?.setup?.start).toMatchObject({ kind: 'battle', tier: 8, cards: 'Push', workshop: 'Dissonant', upgrades: 'Push', without: ['gems'] });
});

test('a battle is put before the others of the queue by Play next', () => {
  show(recording({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: 'a', waiting: null } }));
  press('Play next');
  expect(sent[0]).toEqual(['queueAdd', expect.objectContaining({ to: 0 })]);
});

test('the cards of a Dissonant run or a tournament in hand are not carried on to the battle queued', () => {
  for (const more of [{ dissonant: 'utility' }, { tournament: true }]) {
    sent = [];
    const page = show(recording(null, { ...more, cardPreset: 'Push' }));
    press('Add to queue');
    expect(sent[0][1]?.setup?.start).not.toHaveProperty('cards');
    // Chosen, they are said.
    fireEvent.click(choice('Cards', 'Push'));
    press('Add to queue');
    expect(sent[1][1]?.setup?.start.cards).toBe('Push');
    page.unmount();
    sessionStorage.clear();
  }
});

test('ending the battle in hand sets the cards shown, where the tool holds others for the queue', () => {
  show(recording({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9, cards: 'Push' } }], next: 'a', waiting: null } }, { cardPresetNext: 'Push' }));
  press('End it now');
  press('Start Tier 7');
  fireEvent.click(screen.getAllByRole('button', { name: 'Start Tier 7' }).at(-1)!);
  expect(sent).toEqual([['start', expect.objectContaining({ kind: 'battle', tier: 7, when: 'now', cards: 'Farm' })]]);
});

test('a battle of the queue is changed on Start, which is then as it was', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 9, cards: 'Push', upgrades: 'Push', speed: 3, on: true } }, { id: 'b', start: { kind: 'battle' as const, tier: 3 } }], next: 'a', waiting: null };
  show(recording({ queue }));
  press('change Tier 9');
  expect(screen.getByText(/Changing Tier 9 in the queue/)).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Add to queue' })).toBeNull();
  const summary = () => screen.getByLabelText('what the button starts').textContent;
  expect(summary()).toContain('Tier 9');
  expect(summary()).toContain('Push cards');
  press('more tier');
  press('Save changes');
  expect(sent).toEqual([['queueEdit', { setup: { id: 'a', name: '', start: expect.objectContaining({ kind: 'battle', tier: 10, cards: 'Push', upgrades: 'Push', speed: 3, on: true }) } }]]);
  expect(summary()).toContain('Tier 7');
  expect(summary()).toContain('Farm cards');
  // And called off, nothing is sent.
  press('change Tier 3');
  press('Cancel');
  expect(sent.length).toBe(1);
  expect(summary()).toContain('Tier 7');
});

test('a preset a battle of the queue did not name is not named by changing another thing of it', () => {
  const queue = { entries: [{ id: 'b', start: { kind: 'battle' as const, tier: 3 } }], next: null, waiting: null };
  show(recording({ queue }));
  press('change Tier 3');
  press('more tier');
  press('Save changes');
  // (A Workshop switch can cost coins.)
  const said = sent[0][1]?.setup?.start;
  expect(said).toMatchObject({ kind: 'battle', tier: 4 });
  expect([said?.cards, said?.workshop]).toEqual([undefined, undefined]);
  // One it did not name can be chosen, and let go of again.
  press('change Tier 3');
  fireEvent.click(choice('Workshop', 'Dissonant'));
  expect(screen.getByLabelText('what the button starts').textContent).toContain('Dissonant Workshop');
  press(/^As it stands/);
  expect(screen.getByLabelText('what the button starts').textContent).not.toContain('Workshop');
});

test('a battle that starts while it is being changed is let go of', () => {
  const page = show(recording({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: 'a', waiting: null } }));
  press('change Tier 9');
  const data = { ...emptyData, access: 'ok' as const, connected: true, catalog, ...recording() };
  page.rerender(<RemoteContext.Provider value={{ data, actions, user: null }}><Start roomy /></RemoteContext.Provider>);
  expect(screen.queryByRole('button', { name: 'Save changes' })).toBeNull();
  expect(screen.getByRole('button', { name: 'Add to queue' })).toBeTruthy();
  expect(screen.getByLabelText('what the button starts').textContent).toContain('Tier 7');
});

test('an agent too old to keep a queue is asked for the battle after the one in hand', () => {
  show({ agent: { online: true, lastSeen: now, host: 'studio', version: 2, capture: 'running' }, status });
  press('Start Tier 7');
  expect(sent[0]).toEqual(['start', expect.objectContaining({ kind: 'battle', tier: 7, when: 'next' })]);
});

test('an agent too old to keep setups and a queue is not asked to', () => {
  show({ agent: { online: true, lastSeen: now, host: 'studio', version: 2, capture: 'none' } });
  expect(screen.queryByRole('button', { name: 'Add to queue' })).toBeNull();
  expect(screen.queryByLabelText('saved setups')).toBeNull();
});

test('the battle in hand is recorded by a button of its own, and none is offered while it is being recorded', () => {
  const idle = show({ agent: agentWith(null) });
  press('Record it');
  expect(sent).toEqual([['start', { kind: 'inHand', on: true }]]);
  // (It takes the auto-restart of the switch beside it, and says so.)
  expect(screen.getByText(/Auto-restart is on for it, as set on this screen/)).toBeTruthy();
  idle.unmount();
  localStorage.setItem('towercollect.startKind', 'inHand');
  show({ agent: agentWith(null, { capture: 'running' }), status });
  expect(screen.queryByRole('button', { name: 'Record it' })).toBeNull();
  expect(screen.getByText('The current battle is being recorded already.')).toBeTruthy();
  // A kind kept from before, which is one no more, is a battle.
  expect(screen.getByLabelText('what the button starts').textContent).toContain('Tier 7');
});

test('the tiers played are a press each, the highest first, tournaments left out', () => {
  const battle = (tier: number, tournament = false) => ({ id: 1, tier, firstWave: 1, lastWave: 9, rows: 9, skipped: 0, began: now, lastAt: now, gems: 0, upgradeLevels: 0, upgradeCost: 0, tournament });
  const history = [{ id: 'r', folders: ['r'], started: now, lastAt: now, restarts: 0, live: false, battles: [battle(3), battle(7), battle(5, true), battle(7)] }];
  expect(tiersPlayed(history)).toEqual([7, 3]);
  show({ agent: agentWith(null), history }, false);
  fireEvent.click(within(screen.getByRole('group', { name: 'tiers you have played' })).getByRole('button', { name: 'Tier 3' }));
  expect(screen.getByRole('button', { name: 'Start Tier 3' })).toBeTruthy();
});

// MARK: - What is said before a start

test('what is done with a battle the game may be in is said as a case with no capture, and of the battle with one', () => {
  const idle = show({ agent: agentWith(null) });
  expect(screen.getByText('If the game is in a battle')).toBeTruthy();
  expect(screen.getByText('It is recorded, and a battle starts when it ends.')).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Record it first' })).toBeTruthy();
  idle.unmount();
  show({ agent: agentWith({ queue: null }, { capture: 'running' }), status });
  expect(screen.getByText('The current battle')).toBeTruthy();
  expect(screen.getByText('It goes on to its end, and this one waits in the queue.')).toBeTruthy();
  press('End it now');
  expect(screen.getByText('It is ended first, as if the tower had fallen, and a battle starts at once.')).toBeTruthy();
});

test('a tier past the highest the export has unlocked is said before it is asked for, and one never recorded where it says nothing', () => {
  const known = show({ agent: agentWith(null), catalog: { ...catalog, account: { exportedAt: now, topTier: 7 } } });
  expect(screen.queryByText(/is not unlocked/)).toBeNull();
  press('more tier');
  expect(screen.getByText(/Tier 8 is not unlocked by the game's last export: Tier 7 is the highest/)).toBeTruthy();
  // (Said, not refused: the export may be older than the tier.)
  expect((screen.getByRole('button', { name: 'Start Tier 8' }) as HTMLButtonElement).disabled).toBe(false);
  known.unmount();
  localStorage.clear();
  const battle = (tier: number) => ({ tier, tournament: false });
  show({ agent: agentWith(null), history: [{ battles: [battle(7), battle(5)] }] as never });
  expect(screen.queryByText(/has not been recorded here/)).toBeNull();
  press('more tier');
  expect(screen.getByText(/Tier 8 has not been recorded here/)).toBeTruthy();
});

test('a change of a queued battle left by closing the app leaves the screen as it stood before it', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 9, speed: 3 } }], next: 'a', waiting: null };
  const first = show(recording({ queue }));
  press('change Tier 9');
  expect(localStorage.getItem('towercollect.startTier')).toBe('9');
  first.unmount();
  show(recording({ queue }));
  expect(screen.getByLabelText('what the button starts').textContent).toContain('Tier 7');
  expect(localStorage.getItem('towercollect.startTier')).toBe('7');
  expect(screen.queryByText(/Changing Tier 9 in the queue/)).toBeNull();
});

test('what the battle is played with stands before the queue, for a screen of one column', () => {
  show(recording({ queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: 'a', waiting: null } }));
  const side = document.querySelector('.start-side')!;
  expect([...side.children].map((each) => each.querySelector('h3')?.textContent ?? each.querySelector('b')?.textContent)).toEqual(['Presets', 'Queue', 'Record current battle']);
});

test('a Dissonant run is ended at the wave chosen, which is kept here and in a setup, and is no other battle\'s', () => {
  const boost = { ...catalog, account: { exportedAt: now, dissonant: [{ tier: 7, tab: 'attack', wave: 2113, boost: 1.89, rows: [{ wave: 2500, gain: 0.17 }, { wave: 3000, gain: 0.4 }] }] } } as unknown as Catalog;
  const page = show({ agent: agentWith({ setups: [{ id: 'd', name: 'No end', start: { kind: 'dissonant', tier: 7, dissonant: 'attack' } }] }), catalog: boost });
  const summary = () => screen.getByLabelText('what the button starts').textContent;
  expect(screen.queryByRole('switch', { name: 'end at a wave' })).toBeNull();
  press('Dissonant');
  press(/^Attack/);
  // Off until it is asked for, and then where the boost stops growing.
  expect(summary()).not.toContain('ends at');
  fireEvent.click(screen.getByRole('switch', { name: 'end at a wave' }));
  expect(summary()).toContain('ends at wave 5,000');
  press('Wave 3,000');
  expect(summary()).toContain('ends at wave 3,000');
  const typed = screen.getByLabelText('end wave');
  fireEvent.change(typed, { target: { value: '2000' } });
  expect(screen.getByText('The best so far is wave 2,113: a run ended by then adds nothing.')).toBeTruthy();
  fireEvent.change(typed, { target: { value: '6000' } });
  expect(screen.getByText('Nothing more is gained past wave 5,000.')).toBeTruthy();
  fireEvent.change(typed, { target: { value: '4500' } });
  press('Start Dissonant Tier 7');
  expect(sent.at(-1)).toEqual(['start', expect.objectContaining({ kind: 'dissonant', tier: 7, dissonant: 'attack', endWave: 4500 })]);
  press('Add to queue');
  expect(sent.at(-1)?.[1]?.setup?.start).toMatchObject({ kind: 'dissonant', endWave: 4500 });
  // A setup that names none has none, and one is a change to it.
  press('No end');
  expect(summary()).not.toContain('ends at');
  fireEvent.click(screen.getByRole('switch', { name: 'end at a wave' }));
  expect(summary()).toContain('ends at wave 4,500');
  expect(screen.getByText('Changed since it was saved as No end.')).toBeTruthy();
  // A farm is started with none, and the screen is as it was left when it is opened again.
  press('Battle');
  press('Start Tier 7');
  expect(sent.at(-1)?.[1]).not.toHaveProperty('endWave');
  page.unmount();
  localStorage.setItem('towercollect.startKind', 'dissonant');
  show({ agent: agentWith(null), catalog: boost });
  press('Dissonant');
  expect(summary()).toContain('ends at wave 4,500');
});
