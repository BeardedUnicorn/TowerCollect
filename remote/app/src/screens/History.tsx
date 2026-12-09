import { useState } from 'react';
import type { BattleSummary, RunSummary, WidgetSummary } from '@towercollect/protocol';
import { figure } from '../blocks/format';
import { useRemote } from '../remote';
import { Panel, ago, duration, when } from '../ui';

function Battle({ battle }: { battle: BattleSummary }) {
  const ended = battle.endedAt != null ? `ended wave ${battle.endedAt}${battle.endedBy ? ' · ' + battle.endedBy : ''}` : 'not seen to end';
  return (
    <li className="battle">
      <div className="battle-head">
        <b>Tier {battle.tier}</b>
        <span>waves {battle.firstWave}–{battle.lastWave}</span>
        <em>{battle.realTime ?? duration(battle.lastAt - battle.began)}</em>
      </div>
      <dl>
        <div><dt>coins</dt><dd>{battle.coins ?? '—'}</dd></div>
        <div><dt>cells</dt><dd>{battle.cells ?? '—'}</dd></div>
        <div><dt>coins / h</dt><dd>{battle.coinsPerHourGame ?? '—'}</dd></div>
        <div><dt>cells / h</dt><dd>{battle.cellsPerHourGame ?? '—'}</dd></div>
        <div><dt>gems</dt><dd>{battle.gems ? '+' + battle.gems : '—'}</dd></div>
        <div><dt>upgrades</dt><dd>{battle.upgradeLevels || '—'}</dd></div>
      </dl>
      <p className={battle.endedAt != null ? 'ended' : 'ended open'}>{ended}{battle.skipped ? ` · ${battle.skipped} waves skipped by the game` : ''}</p>
    </li>
  );
}

function hours(ms: number): string {
  const minutes = Math.round(ms / 60_000);
  return minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h ${String(minutes % 60).padStart(2, '0')}m`;
}

/// Today and the last seven days: the same figures as the phone's stats widget.
export function TotalsCard({ widget }: { widget: WidgetSummary }) {
  const rows: Array<[string, string, string, string?]> = [
    ['coins', figure(widget.today.coins), figure(widget.week.coins), 'coins'],
    ['cells', figure(widget.today.cells), figure(widget.week.cells)],
    ['gems', '+' + widget.today.gems, '+' + widget.week.gems],
    ['captured', hours(widget.today.capturedMs), hours(widget.week.capturedMs)],
    ['battles', String(widget.today.battles), String(widget.week.battles)],
  ];
  return (
    <Panel title="Totals" aside={'as of ' + ago(widget.at)}>
      <dl className="totals-card">
        <span /><span className="col">today</span><span className="col">7 days</span>
        {rows.flatMap(([name, today, week, tone]) => [
          <dt key={name}>{name}</dt>, <dd key={name + 't'} className={tone}>{today}</dd>, <dd key={name + 'w'} className={tone}>{week}</dd>,
        ])}
      </dl>
    </Panel>
  );
}

export function History({ onOpen }: { onOpen: (run: RunSummary) => void }) {
  const { data, actions } = useRemote();
  const [open, setOpen] = useState<string | null>(data.history[0]?.id ?? null);
  const online = !!data.agent?.online && data.connected;
  return (
    <div className="screen">
      {data.widget && <TotalsCard widget={data.widget} />}
      <div className="screen-head">
        <h2>Runs</h2>
        <button type="button" className="chip" disabled={!online} onClick={() => actions.send('refreshHistory')}>Refresh</button>
      </div>
      {!data.historyLoaded && <><div className="skeleton" /><div className="skeleton" /></>}
      {data.historyLoaded && data.history.length === 0 && <p className="empty">No runs yet. The agent sends them when it starts.</p>}
      <ul className="runs">
        {data.history.map((run) => {
          const last = run.battles[run.battles.length - 1];
          const best = run.battles.reduce((most, battle) => Math.max(most, battle.lastWave), 0);
          return (
            <li key={run.id} className={'run' + (open === run.id ? ' open' : '')}>
              <button type="button" className="run-head" onClick={() => setOpen(open === run.id ? null : run.id)} aria-expanded={open === run.id}>
                <div>
                  <b>{when(run.started)}</b>
                  {run.live && <span className="pill live">live</span>}
                </div>
                <span>{last ? `Tier ${last.tier}` : '—'} · {run.battles.length} {run.battles.length === 1 ? 'battle' : 'battles'} · best wave {best.toLocaleString()}</span>
                <em>{duration(run.lastAt - run.started)}{run.restarts ? ` · ${run.restarts} ${run.restarts === 1 ? 'restart' : 'restarts'}` : ''}</em>
              </button>
              {open === run.id && (
                <>
                  <ul className="battles">{run.battles.map((battle) => <Battle key={battle.id} battle={battle} />)}</ul>
                  <button type="button" className="button" disabled={!online} onClick={() => onOpen(run)}>Open in graphs</button>
                </>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
