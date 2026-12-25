// Under the views: the last waves and the events, in the full width. Its height is dragged (or stepped by the
// arrow keys on its edge), it folds away, and it is left as it was. And over the views, when they are asked for
// (`l`, or See the log): the logs (the run's, its votes and training alone, and the agent's), with a filter, a
// copy, and a way back to the newest line. Warnings not yet seen put a mark on the button that opens them.
// A message is one row, read on sideways or wrapped, and the drawer's left edge is dragged to make it wider.
// Until 2026-12-21 the logs stood open beside the waves, and each had half the width.

import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import type { AgentLogLine, DashLogLine } from '@towercollect/protocol';
import { wavesOnly } from '../blocks/plain';
import { Table } from '../blocks/Table';
import { Events } from '../screens/Live';
import { Chevron, EmptyState, Icon } from '../ui';
import { logClock as clock } from './clock';
import { useKept } from './kept';
import { logAll, logOff, logReaders, logShows, type LogFilter } from './keys';
import type { MacData } from './macRemote';

export type LogTab = 'run' | 'votes' | 'agent';
type WaveTab = 'waves' | 'events';

/// The log tab the terminal's filter stands for: `l` goes through the three (where the terminal
/// has "off", the window has the agent's log).
export const logTabOf: Record<LogFilter, LogTab> = { [logAll]: 'run', [logReaders]: 'votes', [logOff]: 'agent' } as Record<LogFilter, LogTab>;
const filterOf: Record<LogTab, LogFilter> = { run: logAll, votes: logReaders, agent: logOff };
const logNames: Record<LogTab, string> = { run: 'Run log', votes: 'Votes & training', agent: 'Agent log' };
const logHints: Record<LogTab, string> = {
  run: 'Everything the capture logged for the run shown  ·  l goes through the logs',
  votes: 'Only where a vote settled a reading, and what the matcher learned  ·  l goes through the logs',
  agent: 'The agent on this Mac: commands, the phone link, captures started  ·  l goes through the logs',
};
const waveNames: Record<WaveTab, string> = { waves: 'Last waves', events: 'Events' };
const waveHints: Record<WaveTab, string> = { waves: 'The newest waves, each as it was read', events: 'What has happened in the battle, by wave' };

/// A message of a log: when it was, and what it says. `plain` is the whole of it as it was written, for the filter and the copy.
export interface Line { key: string | number; className?: string; plain: string; time?: string; text: ReactNode }

/// A line of the run's log as it is drawn: its time, which has a column of its own, and the rest. A line that goes with
/// the one before it has ten spaces where a time would be, and the column stands for those; the two spaces before a
/// step of the setting up are kept.
export function logParts(line: string): { time?: string; text: string } {
  const one = line.replace(/\s*\n\s*/g, ' ');
  const timed = /^(\d\d:\d\d:\d\d) {0,2}(.*)$/.exec(one);
  return timed ? { time: timed[1], text: timed[2] } : { text: one.replace(/^ {10}/, '') };
}

/// The run's lines as a log draws them. (The tool sets its parts off by empty lines; here every row is a message.)
export function runLines(log: DashLogLine[]): Line[] {
  return log.filter((line) => line.text.trim() !== '').map((line) => {
    const { time, text } = logParts(line.text);
    return { key: line.id, className: line.kind + (/^ /.test(text) ? ' step' : '') + (line.routine ? ' routine' : ''), plain: line.text, time, text };
  });
}

const minHeight = 140;
const foldedHeight = 38;
/// What the views are left, whatever the dock was dragged to: in a short window the dock gives
/// way, and folds itself where it would have less than its least.
/// (The groups' row and the view's bar are 82 of it, so that a graph has 260 at the least.)
export const viewsLeast = 354;
const gap = 8;

/// The dock's height in a place with `room` for the views and the dock together: as tall as it
/// was left, while the views keep their least; folded where it would not have its own.
export function dockHeight(kept: number, folded: boolean, room: number | undefined): { height: number; folded: boolean } {
  if (folded) return { height: foldedHeight, folded: true };
  if (room == null) return { height: kept, folded: false };
  const most = room - viewsLeast - gap;
  return most < minHeight ? { height: foldedHeight, folded: true } : { height: Math.min(kept, most), folded: false };
}

/// The agent's lines as a log draws them.
export function agentLines(log: AgentLogLine[]): Line[] {
  return log.map((line, index) => ({
    key: `${line.at}-${index}`, className: line.warn ? 'warning' : '', plain: `${clock(line.at)} ${line.area} ${line.text}`,
    time: clock(line.at), text: <><em>{line.area}{'  '}</em>{line.text}</>,
  }));
}

/// Whether the messages are wrapped. Not, unless it is asked for: more than half of a run's are longer than the drawer
/// is wide, and a line that went on stood where the next message could have begun (until 2026-12-21).
export function useWrap() {
  return useKept('log.wrap', false, (value) => typeof value === 'boolean');
}

/// A log that keeps to its newest line, unless it has been scrolled back; then a button goes there.
/// `reveal`, when it is not the one `revealed` has (the last one answered, kept by whoever shows
/// the log, so that a log drawn afresh answers it too), brings the newest warning into sight.
export function LogLines({ lines, wrap, label, empty, reveal, revealed }: { lines: Line[]; wrap: boolean; label: string; empty: string; reveal?: number; revealed?: { current: number | undefined } }) {
  const box = useRef<HTMLDivElement>(null);
  const stuck = useRef(true);
  const [back, setBack] = useState(false);
  useLayoutEffect(() => {
    const element = box.current;
    if (element && stuck.current) element.scrollTop = element.scrollHeight;
  }, [lines, wrap]);
  // Made narrower, wrapped messages are taller: it stays at the newest all the same.
  useEffect(() => {
    const element = box.current;
    if (!element || typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(() => { if (stuck.current) element.scrollTop = element.scrollHeight; });
    watching.observe(element);
    return () => watching.disconnect();
  }, []);
  const toEnd = () => {
    const element = box.current;
    if (!element) return;
    element.scrollTop = element.scrollHeight;
    stuck.current = true;
    setBack(false);
  };
  useEffect(() => {
    if (!revealed || reveal === revealed.current) return;
    revealed.current = reveal;
    const warned = [...(box.current?.querySelectorAll<HTMLElement>('p.warning, p.problem') ?? [])].at(-1);
    if (warned && typeof warned.scrollIntoView === 'function') {
      warned.scrollIntoView({ block: 'center' });
      // (And from its beginning, however far along the rows were read.)
      if (box.current) box.current.scrollLeft = 0;
      warned.classList.add('found');
      setTimeout(() => warned.classList.remove('found'), 1600);
    } else toEnd();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [reveal]);
  // The arrows read on along the rows, where there is more of them; they are the dashboard's (the next view) everywhere else.
  const along = (event: React.KeyboardEvent<HTMLDivElement>) => {
    const element = event.currentTarget;
    if ((event.key === 'ArrowLeft' || event.key === 'ArrowRight') && element.scrollWidth > element.clientWidth) event.stopPropagation();
  };
  return (
    <div className="mac-log-wrap">
      <div className={'mac-log' + (wrap ? ' wrap' : '')} ref={box} role="log" aria-label={label} tabIndex={0} onKeyDown={along} onScroll={(event) => {
        const element = event.currentTarget;
        stuck.current = element.scrollHeight - element.scrollTop - element.clientHeight < 24;
        setBack(!stuck.current);
      }}>
        {lines.length === 0 ? <p className="quiet-line">{empty}</p> : (
          <div className="mac-log-rows">
            {lines.map((line) => <p key={line.key} className={line.className}>{line.time ? <time>{line.time}{'  '}</time> : <span className="no-time" aria-hidden="true" />}{line.text}</p>)}
          </div>
        )}
      </div>
      {back && <button type="button" className="mac-log-latest" onClick={toEnd}>Jump to latest<Chevron down /></button>}
    </div>
  );
}

/// The filter of a log and the copy of what it shows: the dock's, and the agent screen's.
export function LogTools({ find, onFind, lines, wrap, onWrap }: { find: string; onFind: (text: string) => void; lines: Line[]; wrap: boolean; onWrap: (on: boolean) => void }) {
  const [copied, setCopied] = useState(false);
  const copy = () => {
    void navigator.clipboard?.writeText(lines.map((line) => line.plain).join('\n')).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    }).catch(() => {});
  };
  return (
    <>
      <label className="mac-find">
        <Icon name="filter" />
        <input type="search" placeholder="Filter" aria-label="filter the log" value={find} onChange={(event) => onFind(event.target.value)} onKeyDown={(event) => { if (event.key === 'Escape') { onFind(''); event.currentTarget.blur(); } }} />
      </label>
      <button type="button" className={'text-button' + (wrap ? ' pressed' : '')} aria-pressed={wrap} onClick={() => onWrap(!wrap)} title={wrap ? 'Long messages go on below. Press for one row each' : 'One row a message, read on sideways. Press to have long ones go on below'}><Icon name="wrap" />Wrap</button>
      <button type="button" className="text-button" onClick={copy} disabled={lines.length === 0} title="Copy the lines shown">{copied ? <><Icon name="check" />Copied</> : <><Icon name="copy" />Copy</>}</button>
    </>
  );
}

/// The lines a filter keeps.
export function found(lines: Line[], find: string): Line[] {
  const wanted = find.trim().toLowerCase();
  return wanted === '' ? lines : lines.filter((line) => line.plain.toLowerCase().includes(wanted));
}

function Tabs<T extends string>({ label, tabs, names, hints, on, onPick, counts, marks }: {
  label: string; tabs: T[]; names: Record<T, string>; hints: Record<T, string>; on: T; onPick: (tab: T) => void; counts?: Partial<Record<T, number>>; marks?: Partial<Record<T, boolean>>;
}) {
  // The arrows go from tab to tab, as in any row of tabs; the one showing is the one Tab stops on.
  const walk = (event: React.KeyboardEvent<HTMLDivElement>) => {
    // Enter and Space press the tab, and are the dashboard's keys no more.
    if (event.key === 'Enter' || event.key === ' ') return event.stopPropagation();
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
    event.preventDefault();
    event.stopPropagation();
    const next = tabs[(tabs.indexOf(on) + (event.key === 'ArrowLeft' ? tabs.length - 1 : 1)) % tabs.length];
    onPick(next);
    const row = event.currentTarget;
    requestAnimationFrame(() => row.querySelector<HTMLElement>('[aria-selected="true"]')?.focus());
  };
  return (
    <div className="mac-dock-tabs" role="tablist" aria-label={label} onKeyDown={walk}>
      {tabs.map((tab) => (
        <button key={tab} type="button" role="tab" aria-selected={on === tab} tabIndex={on === tab ? 0 : -1} className={on === tab ? 'on' : ''} title={hints[tab]} onClick={() => onPick(tab)}>
          {names[tab]}
          {counts?.[tab] != null && counts[tab]! > 0 && <small>{counts[tab]}</small>}
          {marks?.[tab] && <i className="tab-mark" role="img" aria-label="new warnings" />}
        </button>
      ))}
    </div>
  );
}

/// Whether warnings have come to a log since it was last the one showing. Told by its last line, not
/// its length: a log kept to so many lines stays that long, and a mark by its length never came again.
function useNews<T>(lines: readonly T[], warns: (line: T) => boolean, showing: boolean): boolean {
  const last = lines.length > 0 ? lines[lines.length - 1] : undefined;
  const seen = useRef(last);
  const [news, setNews] = useState(false);
  useEffect(() => {
    if (showing) {
      seen.current = last;
      setNews(false);
      return;
    }
    if (last === seen.current) return;
    // The lines after the last one seen (all of them, where it has been cut away or the log begun again).
    const from = seen.current === undefined ? -1 : lines.lastIndexOf(seen.current);
    if (lines.slice(from + 1).some(warns)) setNews(true);
    seen.current = last;
    // (Only another line, or another log showing, changes it.)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [last, showing]);
  return news;
}

/// Which logs have warnings that came while they were not in sight.
export type LogNews = Partial<Record<LogTab, boolean>>;

export function useLogNews(data: MacData, logFilter: LogFilter, open: boolean): LogNews {
  const showing = open ? logTabOf[logFilter] : null;
  const agent = useNews(data.agentLog, (line) => !!line.warn, showing === 'agent');
  const run = useNews(data.log, (line) => line.kind === 'warning' || line.kind === 'problem', showing === 'run');
  return { agent, run };
}

/// How wide the logs are where there is `room`: as they were left, or all of it, and never under their least.
export const logsLeast = 420;
export function logsWidth(kept: number, whole: boolean, room: number): number {
  return Math.round(whole ? Math.max(logsLeast, room) : Math.max(logsLeast, Math.min(kept, room)));
}

/// The logs' left edge, dragged to make them wider: up to the whole of the window, where they stay as it grows. A
/// narrower window takes from what is drawn alone, and the width that was left comes back with the room.
function useLogsWidth() {
  const box = useRef<HTMLElement>(null);
  const [kept, setKept] = useKept('logs.width', 620, (value) => typeof value === 'number' && value >= logsLeast && value < 10_000);
  const [whole, setWhole] = useKept('logs.whole', false, (value) => typeof value === 'boolean');
  const [room, setRoom] = useState(() => window.innerWidth);
  useLayoutEffect(() => {
    const over = box.current?.parentElement;
    if (!over) return;
    const look = () => { if (over.clientWidth > 0) setRoom(over.clientWidth - 2 * parseFloat(getComputedStyle(over).paddingRight || '0')); };
    look();
    if (typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(look);
    watching.observe(over);
    return () => watching.disconnect();
  }, []);
  const width = logsWidth(kept, whole, room);
  const leave = (to: number) => {
    if (to >= room) return setWhole(true);
    setWhole(false);
    setKept(logsWidth(to, false, room));
  };
  const drag = (event: React.PointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    event.preventDefault();
    const from = event.clientX;
    let now = width;
    const moved = (move: PointerEvent) => {
      now = logsWidth(width + from - move.clientX, false, room);
      if (box.current) box.current.style.width = `${now}px`;
    };
    const done = () => {
      window.removeEventListener('pointermove', moved);
      window.removeEventListener('pointerup', done);
      window.removeEventListener('pointercancel', done);
      // The width is React's again (as the dock's height is, above). A press that went nowhere changes nothing.
      if (box.current) box.current.style.width = `${width}px`;
      if (now !== width) leave(now);
    };
    window.addEventListener('pointermove', moved);
    window.addEventListener('pointerup', done);
    window.addEventListener('pointercancel', done);
  };
  const edgeKey = (event: React.KeyboardEvent<HTMLDivElement>) => {
    if (!['ArrowLeft', 'ArrowRight', 'Enter', ' '].includes(event.key)) return;
    event.preventDefault();
    event.stopPropagation();
    if (event.key === 'Enter' || event.key === ' ') setWhole(!whole);
    else leave(width + (event.key === 'ArrowLeft' ? 40 : -40));
  };
  const edge = (
    <div
      className="mac-logs-edge" onPointerDown={drag} onDoubleClick={() => setWhole(!whole)} onKeyDown={edgeKey} tabIndex={0}
      role="separator" aria-orientation="vertical" aria-label="the logs' width" aria-valuenow={width} aria-valuemin={logsLeast} aria-valuemax={Math.max(logsLeast, Math.round(room))}
      title="Drag to resize; double-click for the whole width and back. With the keyboard: ← →, and Enter for the whole width"
    />
  );
  return { box, width, edge };
}

/// The logs, at the right over the views: they are looked at now and then, and the views are what is looked at.
export function Logs({ data, logFilter, onLogFilter, onClose, news, reveal, revealed }: {
  data: MacData; logFilter: LogFilter; onLogFilter: (filter: LogFilter) => void; onClose: () => void; news: LogNews;
  /// When it is not the one `revealed` has: the log goes to its newest warning.
  reveal: number; revealed: { current: number | undefined };
}) {
  const [find, setFind] = useState('');
  const [wrap, setWrap] = useWrap();
  const { box, width, edge } = useLogsWidth();
  const logTab = logTabOf[logFilter];
  const lines = useMemo<Line[]>(() => found(
    logTab === 'agent' ? agentLines(data.agentLog)
      : runLines(data.log.filter((line) => logShows(filterOf[logTab], line))),
    find,
  ), [data.agentLog, data.log, logTab, find]);
  const empty = find.trim() !== '' ? `No line has "${find.trim()}".`
    : logTab === 'agent' ? 'The agent has said nothing yet.' : logTab === 'votes' ? 'No vote or training yet.' : 'The run has logged nothing yet.';
  return (
    <section className="mac-logs" ref={box} style={{ width }} aria-label="the logs">
      {edge}
      <header>
        <Tabs label="the logs" tabs={['run', 'votes', 'agent']} names={logNames} hints={logHints} on={logTab} marks={news} onPick={(tab) => onLogFilter(filterOf[tab])} />
        <span className="grow" />
        <button type="button" className="icon-button" onClick={onClose} aria-label="close the logs" title="Close  Esc"><Icon name="close" /></button>
      </header>
      <div className="mac-logs-tools"><LogTools find={find} onFind={setFind} lines={lines} wrap={wrap} onWrap={setWrap} /></div>
      <LogLines key={logTab} lines={lines} wrap={wrap} label={logNames[logTab]} empty={empty} reveal={reveal} revealed={revealed} />
    </section>
  );
}

export function Dock({ data, room, waveHints: hints }: {
  data: MacData;
  /// The height the views and the dock share, where it is known.
  room?: number;
  /// What the last waves' headings mean, for their hover.
  waveHints?: Record<string, string>;
}) {
  const { panels } = data.frames;
  const [height, setHeight] = useKept('dock.height', 220, (value) => typeof value === 'number' && value >= minHeight && value < 2000);
  const [keptFolded, setFolded] = useKept('dock.folded', false, (value) => typeof value === 'boolean');
  const fits = dockHeight(height, keptFolded, room);
  const folded = fits.folded;
  const [waveTab, setWaveTab] = useKept<WaveTab>('dock.waves', 'waves', (value) => value === 'waves' || value === 'events');

  const most = () => Math.max(minHeight, room != null ? room - viewsLeast - gap : window.innerHeight * 0.7);
  // The edge between the views and the dock is dragged to give either more room.
  const drag = (event: React.PointerEvent<HTMLDivElement>) => {
    event.preventDefault();
    const from = event.clientY, was = folded ? foldedHeight : fits.height;
    const top = most();
    let now = was;
    const dock = document.querySelector<HTMLElement>('.mac-dock'), drawn = dock?.style.height ?? '';
    const moved = (move: PointerEvent) => {
      now = Math.round(Math.min(top, Math.max(foldedHeight, was + from - move.clientY)));
      if (dock) dock.style.height = `${Math.max(now, foldedHeight)}px`;
    };
    const done = () => {
      window.removeEventListener('pointermove', moved);
      window.removeEventListener('pointerup', done);
      // The height is React's again. Left as it was dragged, a dock that stays folded (or as tall as it
      // was) is not drawn anew, and stood open and empty.
      if (dock) dock.style.height = drawn;
      // Dragged nearly shut, it folds; otherwise it is as tall as it was left.
      if (now < minHeight - 40) setFolded(true);
      else {
        setFolded(false);
        setHeight(Math.max(minHeight, now));
      }
    };
    window.addEventListener('pointermove', moved);
    window.addEventListener('pointerup', done);
  };
  // By the keys, with the edge in focus: the arrows a step taller and shorter, Enter folds and opens.
  const edgeKey = (event: React.KeyboardEvent<HTMLDivElement>) => {
    if (event.key === 'Enter' || event.key === ' ') {
      // (Not the dashboard's too: its Enter opens a row, its Space pauses a replay.)
      event.preventDefault();
      event.stopPropagation();
      setFolded(!folded);
    } else if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      event.preventDefault();
      event.stopPropagation();
      if (keptFolded) return setFolded(false);
      setHeight(Math.round(Math.min(most(), Math.max(minHeight, fits.height + (event.key === 'ArrowUp' ? 24 : -24)))));
    }
  };

  const events = panels?.events ?? [];
  return (
    <section className={'mac-dock' + (folded ? ' folded' : '')} style={{ height: folded ? foldedHeight : `min(${fits.height}px, 44vh)` }} aria-label="the waves and the events">
      <div
        className="mac-dock-edge" onPointerDown={drag} onDoubleClick={() => setFolded(!folded)} onKeyDown={edgeKey} tabIndex={0}
        role="separator" aria-orientation="horizontal" aria-label="the dock's height" aria-valuenow={folded ? 0 : Math.round(fits.height)} aria-valuemin={0} aria-valuemax={Math.round(most())}
        title="Drag to resize; double-click to fold. With the keyboard: ↑ ↓, and Enter to fold"
      />
      <div className="mac-dock-pane waves">
        <header>
          <Tabs label="the waves" tabs={['waves', 'events']} names={waveNames} hints={waveHints} on={waveTab} onPick={(tab) => { setWaveTab(tab); setFolded(false); }} counts={{ events: events.length }} />
          <span className="grow" />
          <button type="button" className={'icon-button' + (folded ? ' up' : '')} onClick={() => setFolded(!folded)} aria-label={folded ? 'open the dock' : 'fold the dock away'} title={folded ? 'Open' : 'Fold away'}><Chevron down /></button>
        </header>
        {!folded && (
          <div className="mac-scroll" role="tabpanel" aria-label={waveNames[waveTab]}>
            {waveTab === 'waves'
              ? (panels ? <Table table={wavesOnly(panels.lastWaves)} hints={hints} /> : <EmptyState compact>No wave yet.</EmptyState>)
              : (events.length > 0 ? <Events events={events} /> : <EmptyState compact>Nothing has happened yet.</EmptyState>)}
          </div>
        )}
      </div>
    </section>
  );
}
