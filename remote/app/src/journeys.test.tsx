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
const hello = { type: 'hello', groups: [{ long: 'Economy', short: 'E', views: [view(9, 'Coins')] }, { long: 'Wave Info', short: 'W', views: [view(5, 'Chances')] }, { long: 'Run', short: 'R', views: [view(14, 'Battles of the run', 'pick'), view(18, 'All runs', 'pick')] }], captureNames: [] } as unknown as DashHello;
const dashStatus = { type: 'status', scope: '', defaultView: 5, facts: [] } as unknown as DashStatus;
const battle = { id: 1, tier: 7, firstWave: 1, lastWave: 95, rows: 9, skipped: 0, began: now - 90_000, lastAt: now, gems: 0, upgradeLevels: 0, upgradeCost: 0 };
const run = (id: string, started: number, more: object = {}): RunSummary => ({ id, folders: [id], started, lastAt: started + 60_000, battles: [{ ...battle, ...more }], restarts: 0, live: false });

const idle: Partial<RemoteData> = { agent: { ...agent, capture: 'none' }, status: { ...status, state: 'stopped' }, catalog };
const waiting: Partial<RemoteData> = { agent, status: { ...status, state: 'starting', tier: null, wave: null, upgradePreset: null }, catalog };
const running: Partial<RemoteData> = { agent, status, catalog };

let sent: Array<[string, unknown]> = [];
let asked: Array<[unknown, unknown]> = [];
let signedOut = 0;
let stopped = 0;
function remote(data: Partial<RemoteData>): Remote {
  return {
    data: { ...emptyData, access: 'ok', connected: true, hello, dashStatus, historyLoaded: true, ...data },
    actions: { send: (type, args) => { sent.push([type, args]); }, requestView: (show, step) => { asked.push([show, step]); }, leaveView() {}, verifyAgain() {}, allowSpeedWidget: async () => {}, stopSpeedWidget: async () => { stopped += 1; }, signOut: () => { signedOut += 1; } },
    user: null,
  };
}
/// Opens what is kept closed under a name, if it is not open already.
const unfold = (name: string | RegExp) => {
  const fold = screen.getAllByRole('button', { name }).find((each) => each.hasAttribute('aria-expanded'))!;
  if (fold.getAttribute('aria-expanded') === 'false') fireEvent.click(fold);
};
const upgrade = (name: string) => {
  unfold(/^Upgrades/);
  return [...document.querySelectorAll('.choices.upgrades button')].find((each) => each.querySelector('span')?.textContent === name) as HTMLButtonElement;
};
const tab = (name: string) => fireEvent.click(screen.getAllByRole('button', { name }).find((each) => each.closest('.tabbar'))!);

beforeEach(() => { sent = []; asked = []; localStorage.clear(); });
afterEach(() => { cleanup(); vi.useRealTimers(); });

// MARK: - The upgrade preset

test('the upgrade preset is chosen with no capture, kept, and is what the next run is started with', () => {
  render(<App remote={remote(idle)} initialTab="start" />);
  expect(upgrade('Push').disabled).toBe(false);
  fireEvent.click(upgrade('Push'));
  // Nothing is asked of the Mac: there is no run to change.
  expect(sent).toEqual([]);
  expect(upgrade('Push').getAttribute('aria-pressed')).toBe('true');
  expect(readUpgradePreset()).toBe('Push');
  // Closed, its row says what was chosen; and it is what is chosen when the screen is come back to.
  tab('History');
  tab('Start');
  expect(screen.getByRole('button', { name: /^Upgrades/ }).textContent).toContain('Push');
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent[0][0]).toBe('start');
  expect(sent[0][1]).toMatchObject({ kind: 'battle', tier: 7, when: 'next', upgrades: 'Push' });
});

test('the battle in hand is recorded with it too, and "auto" asks for nothing', () => {
  keepUpgradePreset('Push');
  const first = render(<App remote={remote(idle)} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'Record it' }));
  expect(sent[0]).toEqual(['start', { kind: 'inHand', on: true, upgrades: 'Push' }]);
  first.unmount();
  keepUpgradePreset('auto');
  sent = [];
  render(<App remote={remote(idle)} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'Record it' }));
  expect(sent[0]).toEqual(['start', { kind: 'inHand', on: true }]);
});

test('it is chosen with the Mac offline, while a capture waits for a battle, and in a battle, and nothing is sent', () => {
  for (const data of [{ ...idle, agent: { ...agent, online: false } }, { ...idle, agent: { ...agent, capture: 'starting' as const } }, waiting, running]) {
    keepUpgradePreset('auto');
    const page = render(<App remote={remote(data)} initialTab="start" />);
    fireEvent.click(upgrade('Push'));
    expect(readUpgradePreset()).toBe('Push');
    expect(upgrade('Push').getAttribute('aria-pressed')).toBe('true');
    expect(sent).toEqual([]);
    page.unmount();
  }
});

test('in a battle, what is in use and what is chosen for the next are told apart', () => {
  keepUpgradePreset('Push');
  render(<App remote={remote(running)} initialTab="start" />);
  expect(upgrade('Farm').textContent).toContain('in use now');
  expect(upgrade('Farm').getAttribute('aria-pressed')).toBe('false');
  expect(upgrade('Push').getAttribute('aria-pressed')).toBe('true');
});

test('a preset chosen that is no longer on the Mac is said', () => {
  keepUpgradePreset('Old');
  render(<App remote={remote(idle)} initialTab="start" />);
  expect(upgrade('Old').textContent).toContain('not on the Mac');
});

// MARK: - Starting

test('Live says for how long the tool has been built for a start, and calls the start off', () => {
  render(<App remote={remote({ ...idle, agent: { ...agent, capture: 'starting', buildingSince: Date.now() - 80_000 } })} />);
  expect(screen.getByText(/Building the capture first, 1m 20s so far/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: "Don't start it" }));
  expect(sent.at(-1)?.[0]).toBe('stopTool');
});

test('a battle started in place of the one in hand is given what Start shows', () => {
  localStorage.setItem('towercollect.without', JSON.stringify(['gems']));
  const first = render(<App remote={remote(running)} initialTab="start" />);
  // The run in hand takes gems; the battle described here is to be played without.
  expect(screen.getByRole('button', { name: /^What the capture does/ }).textContent).toContain('Gems off');
  // Asked first. (An agent too old to keep a queue is offered a start after the battle in hand too.)
  fireEvent.click(screen.getByRole('button', { name: 'End it now' }));
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent).toEqual([]);
  fireEvent.click(screen.getAllByRole('button', { name: 'Start Tier 7' }).at(-1)!);
  // In the start itself, for the agent to switch as it takes it: sent apart and before it until 2026-12-27, a switch
  // stood though the start was refused.
  expect(sent[0][0]).toBe('start');
  expect(sent[0][1]).toMatchObject({ kind: 'battle', when: 'now', upgrades: 'auto', without: ['gems'], withSwitches: true });
  expect(sent.length).toBe(1);
  first.unmount();
  render(<App remote={remote(idle)} initialTab="start" />);
  expect(screen.getByRole('button', { name: /^What the capture does/ }).textContent).toContain('Gems off');
  expect(screen.getByText('for the next run')).toBeTruthy();
});

test('with no capture to say so, a battle the game may be in is not ended without asking', () => {
  render(<App remote={remote(idle)} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'End it now' }));
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent).toEqual([]);
  expect(screen.getByText('If the game is in a battle, end it and start a battle on Tier 7?')).toBeTruthy();
  fireEvent.click(screen.getAllByRole('button', { name: 'Start Tier 7' }).at(-1)!);
  expect(sent[0][1]).toMatchObject({ kind: 'battle', when: 'now' });
});

test('auto-restart turned off on Live is what Start has for the next run', () => {
  localStorage.setItem('towercollect.startAutoRestart', '1');
  // Start was not open while the run went on.
  render(<App remote={remote({ ...running, status: { ...status, autoRestart: false } })} />).unmount();
  render(<App remote={remote({ ...idle, status: { ...status, state: 'stopped', autoRestart: true } })} initialTab="start" />);
  fireEvent.click(screen.getByRole('button', { name: 'Start Tier 7' }));
  expect(sent[0][1]).toMatchObject({ on: false });
});

// MARK: - Live

const panels = { type: 'panels', modeNote: '', notes: [], events: [], thisWave: { chances: [], lines: [], speed: '1', rate: '1', skips: '' }, totals: { none: true, rows: [], note: '' }, lastWaves: { cols: [], rows: [], keep: 'head' } } as unknown as RemoteData['panels'];

test('with nothing running, Live does not show the last run as if it were', () => {
  const first = render(<App remote={remote({ ...running, panels })} />);
  expect(screen.getByText('Wave data')).toBeTruthy();
  first.unmount();
  render(<App remote={remote({ ...idle, panels })} />);
  expect(screen.queryByText('Wave data')).toBeNull();
});

test('what the waves are made of is kept closed until it is asked for', () => {
  render(<App remote={remote({ ...running, panels })} />);
  for (const title of ['This wave', 'Enemies', 'Last waves']) expect(screen.queryByText(title)).toBeNull();
  unfold(/^Wave data/);
  for (const title of ['This wave', 'Enemies', 'Last waves']) expect(screen.getByText(title)).toBeTruthy();
});

test('the game speed and Pause are at hand, and the other controls are a tap away', () => {
  render(<App remote={remote(running)} />);
  expect(screen.getByRole('group', { name: 'game speed' })).toBeTruthy();
  // (Pausing is beside it since 2026-12-21: it is what is wanted in a hurry.)
  fireEvent.click(screen.getByRole('button', { name: 'Pause' }));
  expect(sent).toEqual([['pause', undefined]]);
  for (const name of ['End battle', 'Stop capture']) expect(screen.queryByRole('button', { name })).toBeNull();
  unfold('More controls');
  for (const name of ['End battle', 'Stop capture']) expect(screen.getByRole('button', { name })).toBeTruthy();
  // And so is what the battle in hand buys by and does (on Start until 2026-12-23).
  fireEvent.click(upgrade('Push'));
  unfold(/^What the capture does/);
  fireEvent.click(screen.getByRole('switch', { name: 'collect gems' }));
  expect(sent.slice(1)).toEqual([['setUpgradePreset', { name: 'Push' }], ['setCollect', { what: 'gems', on: false }]]);
  // Of this battle alone: what Start has for the next is as it was.
  expect(readUpgradePreset()).toBe('auto');
});

test('End battle says that the tool stops, and cannot be sent twice', () => {
  const page = render(<App remote={remote(running)} />);
  unfold('More controls');
  fireEvent.click(screen.getByRole('button', { name: 'End battle' }));
  expect(screen.getByText(/goes to its main menu and the capture stops, even with auto-restart on/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'End the battle' }));
  expect(sent).toEqual([['endBattle', undefined]]);
  page.rerender(<App remote={remote({ ...running, commands: [command({ type: 'endBattle', state: 'running' })] })} />);
  expect((screen.getByRole('button', { name: 'End battle' }) as HTMLButtonElement).disabled).toBe(true);
});

test('what was asked of the run waits where it was pressed, and is not sent twice', () => {
  const at = (type: SentCommand['type'], more: Partial<RemoteData> = {}) => render(<App remote={remote({ ...running, ...more, commands: [command({ type, state: 'running' })] })} />);
  const pause = at('pause');
  expect((screen.getByRole('button', { name: 'Pausing…' }) as HTMLButtonElement).disabled).toBe(true);
  pause.unmount();
  const resume = at('resume', { status: { ...status, state: 'paused' } });
  expect((screen.getByRole('button', { name: 'Resuming…' }) as HTMLButtonElement).disabled).toBe(true);
  resume.unmount();
  const speed = at('setSpeed');
  fireEvent.click(screen.getByRole('button', { name: 'more game speed' }));
  expect((screen.getByRole('button', { name: 'Set' }) as HTMLButtonElement).disabled).toBe(true);
  speed.unmount();
  at('setAutoRestart');
  unfold('More controls');
  expect((screen.getByRole('switch', { name: 'auto-restart' }) as HTMLButtonElement).disabled).toBe(true);
  expect(sent).toEqual([]);
});

test('a speed picked and not yet set stands when the game\'s speed changes under it, and is let go of once it is sent', () => {
  const at = (gameSpeed: number) => <App remote={remote({ ...running, status: { ...status, gameSpeed } })} />;
  const page = render(at(5));
  const shown = () => screen.getByRole('group', { name: 'game speed' }).querySelector('output')!.textContent;
  // With nothing picked there is no Set, and the game's own speed is followed.
  expect(screen.queryByRole('button', { name: 'Set' })).toBeNull();
  page.rerender(at(4));
  expect(shown()).toBe('x4.0');
  fireEvent.click(screen.getByRole('button', { name: 'less game speed' }));
  page.rerender(at(5));
  expect(shown()).toBe('x3.5');
  expect(screen.getByText('now x5.0')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Set' }));
  expect(sent).toEqual([['setSpeed', { speed: 3.5 }]]);
  // (The game may give another than was asked for: that is what is shown then.)
  page.rerender(at(3));
  expect(shown()).toBe('x3.0');
  expect(screen.queryByRole('button', { name: 'Set' })).toBeNull();
});

test('the queue is said to be next only while a capture is known to be under way', () => {
  const plans = { queue: { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }, { id: 'b', start: { kind: 'battle', tier: 7 } }], next: 'a', waiting: null } };
  const at = (part: Partial<AgentState>) => <App remote={remote({ ...running, agent: { ...agent, plans, ...part } as AgentState })} />;
  const page = render(at({}));
  expect(screen.getByRole('button', { name: 'Next: Tier 9 · 1 more' }).className).toBe('next-up');
  page.rerender(at({ online: false, away: 'lost' }));
  expect(screen.getByRole('button', { name: 'Queued: Tier 9 · 1 more' }).className).toBe('next-up off');
});

test('a queue that waits is started where it is said that no capture runs, and a run beside it', () => {
  const queue = { entries: [{ id: 'a', start: { kind: 'battle', tier: 9 } }], next: null, waiting: 'The capture ended' };
  const at = (more: Partial<RemoteData>) => <App remote={remote({ ...idle, agent: { ...agent, capture: 'none', plans: { queue } } as AgentState, ...more })} />;
  const page = render(at({}));
  fireEvent.click(screen.getByRole('button', { name: 'Start the queue' }));
  expect(sent).toEqual([['queueGo', undefined]]);
  page.rerender(at({ commands: [command({ type: 'queueGo', state: 'running' })] }));
  expect((screen.getByRole('button', { name: 'Starting the queue…' }) as HTMLButtonElement).disabled).toBe(true);
  page.unmount();
  // With nothing queued there is Start alone.
  render(<App remote={remote(idle)} />);
  expect(screen.queryByRole('button', { name: 'Start the queue' })).toBeNull();
  expect(screen.getByRole('button', { name: 'Start a run' })).toBeTruthy();
});

test('a paused run can be resumed without looking for how', () => {
  render(<App remote={remote({ ...running, status: { ...status, state: 'paused' } })} />);
  fireEvent.click(screen.getByRole('button', { name: 'Resume' }));
  expect(sent).toEqual([['resume', undefined]]);
  unfold('More controls');
  expect(screen.queryByRole('button', { name: 'Pause' })).toBeNull();
});

test('the hero says how far the battle is from the best of its kind, and a usual run what it makes an hour', () => {
  const history = [run('a', now - 1000, { lastWave: 2766, endedAt: 2766, coinsValue: 4e9, began: now - 4 * 3_600_000 })].map((each) => ({ ...each, started: now - 4 * 3_600_000 }));
  render(<App remote={remote({ ...running, history })} />);
  expect(screen.getByRole('img', { name: 'wave 1,383 of your best, 2,766' })).toBeTruthy();
  expect(screen.getByText(/^a usual run 1\.0/)).toBeTruthy();
});

test('with no run on, the last one is there to open', () => {
  render(<App remote={remote({ ...idle, history: [run('a', now - 1000)] })} />);
  fireEvent.click(screen.getByRole('button', { name: /^Last run/ }));
  expect(document.querySelector('[aria-current="page"]')?.textContent).toBe('History');
});

test('only the events that are news are shown, the newest five', () => {
  const event = (text: string, kind = 'game') => ({ wave: 9, text, kind });
  const told = { ...panels, events: [{ ...event('STATS swept: 144 rows in 2 s'), routine: true }, event('rate 15→16', 'change'), ...[1, 2, 3, 4, 5, 6].map((each) => event(`✦ perk ${each} taken`))] } as unknown as RemoteData['panels'];
  const first = render(<App remote={remote({ ...running, panels: told })} />);
  expect([...document.querySelectorAll('.events li')].map((each) => each.textContent)).toEqual([1, 2, 3, 4, 5].map((each) => `Wave 9✦ perk ${each} taken`));
  // All of them are with the wave data.
  unfold(/^Wave data/);
  expect(screen.getByText('rate 15→16')).toBeTruthy();
  first.unmount();
  // With no news there is no place kept for it.
  render(<App remote={remote({ ...running, panels: { ...told!, events: [event('rate 15→16', 'change')] } as RemoteData['panels'] })} />);
  expect(screen.queryByText('Events')).toBeNull();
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
  // None is open until it is tapped.
  expect(screen.queryByRole('button', { name: 'Open in graphs' })).toBeNull();
  fireEvent.click(screen.getAllByRole('button', { name: /Tier 7/ })[0]);
  fireEvent.click(screen.getByRole('button', { name: 'Open in graphs' }));
  expect(asked.length).toBe(1);
  expect(asked[0][0]).toMatchObject({ view: 9 });
  expect(asked[0][1]).toEqual({ scope: 'open', run: 'newest' });
});

test('History is as it was left when a run opened from it is come back from, by its tab or by Back', async () => {
  const history = Array.from({ length: 12 }, (_, at) => run('r' + at, now - at * 90_000));
  render(<App remote={remote({ ...idle, history })} initialTab="history" />);
  const main = document.querySelector('main')!;
  const heads = () => screen.getAllByRole('button', { name: /Tier 7/ });
  const look = () => { fireEvent.click(heads().find((each) => each.getAttribute('aria-expanded') === 'true') ? screen.getByRole('button', { name: 'Open in graphs' }) : heads()[11]); };
  fireEvent.click(screen.getByRole('button', { name: 'Show all 12 runs' }));
  look();
  main.scrollTop = 640;
  fireEvent.scroll(main);
  look();
  // Another screen is opened at its top.
  expect([screen.getByRole('heading', { level: 1 }).textContent, main.scrollTop]).toEqual(['Graphs', 0]);
  tab('History');
  expect([heads().length, heads()[11].getAttribute('aria-expanded'), main.scrollTop]).toEqual([12, 'true', 640]);
  // The phone's Back goes in the page's history, once the tab's own way back is done with.
  await new Promise((done) => setTimeout(done, 50));
  look();
  await act(async () => { window.history.back(); await new Promise((done) => setTimeout(done, 50)); });
  expect([screen.getByRole('heading', { level: 1 }).textContent, main.scrollTop]).toEqual(['History', 640]);
});

test('the graphs\' run is picked by name, and a battle is stepped to only where there is one', () => {
  const two = { ...run('two', now - 90_000), battles: [battle, { ...battle, id: 2, lastWave: 800 }] };
  const history = [run('newest', now - 1000), two];
  const at = (scope: string) => <App remote={remote({ ...idle, history, viewer: { hello, status: { ...dashStatus, scope } as DashStatus } })} initialTab="graphs" />;
  const page = render(at(''));
  const can = (name: RegExp) => !(screen.getByRole('button', { name }) as HTMLButtonElement).disabled;
  fireEvent.click(screen.getByRole('button', { name: /^Showing: Newest run/ }));
  expect([can(/Earlier battle/), can(/Later battle/)]).toEqual([false, false]);
  asked = [];
  fireEvent.click(screen.getByRole('button', { name: /wave 800/ }));
  expect(asked.at(-1)?.[1]).toEqual({ scope: 'open', run: 'two' });
  // Its last battle is shown first: there is one before it, and none after.
  page.rerender(at('two'));
  expect([can(/Earlier battle/), can(/Later battle/)]).toEqual([true, false]);
  page.rerender(at('two#1'));
  expect([can(/Earlier battle/), can(/Later battle/)]).toEqual([false, true]);
  // The run the tool stands on is gone back to as that, and not opened as another.
  fireEvent.click(screen.getByRole('button', { name: /wave 95/ }));
  expect(asked.at(-1)?.[1]).toEqual({ scope: 'home' });
});

test('a battle picked is opened on its first view, the row said with it', () => {
  const frame = { type: 'view', show: { view: 14 }, blocks: [{ k: 'table', table: { cols: [{ title: 'battle', w: 6, right: false }], rows: [{ cells: [{ t: '2' }] }, { cells: [{ t: '1' }] }], keep: 'head' } }] };
  render(<App remote={remote({ ...running, viewer: { hello, status: dashStatus, view: frame as never } })} initialTab="graphs" />);
  fireEvent.change(screen.getByRole('combobox', { name: 'view' }), { target: { value: '14' } });
  asked = [];
  fireEvent.click(screen.getByRole('button', { name: /^Open battle/ }));
  expect(asked.length).toBe(1);
  expect(asked[0][0]).toMatchObject({ view: 9 });
  expect(asked[0][1]).toMatchObject({ scope: 'open', at: { view: 14, pick: 0 } });
});

test('a battle is said to be ended by what killed the tower, or by hand, and by nothing where that was not seen', () => {
  const ends = (endedBy: string) => {
    const shown = render(<App remote={remote({ ...idle, history: [run('r', now, { endedAt: 95, endedBy })] })} initialTab="history" />);
    fireEvent.click(screen.getByRole('button', { name: /Tier 7/ }));
    const text = shown.container.querySelector('.ended')!.textContent;
    shown.unmount();
    return text;
  };
  expect(ends('Ranged')).toBe('Ended at wave 95 by Ranged');
  for (const box of ['GAME STATS', 'TOURNAMENT STATS']) expect(ends(box)).toBe('Ended at wave 95, by hand');
  for (const unseen of ['main menu', 'nothing known for a minute']) expect(ends(unseen)).toBe('Ended at wave 95');
});

test('the graphs open on what the run earned, and on what there is when nothing was read of it', () => {
  const first = render(<App remote={remote(running)} initialTab="graphs" />);
  expect(asked[0][0]).toMatchObject({ view: 9 });
  // What is kept for the record is one group at the end, and the list of runs is History.
  expect([...document.querySelectorAll('optgroup')].map((each) => each.label)).toEqual(['Economy', 'Run', 'Wave data']);
  expect(screen.queryByText('All runs')).toBeNull();
  first.unmount();
  asked = [];
  render(<App remote={remote({ ...running, dashStatus: { ...dashStatus, hasStats: false } })} initialTab="graphs" />);
  expect(asked[0][0]).toMatchObject({ view: 5 });
});

test('a run says what it earned without being opened, and the oldest wait to be asked for', () => {
  const history = [run('two', now, { coinsValue: 9.88e9 }), ...Array.from({ length: 11 }, (_, at) => run(`r${at}`, now - 1000 * (at + 1)))];
  history[0].battles.push({ ...battle, id: 2, coinsValue: 1.24e9 } as (typeof history)[0]['battles'][0]);
  const { container } = render(<App remote={remote({ ...idle, history })} initialTab="history" />);
  const rows = () => [...container.querySelectorAll('.run-head')];
  expect(rows()[0].querySelector('strong')?.textContent).toBe('11.12B');
  expect(rows()[1].querySelector('strong')).toBeNull();
  expect(rows().length).toBe(10);
  fireEvent.click(screen.getByRole('button', { name: 'Show all 12 runs' }));
  expect(rows().length).toBe(12);
  expect(screen.queryByRole('button', { name: /Show all/ })).toBeNull();
});

// MARK: - Commands

const command = (more: Partial<SentCommand>): SentCommand => ({ id: 'c', type: 'pause', state: 'done', createdAt: Date.now(), updatedAt: Date.now(), ...more });

test('a command that is done goes from the screen though nothing else happens', () => {
  vi.useFakeTimers();
  const { container } = render(<App remote={remote({ ...idle, commands: [command({})] })} initialTab="history" />);
  expect(container.querySelectorAll('.toasts li').length).toBe(1);
  act(() => { vi.advanceTimersByTime(15_000); });
  // (It leaves: drawn a moment longer, going.)
  act(() => { vi.advanceTimersByTime(500); });
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
});

test('a command the Mac never answered is not waited for for ever', () => {
  expect(stillWaiting(command({ state: 'accepted', createdAt: Date.now() - 60_000 }))).toBe(true);
  expect(stillWaiting(command({ state: 'accepted', createdAt: Date.now() - 301_000 }))).toBe(false);
  expect(stillWaiting(command({ state: 'done' }))).toBe(false);
  const lost = command({ type: 'setCollect', args: { what: 'gems', on: false }, state: 'running', createdAt: Date.now() - 3_600_000 });
  const { container } = render(<App remote={remote({ ...running, commands: [lost] })} initialTab="start" />);
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
  expect(screen.queryByText('switching…')).toBeNull();
});

test('the toasts are listened to before there is anything in them', () => {
  const { container } = render(<App remote={remote(idle)} initialTab="history" />);
  expect(container.querySelector('.toasts [role="status"]')).not.toBeNull();
  expect(container.querySelector('.toasts [role="alert"]')).not.toBeNull();
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
});

test('a failure says so at once, and is sent again from its toast', () => {
  const failed = command({ type: 'setSpeed', args: { speed: 6 }, state: 'failed', message: 'sent 73 seconds ago: too old to act on' });
  const { container } = render(<App remote={remote({ ...running, commands: [failed] })} initialTab="history" />);
  expect(container.querySelector('.toasts [role="alert"]')?.textContent).toContain('Sent 73 seconds ago');
  fireEvent.click(screen.getByRole('button', { name: /^Try Game speed .* again$/ }));
  expect(sent).toEqual([['setSpeed', { speed: 6 }]]);
});

test('a command that asked first is not sent again from a toast', () => {
  render(<App remote={remote({ ...running, commands: [command({ type: 'endBattle', state: 'failed', message: 'no battle' })] })} initialTab="history" />);
  expect(screen.queryByRole('button', { name: /^Try / })).toBeNull();
});

test('a toast is dismissed by its name', () => {
  vi.useFakeTimers();
  const { container } = render(<App remote={remote({ ...running, commands: [command({ type: 'setSpeed', args: { speed: 6 }, state: 'failed' })] })} initialTab="history" />);
  fireEvent.click(screen.getByRole('button', { name: /^Dismiss Game speed/ }));
  act(() => { vi.advanceTimersByTime(500); });
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
});

test('a toast pointed at stays until it is let go', () => {
  vi.useFakeTimers();
  const { container } = render(<App remote={remote({ ...idle, commands: [command({})] })} initialTab="history" />);
  const toasts = container.querySelector('.toasts')!;
  fireEvent.pointerEnter(toasts, { pointerType: 'mouse' });
  act(() => { vi.advanceTimersByTime(20_000); });
  expect(container.querySelectorAll('.toasts li').length).toBe(1);
  fireEvent.pointerLeave(toasts, { pointerType: 'mouse' });
  act(() => { vi.advanceTimersByTime(4_000); });
  act(() => { vi.advanceTimersByTime(500); });
  expect(container.querySelectorAll('.toasts li').length).toBe(0);
});

// MARK: - The account

test('somebody who has been let in can sign out', () => {
  render(<App remote={{ ...remote(idle), user: { name: null, email: 'me@example.com' } }} />);
  expect(screen.queryByText('me@example.com')).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Account' }));
  expect(screen.getByText('me@example.com')).toBeTruthy();
  expect(screen.getByText(/Connected to mac/)).toBeTruthy();
  // Which build this phone has: the version, and the commit where there is one.
  expect(screen.getByText(/^This app: \d+\.\d+\.\d+/)).toBeTruthy();
  expect(signedOut).toBe(0);
  fireEvent.click(screen.getByRole('button', { name: 'Sign out' }));
  expect(signedOut).toBe(1);
});

test('the game speed widget can be turned off again, and is set up only where it is not', () => {
  const before = signedOut;
  render(<App remote={remote({ ...running, speedWidget: { placed: true, allowed: true, possible: true } })} />);
  fireEvent.click(screen.getByRole('button', { name: 'Account' }));
  expect(screen.queryByRole('button', { name: 'Set up the game speed widget' })).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Turn off the game speed widget' }));
  // (The app itself stays signed in.)
  expect([stopped, signedOut]).toEqual([1, before]);
});
