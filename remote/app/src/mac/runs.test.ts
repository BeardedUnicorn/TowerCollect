import { describe, expect, it } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { asItStands, differenceOf, gameLength, perHourOf, tierOf, tiersIn, usualOn } from './runs';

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

describe('a capture that took a battle over part-way', () => {
  const battle = { id: 1, tier: 7, firstWave: 838, lastWave: 1208, rows: 261, skipped: 78, began: 1_000_000, lastAt: 1_000_000 + 45 * 60_000, coins: '151', coinsValue: 151, cells: '323', cellsValue: 323, gems: 32, upgradeLevels: 0, upgradeCost: 0, realTime: '2h 15m 53s' };
  const taken = { id: 'r', folders: ['r'], started: 1_000_000, lastAt: 1_000_000 + 45 * 60_000, restarts: 0, live: true, battles: [battle] };

  it('reads the game\'s own lengths', () => {
    expect(gameLength('2h 15m 53s')).toBe(((2 * 60 + 15) * 60 + 53) * 1000);
    expect(gameLength('41m 0s')).toBe(41 * 60_000);
    expect(gameLength('')).toBeNull();
    expect(gameLength('soon')).toBeNull();
  });

  it('sets its coins against the whole battle, as the game does, not against the time the capture was there', () => {
    // 151 coins in the 45 minutes captured would be 201 an hour; the battle has run 2h 16m: 67.
    expect(Math.round(perHourOf(taken)!)).toBe(67);
  });

  it('lists the live run as the capture says it stands now', () => {
    const now = taken.lastAt + 4 * 60_000;
    const status = { tier: 7, wave: 1240, coinsEarned: 155, coinsEarnedText: '155', cellsEarned: 340 } as never;
    const stands = asItStands(taken, status, now);
    expect(stands.battles[0].lastWave).toBe(1240);
    expect(stands.battles[0].coinsValue).toBe(155);
    expect(stands.battles[0].cellsValue).toBe(340);
    // Four more minutes of the battle: 155 coins over 2h 19m 53s.
    expect(Math.round(perHourOf(stands)!)).toBe(66);
    // A finished run, or one the capture has not reached, is left as the history wrote it.
    expect(asItStands({ ...taken, live: false }, status, now)).toEqual({ ...taken, live: false });
    expect(asItStands(taken, { ...(status as object), wave: 900 } as never, now)).toBe(taken);
  });
});
