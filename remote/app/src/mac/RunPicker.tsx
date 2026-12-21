// Which run the dashboard shows: one control that names it, with the run before and after beside it ({ and }),
// and a list of them all, the newest first, each with its tier, its wave and its coins. A run is opened by a
// click (the capture's own by going home). Until 2026-12-21 every run stood along the top as a tab, forty-odd
// times of day in a row, and what was in one was only said on hover.

import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { DashRunTab, RunSummary } from '@towercollect/protocol';
import { count, figure } from '../blocks/format';
import { Chevron } from '../ui';
import { whenOf } from './clock';
import { bestWaveOf, coinsOf, kindOf, kindWords, tierOf } from './runs';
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
  return [
    kindWords(kindOf(run), tier) || null,
    best > 0 ? `${run.battles.length > 1 ? 'best wave' : 'wave'} ${count(best)}` : null,
    coins != null ? `${figure(coins)} coins` : null,
  ].filter(Boolean).join(' · ');
}

export function RunPicker({ runs, history, viewer, onHistory, now = Date.now() }: {
  runs: DashRunTab[]; history: RunSummary[]; viewer: MacViewer;
  /// The list ends with a way to the history, where there is one to open.
  onHistory?: () => void;
  now?: number;
}) {
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null), list = useRef<HTMLUListElement>(null), button = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => { if (!box.current?.contains(event.target as Node)) setOpen(false); };
    window.addEventListener('pointerdown', outside);
    return () => window.removeEventListener('pointerdown', outside);
  }, [open]);
  // The list opens on the run that is shown, with the keyboard on it.
  useLayoutEffect(() => {
    if (!open) return;
    const row = list.current?.querySelector<HTMLElement>('[aria-current="true"]') ?? list.current?.querySelector<HTMLElement>('button:not(:disabled)');
    row?.focus({ preventScroll: true });
    if (typeof row?.scrollIntoView === 'function') row.scrollIntoView({ block: 'nearest' });
  }, [open]);
  if (runs.length === 0) return null;
  const shown = runs.findIndex((run) => run.shown);
  const knownOf = (run: DashRunTab) => runOfTab(run, history) ?? (run.live ? history.find((each) => each.live) ?? null : null);
  const nameOf = (run: DashRunTab) => { const at = knownOf(run)?.started ?? tabTime(run.name, now); return at != null ? whenOf(at, now) : run.name; };
  const close = () => { setOpen(false); button.current?.focus(); };
  const pick = (run: DashRunTab) => {
    close();
    if (run.shown) return;
    if (run.live) return viewer.step('home');
    const known = runOfTab(run, history);
    if (known) viewer.openRun(known.id);
  };
  const walk = (event: React.KeyboardEvent) => {
    if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); return close(); }
    if (!['ArrowUp', 'ArrowDown', 'Home', 'End'].includes(event.key)) return;
    event.preventDefault();
    event.stopPropagation();
    const all = [...(list.current?.querySelectorAll<HTMLButtonElement>('button:not(:disabled)') ?? [])];
    const at = all.indexOf(document.activeElement as HTMLButtonElement);
    all[event.key === 'Home' ? 0 : event.key === 'End' ? all.length - 1 : Math.min(all.length - 1, Math.max(0, at + (event.key === 'ArrowUp' ? -1 : 1)))]?.focus();
  };
  const current = shown >= 0 ? runs[shown] : null;
  return (
    <div className="mac-runs" ref={box}>
      <button type="button" className="icon-button" disabled={shown <= 0} onClick={() => viewer.step('runBefore')} aria-label="the run before" title="The run before  {"><Chevron back /></button>
      <button ref={button} type="button" className="mac-runs-button" aria-haspopup="dialog" aria-expanded={open} aria-label={`the run shown: ${current ? nameOf(current) : 'none'}. Pick another`} onClick={() => setOpen(!open)}>
        {current?.live && <i className="dot live" aria-hidden="true" />}<span>{current ? nameOf(current) : 'Pick a run'}</span><Chevron down />
      </button>
      <button type="button" className="icon-button" disabled={shown < 0 || shown >= runs.length - 1} onClick={() => viewer.step('runAfter')} aria-label="the run after" title="The run after  }"><Chevron /></button>
      {open && (
        <div className="mac-runs-pop" role="dialog" aria-label="the runs" onKeyDown={walk}>
          <ul ref={list}>
            {[...runs].reverse().map((run) => {
              const known = knownOf(run), can = run.shown || run.live || known != null;
              const coins = known ? coinsOf(known) : null, wave = known ? bestWaveOf(known) : 0;
              return (
                <li key={run.name}>
                  <button type="button" className={'mac-run' + (run.shown ? ' shown' : '')} aria-current={run.shown ? 'true' : undefined} disabled={!can} title={can ? undefined : 'Not in the history'} onClick={() => pick(run)}>
                    <b>{run.live && <i className="dot live" role="img" aria-label="live" />}{nameOf(run)}</b>
                    <span>{known ? kindWords(kindOf(known), tierOf(known), 'plain') : 'not in the history'}</span>
                    <span>{wave > 0 ? `wave ${count(wave)}` : ''}</span>
                    <strong>{coins != null ? figure(coins) : ''}</strong>
                  </button>
                </li>
              );
            })}
          </ul>
          <footer><span>{runs.length === 1 ? '1 run' : `${runs.length} runs`}</span>{onHistory && <button type="button" className="text-button" onClick={() => { setOpen(false); onHistory(); }}>Open History</button>}</footer>
        </div>
      )}
    </div>
  );
}
