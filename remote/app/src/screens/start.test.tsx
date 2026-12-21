// Start's setups, its queue, and the battle in hand (since 2026-12-21).
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, expect, test } from 'vitest';
import type { AgentState, Catalog, CommandArgs, CommandType, RemoteStatus } from '@towercollect/protocol';
import type { PlansSaid } from '@towercollect/protocol/plans';
import { emptyData, RemoteContext, type RemoteActions, type RemoteData } from '../remote';
import { Start, tiersPlayed } from './Start';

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
  // (The Workshop is on the one it names already: it is not set again.)
  expect(sent).toEqual([['start', { kind: 'battle', tier: 9, when: 'next', on: false, speed: 4, upgrades: 'Push', cards: 'Push' }]]);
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
  const waiting = show({ agent: agentWith({ queue: { entries, next: null, waiting: 'the capture ended' } }) });
  expect(screen.getByText(/The queue waits: the capture ended/)).toBeTruthy();
  press('Continue');
  press('Tier 9 later');
  press('take Tournament out');
  press('Add to queue');
  expect(sent.map(([type, args]) => [type, args?.id, args?.to])).toEqual([['queueGo', undefined, undefined], ['queueMove', 'a', 1], ['queueRemove', 'b', undefined], ['queueAdd', undefined, undefined]]);
  expect(sent[3][1]?.setup?.start).toMatchObject({ kind: 'battle', tier: 7, cards: 'Farm' });
  waiting.unmount();
  show({ agent: agentWith({ queue: { entries, next: 'a', waiting: null } }, { capture: 'running' }), status });
  expect(screen.getByText('next battle')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Continue' })).toBeNull();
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
  idle.unmount();
  localStorage.setItem('towercollect.startKind', 'inHand');
  show({ agent: agentWith(null, { capture: 'running' }), status });
  expect(screen.queryByRole('button', { name: 'Record it' })).toBeNull();
  expect(screen.getByText('The battle in hand is being recorded already.')).toBeTruthy();
  // A kind kept from before, which is one no more, is a battle.
  expect((screen.getByRole('button', { name: 'Start Tier 7' }) as HTMLButtonElement).disabled).toBe(false);
});

test('the tiers played are a press each, the highest first, tournaments left out', () => {
  const battle = (tier: number, tournament = false) => ({ id: 1, tier, firstWave: 1, lastWave: 9, rows: 9, skipped: 0, began: now, lastAt: now, gems: 0, upgradeLevels: 0, upgradeCost: 0, tournament });
  const history = [{ id: 'r', folders: ['r'], started: now, lastAt: now, restarts: 0, live: false, battles: [battle(3), battle(7), battle(5, true), battle(7)] }];
  expect(tiersPlayed(history)).toEqual([7, 3]);
  show({ agent: agentWith(null), history }, false);
  fireEvent.click(within(screen.getByRole('group', { name: 'tiers you have played' })).getByRole('button', { name: 'Tier 3' }));
  expect(screen.getByRole('button', { name: 'Start Tier 3' })).toBeTruthy();
});
