// The runs along the top of the dashboard: every run known, the oldest first as the terminal has
// them, the one shown lit and always in sight. A run is opened by a click (the capture's own by
// going home), and the arrows step to the run before and after, as { and } do. Each is named by
// its day and time as one says them ("Today 15:15", "Sat 03:15"), with a rule where the day
// changes, and says on hover what the history knows of it.

import { Fragment, useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { DashRunTab, RunSummary } from '@towercollect/protocol';
import { count, figure } from '../blocks/format';
import { Chevron } from '../ui';
import { daysBefore, whenOf } from './clock';
import { bestWaveOf, coinsOf, tierOf } from './runs';
import type { MacViewer } from './macRemote';

/// A run's name as the tool writes it from its folder ("2026-12-08T23-00-15" is "12-08 23:00"):
/// DashboardProtocol.swift's `runName`, so a run of the history is found by the name on its tab.
export function runName(folder: string): string {
  const name = folder.split('/').pop() ?? '';
  const parts = name.split('T');
  if (parts.length !== 2 || parts[0].length !== 10 || parts[1].length !== 8 || !/^[\d-]+$/.test(parts[0]) || !/^[\d-]+$/.test(parts[1])) return name === '' ? 'this run' : name;
  return parts[0].slice(5) + ' ' + parts[1].slice(0, 5).replace(/-/g, ':');
}

/// The history's run a tab stands for, or null where none has its name (or two do).
export function runOfTab(tab: DashRunTab, history: RunSummary[]): RunSummary | null {
  const found = history.filter((run) => runName(run.id) === tab.name);
  return found.length === 1 ? found[0] : null;
}

/// The time a tab's name stands for ("12-08 23:00"): in this year, or the one before where that
/// would be ahead of now. Null for a name that is not a time ("play320").
export function tabTime(name: string, now = Date.now()): number | null {
  const parts = /^(\d\d)-(\d\d) (\d\d):(\d\d)$/.exec(name);
  if (!parts) return null;
  const [month, day, hour, minute] = parts.slice(1).map(Number);
  const year = new Date(now).getFullYear();
  const at = new Date(year, month - 1, day, hour, minute).getTime();
  return at > now + 86_400_000 ? new Date(year - 1, month - 1, day, hour, minute).getTime() : at;
}

/// What a run has come to, in a line: its tier, its best wave and its coins.
export function runFacts(run: RunSummary): string {
  const tier = tierOf(run), coins = coinsOf(run), best = bestWaveOf(run);
  const last = run.battles[run.battles.length - 1];
  return [
    last?.tournament ? (last.league ? `${last.league} League` : 'Tournament') : tier != null ? `Tier ${tier}` : null,
    best > 0 ? `${run.battles.length > 1 ? 'best wave' : 'wave'} ${count(best)}` : null,
    coins != null ? `${figure(coins)} coins` : null,
  ].filter(Boolean).join(' · ');
}

export function RunsStrip({ runs, history, viewer, onHistory, now = Date.now() }: {
  runs: DashRunTab[]; history: RunSummary[]; viewer: MacViewer;
  /// The count of runs opens the history, where there is one to open.
  onHistory?: () => void;
  now?: number;
}) {
  const list = useRef<HTMLDivElement>(null);
  const [more, setMore] = useState({ before: false, after: false });
  const shown = runs.findIndex((run) => run.shown);

  const measure = () => {
    const box = list.current;
    if (!box) return;
    const before = box.scrollLeft > 2, after = box.scrollLeft + box.clientWidth < box.scrollWidth - 2;
    setMore((was) => (was.before === before && was.after === after ? was : { before, after }));
  };

  // The run shown is brought to the middle: when the strip is first drawn (at once), and when
  // another run is shown (smoothly).
  const first = useRef(true);
  useLayoutEffect(() => {
    const box = list.current;
    const tab = box?.querySelector<HTMLElement>('.mac-run.shown');
    if (!box || !tab) return;
    const left = tab.offsetLeft - (box.clientWidth - tab.offsetWidth) / 2;
    if (typeof box.scrollTo === 'function') box.scrollTo({ left, behavior: first.current ? 'auto' : 'smooth' });
    else box.scrollLeft = left;
    first.current = false;
    measure();
  }, [shown, runs.length]);

  useEffect(() => {
    const box = list.current;
    if (!box || typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(measure);
    watching.observe(box);
    return () => watching.disconnect();
  }, []);

  if (runs.length === 0) return null;
  const open = (run: DashRunTab) => {
    if (run.shown) return;
    if (run.live) return viewer.step('home');
    const known = runOfTab(run, history);
    if (known) viewer.openRun(known.id);
  };
  // The arrow keys walk the runs, with one of them in focus; Enter or Space opens the one walked to.
  const walk = (event: React.KeyboardEvent<HTMLDivElement>) => {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight' && event.key !== 'Home' && event.key !== 'End') return;
    const all = [...(list.current?.querySelectorAll<HTMLButtonElement>('.mac-run:not(:disabled)') ?? [])];
    const at = all.indexOf(document.activeElement as HTMLButtonElement);
    if (at < 0) return;
    event.preventDefault();
    event.stopPropagation();
    const to = event.key === 'Home' ? 0 : event.key === 'End' ? all.length - 1 : Math.min(all.length - 1, Math.max(0, at + (event.key === 'ArrowLeft' ? -1 : 1)));
    all[to].focus();
  };
  const count_ = runs.length === 1 ? '1 run' : `${runs.length} runs`;
  let dayBefore: number | null = null;
  return (
    <nav className="mac-runs" aria-label="runs">
      {onHistory
        ? <button type="button" className="mac-runs-count" onClick={onHistory} title="Open the history">{count_}</button>
        : <span className="mac-runs-count">{count_}</span>}
      <button type="button" className="icon-button" disabled={shown <= 0} onClick={() => viewer.step('runBefore')} aria-label="the run before" title="The run before  {"><Chevron back /></button>
      <div className={'mac-runs-fade' + (more.before ? ' before' : '') + (more.after ? ' after' : '')}>
        <div className="mac-runs-list" ref={list} onScroll={measure} onKeyDown={walk}>
          {runs.map((run, index) => {
            const known = runOfTab(run, history) ?? (run.live ? history.find((each) => each.live) ?? null : null);
            const can = run.shown || run.live || known != null;
            const at = known?.started ?? tabTime(run.name, now);
            const day = at != null ? daysBefore(at, now) : null;
            const newDay = index > 0 && day !== dayBefore;
            dayBefore = day;
            const label = at != null ? whenOf(at, now) : run.name;
            const facts = known ? runFacts(known) : '';
            const what = run.live ? 'The run being captured' : run.shown ? 'The run shown' : can ? 'Show this run' : 'Not in the history';
            return (
              <Fragment key={run.name}>
                {newDay && <i className="mac-run-day" aria-hidden="true" />}
                <button
                  type="button" className={'mac-run' + (run.shown ? ' shown' : '') + (run.live ? ' live' : '')}
                  aria-current={run.shown ? 'true' : undefined} disabled={!can} onClick={() => open(run)}
                  tabIndex={run.shown || (shown < 0 && index === runs.length - 1) ? 0 : -1}
                  title={[what, facts].filter(Boolean).join('\n')}
                >
                  {run.live && <i className="dot live" role="img" aria-label="live" />}{label}
                </button>
              </Fragment>
            );
          })}
        </div>
      </div>
      <button type="button" className="icon-button" disabled={shown < 0 || shown >= runs.length - 1} onClick={() => viewer.step('runAfter')} aria-label="the run after" title="The run after  }"><Chevron /></button>
    </nav>
  );
}
