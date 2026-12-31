// The states a screen can be in, for looking at each with no Firebase: the fixture's data is
// changed into one of them by the page's address (#scene=paused&tab=start). Fixture builds
// only (VITE_FIXTURE=1): nothing here is in the app as it ships.

import type { RemoteEvent, RemoteStatus } from '@towercollect/protocol';
import type { Tab } from './App';
import type { RemoteData, SentCommand } from './remote';

export type Scene = (data: RemoteData) => RemoteData;

const status = (data: RemoteData, part: Partial<RemoteStatus>): RemoteData => ({ ...data, status: data.status ? { ...data.status, ...part } : data.status });
const idle = (data: RemoteData): RemoteData => ({ ...data, agent: data.agent && { ...data.agent, capture: 'none' } });
const command = (id: string, type: SentCommand['type'], state: SentCommand['state'], args?: SentCommand['args'], message?: string): SentCommand =>
  ({ id, type, state, args, message, createdAt: Date.now(), updatedAt: Date.now() });

/// What happened in the nine hours of the 'back' scene.
export const backEvents = (now = Date.now()): RemoteEvent[] => [
  { at: now - 6 * 3_600_000, kind: 'relaunched', title: 'The capture was started again', reason: 'recognition' },
  { at: now - 5 * 3_600_000, kind: 'slept', title: 'The Mac slept for 12m', seconds: 720 },
];

export const scenes: Record<string, Scene> = {
  running: (data) => data,
  // Come back to after nine hours.
  back: (data) => ({ ...data, events: backEvents() }),
  paused: (data) => status(data, { state: 'paused' }),
  // A Dissonant run that is to be ended at a wave.
  'end-wave': (data) => status(data, { wave: 4212, endWave: 5000 }),
  failing: (data) => status(data, { recogniserFailing: true }),
  quiet: (data) => status(data, { quiet: 1 }),
  stalled: (data) => status(data, { quiet: 2 }),
  stopping: (data) => status(data, { state: 'stopping' }),
  tournament: (data) => status(data, { tournament: true, dissonant: null, tier: 5, wave: 751, league: 'Gold', heatNextWave: 800, heatConditions: 6, heatChange: 'Knockback Resistance 55 (was 50)' }),
  // (On the tier its other run was on, so that there is a best to be set beside.)
  normal: (data) => status(data, { dissonant: null, tier: 7, wave: 1383 }),
  watching: (data) => status(data, { driving: false, gems: false, demon: false, buying: false }),
  'collect-off': (data) => status(data, { gems: false, buying: false }),
  'old-tool': (data) => status(data, { gems: undefined, demon: undefined, buying: undefined }),
  big: (data) => status(data, { tier: 18, wave: 12_483, battle: 14, relaunches: 2, cashText: '$812.44q', coinsEarnedText: '1.28Q', coinsPerHour: 3.42e17, wavesPerHour: 1125, gemsGained: 132, cardPresetNext: 'Tournament' }),
  starting: (data) => ({ ...data, agent: data.agent && { ...data.agent, capture: 'starting' }, status: null, dashStatus: null, panels: null }),
  // Asked for, and waiting for the tool to be built.
  building: (data) => ({ ...data, agent: data.agent && { ...data.agent, capture: 'starting', buildingSince: Date.now() - 80_000 }, status: null, dashStatus: null, panels: null }),
  stopped: (data) => ({ ...idle(status(data, { state: 'stopped' })), agent: data.agent && { ...data.agent, capture: 'none', plans: { ...data.agent.plans, queue: data.agent.plans?.queue ? { ...data.agent.plans.queue, next: null, waiting: 'The capture ended' } : null }, lastExit: 'The game closed, and the capture ended with it.' }, panels: null }),
  // Nothing has been on for hours, with the game open (told once: protocol's idle.ts).
  'idle-tower': (data) => ({ ...idle(status(data, { state: 'stopped' })), agent: data.agent && { ...data.agent, capture: 'none', lastExit: null, idleSince: Date.now() - 4.6 * 3_600_000 }, panels: null }),
  fresh: (data) => ({ ...idle(data), status: null, hello: null, dashStatus: null, panels: null, catalog: null, widget: null, history: [], viewer: {} }),
  offline: (data) => ({ ...data, agent: data.agent && { ...data.agent, online: false, lastSeen: Date.now() - 135_000 } }),
  // The same, with what the agent's record says of why: the Mac slept or lost its line, and TowerCollect was quit.
  asleep: (data) => ({ ...data, agent: data.agent && { ...data.agent, online: false, away: 'lost', lastSeen: Date.now() - 42 * 60_000 } }),
  quit: (data) => ({ ...data, agent: data.agent && { ...data.agent, online: false, quit: true, away: 'lost', lastSeen: Date.now() - 42 * 60_000 } }),
  unsent: (data) => ({ ...data, agent: data.agent && { ...data.agent, pushFailingSince: Date.now() - 8.6 * 3_600_000 } }),
  disconnected: (data) => ({ ...data, connected: false }),
  'panels-loading': (data) => ({ ...data, panels: null }),
  'history-loading': (data) => ({ ...data, history: [], historyLoaded: false }),
  'history-empty': (data) => ({ ...data, history: [], historyLoaded: true, widget: null }),
  'graphs-waiting': (data) => ({ ...data, hello: null, viewer: {} }),
  'graphs-asking': (data) => ({ ...data, viewer: {} }),
  scoped: (data) => ({ ...data, viewer: { ...data.viewer, status: data.dashStatus ? { ...data.dashStatus, scope: 'play320#1' } : undefined } }),
  // One of each kind (drawn oldest at the top): working, a reply in words, and a failure that can
  // be sent again.
  toasts: (data) => ({
    ...data,
    commands: [
      command('t4', 'setSpeed', 'failed', { speed: 6 }, 'Not done: this was sent 73 seconds ago, too long ago to act on'),
      command('t2', 'setCardPreset', 'done', { name: 'Tournament' }, 'Cards change only between battles: Tournament is taken at the main menu before the next battle the capture starts'),
      command('t1', 'pause', 'running'),
    ],
  }),
  'speed-widget': (data) => ({ ...data, speedWidget: { placed: true, allowed: false, possible: true } }),
  'gate-loading': (data) => ({ ...data, access: 'loading' }),
  'gate-offline': (data) => ({ ...data, access: 'offline' }),
  'gate-unverified': (data) => ({ ...data, access: 'unverified' }),
  'gate-denied': (data) => ({ ...data, access: 'denied' }),
};

const tabNames: Tab[] = ['live', 'start', 'history', 'graphs'];

/// "#scene=paused&tab=start": the scene (or 'signin', the screen before any of them) and the tab to open on.
export function readHash(hash: string): { scene: string; tab: Tab } {
  const asked = new URLSearchParams(hash.replace(/^#/, ''));
  const scene = asked.get('scene') ?? 'running';
  const tab = asked.get('tab') as Tab | null;
  // The Mac app's scenes have tabs of their own (mac/MacFixture.tsx).
  if (scene.startsWith('mac')) return { scene, tab: (tab ?? 'dashboard') as Tab };
  return { scene: scene === 'signin' || scenes[scene] ? scene : 'running', tab: tab && tabNames.includes(tab) ? tab : 'live' };
}
