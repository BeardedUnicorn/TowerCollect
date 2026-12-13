import { describe, expect, it } from 'vitest';
import { sizeKey, steppedSize, textSizes } from './textSize';

describe('the size of the window\'s text', () => {
  it('steps through its sizes and stops at either end', () => {
    expect(steppedSize(1, 1)).toBe(1.1);
    expect(steppedSize(1, -1)).toBe(0.9);
    expect(steppedSize(textSizes.at(-1)!, 1)).toBe(textSizes.at(-1));
    expect(steppedSize(textSizes[0], -1)).toBe(textSizes[0]);
    expect(steppedSize(1.4, 0)).toBe(1);
    // A size it does not know is taken for the first.
    expect(steppedSize(1.33, 1)).toBe(1.1);
  });

  it('answers ⌘+, ⌘− and ⌘0, and no other key', () => {
    const press = (key: string, metaKey = true) => sizeKey({ key, metaKey, ctrlKey: false, altKey: false });
    expect(press('=')).toBe(1);
    expect(press('+')).toBe(1);
    expect(press('-')).toBe(-1);
    expect(press('0')).toBe(0);
    expect(press('1')).toBeNull();
    expect(press('=', false)).toBeNull();
  });
});
