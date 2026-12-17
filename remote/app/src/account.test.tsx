// The lab slots and a Dissonant run's worth, as they are drawn from what the Mac says.

import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, test } from 'vitest';
import { cleanup } from '@testing-library/react';
import { boostNews, forPhones, labNews, type Account } from '@towercollect/protocol/account';
import { DissonantWorth, Labs, labsStand, left, NextMoves } from './account';

afterEach(cleanup);

const now = 1_800_000_000_000, hour = 3_600_000;
const account: Account = {
  exportedAt: now - 60_000,
  labs: [
    { slot: 1, name: 'Golden Tower Bonus', level: 18, endsAt: now + 54 * hour, boost: 2, boostEndsAt: now + 12 * hour },
    { slot: 2, name: 'Workshop Enhancements', level: 1, endsAt: now + 5 * hour, boost: 3, boostEndsAt: now - hour },
  ],
  nextLabs: [{ name: 'Coins / Kill Bonus', level: 70, coins: 1_388_800, hours: 230, gain: 1.02e9 }],
  dissonant: [
    { tier: 7, tab: 'utility', wave: 2423, boost: 1.572, rows: [{ wave: 2500, gain: 0.0202, days: 16.6 }, { wave: 3000, gain: 0.1623, days: 2.1 }, { wave: 4500, gain: 0.7, days: 0.5 }, { wave: 5000, gain: 0.9142, days: 0.4 }] },
    { tier: 7, tab: 'weapons', wave: 0, boost: 1.007, rows: [{ wave: 1000, gain: 0.2376 }] },
    { tier: 7, tab: 'attack', wave: 5000, boost: 5 },
  ],
};

test('the labs say closed when the next is done, or that a slot stands idle, and open what each is at', () => {
  expect(labsStand(account.labs!, now)).toBe('next in 5h 00m');
  expect(labsStand([...account.labs!, { slot: 3 }], now)).toBe('1 idle');
  expect(labsStand(account.labs!, now + 6 * hour)).toBe('one is due');
  expect(left(54 * hour)).toBe('2d 6h');
  render(<Labs account={account} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^Labs/ }));
  expect(screen.getByText('Golden Tower Bonus 18')).toBeTruthy();
  expect(screen.getByText('x2 for 12h 00m')).toBeTruthy();
  // A speed-up that has ended is none.
  expect(screen.getByText('no speed-up')).toBeTruthy();
});

test('with no export read there are no labs to show', () => {
  const { container } = render(<><Labs account={null} now={now} /><Labs account={{ exportedAt: now }} now={now} /></>);
  expect(container.textContent).toBe('');
});

test('a Dissonant run says what it must beat, and what getting further would give', () => {
  const { container, rerender } = render(<DissonantWorth account={account} tier={7} tab="utility" />);
  expect(container.textContent).toContain('Best so far: wave 2,423, for x1.57 coins. A run that ends before it adds nothing.');
  expect(container.textContent).toContain('Wave 3,000+16% coinsmade up for in 2.1 days');
  expect(container.textContent).toContain('+70% coinsmade up for within a day');
  rerender(<DissonantWorth account={account} tier={7} tab="weapons" />);
  expect(container.textContent).toContain('None made without this tab on Tier 7 yet.');
  rerender(<DissonantWorth account={account} tier={7} tab="attack" />);
  expect(container.textContent).toContain('Nothing more is gained past wave 5,000.');
  rerender(<DissonantWorth account={account} tier={9} tab="attack" />);
  expect(container.textContent).toContain('No Dissonant run has been made on Tier 9 yet');
  // Which tab "as last time" is, only the game's box says.
  rerender(<DissonantWorth account={account} tier={7} tab="keep" />);
  expect(container.textContent).toBe('');
});

test('a slot first heard of idle is said, and one known to be is not said again', () => {
  const idle = { exportedAt: now, labs: [{ slot: 1 }] };
  expect(labNews(null, idle).map((each) => each.title)).toEqual(['TowerCollect: a lab slot stands idle']);
  expect(labNews(idle, { ...idle, exportedAt: now + hour })).toEqual([]);
  expect(labNews(account, null)).toEqual([]);
});

test('the speed-ups about to end are told an hour before the first, all of a night in one, and once', () => {
  const minute = 60_000;
  const lab = (slot: number, boost: number, end: number) => ({ slot, name: `Lab ${slot}`, level: 1, boost, boostEndsAt: end });
  const labs = [lab(1, 2, now + 5 * hour), lab(2, 3, now + 3 * hour), lab(3, 2, now + 11.5 * hour), { slot: 4 }, { slot: 5, name: 'Lab 5', level: 1 }];
  const of = (at: number, its = labs): Account => ({ exportedAt: at - minute, labs: its });
  // Three hours before the first, nothing.
  expect(boostNews(of(now), [], now)).toEqual({ news: null, told: [] });
  const at = now + 2 * hour;
  const { news, told } = boostNews(of(at), [], at);
  expect(news!.title).toBe('TowerCollect: 2 lab speed-ups end soon');
  // The one that ends first is named first; the third, over eight hours on, waits for its own.
  expect(news!.body).toMatch(/^x3 on Lab 2 at .+, x2 on Lab 1 at .+\.$/);
  // Told once, though the next export puts an end a minute later.
  expect(boostNews(of(at, [lab(1, 2, now + 5 * hour + minute), labs[1]]), told, at + 5 * minute).news).toBeNull();
  // One bought again ends a day later, and is told of then.
  const again = of(now + 26 * hour, [lab(2, 3, now + 27 * hour)]);
  expect(boostNews(again, told, now + 26 * hour).news!.title).toBe('TowerCollect: a lab speed-up ends soon');
  // An export hours old is not gone by: the game may be played on the phone, and they may have been bought again.
  expect(boostNews({ exportedAt: now - hour, labs }, [], at).news).toBeNull();
  expect(boostNews(null, [], now).news).toBeNull();
});

test('the next moves say what each costs, whether it is in hand, and how soon it has paid', () => {
  const moves: Account = {
    ...account, coinsPerDay: 126e9, hoursPerDay: 20.4, balances: { coins: 99.45e9, cells: 66_554 },
    nextLabs: [
      { name: 'Gold Bot - Duration', level: 1, coins: 86.8e9, hours: 41, gain: 1.05e9, paybackDays: 82.6, covered: true },
      { name: 'Coins / Kill Bonus', level: 70, coins: 1_388_800, hours: 104, gain: 1.06e9, paybackDays: 0, covered: true },
    ],
    nextBuys: [{ name: 'Coin Bonus enhancement 0 → 1', coins: 159e9, gain: 2.5e9, paybackDays: 23.3, covered: false, first: ['Workshop Enhancements lab'] }],
    boosts: { slots: [{ slot: 1, boost: 2 }, { slot: 2, boost: 3 }], cellsADay: 22_560, earned: 80_154 },
  };
  const { container, rerender } = render(<NextMoves account={moves} />);
  // Closed, it names the first that pays back within a month, not the one the list has first.
  const head = screen.getByRole('button', { name: /^Next moves/ });
  expect(head.textContent).toContain('Coins / Kill Bonus 70');
  fireEvent.click(head);
  const said = container.textContent!;
  expect(said).toContain('In hand: 99.45B coins');
  expect(said.indexOf('Coins / Kill Bonus 70', said.indexOf('In hand'))).toBeLessThan(said.indexOf('Slow to pay back'));
  expect(said.indexOf('Slow to pay back')).toBeLessThan(said.indexOf('Gold Bot - Duration 1'));
  expect(said).toContain('86.80B coins, in hand · made up for in 83 days');
  expect(said).toContain('159.00B coins, not in hand yet · made up for in 23 days');
  expect(said).toContain('First: Workshop Enhancements lab');
  expect(said).toContain('Your cells keep up x2 in slot 1, x3 in slot 2');
  // The first wave whose coins make up for the farm in under three days.
  expect(said).toContain('reaches wave 3,000 adds 16% coins for good, and makes up for the farm given up in 2.1 days');
  // On the phone the same, less what is in hand.
  rerender(<NextMoves account={forPhones(moves)} />);
  expect(container.textContent).not.toContain('In hand: ');
  expect(container.textContent).toContain('86.80B coins, in hand');
});

test('with nothing worked out there are no next moves, and an agent that says less is shown as it was', () => {
  const { container, rerender } = render(<><NextMoves account={null} /><NextMoves account={{ exportedAt: now }} /></>);
  expect(container.textContent).toBe('');
  rerender(<NextMoves account={{ exportedAt: now, nextLabs: account.nextLabs }} />);
  fireEvent.click(screen.getByRole('button', { name: /^Next moves/ }));
  expect(container.textContent).toContain('1.39M coins9d 14h in a slot without a speed-up');
  expect(screen.getByText('+1.02B a day')).toBeTruthy();
});
