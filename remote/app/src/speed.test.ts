import { expect, test } from 'vitest';
import { speedShown, speedStep, speedStops, topAsked } from './speed';

test('the speed stepper stops at the halves and then at the top the game has, which is no half', () => {
  // 2026-12-27: with the speed perk the game stood at x6.1, one click over x6.0.
  expect(speedStops(6.1).slice(-3)).toEqual([5.5, 6, 6.1]);
  expect(speedStep(6, 6.1, true)).toBe(6.1);
  expect(speedStep(6.1, 6.1, false)).toBe(6);
  expect(speedStep(6.1, 6.1, true)).toBe(6.1);
  expect(speedShown(6.1, 6.1)).toBe('x6.1');
  // A battle without the perk goes no faster than x5.0, once the game has said so.
  expect(speedStops(5).at(-1)).toBe(5);
  expect(speedStep(5, 5, true)).toBe(5);
  expect(speedStep(0.5, 5, false)).toBe(0.5);
});

test('with the top not known the last stop asks for it, as more than there is', () => {
  expect(speedStops(null).slice(-2)).toEqual([6, topAsked]);
  expect(speedShown(topAsked, null)).toBe('top');
  expect(speedShown(6, undefined)).toBe('x6.0');
  // A run found at a top the tool has not said yet: a press either way is a stop, and not x5.6 or x6.6.
  expect(speedStep(6.1, null, false)).toBe(6);
  expect(speedStep(6.1, null, true)).toBe(topAsked);
});
