import { expect, test } from 'vitest';
import { catalogOf, frameReader } from './remote';

test('a frame whose line has not changed is the same frame as before', () => {
  const frame = frameReader();
  const first = frame<{ wave: number }>('status', '{"wave":1}');
  expect(first).toEqual({ wave: 1 });
  // Heard again (another branch of the same snapshot changed): the very same object.
  expect(frame('status', '{"wave":1}')).toBe(first);
  // Another line is read anew, and each place keeps its own.
  expect(frame('status', '{"wave":2}')).toEqual({ wave: 2 });
  expect(frame('hello', '{"wave":2}')).not.toBe(frame('status', '{"wave":2}'));
  expect(frame('status', undefined)).toBeUndefined();
  expect(frame('status', 'not json')).toBeUndefined();
});

test('the catalog read from the database keeps the perks each upgrade preset names', () => {
  // As the database keeps it: a list by its places, and an empty one not at all.
  const kept = { upgradePresets: { 0: 'Farm', 1: 'Push' }, upgradePresetPerks: { 0: { preset: 'Farm', ban: { 0: 'A' }, rank: ['B', 'C'] }, 1: { preset: 'Push', rank: ['D'] } }, updatedAt: 5 };
  expect(catalogOf(kept as never)?.upgradePresetPerks).toEqual([{ preset: 'Farm', ban: ['A'], rank: ['B', 'C'] }, { preset: 'Push', ban: [], rank: ['D'] }]);
  expect(catalogOf(kept as never)?.upgradePresets).toEqual(['Farm', 'Push']);
  // Where no preset names any there is none, and no catalog is none.
  expect(catalogOf({ upgradePresets: ['Plain'] })?.upgradePresetPerks).toBeNull();
  expect(catalogOf(null)).toBeNull();
});
