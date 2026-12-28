import { expect, test } from 'vitest';
import type { SentCommand } from './remote';
import { describe, foremost, phaseWord, replyText, stayMs, toastsToShow } from './toastRules';

const now = 1_000_000_000;
let ids = 0;
const command = (more: Partial<SentCommand>): SentCommand => ({ id: 'c' + ++ids, type: 'pause', state: 'done', createdAt: now, updatedAt: now, ...more });

test('sending, received and working are one step, and a command not sent for a while says so', () => {
  for (const state of ['pending', 'accepted', 'running'] as const) {
    const [toast] = toastsToShow([command({ state })], now);
    expect(toast.phase).toBe('working');
    expect(phaseWord(toast, now)).toBe('Working');
  }
  const [unsent] = toastsToShow([command({ state: 'pending', createdAt: now - 6_000 })], now);
  expect(phaseWord(unsent, now)).toBe('Waiting to send');
  const [heard] = toastsToShow([command({ state: 'accepted', createdAt: now - 6_000 })], now);
  expect(phaseWord(heard, now)).toBe('Working');
});

test('only the newest command of each control is said', () => {
  // Newest first, as the app keeps them.
  const shown = toastsToShow([
    command({ type: 'setSpeed', args: { speed: 6 }, state: 'running' }),
    command({ type: 'setSpeed', args: { speed: 4 }, state: 'done' }),
    command({ type: 'resume', state: 'done' }),
    command({ type: 'pause', state: 'failed' }),
    command({ type: 'setCollect', args: { what: 'gems', on: false } }),
    command({ type: 'setCollect', args: { what: 'demon', on: false } }),
  ], now, { most: 10 });
  // The oldest first.
  expect(shown.map((toast) => [toast.command.type, toast.command.args?.speed ?? toast.command.args?.what])).toEqual([
    ['setCollect', 'demon'], ['setCollect', 'gems'], ['resume', undefined], ['setSpeed', 6],
  ]);
});

test('a newer command hides an older one of its control even where the newer one is not said', () => {
  const failed = command({ type: 'setSpeed', state: 'failed' });
  const retried = command({ type: 'setSpeed', state: 'running' });
  expect(toastsToShow([retried, failed], now, { only: (each) => each.state === 'failed' })).toEqual([]);
});

test('a bare Done goes soon, a reply stays long enough to read, a failure two minutes from when it failed', () => {
  expect(stayMs(command({}))).toBe(4_000);
  expect(stayMs(command({ message: 'ok' }))).toBe(6_100);
  expect(stayMs(command({ message: 'x'.repeat(500) }))).toBe(15_000);
  expect(toastsToShow([command({ updatedAt: now - 4_100 })], now)).toEqual([]);
  // Sent long ago, failed just now: it is shown.
  const late = command({ state: 'failed', createdAt: now - 200_000, updatedAt: now - 1_000 });
  expect(toastsToShow([late], now)).toHaveLength(1);
  expect(toastsToShow([late], now + 120_000)).toEqual([]);
});

test('a command the Mac never answered is not waited for for ever', () => {
  expect(toastsToShow([command({ state: 'running', createdAt: now - 301_000 })], now)).toEqual([]);
});

test('held, what was shown stays; what had gone does not come back', () => {
  const done = command({ updatedAt: now - 3_000 });
  const old = command({ type: 'setSpeed', updatedAt: now - 30_000 });
  const held = { since: now, until: Infinity };
  expect(toastsToShow([done, old], now + 60_000, { held })).toEqual([expect.objectContaining({ command: done })]);
  // Let go, it stays a moment more.
  expect(toastsToShow([done], now + 60_000, { held: { since: now, until: now + 63_000 } })[0].expiresAt).toBe(now + 63_000);
});

test('a failure since the app was opened stays until it is dismissed, and one of before it goes as it did', () => {
  const failed = command({ state: 'failed', updatedAt: now - 1_000 });
  expect(toastsToShow([failed], now + 3_600_000, { since: now - 5_000 })).toHaveLength(1);
  expect(toastsToShow([failed], now + 3_600_000, { since: now - 5_000, hidden: new Set([failed.id]) })).toEqual([]);
  expect(toastsToShow([failed], now + 3_600_000, { since: now })).toEqual([]);
});

test('where one toast stands for all, a failure comes before what was done after it', () => {
  const done = command({ id: 'later', type: 'setSpeed', updatedAt: now });
  const failed = command({ id: 'earlier', type: 'pause', state: 'failed', updatedAt: now - 1_000 });
  expect(foremost(toastsToShow([done, failed], now))?.command.id).toBe('earlier');
  expect(foremost(toastsToShow([done], now))?.command.id).toBe('later');
  expect(foremost([])).toBeUndefined();
});

test('a failure can be sent again, unless it asked first', () => {
  const retry = (more: Partial<SentCommand>) => toastsToShow([command({ state: 'failed', ...more })], now)[0].retry;
  expect(retry({ type: 'setSpeed', args: { speed: 6 } })).toBe(true);
  expect(retry({ type: 'endBattle' })).toBe(false);
  expect(retry({ type: 'stopTool' })).toBe(false);
  expect(retry({ type: 'start', args: { kind: 'battle', when: 'now', tier: 7 } })).toBe(false);
  expect(retry({ type: 'start', args: { kind: 'battle', when: 'next', tier: 7 } })).toBe(true);
  expect(toastsToShow([command({ state: 'done' })], now)[0].retry).toBe(false);
});

test("the Mac's replies read as sentences", () => {
  expect(replyText('sent 73 seconds ago: too old to act on')).toBe('Sent 73 seconds ago: too old to act on');
  expect(replyText('  ')).toBeNull();
  expect(replyText(null)).toBeNull();
});

test('a battle taken out of the queue is said by its name', () => {
  expect(describe(command({ type: 'queueRemove', args: { id: 'a', name: 'Tier 9' } }))).toBe('Out of the queue: Tier 9');
  expect(describe(command({ type: 'queueRemove', args: { id: 'a' } }))).toBe('Take out of the queue');
});

test('a tournament start is said as one, and is not sent again from its toast', () => {
  const entry = command({ type: 'start', args: { kind: 'tournament', when: 'next', ticketGems: 200 }, state: 'failed' });
  expect(describe(entry)).toBe('Next: the tournament');
  expect(describe(command({ type: 'start', args: { kind: 'tournament', when: 'now' } }))).toBe('Enter the tournament');
  // It asked first (a ticket may be bought with gems): Try again would buy with no question.
  const [toast] = toastsToShow([entry], now);
  expect(toast.retry).toBe(false);
  // A battle started next, with nothing asked, may be tried again.
  const [battle] = toastsToShow([command({ type: 'start', args: { kind: 'battle', tier: 7, when: 'next' }, state: 'failed' })], now);
  expect(battle.retry).toBe(true);
});
