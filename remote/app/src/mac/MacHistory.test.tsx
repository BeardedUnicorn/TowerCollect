// The Mac app's history: every run listed, opened on the run the dashboard shows.

import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { MacHistory, shownRunOf } from './MacHistory';
import type { MacData } from './macRemote';

afterEach(cleanup);

const battle = (id: number, wave: number, coins: number) => ({ id, tier: 7, firstWave: 1, lastWave: wave, rows: wave, skipped: 0, began: 0, lastAt: 0, coins: `${coins}`, coinsValue: coins, cells: '12', cellsValue: 12, endedAt: wave, endedBy: 'Boss', gems: 2, upgradeLevels: 0, upgradeCost: 0 });
const run = (id: string, started: number, live = false): RunSummary => ({ id, folders: [id], started, lastAt: started + 3_600_000, battles: [battle(1, 100, 310), battle(2, 2243, 48_200)], restarts: 0, live });
// Newest first, as the app keeps them; more than the phone's first ten.
const history = Array.from({ length: 14 }, (_, index) => run(`2026-12-${String(14 - index).padStart(2, '0')}T08-00-00`, Date.UTC(2026, 11, 14 - index, 8), index === 0));

function remote(): Remote {
  return { data: { ...emptyData, access: 'ok', connected: true, history, historyLoaded: true }, actions: { send: vi.fn(), requestView: vi.fn(), leaveView: vi.fn(), verifyAgain: vi.fn(), allowSpeedWidget: vi.fn(), stopSpeedWidget: vi.fn(), signOut: vi.fn() }, user: null };
}
const picked = () => screen.getByRole('list', { name: 'runs' }).querySelector('[aria-current="true"]');

describe('the Mac app\'s history', () => {
  it('lists every run and opens on the newest', () => {
    render(<RemoteContext.Provider value={remote()}><MacHistory shown={null} onOpen={() => {}} /></RemoteContext.Provider>);
    const rows = within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    expect(rows.length).toBe(14);
    expect(picked()).toBe(rows[0]);
    expect(within(screen.getByLabelText('the run picked')).getByText('2 battles')).toBeTruthy();
  });

  it('opens on the run the dashboard shows, and says which it is', () => {
    render(<RemoteContext.Provider value={remote()}><MacHistory shown={history[9].id} onOpen={() => {}} /></RemoteContext.Provider>);
    const rows = within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    expect(picked()).toBe(rows[9]);
    expect(rows[9].textContent).toContain('Shown');
    expect(screen.getByRole('button', { name: 'Go to the dashboard' })).toBeTruthy();
  });

  it('shows the run picked, and opens it in the dashboard', () => {
    const onOpen = vi.fn();
    render(<RemoteContext.Provider value={remote()}><MacHistory shown={null} onOpen={onOpen} /></RemoteContext.Provider>);
    const rows = within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    fireEvent.click(rows[3]);
    expect(picked()).toBe(rows[3]);
    fireEvent.click(screen.getByRole('button', { name: 'Open in the dashboard' }));
    expect(onOpen).toHaveBeenCalledWith(history[3]);
    // The arrows go down and up the list.
    fireEvent.keyDown(screen.getByRole('list', { name: 'runs' }), { key: 'ArrowDown' });
    expect(picked()).toBe(rows[4]);
  });

  it('knows the run the dashboard shows by its tab, else the one being captured', () => {
    const data = (runs: Array<{ name: string; shown: boolean; live: boolean }> | null): MacData => ({
      link: { up: true }, agent: null, log: [], agentLog: [], events: [],
      frames: { hello: null, status: runs ? { runs } as never : null, panels: null, view: null, detail: null },
    });
    expect(shownRunOf(data([{ name: '12-05 08:00', shown: true, live: false }]), history)).toBe(history[9].id);
    expect(shownRunOf(data([{ name: '12-14 08:00', shown: true, live: true }]), history)).toBe(history[0].id);
    expect(shownRunOf(data(null), history)).toBe(history[0].id);
    expect(shownRunOf(data([{ name: 'elsewhere', shown: true, live: false }]), history)).toBeNull();
  });
});
