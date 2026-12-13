// The Mac app's dashboard on the kept frames (play320.ndjson): every view the tool has is drawn,
// with the panels, the runs, the footer and the logs, and the keys ask the tool as the terminal's do.

import { act, cleanup, fireEvent, render, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { DashShow } from '@towercollect/protocol';
import text from '../../../../dashboard/testdata/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { Dashboard } from './Dashboard';
import { fixtureView } from './MacFixture';
import { takeFrame, type MacData, type MacViewer } from './macRemote';

const frames = readFixture(text);

function remote(): Remote {
  return { data: { ...emptyData, access: 'ok', connected: true }, actions: { send: vi.fn(), requestView: vi.fn(), leaveView: vi.fn(), verifyAgain: vi.fn(), allowSpeedWidget: vi.fn(), stopSpeedWidget: vi.fn(), signOut: vi.fn() }, user: null };
}

function data(view: MacData['frames']['view'] = null): MacData {
  return {
    link: { up: true }, agent: null,
    frames: { hello: frames.hello, status: frames.status, panels: frames.panels, view, detail: null },
    log: frames.log?.lines ?? [], agentLog: [{ at: 0, area: 'agent', text: 'the agent is up' }], events: [],
  };
}

/// The dashboard drawn, with a viewer that answers each asking with the kept frame of the view.
function drawn() {
  const asked: DashShow[] = [];
  const steps: string[] = [];
  const box = { data: data() };
  const viewer: MacViewer = {
    show: (show) => { asked.push(show); box.data = data(fixtureView(show)); },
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

  it('draws the panels, the runs, the header, the footer and both logs', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const here = within(container);
    for (const title of ['THIS WAVE', 'TOTAL ENEMIES', 'EVENTS', 'LAST WAVES', 'AGENT LOG']) expect(here.getByText(title)).toBeTruthy();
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
