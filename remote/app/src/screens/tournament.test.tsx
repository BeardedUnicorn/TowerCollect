// What a tournament is played for, as Start says it.

import { cleanup, render } from '@testing-library/react';
import { afterEach, expect, test } from 'vitest';
import type { AccountLeague } from '@towercollect/protocol/account';
import { TournamentCard } from './Start';

afterEach(cleanup);

const leagues: AccountLeague[] = [
  { name: 'Gold', up: { to: 'Platinum', rank: 4 }, prizes: [{ from: 1, to: 4, stones: 60, gems: 200 }, { from: 5, to: 30, stones: 20, gems: 50 }] },
  { name: 'Platinum', up: { to: 'Champion', rank: 4 }, down: { to: 'Gold', rank: 25 }, prizes: [{ from: 1, to: 24, stones: 50, gems: 200 }, { from: 25, to: 30, stones: 20, gems: 100 }] },
];
const results = [
  { number: 326, date: '2026-12-16T00:00:00.000Z', league: 'Gold', wave: 1011, rank: 4 },
  { number: 327, date: '2026-12-19T00:00:00.000Z', league: 'Platinum', wave: 642, rank: 27 },
];

test('each result says what it was paid and where it went, and the league who goes up and down', () => {
  const monday = Date.parse('2026-12-21T12:00:00.000Z');
  const { container, rerender } = render(<TournamentCard standing={{ league: 'Gold', results }} leagues={leagues} now={monday} />);
  expect(container.textContent).toContain('rank 27 in Platinum · 20 stones, 100 gems · down to Gold');
  expect(container.textContent).toContain('rank 4 in Gold · 60 stones, 200 gems · up to Platinum');
  expect(container.textContent).toContain('The top 4 go up to Platinum. Nobody goes down.');
  rerender(<TournamentCard standing={{ league: 'Platinum', results }} leagues={leagues} now={monday} />);
  expect(container.textContent).toContain('Ranks 25 to 30 go down to Gold.');
  // From an agent that sends no leagues, the results as they were.
  rerender(<TournamentCard standing={{ league: 'Gold', results }} now={monday} />);
  expect(container.textContent).toContain('#327: wave 642, rank 27 in Platinum');
  expect(container.textContent).not.toContain('stones');
});

test('a rank in a tournament still open is not said to have been paid', () => {
  const { container } = render(<TournamentCard standing={{ league: 'Platinum', results }} leagues={leagues} now={Date.parse('2026-12-19T09:00:00.000Z')} />);
  expect(container.textContent).toContain('rank 27 in Platinum so far');
  expect(container.textContent).not.toContain('· down to Gold');
});
