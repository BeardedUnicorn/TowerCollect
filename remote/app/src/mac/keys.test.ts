// The Mac app's keys against the terminal dashboard's: each case here is one of
// dashboard/internal/ui/model_test.go's, on the same kept frames (play320.ndjson), so a key does in
// the window what it does in the terminal.

import { describe, expect, it } from 'vitest';
import text from '../../../../dashboard/testdata/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { answered, dashKey, logAll, logOff, logReaders, logShows, showOf, startUi, viewOf, type DashUi, type KeyOutcome } from './keys';

const { hello, status } = readFixture(text);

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

  it('the log key goes through its filters (TestTheLogKeyGoesThroughItsFilters)', () => {
    let { ui } = press(startUi, 'l');
    expect(ui.logFilter).toBe(logReaders);
    ({ ui } = press(ui, 'l'));
    expect(ui.logFilter).toBe(logOff);
    ({ ui } = press(ui, 'l'));
    expect(ui.logFilter).toBe(logAll);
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
});
