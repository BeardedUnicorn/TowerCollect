// The one control that says which run the dashboard shows, and its list of them all.

import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { DashRunTab, RunSummary } from '@towercollect/protocol';
import { RunPicker, runName, runOfTab, tabTime } from './RunPicker';
import { runFacts } from './runs';

afterEach(() => { cleanup(); vi.restoreAllMocks(); });

/// The strip is looked at on the afternoon of the 9th: the 8th is yesterday, the 7th a Monday.
const now = new Date(2026, 11, 9, 16, 0).getTime();
const at = (month: number, day: number, hour: number, minute: number) => new Date(2026, month - 1, day, hour, minute).getTime();
const run = (id: string, started: number, live = false): RunSummary => ({ id, folders: [id], started, lastAt: started, battles: [], restarts: 0, live });
const history = [run('play320', at(12, 9, 15, 30), true), run('2026-12-08T23-00-15', at(12, 8, 23, 0)), run('2026-12-07T08-59-01', at(12, 7, 8, 59))];
const tabs = (shown: string): DashRunTab[] => [
  { name: '12-01 10:00', shown: false, live: false },
  { name: '12-07 08:59', shown: false, live: false },
  { name: '12-08 23:00', shown: false, live: false },
  { name: 'play320', shown: false, live: true },
].map((tab) => ({ ...tab, shown: tab.name === shown }));

describe('a run\'s name', () => {
  it('is written from its folder as the tool writes it', () => {
    // (DashboardProtocol.swift's runName.)
    expect(runName('2026-12-08T23-00-15')).toBe('12-08 23:00');
    expect(runName('/runs/out/2026-12-08T23-00-15')).toBe('12-08 23:00');
    expect(runName('out/play320')).toBe('play320');
    expect(runName('')).toBe('this run');
  });

  it('finds a tab\'s run in the history, and none where two have the name', () => {
    expect(runOfTab({ name: '12-08 23:00', shown: false, live: false }, history)?.id).toBe('2026-12-08T23-00-15');
    expect(runOfTab({ name: '12-01 10:00', shown: false, live: false }, history)).toBeNull();
    expect(runOfTab({ name: '12-08 23:00', shown: false, live: false }, [...history, run('2026-12-08T23-00-44', 0)])).toBeNull();
  });

  it('is read as a time: in this year, or the one before where this year\'s is yet to come', () => {
    expect(tabTime('12-08 23:00', now)).toBe(at(12, 8, 23, 0));
    expect(new Date(tabTime('12-30 10:00', now)!).getFullYear()).toBe(2025);
    expect(tabTime('play320', now)).toBeNull();
  });

  it('says what the history knows of a run in a line', () => {
    const known: RunSummary = { ...run('a', 0), battles: [{ id: 1, tier: 6, firstWave: 1, lastWave: 2017, rows: 2017, skipped: 0, began: 0, lastAt: 0, coinsValue: 19.2e6, gems: 0, upgradeLevels: 0, upgradeCost: 0 }] };
    expect(runFacts(known)).toBe('Tier 6 · wave 2,017 · 19.20M coins');
    expect(runFacts(run('b', 0))).toBe('');
  });
});

describe('the run shown', () => {
  const nobody = () => ({ show: vi.fn(), step: vi.fn(), openRun: vi.fn() });
  const opener = () => screen.getByRole('button', { name: /^the run shown/ });

  it('is named by its day and time, and the list has them all, the newest first, with what is known of each', () => {
    const known: RunSummary = { ...history[1], battles: [{ id: 1, tier: 6, firstWave: 1, lastWave: 2017, rows: 2017, skipped: 0, began: 0, lastAt: 0, coinsValue: 19.2e6, gems: 0, upgradeLevels: 0, upgradeCost: 0 }] };
    render(<RunPicker runs={tabs('play320')} history={[history[0], known, history[2]]} viewer={nobody()} now={now} />);
    expect(opener().textContent).toBe('Today 15:30');
    expect(screen.queryByRole('dialog')).toBeNull();
    fireEvent.click(opener());
    const rows = within(screen.getByRole('dialog', { name: 'the runs' })).getAllByRole('listitem').map((row) => row.textContent);
    expect(rows).toEqual(['Today 15:30', 'Yesterday 23:00Tier 6wave 2,01719.20M', 'Mon 08:59', 'Dec 1 10:00not in the history']);
    // The keyboard is on the run shown.
    expect(document.activeElement?.getAttribute('aria-current')).toBe('true');
  });

  it('is another by a click: the capture\'s by going home, one of the history by its id, and none that is in neither', () => {
    const viewer = nobody();
    const view = render(<RunPicker runs={tabs('play320')} history={history} viewer={viewer} now={now} />);
    fireEvent.click(opener());
    expect((screen.getByRole('button', { name: /^Dec 1 10:00/ }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: /^Yesterday 23:00/ }));
    expect(viewer.openRun).toHaveBeenCalledWith('2026-12-08T23-00-15');
    expect(screen.queryByRole('dialog')).toBeNull();
    view.rerender(<RunPicker runs={tabs('12-08 23:00')} history={history} viewer={viewer} now={now} />);
    fireEvent.click(opener());
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: /Today 15:30/ }));
    expect(viewer.step).toHaveBeenCalledWith('home');
  });

  it('is walked to by the arrows, and Escape shuts the list and asks for nothing', () => {
    const viewer = nobody();
    render(<RunPicker runs={tabs('play320')} history={history} viewer={viewer} now={now} />);
    fireEvent.click(opener());
    fireEvent.keyDown(document.activeElement!, { key: 'ArrowDown' });
    expect(document.activeElement?.textContent).toContain('Yesterday 23:00');
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.activeElement).toBe(opener());
    expect([viewer.step, viewer.openRun].some((each) => each.mock.calls.length > 0)).toBe(false);
  });

  it('is stepped to the one before and after, and not past either end; the list ends at the history', () => {
    const viewer = nobody(), onHistory = vi.fn();
    const view = render(<RunPicker runs={tabs('play320')} history={history} viewer={viewer} now={now} onHistory={onHistory} />);
    expect((screen.getByRole('button', { name: 'the run after' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'the run before' }));
    expect(viewer.step).toHaveBeenCalledWith('runBefore');
    view.rerender(<RunPicker runs={tabs('12-01 10:00')} history={history} viewer={viewer} now={now} onHistory={onHistory} />);
    expect((screen.getByRole('button', { name: 'the run before' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'the run after' }));
    expect(viewer.step).toHaveBeenCalledWith('runAfter');
    fireEvent.click(opener());
    expect(screen.getByRole('dialog').textContent).toContain('4 runs');
    fireEvent.click(screen.getByRole('button', { name: 'Open History' }));
    expect(onHistory).toHaveBeenCalled();
  });
});
