// The Mac app's setup: what a capture needs from macOS, as the app's own side checks it
// (src-tauri/src/mac_setup.rs), and what each check asks of the player.

import { useCallback, useEffect, useRef, useState } from 'react';

/// What the app's side says (mac_setup.rs: SetupState).
export interface SetupState {
  screenRecording: boolean;
  accessibility: boolean;
  gameData: 'ok' | 'refused' | 'missing';
  exportPath: string | null;
  exportAgeSeconds: number | null;
  gameInstalled: boolean;
  gameRunning: boolean;
  agent: 'here' | 'elsewhere' | 'none' | 'unknown';
  agentPid: number | null;
  agentBy: string | null;
  capture: 'here' | 'elsewhere' | 'none' | 'unknown';
  repo: string;
  repoOk: boolean;
  node: boolean;
  swift: boolean;
  bundleId: string;
}

export type SettingsPane = 'screen' | 'accessibility' | 'disk';
export type AskFor = 'screen' | 'accessibility' | 'data';

/// The app's side, or a stand-in (the fixture).
export interface SetupActions {
  check(capturePid: number | null): Promise<SetupState>;
  ask(what: AskFor): Promise<void>;
  open(pane: SettingsPane): Promise<void>;
  reset(): Promise<string>;
  relaunch(): Promise<void>;
  restartAgent(): Promise<void>;
}

export type StepId = 'screen' | 'accessibility' | 'data' | 'agent' | 'capture' | 'game' | 'tools';
export type StepState = 'ok' | 'needed' | 'warn' | 'off';

/// How each step stands: `needed` stops a capture working, `warn` is worth a look, `off` is not
/// in play (no capture running).
export function stepStates(state: SetupState): Record<StepId, StepState> {
  return {
    screen: state.screenRecording ? 'ok' : 'needed',
    accessibility: state.accessibility ? 'ok' : 'needed',
    data: state.gameData === 'ok' ? 'ok' : state.gameData === 'refused' ? 'needed' : 'warn',
    agent: state.agent === 'here' ? 'ok' : state.agent === 'elsewhere' ? 'needed' : 'warn',
    capture: state.capture === 'none' ? 'off' : state.capture === 'here' ? 'ok' : state.capture === 'elsewhere' ? 'needed' : 'warn',
    game: state.gameInstalled ? 'ok' : 'needed',
    tools: state.repoOk && state.node ? (state.swift ? 'ok' : 'warn') : 'needed',
  };
}

/// The steps that stop a capture working.
export function stepsNeeded(state: SetupState): StepId[] {
  return (Object.entries(stepStates(state)) as Array<[StepId, StepState]>).filter(([, each]) => each === 'needed').map(([id]) => id);
}

/// "4 minutes ago" for an export's age.
export function ageWords(seconds: number | null): string {
  if (seconds == null) return '';
  if (seconds < 90) return 'just now';
  const minutes = Math.round(seconds / 60);
  if (minutes < 90) return `${minutes} minutes ago`;
  const hours = Math.round(minutes / 60);
  return hours < 36 ? `${hours} hours ago` : `${Math.round(hours / 24)} days ago`;
}

/// The Mac app's side, by Tauri's invoke.
export const tauriSetup: SetupActions = {
  async check(capturePid) {
    const { invoke } = await import('@tauri-apps/api/core');
    return invoke<SetupState>('mac_setup', { capturePid });
  },
  async ask(what) {
    const { invoke } = await import('@tauri-apps/api/core');
    await invoke('mac_setup_ask', { what });
  },
  async open(pane) {
    const { invoke } = await import('@tauri-apps/api/core');
    await invoke('mac_setup_open', { pane });
  },
  async reset() {
    const { invoke } = await import('@tauri-apps/api/core');
    return invoke<string>('mac_setup_reset');
  },
  async relaunch() {
    const { invoke } = await import('@tauri-apps/api/core');
    await invoke('mac_setup_relaunch');
  },
  async restartAgent() {
    const { invoke } = await import('@tauri-apps/api/core');
    await invoke('mac_setup_restart_agent');
  },
};

/// The checks, kept fresh: every `everyMs` (2 s while the setup screen shows, so a switch turned on
/// in System Settings is seen at once; half a minute otherwise, for the tab's mark).
export function useSetup(actions: SetupActions | null, capturePid: number | null, everyMs: number) {
  const [state, setState] = useState<SetupState | null>(null);
  const [checkedAt, setCheckedAt] = useState<number | null>(null);
  const [failed, setFailed] = useState<string | null>(null);
  const pid = useRef(capturePid);
  pid.current = capturePid;
  const check = useCallback(async () => {
    if (!actions) return;
    try {
      setState(await actions.check(pid.current));
      setCheckedAt(Date.now());
      setFailed(null);
    } catch (problem) {
      setFailed(String(problem));
    }
  }, [actions]);
  useEffect(() => {
    if (!actions) return;
    void check();
    const timer = setInterval(() => void check(), everyMs);
    return () => clearInterval(timer);
  }, [actions, check, everyMs]);
  useEffect(() => { void check(); }, [capturePid, check]);
  return { state, checkedAt, failed, check };
}
