// Two runs beside each other (since 2026-12-21): their figures with the difference, their coins, cells and health by the
// wave on graphs they share, and what was other in the tower. Of a run with several battles one is set beside
// the other's, the longest unless another is chosen: figures of battles are like for like, and a run's together are not.

import { useMemo, useState, type ReactNode } from 'react';
import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import { buildChanges, buildOf, buildsOf, partKinds, type BuildStep, type PartKind } from '@towercollect/protocol/builds';
import { abbreviated, count, duration, figure, gained } from '../blocks/format';
import { killer, endedByHand } from '../ends';
import { chrome } from '../theme';
import { Chevron, EmptyState } from '../ui';
import { whenOf } from './clock';
import { changeSaid, pointsOf, type Measure } from './likeRuns';
import { differenceOf, gameLength, kindOfBattle, kindWords, reached } from './runs';
import { WaveGraph, type Lit, type Waves } from './WaveGraph';

/// The two runs' colours, wherever they are drawn. (Blue and orange are told apart by every kind of colour sight.)
export const sideColours = { a: '#8fb4ff', b: '#ffa65c' } as const;
const partNames: Record<PartKind, string> = { card: 'Cards', workshop: 'Workshop', relic: 'Relics', lab: 'Labs', weapon: 'Weapons', module: 'Modules', bot: 'Bots', guardian: 'Guardian', setting: 'Settings' };

const lengthOfBattle = (battle: BattleSummary) => gameLength(battle.realTime) ?? Math.max(0, battle.lastAt - battle.began);
/// The longest of a run's battles, by the waves it got to.
export const longestOf = (run: RunSummary): BattleSummary | null => run.battles.reduce<BattleSummary | null>((most, battle) => (most == null || reached(battle) > reached(most) ? battle : most), null);

const hourly = (value: number | null | undefined, battle: BattleSummary) => (value == null || lengthOfBattle(battle) < 60_000 ? null : value / (lengthOfBattle(battle) / 3_600_000));
type Row = [name: string, of: (battle: BattleSummary) => number | null, said: (value: number) => string, plain?: boolean];
const rows: Row[] = [
  ['Coins', (battle) => battle.coinsValue ?? null, figure],
  ['Coins / hour', (battle) => hourly(battle.coinsValue, battle), figure],
  ['Cells', (battle) => battle.cellsValue ?? null, figure],
  ['Cells / hour', (battle) => hourly(battle.cellsValue, battle), (value) => figure(Math.round(value))],
  ['Gems', (battle) => battle.gems ?? 0, gained, true],
  ['Wave', (battle) => reached(battle), count],
  ['Time', lengthOfBattle, duration, true],
];
const ended = (battle: BattleSummary, going: boolean) => (going ? 'still going' : killer(battle) ?? (endedByHand(battle) ? 'by hand' : 'not seen'));
const shared = 30;

export function Compare({ a, b, builds, swap, onDone, now }: {
  a: RunSummary; b: RunSummary; builds?: BuildStep[]; swap: ReactNode; onDone: () => void; now: number;
}) {
  const [pickedA, setPickedA] = useState<number | null>(null), [pickedB, setPickedB] = useState<number | null>(null);
  const [lit, setLit] = useState<Lit | null>(null), [range, setRange] = useState<Waves | null>(null);
  const [every, setEvery] = useState(false);
  const one = a.battles.find((battle) => battle.id === pickedA) ?? longestOf(a), other = b.battles.find((battle) => battle.id === pickedB) ?? longestOf(b);
  const known = useMemo(() => buildsOf(builds ?? []), [builds]);
  const changes = useMemo(() => {
    const [mine, its] = [one && buildOf(a, one, known), other && buildOf(b, other, known)];
    return mine && its ? buildChanges(its, mine) : null;
  }, [a, b, one, other, known]);
  const going = (run: RunSummary, battle: BattleSummary) => run.live && battle === run.battles[run.battles.length - 1] && battle.endedAt == null;
  if (!one || !other) return <section className="mac-history-detail empty"><EmptyState title="Nothing to set side by side">No battle of one of these runs was read.</EmptyState><button type="button" className="button" onClick={onDone}>Done</button></section>;
  const furthest = Math.max(50, reached(one), reached(other)), waves = range ?? { from: 0, to: furthest };
  const lines = (measure: Measure) => [
    { id: 'b', points: pointsOf(other, measure, { perHour: 'soFar' }), colour: sideColours.b, newest: true, end: 'B' },
    { id: 'a', points: pointsOf(one, measure, { perHour: 'soFar' }), colour: sideColours.a, newest: true, end: 'A' },
  ];
  const graph = { waves, lit, onLit: setLit, onPick: () => {}, onRange: setRange, tip: (id: string) => <b>{whenOf((id === 'a' ? one : other).began, now)}</b>, empty: 'Neither battle has this by the wave.', plainLit: true };
  const side = (which: 'a' | 'b', run: RunSummary, battle: BattleSummary, onPick: (id: number) => void) => (
    <th scope="col">
      <i className="side" style={{ background: sideColours[which] }}>{which.toUpperCase()}</i>
      <b>{whenOf(run.started, now)}</b>
      <small>{kindWords(kindOfBattle(battle), battle.tier, 'plain')}{battle.cardPreset ? ` · ${battle.cardPreset}` : ''}</small>
      {run.battles.length > 1 && (
        <span className="select">
          <select value={battle.id} aria-label={`the battle of run ${which.toUpperCase()}`} onChange={(event) => onPick(Number(event.target.value))}>{run.battles.map((each) => <option key={each.id} value={each.id}>Battle {each.id}, wave {count(reached(each))}</option>)}</select>
          <Chevron down />
        </span>
      )}
    </th>
  );
  const listed = changes == null ? [] : every ? changes : changes.slice(0, shared);
  const unlike = kindOfBattle(one).kind !== kindOfBattle(other).kind || one.tier !== other.tier;
  return (
    <section className="mac-history-detail mac-compare" aria-label="two runs side by side">
      <header>
        <div><h2>Two runs side by side</h2><p className="note">Pick another run on the left to set it in B's place.{unlike ? ' These two are not of one kind and tier: their coins are not like for like.' : ''}</p></div>
        {swap}
        <button type="button" className="button solid" onClick={onDone}>Done</button>
      </header>
      <div className="card table-scroll">
        <table className="mac-compare-figures">
          <thead><tr><td />{side('a', a, one, setPickedA)}{side('b', b, other, setPickedB)}<th scope="col">A beside B</th></tr></thead>
          <tbody>
            {rows.map(([name, of, said, plain]) => {
              const [mine, its] = [of(one), of(other)], difference = plain ? null : differenceOf(mine, its, true);
              return <tr key={name}><th scope="row">{name}</th><td>{mine != null ? said(mine) : '–'}</td><td>{its != null ? said(its) : '–'}</td><td>{difference && <span className={'beside ' + difference.tone}>{difference.text}</span>}</td></tr>;
            })}
            <tr><th scope="row">Ended by</th><td>{ended(one, going(a, one))}</td><td>{ended(other, going(b, other))}</td><td /></tr>
          </tbody>
        </table>
      </div>
      {range && <button type="button" className="chip on" onClick={() => setRange(null)}>Waves {count(range.from)} to {count(range.to)} · show all</button>}
      <div className="mac-compare-graphs">
        <WaveGraph {...graph} title="Coins / hour" note="over the battle so far" lines={lines('coins')} said={abbreviated} />
        <WaveGraph {...graph} title="Cells / hour" note="over the battle so far" lines={lines('cells')} said={abbreviated} />
        <WaveGraph {...graph} title="Total health" note="scale of tens" lines={lines('total')} log said={abbreviated} />
        <WaveGraph {...graph} title="Lowest health" note="scale of tens" lines={lines('current')} log said={abbreviated} />
      </div>
      <section className="card mac-compare-tower" aria-label="what was other in the tower">
        <h3>What was other in the tower<small>from B to A</small></h3>
        {changes == null ? <p className="note">What one of them was played with is not known: no copy of the game's export was kept in it.</p>
          : changes.length === 0 ? <p className="note">Nothing, as far as their exports say.</p>
          : partKinds.filter((kind) => listed.some((each) => each.kind === kind)).map((kind) => (
            <div key={kind}><h4>{partNames[kind]}</h4><ul>{listed.filter((each) => each.kind === kind).map((each) => <li key={each.key}>{changeSaid(each)}</li>)}</ul></div>
          ))}
        {changes != null && changes.length > shared && <button type="button" className="button small" aria-expanded={every} onClick={() => setEvery(!every)}>{every ? 'Show fewer' : `Show all ${changes.length}`}</button>}
      </section>
    </section>
  );
}
