// Every view the terminal dashboard has, drawn from the same frames. What is asked for is a
// `DashShow`, as the dashboard's keys make one (dashboard/internal/ui/model.go).

import { useEffect, useRef, type MutableRefObject } from 'react';
import type { DashShow, DashViewName, ViewRequest } from '@towercollect/protocol';
import { BlockRenderer } from '../blocks/BlockRenderer';
import { useRemote } from '../remote';

export interface ScopeOnce { scope: NonNullable<ViewRequest['scope']>; run?: string }

export function Graphs({ show, setShow, scopeOnce }: {
  show: DashShow | null; setShow: (show: DashShow) => void; scopeOnce: MutableRefObject<ScopeOnce | null>;
}) {
  const { data, actions } = useRemote();
  const hello = data.viewer.hello ?? data.hello;
  const status = data.viewer.status ?? data.dashStatus;
  const groups = hello?.groups ?? [];
  const views = groups.flatMap((group) => group.views ?? []);
  const online = !!data.agent?.online && data.connected;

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
  const inner = name && name.inner > 1 ? (name.innerNames?.length ? name.innerNames : hello?.captureNames ?? []) : [];
  const picking = name?.steps === 'pick' ? { picked: current.pick, onPick: (row: number) => change({ pick: row }) } : undefined;

  if (!hello) {
    return <div className="screen"><p className="empty">{online ? 'Waiting for the Mac to say what views there are…' : 'The Mac agent is offline: there is nothing to draw the graphs from.'}</p></div>;
  }

  return (
    <div className="screen graphs">
      <nav className="tabs groups" aria-label="groups of views">
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === groupAt ? 'on' : ''} onClick={() => group.views[0] && choose(group.views[0])}>{group.long}</button>
        ))}
      </nav>
      <nav className="tabs views" aria-label="views">
        {(groups[groupAt]?.views ?? []).map((view) => (
          <button key={view.id} type="button" className={view.id === current.view ? 'on' : ''} onClick={() => choose(view)}>{view.mid}</button>
        ))}
      </nav>
      {inner.length > 0 && (
        <nav className="chips" aria-label="graphs of this view">
          {inner.slice(0, name!.inner).map((label, index) => (
            <button key={label} type="button" className={'chip' + (index === current.capture ? ' on' : '')} onClick={() => change({ capture: index })}>{label}</button>
          ))}
        </nav>
      )}

      <div className="scope">
        <div className="scope-steps">
          <button type="button" className="chip" onClick={() => step('battleBefore')} aria-label="the battle before">‹ battle</button>
          <button type="button" className="chip" onClick={() => step('battleAfter')} aria-label="the battle after">battle ›</button>
          <button type="button" className="chip" onClick={() => step('runBefore')} aria-label="the run before">‹ run</button>
          <button type="button" className="chip" onClick={() => step('runAfter')} aria-label="the run after">run ›</button>
          {scope !== '' && <button type="button" className="chip on" onClick={() => step('home')}>back to live</button>}
        </div>
        <p>{scope !== '' ? scope : status?.title ?? ''}</p>
      </div>

      <h2 className="view-title">{name?.long}</h2>
      {(name?.steps === 'type' || name?.steps === 'section') && (
        <div className="steps">
          <button type="button" className="chip" onClick={() => change(name.steps === 'type' ? { infoType: current.infoType - 1 } : { trendSection: Math.max(0, current.trendSection - 1) })}>‹ {name.steps}</button>
          <button type="button" className="chip" onClick={() => change(name.steps === 'type' ? { infoType: current.infoType + 1 } : { trendSection: current.trendSection + 1 })}>{name.steps} ›</button>
        </div>
      )}
      {picking && (
        <div className="steps">
          <span className="note">Tap a row, then open it.</span>
          <button type="button" className="button" onClick={() => step('open')}>Open row {current.pick + 1}</button>
        </div>
      )}

      {frame ? <BlockRenderer blocks={frame.blocks} picking={picking} /> : <p className="empty asking">{online ? 'Asking the Mac for this view…' : 'The Mac agent is offline.'}</p>}
    </div>
  );
}
