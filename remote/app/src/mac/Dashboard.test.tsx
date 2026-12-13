// The Mac app's dashboard on the kept frames (play320.ndjson): every view the tool has is drawn,
// with the panels, the runs, the footer and the logs, and the keys ask the tool as the terminal's do.

import { act, cleanup, fireEvent, render, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { DashShow } from '@towercollect/protocol';
import text from '../../../../dashboard/testdata/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { Dashboard, wordOf } from './Dashboard';
import { fixtureView } from './MacFixture';
import { takeFrame, type MacData, type MacViewer } from './macRemote';

const frames = readFixture(text);

function remote(): Remote {
  return { data: { ...emptyData, access: 'ok', connected: true }, actions: { send: vi.fn(), requestView: vi.fn(), leaveView: vi.fn(), verifyAgain: vi.fn(), allowSpeedWidget: vi.fn(), stopSpeedWidget: vi.fn(), signOut: vi.fn() }, user: null };
}

function data(view: MacData['frames']['view'] = null, status = frames.status): MacData {
  return {
    link: { up: true }, agent: null,
    frames: { hello: frames.hello, status, panels: frames.panels, view, detail: null },
    log: frames.log?.lines ?? [], agentLog: [{ at: 0, area: 'agent', text: 'the agent is up' }], events: [],
  };
}

/// The dashboard drawn, with a viewer that answers each asking with the kept frame of the view.
function drawn(statusOf: (status: typeof frames.status) => typeof frames.status = (status) => status) {
  const status = statusOf(frames.status);
  const asked: DashShow[] = [];
  const steps: string[] = [];
  const box = { data: data(null, status) };
  const viewer: MacViewer = {
    show: (show) => { asked.push(show); box.data = data(fixtureView(show), status); },
    step: (name) => steps.push(name),
    openRun: () => {},
  };
  const given = remote();
  const view = render(<RemoteContext.Provider value={given}><Dashboard data={box.data} viewer={viewer} /></RemoteContext.Provider>);
  const again = () => view.rerender(<RemoteContext.Provider value={given}><Dashboard data={box.data} viewer={viewer} /></RemoteContext.Provider>);
  return { asked, steps, again, given };
}

afterEach(cleanup);

describe('the Mac app\'s dashboard', () => {
  it('draws every view the tool has, and each of a view\'s own graphs, each from its own frame', () => {
    const { asked, again } = drawn();
    const views = frames.hello.groups.flatMap((group) => group.views);
    const all = views.reduce((sum, each) => sum + Math.max(1, each.inner), 0);
    const seen = new Set<string>();
    for (let step = 0; step < all; step += 1) {
      again();
      const show = asked.at(-1)!;
      seen.add(`${show.view}/${show.capture}`);
      const body = document.querySelector('.mac-view-body') as HTMLElement;
      expect(body.querySelector('.blocks'), `view ${show.view}, graph ${show.capture} is drawn`).not.toBeNull();
      expect(body.textContent).not.toContain('Asking the tool');
      act(() => { fireEvent.keyDown(window, { key: 'ArrowRight' }); });
    }
    expect(seen.size).toBe(all);
  }, 30_000);

  it('draws the panels, the runs, the header, the footer and the dock of waves and logs', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const here = within(container);
    for (const title of ['This wave', 'Total enemies']) expect(here.getByText(title)).toBeTruthy();
    expect(here.getAllByRole('tab').map((tab) => tab.textContent?.replace(/\d+$/, ''))).toEqual(['Last waves', 'Events', 'Run log', 'Votes & training', 'Agent log']);
    expect(container.querySelector('.mac-statusbar .title')?.textContent).toBe(frames.status.title);
    expect(container.querySelectorAll('.mac-run').length).toBe((frames.status.runs ?? []).length);
    expect(container.querySelector('.mac-footer')).not.toBeNull();
    expect(container.querySelectorAll('.mac-log p').length).toBeGreaterThan(1);
    // Every group, numbered as its key.
    const groups = within(container.querySelector('.mac-groups') as HTMLElement).getAllByRole('button');
    expect(groups.map((each) => each.textContent)).toEqual(frames.hello.groups.map((group, index) => `${index + 1}${group.long}`));
  });

  it('asks for the view its keys choose, and draws the tool\'s answer', () => {
    const { asked, steps, again } = drawn();
    expect(asked.at(-1)?.view).toBe(frames.status.defaultView);
    for (const [key, view] of [['2', 5], ['3', 9], ['6', 16]] as const) {
      act(() => { fireEvent.keyDown(window, { key }); });
      again();
      expect(asked.at(-1)?.view, `key ${key}`).toBe(view);
      const shown = document.querySelector('.mac-view-body .blocks');
      expect(shown, `view ${view} is drawn`).not.toBeNull();
    }
    act(() => { fireEvent.keyDown(window, { key: '[' }); });
    act(() => { fireEvent.keyDown(window, { key: 'r' }); });
    expect(steps).toEqual(['battleBefore', 'home']);
  });

  it('pauses and resumes by the commands the phone sends', () => {
    const { given } = drawn();
    act(() => { fireEvent.keyDown(window, { key: 'p' }); });
    act(() => { fireEvent.keyDown(window, { key: 'u' }); });
    expect((given.actions.send as ReturnType<typeof vi.fn>).mock.calls.map((call) => call[0])).toEqual(['pause', 'resume']);
  });

  it('has the logs in tabs, which l goes through, and a filter of the one showing', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const here = within(container);
    const on = () => here.getAllByRole('tab').filter((tab) => tab.getAttribute('aria-selected') === 'true').map((tab) => tab.textContent);
    expect(on()).toEqual(['Last waves', 'Run log']);
    const all = container.querySelectorAll('.mac-log p').length;
    expect(all).toBe((frames.log?.lines ?? []).length);
    // The filter keeps the lines that have the text.
    fireEvent.change(here.getByLabelText('filter the log'), { target: { value: 'matcher learned' } });
    const kept = [...container.querySelectorAll('.mac-log p')].map((line) => line.textContent ?? '');
    expect(kept.length).toBeGreaterThan(0);
    expect(kept.length).toBeLessThan(all);
    expect(kept.every((line) => line.includes('matcher learned'))).toBe(true);
    fireEvent.change(here.getByLabelText('filter the log'), { target: { value: '' } });
    // l: the votes and the training, then the agent's log, then the run's again.
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    expect(on()).toEqual(['Last waves', 'Votes & training']);
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    expect(on()).toEqual(['Last waves', 'Agent log']);
    expect(container.querySelector('.mac-log')?.textContent).toContain('the agent is up');
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    expect(on()).toEqual(['Last waves', 'Run log']);
    // The other pane's tabs are its own.
    fireEvent.click(here.getByRole('tab', { name: /Events/ }));
    expect(on().map((name) => name?.replace(/\d+$/, ''))).toEqual(['Events', 'Run log']);
    expect(container.querySelector('.mac-dock .events')).not.toBeNull();
  });

  it('marks the agent\'s tab when it warns while another log shows', () => {
    const given = remote();
    const viewer = { show: () => {}, step: () => {}, openRun: () => {} };
    const first = data();
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={first} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.tab-mark')).toBeNull();
    const warned = { ...first, agentLog: [...first.agentLog, { at: 1, area: 'push', text: 'messages are not reaching the phone', warn: true }] };
    view.rerender(<RemoteContext.Provider value={given}><Dashboard data={warned} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.tab-mark')).not.toBeNull();
    fireEvent.click(within(view.container).getByRole('tab', { name: /Agent log/ }));
    expect(view.container.querySelector('.tab-mark')).toBeNull();
  });

  it('opens the list of all runs on the run that is shown', () => {
    const { asked, again } = drawn((status) => ({ ...status, runs: [{ name: 'a', shown: false, live: false }, { name: 'b', shown: true, live: false }, { name: 'c', shown: false, live: false }, { name: 'd', shown: false, live: true }] }));
    const runsView = frames.hello.groups.flatMap((group) => group.views).find((each) => each.steps === 'pick' && /\bruns\b/i.test(each.long))!;
    const group = frames.hello.groups.findIndex((each) => each.views.includes(runsView));
    for (let press = 0; press < 8 && asked.at(-1)?.view !== runsView.id; press += 1) {
      act(() => { fireEvent.keyDown(window, { key: String(group + 1) }); });
      again();
    }
    again();
    // The newest run is the list's first row: b is the third of four from there.
    expect(asked.at(-1)).toMatchObject({ view: runsView.id, pick: 2 });
  });

  it('shows what the capture has earned, and not while another run is looked at', () => {
    const given = remote();
    given.data = { ...given.data, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'running' }, status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out', updatedAt: 0, battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, coinsEarnedText: '48.20K', coinsPerHour: 13_500, cellsEarned: 12, gemsGained: 5 } };
    const viewer = { show: () => {}, step: vi.fn(), openRun: () => {} };
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-kpis')?.textContent).toBe('Coins earned48.20KCoins / hour13.50KCells12Gems+5');
    const away = data();
    away.frames = { ...away.frames, status: { ...frames.status, scope: 'another run' } };
    view.rerender(<RemoteContext.Provider value={given}><Dashboard data={away} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-kpis')).toBeNull();
    fireEvent.click(within(view.container).getByRole('button', { name: /Back to the capture/ }));
    expect(viewer.step).toHaveBeenCalledWith('home');
  });

  it('says how a run stands without the terminal\'s keys', () => {
    expect(wordOf('a finished run · { } other runs · [ ] its battles')).toBe('a finished run');
    expect(wordOf('another run · r returns')).toBe('another run');
    expect(wordOf('capturing')).toBe('capturing');
    expect(wordOf('paused · reader failing')).toBe('paused · reader failing');
  });

  it('keeps the run\'s log from a hello on, each line once', () => {
    let taken = takeFrame(data().frames, [], { type: 'hello' });
    taken = takeFrame(taken.frames, taken.log, { type: 'log', lines: [{ id: 1, kind: 'wave', text: 'W1' }, { id: 2, kind: 'vote', text: 'W2 by vote' }] } as never);
    taken = takeFrame(taken.frames, taken.log, { type: 'log', lines: [{ id: 2, kind: 'vote', text: 'W2 by vote' }, { id: 3, kind: 'wave', text: 'W3' }] } as never);
    expect(taken.log.map((line) => line.id)).toEqual([1, 2, 3]);
    // Another run shown: its log starts afresh.
    taken = takeFrame(taken.frames, taken.log, { type: 'hello' });
    expect(taken.log).toEqual([]);
  });
});
