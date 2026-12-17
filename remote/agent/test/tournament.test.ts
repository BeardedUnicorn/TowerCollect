// An open tournament that has not been entered: when it is told of, and when it is not.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { tournamentNews, type TournamentLook, type TournamentTold } from '@towercollect/protocol/tournament';

const hour = 3_600_000, opened = Date.parse('2026-12-19T00:00:00.000Z');
const look = (at: number, more: Partial<TournamentLook> = {}): TournamentLook => ({ standing: { league: 'Platinum', joined: false }, exportedAt: at - 60_000, asked: false, playing: false, battle: 'Tier 7, wave 3,079', canEnter: true, ...more });

test('an open tournament is told of as it opens, and once more four hours before it closes', () => {
  let told: TournamentTold | null = null;
  const said: Array<[number, string]> = [];
  for (let at = opened - 2 * hour; at < opened + 30 * hour; at += 10 * 60_000) {
    const next = tournamentNews(look(at), told, at);
    told = next.told;
    if (next.news) said.push([(at - opened) / hour, next.news.title]);
  }
  // (The first export written after it opened is the one of ten past.)
  assert.deepEqual(said.map(([, title]) => title), ['TowerCollect: a tournament is open', 'TowerCollect: the tournament closes soon']);
  assert.ok(said[0][0] < 0.5 && said[1][0] === 20, JSON.stringify(said));
});

test('it says the league, when it closes and where the farm stands, and where it can be entered from', () => {
  const at = opened + hour;
  const body = (more: Partial<TournamentLook>) => tournamentNews(look(at, more), null, at).news!.body;
  assert.match(body({}), /^Platinum League: you have not entered it yet, and it closes at .+ on (Friday|Saturday|Sunday)\. The farm is at Tier 7, wave 3,079: Start enters the tournament after it\.$/);
  assert.match(body({ battle: null }), /Start enters it\.$/);
  assert.match(body({ canEnter: false, standing: { joined: false } }), /^You have not .* Enter it in the game\.$/);
});

test('one entered, asked for or being played is not told of, and an old export says nothing', () => {
  const at = opened + hour;
  const quiet = (more: Partial<TournamentLook>) => assert.equal(tournamentNews(look(at, more), null, at).news, null);
  quiet({ standing: { joined: true } });
  quiet({ standing: { results: [{ number: 327, date: '2026-12-19T00:00:00.000Z', wave: 900, rank: 9 }] } });
  quiet({ standing: null });
  quiet({ asked: true });
  quiet({ playing: true });
  quiet({ exportedAt: null });
  quiet({ exportedAt: at - 2 * hour });
  // Written before it opened: it says that none was entered, and means the last.
  quiet({ exportedAt: opened - 60_000 });
});
