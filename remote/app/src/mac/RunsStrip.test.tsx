// The runs along the top of the Mac app's dashboard: the run shown is the one in sight, and a run
// is a click away.

import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { DashRunTab, RunSummary } from '@towercollect/protocol';
import { RunsStrip, runFacts, runName, runOfTab, tabTime } from './RunsStrip';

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

describe('the runs along the top', () => {
  /// jsdom lays nothing out: each tab is given a place 100 wide, in a list 300 wide.
  function laidOut() {
    vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockImplementation(function (this: HTMLElement) { return this.classList.contains('mac-run') ? 100 : 0; });
    vi.spyOn(HTMLElement.prototype, 'offsetLeft', 'get').mockImplementation(function (this: HTMLElement) {
      return this.classList.contains('mac-run') ? [...this.parentElement!.querySelectorAll('.mac-run')].indexOf(this) * 100 : 0;
    });
    vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockImplementation(function (this: HTMLElement) { return this.classList.contains('mac-runs-list') ? 300 : 0; });
    const scrolled: Array<{ left: number; behavior: string }> = [];
    HTMLElement.prototype.scrollTo = function (options: unknown) { scrolled.push(options as { left: number; behavior: string }); } as typeof HTMLElement.prototype.scrollTo;
    return scrolled;
  }

  it('opens with the run shown in the middle, and follows it to another', () => {
    const scrolled = laidOut();
    const viewer = { show: vi.fn(), step: vi.fn(), openRun: vi.fn() };
    const view = render(<RunsStrip runs={tabs('play320')} history={history} viewer={viewer} now={now} />);
    // The capture's run is the last of four: its left edge at 300, set in the middle of 300.
    expect(scrolled.at(-1)).toEqual({ left: 200, behavior: 'auto' });
    expect(screen.getByRole('button', { name: /Today 15:30/ }).getAttribute('aria-current')).toBe('true');
    view.rerender(<RunsStrip runs={tabs('12-07 08:59')} history={history} viewer={viewer} now={now} />);
    expect(scrolled.at(-1)).toEqual({ left: 0, behavior: 'smooth' });
  });

  it('opens a run by a click: the capture\'s by going home, another by its id', () => {
    laidOut();
    const viewer = { show: vi.fn(), step: vi.fn(), openRun: vi.fn() };
    const view = render(<RunsStrip runs={tabs('play320')} history={history} viewer={viewer} now={now} />);
    fireEvent.click(screen.getByRole('button', { name: 'Yesterday 23:00' }));
    expect(viewer.openRun).toHaveBeenCalledWith('2026-12-08T23-00-15');
    // A run the history does not know cannot be opened by its name.
    expect((screen.getByRole('button', { name: 'Dec 1 10:00' }) as HTMLButtonElement).disabled).toBe(true);
    // The run shown is not asked for again.
    fireEvent.click(screen.getByRole('button', { name: /Today 15:30/ }));
    expect(viewer.step).not.toHaveBeenCalled();
    view.rerender(<RunsStrip runs={tabs('12-08 23:00')} history={history} viewer={viewer} now={now} />);
    fireEvent.click(screen.getByRole('button', { name: /Today 15:30/ }));
    expect(viewer.step).toHaveBeenCalledWith('home');
  });

  it('names each run by its day and time, with a rule where the day changes, and opens the history', () => {
    laidOut();
    const viewer = { show: vi.fn(), step: vi.fn(), openRun: vi.fn() };
    const onHistory = vi.fn();
    const view = render(<RunsStrip runs={tabs('play320')} history={history} viewer={viewer} now={now} onHistory={onHistory} />);
    expect([...view.container.querySelectorAll('.mac-run')].map((tab) => tab.textContent)).toEqual(['Dec 1 10:00', 'Mon 08:59', 'Yesterday 23:00', 'Today 15:30']);
    // Four runs on four days: a rule before each but the first.
    expect(view.container.querySelectorAll('.mac-run-day').length).toBe(3);
    fireEvent.click(screen.getByRole('button', { name: '4 runs' }));
    expect(onHistory).toHaveBeenCalled();
  });

  it('steps to the run before and after, and not past either end', () => {
    laidOut();
    const viewer = { show: vi.fn(), step: vi.fn(), openRun: vi.fn() };
    const view = render(<RunsStrip runs={tabs('play320')} history={history} viewer={viewer} now={now} />);
    expect((screen.getByRole('button', { name: 'the run after' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'the run before' }));
    expect(viewer.step).toHaveBeenCalledWith('runBefore');
    view.rerender(<RunsStrip runs={tabs('12-01 10:00')} history={history} viewer={viewer} now={now} />);
    expect((screen.getByRole('button', { name: 'the run before' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'the run after' }));
    expect(viewer.step).toHaveBeenCalledWith('runAfter');
  });
});
