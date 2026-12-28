// The lab slots and a Dissonant run's worth, as they are drawn from what the Mac says.

import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, test } from 'vitest';
import { cleanup } from '@testing-library/react';
import { boostNews, forPhones, labNews, type Account } from '@towercollect/protocol/account';
import { DissonantWorth, Labs, labsStand, left, Milestones, Moves, NextMoves, Unlocks } from './account';
import { comingUp, dayAhead, toDoNow } from './upcoming';
import { GoalCard, goalWhen } from './GoalCard';
import { goalForPhones, goalStanding } from '@towercollect/protocol/plans';
import { vi } from 'vitest';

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
  expect(labNews(null, idle).map((each) => each.title)).toEqual(['A lab slot stands idle']);
  expect(labNews(idle, { ...idle, exportedAt: now + hour })).toEqual([]);
  expect(labNews(account, null)).toEqual([]);
});

test('the speed-ups about to end are told an hour before the first, all of a night in one, and once', () => {
  const minute = 60_000;
  const lab = (slot: number, boost: number, end: number) => ({ slot, name: `Lab ${slot}`, level: 1, boost, boostEndsAt: end });
  const labs = [lab(1, 2, now + 5 * hour), lab(2, 3, now + 3 * hour), lab(3, 2, now + 12.5 * hour), { slot: 4 }, { slot: 5, name: 'Lab 5', level: 1 }];
  const of = (at: number, its = labs): Account => ({ exportedAt: at - minute, labs: its });
  // Three hours before the first, nothing.
  expect(boostNews(of(now), [], now)).toEqual({ news: null, told: [] });
  const at = now + 2 * hour;
  const { news, told } = boostNews(of(at), [], at);
  expect(news!.title).toBe('Lab speed-ups end soon');
  // The one that ends first is named first; the third, over ten hours on, waits for its own.
  expect(news!.body).toMatch(/^The x3 on Lab 2 ends at .+, the x2 on Lab 1 at .+$/);
  // Told once, though the next export puts an end a minute later.
  expect(boostNews(of(at, [lab(1, 2, now + 5 * hour + minute), labs[1]]), told, at + 5 * minute).news).toBeNull();
  // One bought again ends a day later, and is told of then.
  const again = of(now + 26 * hour, [lab(2, 3, now + 27 * hour)]);
  expect(boostNews(again, told, now + 26 * hour).news!.title).toBe('A lab speed-up ends soon');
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
  expect(said).toMatch(/86\.80B coins, in hand.+?pays back in 83 days/);
  expect(said).toMatch(/1\.39M coins, in hand.+?pays back in under a day/);
  expect(said).toMatch(/159\.00B coins, not in hand yet.+?pays back in 23 days/);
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
  expect(container.textContent).toContain('1.39M coins9d 14h in a slot without a speed-uppays back in not worked out');
  expect(container.textContent).toContain('+1.02B a day');
});

// MARK: - What follows in each slot, what opens next, and what is coming up

const planned: Account = {
  ...account,
  labs: [...account.labs!, { slot: 3, name: 'Golden Tower Duration', level: 20, endsAt: now + 80 * hour }, { slot: 4 }],
  labPlan: [
    { slot: 1, name: 'Golden Tower Bonus', level: 19, startsAt: now + 54 * hour, endsAt: now + 357 * hour, coins: 5.97e9, gain: 952e6, paybackDays: 6.3 },
    { slot: 2, name: 'Death Wave Coin Bonus', level: 15, startsAt: now + 5 * hour, endsAt: now + 139 * hour, coins: 1.86e9 },
    { slot: 4, name: 'Death Wave Coin Bonus', level: 14, startsAt: now, endsAt: now + 127 * hour, coins: 1.32e9, gain: 466e6, paybackDays: 0.4 },
  ],
  balances: { coins: 106.58e9, cells: 70_914, stones: 669 },
  unlocks: [
    { kind: 'weapon', currency: 'stones', name: 'Ultimate Weapon 7', price: 1750, covered: false },
    { kind: 'workshop', currency: 'coins', name: 'Wall Health, Wall Rebuild', price: 500e6, covered: true },
  ],
};

test('each slot says what is worth most after its lab, what it costs, and how soon that is paid back', () => {
  const { container } = render(<Labs account={planned} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^Labs/ }));
  const said = container.textContent!;
  expect(said).toContain('then Golden Tower Bonus 19 · 5.97B coins · paid back 6 days after it finishes (around ');
  // A level the SDK has not ranked has no payback made up for it.
  expect(said).toContain('then Death Wave Coin Bonus 15 · 1.86B coins · payback not worked out');
  expect(said).toContain('worth most here: Death Wave Coin Bonus 14 · 1.32B coins · paid back within a day of finishing');
  expect(said).toContain('no lab is left for it that pays back in coins within 30 days');
});

test('what opens next has its price and what is short of it, on the Mac alone, and is not called advice', () => {
  const moves = { ...planned, nextLabs: account.nextLabs, sdkBehind: true };
  const { container, rerender } = render(<NextMoves account={moves} />);
  fireEvent.click(screen.getByRole('button', { name: /^Next moves/ }));
  expect(container.textContent).toContain('1,750 stones, 1,081 short');
  expect(container.textContent).toContain('cannot be changed or refunded');
  expect(container.textContent).toContain('500.00M coins, in hand');
  expect(container.textContent).toContain('What a Workshop unlock would add is not worked out');
  expect(container.textContent).toContain('The game is newer than TheTowerSDK was checked against');
  // Nothing of what is in hand leaves the Mac, the stones with it.
  expect(forPhones(moves)).not.toHaveProperty('balances');
  rerender(<NextMoves account={forPhones(moves)} />);
  expect(container.textContent).toContain('1,750 stones, not in hand yet');
  expect(container.textContent).not.toContain('short');
});

test('a milestone says what it pays and how far the best wave is from it, on a phone too', () => {
  const near: Account = { ...planned, nextLabs: account.nextLabs, milestones: [{ tier: 6, wave: 1500, best: 1622, reward: '40 Gems', reached: true }, { tier: 12, wave: 750, best: 747, reward: '15 Stones' }, { tier: 16, wave: 10, best: 0, reward: '1b Coins' }] };
  const { container } = render(<NextMoves account={forPhones(near)} />);
  fireEvent.click(screen.getByRole('button', { name: /^Next moves/ }));
  const said = container.textContent!;
  expect(said).toContain('Tier 6, wave 1,50040 Gemsreached: claim it in the gameto claim');
  expect(said).toContain('Tier 12, wave 75015 Stonesyour best is 747, 3 short99%');
  expect(said).toContain('no wave reached on this tier yet');
  expect(said).toContain('Whether a run would get that far is not worked out');
  // An agent of before says nothing of them.
  expect(render(<Milestones account={account} />).container.textContent).toBe('');
});

test('a lab done, and a slot that stands idle, are told with what is worth most there and its payback', () => {
  const before: Account = { exportedAt: now - hour, labs: [{ slot: 1, name: 'Damage', level: 5, endsAt: now - 1000 }] };
  const plan = [{ slot: 1, name: 'Death Wave Coin Bonus', level: 14, startsAt: now, endsAt: now + 58 * hour, coins: 1.32e9, paybackDays: 2.8 }];
  expect(labNews(before, { exportedAt: now, labs: [{ slot: 1 }], labPlan: plan })[0].body)
    .toBe('Damage 5 is done. Slot 1 stands idle. Worth most there: Death Wave Coin Bonus 14, 1.32B coins, paid back 3 days after it finishes; it cannot be undone.');
  expect(labNews(before, { exportedAt: now, labs: [{ slot: 1, name: 'Damage', level: 6 }], labPlan: plan })[0].body)
    .toBe('Damage 5 is done. Slot 1 goes on with Damage 6. After that, worth most there: Death Wave Coin Bonus 14, 1.32B coins, paid back 3 days after it finishes; it cannot be undone.');
});

test('what is coming up is in the order it comes, for seven days, and without what is past', () => {
  const battle = { words: 'Tier 7', leftMs: 2 * hour, wave: 4373, battles: 5 };
  const coming = comingUp({ account: planned, battle, standing: { league: 'Platinum' }, now });
  // An idle slot has no time: it is under Do now.
  expect(coming.map((each) => each.at)).toEqual([...coming.map((each) => each.at)].sort((a, b) => a - b));
  expect(coming.some((each) => each.title.includes('slot 4'))).toBe(false);
  expect(coming[0]).toMatchObject({ kind: 'battle', title: 'Tier 7 battle ends', about: true });
  expect(coming.find((each) => each.title === 'Golden Tower Bonus 18 is done')?.detail).toBe('slot 1 is free');
  // A Friday: Saturday's and Wednesday's both open within the week.
  expect(coming.filter((each) => each.kind === 'tournament').map((each) => new Date(each.at).getUTCDay())).toEqual([6, 3]);
  // What follows a lab is said once, with its slot under Labs.
  expect(coming.some((each) => /Death Wave Coin Bonus/.test(each.title + each.detail))).toBe(false);
  // The x3 ended an hour ago; a lab done in eight days is for next week.
  expect(coming.filter((each) => each.kind === 'boost').map((each) => each.title)).toEqual(['The x2 in slot 1 ends']);
  expect(comingUp({ account: { exportedAt: now, labs: [{ slot: 1, name: 'Damage', level: 5, endsAt: now + 8 * 24 * hour }] }, now }).some((each) => each.kind === 'lab')).toBe(false);
  expect(dayAhead(now + 24 * hour, now)).toBe('Tomorrow');
});

test('a tournament open is said to be entered by the export or by its result, and else not yet', () => {
  const saturday = Date.parse('2026-12-19T00:00:00.000Z'), at = saturday + 3 * hour;
  const line = (standing: object) => comingUp({ account: null, standing, now: at }).find((each) => each.kind === 'tournament')!;
  expect(line({})).toMatchObject({ title: 'The tournament closes', at: saturday + 24 * hour, detail: 'not entered yet' });
  expect(line({ joined: true }).detail).toBe('you have entered it');
  expect(line({ results: [{ number: 327, date: '2026-12-19T00:00:00.000Z', wave: 900, rank: 9 }] }).detail).toBe('you have entered it');
  expect(line({ results: [{ number: 326, date: '2026-12-16T00:00:00.000Z', wave: 1011, rank: 4 }] }).detail).toBe('not entered yet');
});

test('a lab is said to be done with its speed-ups kept up, and when it would be without', () => {
  const labs = [{ slot: 1, name: 'Golden Tower Bonus', level: 18, endsAt: now + 54 * hour, keptEndsAt: now + 22 * hour, boost: 2, boostEndsAt: now + 9 * hour }];
  const kept: Account = { exportedAt: now, labs };
  const line = (at: number) => comingUp({ account: kept, now: at }).find((each) => each.kind === 'lab')!;
  expect(line(now).at).toBe(now + 22 * hour);
  expect(line(now).detail).toMatch(/^slot 1 is free · .+ if the speed-ups lapse$/);
  // That time gone by and the lab still at work, they were let end: the later one is what is left.
  expect(line(now + 23 * hour)).toMatchObject({ at: now + 54 * hour, detail: 'slot 1 is free' });
  expect(labsStand(labs, now)).toBe('next in 22h 00m');
  const { container } = render(<Labs account={kept} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^Labs/ }));
  expect(container.textContent).toContain('if the speed-ups lapse');
  expect(container.textContent).toContain('with each speed-up bought again as it ends');
});

test('where no lab that pays back in coins is left, Labs Speed is said for what it does', () => {
  const plan = [{ slot: 1, name: 'Labs Speed', level: 58, startsAt: now, endsAt: now + 90 * hour, coins: 3_133_480, faster: 0.0093 }];
  expect(labNews(null, { exportedAt: now, labs: [{ slot: 1 }], labPlan: plan })[0].body)
    .toBe('Lab slot 1 has nothing in it. Worth most there: Labs Speed 58, 3.13M coins, makes every lab 0.9% faster, which nobody has worked out in coins; it cannot be undone.');
});

test('a buy says what it waits for, between what days it pays back, and comes first where it adds most', () => {
  const buy = { name: 'Coin Bonus enhancement 0 → 1', coins: 55e9, gain: 2.65e9, paybackDays: 20.8, paybackDaysAtMost: 41.7, covered: true, first: ['more than 50B spent on other Utility enhancements'], afterLab: 'Workshop Enhancements' };
  const moves: Account = { ...account, nextBuys: [buy], nextLabs: [
    { name: 'Golden Tower Bonus', level: 19, coins: 5.97e9, hours: 137, gain: 982e6, paybackDays: 6.1 },
    { name: 'Death Wave Coin Bonus', level: 14, coins: 1.32e9, hours: 58, gain: 480e6, paybackDays: 2.7 },
  ] };
  const { container, rerender } = render(<Moves account={moves} now={now} />);
  expect(container.textContent).toMatch(/55\.00B coins, in hand.+pays back in 21 to 42 days/);
  expect(container.textContent).toContain('after Workshop Enhancements, in a slot now and paid for: done in 5h 00m');
  expect(container.textContent!.indexOf('For coins alone')).toBeLessThan(container.textContent!.indexOf('Golden Tower Bonus 19'));
  // The next level of a lab that is in a slot cannot be begun yet; another's can.
  expect(container.textContent!.match(/not yet: level 18 is in slot 1/g)).toHaveLength(1);
  // And what the lab opens is said where the lab is done.
  expect(comingUp({ account: moves, now }).find((each) => each.title === 'Workshop Enhancements 1 is done')?.detail)
    .toContain('it opens Coin Bonus enhancement 0 → 1: 55.00B coins in all, +2.65B a day');
  // One not in hand is after the labs.
  rerender(<Moves account={{ ...moves, nextBuys: [{ ...buy, covered: false }] }} now={now} />);
  expect(container.textContent!.indexOf('For coins alone')).toBeGreaterThan(container.textContent!.indexOf('Golden Tower Bonus 19'));
  // Folded, the moves name a lab that can be begun.
  rerender(<NextMoves account={moves} />);
  expect(screen.getByRole('button', { name: /^Next moves/ }).textContent).toContain('Death Wave Coin Bonus 14');
});

test('a lab is said to be for good wherever it is named to be begun', () => {
  const { container } = render(<Labs account={planned} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^Labs/ }));
  // Once for the card: on every line, as it was until 2026-12-21, it was read on none.
  expect(container.textContent!.match(/A lab level cannot be undone/g)).toHaveLength(1);
  cleanup();
  const moves = render(<Moves account={planned} now={now} />);
  expect(moves.container.textContent!.match(/A lab level cannot be undone/g)).toHaveLength(1);
});

test('the paybacks say what they were reckoned with, and how far apart the runs behind it are', () => {
  const moves: Account = { exportedAt: now, nextLabs: account.nextLabs, coinsPerDay: 128.5e9, hoursPerDay: 18.7 };
  const { container, rerender } = render(<Moves account={{ ...moves, hoursOverDays: 5, coinsPerDayBand: [61.2e9, 138.2e9] }} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^How this is worked out/ }));
  expect(container.textContent).toContain('at 128.50B coins a day, by your middle run and 18.7 hours of battle a day (over the last 5 days).');
  expect(container.textContent).toContain('A lean run (one in four) makes under 61.20B a day, and a good one (one in four) over 138.20B');
  // From an agent of before, which counted the last day and sent no band.
  rerender(<Moves account={moves} now={now} />);
  expect(container.textContent).toContain("as earned in the last day's 18.7 hours of battle.");
  expect(container.textContent).not.toContain('A lean run');
});

test('speed-ups that a lean run does not pay for are said to be that near', () => {
  const slots = (boosts: number[]) => boosts.map((boost, index) => ({ slot: index + 1, boost }));
  const boosts = { slots: slots([2, 3]), cellsADay: 83_040, earned: 84_161, earnedLow: 38_400, leanSlots: slots([2, 2]) };
  const { container, rerender } = render(<Moves account={{ exportedAt: now, boosts }} now={now} />);
  expect(container.textContent).toContain('Your cells keep up x2 in slot 1, x3 in slot 2. After a lean run, only x2 in slot 1, x2 in slot 2.');
  fireEvent.click(screen.getByRole('button', { name: /^How this is worked out/ }));
  expect(container.textContent).toContain('A lean run (one in four) makes under 38.40K a day.');
  rerender(<Moves account={{ exportedAt: now, boosts: { ...boosts, earnedLow: 90_000 } }} now={now} />);
  expect(container.textContent).not.toMatch(/a lean run/i);
});

test('what has no worth worked out is named, with why', () => {
  render(<Moves account={{ exportedAt: now, nextLabs: account.nextLabs, unranked: [{ name: 'Module slot levels', why: 'no model here' }] }} now={now} />);
  fireEvent.click(screen.getByRole('button', { name: /^How this is worked out/ }));
  expect(screen.getByText('Module slot levels').parentElement!.textContent).toContain('no model here');
});

test('the stones have what they buy, and on the Mac how many tournaments the next weapon is away', () => {
  const gold = { name: 'Gold', prizes: [{ from: 1, to: 30, stones: 50, gems: 100 }] };
  const standing = { league: 'Gold', results: [{ number: 1, date: '2026-12-09T00:00:00.000Z', league: 'Gold', wave: 700, rank: 9 }, { number: 2, date: '2026-12-12T00:00:00.000Z', league: 'Gold', wave: 800, rank: 8 }] };
  const with_: Account = { ...planned, leagues: [gold], weapons: [{ name: 'Golden Tower', stats: [{ name: 'Cooldown', level: 4, stones: 64 }] }] };
  const { container, rerender } = render(<Unlocks account={with_} standing={standing} />);
  // 1,750 less the 669 in hand, at 50 a tournament.
  expect(container.textContent).toContain("about 22 more tournaments, at what your last 2 paid (50 stones each)");
  fireEvent.click(screen.getByRole('button', { name: /^Weapon levels/ }));
  expect(container.textContent).toContain('Cooldown to level 4: 64');
  expect(container.textContent).toContain('A level cannot be undone');
  // On a phone it would say how many stones there are.
  rerender(<Unlocks account={forPhones(with_)} standing={standing} />);
  expect(container.textContent).not.toContain('more tournaments');
});

test('all that is in hand is said on the Mac, and none of it on a phone', () => {
  const rich: Account = { exportedAt: now, nextLabs: account.nextLabs, balances: { coins: 101.9e9, cells: 44_325, stones: 179, gems: 470, medals: 28, bits: 139, keys: 0 } };
  const { container, rerender } = render(<Moves account={rich} now={now} />);
  expect(container.textContent).toContain('In hand: 101.90B coins, 44.33K cells, 179 stones, 470 gems, 28 medals, 139 bits, 0 keys.');
  rerender(<Moves account={forPhones(rich)} now={now} />);
  expect(container.textContent).not.toContain('In hand');
});

// MARK: - What waits to be done now, and what is being saved for

test('what waits to be done now is said with the one fact to do it by, and nothing that waits on something else', () => {
  const saturday = Date.parse('2026-12-19T00:00:00.000Z') + 3 * hour;
  const buy = { name: 'Coin Bonus enhancement 1 → 2', coins: 55e9, gain: 2.5e9, covered: true };
  const list = (account_: Account, more = {}) => toDoNow({ account: account_, now, ...more });
  expect(list(planned)).toEqual([{ kind: 'idle', title: 'Lab slot 4 stands idle', detail: 'Worth most there: Death Wave Coin Bonus 14 · 1.32B coins · paid back within a day of finishing' }]);
  expect(list({ exportedAt: now, nextBuys: [buy] }).map((each) => each.title)).toEqual(['Buy Coin Bonus enhancement 1 → 2']);
  // One that waits for a lab or for something else, or is not in hand, is not to be done now.
  for (const waits of [{ afterLab: 'Workshop Enhancements' }, { first: ['a lab'] }, { covered: false }]) expect(list({ exportedAt: now, nextBuys: [{ ...buy, ...waits }] })).toEqual([]);
  expect(toDoNow({ account: null, standing: {}, now: saturday })[0]).toMatchObject({ kind: 'tournament', start: true });
  expect(toDoNow({ account: null, standing: { joined: true }, now: saturday })).toEqual([]);
  expect(list({ exportedAt: now }, { goal: { name: 'Gold Bot', reached: true, coins: 86e9 } })).toEqual([{ kind: 'goal', title: 'You have the coins for Gold Bot', detail: '86.00B coins' }]);
});

test('only what is not in hand can be saved for, and what is saved for says so', () => {
  const save = vi.fn();
  const moves: Account = { exportedAt: now, nextLabs: [
    { name: 'Gold Bot - Duration', level: 1, coins: 186.8e9, hours: 41, gain: 1.05e9, paybackDays: 12, covered: false },
    { name: 'Coins / Kill Bonus', level: 70, coins: 1_388_800, hours: 104, gain: 1.06e9, paybackDays: 0, covered: true },
  ] };
  const { rerender } = render(<Moves account={moves} now={now} saving={{ goal: null, save }} />);
  expect(screen.getAllByRole('button', { name: 'Save for this' })).toHaveLength(1);
  fireEvent.click(screen.getByRole('button', { name: 'Save for this' }));
  expect(save).toHaveBeenCalledWith('Gold Bot - Duration 1', 186.8e9);
  rerender(<Moves account={moves} now={now} saving={{ goal: 'Gold Bot - Duration 1', save }} />);
  expect(screen.queryByRole('button', { name: 'Save for this' })).toBeNull();
  expect(screen.getByText('Saving for this')).toBeTruthy();
});

test('a goal is typed as the game writes coins, and a phone is told its days and not how much is there', () => {
  const send = vi.fn();
  const standing = goalStanding({ name: 'Gold Bot', coins: 200e9, setAt: now }, { exportedAt: now, balances: { coins: 100e9, cells: 0 }, coinsPerDayBand: [10e9, 50e9] });
  const { container, rerender } = render(<GoalCard goal={standing} actions={{ send } as never} online />);
  expect(screen.getByRole('progressbar').getAttribute('aria-valuenow')).toBe('50');
  expect(goalWhen(standing)).toMatch(/^Likely between .+ and .+\.$/);
  fireEvent.click(screen.getByRole('button', { name: 'Change' }));
  const coins = screen.getByLabelText('Coins');
  fireEvent.change(coins, { target: { value: 'a lot' } });
  expect((screen.getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(true);
  fireEvent.change(coins, { target: { value: '1.5t' } });
  fireEvent.click(screen.getByRole('button', { name: 'Save' }));
  expect(send).toHaveBeenCalledWith('setGoal', { goal: { name: 'Gold Bot', coins: 1.5e12 } });
  // Renamed with its figure left as the field wrote it, a goal keeps its coins to the last one.
  const exact = goalStanding({ name: 'Gold Bot', coins: 86_812_345_678, setAt: now }, { exportedAt: now, balances: { coins: 1e9, cells: 0 }, coinsPerDayBand: [10e9, 50e9] });
  rerender(<GoalCard goal={exact} actions={{ send } as never} online />);
  fireEvent.click(screen.getByRole('button', { name: 'Change' }));
  fireEvent.change(screen.getByLabelText('What for'), { target: { value: 'Golden Bot' } });
  fireEvent.click(screen.getByRole('button', { name: 'Save' }));
  expect(send).toHaveBeenLastCalledWith('setGoal', { goal: { name: 'Golden Bot', coins: 86_812_345_678 } });
  rerender(<GoalCard goal={goalForPhones(standing)} actions={{ send } as never} online />);
  expect(screen.queryByRole('progressbar')).toBeNull();
  expect(container.textContent).not.toContain('200');
});
