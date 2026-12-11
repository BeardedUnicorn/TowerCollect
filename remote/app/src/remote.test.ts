import { expect, test } from 'vitest';
import { frameReader } from './remote';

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
