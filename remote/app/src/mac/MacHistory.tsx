// The history as the Mac has room for it: every run in a list on the left, the newest first, and
// the one picked in full on the right. It opens on the run the dashboard is showing (the capture's
// own, or the newest), lit and in sight. The figures and the battles are the phone's own (History.tsx).

import { useEffect, useRef, useState } from 'react';
import type { RunSummary } from '@towercollect/protocol';
import { count, duration, figure, gained, when } from '../blocks/format';
import { useRemote } from '../remote';
import { Battle, TotalsCard, earned } from '../screens/History';
import { EmptyState, Pill, Skeleton, Stat } from '../ui';
import type { MacData } from './macRemote';
import { runOfTab } from './RunsStrip';

/// The run the dashboard is showing, as the history knows it: by its tab among the runs, else the
/// one being captured.
export function shownRunOf(data: MacData, history: RunSummary[]): string | null {
  const tab = (data.frames.status?.runs ?? []).find((run) => run.shown);
  const known = tab ? runOfTab(tab, history) : null;
  return known?.id ?? (tab?.live || !tab ? history.find((run) => run.live)?.id ?? null : null);
}

function where(run: RunSummary): string {
  const last = run.battles[run.battles.length - 1];
  if (!last) return 'No battle read';
  const best = run.battles.reduce((most, battle) => Math.max(most, battle.lastWave), 0);
  const one = run.battles.length === 1;
  return [
    last.tournament ? (last.league ? `${last.league} League` : 'Tournament') : `Tier ${last.tier}`,
    one ? null : `${run.battles.length} battles`,
    `${one ? 'wave' : 'best wave'} ${count(best)}`,
  ].filter(Boolean).join(' · ');
}

function RunDetail({ run, shown, onOpen }: { run: RunSummary; shown: boolean; onOpen: (run: RunSummary) => void }) {
  const last = run.battles[run.battles.length - 1];
  const one = run.battles.length === 1;
  const tiers = new Set(run.battles.map((battle) => battle.tier)).size > 1;
  const coins = earned(run);
  const cells = run.battles.reduce((sum, battle) => sum + (battle.cellsValue ?? (Number.isFinite(Number(battle.cells)) ? Number(battle.cells) : 0)), 0);
  const gems = run.battles.reduce((sum, battle) => sum + (battle.gems ?? 0), 0);
  return (
    <section className="mac-history-detail" aria-label="the run picked">
      <header>
        <div>
          <h2>{when(run.started)}{run.live && <Pill tone="good" dot pulse>Live</Pill>}{shown && <Pill tone="info">In the dashboard</Pill>}</h2>
          <p className="note">{where(run)}{run.restarts > 0 ? ` · recording restarted ${run.restarts === 1 ? 'once' : `${run.restarts} times`}` : ''}</p>
        </div>
        <button type="button" className="button solid" onClick={() => onOpen(run)}>{shown ? 'Go to the dashboard' : 'Open in the dashboard'}</button>
      </header>
      <div className="stats four">
        <Stat big tone="coins" label="Coins" value={coins ?? '–'} />
        <Stat big label="Cells" value={cells > 0 ? figure(cells) : last?.cells != null ? '0' : '–'} />
        <Stat big tone="gems" label="Gems" value={gained(gems)} />
        <Stat big label={run.live ? 'Running for' : 'Lasted'} value={duration(run.lastAt - run.started)} />
      </div>
      <h3 className="mac-section">{one ? 'The battle' : `${run.battles.length} battles`}</h3>
      {run.battles.length === 0
        ? <EmptyState compact>No battle of this run was read.</EmptyState>
        : <ul className="runs mac-battles">{[...run.battles].reverse().map((battle) => <Battle key={battle.id} battle={battle} head={!one} tier={tiers} going={run.live && battle === last && battle.endedAt == null} />)}</ul>}
    </section>
  );
}

export function MacHistory({ shown, onOpen }: { shown: string | null; onOpen: (run: RunSummary) => void }) {
  const { data } = useRemote();
  const { history } = data;
  const [picked, setPicked] = useState<string | null>(null);
  // Opened on the run the dashboard shows, else the newest; a run picked stays picked.
  const at = history.find((run) => run.id === picked) ?? history.find((run) => run.id === shown) ?? history[0] ?? null;
  const list = useRef<HTMLUListElement>(null);
  const first = useRef(true);
  useEffect(() => {
    const row = list.current?.querySelector<HTMLElement>('[aria-current="true"]');
    if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: first.current ? 'center' : 'nearest' });
    if (row) first.current = false;
  }, [at?.id]);
  const step = (by: number) => {
    const index = history.findIndex((run) => run.id === at?.id);
    const next = history[Math.min(history.length - 1, Math.max(0, index + by))];
    if (next) setPicked(next.id);
  };
  return (
    <div className="mac-history">
      <aside className="mac-history-list">
        {data.widget && <TotalsCard widget={data.widget} />}
        <h3 className="mac-section">{history.length === 0 ? 'Runs' : `${history.length} ${history.length === 1 ? 'run' : 'runs'}`}<small>newest first</small></h3>
        {!data.historyLoaded && <><Skeleton height={56} /><Skeleton height={56} /><Skeleton height={56} /></>}
        {data.historyLoaded && history.length === 0 && <EmptyState title="No runs yet">A run is listed here as soon as its first battle is read.</EmptyState>}
        <ul className="mac-run-rows" ref={list} aria-label="runs" onKeyDown={(event) => {
          if (event.key === 'ArrowDown') { event.preventDefault(); step(1); }
          if (event.key === 'ArrowUp') { event.preventDefault(); step(-1); }
        }}>
          {history.map((run) => {
            const coins = earned(run);
            return (
              <li key={run.id}>
                <button type="button" className={'mac-run-row' + (run.id === at?.id ? ' on' : '')} aria-current={run.id === at?.id ? 'true' : undefined} onClick={() => setPicked(run.id)} onDoubleClick={() => onOpen(run)}>
                  <b>{when(run.started)}{run.live && <Pill tone="good" dot pulse>Live</Pill>}{run.id === shown && !run.live && <Pill tone="info">Shown</Pill>}</b>
                  <span>{where(run)}</span>
                  {coins && <strong aria-label={`${coins} coins`}>{coins}</strong>}
                </button>
              </li>
            );
          })}
        </ul>
      </aside>
      {at ? <RunDetail key={at.id} run={at} shown={at.id === shown} onOpen={onOpen} /> : <section className="mac-history-detail empty"><EmptyState title="No run picked">Pick a run on the left to see its battles.</EmptyState></section>}
    </div>
  );
}
