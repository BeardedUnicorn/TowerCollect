// The runs along the top of the dashboard: every run known, the oldest first as the terminal has
// them, the one shown lit and always in sight. A run is opened by a click (the capture's own by
// going home), and the arrows step to the run before and after, as { and } do.

import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { DashRunTab, RunSummary } from '@towercollect/protocol';
import { Chevron } from '../ui';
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

export function RunsStrip({ runs, history, viewer }: { runs: DashRunTab[]; history: RunSummary[]; viewer: MacViewer }) {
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
  return (
    <nav className="mac-runs" aria-label="runs">
      <span className="mac-runs-count">{runs.length === 1 ? 'Run' : `${runs.length} runs`}</span>
      <button type="button" className="icon-button" disabled={shown <= 0} onClick={() => viewer.step('runBefore')} aria-label="the run before" title="The run before  {"><Chevron back /></button>
      <div className={'mac-runs-fade' + (more.before ? ' before' : '') + (more.after ? ' after' : '')}>
        <div className="mac-runs-list" ref={list} onScroll={measure}>
          {runs.map((run) => {
            const can = run.shown || run.live || runOfTab(run, history) != null;
            return (
              <button
                key={run.name} type="button" className={'mac-run' + (run.shown ? ' shown' : '') + (run.live ? ' live' : '')}
                aria-current={run.shown ? 'true' : undefined} disabled={!can} onClick={() => open(run)}
                title={run.live ? 'The run being captured' : run.shown ? 'The run shown' : can ? 'Show this run' : undefined}
              >
                {run.live && <i className="dot live" />}{run.name}
              </button>
            );
          })}
        </div>
      </div>
      <button type="button" className="icon-button" disabled={shown < 0 || shown >= runs.length - 1} onClick={() => viewer.step('runAfter')} aria-label="the run after" title="The run after  }"><Chevron /></button>
    </nav>
  );
}
