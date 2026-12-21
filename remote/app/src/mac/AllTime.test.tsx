// The history taken together, by the day: what the days shown come to, the days they are set
// beside, when a capture stopped, the wave each battle reached, and the view drawn from runs.

import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import type { ChangesAt } from '@towercollect/protocol/changes';
import { daysOf, localMidnight, type Day } from '@towercollect/protocol/days';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { AllTime, rangeOf, stoppedIn, sumOf, wavesReached } from './AllTime';
import { MacHistory } from './MacHistory';

afterEach(cleanup);
beforeEach(() => window.localStorage.clear());

const hour = 3_600_000;
/// Noon on 14 December 2026, by this machine's clock.
const now = new Date(2026, 11, 14, 12, 0, 0).getTime();
const midnight = localMidnight(now);
const dayBefore = (days: number) => { const at = new Date(midnight); return new Date(at.getFullYear(), at.getMonth(), at.getDate() - days).getTime(); };

const battle = (began: number, lastAt: number, more: Partial<BattleSummary> = {}): BattleSummary => ({
  id: 1, tier: 7, firstWave: 1, lastWave: 2000, rows: 2000, skipped: 0, began, lastAt, gems: 0, upgradeLevels: 0, upgradeCost: 0, endedAt: 2000, endedBy: 'Ranged', coinsValue: 1e6, cellsValue: 100, ...more,
});
const stamp = (at: number) => { const d = new Date(at), two = (n: number) => String(n).padStart(2, '0'); return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}T${two(d.getHours())}-${two(d.getMinutes())}-${two(d.getSeconds())}`; };
const run = (battles: BattleSummary[], more: Partial<RunSummary> = {}): RunSummary => ({
  id: stamp(battles[0].began), folders: [stamp(battles[0].began)], started: battles[0].began, lastAt: battles.at(-1)!.lastAt, battles, restarts: 0, live: false, ...more,
});

/// Forty days of runs: one battle a day from eight in the morning for six hours, each a little
/// further than the last; the tenth day back had its recording stopped for two hours and started again.
const history: RunSummary[] = Array.from({ length: 40 }, (_, index) => {
  const back = 39 - index, began = dayBefore(back) + 8 * hour, again = back === 10;
  return run([battle(began, began + 6 * hour, {
    coinsValue: (index + 1) * 1e6, cellsValue: 100 + index, gems: 2, lastWave: 2000 + index * 10, endedAt: 2000 + index * 10,
    ...(again ? { gaps: [[began + hour, began + 3 * hour] as [number, number]] } : {}),
  })], again ? { folders: [stamp(began), stamp(began + 3 * hour)], restarts: 1 } : {});
});

describe('the days taken together', () => {
  const { days } = daysOf(history, null, now);

  it('are every day from the first run to today', () => {
    expect(days.length).toBe(40);
    expect(days.at(-1)!.start).toBe(midnight);
  });

  it('come to their sum, with today counted only as far as now', () => {
    const sum = sumOf(days.slice(-2), now);
    expect(sum.coins).toBe(39e6 + 40e6);
    expect(sum.gems).toBe(4);
    expect(sum.ended).toBe(2);
    // Yesterday's six hours, and the four of today's that have been (eight to noon; the history says six: its battle is over).
    expect(sum.recordedMs).toBe(12 * hour);
    expect(sum.spanMs).toBe(24 * hour + 12 * hour);
  });

  it('a range is its days, set beside as many before them where there are as many', () => {
    expect(rangeOf(days, 14).shown.length).toBe(14);
    expect(rangeOf(days, 14).before.length).toBe(14);
    expect(rangeOf(days, 14).before.at(-1)!.end).toBe(rangeOf(days, 14).shown[0].start);
    // Thirty of forty days: only ten before them, which is not the same stretch to be set beside.
    expect(rangeOf(days, 30).before).toEqual([]);
    expect(rangeOf(days, 90).shown.length).toBe(40);
    expect(rangeOf(days, 'all')).toEqual({ shown: days, before: [] });
  });

  it('the longest stop of a day is said when it is an hour or more', () => {
    const stoppedDay = days.at(-11)!;
    expect(stoppedDay.restarts.length).toBe(1);
    // Recorded from eight to nine and from eleven to two: the longest stop is from two to midnight.
    expect(stoppedIn(stoppedDay, now)).toEqual([stoppedDay.start + 14 * hour, stoppedDay.end]);
    const whole: Day = { ...stoppedDay, stretches: [[stoppedDay.start, stoppedDay.end - 10 * 60_000]] };
    expect(stoppedIn(whole, now)).toBeNull();
    // Today is only as long as it has been.
    const today = days.at(-1)!;
    expect(stoppedIn({ ...today, stretches: [[today.start, today.start + hour]] }, now)).toEqual([today.start + hour, now]);
  });

  it('each battle that fell to an enemy has the wave it reached and its tier\'s best so far', () => {
    const more = [
      ...history,
      run([battle(dayBefore(2) + 20 * hour, dayBefore(2) + 21 * hour, { tier: 9, endedAt: 500, lastWave: 500 })]),
      // A tournament, a Dissonant run and a battle not seen to end are not a tier's waves.
      run([battle(dayBefore(1) + 20 * hour, dayBefore(1) + 21 * hour, { tournament: true, league: 'Gold', endedAt: 900, lastWave: 900 })]),
      run([battle(dayBefore(1) + 22 * hour, dayBefore(1) + 23 * hour, { dissonant: 'Utility', endedAt: 5000, lastWave: 5000 })]),
      run([battle(midnight + hour, midnight + 2 * hour, { endedAt: null, lastWave: 9000 })]),
      // Nor is one ended by hand, however far it was.
      run([battle(midnight + 2 * hour, midnight + 3 * hour, { endedAt: 9500, lastWave: 9500, endedBy: 'GAME STATS' })]),
    ];
    const reached = wavesReached(more, dayBefore(13));
    expect([...reached.keys()]).toEqual([7, 9]);
    expect(reached.get(7)!.length).toBe(14);
    expect(reached.get(7)!.at(-1)).toMatchObject({ wave: 2390, best: 2390, tier: 7 });
    expect(reached.get(9)).toMatchObject([{ wave: 500, best: 500 }]);
    // A battle before the days shown is not drawn, and its wave still counts toward the best.
    const lower = [run([battle(dayBefore(30), dayBefore(30) + hour, { endedAt: 4000, lastWave: 4000 })]), run([battle(dayBefore(1), dayBefore(1) + hour, { endedAt: 3000, lastWave: 3000 })])];
    expect(wavesReached(lower, dayBefore(13)).get(7)).toMatchObject([{ wave: 3000, best: 4000 }]);
  });
});

describe('the All time view', () => {
  it('draws the days shown: their figures together, the graphs by the day, the hours, and the waves', () => {
    const onPick = vi.fn();
    render(<AllTime history={history} live={null} now={now} onPick={onPick} />);
    expect(screen.getByRole('heading', { name: 'All time' })).toBeTruthy();
    // Thirty days at first: their coins together, and each day's part of the stretch.
    const sum = screen.getByLabelText('the 30 days shown, together');
    const thirty = Array.from({ length: 30 }, (_, index) => (index + 11) * 1e6).reduce((a, b) => a + b, 0);
    expect(within(sum).getByText('Coins').parentElement!.textContent).toContain('765.00M');
    expect(thirty).toBe(765e6);
    expect(within(sum).getByText('Battles ended').parentElement!.textContent).toContain('30');
    expect(within(sum).getByText('Battles ended').parentElement!.textContent).toContain('recording started again once');
    for (const title of ['Coins earned, 30 days', 'Cells earned, 30 days', 'Hours recorded, 30 days', 'Coins per hour of battle, 30 days']) expect(screen.getByLabelText(title)).toBeTruthy();
    // The last fourteen days hour by hour, the newest first; the day it stopped says so.
    const rows = within(screen.getByLabelText('when a capture was recording, day by day')).getAllByRole('listitem');
    expect(rows.length).toBe(14);
    expect(rows[0].getAttribute('aria-label')).toMatch(/^Today: recorded 6h 00m/);
    expect(rows[10].getAttribute('aria-label')).toMatch(/recorded 4h 00m; longest stop 10h 00m, from .* to .*; started again once$/);
    expect(screen.getByLabelText('the wave each battle reached').textContent).toContain('Tier 7');
    // A stretch of a day picks the run it is of: yesterday's one stretch, the run that began yesterday.
    fireEvent.click(within(rows[1]).getByRole('button'));
    expect(onPick).toHaveBeenLastCalledWith(history[38].id);
    // The day recording was started again has two stretches, both of the one run.
    expect(within(rows[10]).getAllByRole('button').length).toBe(2);
  });

  it('sets the tiers side by side, and does not go by one battle', () => {
    const six = run([battle(dayBefore(1) + 20 * hour, dayBefore(1) + 21 * hour, { tier: 6, endedAt: 5658, lastWave: 5658, endedBy: 'Tank', coinsValue: 9e9 })]);
    render(<AllTime history={[...history, six]} live={null} now={now} onPick={() => {}} />);
    const table = screen.getByLabelText('the tiers side by side');
    expect(within(table).getByText('Tier 6').parentElement!.textContent).toContain('1 too few to go by');
    expect(within(table).getByText('Tier 7').parentElement!.textContent).toContain('Ranged ×7');
    expect(table.textContent).toMatch(/Tier 7 makes most coins an hour \(.+\)\. Tier 6 made 9\.00B coins an hour in 1 battle: too few to go by\./);
  });

  it('goes back as far as is asked, and keeps what was asked', () => {
    const view = render(<AllTime history={history} live={null} now={now} onPick={() => {}} />);
    const ranges = screen.getByRole('group', { name: 'how far back' });
    expect(within(ranges).getByRole('button', { name: '30 days' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(within(ranges).getByRole('button', { name: '14 days' }));
    // Fourteen days, with the fourteen before them to be set beside: each figure says how it has moved.
    const sum = screen.getByLabelText('the 14 days shown, together');
    expect(within(sum).getByText('Coins').parentElement!.textContent).toMatch(/▲ \d+% vs the days before/);
    fireEvent.click(within(ranges).getByRole('button', { name: 'All' }));
    expect(screen.getByLabelText('the 40 days shown, together')).toBeTruthy();
    view.unmount();
    render(<AllTime history={history} live={null} now={now} onPick={() => {}} />);
    expect(screen.getByLabelText('the 40 days shown, together')).toBeTruthy();
  });

  it('says what was raised in the account, by the day, beside what the farm earned before and after', () => {
    const at = (daysAgo: number) => now - daysAgo * 24 * 3_600_000;
    const changes: ChangesAt[] = [
      { at: at(60), changes: [{ kind: 'lab', what: 'Too long ago', from: 1, to: 2 }] },
      { at: at(6), changes: [{ kind: 'weapon', what: 'Death Wave Cooldown', from: 0, to: 2 }, { kind: 'workshop', what: 'Defense', from: 0, to: 200 }] },
      { at: at(6) + 60_000, changes: [{ kind: 'weapon', what: 'Death Wave Cooldown', from: 2, to: 3 }, { kind: 'workshop', what: 'Defense', from: 0, to: 100 }, { kind: 'card', what: 'Ultimate Crit', from: 0, to: 1 }] },
      { at: at(0), changes: [{ kind: 'dissonant', what: 'Tier 7 without Utility', from: 2080, to: 2423 }, { kind: 'bonus', what: 'Relics', from: 1.16, to: 1.21 }] },
    ];
    render(<AllTime history={history} changes={changes} live={null} now={now} onPick={() => {}} />);
    const rows = within(screen.getByLabelText('what was raised in the account')).getAllByRole('listitem');
    // The newest first; two raises of one thing in a day are one; what is older than the days shown is not here.
    expect(rows.length).toBe(2);
    expect(rows[0].textContent).toContain('Tier 7 without Utility: wave 2,080 → 2,423');
    expect(rows[0].textContent).toContain('Relics x1.16 → x1.21');
    expect(rows[1].textContent).toContain('Death Wave Cooldown 0 → 3');
    expect(rows[1].textContent).toContain('Workshop Defense +300');
    expect(rows[1].textContent).toContain('Ultimate Crit card, new');
    // Nothing has been played since today's: only the older day has battles on both sides.
    expect(rows[0].textContent).not.toContain('/h before');
    expect(rows[1].textContent).toMatch(/\/h before, .+\/h after/);
  });

  it('has no list of changes where none is known', () => {
    render(<AllTime history={history} live={null} now={now} onPick={() => {}} />);
    expect(screen.queryByLabelText('what was raised in the account')).toBeNull();
  });

  it('says so where there is nothing yet', () => {
    render(<AllTime history={[]} live={null} now={now} onPick={() => {}} />);
    expect(screen.getByText('No runs yet')).toBeTruthy();
  });

  it('is the history\'s other view: chosen at its top, and kept', () => {
    const given = { data: { ...emptyData, access: 'ok', connected: true, history: [...history].reverse(), historyLoaded: true }, actions: { send: vi.fn() } } as unknown as Remote;
    const view = render(<RemoteContext.Provider value={given}><MacHistory shown={null} onOpen={() => {}} now={now} /></RemoteContext.Provider>);
    const modes = () => screen.getByRole('navigation', { name: 'the history\'s views' });
    expect(within(modes()).getByRole('button', { name: 'Runs' }).getAttribute('aria-current')).toBe('true');
    expect(screen.getByRole('list', { name: 'runs' })).toBeTruthy();
    fireEvent.click(within(modes()).getByRole('button', { name: 'All time' }));
    expect(screen.getByRole('heading', { name: 'All time' })).toBeTruthy();
    expect(screen.queryByRole('list', { name: 'runs' })).toBeNull();
    // Kept: the history opened again is where it was left.
    view.unmount();
    render(<RemoteContext.Provider value={given}><MacHistory shown={null} onOpen={() => {}} now={now} /></RemoteContext.Provider>);
    expect(screen.getByRole('heading', { name: 'All time' })).toBeTruthy();
    fireEvent.click(within(modes()).getByRole('button', { name: 'Runs' }));
    expect(screen.getByRole('list', { name: 'runs' })).toBeTruthy();
  });
});
