// Which battles are alike, what each had come to by the wave, and the battles before a change beside those after it.

import { describe, expect, it } from 'vitest';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import type { Build, BuildAt, PartKind } from '@towercollect/protocol/builds';
import { alike, battlesPlayed, beforeAndAfter, buildSaid, changeSaid, changesAmong, choicesOf, isFilter, like, pointsOf, settled, usualWave, valueAt, type Filter } from './likeRuns';

const hour = 3_600_000;
const battle = (more: Partial<BattleSummary> = {}): BattleSummary => ({ id: 1, tier: 7, firstWave: 1, lastWave: 400, rows: 400, skipped: 0, began: 1, lastAt: 2, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset: 'Farm', ...more });
/// Runs of a battle each, ten hours apart, with the build each was played with.
const runsOf = (given: Array<Partial<BattleSummary> & { build?: Build }>): { history: RunSummary[]; builds: BuildAt[] } => ({
  history: given.map(({ build: _build, ...more }, index) => {
    const began = (index + 1) * 10 * hour;
    return { id: `r${index}`, folders: [`r${index}`], started: began, lastAt: began + 5 * hour, restarts: 0, live: false, battles: [battle({ began, lastAt: began + 5 * hour, ...more })] };
  }),
  builds: given.flatMap(({ build }, index) => (build ? [{ folder: `r${index}`, at: (index + 1) * 10 * hour + 60_000, build }] : [])),
});
/// A course that earns `perHour` all along, a hundred waves an hour.
const steady = (perHour: number, waves = 400): BattleSummary['course'] => Array.from({ length: waves / 50 }, (_, at) => [(at + 1) * 50, perHour * (at + 1) / 2, (at + 1) * 1800, 10 * (at + 1)]);

describe('which battles are alike', () => {
  const { history } = runsOf([
    {}, { tier: 14, cardPreset: 'Push' }, { dissonant: 'Utility', cardPreset: 'DISSONANT' }, { dissonant: 'Ultimate Weapons', cardPreset: 'DISSONANT' },
    { tier: 5, tournament: true, league: 'Platinum', cardPreset: 'Tournament' }, { tier: 5, tournament: true, league: 'Gold', cardPreset: 'Tournament' }, { cardPreset: null }, {},
  ]);
  const all = battlesPlayed([...history].reverse(), []);
  const filter = (more: Partial<Filter>): Filter => ({ kind: 'battle', tier: null, league: null, tab: null, cards: null, ...more });
  const ids = (some: Filter) => alike(all, some).map((each) => each.run.id);

  it('takes a battle by its kind, its tier, its league, the tab it goes without and its cards', () => {
    // The oldest first, whatever order the history is in.
    expect(all.map((each) => each.run.id)).toEqual(['r0', 'r1', 'r2', 'r3', 'r4', 'r5', 'r6', 'r7']);
    expect(ids(like(all[7]))).toEqual(['r0', 'r7']);
    expect(ids(filter({ tier: 7 }))).toEqual(['r0', 'r6', 'r7']);
    expect(ids(filter({ kind: 'dissonant' }))).toEqual(['r2', 'r3']);
    expect(ids(filter({ kind: 'dissonant', tier: 7, tab: 'weapons' }))).toEqual(['r3']);
    expect(ids(filter({ kind: 'tournament', league: 'Gold' }))).toEqual(['r5']);
    expect(ids(filter({ kind: 'tournament' }))).toEqual(['r4', 'r5']);
  });

  it('offers what was recorded alone, and lets go of a choice that the kind chosen has not', () => {
    expect(choicesOf(all, filter({}))).toEqual({ tiers: [7, 14], leagues: [], tabs: [], cards: ['Farm', 'Push'] });
    expect(choicesOf(all, filter({ tier: 14 })).cards).toEqual(['Push']);
    expect(choicesOf(all, filter({ kind: 'dissonant' }))).toEqual({ tiers: [7], leagues: [], tabs: ['utility', 'weapons'], cards: ['DISSONANT'] });
    expect(choicesOf(all, filter({ kind: 'tournament' })).leagues).toEqual(['Gold', 'Platinum']);
    expect(settled(all, filter({ kind: 'dissonant', tier: 14, tab: 'attack', cards: 'Farm' }))).toEqual(filter({ kind: 'dissonant' }));
    expect(settled(all, filter({ tier: 14, cards: 'Push' }))).toEqual(filter({ tier: 14, cards: 'Push' }));
    expect(isFilter(filter({ tab: 'utility' })) && !isFilter({ kind: 'farm' }) && !isFilter('battle')).toBe(true);
  });
});

describe('a battle by the wave', () => {
  it('earned an hour in each stretch of waves, and over the run so far', () => {
    const one = battle({ course: [[50, 1e9, 3600, 10], [100, 4e9, 7200, 40], [103, 4.1e9, 7300, 41]] });
    // (Three waves' coins are no hour's: the last pass is left to the stretch that never came.)
    expect(pointsOf(one, 'coins')).toEqual([[50, 1e9], [100, 3e9]]);
    expect(pointsOf(one, 'coins', { perHour: 'soFar' }).slice(0, 2)).toEqual([[50, 1e9], [100, 2e9]]);
    expect(pointsOf(one, 'cells')).toEqual([[50, 10], [100, 30]]);
  });

  it('says nothing of a stretch too long to be at a wave: a battle taken over part-way', () => {
    const over = battle({ course: [[2700, 9e9, 18_000], [2750, 9.5e9, 18_360], [2800, 10e9, 18_720]] });
    expect(pointsOf(over, 'coins')).toEqual([[2700, null], [2750, 5e9], [2800, 5e9]]);
    expect(valueAt(pointsOf(over, 'coins'), 2725)).toBeNull();
    // A course with no cells says none.
    expect(pointsOf(over, 'cells')).toEqual([]);
  });

  it('has its health as it stood and at its least, with a break where nobody was reading it', () => {
    const one = battle({ health: [[49, 100, 1600, 800], [99, 200, 3200, 0], [600, 400, 6400, 6000]] });
    expect(pointsOf(one, 'total')).toEqual([[49, 100], [99, 200], [100, null], [600, 400]]);
    expect(pointsOf(one, 'current').map(([, value]) => value)).toEqual([800, 0, null, 6000]);
    expect(pointsOf(one, 'current', { current: 'last' })[0]).toEqual([49, 1600]);
    expect(pointsOf(one, 'margin')[0]).toEqual([49, 8]);
    expect(pointsOf(battle(), 'total')).toEqual([]);
  });

  it('is read between its points, and not before the first or past the last', () => {
    expect(valueAt([[50, 10], [100, 20]], 75)).toBe(15);
    expect(valueAt([[50, 10], [100, 20]], 100)).toBe(20);
    expect(valueAt([[50, 10], [100, 20]], 49)).toBeNull();
    expect(valueAt([[50, 10], [100, 20]], 101)).toBeNull();
    expect(valueAt([], 1)).toBeNull();
  });

  it('is set beside the others at the furthest wave three in four of them got to', () => {
    const { history } = runsOf([{ course: steady(1), lastWave: 420 }, { course: steady(1), lastWave: 910 }, { course: steady(1), lastWave: 2000 }, { lastWave: 5 }]);
    expect(usualWave(battlesPlayed(history, []))).toBe(400);
    expect(usualWave([])).toBe(50);
  });
});

describe('what changed, before and after', () => {
  const build = (more: Build = {}): Build => ({ 'card/Cells': 6, 'workshop/Defense/Health': 3300, 'relic/CoinBonus/Silver Badge': 0.05, ...more });
  const health = (total: number): BattleSummary['health'] => [49, 199, 349, 399].map((wave) => [wave, total, 1, 1]);
  const made = (perHour: number, with_: Build | undefined, more: Partial<BattleSummary> = {}) => ({ course: steady(perHour), health: health(perHour), build: with_, endedAt: 400, endedBy: 'Boss', ...more });

  it('lists what was other from one battle to the next, past one whose build is not known', () => {
    const { history, builds } = runsOf([made(1, build()), made(1, build()), made(1, undefined), made(1, build({ 'card/Cells': 7, 'relic/CoinBonus/Rainfall': 0.05 }))]);
    const changes = changesAmong(battlesPlayed(history, builds));
    expect(changes.map((each) => [each.id, each.changes.map(changeSaid)])).toEqual([['r3#1', ['Cells card 6 → 7', 'Rainfall relic, +5% coin bonus']]]);
  });

  it('says each kind of change in a few words', () => {
    const said = (kind: PartKind, what: string, from: number, to: number) => changeSaid({ key: '', kind, what, from, to });
    expect(said('card', 'Cash', 0, 7)).toBe('Cash card in, level 7');
    expect(said('card', 'Cash', 7, 0)).toBe('Cash card out');
    expect(said('workshop', 'Utility/Coins / Kill Bonus', 148, 149)).toBe('Workshop Coins / Kill Bonus 148 → 149');
    expect(said('workshop', 'Enhancement/Coin Bonus', 0, 1)).toBe('Enhancement Coin Bonus 0 → 1');
    expect(said('relic', 'BotRange/Magnet', 0, 1)).toBe('Magnet relic, +1m bot range');
    expect(said('lab', 'Labs Speed', 56, 57)).toBe('Labs Speed lab 56 → 57');
    expect(said('weapon', 'Black Hole unlocked', 0, 1)).toBe('Black Hole unlocked');
    expect(said('bot', 'Golden Bot/Cooldown', 5, 6)).toBe('Golden Bot Cooldown 5 → 6');
    expect(said('bot', 'Bot Bot/in use', 0, 1)).toBe('Bot Bot in');
    expect(said('guardian', 'Fetch/Find Chance', 15, 25)).toBe('Fetch chip Find Chance 15 → 25');
    expect(said('guardian', 'Summon/in use', 1, 0)).toBe('Summon chip out');
    expect(said('setting', 'Extra Orb range', 6, 7.21)).toBe('Extra Orb range 6 → 7.21');
    expect(buildSaid(build({ 'workshop/Enhancement/Health': 2 }))).toEqual({ cards: 1, cardLevels: 6, workshop: 3300, relics: 1, coinRelics: 0.05 });
  });

  it('sets the middle of the nearest five on each side beside each other, and says what else was raised', () => {
    const after = build({ 'card/Cells': 7 });
    const { history, builds } = runsOf([
      // (The first is a sixth before it, and is not one of the nearest five.)
      made(900, build()), made(1, build()), made(2, build()), made(3, build()), made(4, build()), made(5, build()),
      made(10, after), made(20, after), made(30, { ...after, 'lab/Labs Speed': 57 }, { endedBy: 'GAME STATS' }),
      // One that did not get to the wave is of neither side.
      made(99, after, { course: steady(99, 100), health: [[49, 99, 1, 1], [99, 99, 1, 1]] }),
    ]);
    const battles = battlesPlayed(history, builds);
    const beside = beforeAndAfter(battles, 'r6#1', 300)!;
    expect(beside.before).toMatchObject({ battles: 5, coins: 3, total: 3, reached: 400 });
    // Two of the three after it fell to an enemy: no wave is said of them.
    expect(beside.after).toMatchObject({ battles: 3, coins: 20, total: 20, reached: null });
    expect(beside.also.map(changeSaid)).toEqual(['Labs Speed lab 0 → 57']);
    expect(beforeAndAfter(battles, 'gone', 300)).toBeNull();
  });
});
