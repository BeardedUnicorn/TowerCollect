// The dashboard's first view: which battle it is of, what is usual of battles like it, and how far it has come.

import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import type { BattleSummary, DashStatus, RunSummary } from '@towercollect/protocol';
import { Overview, battleShown, likeBefore, rangeOf } from './Overview';

afterEach(() => { cleanup(); window.localStorage.clear(); });

const day = 86_400_000;
/// A battle whose coins an hour are the same all the way: `rate` millions.
const battle = (rate: number, began: number, part: Partial<BattleSummary> = {}): BattleSummary => ({
  id: 1, tier: 7, firstWave: 1, lastWave: 600, rows: 600, skipped: 0, began, lastAt: began + 7_200_000, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset: 'Farm', realTime: '2h 0m 0s',
  endedAt: 600, endedBy: 'Boss', course: Array.from({ length: 12 }, (_, index) => [(index + 1) * 50, (index + 1) * 50 * rate * 1e6 / 300, (index + 1) * 600] as [number, number, number]),
  health: Array.from({ length: 12 }, (_, index) => [(index + 1) * 50, 1e9, 9e8, 5e8] as [number, number, number, number]), ...part,
});
const run = (id: string, battles: BattleSummary[], live = false): RunSummary => ({ id, folders: [id], started: battles[0].began, lastAt: battles[battles.length - 1].lastAt, battles, restarts: 0, live });
const before = [1, 2, 3, 4, 5].map((rate) => run(`2026-12-0${rate}T10-00-00`, [battle(rate * 100, rate * day)]));
const live = run('2026-12-09T10-00-00', [battle(300, 9 * day), battle(300, 9 * day + 9_000_000, { id: 2, lastWave: 300, endedAt: null, endedBy: null, realTime: null, course: battle(300, 0).course!.slice(0, 6) })], true);
const status = (head: string, shown = '12-09 10:00', isLive = true) => ({ runs: [{ name: shown, shown: true, live: isLive }], footer: { head } }) as unknown as DashStatus;

describe('the Overview', () => {
  it('is of the battle the tool shows, else of the run\'s last', () => {
    const history = [live, ...before];
    expect(battleShown(status(' battle 1 of 2 · 600 waves · '), history)?.battle.id).toBe(1);
    expect(battleShown(status(' 300 waves · '), history)?.battle.id).toBe(2);
    expect(battleShown(status('', '12-03 10:00', false), history)?.run.id).toBe('2026-12-03T10-00-00');
    // A finished run that the history has not is not told as the one being captured.
    expect(battleShown(status('', '11-01 10:00', false), history)).toBeNull();
  });

  it('goes by the battles like it that went before, and leaves the lowest and the highest out of five', () => {
    const history = [live, ...before, run('2026-12-08T10-00-00', [battle(9000, 8 * day, { cardPreset: 'Push' })]), run('2026-12-10T10-00-00', [battle(9000, 10 * day)])];
    const like = likeBefore(history, before[4], before[4].battles[0]);
    expect(like.length).toBe(4);
    const range = rangeOf([1, 2, 3, 4, 50].map((rate) => [[50, rate], [100, rate]]));
    expect(range).toEqual([{ wave: 50, low: 2, middle: 3, high: 4 }, { wave: 100, low: 2, middle: 3, high: 4 }]);
    // Two battles are no range.
    expect(rangeOf([[[50, 1], [100, 1]], [[50, 2], [100, 2]]])).toEqual([]);
  });

  it('draws the battle over the usual range, says to which wave, and how far it is from the best', () => {
    const { container } = render(<Overview status={status(' battle 2 · 300 waves · ')} history={[live, ...before]} wave={320} cardPreset="Farm" />);
    expect(screen.getByRole('img', { name: 'Coins an hour by wave, to wave 300, with the usual range of 6 battles' })).toBeTruthy();
    expect(container.querySelector('.overview-band')).not.toBeNull();
    expect(screen.getByLabelText('how far the battle has come').textContent).toContain('320of your best, 600');
    expect(screen.getByLabelText('how far the battle has come').textContent).toContain('Usually ends near wave 600');
    fireEvent.click(screen.getByRole('button', { name: 'At that wave' }));
    expect(screen.getByRole('button', { name: 'At that wave' }).getAttribute('aria-pressed')).toBe('true');
  });

  it('shows the usual range alone in a battle\'s first waves, and says what is awaited', () => {
    const young = run('2026-12-09T10-00-00', [battle(0, 9 * day, { lastWave: 12, endedAt: null, course: null, health: null })], true);
    const { container } = render(<Overview status={status(' 12 waves · ')} history={[young, ...before]} wave={12} />);
    expect(container.querySelector('.overview-band')).not.toBeNull();
    expect(container.querySelector('.overview-coins')?.textContent).toContain('starts after its first hundred waves');
    expect(container.querySelector('.overview-health')?.textContent).toContain('No health was kept by the wave in this battle yet');
    cleanup();
    render(<Overview status={null} history={[]} />);
    expect(screen.getByText('Nothing to set side by side yet')).toBeTruthy();
  });
});
