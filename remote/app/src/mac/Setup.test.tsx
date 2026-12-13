// The Mac app's setup: how each check stands, the screen's steps and their buttons, and the app
// opening on it when a capture would be missing something.

import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { emptyData, type Remote } from '../remote';
import { MacApp } from './MacApp';
import type { MacData, MacViewer } from './macRemote';
import { fixtureSetup } from './MacFixture';
import { ageWords, stepStates, stepsNeeded, type SetupActions, type SetupState } from './permissions';
import { Setup } from './Setup';

const ready: SetupState = {
  screenRecording: true, accessibility: true, gameData: 'ok', exportPath: '/x/tool_export.json', exportAgeSeconds: 120,
  gameInstalled: true, gameRunning: false, agent: 'here', agentPid: 10, agentBy: null, capture: 'none',
  repo: '/Users/p/code/TowerCollect', repoOk: true, node: true, swift: true, bundleId: 'com.towercollect.mac',
};
const missing: SetupState = { ...ready, screenRecording: false, accessibility: false, gameData: 'refused', agent: 'elsewhere', agentBy: 'node', capture: 'elsewhere' };

afterEach(cleanup);

describe('the checks', () => {
  it('needs what stops a capture, and only that', () => {
    expect(stepsNeeded(ready)).toEqual([]);
    expect(stepsNeeded(missing)).toEqual(['screen', 'accessibility', 'data', 'agent', 'capture']);
    // No export yet, or no agent yet, is worth a look but stops nothing.
    expect(stepsNeeded({ ...ready, gameData: 'missing', agent: 'none' })).toEqual([]);
    expect(stepStates({ ...ready, gameData: 'missing' }).data).toBe('warn');
    expect(stepStates(ready).capture).toBe('off');
    expect(stepStates({ ...ready, swift: false }).tools).toBe('warn');
    expect(stepStates({ ...ready, node: false }).tools).toBe('needed');
  });

  it('says an export\'s age in words', () => {
    expect(ageWords(30)).toBe('just now');
    expect(ageWords(240)).toBe('4 minutes ago');
    expect(ageWords(3 * 3600)).toBe('3 hours ago');
    expect(ageWords(null)).toBe('');
  });
});

function actions(): SetupActions & { calls: string[] } {
  const calls: string[] = [];
  return {
    calls,
    check: vi.fn(async () => ready),
    ask: vi.fn(async (what) => { calls.push('ask ' + what); }),
    open: vi.fn(async (pane) => { calls.push('open ' + pane); }),
    reset: vi.fn(async () => { calls.push('reset'); return 'ScreenCapture'; }),
    relaunch: vi.fn(async () => { calls.push('relaunch'); }),
    restartAgent: vi.fn(async () => { calls.push('restart'); }),
  };
}

describe('the setup screen', () => {
  it('shows each step needed with its ways to it', async () => {
    const given = actions();
    const onCheck = vi.fn();
    const { container } = render(<Setup state={missing} failed={null} checkedAt={Date.now()} actions={given} onCheck={onCheck} />);
    expect(screen.getByText('2 of 6')).toBeTruthy();
    const step = (id: string) => within(container.querySelector(`[data-step="${id}"]`) as HTMLElement);
    expect(container.querySelector('[data-step="screen"]')?.className).toContain('needed');
    // (One at a time: the buttons wait while macOS is asked.)
    fireEvent.click(step('screen').getByRole('button', { name: 'Ask macOS' }));
    await waitFor(() => expect(step('accessibility').getByRole('button', { name: 'Open System Settings' }).hasAttribute('disabled')).toBe(false));
    fireEvent.click(step('accessibility').getByRole('button', { name: 'Open System Settings' }));
    await waitFor(() => expect(step('data').getByRole('button', { name: 'Open Full Disk Access' }).hasAttribute('disabled')).toBe(false));
    fireEvent.click(step('data').getByRole('button', { name: 'Open Full Disk Access' }));
    await waitFor(() => expect(given.calls).toEqual(['ask screen', 'open accessibility', 'open disk']));
    expect(onCheck).toHaveBeenCalled();
    // The agent another started: said, and restarted only once confirmed.
    expect(step('agent').getByText(/started outside this TowerCollect/)).toBeTruthy();
    fireEvent.click(step('agent').getByRole('button', { name: 'Restart the agent here' }));
    fireEvent.click(screen.getByRole('button', { name: 'Restart the agent' }));
    await waitFor(() => expect(given.calls).toContain('restart'));
    expect(await screen.findByText('The agent was started again, as part of TowerCollect.')).toBeTruthy();
    expect(step('capture').getByText(/started without these permissions/)).toBeTruthy();
  });

  it('says all is ready, with the export\'s age, and nothing to press', () => {
    const { container } = render(<Setup state={ready} failed={null} checkedAt={Date.now()} actions={actions()} onCheck={() => {}} onDone={() => {}} />);
    expect(screen.getByText('6 of 6')).toBeTruthy();
    expect(screen.getByText(/The game last wrote it 2 minutes ago/)).toBeTruthy();
    expect(container.querySelector('[data-step="capture"]')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Ask macOS' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Done' })).toBeTruthy();
  });

  it('clears the app\'s entries only once confirmed', async () => {
    const given = actions();
    render(<Setup state={ready} failed={null} checkedAt={Date.now()} actions={given} onCheck={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: 'Clear TowerCollect\'s entries' }));
    expect(given.calls).toEqual([]);
    fireEvent.click(screen.getByRole('button', { name: 'Clear them' }));
    await waitFor(() => expect(given.calls).toEqual(['reset']));
  });
});

const remote: Remote = { data: { ...emptyData, access: 'ok', connected: true }, actions: { send: vi.fn(), requestView: vi.fn(), leaveView: vi.fn(), verifyAgain: vi.fn(), allowSpeedWidget: vi.fn(), stopSpeedWidget: vi.fn(), signOut: vi.fn() }, user: null };
const viewer: MacViewer = { show: () => {}, step: () => {}, openRun: () => {} };
const data = (up: boolean): MacData => ({ link: up ? { up: true } : { up: false, why: 'no agent yet' }, agent: null, frames: { hello: null, status: null, panels: null, view: null, detail: null }, log: [], agentLog: [], events: [] });

describe('the Mac app and its setup', () => {
  it('opens on the setup when a capture would miss something, and a grant asked for shows', async () => {
    render(<MacApp remote={remote} data={data(true)} viewer={viewer} setup={fixtureSetup(missing)} />);
    expect(await screen.findByText('Set up TowerCollect on this Mac')).toBeTruthy();
    expect(screen.getByRole('button', { name: /Setup/ }).querySelector('.setup-dot')).toBeTruthy();
    await act(async () => { fireEvent.click(screen.getAllByRole('button', { name: 'Ask macOS' })[0]); });
    await waitFor(() => expect(document.querySelector('[data-step="screen"]')?.className).toContain('ok'));
  });

  it('stays on the dashboard when all is ready, and has no setup outside the Mac app', async () => {
    const given = fixtureSetup(ready);
    const check = vi.spyOn(given, 'check');
    const { unmount } = render(<MacApp remote={remote} data={data(true)} viewer={viewer} setup={given} />);
    await waitFor(() => expect(check).toHaveBeenCalled());
    expect(screen.queryByText('Set up TowerCollect on this Mac')).toBeNull();
    unmount();
    render(<MacApp remote={remote} data={data(true)} viewer={viewer} />);
    expect(screen.queryByRole('button', { name: /Setup/ })).toBeNull();
  });

  it('reaches the setup while the agent is not found', async () => {
    render(<MacApp remote={remote} data={data(false)} viewer={viewer} setup={fixtureSetup(ready)} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Open Setup' }));
    expect(await screen.findByText('Set up TowerCollect on this Mac')).toBeTruthy();
  });
});
