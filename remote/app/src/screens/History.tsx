import { useState } from 'react';
import type { BattleSummary, RunSummary, Totals, WidgetSummary } from '@towercollect/protocol';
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
/// `going` is the battle in hand.
export function Battle({ battle, head, tier, going }: { battle: BattleSummary; head: boolean; tier: boolean; going: boolean }) {
  const league = battle.tournament ? ` · ${battle.league ? `${battle.league} League` : 'tournament'}${battle.rank != null ? `, rank ${battle.rank}` : ''}` : '';
  const ended = (going ? 'Still going' : battle.endedAt != null ? `Ended at wave ${count(battle.endedAt)}${killer(battle) ? ' by ' + killer(battle) : ''}` : 'Not seen to end') + league;
  return (
    <li className="battle">
      {head && (
        <div className="battle-head">
          <b>Battle {battle.id}</b>
          <span>{battle.tournament ? `${battle.league ? `${battle.league} League` : 'Tournament'} · ` : tier ? `Tier ${battle.tier} · ` : ''}waves {count(battle.firstWave)}–{count(battle.lastWave)}</span>
          {battle.tournament && battle.rank != null && <Pill tone="info">Rank {battle.rank}</Pill>}
        </div>
      )}
      <div className="stats three flat">
        <Stat tone="coins" label="Coins" value={battle.coins ?? '–'} />
        <Stat label="Cells" value={battle.cells ?? '–'} />
        <Stat tone="gems" label="Gems" value={gained(battle.gems)} />
        <Stat label="Coins / hour" value={battle.coinsPerHourGame ?? '–'} />
        <Stat label="Cells / hour" value={battle.cellsPerHourGame ?? '–'} />
        <Stat label="Time" value={time(battle)} />
      </div>
      <p className="ended">{ended}</p>
    </li>
  );
}

/// How old the totals may be and go without saying so.
const freshMs = 5 * 60_000;

/// Today, yesterday (from an agent that says it) and the last seven days. Today's and the week's are
/// the figures of the phone's stats widget, written the same way.
export function TotalsCard({ widget, now = Date.now() }: { widget: WidgetSummary; now?: number }) {
  const periods: Array<[string, Totals]> = [
    ['Today', widget.today], ...(widget.yesterday ? [['Yesterday', widget.yesterday] as [string, Totals]] : []), ['7 days', widget.week],
  ];
  const rows: Array<[string, (totals: Totals) => string, string?]> = [
    ['Coins', (totals) => figure(totals.coins), 'coins'],
    ['Cells', (totals) => figure(Math.round(totals.cells))],
    ['Gems', (totals) => gained(totals.gems)],
    ['Captured', (totals) => hours(totals.capturedMs)],
  ];
  return (
    <Panel title="Totals" aside={now - widget.at > freshMs ? 'as of ' + ago(widget.at, now) : undefined}>
      <dl className={'totals-card rows' + (periods.length > 2 ? ' many' : '')}>
        <div><span />{periods.map(([name]) => <span key={name} className="label">{name}</span>)}</div>
        {rows.map(([name, said, tone]) => (
          <div key={name}><dt>{name}</dt>{periods.map(([period, totals]) => <dd key={period} className={tone}>{said(totals)}</dd>)}</div>
        ))}
      </dl>
    </Panel>
  );
}

/// What a run has earned: its battles' coins together, or null when none were read.
export function earned(run: RunSummary): string | null {
  const coins = run.battles.reduce((sum, battle) => sum + (battle.coinsValue ?? 0), 0);
  return coins > 0 ? figure(coins) : null;
}

/// How many runs are listed until all are asked for.
const listed = 10;

export function History({ onOpen }: { onOpen: (run: RunSummary) => void }) {
  const { data } = useRemote();
  const [open, setOpen] = useState<string | null>(null);
  const [all, setAll] = useState(false);
  const online = situation(data).online;
  const runs = all ? data.history : data.history.slice(0, listed);
  return (
    <div className="screen">
      {data.widget && <TotalsCard widget={data.widget} />}
      {!data.historyLoaded && <><Skeleton /><Skeleton /></>}
      {data.historyLoaded && data.history.length === 0 && <EmptyState title="No runs yet">The agent on the Mac sends them when it starts.</EmptyState>}
      <ul className="runs">
        {runs.map((run) => {
          const last = run.battles[run.battles.length - 1];
          const best = run.battles.reduce((most, battle) => Math.max(most, battle.lastWave), 0);
          const one = run.battles.length === 1;
          const tiers = new Set(run.battles.map((battle) => battle.tier)).size > 1;
          const coins = earned(run);
          const facts = [
            last ? (last.tournament ? (last.league ? `${last.league} League` : 'Tournament') : `Tier ${last.tier}`) : null,
            one ? null : `${run.battles.length} battles`,
            last ? `${one ? 'wave' : 'best wave'} ${count(best)}` : null,
          ].filter(Boolean);
          return (
            <li key={run.id} className={'run' + (open === run.id ? ' open' : '')}>
              <button type="button" className="run-head" onClick={() => setOpen(open === run.id ? null : run.id)} aria-expanded={open === run.id}>
                <b>{when(run.started)}{run.live && <Pill tone="good" dot>Live</Pill>}</b>
                <span>{facts.join(' · ')}</span>
                {coins && <strong aria-label={`${coins} coins`}>{coins}</strong>}
                <Chevron down />
              </button>
              {open === run.id && (
                <div className="run-body">
                  <ul className="runs">{run.battles.map((battle) => <Battle key={battle.id} battle={battle} head={!one} tier={tiers} going={run.live && battle === last && battle.endedAt == null} />)}</ul>
                  {run.restarts > 0 && <p className="ended">Recording was restarted {run.restarts === 1 ? 'once' : `${run.restarts} times`}</p>}
                  <button type="button" className="button" disabled={!online} onClick={() => onOpen(run)}>Open in graphs</button>
                </div>
              )}
            </li>
          );
        })}
      </ul>
      {runs.length < data.history.length && <button type="button" className="button" onClick={() => setAll(true)}>Show all {data.history.length} runs</button>}
    </div>
  );
}
