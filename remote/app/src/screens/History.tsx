import { useState } from 'react';
import type { BattleSummary, RunSummary, WidgetSummary } from '@towercollect/protocol';
import { ago, count, duration, figure, gained, gameTime, hours, when } from '../blocks/format';
import { useRemote } from '../remote';
import { situation } from '../standing';
import { Chevron, EmptyState, Panel, Pill, Skeleton, Stat } from '../ui';

function time(battle: BattleSummary): string {
  return battle.realTime ? gameTime(battle.realTime) : duration(battle.lastAt - battle.began);
}

/// What killed the tower, or null where the tool gives only the screen the battle ended on.
function killer(battle: BattleSummary): string | null {
  const by = battle.endedBy ?? '';
  return by === '' || /^(GAME STATS|TOURNAMENT STATS|main menu|nothing known\b.*)$/.test(by) ? null : by;
}

/// A battle's figures. `head` is left out for a run's only battle: the run's own line says it.
function Battle({ battle, head, tier }: { battle: BattleSummary; head: boolean; tier: boolean }) {
  const ended = battle.endedAt != null ? `Ended at wave ${count(battle.endedAt)}${killer(battle) ? ' by ' + killer(battle) : ''}` : 'Not seen to end';
  return (
    <li className="battle">
      {head && (
        <div className="battle-head">
          <b>Battle {battle.id}</b>
          <span>{tier ? `Tier ${battle.tier} · ` : ''}waves {count(battle.firstWave)}–{count(battle.lastWave)}</span>
          <em>{time(battle)}</em>
        </div>
      )}
      <div className="stats three flat">
        <Stat tone="coins" label="Coins" value={battle.coins ?? '–'} />
        <Stat label="Cells" value={battle.cells ?? '–'} />
        <Stat tone="gems" label="Gems" value={gained(battle.gems)} />
        <Stat label="Coins / hour" value={battle.coinsPerHourGame ?? '–'} />
        <Stat label="Cells / hour" value={battle.cellsPerHourGame ?? '–'} />
        <Stat label="Upgrade levels" value={battle.upgradeLevels ? count(battle.upgradeLevels) : '–'} />
      </div>
      <p className="ended">{ended}{battle.skipped ? ` · ${count(battle.skipped)} waves skipped by the game` : ''}</p>
    </li>
  );
}

/// Today and the last seven days: the same figures, written the same way, as the phone's stats widget.
export function TotalsCard({ widget }: { widget: WidgetSummary }) {
  const rows: Array<[string, string, string, string?]> = [
    ['Coins', figure(widget.today.coins), figure(widget.week.coins), 'coins'],
    ['Cells', figure(widget.today.cells), figure(widget.week.cells)],
    ['Gems', gained(widget.today.gems), gained(widget.week.gems)],
    ['Captured', hours(widget.today.capturedMs), hours(widget.week.capturedMs)],
    ['Battles', count(widget.today.battles), count(widget.week.battles)],
  ];
  return (
    <Panel title="Totals" aside={'as of ' + ago(widget.at)}>
      <dl className="totals-card rows">
        <div><span /><span className="label">Today</span><span className="label">7 days</span></div>
        {rows.map(([name, today, week, tone]) => (
          <div key={name}><dt>{name}</dt><dd className={tone}>{today}</dd><dd className={tone}>{week}</dd></div>
        ))}
      </dl>
    </Panel>
  );
}

export function History({ onOpen }: { onOpen: (run: RunSummary) => void }) {
  const { data, actions } = useRemote();
  const [open, setOpen] = useState<string | null>(data.history[0]?.id ?? null);
  const online = situation(data).online;
  return (
    <div className="screen">
      {data.widget && <TotalsCard widget={data.widget} />}
      <div className="section-head">
        <h2>Runs</h2>
        <button type="button" className="chip" disabled={!online} onClick={() => actions.send('refreshHistory')}>Refresh</button>
      </div>
      {!data.historyLoaded && <><Skeleton /><Skeleton /></>}
      {data.historyLoaded && data.history.length === 0 && <EmptyState title="No runs yet">The agent on the Mac sends them when it starts.</EmptyState>}
      <ul className="runs">
        {data.history.map((run) => {
          const last = run.battles[run.battles.length - 1];
          const best = run.battles.reduce((most, battle) => Math.max(most, battle.lastWave), 0);
          const one = run.battles.length === 1;
          const tiers = new Set(run.battles.map((battle) => battle.tier)).size > 1;
          const facts = [
            last ? `Tier ${last.tier}` : null,
            one ? null : `${run.battles.length} battles`,
            last ? `${one ? 'wave' : 'best wave'} ${count(best)}` : null,
            duration(run.lastAt - run.started),
            run.restarts ? `${run.restarts} ${run.restarts === 1 ? 'restart' : 'restarts'}` : null,
          ].filter(Boolean);
          return (
            <li key={run.id} className={'run' + (open === run.id ? ' open' : '')}>
              <button type="button" className="run-head" onClick={() => setOpen(open === run.id ? null : run.id)} aria-expanded={open === run.id}>
                <b>{when(run.started)}{run.live && <Pill tone="good" dot>Live</Pill>}</b>
                <span>{facts.join(' · ')}</span>
                <Chevron down />
              </button>
              {open === run.id && (
                <div className="run-body">
                  <ul className="runs">{run.battles.map((battle) => <Battle key={battle.id} battle={battle} head={!one} tier={tiers} />)}</ul>
                  <button type="button" className="button" disabled={!online} onClick={() => onOpen(run)}>Open in graphs</button>
                </div>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
