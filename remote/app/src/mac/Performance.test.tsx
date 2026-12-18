import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import type { BuildStep } from '@towercollect/protocol/builds';
import { clockSetting } from './clock';
import { Performance } from './Performance';

const hour = 3_600_000, now = new Date(2026, 11, 18, 12).getTime();
const run = (index: number, more: Partial<BattleSummary> = {}): RunSummary => {
  const began = now - (12 - index) * 12 * hour;
  return {
    id: `r${index}`, folders: [`r${index}`], started: began, lastAt: began + 4 * hour, restarts: 0, live: false,
    battles: [{ id: 1, tier: 7, firstWave: 1, lastWave: 400, rows: 400, skipped: 0, began, lastAt: began + 4 * hour, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset: 'Farm', endedAt: 400, endedBy: 'Boss',
      course: Array.from({ length: 8 }, (_, at) => [(at + 1) * 50, (index + 1) * 1e9 * (at + 1), (at + 1) * 1800, (at + 1) * 5]),
      health: Array.from({ length: 8 }, (_, at) => [(at + 1) * 50 - 1, 1e9 * (at + 1), 16e9 * (at + 1), at === 7 ? 0 : 15e9 * (at + 1)]), ...more }],
  };
};
const history = [...Array.from({ length: 8 }, (_, index) => run(index)), run(8, { tier: 5, tournament: true, league: 'Gold', cardPreset: 'Tournament' }), run(9, { dissonant: 'Utility', cardPreset: 'DISSONANT', health: null }), run(10)].reverse();
const builds: BuildStep[] = [
  { folder: 'r0', at: now - 12 * 12 * hour + 60_000, set: { 'card/Cells': 6, 'workshop/Defense/Health': 3000 } },
  { folder: 'r4', at: now - 8 * 12 * hour + 60_000, set: { 'card/Cells': 7 } },
  { folder: 'r7', at: now - 5 * 12 * hour + 60_000, set: { 'workshop/Defense/Health': 3100 } },
];
const show = (more: Partial<Parameters<typeof Performance>[0]> = {}) => {
  const onOpen = vi.fn();
  render(<Performance history={history} loaded builds={builds} now={now} onOpen={onOpen} {...more} />);
  return onOpen;
};

describe('the Performance screen', () => {
  beforeEach(() => { window.localStorage.clear(); clockSetting.twelve = false; });
  afterEach(() => { cleanup(); clockSetting.twelve = null; });

  it('opens on the battles like the newest, each a line in every graph', () => {
    show();
    expect(screen.getByText(/Tier 7 · Farm cards · 9 battles since/)).toBeTruthy();
    for (const name of ['Coins per hour', 'Cells per hour', 'Total health', 'Current health', 'Health margin']) expect(screen.getByRole('figure', { name: `${name} by wave, 9 battles` })).toBeTruthy();
    expect(screen.getByRole('figure', { name: 'Wave reached, 9 battles' })).toBeTruthy();
  });

  it('is of a tournament\'s league, or of the Dissonant runs without a tab, when they are chosen, and keeps it', () => {
    show();
    const which = screen.getByRole('region', { name: 'which runs' });
    fireEvent.click(within(which).getByRole('button', { name: 'Tournaments' }));
    fireEvent.click(within(within(which).getByRole('group', { name: 'League' })).getByRole('button', { name: 'Gold' }));
    expect(screen.getByText(/Gold League · 1 battle since/)).toBeTruthy();
    fireEvent.click(within(which).getByRole('button', { name: 'Dissonant' }));
    fireEvent.click(within(within(which).getByRole('group', { name: 'Without' })).getByRole('button', { name: 'Utility' }));
    expect(screen.getByText(/Dissonant without Utility, every tier · 1 battle since/)).toBeTruthy();
    // No health was read in it, and each of its three graphs says so.
    expect(screen.getAllByText(/No reading of the tower's health was kept/)).toHaveLength(3);
    expect(JSON.parse(window.localStorage.getItem('towercollect.mac.performance.filter')!)).toMatchObject({ kind: 'dissonant', tab: 'utility' });
  });

  it('sets the runs before a change beside those from it on, with what else changed', () => {
    show();
    const changed = screen.getByRole('region', { name: 'what changed from battle to battle' });
    fireEvent.click(within(changed).getByRole('button', { name: /Cells card 6 → 7/ }));
    const beside = screen.getByRole('region', { name: 'the change picked' });
    // Runs 0 to 3 (1 to 4B in half an hour) and 4 to 7 with 10: the middle ones, an hour's.
    expect(within(beside).getByRole('row', { name: /Coins \/ hour/ }).textContent).toContain('5.00B14.00B');
    expect(within(beside).getByRole('row', { name: /Battles/ }).textContent).toBe('Battles45');
    expect(beside.textContent).toContain('1 other thing changed between them');
    expect(beside.textContent).toContain('Workshop Health 3,000 → 3,100');
    expect(beside.textContent).toContain('not cause');
    expect(within(screen.getByRole('list', { name: 'the lines' })).getAllByRole('listitem').map((each) => each.textContent)).toEqual(['Before the change4', 'From it on5']);
    fireEvent.click(within(beside).getByRole('button', { name: 'Show the runs together again' }));
    expect(screen.queryByRole('region', { name: 'the change picked' })).toBeNull();
  });

  it('has every battle in a table, at the wave chosen, and opens its run', () => {
    const onOpen = show();
    const table = screen.getByRole('region', { name: 'the battles, one by one' });
    fireEvent.change(screen.getByRole('slider', { name: 'At wave' }), { target: { value: '100' } });
    const newest = within(table).getAllByRole('row')[1];
    expect(newest.textContent).toContain('22.00B');
    expect(screen.getByRole('figure', { name: 'Coins / hour at wave 100, 9 battles' })).toBeTruthy();
    fireEvent.click(within(newest).getByRole('button'));
    expect(onOpen).toHaveBeenCalledWith('r10');
  });

  it('says so with no runs, while it waits, and where no build is known', () => {
    const { unmount } = render(<Performance history={[]} loaded={false} now={now} onOpen={() => {}} />);
    expect(screen.getByText('Waiting for the history…')).toBeTruthy();
    unmount();
    const none = render(<Performance history={[]} loaded now={now} onOpen={() => {}} />);
    expect(screen.getByText('No runs yet')).toBeTruthy();
    none.unmount();
    show({ builds: undefined });
    expect(screen.getByText(/What these battles were played with is not known/)).toBeTruthy();
  });
});
