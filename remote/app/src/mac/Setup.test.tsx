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

afterEach(() => { cleanup(); window.localStorage.clear(); });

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
    // (Seven steps are listed while a capture runs, and each is counted.)
    expect(screen.getByText('2 of 7')).toBeTruthy();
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

  it('has a step that is ready in one row, which its name opens', () => {
    const { container } = render(<Setup state={ready} failed={null} checkedAt={Date.now()} actions={actions()} onCheck={() => {}} />);
    const step = container.querySelector('[data-step="screen"]') as HTMLElement;
    expect(step.className).toContain('folded');
    expect(step.textContent).toContain('Allowed.');
    expect(step.textContent).not.toContain('films its window');
    fireEvent.click(within(step).getByRole('button', { name: 'Screen Recording' }));
    expect(step.className).not.toContain('folded');
    expect(step.textContent).toContain('films its window');
    // A step that needs something is open from the first, and is no button.
    const needy = render(<Setup state={missing} failed={null} checkedAt={Date.now()} actions={actions()} onCheck={() => {}} />);
    const needed = needy.container.querySelector('[data-step="screen"]') as HTMLElement;
    expect(needed.className).not.toContain('folded');
    expect(within(needed).queryByRole('button', { name: 'Screen Recording' })).toBeNull();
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
    expect(screen.getByRole('button', { name: /^Settings/ }).querySelector('.setup-dot')).toBeTruthy();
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
    fireEvent.click(screen.getByRole('button', { name: 'Settings' }));
    expect(screen.queryByRole('button', { name: /^Permissions/ })).toBeNull();
  });

  it('has the phone link a click away in the header, and the screens in two groups', async () => {
    const send = vi.fn();
    const linked: MacData = { ...data(true), agent: { host: 'mac', capture: 'none', lastExit: null, startedCapture: false, tool: null, shown: null, phoneLink: { status: 'on', account: 'me@example.com' }, databaseUp: true, phonesOnline: 1, updatedAt: 0 } };
    render(<MacApp remote={{ ...remote, actions: { ...remote.actions, send } }} data={linked} viewer={viewer} setup={fixtureSetup(ready)} />);
    expect(within(screen.getByRole('navigation', { name: 'screens' })).getAllByRole('button').map((each) => each.textContent)).toEqual(['Dashboard', 'Start', 'History', 'Upcoming', 'Performance']);
    expect(within(screen.getByRole('navigation', { name: 'this Mac' })).getAllByRole('button').map((each) => each.textContent)).toEqual(['Settings']);
    // The switch is not in the header until it is asked for.
    expect(screen.queryByRole('switch', { name: 'phone link' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: /Phone link on · 1 phone/ }));
    const pop = screen.getByRole('dialog', { name: 'the phone link' });
    expect(pop.textContent).toContain('me@example.com');
    fireEvent.click(within(pop).getByRole('switch', { name: 'phone link' }));
    expect(send).toHaveBeenCalledWith('setPhoneLink', { on: false });
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(screen.queryByRole('dialog', { name: 'the phone link' })).toBeNull();
    // The keys follow the screens' order: ⌘4 is Upcoming, ⌘5 Performance; and ⌘, is Settings, with the agent's whole log in it.
    fireEvent.keyDown(window, { key: '4', metaKey: true });
    expect(await screen.findByRole('region', { name: 'coming up' })).toBeTruthy();
    fireEvent.keyDown(window, { key: '5', metaKey: true });
    expect(screen.getByRole('button', { name: 'Performance' }).getAttribute('aria-current')).toBe('page');
    fireEvent.keyDown(window, { key: ',', metaKey: true });
    fireEvent.click(await screen.findByRole('button', { name: 'Agent and its log' }));
    expect(await screen.findByRole('log', { name: 'Agent log' })).toBeTruthy();
  });

  it('says which build the app, the agent and the tool are, and when they are of different commits', async () => {
    const drawn = async (more: Partial<NonNullable<MacData['agent']>>) => {
      cleanup();
      const mac: MacData = { ...data(true), agent: { host: 'mac', capture: 'none', lastExit: null, startedCapture: false, tool: 'browse', shown: null, phoneLink: { status: 'off' }, databaseUp: false, phonesOnline: 0, updatedAt: 0, ...more } };
      render(<MacApp remote={remote} data={mac} viewer={viewer} setup={fixtureSetup(ready)} />);
      fireEvent.keyDown(window, { key: ',', metaKey: true });
      fireEvent.click(await screen.findByRole('button', { name: 'Agent and its log' }));
      return (await screen.findByText('The agent', { selector: 'dt' })).closest('section')!.textContent!;
    };
    const apart = await drawn({ build: { version: '0.2.7', commit: 'aaaaaaa' }, toolBuild: { version: '0.2.5', commit: 'bbbbbbb-dirty' } });
    expect(apart).toContain('0.2.7 (aaaaaaa)');
    expect(apart).toContain('browse · 0.2.5 (bbbbbbb, with changes)');
    expect(apart).toContain('not all of the same commit');
    // An agent and a tool from before they said it are not held to be of another commit.
    const old = await drawn({});
    expect(old).toContain('browse · version not known');
    expect(old).not.toContain('not all of the same commit');
  });

  it('reaches the setup while the agent is not found', async () => {
    render(<MacApp remote={remote} data={data(false)} viewer={viewer} setup={fixtureSetup(ready)} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Open Permissions' }));
    expect(await screen.findByText('Set up TowerCollect on this Mac')).toBeTruthy();
  });

  it('turns an alert off, and keeps the hours none is given', () => {
    const send = vi.fn();
    const agent = { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'none', plansKept: true, plans: { alerts: { off: ['labs'], quiet: null, urgentToo: false } } } as never;
    const mac: MacData = { ...data(true), agent: { host: 'mac', capture: 'none', lastExit: null, startedCapture: false, tool: null, shown: null, phoneLink: { status: 'off' }, databaseUp: false, phonesOnline: 0, updatedAt: 0 } };
    render(<MacApp remote={{ ...remote, data: { ...remote.data, agent }, actions: { ...remote.actions, send } }} data={mac} viewer={viewer} initialTab="settings" initialSection="alerts" />);
    expect(screen.getByRole('switch', { name: 'Labs and speed-ups' }).getAttribute('aria-checked')).toBe('false');
    fireEvent.click(screen.getByRole('switch', { name: 'Battle ended' }));
    expect(send).toHaveBeenLastCalledWith('setAlerts', { alerts: { off: ['labs', 'battle'], quiet: null, urgentToo: false } });
    fireEvent.click(screen.getByRole('switch', { name: 'quiet hours' }));
    fireEvent.change(screen.getByLabelText('From'), { target: { value: '22:30' } });
    expect(send).toHaveBeenLastCalledWith('setAlerts', { alerts: { off: ['labs', 'battle'], quiet: { from: 1350, to: 420 }, urgentToo: false } });
    fireEvent.click(screen.getByRole('switch', { name: 'let urgent alerts through' }));
    expect(send).toHaveBeenLastCalledWith('setAlerts', { alerts: { off: ['labs', 'battle'], quiet: { from: 1350, to: 420 }, urgentToo: true } });
  });
});
