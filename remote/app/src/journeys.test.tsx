// What a person does in the app, from one screen to the next.

import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';
import type { AgentState, Catalog, DashHello, DashStatus, RemoteStatus, RunSummary } from '@towercollect/protocol';
import { App } from './App';
import { keepUpgradePreset, readUpgradePreset } from './collect';
import { emptyData, stillWaiting, type Remote, type RemoteData, type SentCommand } from './remote';

const now = Date.now();
const agent: AgentState = { online: true, lastSeen: now, host: 'mac', version: 1, capture: 'running' };
const status: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', startedAt: now - 60_000, updatedAt: now, tier: 7, wave: 1383, battle: 1,
  cashText: null, coinsText: null, coinsPerHour: null, wavesPerHour: null, gameSpeed: 5, autoRestart: true, cardPreset: 'Farm',
  upgradePreset: 'Farm', gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, gems: true, demon: true, buying: true,
};
const catalog: Catalog = { cardPresets: ['Farm'], cardPreset: 'Farm', upgradePresets: ['Farm', 'Push'], tier: 7, updatedAt: now };
const view = (id: number, long: string, steps?: string) => ({ id, long, mid: long, short: long, inner: 1, steps });
const hello = { type: 'hello', groups: [{ long: 'Wave Info', short: 'W', views: [view(5, 'Chances')] }, { long: 'Run', short: 'R', views: [view(14, 'Battles of the run', 'pick'), view(18, 'All runs', 'pick')] }], captureNames: [] } as unknown as DashHello;
const dashStatus = { type: 'status', scope: '', defaultView: 5, facts: [] } as unknown as DashStatus;
const battle = { id: 1, tier: 7, firstWave: 1, lastWave: 95, rows: 9, skipped: 0, began: now - 90_000, lastAt: now, gems: 0, upgradeLevels: 0, upgradeCost: 0 };
const run = (id: string, started: number, more: object = {}): RunSummary => ({ id, folders: [id], started, lastAt: started + 60_000, battles: [{ ...battle, ...more }], restarts: 0, live: false });

const idle: Partial<RemoteData> = { agent: { ...agent, capture: 'none' }, status: { ...status, state: 'stopped' }, catalog };
const waiting: Partial<RemoteData> = { agent, status: { ...status, state: 'starting', tier: null, wave: null, upgradePreset: null }, catalog };
const running: Partial<RemoteData> = { agent, status, catalog };

let sent: Array<[string, unknown]> = [];
let asked: Array<[unknown, unknown]> = [];
let signedOut = 0;
function remote(data: Partial<RemoteData>): Remote {
  return {
    data: { ...emptyData, access: 'ok', connected: true, hello, dashStatus, historyLoaded: true, ...data },
    actions: { send: (type, args) => { sent.push([type, args]); }, requestView: (show, step) => { asked.push([show, step]); }, leaveView() {}, verifyAgain() {}, signOut: () => { signedOut += 1; } },
    user: null,
  };
}
const choice = (name: string) => screen.getAllByText(name).map((each) => each.closest('button')).find((each) => each?.closest('.choices') && each.querySelector('em')) as HTMLButtonElement;
const upgrade = (name: string) => {
  const panel = screen.getByRole('heading', { name: 'Upgrade preset' }).closest('section')!;
  return [...panel.querySelectorAll('button')].find((each) => each.querySelector('span')?.textContent === name) as HTMLButtonElement;
};
const tab = (name: string) => fireEvent.click(screen.getAllByRole('button', { name }).find((each) => each.closest('.tabbar'))!);

beforeEach(() => { sent = []; asked = []; localStorage.clear(); });
afterEach(() => { cleanup(); vi.useRealTimers(); });

// MARK: - The upgrade preset

test('the upgrade preset is chosen with no capture, kept, and is what the next run is started with', () => {
  render(<App remote={remote(idle)} initialTab="presets" />);
  expect(upgrade('Push').disabled).toBe(false);
  fireEvent.click(upgrade('Push'));
  // Nothing is asked of the Mac: there is no run to change.
  expect(sent).toEqual([]);
  expect(upgrade('Push').getAttribute('aria-pressed')).toBe('true');
  expect(upgrade('Push').textContent).toContain('next run');
  expect(readUpgradePreset()).toBe('Push');
  tab('Start');
  expect(screen.getByText(/Buys by the preset Push/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent[0][0]).toBe('startRun');
  expect((sent[0][1] as { upgrades?: string }).upgrades).toBe('Push');
});

test('a monitor is started with it too, and "auto" asks for nothing', () => {
  keepUpgradePreset('Push');
  const first = render(<App remote={remote(idle)} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'Start monitoring' }));
  expect(sent[0]).toEqual(['startMonitor', { on: false, upgrades: 'Push' }]);
  first.unmount();
  keepUpgradePreset('auto');
  sent = [];
  render(<App remote={remote(idle)} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'Start monitoring' }));
  expect(sent[0]).toEqual(['startMonitor', { on: false }]);
});

test('it is chosen with the Mac offline, and while a capture waits for a battle', () => {
  const offline = render(<App remote={remote({ ...idle, agent: { ...agent, online: false } })} initialTab="presets" />);
  fireEvent.click(upgrade('Push'));
  expect(readUpgradePreset()).toBe('Push');
  expect(sent).toEqual([]);
  offline.unmount();
  const launching = render(<App remote={remote({ ...idle, agent: { ...agent, capture: 'starting' } })} initialTab="presets" />);
  fireEvent.click(upgrade('Farm'));
  expect(sent).toEqual([['setUpgradePreset', { name: 'Farm' }]]);
  launching.unmount();
  sent = [];
  render(<App remote={remote(waiting)} initialTab="presets" />);
  fireEvent.click(upgrade('Push'));
  expect(sent).toEqual([['setUpgradePreset', { name: 'Push' }]]);
});

test('in a battle, what is in use and what is chosen are told apart', () => {
  // Chosen on the phone for the next run, while one started by hand buys by another.
  keepUpgradePreset('Push');
  render(<App remote={remote(running)} initialTab="presets" />);
  expect(upgrade('Farm').textContent).toContain('in use');
  expect(upgrade('Push').textContent).toContain('next run');
  expect(upgrade('Push').getAttribute('aria-pressed')).toBe('true');
  fireEvent.click(upgrade('Push'));
  expect(sent).toEqual([['setUpgradePreset', { name: 'Push' }]]);
  expect(choice('Farm')).toBeTruthy();
});

test('a preset chosen that is no longer on the Mac is said', () => {
  keepUpgradePreset('Old');
  render(<App remote={remote(idle)} initialTab="presets" />);
  expect(upgrade('Old').textContent).toContain('not on the Mac');
});

// MARK: - Starting

test('a run started over the one in hand does not claim what it leaves out', () => {
  localStorage.setItem('towercollect.without', JSON.stringify(['gems']));
  const first = render(<App remote={remote(running)} initialTab="start" />);
  expect(screen.queryByText(/Switched off on Presets/)).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  fireEvent.click(screen.getAllByRole('button', { name: 'Start Tier 7' }).at(-1)!);
  expect(sent[0][1]).not.toHaveProperty('without');
  first.unmount();
  render(<App remote={remote(idle)} initialTab="start" />);
  expect(screen.getByText(/Switched off on Presets: gems/)).toBeTruthy();
});

// MARK: - Live

const panels = { type: 'panels', modeNote: '', notes: [], events: [], thisWave: { chances: [], lines: [], speed: '1', rate: '1', skips: '' }, totals: { none: true, rows: [], note: '' }, lastWaves: { cols: [], rows: [], keep: 'head' } } as unknown as RemoteData['panels'];

test('with nothing running, Live does not show the last run as if it were', () => {
  const first = render(<App remote={remote({ ...running, panels })} />);
  expect(screen.getByText('This wave')).toBeTruthy();
  first.unmount();
  render(<App remote={remote({ ...idle, panels })} />);
  expect(screen.queryByText('This wave')).toBeNull();
});

test('a capture that waits for a battle says where one can be started from', () => {
  const first = render(<App remote={remote(waiting)} />);
  expect(screen.getByText(/Battle tab/)).toBeTruthy();
  first.unmount();
  render(<App remote={remote(running)} />);
  expect(screen.queryByText(/Battle tab/)).toBeNull();
});

// MARK: - History and Graphs

test('a run opened from History is asked for by its id, on its own first view', () => {
  const history = [run('newest', now - 1000), run('older', now - 90_000)];
  render(<App remote={remote({ ...idle, history })} initialTab="history" />);
  // The newest is open already, and is the one that could not be opened.
  fireEvent.click(screen.getByRole('button', { name: 'Open in graphs' }));
  expect(asked.length).toBe(1);
  expect(asked[0][0]).toMatchObject({ view: 5 });
  expect(asked[0][1]).toEqual({ scope: 'open', run: 'newest' });
});

test('a battle picked is opened on its first view, the row said with it', () => {
  const frame = { type: 'view', show: { view: 14 }, blocks: [{ k: 'table', table: { cols: [{ title: 'battle', w: 6, right: false }], rows: [{ cells: [{ t: '2' }] }, { cells: [{ t: '1' }] }], keep: 'head' } }] };
  render(<App remote={remote({ ...running, viewer: { hello, status: dashStatus, view: frame as never } })} initialTab="graphs" />);
  fireEvent.click(screen.getByRole('button', { name: 'Run' }));
  asked = [];
  fireEvent.click(screen.getByRole('button', { name: /^Open battle/ }));
  expect(asked.length).toBe(1);
  expect(asked[0][0]).toMatchObject({ view: 5 });
  expect(asked[0][1]).toMatchObject({ scope: 'open', at: { view: 14, pick: 0 } });
});

test('a battle is said to be ended by what killed the tower, and by nothing else', () => {
  const ends = (endedBy: string) => {
    const shown = render(<App remote={remote({ ...idle, history: [run('r', now, { endedAt: 95, endedBy })] })} initialTab="history" />);
    const text = shown.container.querySelector('.ended')!.textContent;
    shown.unmount();
    return text;
  };
  expect(ends('Ranged')).toBe('Ended at wave 95 by Ranged');
  for (const box of ['GAME STATS', 'TOURNAMENT STATS', 'main menu', 'nothing known for a minute']) expect(ends(box)).toBe('Ended at wave 95');
});

// MARK: - Commands

const command = (more: Partial<SentCommand>): SentCommand => ({ id: 'c', type: 'pause', state: 'done', createdAt: Date.now(), updatedAt: Date.now(), ...more });

test('a command that is done goes from the screen though nothing else happens', () => {
  vi.useFakeTimers();
  const { container } = render(<App remote={remote({ ...idle, commands: [command({})] })} initialTab="history" />);
  expect(container.querySelectorAll('.toasts li').length).toBe(1);
  act(() => { vi.advanceTimersByTime(15_000); });
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
});

test('a command the Mac never answered is not waited for for ever', () => {
  expect(stillWaiting(command({ state: 'accepted', createdAt: Date.now() - 60_000 }))).toBe(true);
  expect(stillWaiting(command({ state: 'accepted', createdAt: Date.now() - 301_000 }))).toBe(false);
  expect(stillWaiting(command({ state: 'done' }))).toBe(false);
  const lost = command({ type: 'setCollect', args: { what: 'gems', on: false }, state: 'running', createdAt: Date.now() - 3_600_000 });
  const { container } = render(<App remote={remote({ ...running, commands: [lost] })} initialTab="presets" />);
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
  expect(screen.queryByText('switching…')).toBeNull();
});

// MARK: - The account

test('somebody who has been let in can sign out', () => {
  render(<App remote={{ ...remote(idle), user: { name: null, email: 'me@example.com' } }} initialTab="presets" />);
  expect(screen.getByText('me@example.com')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Sign out' }));
  expect(signedOut).toBe(0);
  fireEvent.click(screen.getAllByRole('button', { name: 'Sign out' }).at(-1)!);
  expect(signedOut).toBe(1);
});
