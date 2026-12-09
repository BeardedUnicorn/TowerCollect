// Every view the terminal dashboard has, drawn from the same frames. What is asked for is a
// `DashShow`, as the dashboard's keys make one (dashboard/internal/ui/model.go).

import { useEffect, useRef, useState, type MutableRefObject } from 'react';
import type { DashBlock, DashShow, DashTable, DashViewName, RunSummary, ViewRequest } from '@towercollect/protocol';
import { BlockRenderer } from '../blocks/BlockRenderer';
import { rowName } from '../blocks/Table';
import { when } from '../blocks/format';
import { stepWords } from '../labels';
import { useRemote } from '../remote';
import { situation } from '../standing';
import { Chevron, EmptyState, Sheet } from '../ui';

export interface ScopeOnce { scope: NonNullable<ViewRequest['scope']>; run?: string }

/// Which battle is shown, in words: the tool says it as "run#battle", either part left out for
/// the run and the battle in hand.
export function scopeLabel(scope: string, history: RunSummary[]): string {
  if (scope === '') return 'Battle in hand';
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

/// What a row of a view whose rows are opened is: a battle, or a run.
function rowNoun(view: DashViewName): string {
  return /runs/i.test(view.long) ? 'run' : 'battle';
}

export function Graphs({ show, setShow, scopeOnce }: {
  show: DashShow | null; setShow: (show: DashShow) => void; scopeOnce: MutableRefObject<ScopeOnce | null>;
}) {
  const { data, actions } = useRemote();
  const hello = data.viewer.hello ?? data.hello;
  const status = data.viewer.status ?? data.dashStatus;
  const groups = hello?.groups ?? [];
  const views = groups.flatMap((group) => group.views ?? []);
  const online = situation(data).online;
  const [scoping, setScoping] = useState(false);

  // Until a view is chosen, the one the tool says to show.
  const current: DashShow = show ?? { view: status?.defaultView ?? views[0]?.id ?? 0, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, seq: 0 };
  const name: DashViewName | undefined = views.find((view) => view.id === current.view);
  const groupAt = Math.max(0, groups.findIndex((group) => (group.views ?? []).some((view) => view.id === current.view)));
  const key = JSON.stringify(current);

  useEffect(() => {
    const once = scopeOnce.current;
    scopeOnce.current = null;
    actions.requestView(current, once?.scope, once?.run);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, actions]);
  useEffect(() => () => actions.leaveView(), [actions]);

  // A run or a battle opened from its row: its own first view is shown, not the list it was in.
  const scope = status?.scope ?? '';
  const scopeBefore = useRef(scope);
  useEffect(() => {
    if (scope !== scopeBefore.current && name?.steps === 'pick' && scope !== '') {
      setShow({ ...current, view: status?.defaultView ?? 0, capture: 0, pick: 0, seq: current.seq + 1 });
    }
    scopeBefore.current = scope;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [scope]);

  const choose = (view: DashViewName, capture = 0) => setShow({ ...current, view: view.id, capture, detail: -1, pick: 0, seq: current.seq + 1 });
  const change = (part: Partial<DashShow>) => setShow({ ...current, ...part, seq: current.seq + 1 });
  const step = (scopeName: NonNullable<ViewRequest['scope']>) => actions.requestView(current, scopeName);

  const frame = data.viewer.view && data.viewer.view.show.view === current.view ? data.viewer.view : null;
  const inner = name && name.inner > 1 ? (name.innerNames?.length ? name.innerNames : hello?.captureNames ?? []).slice(0, name.inner) : [];
  const picking = name?.steps === 'pick' ? { picked: current.pick, onPick: (row: number) => change({ pick: row }) } : undefined;
  const stepped = name?.steps === 'type' || name?.steps === 'section' ? name.steps : null;
  const noun = stepped ? stepWords[stepped] : '';

  if (!hello) {
    return (
      <div className="screen">
        {online
          ? <EmptyState title="Waiting for the Mac" asking>It has yet to say what views there are.</EmptyState>
          : <EmptyState title="Nothing to draw from">The agent on the Mac is offline.</EmptyState>}
      </div>
    );
  }

  return (
    <div className="screen graphs">
      <nav className="tabs groups" aria-label="groups of views">
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === groupAt ? 'on' : ''} onClick={() => group.views[0] && choose(group.views[0])}>{group.long}</button>
        ))}
      </nav>
      {(groups[groupAt]?.views ?? []).length > 1 && (
        <nav className="tabs" aria-label="views">
          {(groups[groupAt]?.views ?? []).map((view) => (
            <button key={view.id} type="button" className={'chip' + (view.id === current.view ? ' on' : '')} onClick={() => choose(view)}>{view.mid}</button>
          ))}
        </nav>
      )}

      <div className="context">
        <button type="button" className="chip" onClick={() => setScoping(true)} aria-label={`Showing: ${scopeLabel(scope, data.history)}. Change`}>
          <i className={'dot ' + (scope === '' ? 'good' : 'info')} />{scopeLabel(scope, data.history)}<Chevron down />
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
            <button type="button" className="chip on" onClick={() => step('open')}>Open {rowNoun(name)} {rowName(firstTable(frame?.blocks ?? []), current.pick, rowNoun(name)) ?? `in row ${current.pick + 1}`}</button>
          </>
        )}
      </div>

      {frame
        ? <BlockRenderer blocks={frame.blocks} picking={picking} />
        : <EmptyState asking={online}>{online ? 'Asking the Mac for this view…' : 'The agent on the Mac is offline.'}</EmptyState>}

      <Sheet open={scoping} onClose={() => setScoping(false)} label="which battle is shown">
        <div>
          <h3>{scopeLabel(scope, data.history)}</h3>
          <p className="note">The graphs can show an earlier battle or another run.</p>
        </div>
        <div className="pair">
          <button type="button" className="button" onClick={() => step('battleBefore')}>‹ Earlier battle</button>
          <button type="button" className="button" onClick={() => step('battleAfter')}>Later battle ›</button>
        </div>
        <div className="pair">
          <button type="button" className="button" onClick={() => step('runBefore')}>‹ Earlier run</button>
          <button type="button" className="button" onClick={() => step('runAfter')}>Later run ›</button>
        </div>
        <div className="sheet-buttons">
          <button type="button" className="button" disabled={scope === ''} onClick={() => { step('home'); setScoping(false); }}>Back to live</button>
          <button type="button" className="button solid" onClick={() => setScoping(false)}>Done</button>
        </div>
      </Sheet>
    </div>
  );
}
