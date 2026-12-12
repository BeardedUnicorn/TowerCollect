// The terminal dashboard's keys, in the Mac app: what each does to what is shown, and what it asks
// of the tool. It is dashboard/internal/ui/model.go's `key`, line for line where the two can be the
// same, so a key does in the window what it does in the terminal; keys.test.ts holds it to that
// file's own tests (model_test.go).
//
// Where the window differs: q stops nothing (the tool is stopped by its button, which asks first);
// p and u pause and resume by the commands the phone sends, so they are answered and logged; the log
// is scrolled by the mouse; and Battle stats has every page at once, so , and . step nothing there.

import type { DashHello, DashShow, DashStatus, DashViewName } from '@towercollect/protocol';

/// The log panel: everything, only the votes and the training, or off.
export type LogFilter = 0 | 1 | 2;
export const logAll: LogFilter = 0;
export const logReaders: LogFilter = 1;
export const logOff: LogFilter = 2;

/// What the keys have chosen (model.go's UI, less the terminal's size and scrolling).
export interface DashUi {
  /// The view chosen, or null for the one the tool says to show first.
  chosen: number | null;
  capture: number;
  infoType: number;
  trendSection: number;
  /// The wave whose table is open (0 the newest), or -1.
  detail: number;
  pick: number;
  logFilter: LogFilter;
  help: boolean;
}

export const startUi: DashUi = { chosen: null, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, logFilter: logAll, help: false };

/// What a key asks for besides a change of what is shown: a step of the tool's viewer (another
/// battle or run, a row opened), or a command (pause, resume).
export interface KeyOutcome {
  ui: DashUi;
  step?: string;
  /// The step is said with what is shown (Enter opens the row picked).
  withShow?: boolean;
  command?: 'pause' | 'resume';
}

export function viewsOf(hello: DashHello | null): DashViewName[] {
  return (hello?.groups ?? []).flatMap((group) => group.views ?? []);
}

export function viewOf(ui: DashUi, status: DashStatus | null): number {
  return ui.chosen ?? status?.defaultView ?? 0;
}

/// What the tool is to send for the view that is showing (its seq is the asker's to give).
export function showOf(ui: DashUi, status: DashStatus | null): DashShow {
  return { view: viewOf(ui, status), capture: ui.capture, infoType: ui.infoType, trendSection: ui.trendSection, detail: ui.detail, pick: ui.pick, seq: 0 };
}

/// Where a view is: its group's index, and its index among the group's views.
export function placeOf(hello: DashHello | null, view: number): [number, number] {
  const groups = hello?.groups ?? [];
  for (let g = 0; g < groups.length; g += 1) {
    const at = (groups[g].views ?? []).findIndex((each) => each.id === view);
    if (at >= 0) return [g, at];
  }
  return [0, 0];
}

/// The tool's answer to the asking with `seq`: what it put right (a type or row out of range) is
/// taken, as model.go takes it, when it answers the newest asking.
export function answered(ui: DashUi, show: DashShow, askedSeq: number): DashUi {
  if (show.seq !== askedSeq || show.view !== (ui.chosen ?? show.view)) return ui;
  return { ...ui, capture: show.capture, infoType: show.infoType, trendSection: show.trendSection, pick: show.pick };
}

/// A key as KeyboardEvent.key says it, as model.go names it.
export function keyName(key: string): string {
  switch (key) {
    case 'ArrowLeft': return 'left';
    case 'ArrowRight': return 'right';
    case 'ArrowUp': return 'up';
    case 'ArrowDown': return 'down';
    case 'Tab': return 'tab';
    case 'Enter': return 'enter';
    case 'Escape': return 'esc';
    case ' ': return 'space';
    default: return key;
  }
}

export function dashKey(key: string, before: DashUi, hello: DashHello | null, status: DashStatus | null): KeyOutcome {
  let ui = { ...before };
  // Any key puts the help away.
  if (ui.help) return { ui: { ...ui, help: false } };
  if (key === '?') return { ui: { ...ui, help: true } };
  const views = viewsOf(hello);
  if (views.length === 0) return { ui };
  const view = viewOf(ui, status);
  const [g, v] = placeOf(hello, view);
  const current = views.find((each) => each.id === view) ?? views[0];
  const at = Math.max(0, views.findIndex((each) => each.id === view));
  const choose = (id: number) => { ui.chosen = id; ui.detail = -1; };
  const groups = hello?.groups ?? [];

  if (key.length === 1 && key >= '1' && key <= '9' && Number(key) - 1 < groups.length) {
    // A group's key shows its first view; pressed again, the next of its views.
    const index = Number(key) - 1;
    const group = groups[index];
    const groupViews = group.views ?? [];
    if (index === g && current.inner > 1 && groupViews.length === 1) ui.capture = (ui.capture + 1) % current.inner;
    else if (index === g) choose(groupViews[(v + 1) % groupViews.length].id);
    else {
      choose(groupViews[0].id);
      if (groupViews[0].inner > 1) ui.capture = 0;
    }
    ui.detail = -1;
    return { ui };
  }

  switch (key) {
    case 'l':
      ui.logFilter = ((ui.logFilter + 1) % 3) as LogFilter;
      return { ui };
    case 'd':
      if (ui.detail >= 0) ui.detail = -1;
      else if (status?.hasWaves) ui.detail = 0;
      return { ui };
    case ',': case '.': {
      const step = key === ',' ? -1 : 1;
      if (ui.detail >= 0) ui.detail = Math.max(0, ui.detail - step);
      else if (current.steps === 'type') ui.infoType += step;
      else if (current.steps === 'section') ui.trendSection = Math.max(0, ui.trendSection + step);
      else if (current.steps === 'pick') ui.pick = Math.max(0, ui.pick + step);
      return { ui };
    }
    case '[': return { ui, step: 'battleBefore' };
    case ']': return { ui, step: 'battleAfter' };
    case '{': return { ui, step: 'runBefore' };
    case '}': return { ui, step: 'runAfter' };
    case 'enter':
      return current.steps === 'pick' && ui.detail < 0 ? { ui, step: 'open', withShow: true } : { ui };
    case 'r': return { ui, step: 'home' };
    case 'p': return { ui, command: 'pause' };
    case 'u': return { ui, command: 'resume' };
    case 'e': return { ui, step: 'replayEnd' };
    case 'space': return { ui, step: 'replayPause' };
    case 'esc':
      ui.detail = -1;
      return { ui };
    case 'tab':
      choose(views[(at + 1) % views.length].id);
      return { ui };
    case 'right':
      // Inside a view with graphs of its own the arrows go through them before moving on.
      if (current.inner > 1 && ui.capture < current.inner - 1) ui.capture += 1;
      else {
        choose(views[(at + 1) % views.length].id);
        ui.capture = 0;
      }
      ui.detail = -1;
      return { ui };
    case 'left':
      if (current.inner > 1 && ui.capture > 0) ui.capture -= 1;
      else {
        const before = views[(at + views.length - 1) % views.length];
        choose(before.id);
        ui.capture = Math.max(0, before.inner - 1);
      }
      ui.detail = -1;
      return { ui };
    default:
      return { ui };
  }
}

/// Whether a line of the run's log is shown under the filter (model.go's `shows`).
export function logShows(filter: LogFilter, line: { kind: string; text: string }): boolean {
  if (filter !== logReaders) return filter !== logOff;
  return line.kind === 'vote' || line.kind === 'learned' || (line.kind === 'wave' && line.text.includes('vote'));
}
