// The dashboard's keys, in the Mac app: what each does to what is shown, and what it asks of the
// tool. They are the keys of the terminal dashboard there was until 2026-12-14 (a program in Go),
// kept as they were; keys.test.ts holds them to that program's own tests.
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

/// What the keys have chosen.
export interface DashUi {
  /// The Overview is shown (Overview.tsx), which is the app's own and no view of the tool's. The view under it is kept.
  overview: boolean;
  /// The view chosen, or null for the one the tool says to show first.
  chosen: number | null;
  capture: number;
  infoType: number;
  trendSection: number;
  /// The wave whose table is open (0 the newest), or -1.
  detail: number;
  pick: number;
  logFilter: LogFilter;
  /// The logs are open, over the views (`l`).
  logs: boolean;
  help: boolean;
  /// The waves the graphs are of, when that is not all of the battle's: a range dragged on one of
  /// them (or typed), which every graph by wave then follows until it is let go.
  slice: WaveSlice | null;
}

/// A range of a battle's waves, its first and its last.
export interface WaveSlice { from: number; to: number }

export const startUi: DashUi = { overview: true, chosen: null, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, logFilter: logAll, logs: false, help: false, slice: null };

/// A range of waves from its two ends in either order, as whole waves; null where it is no range
/// (an end that is no number, or the two the same: a click is not a drag).
export function sliceOf(a: number, b: number): WaveSlice | null {
  if (!Number.isFinite(a) || !Number.isFinite(b)) return null;
  const from = Math.round(Math.min(a, b)), to = Math.round(Math.max(a, b));
  return to > from && from >= 0 ? { from, to } : null;
}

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
  const show: DashShow = { view: viewOf(ui, status), capture: ui.capture, infoType: ui.infoType, trendSection: ui.trendSection, detail: ui.detail, pick: ui.pick, seq: 0 };
  // (Left out when there is none: an asking with no range is as it was before there were ranges.)
  return ui.slice ? { ...show, from: ui.slice.from, to: ui.slice.to } : show;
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
/// taken, when it answers the newest asking.
export function answered(ui: DashUi, show: DashShow, askedSeq: number): DashUi {
  if (show.seq !== askedSeq || show.view !== (ui.chosen ?? show.view)) return ui;
  // The range of waves as the tool drew it (held to the battle, and to twenty waves at the least)
  // is the range from then on. A view that is not by wave answers with none, and the range stays
  // as it was for the views that are.
  const slice = ui.slice && show.from != null && show.to != null ? { from: show.from, to: show.to } : ui.slice;
  // (A wave stepped to past the oldest is the oldest: kept past it, as many steps back did nothing.)
  const detail = ui.detail >= 0 ? show.detail : ui.detail;
  return { ...ui, capture: show.capture, infoType: show.infoType, trendSection: show.trendSection, pick: show.pick, detail, slice };
}

/// A key as KeyboardEvent.key says it, under the name the keys below go by.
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
  if (key === 'l') {
    // Closed, the logs are opened at the run's (with no capture shown, at the agent's: it is the one there is); then each press goes to the next of them, and after the last shuts them.
    if (!ui.logs) return { ui: { ...ui, logs: true, logFilter: hello ? logAll : logOff } };
    return { ui: ui.logFilter === logOff ? { ...ui, logs: false, logFilter: logAll } : { ...ui, logFilter: (ui.logFilter + 1) as LogFilter } };
  }
  // The logs lie over the views: they are the first to go.
  if (key === 'esc' && ui.logs) return { ui: { ...ui, logs: false } };
  const views = viewsOf(hello);
  if (views.length === 0) return { ui };
  const view = viewOf(ui, status);
  const [g, v] = placeOf(hello, view);
  const current = views.find((each) => each.id === view) ?? views[0];
  const at = Math.max(0, views.findIndex((each) => each.id === view));
  const choose = (id: number) => { ui.overview = false; ui.chosen = id; ui.detail = -1; };
  const groups = hello?.groups ?? [];

  if (key === '0') return { ui: { ...ui, overview: true, detail: -1 } };
  if (ui.overview) {
    // From the Overview a group's key shows its first view, and the arrows the first and the last there is. What
    // steps through a view (, . and Enter) has none to step through.
    const all = groups.flatMap((group) => group.views ?? []);
    const first = key.length === 1 && key >= '1' && key <= '9' ? groups[Number(key) - 1]?.views?.[0] : key === 'right' || key === 'tab' ? all[0] : key === 'left' ? all[all.length - 1] : undefined;
    if (first) {
      choose(first.id);
      ui.capture = key === 'left' ? Math.max(0, first.inner - 1) : 0;
      return { ui };
    }
    if (key === 'enter' || ((key === ',' || key === '.') && ui.detail < 0)) return { ui };
  }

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
      // The wave's table is closed first; with none open, a range of waves is let go.
      if (ui.detail >= 0) ui.detail = -1;
      else ui.slice = null;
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

/// Whether a line of the run's log is shown under the filter.
export function logShows(filter: LogFilter, line: { kind: string; text: string }): boolean {
  if (filter !== logReaders) return filter !== logOff;
  return line.kind === 'vote' || line.kind === 'learned' || (line.kind === 'wave' && line.text.includes('vote'));
}
