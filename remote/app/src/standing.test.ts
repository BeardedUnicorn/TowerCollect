import { expect, test } from 'vitest';
import type { AgentState, RemoteStatus } from '@towercollect/protocol';
import { emptyData, type RemoteData } from './remote';
import { offered, situation, standing, trouble } from './standing';

const now = 1_800_000_000_000;
const agent: AgentState = { online: true, lastSeen: now, host: 'mac', version: 1, capture: 'running' };
const status: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: 'out/x', startedAt: now - 60_000, updatedAt: now, tier: 7, wave: 1383, battle: 1,
  cashText: null, coinsText: null, coinsPerHour: null, wavesPerHour: null, gameSpeed: 5, autoRestart: true, cardPreset: 'Farm',
  upgradePreset: null, gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true,
};
const data = (part: Partial<RemoteData>): RemoteData => ({ ...emptyData, access: 'ok', connected: true, agent, status, ...part });

test('a run is running only while the tool is attached and has not stopped', () => {
  expect(situation(data({}))).toMatchObject({ link: 'online', attached: true, running: true, phase: 'running', driving: true });
  expect(situation(data({ status: { ...status, state: 'paused' } })).phase).toBe('paused');
  expect(situation(data({ status: { ...status, state: 'stopping' } })).phase).toBe('stopping');
  expect(situation(data({ status: { ...status, driving: false } }))).toMatchObject({ running: true, driving: false });
  // The last run's status is still in the database after its capture has gone.
  expect(situation(data({ agent: { ...agent, capture: 'none' } }))).toMatchObject({ attached: false, running: false, phase: 'none', status: null });
  expect(situation(data({ status: { ...status, state: 'stopped' }, agent: { ...agent, capture: 'none' } })).running).toBe(false);
});

test('a capture on its way is starting, whatever the last run left behind', () => {
  expect(situation(data({ agent: { ...agent, capture: 'starting' } }))).toMatchObject({ running: false, phase: 'starting', status: null });
  expect(situation(data({ status: null }))).toMatchObject({ attached: true, running: false, phase: 'starting' });
  expect(standing(data({ agent: { ...agent, capture: 'starting' } })).text).toBe('Starting a capture');
});

test('with no way to the Mac nothing is running, and the reason is given', () => {
  const offline = situation(data({ agent: { ...agent, online: false } }));
  expect(offline).toMatchObject({ link: 'offline', online: false, running: false, phase: 'none' });
  expect(trouble(offline)?.title).toBe('Mac offline');
  const cut = situation(data({ connected: false }));
  expect(cut.link).toBe('disconnected');
  expect(trouble(cut)?.title).toBe('No connection');
  expect(trouble(situation(data({})))).toBeNull();
});

test('a Mac that slept is not said to have been quit, and one that was quit is not said to sleep', () => {
  const body = (part: Partial<AgentState>) => trouble(situation(data({ agent: { ...agent, online: false, ...part } })))?.body;
  expect(body({ away: 'lost' })).toMatch(/went to sleep, ran out of battery or lost its network/);
  // The line of an agent that quits drops after it: both are left, and it was quit.
  expect(body({ quit: true, away: 'lost' })).toMatch(/was quit on the Mac, or its phone link was turned off/);
  // An older agent left no word of why.
  expect(body({})).toMatch(/agent on the Mac is not running/);
  // What an online agent's record still says of the last time is not gone by.
  expect(situation(data({ agent: { ...agent, away: 'lost' } })).gone).toBeNull();
});

test('the header says what matters most first', () => {
  expect(standing(data({ status: { ...status, recogniserFailing: true } }))).toEqual({ tone: 'bad', text: 'Text recognition failing · Tier 7 · Wave 1,383' });
  expect(standing(data({ status: { ...status, state: 'paused', recogniserFailing: true } })).text).toBe('Paused · Tier 7 · Wave 1,383');
  expect(standing(data({ status: { ...status, tier: null } })).text).toBe('Capturing');
});

test('the run\'s controls are offered by one rule: the tool\'s to set when it drives, and no tournament ended', () => {
  // A capture that drives the game: everything is offered.
  expect(offered(situation(data({})))).toMatchObject({ speed: true, autoRestart: true, collection: true, endBattle: true, endBattleWhy: null });
  // One that only watches: nothing is the tool's to set.
  expect(offered(situation(data({ status: { ...status, driving: false } })))).toMatchObject({ speed: false, autoRestart: false, collection: false, endBattle: false, endBattleWhy: null });
  // A tournament's battle is not ended, and the button says why; the rest is as it was.
  // Off while battles are queued, and said why: but not of a run that only watches.
  expect(offered(situation(data({})), true)).toMatchObject({ speed: true, autoRestart: false, autoRestartWhy: 'Off while battles are queued', endBattle: true });
  expect(offered(situation(data({ status: { ...status, driving: false } })), true).autoRestartWhy).toBeNull();
  const tournament = offered(situation(data({ status: { ...status, tournament: true } })));
  expect(tournament).toMatchObject({ speed: true, autoRestart: true, endBattle: false });
  expect(tournament.endBattleWhy).toMatch(/tournament/i);
  // Nor with no battle in hand: while one is waited for, and while the run stops. Paused, it is offered.
  for (const [state, may] of [['starting', false], ['stopping', false], ['paused', true]] as const) {
    expect(offered(situation(data({ status: { ...status, state } }))).endBattle).toBe(may);
  }
  // With no capture there is nothing to offer.
  expect(offered(situation(data({ status: null, agent: { ...agent, capture: 'none' } }))).endBattle).toBe(false);
});
