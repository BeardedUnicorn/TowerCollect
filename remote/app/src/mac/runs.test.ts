import { describe, expect, it } from 'vitest';
import type { RunSummary } from '@towercollect/protocol';
import { asItStands, bestTier, differenceOf, gameLength, kindOf, kindWords, median, perHourAt, perHourOf, tabOf, tierFigures, tierOf, tiersIn, tournamentBest, usualAt, usualEnd, usualOn } from './runs';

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

  // Since the queue a sitting may go from one tier to another: until 2026-12-27 all of it was its last battle's tier.
  it('goes by the battle where a run was on two tiers: the best wave is the tier\'s own, and what is usual is of whole runs on it', () => {
    const one = run('q', 1, 5000, 4).battles[0], nine = { ...run('q', 9, 300, 2).battles[0], id: 2, began: 4 * hour, lastAt: 6 * hour };
    const queued: RunSummary = { ...run('q', 9, 0, 6), battles: [one, nine] };
    const history = [queued, run('a', 9, 400, 4)];
    expect(usualOn(history, 9)?.bestWave).toBe(1400);
    expect(usualOn(history, 9)?.runs).toBe(1);
    expect(usualOn(history, 9)?.perHour).toBe(100);
    // Tier 1 has its battle's wave, and no run that was on it throughout.
    expect(usualOn(history, 1)).toMatchObject({ bestWave: 6000, runs: 0, perHour: null });
  });

  it('takes the finished runs on a tier together, without the one compared', () => {
    const history = [run('live', 6, 900, 3, true), run('a', 6, 400, 4), run('b', 6, 800, 4), run('c', 7, 5000, 4)];
    const usual = usualOn(history, 6)!;
    expect(usual.runs).toBe(2);
    expect(usual.perHour).toBe(150);
    expect(usual.bestWave).toBe(1800);
    expect(usualOn(history, 6, { except: 'a' })?.perHour).toBe(200);
    expect(usualOn(history, 9)).toBeNull();
    expect(tiersIn(history)).toEqual([6, 7]);
  });

  const begun = (day: number, coins: number, hours = 4): RunSummary => ({ ...run(`d${day}`, 7, coins, hours), started: day * 24 * hour });

  it('is of the newest runs, so that a farm that has come to earn more is not set beside what it was', () => {
    // Ten runs at 100 an hour, then five at 300 and two at 500: the newest seven are of the last two kinds.
    const history = [...Array.from({ length: 10 }, (_, day) => begun(day, 400)), ...Array.from({ length: 5 }, (_, day) => begun(10 + day, 1200)), begun(15, 2000), begun(16, 2000)];
    const usual = usualOn(history, 7)!;
    expect(usual).toMatchObject({ runs: 7, perHour: 300, coins: 1200 });
    // In whatever order the history has them.
    expect(usualOn([...history].reverse(), 7)).toMatchObject({ runs: 7, perHour: usual.perHour, coins: usual.coins, length: usual.length });
    // A run picked is set beside those before it: the one of day 10 beside the ten at 100.
    expect(usualOn(history, 7, { except: 'd10', before: history[10].started })).toMatchObject({ runs: 7, perHour: 100 });
    // The first has none before it: no figure, and the best wave still said.
    expect(usualOn(history, 7, { except: 'd0', before: history[0].started })).toMatchObject({ runs: 0, perHour: null, coins: null, bestWave: 3000 });
  });

  it('leaves out a run too short to say, but for the best wave', () => {
    // Battles ended in their first wave (five of them on 2026-12-16) are no run's usual.
    const history = [begun(1, 400), begun(2, 800), begun(3, 2, 0.001), begun(4, 0, 0.001), begun(5, 5000, 0.1)];
    expect(usualOn(history, 7)).toMatchObject({ runs: 2, perHour: 150, coins: 600, bestWave: 6000 });
    expect(usualOn([begun(3, 2, 0.001)], 7)).toMatchObject({ runs: 0, perHour: null });
  });

  it('leaves out a run cut short by hand, unless there is no other', () => {
    const cut = (day: number, coins: number, endedBy: string): RunSummary => { const one = begun(day, coins); return { ...one, battles: one.battles.map((each) => ({ ...each, endedAt: each.lastWave, endedBy })) }; };
    expect(usualOn([cut(1, 400, 'Ranged'), cut(2, 4000, 'GAME STATS')], 7)).toMatchObject({ runs: 1, perHour: 100 });
    expect(usualOn([cut(2, 4000, 'GAME STATS')], 7)).toMatchObject({ runs: 1, perHour: 1000 });
  });

  it('puts the tiers side by side by the battles that fell to an enemy, and says what those were', () => {
    const fell = (day: number, tier: number, coins: number, endedBy: string, more = {}): RunSummary => { const one = begun(day, coins); return { ...one, battles: one.battles.map((each) => ({ ...each, began: one.started, lastAt: one.started + 4 * hour, tier, endedAt: 4000 + day, endedBy, ...more })) }; };
    const history = [
      ...[1, 2, 3].map((day) => fell(day, 7, 400 * day, day === 3 ? 'Boss' : 'Ranged')), fell(4, 7, 9999, 'GAME STATS'),
      fell(5, 6, 4000, 'Tank'), fell(6, 6, 90_000, 'Tank', { dissonant: 'Utility' }), fell(7, 6, 90_000, 'Tank', { tournament: true }),
    ];
    const tiers = tierFigures(history);
    expect(tiers).toMatchObject([
      { tier: 6, battles: 1, perHour: 1000, byHand: 0 },
      { tier: 7, battles: 3, perHour: 200, wave: 4002, byHand: 1, fell: [{ by: 'Ranged', times: 2 }, { by: 'Boss', times: 1, wave: 4003 }] },
    ]);
    // One battle is no reason to change tier: it is said, and the best is of the tier with three.
    expect(bestTier(tiers, 'perHour')).toMatchObject({ best: { tier: 7 }, hint: { tier: 6 } });
    expect(bestTier(tiers.slice(1), 'perHour')).toBeNull();
  });

  it('takes the middle one, and between the two in the middle of an even number', () => {
    expect([median([]), median([4]), median([9, 1, 2]), median([1, 2, 4, 90])]).toEqual([null, 4, 2, 3]);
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
  const dissonant = (id: string, tier: number, coins: number, tab: string): RunSummary => {
    const made = run(id, tier, coins, 4);
    return { ...made, battles: made.battles.map((battle) => ({ ...battle, dissonant: tab })) };
  };
  const tournament = (id: string, league: string, wave: number, rank: number | null, began = 0): RunSummary => {
    const made = run(id, 5, 100, 1);
    return { ...made, battles: made.battles.map((battle) => ({ ...battle, lastWave: wave, endedAt: wave, tournament: true, league, rank, began })) };
  };

  it('keeps the kinds of run apart', () => {
    const history = [run('a', 6, 400, 4), dissonant('d1', 6, 900, 'Utility'), dissonant('d2', 6, 700, 'Utility'), dissonant('d3', 6, 1500, 'Attack'), tournament('t', 'Gold', 5000, 3)];
    // A usual battle's best is not a Dissonant run's, nor a tournament's.
    expect(usualOn(history, 6)).toMatchObject({ runs: 1, bestWave: 1400 });
    expect(usualOn(history, 6, { kind: { kind: 'dissonant', tab: 'utility' } })).toMatchObject({ runs: 2, bestWave: 1900 });
    expect(usualOn(history, 6, { kind: { kind: 'dissonant', tab: 'attack' } })).toMatchObject({ runs: 1, bestWave: 2500 });
    // With no tab said, every Dissonant run on the tier; with one never run, none.
    expect(usualOn(history, 6, { kind: { kind: 'dissonant' } })).toMatchObject({ runs: 3, bestWave: 2500 });
    expect(usualOn(history, 6, { kind: { kind: 'dissonant', tab: 'defense' } })).toBeNull();
    expect(usualOn(history, 6, { kind: kindOf(history[1]), except: 'd1' })).toMatchObject({ runs: 1, bestWave: 1700 });
    expect(usualOn(history, 5, { kind: { kind: 'tournament' } })).toBeNull();
  });

  it('names a kind, and knows a tab however it is said', () => {
    expect([tabOf('Utility'), tabOf('Ultimate Weapons'), tabOf('weapons'), tabOf('on'), tabOf('keep'), tabOf(null)]).toEqual(['utility', 'weapons', 'weapons', null, null, null]);
    expect(kindWords(kindOf(run('a', 6, 1, 1)), 6)).toBe('Tier 6');
    expect(kindWords(kindOf(dissonant('d', 6, 1, 'Ultimate Weapons')), 6)).toBe('Dissonant Tier 6 without Ultimate Weapons');
    expect(kindWords(kindOf(dissonant('d', 6, 1, 'Utility')), 6, 'plain')).toBe('Dissonant Tier 6');
    expect(kindWords(kindOf(dissonant('d', 6, 1, 'Utility')), 6, 'short')).toBe('Dissonant T6');
    expect(kindWords(kindOf(tournament('t', 'Gold', 1, 1)), 5)).toBe('Gold League');
  });

  it('finds the best of the tournaments: the highest league, the lowest rank, the highest wave', () => {
    expect(tournamentBest([run('a', 6, 400, 4)], null)).toBeNull();
    const history = [tournament('t1', 'Gold', 913, 5, 10), tournament('t2', 'Gold', 870, null, 20), tournament('t3', 'Silver', 990, 1, 5)];
    // The rank is of the highest league with one, a lower league's first place notwithstanding.
    expect(tournamentBest(history, null)).toEqual({ league: 'Gold', rank: { rank: 5, league: 'Gold' }, wave: { wave: 990, league: 'Silver' }, entered: 3, lastAt: 20 });
    // The game's export lists some too: one in both is counted once, and its rank is taken from either.
    const standing = { league: 'Gold', highestLeague: 'Platinum', results: [{ number: 1, date: '', league: 'Gold', wave: 870, rank: 3 }, { number: 2, date: '', league: 'Platinum', wave: 400, rank: 28 }] };
    expect(tournamentBest(history, standing)).toEqual({ league: 'Platinum', rank: { rank: 3, league: 'Gold' }, wave: { wave: 990, league: 'Silver' }, entered: 4, lastAt: 20 });
    // With no tournament played, the league the game says is still known.
    expect(tournamentBest([], { league: 'Gold' })).toMatchObject({ league: 'Gold', rank: null, wave: null, entered: 0 });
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

describe('a battle beside others at the same wave', () => {
  const battle = (more: object = {}) => ({ id: 1, tier: 7, firstWave: 1, lastWave: 400, rows: 400, skipped: 0, began: 1, lastAt: 2, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset: 'Farm', course: [[1, 0, 2], [100, 1e8, 1800], [200, 3e8, 3600], [400, 9e8, 7200]] as Array<[number, number, number]>, ...more });
  const run = (id: string, battles: object[], live = false) => ({ id, folders: [id], started: 1, lastAt: 2, restarts: 0, live, battles }) as never;

  it('reads a battle\'s coins an hour at a wave from its course, between the passes around it', () => {
    expect(perHourAt(battle(), 100)).toBe(1e8 / 0.5);
    // Half-way from wave 100 to 200: 2e8 coins in 2,700 seconds.
    expect(perHourAt(battle(), 150)).toBeCloseTo(2e8 / 0.75);
    expect(perHourAt(battle(), 400)).toBe(9e8 / 2);
    // Past its last pass, before its first (a capture that took it over later), or with no course: not known.
    expect(perHourAt(battle(), 401)).toBeNull();
    expect(perHourAt(battle({ course: [[300, 5e8, 5000], [400, 9e8, 7200]] }), 250)).toBeNull();
    expect(perHourAt(battle({ course: undefined }), 100)).toBeNull();
  });

  it('takes the middle one of the battles of the same tier, kind and cards that reached the wave', () => {
    const history = [
      run('a', [battle()]),
      run('b', [battle({ course: [[1, 0, 2], [200, 6e8, 3600]] })]),
      run('other cards', [battle({ cardPreset: 'Push' })]),
      run('another tier', [battle({ tier: 8 })]),
      run('dissonant', [battle({ dissonant: 'Utility' })]),
      run('no cards said', [battle({ cardPreset: null })]),
      // The run being captured: its earlier battle counts, the one in hand does not.
      run('live', [battle({ course: [[1, 0, 2], [200, 9e8, 3600]] }), battle({ course: [[1, 0, 2], [200, 1, 3600]] })], true),
    ];
    const asked = { tier: 7, kind: { kind: 'battle' as const }, cardPreset: 'Farm' };
    // At wave 200: 3e8, 6e8 and 9e8 an hour.
    expect(usualAt(history, { ...asked, wave: 200 })).toEqual({ battles: 3, perHour: 6e8 });
    // At wave 300 only the first has been.
    expect(usualAt(history, { ...asked, wave: 300 })).toEqual({ battles: 1, perHour: 6e8 / 1.5 });
    expect(usualAt(history, { ...asked, wave: 500 })).toBeNull();
    expect(usualAt(history, { ...asked, cardPreset: 'Rush', wave: 200 })).toBeNull();
    expect(usualAt(history, { ...asked, cardPreset: null, wave: 200 })).toBeNull();
    expect(usualAt(history, { ...asked, kind: { kind: 'dissonant', tab: 'utility' }, wave: 200 })).toEqual({ battles: 1, perHour: 3e8 });
    expect(usualAt(history, { ...asked, kind: { kind: 'dissonant', tab: 'attack' }, wave: 200 })).toBeNull();
  });

  it('takes the newest battles that reached the wave, and passes over those that did not', () => {
    const at = (began: number, coins: number, reached = 200) => battle({ began, course: [[1, 0, 2], [reached, coins, 3600]] });
    // Nine at 1e8 an hour, then seven at 5e8, with one between them that fell before wave 200.
    const history = [run('old', Array.from({ length: 9 }, (_, index) => at(index, 1e8))), run('new', [...Array.from({ length: 4 }, (_, index) => at(10 + index, 5e8)), at(14, 9e8, 90), ...Array.from({ length: 3 }, (_, index) => at(15 + index, 5e8))])];
    expect(usualAt(history, { tier: 7, kind: { kind: 'battle' }, cardPreset: 'Farm', wave: 200 })).toEqual({ battles: 7, perHour: 5e8 });
  });

  it('says when a battle ends by the ones like it at its wave, and nothing with under three to go by', () => {
    const fell = (began: number, endedAt: number, hours: number, endedBy = 'Fast') => battle({ began, endedAt, endedBy, realTime: `${hours}h 0m 0s`, course: [[1, 0, 0], [1000, 1e8, 3600], [endedAt, 5e9, hours * 3600]] });
    const asked = { tier: 7, kind: { kind: 'battle' as const }, cardPreset: 'Farm', wave: 1000 };
    const three = [fell(1, 4000, 6), fell(2, 4400, 7), fell(3, 3600, 5)];
    expect(usualEnd([run('a', three)], asked)).toEqual({ battles: 3, leftMs: 5 * 3_600_000, wave: 4000 });
    // One the player ended says nothing of when a battle falls, and nor does one that fell before this wave.
    expect(usualEnd([run('a', [...three.slice(0, 2), fell(4, 1200, 1.2, 'GAME STATS')])], asked)).toBeNull();
    expect(usualEnd([run('a', three)], { ...asked, wave: 3700 })).toBeNull();
    expect(usualEnd([run('a', three)], { ...asked, cardPreset: null })).toBeNull();
  });

  it('says how far apart two figures of the same thing are, however far', () => {
    expect(differenceOf(67, 3.2e9)).toBeNull();
    expect(differenceOf(67, 670, true)?.text).toBe('▼ 90%');
    expect(differenceOf(4.4651e8, 4e8, true)?.text).toBe('▲ 12%');
  });
});
