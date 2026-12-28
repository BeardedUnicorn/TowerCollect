// The views the tool has (the Mac app's dashboard draws them too), from the same frames. What
// is asked for is a `DashShow`, as the Mac app's keys make one (mac/keys.ts).

import { useEffect, useState, type MutableRefObject } from 'react';
import type { DashBlock, DashShow, DashTable, DashViewName, RunSummary } from '@towercollect/protocol';
import { BlockRenderer } from '../blocks/BlockRenderer';
import { rowName } from '../blocks/Table';
import { when } from '../blocks/format';
import { wordsAlone } from '../blocks/plain';
import { arranged } from '../graphGroups';
import { stepWords } from '../labels';
import { useRemote, type Step } from '../remote';
import { situation, unreachable } from '../standing';
import { Chevron, EmptyState, Pill, Sheet } from '../ui';
import { runFacts } from '../mac/runs';

/// Which battle is shown, in words: the tool says it as "run#battle", either part left out for
/// the run and the battle in hand (with no capture, the newest run there is).
export function scopeLabel(scope: string, history: RunSummary[], live: boolean): string {
  if (scope === '') return live ? 'Current battle' : 'Newest run';
  const [run, battle] = scope.split('#');
  const known = history.find((each) => each.id === run);
  const which = run === '' ? 'This run' : known ? when(known.started) : run;
  return which + (battle ? ` · battle ${battle}` : '');
}

/// The first table among a view's blocks: the one its rows are picked from.
function firstTable(blocks: DashBlock[]): DashTable | undefined {
  for (const block of blocks) {
    const found = block.table ?? firstTable(block.children ?? []);
    if (found) return found;
  }
  return undefined;
}

/// `stepOnce` is a step to make with the next view asked for (a run opened from History).
export function Graphs({ show, setShow, stepOnce }: {
  show: DashShow | null; setShow: (show: DashShow | null) => void; stepOnce: MutableRefObject<Step | null>;
}) {
  const { data, actions } = useRemote();
  const hello = data.viewer.hello ?? data.hello;
  const status = data.viewer.status ?? data.dashStatus;
  const groups = arranged(hello?.groups ?? []);
  const views = groups.flatMap((group) => group.views ?? []);
  const { online, attached } = situation(data);
  const [scoping, setScoping] = useState(false);

  // Until a view is chosen, the first (what the run earned), or the one the tool says to show
  // when nothing was read that the first is drawn from.
  const opening = status?.hasStats === false ? status.defaultView : views[0]?.id;
  const current: DashShow = show ?? { view: opening ?? 0, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, seq: 0 };
  const name: DashViewName | undefined = views.find((view) => view.id === current.view);
  const key = JSON.stringify(current);

  useEffect(() => {
    const once = stepOnce.current;
    stepOnce.current = null;
    actions.requestView(current, once ?? undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, actions]);
  useEffect(() => () => actions.leaveView(), [actions]);

  const scope = status?.scope ?? '';

  const choose = (view: DashViewName, capture = 0) => setShow({ ...current, view: view.id, capture, detail: -1, pick: 0, seq: current.seq + 1 });
  const change = (part: Partial<DashShow>) => setShow({ ...current, ...part, seq: current.seq + 1 });
  const step = (scopeName: Step['scope']) => actions.requestView(current, { scope: scopeName });
  // The run and the battle shown, of the runs known, and whether there is one to either side: with no battle named it
  // is the run's last, or the one that goes on (`ShownScope`, RunLibrary.swift).
  const [scopeRun, scopeBattle] = scope.split('#');
  const home = attached ? data.history.find((run) => run.live) ?? null : data.history[0] ?? null;
  const shownRun = scopeRun === '' ? home : data.history.find((run) => run.id === scopeRun) ?? null;
  const battles = shownRun?.battles.length ?? null;
  const battleAt = scopeBattle ? Number(scopeBattle) : battles;
  const openRun = (run: RunSummary) => (run.id === home?.id ? step('home') : actions.requestView(current, { scope: 'open', run: run.id }));
  // A run or a battle opened from its row: its own first view is shown, not the list it was in.
  const openPicked = () => {
    stepOnce.current = { scope: 'open', at: current };
    setShow(null);
  };

  const frame = data.viewer.view && data.viewer.view.show.view === current.view ? data.viewer.view : null;
  const inner = name && name.inner > 1 ? (name.innerNames?.length ? name.innerNames : hello?.captureNames ?? []).slice(0, name.inner) : [];
  const words = wordsAlone(frame?.blocks);
  const picking = name?.steps === 'pick' ? { picked: current.pick, onPick: (row: number) => change({ pick: row }) } : undefined;
  const stepped = name?.steps === 'type' || name?.steps === 'section' ? name.steps : null;
  const noun = stepped ? stepWords[stepped] : '';

  if (!hello) {
    return (
      <div className="screen">
        {online
          ? <EmptyState title="Waiting for the Mac" asking>It has yet to say what graphs there are.</EmptyState>
          : <EmptyState title="Nothing to draw from">{unreachable(situation(data))} The graphs come from it.</EmptyState>}
      </div>
    );
  }

  return (
    <div className="screen graphs">
      {/* (One row, since 2026-12-21: the groups and their views were two rows of tabs over this one.) */}
      <div className="context">
        <label className="select view">
          <select aria-label="view" value={current.view} onChange={(event) => { const view = views.find((each) => each.id === Number(event.target.value)); if (view) choose(view); }}>
            {groups.map((group) => <optgroup key={group.long} label={group.long}>{group.views.map((view) => <option key={view.id} value={view.id}>{view.long}</option>)}</optgroup>)}
          </select>
          <Chevron down />
        </label>
        <button type="button" className="chip" onClick={() => setScoping(true)} aria-label={`Showing: ${scopeLabel(scope, data.history, attached)}. Change`}>
          <i className={'dot ' + (scope === '' && attached ? 'good' : 'info')} />{scopeLabel(scope, data.history, attached)}<Chevron down />
        </button>
        {inner.length > 0 && (
          <label className="select">
            <select aria-label="graph of this view" value={current.capture} onChange={(event) => change({ capture: Number(event.target.value) })}>
              {inner.map((label, index) => <option key={label} value={index}>{label}</option>)}
            </select>
            <Chevron down />
          </label>
        )}
        {stepped && (
          <>
            <button type="button" className="chip" aria-label={`previous ${noun}`} onClick={() => change(stepped === 'type' ? { infoType: current.infoType - 1 } : { trendSection: Math.max(0, current.trendSection - 1) })}>‹ {noun}</button>
            <button type="button" className="chip" aria-label={`next ${noun}`} onClick={() => change(stepped === 'type' ? { infoType: current.infoType + 1 } : { trendSection: current.trendSection + 1 })}>{noun} ›</button>
          </>
        )}
        {picking && name && (
          <>
            <span className="grow" />
            <button type="button" className="chip on" onClick={openPicked}>Open battle {rowName(firstTable(frame?.blocks ?? []), current.pick, 'battle') ?? `in row ${current.pick + 1}`}</button>
          </>
        )}
      </div>

      {words ? <EmptyState title={inner[current.capture] ?? name?.long}>{words.map((text) => text.charAt(0).toUpperCase() + text.slice(1)).join(' ')}</EmptyState>
        : frame
        ? <BlockRenderer blocks={frame.blocks} picking={picking} />
        : <EmptyState asking={online}>{online ? 'Asking the Mac for this graph…' : unreachable(situation(data))}</EmptyState>}

      <Sheet open={scoping} onClose={() => setScoping(false)} label="which battle is shown">
        <div>
          <h3>{scopeLabel(scope, data.history, attached)}</h3>
          <p className="note">Pick the run the graphs are of, and the battle of it.</p>
        </div>
        {/* (The runs by name since 2026-12-28: they were stepped through one at a time, with nothing said of which was next.) */}
        <ul className="choices scope-runs" aria-label="runs">
          {data.history.map((run) => (
            <li key={run.id}>
              <button type="button" className={run.id === shownRun?.id ? 'chosen' : ''} aria-pressed={run.id === shownRun?.id} disabled={!online} onClick={() => openRun(run)}>
                <i /><span>{when(run.started)}<small>{runFacts(run) || 'No battle read'}</small></span>{run.live && <Pill tone="good" dot>Live</Pill>}
              </button>
            </li>
          ))}
        </ul>
        <div className="pair">
          <button type="button" className="button" disabled={!online || (battleAt != null && battleAt <= 1)} onClick={() => step('battleBefore')}>‹ Earlier battle</button>
          <button type="button" className="button" disabled={!online || !scopeBattle} onClick={() => step('battleAfter')}>Later battle ›</button>
        </div>
        <div className="sheet-buttons">
          <button type="button" className="button" disabled={scope === ''} onClick={() => { step('home'); setScoping(false); }}>{attached ? 'Back to live' : 'Back to newest'}</button>
          <button type="button" className="button solid" onClick={() => setScoping(false)}>Done</button>
        </div>
      </Sheet>
    </div>
  );
}
