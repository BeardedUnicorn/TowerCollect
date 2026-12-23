// The Mac app's alerts: what has changed between two looks at the run, once each.

import { describe, expect, it } from 'vitest';
import type { MacAgentState, RemoteEvent, RemoteStatus } from '@towercollect/protocol';
import { emptyData, type RemoteData } from '../remote';
import { alertsBetween, menuState } from './alerts';
import type { MacData } from './macRemote';

const agent = (capture: MacAgentState['capture'], lastExit: string | null = null): MacAgentState => ({
  host: 'studio.local', capture, lastExit, startedCapture: true, tool: null, shown: null, phoneLink: { status: 'off' }, databaseUp: false, phonesOnline: 0, updatedAt: 1,
});
const look = (part: { capture?: MacAgentState['capture']; lastExit?: string; events?: RemoteEvent[]; failing?: boolean }): { data: RemoteData; mac: MacData } => ({
  data: { ...emptyData, status: { recogniserFailing: part.failing ?? false } as RemoteStatus },
  mac: { link: { up: true }, agent: agent(part.capture ?? 'running', part.lastExit ?? null), frames: { hello: null, status: null, panels: null, view: null, detail: null }, log: [], agentLog: [], events: part.events ?? [] },
});
const ended: RemoteEvent = { at: 2000, kind: 'battleEnded', title: 'The battle ended at wave 3000, killed by Boss', battle: 1, wave: 3000, tier: 7 };

describe('the Mac app\'s alerts', () => {
  it('says nothing of what was there when the app came', () => {
    expect(alertsBetween(null, look({ events: [ended] }), 0)).toEqual([]);
    expect(alertsBetween(look({}), look({ events: [ended] }), 5000)).toEqual([]);
  });

  it('says a battle ended, once', () => {
    const first = alertsBetween(look({}), look({ events: [ended] }), 1000);
    expect(first).toEqual([{ kind: 'battle', title: 'TowerCollect: Tier 7 battle ended', body: ended.title }]);
    expect(alertsBetween(look({ events: [ended] }), look({ events: [ended] }), 1000)).toEqual([]);
  });

  it('says the battery is low, and that a tournament waits for it', () => {
    const low: RemoteEvent = { at: 2000, kind: 'batteryLow', title: 'The Mac is on battery at 14%: plug it in, or text recognition may stop' };
    const held: RemoteEvent = { at: 2001, kind: 'tournamentHeld', title: 'The tournament waits: the Mac is on battery at 14%. Plug it in' };
    expect(alertsBetween(look({}), look({ events: [low, held] }), 1000)).toEqual([
      { kind: 'power', title: 'TowerCollect: the Mac\'s battery is low', body: low.title },
      { kind: 'tournament', title: 'TowerCollect: the tournament waits', body: held.title },
    ]);
  });

  it('says that a battle was started without a preset it was asked for with', () => {
    const event: RemoteEvent = { at: 2000, kind: 'presetNotSet', title: 'The Workshop preset Dissonant was not set' };
    expect(alertsBetween(look({}), look({ events: [event] }), 1000)).toEqual([{ kind: 'capture', title: 'TowerCollect: a preset was not set', body: event.title }]);
  });

  it('says that the Mac slept, once for a sleep it woke from for a moment', () => {
    const minute = 60_000;
    const slept = (at: number, minutes: number): RemoteEvent => ({ at, kind: 'slept', title: `The Mac slept for ${minutes}m`, seconds: minutes * 60 });
    const one = slept(100 * minute, 17), on = slept(154 * minute, 53), another = slept(500 * minute, 30);
    expect(alertsBetween(look({}), look({ events: [one] }), 0)).toEqual([{ kind: 'power', title: 'TowerCollect: the Mac went to sleep', body: one.title }]);
    expect(alertsBetween(look({ events: [one] }), look({ events: [one, on] }), 0)).toEqual([]);
    expect(alertsBetween(look({ events: [one, on] }), look({ events: [one, on, another] }), 0)).toHaveLength(1);
  });

  it('says the capture stopped, and why, and that the reader is failing', () => {
    expect(alertsBetween(look({ capture: 'running' }), look({ capture: 'none', lastExit: 'The game closed.' }), 0)).toEqual([{ kind: 'capture', title: 'TowerCollect: the capture has stopped', body: 'The game closed.' }]);
    expect(alertsBetween(look({}), look({ failing: true }), 0).map((alert) => alert.title)).toEqual(['TowerCollect: text recognition is out']);
    expect(alertsBetween(look({ capture: 'none' }), look({ capture: 'none' }), 0)).toEqual([]);
  });
});

describe('the labs and the tower, while the phone link is off', () => {
  it('says that the tower stands idle, as the agent does', () => {
    const idle = (since: number | null) => { const now = look({ capture: 'none' }); return { ...now, mac: { ...now.mac, agent: { ...now.mac.agent!, idleSince: since } } }; };
    expect(alertsBetween(idle(null), idle(5000), 0).map((alert) => alert.title)).toEqual(['TowerCollect: the tower stands idle']);
    expect(alertsBetween(idle(5000), idle(5000), 0)).toEqual([]);
    expect(alertsBetween(idle(5000), idle(null), 0)).toEqual([]);
  });

  it('says what the agent does of an open tournament, once, and nothing of one told before the app was opened', () => {
    const said = { at: 5000, title: 'TowerCollect: a tournament is open', body: 'You have not entered it yet.' };
    const told = (news: typeof said | null) => { const now = look({}); return { ...now, mac: { ...now.mac, agent: { ...now.mac.agent!, tournamentNews: news } } }; };
    expect(alertsBetween(told(null), told(said), 0)).toEqual([{ kind: 'tournament', title: said.title, body: said.body }]);
    expect(alertsBetween(told(said), told(said), 0)).toEqual([]);
    expect(alertsBetween(null, told(said), 0)).toEqual([]);
  });

  it('says once that the queue waits, and nothing of a queue that is empty', () => {
    const queue = (waiting: string | null, entries = 1) => { const now = look({}); return { ...now, mac: { ...now.mac, agent: { ...now.mac.agent!, plans: { queue: { waiting, entries: Array.from({ length: entries }, (_, id) => ({ id: String(id) })) } } } as never } }; };
    expect(alertsBetween(queue(null), queue('the agent was started again'), 0)).toEqual([{ kind: 'capture', title: 'TowerCollect: the queue waits', body: 'The agent was started again. Press Continue to go on with it.' }]);
    expect(alertsBetween(queue('stopped'), queue('stopped'), 0)).toEqual([]);
    expect(alertsBetween(queue(null, 0), queue('stopped', 0), 0)).toEqual([]);
  });

  it('says once that a speed-up is about to end', () => {
    const at = 1_800_000_000_000, boosts = { current: [] };
    const labs = look({}), now = { ...labs, data: { ...labs.data, catalog: { updatedAt: 1, account: { exportedAt: at, labs: [{ slot: 1, name: 'Damage', level: 5, boost: 2, boostEndsAt: at + 30 * 60_000 }] } } } };
    const titles = () => alertsBetween(now, now, 0, { current: null }, at, boosts).map((alert) => alert.title);
    expect(titles()).toEqual(['TowerCollect: a lab speed-up ends soon']);
    expect(titles()).toEqual([]);
  });
});

describe('a recognition outage', () => {
  const started = (at: number, reason: string): RemoteEvent => ({ at, kind: 'relaunched', title: 'The tool was started again', reason });
  const reading = (part: Parameters<typeof look>[0] = {}) => {
    const now = look(part);
    return { ...now, data: { ...now.data, status: { ...now.data.status!, state: 'capturing' as const, wave: 300 } } };
  };

  it('is said once, however many times the tool is started again inside it, and when it is over', () => {
    const outage = { current: null };
    const titles = (before: ReturnType<typeof look>, now: ReturnType<typeof look>, at: number) => alertsBetween(before, now, 0, outage, at).map((alert) => alert.title);
    expect(titles(look({}), look({ failing: true }), 1000)).toEqual(['TowerCollect: text recognition is out']);
    // ./capture starts the tool again: it reads for a moment, and fails as the last one did.
    const one = [started(2000, 'recognition')];
    expect(titles(look({ failing: true }), reading({ events: one }), 2000)).toEqual([]);
    expect(titles(reading({ events: one }), look({ events: one, failing: true }), 3000)).toEqual([]);
    const two = [...one, started(60_000, 'recognition')];
    expect(titles(look({ events: one, failing: true }), reading({ events: two }), 60_000)).toEqual([]);
    expect(titles(reading({ events: two }), reading({ events: two }), 61_000)).toEqual([]);
    // Two minutes of reading, and it is over.
    expect(titles(reading({ events: two }), reading({ events: two }), 60_000 + 2 * 60_000)).toEqual(['TowerCollect: reading again']);
    // A start after a crash is none of it.
    expect(titles(reading({ events: two }), reading({ events: [...two, started(400_000, 'crash')] }), 400_000)).toEqual(['TowerCollect: the capture was started again']);
  });
});

describe('the menu bar\'s item', () => {
  const run = (part: Partial<RemoteStatus> = {}): RemoteData => ({
    ...emptyData, connected: true, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'running' },
    status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out', updatedAt: 0, battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, tier: 6, wave: 2017, coinsPerHour: 4.8e6, ...part },
  });
  const mac = look({}).mac;

  it('says how the run stands in a few characters, with a sign for its state', () => {
    expect(menuState(run(), mac)).toEqual({ text: '● T6 · 2,017', line: 'Tier 6 · Wave 2,017 · 4.80M/h', running: true, paused: false, away: false });
    expect(menuState(run({ state: 'paused' }), mac)).toMatchObject({ text: '❙❙ T6 · 2,017', running: true, paused: true });
    expect(menuState(run({ quiet: 2 }), mac).text).toBe('⚠ T6 · 2,017');
    expect(menuState(run({ recogniserFailing: true }), mac).text).toBe('⚠ T6 · 2,017');
  });

  it('says there is no capture, one starting, or no agent, and offers nothing that cannot be done', () => {
    const idle: RemoteData = { ...run(), agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'none' }, status: null };
    expect(menuState(idle, mac)).toEqual({ text: 'TowerCollect', line: 'No capture running', running: false, paused: false, away: false });
    expect(menuState({ ...idle, agent: { ...idle.agent!, capture: 'starting' } }, mac).line).toBe('A capture is starting');
    expect(menuState(run(), { ...mac, link: { up: false, why: 'gone' } })).toMatchObject({ text: '⚠ Agent not reached', running: false });
    // Another run looked at: the way back is offered.
    expect(menuState(run(), { ...mac, frames: { ...mac.frames, status: { scope: 'another run' } as never } }).away).toBe(true);
  });
});
