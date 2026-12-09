import { render, screen } from '@testing-library/react';
import { expect, test } from 'vitest';
import type { AgentState, RemoteStatus, WidgetSummary } from '@towercollect/protocol';
import { standing } from '../App';
import { RemoteContext, emptyData, type Remote, type RemoteData } from '../remote';
import { History, TotalsCard } from './History';
import { Presets } from './Presets';

const now = 1_800_000_000_000;
const agent: AgentState = { online: true, lastSeen: now, host: 'mac', version: 1, capture: 'running' };
const status: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', startedAt: now - 60_000, updatedAt: now, tier: 7, wave: 1383, battle: 1,
  cashText: null, coinsText: null, coinsPerHour: null, wavesPerHour: null, gameSpeed: 5, autoRestart: true, cardPreset: 'DISSONANT',
  upgradePreset: null, gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true,
};
const widget: WidgetSummary = {
  run: null,
  today: { coins: 544.82e6, cells: 240, gems: 5, capturedMs: 2 * 3600_000 + 5 * 60_000, battles: 2 },
  week: { coins: 19.6e9, cells: 1450, gems: 19, capturedMs: 30 * 3600_000, battles: 9 },
  at: now,
};

function remote(data: Partial<RemoteData>): Remote {
  const actions = { send() {}, requestView() {}, leaveView() {}, signOut() {} };
  return { data: { ...emptyData, access: 'ok', connected: true, ...data }, actions, user: null };
}

test('the header says how the Mac and the capture stand', () => {
  expect(standing({ ...emptyData, connected: false })).toEqual({ tone: 'bad', text: 'No connection' });
  expect(standing({ ...emptyData, connected: true, agent: { ...agent, online: false, lastSeen: now - 120_000 } }, now).text).toBe('Mac offline · seen 2m ago');
  expect(standing({ ...emptyData, connected: true, agent: { ...agent, capture: 'none' } })).toEqual({ tone: 'idle', text: 'No capture running' });
  expect(standing({ ...emptyData, connected: true, agent, status })).toEqual({ tone: 'good', text: 'Tier 7 · Wave 1,383' });
  expect(standing({ ...emptyData, connected: true, agent, status: { ...status, state: 'paused' } }).tone).toBe('warn');
});

test('the totals card shows today and the week', () => {
  render(<TotalsCard widget={widget} />);
  expect(screen.getByText('544.82M')).toBeTruthy();
  expect(screen.getByText('19.60B')).toBeTruthy();
  expect(screen.getByText('2h 05m')).toBeTruthy();
  expect(screen.getByText('30h 00m')).toBeTruthy();
});

test('history waits to be heard before it says there are no runs', () => {
  const { rerender, container } = render(<RemoteContext.Provider value={remote({})}><History onOpen={() => {}} /></RemoteContext.Provider>);
  expect(screen.queryByText(/No runs yet/)).toBeNull();
  expect(container.querySelectorAll('.skeleton').length).toBe(2);
  rerender(<RemoteContext.Provider value={remote({ historyLoaded: true })}><History onOpen={() => {}} /></RemoteContext.Provider>);
  expect(screen.getByText(/No runs yet/)).toBeTruthy();
});

test('a card preset asked for in a battle is shown as waiting for the next', () => {
  const catalog = { cardPresets: ['Farm', 'DISSONANT'], cardPreset: 'DISSONANT', upgradePresets: [], tier: 7, updatedAt: now };
  render(<RemoteContext.Provider value={remote({ agent, status: { ...status, cardPresetNext: 'Farm' }, catalog })}><Presets /></RemoteContext.Provider>);
  expect(screen.getByText('next battle')).toBeTruthy();
  expect(screen.getByText('in use')).toBeTruthy();
  expect((screen.getByText('Farm').closest('button') as HTMLButtonElement).disabled).toBe(true);
});
