// The Mac app on the kept sample (dashboard/testdata/play320.ndjson), with no agent: for looking
// at it in a browser (pnpm dev:fixture, #scene=mac). The viewer answers each view asked for with
// the sample's frame of it, as the tool would. Fixture builds only.

import { useMemo, useState } from 'react';
import type { AgentLogLine, DashRunTab, DashShow, DashViewFrame, MacAgentState, RunSummary } from '@towercollect/protocol';
import text from '../../../../dashboard/testdata/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { useFixtureRemote } from '../fixtureRemote';
import { MacApp, type MacTab } from './MacApp';
import type { MacData, MacViewer } from './macRemote';
import type { SetupActions, SetupState } from './permissions';

const frames = readFixture(text);

/// The sample's frame for a view asked for: its own graph, else its first.
export function fixtureView(show: DashShow): DashViewFrame | null {
  const all = frames.views.filter((each) => each.show.view === show.view);
  const found = all.find((each) => each.show.capture === show.capture) ?? all[0];
  return found ? { ...found, show: { ...found.show, ...show, capture: found.show.capture } } : null;
}

/// Past runs, the oldest first, so the runs along the top and the history are seen at the length
/// they come to: two a day for three weeks before the sample's own.
const day = 86_400_000;
const stamp = (at: number) => {
  const d = new Date(at), two = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}T${two(d.getHours())}-${two(d.getMinutes())}-${two(d.getSeconds())}`;
};
export const pastRuns: RunSummary[] = Array.from({ length: 42 }, (_, index) => {
  const started = Date.now() - (43 - index) * (day / 2) - 3_600_000;
  const tier = 5 + (index % 4), wave = 1800 + ((index * 137) % 900), coins = (9 + (index % 7) * 1.7) * 1e6;
  return {
    id: stamp(started), folders: [stamp(started)], started, lastAt: started + 4 * 3_600_000, restarts: index % 9 === 4 ? 1 : 0, live: false,
    battles: [{ id: 1, tier, firstWave: 1, lastWave: wave, rows: wave, skipped: 0, began: started, lastAt: started + 4 * 3_600_000, coins: `${(coins / 1e6).toFixed(2)}M`, coinsValue: coins,
      cells: String(600 + index * 11), cellsValue: 600 + index * 11, endedAt: wave, endedBy: index % 3 === 0 ? 'Boss' : 'Ranged', gems: index % 5, upgradeLevels: 300, upgradeCost: 4e9,
      coinsPerHourGame: `${(coins / 4e6).toFixed(2)}M`, cellsPerHourGame: '52.1', gameTime: '17h 40m', realTime: '3h 58m' }],
  };
});
const nameOf = (id: string) => `${id.slice(5, 10)} ${id.slice(11, 16).replace('-', ':')}`;
/// The runs along the top: `shownAt` from the newest (0 the capture's own).
export function fixtureRuns(shownAt = 0): DashRunTab[] {
  const all: DashRunTab[] = [...pastRuns.map((run) => ({ name: nameOf(run.id), shown: false, live: false })), { name: 'play320', shown: false, live: true }];
  all[all.length - 1 - shownAt].shown = true;
  return all;
}

const agentLog: AgentLogLine[] = [
  { at: Date.now() - 64_000, area: 'agent', text: 'the agent is up; the Mac app is served on 127.0.0.1:55681' },
  { at: Date.now() - 60_000, area: 'command', text: 'startRun {"tier":1,"on":true} from the Mac app' },
  { at: Date.now() - 58_000, area: 'capture', text: 'starting ./capture --plain --auto-start --tier 1 --auto-restart' },
  { at: Date.now() - 41_000, area: 'run', text: 'capturing: Tier 1, wave 1' },
  { at: Date.now() - 12_000, area: 'push', text: 'messages are not reaching the phone', warn: true },
];

export function useFixtureMac(linkStatus: MacAgentState['phoneLink']['status'] = 'on'): { data: MacData; viewer: MacViewer } {
  const [view, setView] = useState<DashViewFrame | null>(null);
  // The run shown, counted back from the newest: the strip's arrows and a run opened move it.
  const [shownAt, setShownAt] = useState(0);
  const agent: MacAgentState = {
    host: 'studio.local', capture: 'running', lastExit: null, startedCapture: true, tool: 'capture',
    shown: { mode: 'capture', pid: 4242, folder: 'out/play320' },
    phoneLink: linkStatus === 'on' ? { status: 'on', account: 'player@example.com' } : linkStatus === 'failed' ? { status: 'failed', why: 'nobody is signed in on this Mac: turn the phone link on to sign in' } : { status: linkStatus },
    databaseUp: linkStatus === 'on', phonesOnline: linkStatus === 'on' ? 1 : 0, updatedAt: Date.now(),
  };
  const data: MacData = {
    link: { up: true }, agent,
    frames: { hello: frames.hello, status: { ...frames.status, runs: fixtureRuns(shownAt), scope: shownAt === 0 ? '' : 'another run' }, panels: frames.panels, view, detail: null },
    log: frames.log?.lines ?? [], agentLog, events: [],
  };
  const viewer = useMemo<MacViewer>(() => ({
    show: (show) => setView(fixtureView(show)),
    step: (name) => {
      if (name === 'home') setShownAt(0);
      if (name === 'runBefore') setShownAt((at) => Math.min(pastRuns.length, at + 1));
      if (name === 'runAfter') setShownAt((at) => Math.max(0, at - 1));
    },
    openRun: (id) => {
      const at = pastRuns.findIndex((run) => run.id === id);
      setShownAt(at < 0 ? 0 : pastRuns.length - at);
    },
  }), []);
  return { data, viewer };
}

const ready: SetupState = {
  screenRecording: true, accessibility: true, gameData: 'ok', exportPath: '/Users/player/Library/Containers/…/tool_export.json', exportAgeSeconds: 140,
  gameInstalled: true, gameRunning: true, agent: 'here', agentPid: 4100, agentBy: null, capture: 'here',
  repo: '/Users/player/code/TowerCollect', repoOk: true, node: true, swift: true, bundleId: 'com.towercollect.mac',
};

/// The setup's checks as a stand-in: #scene=mac-setup starts with the permissions missing and the
/// agent another's, and each button does what macOS would (a grant asked for is given).
export function fixtureSetup(start: SetupState): SetupActions {
  let state = { ...start };
  return {
    check: async () => ({ ...state }),
    ask: async (what) => {
      if (what === 'screen') state = { ...state, screenRecording: true };
      if (what === 'accessibility') state = { ...state, accessibility: true };
    },
    open: async (pane) => { if (pane === 'disk') state = { ...state, gameData: 'ok', exportAgeSeconds: 200 }; },
    reset: async () => { state = { ...state, screenRecording: false, accessibility: false, gameData: 'refused' }; return 'ScreenCapture, Accessibility, SystemPolicyAllFiles'; },
    relaunch: async () => {},
    restartAgent: async () => { state = { ...state, agent: 'here', agentBy: null, agentPid: 4200 }; },
  };
}

export default function MacFixture({ tab, scene }: { tab?: MacTab; scene: string }) {
  const given = useFixtureRemote('running');
  // The sample's two runs, and three weeks of runs before them.
  const remote = useMemo(() => ({ ...given, data: { ...given.data, history: [...given.data.history.filter((run) => run.live), ...[...pastRuns].reverse()] } }), [given]);
  const { data, viewer } = useFixtureMac(scene === 'mac-off' ? 'off' : scene === 'mac-failed' ? 'failed' : 'on');
  const setup = useMemo(() => fixtureSetup(scene === 'mac-setup'
    ? { ...ready, screenRecording: false, accessibility: false, gameData: 'refused', agent: 'elsewhere', agentBy: 'node', capture: 'elsewhere' }
    : ready), [scene]);
  return <MacApp remote={remote} data={data} viewer={viewer} initialTab={tab} setup={setup} />;
}
