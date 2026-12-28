// The Mac app's dashboard on the kept frames (play320.ndjson): every view the tool has is drawn,
// with the panels, the runs, the footer and the logs, and the keys ask the tool as the terminal's do.

import { act, cleanup, fireEvent, render, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { DashShow, DashStatus } from '@towercollect/protocol';
import text from '../../../protocol/fixtures/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { emptyData, RemoteContext, type Remote } from '../remote';
import { Dashboard, ThisWave, battleWords, capital, captureGoesOn, shareOf, wordOf } from './Dashboard';
import { startUi, type DashUi } from './keys';
import { fixtureView, panelsOf } from './MacFixture';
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
    // (From the Overview, the first arrow goes to the first of them.)
    act(() => { fireEvent.keyDown(window, { key: 'ArrowRight' }); });
    for (let step = 0; step < all; step += 1) {
      again();
      const show = asked.at(-1)!;
      seen.add(`${show.view}/${show.capture}`);
      const body = document.querySelector('.mac-view-body') as HTMLElement;
      // (A view that is words alone is a list of its lines, or, a line or two, said in the middle of the stage.)
      expect(body.querySelector('.blocks, .mac-words, .empty:not(.asking)'), `view ${show.view}, graph ${show.capture} is drawn`).not.toBeNull();
      expect(body.textContent).not.toContain('Asking the tool');
      act(() => { fireEvent.keyDown(window, { key: 'ArrowRight' }); });
    }
    expect(seen.size).toBe(all);
  }, 30_000);

  it('opens on the Overview, with the panels, the run and battle shown, how it stands, and the waves under it', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const here = within(container);
    for (const title of ['This wave', 'Total enemies']) expect(here.getByText(title)).toBeTruthy();
    expect(here.getAllByRole('tab').map((tab) => tab.textContent?.replace(/\d+$/, ''))).toEqual(['Last waves', 'Events']);
    expect(container.querySelector('.mac-statusbar .title')?.textContent).toBe(frames.status.title);
    expect(container.querySelector('.mac-which')?.textContent).toContain('Battle 2');
    // How it goes is figures under their names.
    expect([...container.querySelectorAll('.mac-facts > div')].map((each) => each.textContent)).toEqual(['Speedx5.0', 'A wave takes8.0 s', 'Waves / hour450', 'Capturing for0:42:44']);
    expect(container.querySelector('.overview')).not.toBeNull();
    // The logs are shut until they are asked for.
    expect(container.querySelector('.mac-log')).toBeNull();
    // Every group, numbered as its key.
    const groups = within(container.querySelector('.mac-groups') as HTMLElement).getAllByRole('button');
    expect(groups.map((each) => each.textContent)).toEqual(['0Overview', ...frames.hello.groups.map((group, index) => `${index + 1}${group.long}`)]);
  });

  it('shows its keys when they were asked for from another screen, once', () => {
    const shown = { current: 0 };
    const dashboard = () => <RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} keysAsked={1} keysShown={shown} /></RemoteContext.Provider>;
    // Help > Keys brings the dashboard up and asks for them in one step: it is drawn with the asking made.
    const first = render(dashboard());
    expect(first.queryByRole('dialog')).not.toBeNull();
    first.unmount();
    expect(render(dashboard()).queryByRole('dialog')).toBeNull();
  });

  it('a folded dock whose edge is dragged a little is as it was when it is let go', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const dock = container.querySelector('.mac-dock') as HTMLElement, edge = container.querySelector('.mac-dock-edge') as HTMLElement;
    if (!dock.classList.contains('folded')) fireEvent.doubleClick(edge);
    const folded = dock.style.height;
    expect(dock.classList.contains('folded')).toBe(true);
    const at = (type: string, clientY: number) => act(() => { (type === 'pointerdown' ? edge : window).dispatchEvent(new MouseEvent(type, { bubbles: true, clientY })); });
    at('pointerdown', 500);
    at('pointermove', 470);
    expect(dock.style.height).not.toBe(folded);
    at('pointerup', 470);
    expect([dock.classList.contains('folded'), dock.style.height]).toEqual([true, folded]);
  });

  it('asks for the view its keys choose, and draws the tool\'s answer', () => {
    const { asked, steps, again } = drawn();
    expect(asked.at(-1)?.view).toBe(frames.status.defaultView);
    for (const [key, view] of [['2', 5], ['3', 9], ['5', 19], ['7', 16]] as const) {
      act(() => { fireEvent.keyDown(window, { key }); });
      again();
      expect(asked.at(-1)?.view, `key ${key}`).toBe(view);
      const shown = document.querySelector('.mac-view-body .blocks, .mac-view-body .empty:not(.asking)');
      expect(shown, `view ${view} is drawn`).not.toBeNull();
    }
    act(() => { fireEvent.keyDown(window, { key: '[' }); });
    act(() => { fireEvent.keyDown(window, { key: 'r' }); });
    expect(steps).toEqual(['battleBefore', 'home']);
  });

  it('pauses and resumes by the commands the phone sends, where the buttons would', () => {
    const sent = (given: Remote) => (given.actions.send as ReturnType<typeof vi.fn>).mock.calls.map((call) => call[0]);
    const running = capturing();
    const view = render(<RemoteContext.Provider value={running}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    // Running: p pauses, and u, with nothing paused, asks nothing. (It asked, and was refused, until 2026-12-27.)
    act(() => { fireEvent.keyDown(window, { key: 'u' }); });
    act(() => { fireEvent.keyDown(window, { key: 'p' }); });
    expect(sent(running)).toEqual(['pause']);
    const paused = capturing({ state: 'paused' });
    view.rerender(<RemoteContext.Provider value={paused}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    act(() => { fireEvent.keyDown(window, { key: 'p' }); });
    act(() => { fireEvent.keyDown(window, { key: 'u' }); });
    expect(sent(paused)).toEqual(['resume']);
    view.unmount();
    // With no capture neither key asks anything.
    const { given } = drawn();
    act(() => { fireEvent.keyDown(window, { key: 'p' }); });
    act(() => { fireEvent.keyDown(window, { key: 'u' }); });
    expect(sent(given)).toEqual([]);
  });

  it('has the logs in tabs, which l goes through, and a filter of the one showing', () => {
    const { container } = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    const here = within(container);
    const on = () => here.getAllByRole('tab').filter((tab) => tab.getAttribute('aria-selected') === 'true').map((tab) => tab.textContent);
    expect(on()).toEqual(['Last waves']);
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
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
    // And after the last of them they are shut.
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    expect(on()).toEqual(['Last waves']);
    fireEvent.click(here.getByRole('tab', { name: /Events/ }));
    expect(on().map((name) => name?.replace(/\d+$/, ''))).toEqual(['Events']);
    expect(container.querySelector('.mac-dock .events')).not.toBeNull();
  });

  it('marks the logs when the agent warns while they are shut, until its log is looked at', () => {
    const given = remote();
    const viewer = { show: () => {}, step: () => {}, openRun: () => {} };
    const first = data();
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={first} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.tab-mark')).toBeNull();
    const warned = { ...first, agentLog: [...first.agentLog, { at: 1, area: 'push', text: 'messages are not reaching the phone', warn: true }] };
    view.rerender(<RemoteContext.Provider value={given}><Dashboard data={warned} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.tab-mark')).not.toBeNull();
    fireEvent.click(within(view.container).getByRole('button', { name: /^Logs/ }));
    expect(view.container.querySelector('.mac-logs .tab-mark')).not.toBeNull();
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

  it('says why every wave is filmed or not under the switch, at the card\'s width', () => {
    const given = remote();
    const why = 'Lean: a full film every 50 waves, and what the capture decides by on the battle screen: Tier 7, build 1330 has 9 battles recorded in full';
    given.data = { ...given.data, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'running' }, status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out', updatedAt: 0, battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, collect: 'lean', collectWhy: why } };
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={{ show: () => {}, step: vi.fn(), openRun: () => {} }} /></RemoteContext.Provider>);
    const said = view.container.querySelector('.mac-controls .mac-setting-why');
    expect(said?.textContent).toBe(why);
    // (Not in the row with the switch, where it was three short lines beside it.)
    expect(said?.closest('.setting')).toBeNull();
    expect(within(view.container.querySelector<HTMLElement>('.mac-controls')!).getByRole('switch', { name: 'every wave' }).closest('.setting')?.textContent).toBe('Film every wave');
  });

  it('shows what the capture has earned, and not while another run is looked at', () => {
    const given = remote();
    given.data = { ...given.data, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'running' }, status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out', updatedAt: 0, battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, coinsEarnedText: '48.20K', coinsPerHour: 13_500, cellsEarned: 12, gemsGained: 5 } };
    const viewer = { show: () => {}, step: vi.fn(), openRun: () => {} };
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={viewer} /></RemoteContext.Provider>);
    // (Coins an hour is the game's own, from the Battle Report's line in the panels, not the tool's 13.50K since the capture began.)
    expect(view.container.querySelector('.mac-kpis')?.textContent).toBe('Coins earned48.20KCoins / hour446.51MCells12Gems+5');
    const away = data();
    away.frames = { ...away.frames, status: { ...frames.status, scope: 'another run' } };
    view.rerender(<RemoteContext.Provider value={given}><Dashboard data={away} viewer={viewer} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-kpis')).toBeNull();
    fireEvent.click(within(view.container).getByRole('button', { name: /Back to the capture/ }));
    expect(viewer.step).toHaveBeenCalledWith('home');
  });

  it('says what a finished battle earned, by the history, and steps only to a battle there is', () => {
    const given = remote();
    const one = { id: 1, tier: 8, firstWave: 1, lastWave: 2643, rows: 9, skipped: 0, began: 0, lastAt: 1, gems: 12, upgradeLevels: 0, upgradeCost: 0, coins: '7.10B', cells: '3.20K', coinsPerHourGame: '3.98M' };
    given.data = { ...given.data, history: [{ id: '2026-12-08T23-00-15', folders: [], started: 0, lastAt: 1, restarts: 0, live: false, battles: [one, { ...one, id: 2, coins: '1.00B' }] }] };
    const at = (scope: string, battle: string) => {
      const looked = data();
      looked.frames = { ...looked.frames, status: { ...frames.status, scope, runs: [{ name: '12-08 23:00', shown: true, live: false }], footer: { ...frames.status.footer, head: battle } } as DashStatus };
      return <RemoteContext.Provider value={given}><Dashboard data={looked} viewer={{ show: () => {}, step: vi.fn(), openRun: () => {} }} /></RemoteContext.Provider>;
    };
    const view = render(at('2026-12-08T23-00-15#1', ' battle 1 of 2 · 2643 waves · '));
    const steps = () => ['the battle before', 'the battle after'].map((name) => (within(view.container).getByRole('button', { name }) as HTMLButtonElement).disabled);
    expect(view.container.querySelector('.mac-kpis')?.textContent).toBe('Coins7.10BCoins / hour3.98MCells3.20KGems+12');
    expect(steps()).toEqual([true, false]);
    view.rerender(at('2026-12-08T23-00-15', ' battle 2 of 2 · 2643 waves · '));
    expect(view.container.querySelector('.mac-kpis')?.textContent).toContain('1.00B');
    expect(steps()).toEqual([false, true]);
  });

  it('does not call a capture that is starting by the last one\'s word', () => {
    const stopped = data(null, { ...frames.status, word: 'stopped', tone: 'muted' });
    const view = render(<RemoteContext.Provider value={remote()}><Dashboard data={stopped} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-statusbar .word')?.textContent).toBe('stopped');
    const starting = { ...stopped, agent: { host: 'mac', capture: 'starting' } as MacData['agent'] };
    view.rerender(<RemoteContext.Provider value={remote()}><Dashboard data={starting} viewer={{ show: () => {}, step: () => {}, openRun: () => {} }} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-statusbar .word')?.textContent).toBe('a capture is starting');
  });

  it('sets coins an hour beside battles of the same tier, kind and cards at the same wave, and beside nothing where there is none', () => {
    // (The sample's panels say the game's rate, 446.51M an hour, "at wave 320".)
    const like = (cardPreset: string, tier = 6) => ({
      id: cardPreset + tier, folders: ['f'], started: 1, lastAt: 2, restarts: 0, live: false,
      battles: [{ id: 1, tier, firstWave: 1, lastWave: 600, rows: 600, skipped: 0, began: 1, lastAt: 2, gems: 0, upgradeLevels: 0, upgradeCost: 0, cardPreset, course: [[1, 0, 1], [320, 4e8, 3600], [600, 8e8, 7200]] as Array<[number, number, number]> }],
    });
    const given = capturing({ cardPreset: 'Farm', coinsEarnedText: '48.20K' });
    given.data = { ...given.data, history: [like('Farm'), like('Push'), like('Farm', 7)] };
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    const beside = view.container.querySelector('.mac-kpis .beside') as HTMLElement;
    // One Tier 6 battle with the Farm cards had earned 400M an hour by wave 320: this one is 12% over.
    expect(beside.textContent).toBe('▲ 12% vs Farm at this wave');
    expect(beside.title).toBe('1 Tier 6 battle with the Farm cards had earned 400.00M an hour by wave 320');
    // Other cards: none of them has been at this wave, and nothing is said beside the figure.
    const other = capturing({ cardPreset: 'Rush', coinsEarnedText: '48.20K' });
    other.data = { ...other.data, history: given.data.history };
    view.rerender(<RemoteContext.Provider value={other}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-kpis .beside')).toBeNull();
    expect((view.container.querySelector('.mac-kpis .coins + .coins dt') as HTMLElement).title).toContain('No other Tier 6 battle with the Rush cards has been at wave 320 yet');
  });

  /// A capture going, as the phone's screens know one.
  function capturing(part: Partial<NonNullable<Remote['data']['status']>> = {}): Remote {
    const given = remote();
    given.data = {
      ...given.data, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'running' },
      status: { v: 1, mode: 'capture', state: 'capturing', folder: 'out', updatedAt: 0, battle: 1, autoRestart: true, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, tier: 6, wave: 2017, gameSpeed: 5, ...part },
    };
    return given;
  }
  const nobody: MacViewer = { show: () => {}, step: () => {}, openRun: () => {} };

  it('has auto-restart greyed while battles are queued, and says why', () => {
    const given = capturing({ autoRestart: false });
    const restart = (view: ReturnType<typeof render>) => within(view.container).getByRole('switch', { name: 'auto-restart' }) as HTMLButtonElement;
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(restart(view).disabled).toBe(false);
    const queued = { ...given, data: { ...given.data, agent: { ...given.data.agent!, plans: { queue: { entries: [{ id: 'a', start: { kind: 'battle' as const, tier: 9 } }], next: 'a', waiting: null } } } } };
    view.rerender(<RemoteContext.Provider value={queued}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(restart(view).disabled).toBe(true);
    expect(within(view.container).getByText('Off while battles are queued')).toBeTruthy();
  });

  it('says which run is looked at, that it is not the capture, and whose the controls are', () => {
    const away = data();
    away.frames = { ...away.frames, status: { ...frames.status, scope: 'another run', tone: 'accent', word: 'another run · the capture goes on: Tier 6 · Wave 2017 · r returns', runs: [{ name: '12-08 23:00', shown: true, live: false }, { name: 'play320', shown: false, live: true }] } };
    const view = render(<RemoteContext.Provider value={capturing()}><Dashboard data={away} viewer={nobody} /></RemoteContext.Provider>);
    const band = view.container.querySelector('.mac-away') as HTMLElement;
    expect(band.textContent).toContain('not the live capture');
    expect(band.textContent).toContain('the capture goes on: Tier 6 · Wave 2017');
    expect(band.textContent).toMatch(/Viewing .*23:00/);
    // The word under the title is the run's own, without what the band already says.
    expect(view.container.querySelector('.mac-statusbar .word')?.textContent).toBe('another run');
    expect(view.container.querySelector('.mac-controls-of')?.textContent).toBe('Live captureTier 6 · Wave 2,017');
    // With the capture's own run shown, the controls need no name.
    view.rerender(<RemoteContext.Provider value={capturing()}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-controls-of')).toBeNull();
    expect(view.container.querySelector('.mac-away')).toBeNull();
  });

  it('has a control wait where it was pressed, until its command is answered', () => {
    const given = capturing();
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    const pause = () => within(view.container.querySelector('.mac-actions') as HTMLElement).getAllByRole('button')[0] as HTMLButtonElement;
    expect(pause().textContent).toBe('Pausep');
    expect(pause().disabled).toBe(false);
    const asked = { ...given, data: { ...given.data, commands: [{ id: 'c1', type: 'pause' as const, state: 'accepted' as const, createdAt: Date.now() }] } };
    view.rerender(<RemoteContext.Provider value={asked}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(pause().textContent).toBe('Pausing…p');
    expect(pause().disabled).toBe(true);
    expect(pause().getAttribute('aria-busy')).toBe('true');
  });

  it('says why a capture is in trouble, and opens the run\'s log at it', () => {
    const stalled = data(null, { ...frames.status, quiet: 2, tone: 'bad', word: 'stalled: no new wave for 2:14' });
    const view = render(<RemoteContext.Provider value={capturing()}><Dashboard data={stalled} viewer={nobody} /></RemoteContext.Provider>);
    expect(within(view.container).getByRole('alert').textContent).toContain('The capture has stalled');
    // The agent's log is showing; "See the log" goes to the run's.
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    act(() => { fireEvent.keyDown(window, { key: 'l' }); });
    const on = () => within(view.container).getAllByRole('tab').filter((tab) => tab.getAttribute('aria-selected') === 'true').map((tab) => tab.textContent);
    expect(on()).toEqual(['Last waves', 'Agent log']);
    fireEvent.click(within(view.container).getByRole('button', { name: 'See the log' }));
    expect(on()).toEqual(['Last waves', 'Run log']);
    // A run that reads on says nothing of the kind.
    view.rerender(<RemoteContext.Provider value={capturing()}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(within(view.container).queryByRole('alert')).toBeNull();
    // The reader failing is the phone's status to say: it is said here too.
    view.rerender(<RemoteContext.Provider value={capturing({ recogniserFailing: true })}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(within(view.container).getByRole('alert').textContent).toContain('Text recognition is failing');
  });

  it('offers to start a run where none is going, and says why the last one stopped', () => {
    const given = remote();
    given.data = { ...given.data, agent: { online: true, lastSeen: 0, host: 'mac', version: 2, capture: 'none', lastExit: 'The game closed, and the capture ended with it.' } };
    const onStart = vi.fn();
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={data()} viewer={nobody} onStart={onStart} /></RemoteContext.Provider>);
    const controls = view.container.querySelector('.mac-controls') as HTMLElement;
    expect(controls.textContent).toContain('No capture running');
    expect(controls.textContent).toContain('The game closed');
    fireEvent.click(within(controls).getByRole('button', { name: 'Start a run' }));
    expect(onStart).toHaveBeenCalled();
  });

  it('keeps what was last heard with the agent lost, and asks nothing of it', () => {
    const given = capturing();
    const steps: string[] = [];
    const lost = { ...data(), link: { up: false as const, why: 'the agent on this Mac has gone' } };
    const view = render(<RemoteContext.Provider value={given}><Dashboard data={lost} viewer={{ ...nobody, step: (name) => steps.push(name) }} stale /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-statusbar .title')?.textContent).toBe(frames.status.title);
    expect(view.container.querySelector('.mac-controls')?.textContent).toContain('The agent is not reached');
    // What the run had earned stays, and is said as what was last heard.
    expect(view.container.querySelector('.mac-kpis')).not.toBeNull();
    expect(view.container.querySelector('.mac-statusbar .word')?.textContent).toContain('last heard');
    act(() => { fireEvent.keyDown(window, { key: 'p' }); });
    act(() => { fireEvent.keyDown(window, { key: '[' }); });
    expect(given.actions.send).not.toHaveBeenCalled();
    expect(steps).toEqual([]);
  });

  it('says a capture on its way step by step, and a fresh install what to do first', () => {
    const none = { ...data(), frames: { hello: null, status: null, panels: null, view: null, detail: null } };
    const starting = { ...none, agent: { host: 'mac', capture: 'starting' as const, lastExit: null, startedCapture: true, tool: 'capture' as const, shown: null, phoneLink: { status: 'off' as const }, databaseUp: false, phonesOnline: 0, updatedAt: 0 } };
    const view = render(<RemoteContext.Provider value={remote()}><Dashboard data={starting} viewer={nobody} /></RemoteContext.Provider>);
    const steps = [...view.container.querySelectorAll('.mac-steps li')].map((step) => `${step.className}:${step.textContent}`);
    expect(steps).toEqual(['done:The agent is up', 'done:The capture tool is built', 'done:The capture tool is started', 'doing:The game is found', ':The first wave is read']);
    // Waiting for the build, which can take minutes: for how long so far, and the way to call it off.
    const given = remote();
    view.rerender(<RemoteContext.Provider value={given}><Dashboard data={{ ...starting, agent: { ...starting.agent, tool: null, buildingSince: Date.now() - 80_000 } }} viewer={nobody} /></RemoteContext.Provider>);
    expect(view.container.querySelector('.mac-steps .doing')?.textContent).toBe('The capture tool is built');
    expect(view.container.textContent).toContain('1m 20s so far');
    fireEvent.click(view.getByRole('button', { name: "Don't start it" }));
    expect(given.actions.send).toHaveBeenCalledWith('stopTool');
    const fresh = remote();
    fresh.data = { ...fresh.data, historyLoaded: true, history: [] };
    view.rerender(<RemoteContext.Provider value={fresh}><Dashboard data={none} viewer={nobody} onStart={() => {}} /></RemoteContext.Provider>);
    expect(view.container.textContent).toContain('Welcome to TowerCollect');
    expect(view.container.querySelectorAll('.mac-how li').length).toBe(3);
  });

  it('does not say that no capture runs while the agent is not reached, and offers to try again', () => {
    const none = { ...data(), link: { up: false as const, why: 'gone' }, frames: { hello: null, status: null, panels: null, view: null, detail: null } };
    const onRetry = vi.fn();
    const view = render(<RemoteContext.Provider value={remote()}><Dashboard data={none} viewer={nobody} onStart={() => {}} onRetry={onRetry} stale /></RemoteContext.Provider>);
    expect(view.container.textContent).toContain('Not connected to the agent');
    expect(view.container.textContent).not.toContain('No capture running');
    fireEvent.click(view.getByRole('button', { name: 'Try again now' }));
    expect(onRetry).toHaveBeenCalled();
  });

  it('sends a first start to the setup while a permission is missing, not to a run that cannot be read', () => {
    const none = { ...data(), frames: { hello: null, status: null, panels: null, view: null, detail: null } };
    const onSetup = vi.fn();
    const view = render(<RemoteContext.Provider value={remote()}><Dashboard data={none} viewer={nobody} onStart={() => {}} onSetup={onSetup} /></RemoteContext.Provider>);
    expect(view.queryByRole('button', { name: 'Start a run' })).toBeNull();
    fireEvent.click(view.getByRole('button', { name: 'Open Setup' }));
    expect(onSetup).toHaveBeenCalled();
  });

  it('has how the readings were made over the Capture group\'s graphs, and says so above only when several in a row failed', () => {
    const view = render(<RemoteContext.Provider value={capturing()}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    expect(view.container.textContent).not.toContain('glyph');
    act(() => { fireEvent.keyDown(window, { key: '6' }); });
    expect(view.container.querySelector('.mac-readers')?.textContent).toContain('wave info 332 glyph');
    expect(within(view.container).queryByRole('alert')).toBeNull();
    const failing = data(null, { ...frames.status, footer: { ...frames.status.footer!, count: { t: '4 incomplete (the last 3 in a row)', c: 'bad' } } });
    view.rerender(<RemoteContext.Provider value={capturing()}><Dashboard data={failing} viewer={nobody} /></RemoteContext.Provider>);
    expect(within(view.container).getByRole('alert').textContent).toContain('4 incomplete (the last 3 in a row)');
  });

  it('says which battle of the run is shown', () => {
    const said = (head: string, battles?: number) => battleWords({ ...frames.status, footer: { ...frames.status.footer!, head } }, battles);
    expect(said(' battle 2 of 5 · 300 waves · ')).toBe('Battle 2 of 5');
    expect(said(' battle 2 · 320 waves (332 in the run) · ', 2)).toBe('Battle 2 of 2');
    expect(said(' 320 waves · ', 1)).toBe('Battle 1');
  });

  it('says of its keys as many groups of views as the tool has', () => {
    const view = render(<RemoteContext.Provider value={remote()}><Dashboard data={data()} viewer={nobody} /></RemoteContext.Provider>);
    fireEvent.keyDown(window, { key: '?' });
    expect(view.getByRole('dialog', { name: 'the keys' }).textContent).toContain(`1 – ${frames.hello.groups.length}`);
  });

  it('says how a run stands without the terminal\'s keys', () => {
    expect(wordOf('paused · u carries on')).toBe('paused');
    expect(captureGoesOn('another run, battle 2 of 3 · the capture goes on: Tier 6 · Wave 2017 · r returns')).toBe('Tier 6 · Wave 2017');
    expect(captureGoesOn('capturing')).toBeNull();
    expect(capital('how each wave was read')).toBe('How each wave was read');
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

  it('cuts the graphs by wave to a range of waves, asks the tool for it, and lets it go again', () => {
    const asked: DashShow[] = [];
    const box = { data: data(null) };
    const viewer: MacViewer = { show: (show) => { asked.push(show); box.data = data(fixtureView(show)); }, step: () => {}, openRun: () => {} };
    const given = remote();
    // (The window keeps what the keys have chosen: here it begins with a range dragged on a graph.)
    function Held() {
      const state = useState<DashUi>({ ...startUi, overview: false, slice: { from: 100, to: 180 } });
      return <Dashboard data={box.data} viewer={viewer} state={state} />;
    }
    const view = render(<RemoteContext.Provider value={given}><Held /></RemoteContext.Provider>);
    const again = () => view.rerender(<RemoteContext.Provider value={given}><Held /></RemoteContext.Provider>);
    again();
    // The tool is asked for the view over the range, and the graph is one a range can be dragged on.
    expect(asked.at(-1)).toMatchObject({ from: 100, to: 180 });
    expect(view.container.querySelector('.chart.sliceable')).not.toBeNull();
    const tools = () => view.getByRole('group', { name: 'the waves the graphs show' });
    const first = within(tools()).getByLabelText('the first wave shown') as HTMLInputElement;
    expect(first.value).toBe('100');
    expect((within(tools()).getByLabelText('the last wave shown') as HTMLInputElement).value).toBe('180');
    // An end typed, and taken with Enter: the tool is asked for the new range.
    fireEvent.change(first, { target: { value: '120' } });
    fireEvent.keyDown(first, { key: 'Enter' });
    again();
    expect(asked.at(-1)).toMatchObject({ from: 120, to: 180 });
    // The keys are not the dashboard's while a wave is typed: "2" is a digit, not a group of views.
    const view0 = asked.at(-1)!.view;
    fireEvent.keyDown(within(tools()).getByLabelText('the last wave shown'), { key: '2' });
    again();
    expect(asked.at(-1)!.view).toBe(view0);
    // A view of the battle as a whole keeps the range, dimmed: it is for the graphs by wave.
    act(() => { window.dispatchEvent(new KeyboardEvent('keydown', { key: '6' })); });
    again();
    again();
    expect(asked.at(-1)).toMatchObject({ from: 120, to: 180 });
    // Every wave again: the range is gone from the bar and from what is asked.
    fireEvent.click(within(tools()).getByText('All waves'));
    again();
    expect('from' in asked.at(-1)!).toBe(false);
    expect(view.queryByRole('group', { name: 'the waves the graphs show' })).toBeNull();
  });
});

it('the chances are one bar cut by them, drawn only where every one of them was read', () => {
  const view = render(<RemoteContext value={remote()}><ThisWave panels={frames.panels} live /></RemoteContext>);
  const chances = frames.panels.thisWave.chances;
  // A piece for each chance that is not nought, as wide as the chance is; the names and figures under it.
  const pieces = [...view.container.querySelectorAll<HTMLElement>('.chances .mix i')];
  expect(pieces.map((piece) => Number(piece.style.flexGrow))).toEqual(chances.map((chance) => shareOf(chance.text)).filter((share) => share! > 0));
  for (const chance of chances) expect(view.container.querySelector('.chances')?.textContent).toContain(chance.name + chance.text.trim());
  // One of them not read: no bar says what it cannot, and the figures stand as they are.
  const unread = chances.map((chance, at) => (at === 1 ? { ...chance, text: '?' } : chance));
  view.rerender(<RemoteContext value={remote()}><ThisWave panels={{ ...frames.panels, thisWave: { ...frames.panels.thisWave, chances: unread } }} live /></RemoteContext>);
  expect(view.container.querySelector('.chances .mix')).toBeNull();
  expect(view.container.querySelectorAll('.chances span').length).toBe(chances.length);
  expect(shareOf('52%')).toBe(52);
  expect(shareOf(' 0.5%')).toBe(0.5);
  expect(shareOf('?')).toBeNull();
});

it('the facts of a line are each one piece, and the dot between two ends the first of them', () => {
  const view = render(<RemoteContext value={remote()}><ThisWave panels={frames.panels} live /></RemoteContext>);
  const lines = [...view.container.querySelectorAll('.mac-lines dd')];
  expect(lines.length).toBeGreaterThan(0);
  for (const line of lines) {
    const facts = [...line.querySelectorAll('.fact')];
    expect(facts.length).toBeGreaterThan(0);
    // Every fact but the last ends in the dot, and none begins with it.
    facts.forEach((fact, at) => {
      expect(fact.textContent!.trimStart().startsWith('·')).toBe(false);
      expect(fact.textContent!.endsWith(' ·')).toBe(at < facts.length - 1);
    });
  }
});

it('a wave not read yet is said to be that once, and no question mark stands in the panel', () => {
  const view = render(<RemoteContext value={remote()}><ThisWave panels={panelsOf('ready', frames.panels)} live /></RemoteContext>);
  expect(view.container.textContent).toContain('Not read yet');
  expect(view.container.textContent).not.toContain('?');
  expect(view.container.querySelector('.chances')).toBeNull();
  // One figure alone not read is said beside its name, and the others stand.
  view.rerender(<RemoteContext value={remote()}><ThisWave panels={{ ...frames.panels, thisWave: { ...frames.panels.thisWave, rate: '?' } }} live /></RemoteContext>);
  expect(view.container.querySelector('.mac-pairs')?.textContent).toContain('Spawn ratenot read yet');
  expect(view.container.querySelector('.chances')).not.toBeNull();
});
