import { describe, expect, it } from 'vitest';
import { dayOf, daysBefore, logClock, timeOf, whenOf } from './clock';

const at = (text: string) => new Date(text).getTime();
const now = at('2026-12-13T16:00:00');

describe('the Mac app\'s clock', () => {
  it('writes a time on the system\'s 12 or 24 hours', () => {
    expect(timeOf(at('2026-12-13T15:15:00'), false)).toBe('15:15');
    expect(timeOf(at('2026-12-13T03:05:00'), false)).toBe('03:05');
    expect(timeOf(at('2026-12-13T15:15:00'), true)).toBe('3:15 PM');
    expect(timeOf(at('2026-12-13T00:05:00'), true)).toBe('12:05 AM');
    expect(timeOf(at('2026-12-13T12:00:00'), true)).toBe('12:00 PM');
  });

  it('says a day looking back from now', () => {
    expect(dayOf(at('2026-12-13T00:10:00'), now)).toBe('Today');
    expect(dayOf(at('2026-12-12T23:50:00'), now)).toBe('Yesterday');
    expect(dayOf(at('2026-12-09T08:00:00'), now)).toBe('Wed');
    expect(dayOf(at('2026-12-05T08:00:00'), now)).toBe('Dec 5');
    expect(dayOf(at('2025-12-05T08:00:00'), now)).toBe('Dec 5, 2025');
    expect(daysBefore(at('2026-12-12T23:59:00'), at('2026-12-13T00:01:00'))).toBe(1);
  });

  it('puts the two together, and keeps the logs to the second', () => {
    expect(whenOf(at('2026-12-12T15:15:00'), now, false)).toBe('Yesterday 15:15');
    expect(logClock(at('2026-12-13T09:04:07'))).toBe('09:04:07');
  });
});
