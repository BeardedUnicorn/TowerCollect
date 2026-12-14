import { describe, expect, it } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { differenceOf, perHourOf, tierOf, tiersIn, usualOn } from './runs';

const hour = 3_600_000;
const run = (id: string, tier: number, coins: number, hours: number, live = false): RunSummary => ({
  id, folders: [id], started: 0, lastAt: hours * hour, restarts: 0, live,
  battles: [{ id: 1, tier, firstWave: 1, lastWave: 1000 + coins, rows: 10, skipped: 0, began: 0, lastAt: hours * hour, coins: String(coins), coinsValue: coins, cells: '10', cellsValue: 10, gems: 2, upgradeLevels: 0, upgradeCost: 0 }],
});

describe('what the history says of a run', () => {
  it('gives its tier and its coins an hour of real time', () => {
    expect(tierOf(run('a', 6, 400, 4))).toBe(6);
    expect(perHourOf(run('a', 6, 400, 4))).toBe(100);
    // Too short to say what a tier earns.
    expect(perHourOf(run('b', 6, 400, 0.1))).toBeNull();
    expect(tierOf({ ...run('c', 6, 1, 1), battles: [] })).toBeNull();
  });

  it('takes the finished runs on a tier together, without the one compared', () => {
    const history = [run('live', 6, 900, 3, true), run('a', 6, 400, 4), run('b', 6, 800, 4), run('c', 7, 5000, 4)];
    const usual = usualOn(history, 6)!;
    expect(usual.runs).toBe(2);
    expect(usual.perHour).toBe(150);
    expect(usual.bestWave).toBe(1800);
    expect(usualOn(history, 6, 'a')?.perHour).toBe(200);
    expect(usualOn(history, 9)).toBeNull();
    expect(tiersIn(history)).toEqual([6, 7]);
  });

  it('says a figure beside what is usual', () => {
    expect(differenceOf(108, 100)).toMatchObject({ text: '▲ 8%', tone: 'good' });
    expect(differenceOf(88, 100)).toMatchObject({ text: '▼ 12%', tone: 'warn' });
    expect(differenceOf(101, 100)).toMatchObject({ text: '≈', tone: 'idle' });
    expect(differenceOf(100, 0)).toBeNull();
    // Out of all proportion to the usual: not a like figure, and nothing is said.
    expect(differenceOf(81, 4_800_000)).toBeNull();
    expect(differenceOf(4_800_000, 81)).toBeNull();
    expect(differenceOf(null, 100)).toBeNull();
  });
});
