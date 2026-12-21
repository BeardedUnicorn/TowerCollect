// The Mac app's history: every run listed, opened on the run the dashboard shows.

import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { buildSteps } from '@towercollect/protocol/builds';
import { MacHistory, shownRunOf } from './MacHistory';
import type { MacData } from './macRemote';

afterEach(() => { cleanup(); window.localStorage.clear(); });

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

  it('lists a tier alone, and sets the run picked beside those before it on its tier', () => {
    // Three finished runs on Tier 7, one of them earning twice the others; two on Tier 9.
    const at = (day: number) => Date.UTC(2026, 11, day, 8);
    const on = (id: string, tier: number, coins: number, day: number): RunSummary => ({ id, folders: [id], started: at(day), lastAt: at(day) + 3_600_000, restarts: 0, live: false, battles: [{ ...battle(1, 1000, coins), tier }] });
    const mixed = [on('e', 9, 9000, 5), on('d', 7, 200, 4), on('c', 9, 9000, 3), on('b', 7, 100, 2), on('a', 7, 100, 1)];
    const given = remote();
    given.data = { ...given.data, history: mixed };
    render(<RemoteContext.Provider value={given}><MacHistory shown={null} onOpen={() => {}} /></RemoteContext.Provider>);
    const rows = () => within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    expect(rows().length).toBe(5);
    // A row says what the run earned an hour.
    expect(rows()[1].textContent).toContain('200/h');
    fireEvent.change(screen.getByLabelText('Tier', { selector: 'select' }), { target: { value: '7' } });
    expect(rows().length).toBe(3);
    expect(screen.getByText('3 of 5 runs')).toBeTruthy();
    // The newest of them is picked: it earned twice what the other two did.
    const detail = within(screen.getByLabelText('the run picked'));
    expect(detail.getAllByText('▲ 100% vs Tier 7').length).toBeGreaterThan(0);
    expect(detail.getByText(/beside the 2 runs before it on Tier 7/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Clear the filter' }));
    expect(rows().length).toBe(5);
    // Put in order by what they earned, the best stands first.
    fireEvent.change(screen.getByLabelText('Order', { selector: 'select' }), { target: { value: 'coins' } });
    expect(rows().map((each) => each.querySelector('strong')?.textContent)).toEqual(['9.00K', '9.00K', '200', '100', '100']);
    fireEvent.change(screen.getByLabelText('Order', { selector: 'select' }), { target: { value: 'newest' } });
  });

  it('sets a run beside those of its kind: a Dissonant run, a tournament', () => {
    const at = (day: number) => Date.UTC(2026, 10, day, 8);
    const of = (id: string, day: number, more: object, wave = 2000): RunSummary => ({ id, folders: [id], started: at(day), lastAt: at(day) + 4 * 3_600_000, restarts: 0, live: false, battles: [{ ...battle(1, wave, 1000), began: at(day), ...more }] });
    const kinds = [
      of('d2', 9, { dissonant: 'Utility' }), of('d1', 8, { dissonant: 'Utility' }), of('a', 7, { dissonant: 'Attack' }), of('u', 6, {}),
      of('t2', 5, { tournament: true, league: 'Gold', rank: 9, tier: 5 }, 700), of('t1', 4, { tournament: true, league: 'Gold', rank: 5, tier: 5 }, 913),
    ];
    const given = remote();
    given.data = { ...given.data, history: kinds };
    render(<RemoteContext.Provider value={given}><MacHistory shown={null} onOpen={() => {}} /></RemoteContext.Provider>);
    const rows = within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    const detail = () => screen.getByLabelText('the run picked');
    // The Dissonant run without Utility has one like it before it: not the one without Attack, nor the usual battle.
    expect(rows[0].textContent).toContain('Dissonant Tier 7');
    expect(detail().textContent).toContain('beside the Dissonant run before it on Tier 7 without Utility');
    fireEvent.click(rows[3]);
    expect(detail().textContent).not.toContain('beside');
    // A tournament has its rank and its wave, and the best of each.
    fireEvent.click(rows[4]);
    expect(detail().textContent).toContain('Gold League');
    expect(within(detail()).getByText('best 5 in Gold')).toBeTruthy();
    expect(within(detail()).getByText('best 913')).toBeTruthy();
    fireEvent.click(rows[5]);
    expect(within(detail()).getAllByText(/your best/).length).toBe(2);
  });

  it('sets two runs side by side, the longest battle of each, and another picked in the second one\'s place', () => {
    const builds = buildSteps([{ folder: history[1].id, at: 0, build: { 'card/Cells': 6 } }, { folder: history[0].id, at: 1, build: { 'card/Cells': 7 } }]);
    render(<RemoteContext.Provider value={remote()}><MacHistory shown={null} onOpen={() => {}} builds={builds} /></RemoteContext.Provider>);
    fireEvent.click(screen.getByRole('button', { name: 'Compare with…' }));
    const compared = () => screen.getByRole('region', { name: 'two runs side by side' });
    const rows = within(screen.getByRole('list', { name: 'runs' })).getAllByRole('button');
    // It is set beside the run before it of its kind, and the battles are the longest of each.
    expect(rows.map((each) => each.dataset.side).slice(0, 3)).toEqual(['a', 'b', undefined]);
    expect((within(compared()).getByLabelText('the battle of run A') as HTMLSelectElement).value).toBe('2');
    expect(within(compared()).getByRole('row', { name: /^Wave 2,243 2,243/ })).toBeTruthy();
    expect(compared().textContent).toContain('Cells card 6 → 7');
    fireEvent.click(rows[4]);
    expect(rows.map((each) => each.dataset.side).slice(0, 5)).toEqual(['a', undefined, undefined, undefined, 'b']);
    expect(compared().textContent).toContain('is not known');
    fireEvent.change(within(compared()).getByLabelText('the battle of run B'), { target: { value: '1' } });
    expect(within(compared()).getByRole('row', { name: /^Wave 2,243 100/ })).toBeTruthy();
    fireEvent.click(within(compared()).getByRole('button', { name: 'Done' }));
    expect(screen.getByLabelText('the run picked')).toBeTruthy();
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
