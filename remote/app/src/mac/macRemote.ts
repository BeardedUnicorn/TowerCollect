// The Mac app's data: what the phone's screens are drawn from (a `Remote`, so Start, Presets and
// History are the phone's own), from the agent on this Mac in place of the database; and what the
// Mac alone has, the dashboard in full: the tool's terminal viewer's frames, the run's log and the
// agent's.

import type { PresetsDesk } from './PresetEditor';
import { useEffect, useMemo, useRef, useState } from 'react';
import {
  branch, dashboardProtocolVersion, macBranch, macDevice, type AgentLogLine, type AgentState, type Catalog, type Command, type DashDetail, type DashHello, type DashLogLine,
  type DashPanels, type DashShow, type DashStatus, type DashViewFrame, type MacAgentState, type RemoteEvent, type RemoteStatus, type RunSummary, type WidgetSummary,
} from '@towercollect/protocol';
import type { BuildStep } from '@towercollect/protocol/builds';
import type { ChangesAt } from '@towercollect/protocol/changes';
import { catalogOf, emptyData, list, type Remote, type RemoteActions, type RemoteData, type SentCommand } from '../remote';
import type { CausesSaid, LinkState, MacConnection } from './link';

/// The dashboard's frames, as its terminal viewer is sent them.
export interface MacFrames {
  hello: DashHello | null;
  status: DashStatus | null;
  panels: DashPanels | null;
  view: DashViewFrame | null;
  detail: DashDetail | null;
}

export interface MacData {
  link: LinkState;
  agent: MacAgentState | null;
  frames: MacFrames;
  /// The run's log (capture.log) as the viewer is sent it: of the run shown, from its start.
  log: DashLogLine[];
  agentLog: AgentLogLine[];
  /// The run's events that are news (as the phone is told them), the newest last.
  events: RemoteEvent[];
}

/// What the Mac app asks of the tool as its viewer: the view it shows, and the steps between battles and runs.
export interface MacViewer {
  show(show: DashShow): void;
  step(name: string, show?: DashShow): void;
  openRun(id: string): void;
  /// Why a battle's figures went as they did, for Performance. (A stand-in may have nobody to ask.)
  causes?(run: string, battle: number): Promise<CausesSaid>;
  /// The upgrade presets, for their editor.
  presets?: PresetsDesk;
}

const emptyFrames: MacFrames = { hello: null, status: null, panels: null, view: null, detail: null };
/// The lines kept of each log: what the panels can scroll back through.
export const logKept = 2000;
export const agentLogKept = 500;

function runOf(value: RunSummary): RunSummary {
  return { ...value, folders: list(value.folders), battles: list(value.battles) };
}

/// The agent as the phone's screens know one (AgentState), from what it tells the Mac app.
export function agentOf(mac: MacAgentState | null, up: boolean): AgentState | null {
  if (!mac) return null;
  return { online: up, lastSeen: mac.updatedAt, host: mac.host, version: 2, capture: mac.capture, lastExit: mac.lastExit, power: mac.power ?? null, idleSince: mac.idleSince ?? null, buildingSince: mac.buildingSince ?? null, plans: mac.plans ?? null, plansKept: mac.plans != null };
}

/// Takes a frame into what is shown: a hello is a new run or battle shown, whose log starts afresh.
export function takeFrame(frames: MacFrames, log: DashLogLine[], frame: { type: string }): { frames: MacFrames; log: DashLogLine[] } {
  switch (frame.type) {
    case 'hello': return { frames: { ...emptyFrames, hello: frame as DashHello }, log: [] };
    case 'status': return { frames: { ...frames, status: frame as DashStatus }, log };
    case 'panels': return { frames: { ...frames, panels: frame as DashPanels }, log };
    case 'view': return { frames: { ...frames, view: frame as DashViewFrame }, log };
    case 'detail': return { frames: { ...frames, detail: frame as DashDetail }, log };
    case 'log': {
      const last = log.length > 0 ? log[log.length - 1].id : -1;
      const fresh = ((frame as { lines?: DashLogLine[] }).lines ?? []).filter((line) => line.id > last);
      if (fresh.length === 0) return { frames, log };
      const all = log.concat(fresh);
      return { frames, log: all.length > logKept ? all.slice(all.length - logKept) : all };
    }
    default: return { frames, log };
  }
}

export function useMacRemote(connection: MacConnection): { remote: Remote; mac: MacData; viewer: MacViewer } {
  /// Commands the agent did not take, said here alone: kept beside those it has for two minutes (each
  /// snapshot of the commands took them away at once).
  const refusedHere = useRef<SentCommand[]>([]);
  const withRefused = (commands: SentCommand[]): SentCommand[] => {
    refusedHere.current = refusedHere.current.filter((command) => command.createdAt > Date.now() - 120_000);
    return refusedHere.current.length === 0 ? commands : [...refusedHere.current, ...commands].sort((a, b) => b.createdAt - a.createdAt).slice(0, 30);
  };
  /// The agent tells all of its log as the line to it comes up, and every event it keeps: both again when the line
  /// is lost and found (a message that failed closes it). What is told then is what was had, and takes its place.
  /// (Added to it until 2026-12-27: the log and the events stood twice, and what happened meanwhile was counted so.)
  const logIsWhole = useRef(true);
  const eventsHad = useRef(new Set<string>());
  const [data, setData] = useState<RemoteData>({ ...emptyData, access: 'ok' });
  const [mac, setMac] = useState<MacData>({ link: connection.state, agent: null, frames: emptyFrames, log: [], agentLog: [], events: [] });

  useEffect(() => {
    const patch = (part: Partial<RemoteData>) => setData((before) => ({ ...before, ...part }));
    const stops = [
      connection.onState((link) => {
        // What was last heard stays on the screen while the agent is looked for again (the window
        // says it is not reached); the tool's next hello starts the frames and the log afresh.
        if (link.up) logIsWhole.current = true;
        setMac((before) => ({ ...before, link }));
        patch({ connected: link.up });
      }),
      connection.watch(macBranch.agent, (value) => {
        const agent = value as MacAgentState | null;
        setMac((before) => ({ ...before, agent }));
        patch({ agent: agentOf(agent, connection.state.up) });
      }),
      connection.watch(branch.status, (value) => patch({ status: value as RemoteStatus | null })),
      connection.watch(branch.catalog, (value) => patch({ catalog: catalogOf(value as Partial<Catalog> | null) })),
      connection.watch(branch.history, (value) => patch({
        history: Object.values((value ?? {}) as Record<string, RunSummary>).map(runOf).sort((a, b) => b.started - a.started), historyLoaded: value !== null,
      })),
      connection.watch(macBranch.changes, (value) => patch({ changes: list(value as ChangesAt[] | null) })),
      connection.watch(macBranch.builds, (value) => patch({ builds: list(value as BuildStep[] | null) })),
      connection.watch(branch.widget, (value) => patch({ widget: value as WidgetSummary | null })),
      connection.watch(branch.commands, (value) => patch({
        commands: withRefused(Object.entries((value ?? {}) as Record<string, Command>)
          .map(([id, command]): SentCommand => ({ ...command, id }))
          .filter((command) => command.device === macDevice)
          .sort((a, b) => b.createdAt - a.createdAt)
          .slice(0, 30)),
      })),
      connection.onFrame((frame) => setMac((before) => ({ ...before, ...takeFrame(before.frames, before.log, frame) }))),
      connection.added(branch.events, (key, value) => {
        if (eventsHad.current.has(key)) return;
        eventsHad.current.add(key);
        setMac((before) => {
          const events = before.events.concat([value as RemoteEvent]);
          return { ...before, events: events.length > 100 ? events.slice(events.length - 100) : events };
        });
      }),
      connection.onAgentLog((lines) => {
        const whole = logIsWhole.current;
        logIsWhole.current = false;
        setMac((before) => {
          const all = whole ? lines : before.agentLog.concat(lines);
          return { ...before, agentLog: all.length > agentLogKept ? all.slice(all.length - agentLogKept) : all };
        });
      }),
    ];
    // The dashboard is wanted: the tool sends its frames from here on (and again after a new hello).
    connection.viewer({ type: 'ready', v: dashboardProtocolVersion });
    return () => stops.forEach((stop) => stop());
  }, [connection]);

  // The agent's standing goes stale when the line drops: it is shown offline then.
  useEffect(() => {
    setData((before) => ({ ...before, agent: agentOf(mac.agent, mac.link.up) }));
  }, [mac.agent, mac.link.up]);

  const actions = useMemo<RemoteActions>(() => ({
    send(type, args) {
      const command: Record<string, unknown> = { type, askedAt: Date.now() };
      if (args && Object.keys(args).length > 0) command.args = args;
      void connection.push(branch.commands, command).then((result) => {
        if (result.ok) return;
        const stamp = Date.now();
        const refused: SentCommand = { id: 'refused' + stamp, type, args, createdAt: stamp, updatedAt: stamp, state: 'failed', message: result.why ?? 'The agent did not take the command.', device: macDevice };
        refusedHere.current = [refused, ...refusedHere.current];
        setData((before) => ({ ...before, commands: [refused, ...before.commands] }));
      });
    },
    // The Mac's views are its dashboard's (MacViewer), not the phone's Graphs.
    requestView() {},
    leaveView() {},
    verifyAgain() {},
    async allowSpeedWidget() {},
    async stopSpeedWidget() {},
    signOut() {},
  }), [connection]);

  const viewer = useMemo<MacViewer>(() => ({
    show: (show) => connection.viewer({ type: 'show', show }),
    step: (name, show) => connection.viewer({ type: 'cmd', name, ...(show ? { show } : {}) }),
    openRun: (id) => connection.viewer({ type: 'cmd', name: 'openRun', args: { name: id } }),
    causes: (run, battle) => connection.causes(run, battle),
    presets: { read: () => connection.presets(), save: (text, stamp) => connection.savePresets(text, stamp), try: (text, preset, run) => connection.tryPreset(text, preset, run) },
  }), [connection]);

  const remote = useMemo<Remote>(() => ({ data, actions, user: null }), [data, actions]);
  return { remote, mac, viewer };
}
