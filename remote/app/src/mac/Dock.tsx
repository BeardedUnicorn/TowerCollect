// The dock along the bottom of the dashboard: what the terminal has in four panels, in two panes
// of tabs. On the left the waves (LAST WAVES, and the EVENTS); on the right the logs (the run's,
// its votes and training alone, and the agent's), with a filter, a copy, and a way back to the
// newest line. Its height is dragged, it folds away, and it is left as it was.

import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { Table } from '../blocks/Table';
import { Events } from '../screens/Live';
import { Chevron, EmptyState } from '../ui';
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
const waveNames: Record<WaveTab, string> = { waves: 'Last waves', events: 'Events' };


interface Line { key: string | number; className?: string; plain: string; text: ReactNode }

const minHeight = 140;
const foldedHeight = 38;
/// What the views are left, whatever the dock was dragged to: in a short window the dock gives
/// way, and folds itself where it would have less than its least.
export const viewsLeast = 240;
const gap = 8;

/// The dock's height in a place with `room` for the views and the dock together: as tall as it
/// was left, while the views keep their least; folded where it would not have its own.
export function dockHeight(kept: number, folded: boolean, room: number | undefined): { height: number; folded: boolean } {
  if (folded) return { height: foldedHeight, folded: true };
  if (room == null) return { height: kept, folded: false };
  const most = room - viewsLeast - gap;
  return most < minHeight ? { height: foldedHeight, folded: true } : { height: Math.min(kept, most), folded: false };
}

/// A log that keeps to its newest line, unless it has been scrolled back; then a button goes there.
function LogLines({ lines, label, empty }: { lines: Line[]; label: string; empty: string }) {
  const box = useRef<HTMLDivElement>(null);
  const stuck = useRef(true);
  const [back, setBack] = useState(false);
  useLayoutEffect(() => {
    const element = box.current;
    if (element && stuck.current) element.scrollTop = element.scrollHeight;
  }, [lines]);
  const toEnd = () => {
    const element = box.current;
    if (!element) return;
    element.scrollTop = element.scrollHeight;
    stuck.current = true;
    setBack(false);
  };
  return (
    <div className="mac-log-wrap">
      <div className="mac-log" ref={box} role="log" aria-label={label} tabIndex={0} onScroll={(event) => {
        const element = event.currentTarget;
        stuck.current = element.scrollHeight - element.scrollTop - element.clientHeight < 24;
        setBack(!stuck.current);
      }}>
        {lines.length === 0 ? <p className="quiet-line">{empty}</p> : lines.map((line) => <p key={line.key} className={line.className}>{line.text}</p>)}
      </div>
      {back && <button type="button" className="mac-log-latest" onClick={toEnd}>Jump to latest<Chevron down /></button>}
    </div>
  );
}

function Tabs<T extends string>({ label, tabs, names, on, onPick, counts, marks }: {
  label: string; tabs: T[]; names: Record<T, string>; on: T; onPick: (tab: T) => void; counts?: Partial<Record<T, number>>; marks?: Partial<Record<T, boolean>>;
}) {
  return (
    <div className="mac-dock-tabs" role="tablist" aria-label={label}>
      {tabs.map((tab) => (
        <button key={tab} type="button" role="tab" aria-selected={on === tab} className={on === tab ? 'on' : ''} onClick={() => onPick(tab)}>
          {names[tab]}
          {counts?.[tab] != null && counts[tab]! > 0 && <small>{counts[tab]}</small>}
          {marks?.[tab] && <i className="tab-mark" aria-label="new warnings" />}
        </button>
      ))}
    </div>
  );
}

export function Dock({ data, logFilter, onLogFilter, room }: {
  data: MacData; logFilter: LogFilter; onLogFilter: (filter: LogFilter) => void;
  /// The height the views and the dock share, where it is known.
  room?: number;
}) {
  const { panels } = data.frames;
  const [height, setHeight] = useKept('dock.height', 250, (value) => typeof value === 'number' && value >= minHeight && value < 2000);
  const [keptFolded, setFolded] = useKept('dock.folded', false, (value) => typeof value === 'boolean');
  const fits = dockHeight(height, keptFolded, room);
  const folded = fits.folded;
  const [waveTab, setWaveTab] = useKept<WaveTab>('dock.waves', 'waves', (value) => value === 'waves' || value === 'events');
  const [find, setFind] = useState('');
  const [copied, setCopied] = useState(false);
  const logTab = logTabOf[logFilter];

  // The agent's warnings said while its log was not the one showing: a mark on its tab until it is.
  const seenAgent = useRef(data.agentLog.length);
  const [agentNews, setAgentNews] = useState(false);
  useEffect(() => {
    if (logTab === 'agent' && !folded) {
      seenAgent.current = data.agentLog.length;
      setAgentNews(false);
    } else if (data.agentLog.length < seenAgent.current) {
      seenAgent.current = data.agentLog.length;
    } else if (data.agentLog.slice(seenAgent.current).some((line) => line.warn)) setAgentNews(true);
  }, [data.agentLog, logTab, folded]);

  const lines = useMemo<Line[]>(() => {
    const wanted = find.trim().toLowerCase();
    const all: Line[] = logTab === 'agent'
      ? data.agentLog.map((line, index) => ({
        key: `${line.at}-${index}`, className: line.warn ? 'warning' : '', plain: `${clock(line.at)} ${line.area} ${line.text}`,
        text: <><time>{clock(line.at)}</time><em>{line.area}</em>{line.text}</>,
      }))
      : data.log.filter((line) => logShows(filterOf[logTab], line)).map((line) => ({ key: line.id, className: line.kind, plain: line.text, text: line.text }));
    return wanted === '' ? all : all.filter((line) => line.plain.toLowerCase().includes(wanted));
  }, [data.agentLog, data.log, logTab, find]);

  const copy = () => {
    void navigator.clipboard?.writeText(lines.map((line) => line.plain).join('\n')).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    }).catch(() => {});
  };

  // The edge between the views and the dock is dragged to give either more room.
  const drag = (event: React.PointerEvent<HTMLDivElement>) => {
    event.preventDefault();
    const from = event.clientY, was = folded ? foldedHeight : height;
    const most = Math.max(minHeight, room != null ? room - viewsLeast - gap : window.innerHeight * 0.7);
    let now = was;
    const moved = (move: PointerEvent) => {
      now = Math.round(Math.min(most, Math.max(foldedHeight, was + from - move.clientY)));
      const dock = document.querySelector<HTMLElement>('.mac-dock');
      if (dock) dock.style.height = `${Math.max(now, foldedHeight)}px`;
    };
    const done = () => {
      window.removeEventListener('pointermove', moved);
      window.removeEventListener('pointerup', done);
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

  const events = panels?.events ?? [];
  const empty = find.trim() !== '' ? `No line has "${find.trim()}".`
    : logTab === 'agent' ? 'The agent has said nothing yet.' : logTab === 'votes' ? 'No vote or training yet.' : 'The run has logged nothing yet.';
  return (
    <section className={'mac-dock' + (folded ? ' folded' : '')} style={{ height: folded ? foldedHeight : `min(${fits.height}px, 44vh)` }} aria-label="waves and logs">
      <div className="mac-dock-edge" onPointerDown={drag} onDoubleClick={() => setFolded(!folded)} role="separator" aria-orientation="horizontal" aria-label="the dock's height" title="Drag to resize; double-click to fold" />
      <div className="mac-dock-pane waves">
        <header>
          <Tabs label="the waves" tabs={['waves', 'events']} names={waveNames} on={waveTab} onPick={(tab) => { setWaveTab(tab); setFolded(false); }} counts={{ events: events.length }} />
        </header>
        {!folded && (
          <div className="mac-scroll" role="tabpanel" aria-label={waveNames[waveTab]}>
            {waveTab === 'waves'
              ? (panels ? <Table table={panels.lastWaves} /> : <EmptyState compact>No wave yet.</EmptyState>)
              : (events.length > 0 ? <Events events={events} /> : <EmptyState compact>Nothing has happened yet.</EmptyState>)}
          </div>
        )}
      </div>
      <div className="mac-dock-pane logs">
        <header>
          <Tabs
            label="the logs" tabs={['run', 'votes', 'agent']} names={logNames} on={logTab} marks={{ agent: agentNews }}
            onPick={(tab) => { onLogFilter(filterOf[tab]); setFolded(false); }}
          />
          <kbd title="l goes through the logs">l</kbd>
          <span className="grow" />
          {!folded && (
            <>
              <input className="mac-find" type="search" placeholder="Filter" aria-label="filter the log" value={find} onChange={(event) => setFind(event.target.value)} onKeyDown={(event) => { if (event.key === 'Escape') { setFind(''); event.currentTarget.blur(); } }} />
              <button type="button" className="text-button" onClick={copy} disabled={lines.length === 0}>{copied ? 'Copied' : 'Copy'}</button>
            </>
          )}
          <button type="button" className={'icon-button' + (folded ? ' up' : '')} onClick={() => setFolded(!folded)} aria-label={folded ? 'open the dock' : 'fold the dock away'} title={folded ? 'Open' : 'Fold away'}><Chevron down /></button>
        </header>
        {!folded && <LogLines key={logTab} lines={lines} label={logNames[logTab]} empty={empty} />}
      </div>
    </section>
  );
}
