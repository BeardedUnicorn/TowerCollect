// The Mac app's keys, on the kept frames (play320.ndjson). Each case was one of the terminal
// dashboard's own tests (a program in Go, removed 2026-12-14), so a key does in the window what it
// did in the terminal.

import { describe, expect, it } from 'vitest';
import text from '../../../protocol/fixtures/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { answered, dashKey, logAll, logOff, logReaders, logShows, showOf, sliceOf, startUi as opensAt, viewOf, type DashUi, type KeyOutcome } from './keys';

const { hello, status } = readFixture(text);

/// The terminal had no Overview: its tests begin on the tool's own first view.
const startUi: DashUi = { ...opensAt, overview: false };

/// Presses keys one after another: what is shown after, and every step and command asked on the way.
function press(ui: DashUi, ...keys: string[]): { ui: DashUi; asked: KeyOutcome[] } {
  const asked: KeyOutcome[] = [];
  for (const key of keys) {
    const outcome = dashKey(key, ui, hello, status);
    ui = outcome.ui;
    if (outcome.step || outcome.command) asked.push(outcome);
  }
  return { ui, asked };
}

describe('the keys, as the terminal has them', () => {
  it('starts on the view the tool says to show first', () => {
    expect(showOf(startUi, status)).toMatchObject({ view: status.defaultView, detail: -1 });
  });

  it('a group\'s key shows its first view, and then its next (TestAGroupsKeyShowsItsFirstViewAndThenItsNext)', () => {
    let { ui } = press(startUi, '2');
    expect(viewOf(ui, status)).toBe(5);
    ({ ui } = press(ui, '2', '2', '2', '2'));
    expect(viewOf(ui, status)).toBe(5);
    // Cards and Perks is the group after Battle: its key shows the cards, and pressed again the perks.
    ({ ui } = press(ui, '5'));
    expect(viewOf(ui, status)).toBe(19);
    ({ ui } = press(ui, '5'));
    expect(viewOf(ui, status)).toBe(20);
    ({ ui } = press(ui, '6'));
    expect([viewOf(ui, status), ui.capture]).toEqual([15, 0]);
    // The Capture group has one view with graphs of its own: its key goes through them.
    ({ ui } = press(ui, '6', '6'));
    expect(ui.capture).toBe(2);
    expect(showOf(ui, status)).toMatchObject({ view: 15, capture: 2 });
  });

  it('the arrows go through every view and a view\'s graphs (TestTheArrowsGoThroughEveryViewAndTheCapturesGraphs)', () => {
    let { ui } = press(startUi, 'left');
    expect(viewOf(ui, status)).toBe(18);
    ({ ui } = press(ui, 'left'));
    expect([viewOf(ui, status), ui.capture]).toEqual([17, 3]);
    ({ ui } = press(ui, 'left'));
    expect([viewOf(ui, status), ui.capture]).toEqual([17, 2]);
    ({ ui } = press(ui, 'right', 'right', 'right'));
    expect(viewOf(ui, status)).toBe(0);
    ({ ui } = press(ui, 'tab'));
    expect(viewOf(ui, status)).toBe(1);
  });

  it('a wave stepped to past the oldest is the oldest, and the next step back is a newer one', () => {
    const { ui } = press(startUi, 'd', ...Array<string>(20).fill(','));
    expect(ui.detail).toBe(20);
    // The tool has twelve waves: it shows the oldest, and says so.
    const held = answered(ui, { ...showOf(ui, status), seq: 7, detail: 11 }, 7);
    expect(held.detail).toBe(11);
    expect(press(held, '.').ui.detail).toBe(10);
    // With no wave's table open the answer opens none.
    expect(answered(startUi, { ...showOf(startUi, status), seq: 7, detail: 3 }, 7).detail).toBe(-1);
  });

  it('the tool\'s keys are asked of it; q stops nothing here (TestTheKeysThatAreTheCaptureToolsAreSentToIt)', () => {
    const { asked } = press(startUi, 'p', 'u', 'space', 'e', 'q');
    expect(asked.map((each) => each.command ?? each.step)).toEqual(['pause', 'resume', 'replayPause', 'replayEnd']);
    // Any key puts the help away.
    let { ui } = press(startUi, '?');
    expect(ui.help).toBe(true);
    ({ ui } = press(ui, '1'));
    expect(ui.help).toBe(false);
    expect(viewOf(ui, status)).toBe(status.defaultView);
  });

  it(', and . step through what the view has (TestCommaAndFullStopStepThroughWhatTheViewHas)', () => {
    let { ui } = press(startUi, '2', '2', '2', ',');
    expect([viewOf(ui, status), ui.infoType]).toEqual([7, -1]);
    // The tool says what the number came to, in its answer to the newest asking.
    ui = answered(ui, { ...showOf(ui, status), infoType: 11, seq: 4 }, 4);
    expect(ui.infoType).toBe(11);
    // An answer to an older asking does not undo a newer key.
    ({ ui } = press(ui, '.', '.'));
    ui = answered(ui, { ...showOf(ui, status), infoType: 0, seq: 4 }, 5);
    expect(ui.infoType).toBe(13);
    // A wave's table: d opens it on the newest wave, the comma steps back, Esc closes.
    ({ ui } = press(ui, 'd', ',', ','));
    expect(ui.detail).toBe(2);
    ({ ui } = press(ui, 'esc'));
    expect(ui.detail).toBe(-1);
  });

  it('the log key opens the logs, goes through them and shuts them (TestTheLogKeyGoesThroughItsFilters)', () => {
    let { ui } = press(startUi, 'l');
    expect([ui.logs, ui.logFilter]).toEqual([true, logAll]);
    ({ ui } = press(ui, 'l'));
    expect([ui.logs, ui.logFilter]).toEqual([true, logReaders]);
    ({ ui } = press(ui, 'l'));
    expect([ui.logs, ui.logFilter]).toEqual([true, logOff]);
    ({ ui } = press(ui, 'l'));
    expect(ui.logs).toBe(false);
    // Esc shuts them, before it closes a wave's table under them.
    ({ ui } = press({ ...startUi, detail: 0 }, 'l', 'esc'));
    expect([ui.logs, ui.detail]).toEqual([false, 0]);
    expect(logShows(logReaders, { kind: 'vote', text: '' })).toBe(true);
    expect(logShows(logReaders, { kind: 'wave', text: 'W12 read by vote' })).toBe(true);
    expect(logShows(logReaders, { kind: 'note', text: 'gems' })).toBe(false);
    expect(logShows(logOff, { kind: 'vote', text: '' })).toBe(false);
  });

  it('the battle and run keys are asked of the tool, and Enter opens a row only where there are rows (TestTheBattleAndRunKeysAreSentToTheCaptureTool)', () => {
    const { asked } = press(startUi, '[', ']', '{', '}', 'r');
    expect(asked.map((each) => each.step)).toEqual(['battleBefore', 'battleAfter', 'runBefore', 'runAfter', 'home']);
    expect(press(startUi, 'enter').asked).toEqual([]);
    const picking = { ...hello, groups: hello.groups.map((group, index) => index === 0 ? { ...group, views: group.views.map((view, at) => at === 0 ? { ...view, steps: 'pick' } : view) } : group) };
    let ui = startUi;
    for (const key of ['.', '.']) ui = dashKey(key, ui, picking, status).ui;
    const opened = dashKey('enter', ui, picking, status);
    expect(opened.step).toBe('open');
    expect(opened.withShow).toBe(true);
    expect(showOf(opened.ui, status).pick).toBe(2);
  });

  it('a range of waves is asked of the tool with every view, taken as the tool drew it, and let go by Esc', () => {
    // No range: the asking is as it was before there were ranges.
    expect('from' in showOf(startUi, status)).toBe(false);
    const sliced: DashUi = { ...startUi, slice: { from: 100, to: 180 } };
    expect(showOf(sliced, status)).toMatchObject({ from: 100, to: 180 });
    // Another view keeps it: every graph by wave of the battle follows the range.
    expect(showOf(press(sliced, '2').ui, status)).toMatchObject({ from: 100, to: 180 });
    // The tool held it to the battle's waves: that is the range from then on.
    const show = { ...showOf(sliced, status), seq: 7 };
    expect(answered(sliced, { ...show, from: 100, to: 160 }, 7).slice).toEqual({ from: 100, to: 160 });
    // A view that is not by wave answers with none, and the range waits for the views that are.
    expect(answered(sliced, { ...show, from: null, to: null }, 7).slice).toEqual({ from: 100, to: 180 });
    expect(answered(startUi, { ...showOf(startUi, status), seq: 7, from: 5, to: 50 }, 7).slice).toBeNull();
    // Esc closes a wave's table first, and then lets the range go.
    const open = press({ ...sliced, detail: 0 }, 'esc').ui;
    expect(open.detail).toBe(-1);
    expect(open.slice).toEqual({ from: 100, to: 180 });
    expect(press(open, 'esc').ui.slice).toBeNull();
  });

  it('0 is the Overview, which the window opens on, and every other key of a view leaves it', () => {
    expect(opensAt.overview).toBe(true);
    // A group's key is its first view, though it is the group under the Overview; the arrows go to either end.
    expect(press(opensAt, '1').ui).toMatchObject({ overview: false, chosen: 0 });
    expect(press(opensAt, 'right').ui).toMatchObject({ overview: false, chosen: 0 });
    expect(press(opensAt, 'left').ui).toMatchObject({ overview: false, chosen: 18 });
    expect(press(opensAt, '2', '2', '0').ui).toMatchObject({ overview: true, chosen: 6 });
    // There is nothing in it to step through or to open; the battle, the run and the pause are asked for as ever.
    expect(press({ ...opensAt, chosen: 14 }, '.', 'enter')).toMatchObject({ ui: { overview: true, pick: 0 }, asked: [] });
    expect(press(opensAt, '[', 'p').asked.map((each) => each.step ?? each.command)).toEqual(['battleBefore', 'pause']);
  });

  it('a range is two different waves, in either order', () => {
    expect(sliceOf(180, 100)).toEqual({ from: 100, to: 180 });
    expect(sliceOf(100.4, 179.6)).toEqual({ from: 100, to: 180 });
    expect(sliceOf(120, 120)).toBeNull();
    expect(sliceOf(Number.NaN, 120)).toBeNull();
    expect(sliceOf(-5, 3)).toBeNull();
  });
});
