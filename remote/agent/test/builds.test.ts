// What `builds.ts` (at the root) says each battle was played with, and how the app finds a battle's own.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import { buildChanges, buildOf, buildsOf, buildSteps, type BuildAt } from '@towercollect/protocol/builds';
import { buildIn, copiesOf, madeAt } from '../../../builds.ts';

test('a battle is read from the first copy the game wrote in it, and not from the one kept as it started', () => {
  const files = [
    'b1-2026-12-14T01-05-00-000-start.json', 'b1-2026-12-14T01-15-00-000-rewrite.json', 'b1-2026-12-14T01-10-00-000-rewrite.json', 'b1-2026-12-14T07-00-00-000-end.json',
    'b2-2026-12-14T07-01-00-000-start.json', 'b2-2026-12-14T07-02-00-000-end.json', 'b10-2026-12-14T09-00-00-000-start.json', 'notes.txt',
  ];
  assert.deepEqual(copiesOf(files).sort(), [files[2], files[5], files[6]].sort());
  assert.equal(madeAt(files[0]), new Date(2026, 11, 14, 1, 5).getTime());
  assert.ok(Number.isNaN(madeAt('notes.txt')));
});

test('the steps between the builds come back to the builds', () => {
  const builds: BuildAt[] = [
    { folder: 'a', at: 1, build: { 'card/Cells': 6, 'card/Coins': 7, 'lab/Labs Speed': 56 } },
    { folder: 'a', at: 2, build: { 'card/Coins': 7, 'lab/Labs Speed': 57, 'relic/CoinBonus/Silver Badge': 0.05 } },
    { folder: 'b', at: 3, start: true, build: { 'card/Coins': 7, 'lab/Labs Speed': 57, 'relic/CoinBonus/Silver Badge': 0.05 } },
  ];
  const steps = buildSteps(builds);
  assert.deepEqual(steps[1], { folder: 'a', at: 2, set: { 'lab/Labs Speed': 57, 'relic/CoinBonus/Silver Badge': 0.05 }, gone: ['card/Cells'] });
  assert.deepEqual(steps[2], { folder: 'b', at: 3, start: true, set: {} });
  assert.deepEqual(buildsOf(JSON.parse(JSON.stringify(steps))), builds);
  // Cards first, then the relics and the labs; a card taken out goes to nought.
  assert.deepEqual(buildChanges(builds[0].build, builds[1].build).map(({ kind, what, from, to }) => [kind, what, from, to]), [
    ['card', 'Cells', 6, 0], ['relic', 'CoinBonus/Silver Badge', 0, 0.05], ['lab', 'Labs Speed', 56, 57],
  ]);
});

const minute = 60_000;
const battle = (id: number, began: number, lastAt: number): BattleSummary => ({ id, tier: 7, firstWave: 1, lastWave: 100, rows: 1, skipped: 0, began, lastAt, gems: 0, upgradeLevels: 0, upgradeCost: 0 });

test("a battle's build is the first made in it, by the run's folders and the time", () => {
  const first = battle(1, 100 * minute, 200 * minute), second = battle(2, 203 * minute, 300 * minute), third = battle(3, 900 * minute, 901 * minute);
  const run: RunSummary = { id: 'a', folders: ['a', 'b'], started: 0, lastAt: 0, battles: [first, second, third], restarts: 1, live: false };
  const at = (folder: string, when: number, level: number): BuildAt => ({ folder, at: when * minute, build: { 'card/Cells': level } });
  // (Another run's folder at the same time is not this one's.)
  const builds = [at('z', 99, 1), at('a', 98, 2), at('b', 150, 3), at('b', 202, 4)];
  assert.deepEqual(buildOf(run, first, builds), { 'card/Cells': 2 });
  // The second's was made before its first row, after the first battle's last.
  assert.deepEqual(buildOf(run, second, builds), { 'card/Cells': 4 });
  assert.equal(buildOf(run, third, builds), null);
  // A copy made as it started may be of the battle before: one the game wrote in it, in a later folder, is taken first.
  const started: BuildAt = { ...at('a', 98, 2), start: true };
  assert.deepEqual(buildOf(run, first, [started, at('b', 150, 3)]), { 'card/Cells': 3 });
  assert.deepEqual(buildOf(run, first, [started]), { 'card/Cells': 2 });
});

test('an export that says little is a build of nothing', () => {
  assert.deepEqual(buildIn({}), {});
});

const chips = [0, 1, 2].flatMap(() => [0, 0, 0]);

test('a bot, a chip and the Extra Orbs are named by their stats, in the order the save has them in', () => {
  const preset = (active: boolean, levels: number[]) => [{ unlocked: active, active, levels, selectedLevels: levels, plusUnlocked: false, plusLevel: 0 }];
  // As the export of 2026-12-26 has them: the Golden Bot's levels are saved as Bonus, Range, Cooldown, Duration.
  const build = buildIn({
    currentBotPreset: 0,
    flameBotPresets: preset(true, [0, 0, 0, 0]), thunderBotPresets: preset(false, [0, 0, 0, 0]), goldenBotPresets: preset(true, [6, 5, 1, 2]),
    amplifyBotPresets: preset(false, [0, 0, 0, 0]), botBotPresets: preset(false, [0, 0, 0, 0]),
    guardianUnlocked: true, inGuild: true, guardianChipSlot: [0, 6, -1], guardianChipUnlocked: Array.from({ length: 9 }, () => true),
    guardianChipLevel: [19, 3, 1, ...chips, 0, 0, 0, 0, 0, 0, 50, 25, 18, 23, 16, 0, 0, 0, 0],
    innerOrbDistance: 7.21399975,
  });
  const only = Object.fromEntries(Object.entries(build).filter(([key]) => /^(bot|guardian|setting)\//.test(key)));
  assert.deepEqual(only, {
    'bot/Flame Bot/in use': 1,
    'bot/Golden Bot/in use': 1, 'bot/Golden Bot/Duration': 2, 'bot/Golden Bot/Cooldown': 1, 'bot/Golden Bot/Bonus': 6, 'bot/Golden Bot/Range': 5,
    'guardian/Bounty/in use': 1, 'guardian/Bounty/Multiplier': 19, 'guardian/Bounty/Cooldown': 3, 'guardian/Bounty/Targets': 1,
    'guardian/Fetch/in use': 1, 'guardian/Fetch/Cooldown': 50, 'guardian/Fetch/Find Chance': 25, 'guardian/Fetch/Double Find Chance': 18,
    'setting/Extra Orb range': 7.21,
  });
});

test('a chip taken out is one change, and its stats are not each said to fall to nought', () => {
  const before = { 'guardian/Fetch/in use': 1, 'guardian/Fetch/Cooldown': 50, 'bot/Golden Bot/in use': 1, 'bot/Golden Bot/Bonus': 5 };
  const after = { 'guardian/Scout/in use': 1, 'guardian/Scout/Cooldown': 3, 'bot/Golden Bot/in use': 1, 'bot/Golden Bot/Bonus': 6 };
  assert.deepEqual(buildChanges(before, after).map(({ kind, what, from, to }) => [kind, what, from, to]), [
    ['bot', 'Golden Bot/Bonus', 5, 6], ['guardian', 'Fetch/in use', 1, 0], ['guardian', 'Scout/in use', 0, 1],
  ]);
});
