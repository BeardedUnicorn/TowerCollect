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
    expect(first).toEqual([{ title: 'TowerCollect: Tier 7 battle ended', body: ended.title }]);
    expect(alertsBetween(look({ events: [ended] }), look({ events: [ended] }), 1000)).toEqual([]);
  });

  it('says the battery is low, and that a tournament waits for it', () => {
    const low: RemoteEvent = { at: 2000, kind: 'batteryLow', title: 'The Mac is on battery at 14%: plug it in, or text recognition may stop' };
    const held: RemoteEvent = { at: 2001, kind: 'tournamentHeld', title: 'The tournament waits: the Mac is on battery at 14%. Plug it in' };
    expect(alertsBetween(look({}), look({ events: [low, held] }), 1000)).toEqual([
      { title: 'TowerCollect: the Mac\'s battery is low', body: low.title },
      { title: 'TowerCollect: the tournament waits', body: held.title },
    ]);
  });

  it('says the capture stopped, and why, and that the reader is failing', () => {
    expect(alertsBetween(look({ capture: 'running' }), look({ capture: 'none', lastExit: 'The game closed.' }), 0)).toEqual([{ title: 'TowerCollect: the capture has stopped', body: 'The game closed.' }]);
    expect(alertsBetween(look({}), look({ failing: true }), 0).map((alert) => alert.title)).toEqual(['TowerCollect: text recognition is failing']);
    expect(alertsBetween(look({ capture: 'none' }), look({ capture: 'none' }), 0)).toEqual([]);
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
