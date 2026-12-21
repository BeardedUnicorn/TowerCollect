// Why the battle pinned in Performance earned more an hour at one wave than at another, or its health stood
// higher. With no range of waves dragged over it lists the battle's largest lasting jumps, each with what
// made most of it; a jump picked, or a range, is split among its causes, and the parts add up to the
// difference. (The arithmetic is protocol's causes.ts; the figures are read from the run's files by the
// agent as the battle is pinned.)

import { useEffect, useState } from 'react';
import { besideThem, type Causes, type CauseMeasure, type Part, type Split } from '@towercollect/protocol/causes';
import { count, figure } from '../blocks/format';
import { whenOf } from './clock';
import type { CausesSaid } from './link';
import type { Played } from './likeRuns';
import { reached } from './runs';

export type AskCauses = (run: string, battle: number) => Promise<CausesSaid>;

/// The pinned battle's causes: null while they are read. They are asked for again when the battle has gone on.
export function useCauses(ask: AskCauses | undefined, pinned: Played | null): CausesSaid | null {
  const [heard, setHeard] = useState<{ id: string; said: CausesSaid } | null>(null);
  const id = pinned?.id ?? null, run = pinned?.run.id, battle = pinned?.battle.id, lastAt = pinned?.battle.lastAt;
  useEffect(() => {
    if (id == null || run == null || battle == null || !ask) return;
    let gone = false;
    void ask(run, battle).then((said) => { if (!gone) setHeard({ id, said }); });
    return () => { gone = true; };
  }, [ask, id, run, battle, lastAt]);
  if (id == null) return null;
  // (What was heard of it before it went on stands until the next is there.)
  if (!ask) return { why: 'Nothing here can be asked for it.' };
  return heard?.id === id ? heard.said : null;
}

export const measureNames: Record<CauseMeasure, string> = { coins: 'Coins', cells: 'Cells', total: 'Total health', current: 'Current health', margin: 'Margin' };
const measures = Object.keys(measureNames) as CauseMeasure[];

const written = (measure: CauseMeasure, value: number) => (measure === 'margin' ? `${Number(value.toFixed(value >= 10 ? 1 : 2))}×` : measure === 'cells' ? figure(Math.round(value)) : figure(value));
const signed = (measure: CauseMeasure, value: number) => `${value < 0 ? '−' : '+'}${written(measure, Math.abs(value))}`;
const times = (value: number) => `×${value.toFixed(2)}`;
const hourly = (measure: CauseMeasure) => (measure === 'coins' || measure === 'cells' ? ' an hour' : '');
const waves = ({ from, to }: { from: number; to: number }) => `${count(from)} to ${count(to)}`;

/// A part that moved the figure by under half a hundredth is said to be as it was, and has no row.
const unmoved = (part: Part) => !part.left && Math.abs(part.factor - 1) < 0.005;

/// What made most of a jump: the largest part that goes its way.
function mostOf({ parts, from, to }: Split): Part | null {
  const way = Math.sign(to.value - from.value);
  return parts.filter((part) => part.amount * way > 0).sort((a, b) => Math.abs(b.amount) - Math.abs(a.amount))[0] ?? null;
}

function Jumps({ jumps, measure, onPick }: { jumps: Split[]; measure: CauseMeasure; onPick: (jump: Split) => void }) {
  if (jumps.length === 0) return <p className="note">No lasting jump in it: nothing beyond what one stretch of waves usually differs from the next by. Drag across a graph to set two waves of your own against each other.</p>;
  return (
    <>
      <p className="note">Its largest lasting jumps. Pick one, or drag across a graph for two waves of your own.</p>
      <ul className="why-jumps">
        {jumps.map((jump) => {
          const most = mostOf(jump), whole = jump.to.value - jump.from.value;
          return (
            <li key={`${jump.from.from}-${jump.to.to}`}>
              <button type="button" onClick={() => onPick(jump)}>
                <b>{written(measure, jump.from.value)} → {written(measure, jump.to.value)}</b>
                <span>around wave {count(Math.round((jump.from.to + jump.to.from) / 2))}</span>
                {most && <small>{most.left && measure !== 'margin' && measure !== 'current' && measure !== 'cells' ? 'Mostly not accounted for' : most.name}{Math.abs(most.amount) < Math.abs(whole) * 0.95 ? `, ${Math.round((most.amount / whole) * 100)}% of it` : ''}</small>}
              </button>
            </li>
          );
        })}
      </ul>
    </>
  );
}

function Parts({ split, measure }: { split: Split; measure: CauseMeasure }) {
  const { from, to, parts } = split, difference = to.value - from.value;
  const rows = parts.filter((part) => !unmoved(part)), same = parts.filter(unmoved);
  const most = Math.max(...rows.map((part) => Math.abs(part.amount)), 1e-12);
  return (
    <>
      <div className="why-ends">
        <span><small>Waves {waves(from)}</small><b>{written(measure, from.value)}</b></span>
        <i aria-hidden>→</i>
        <span><small>Waves {waves(to)}</small><b>{written(measure, to.value)}</b></span>
        {parts.length > 0 && <span className="why-whole"><small>{times(to.value / from.value)}</small><b>{signed(measure, difference)}</b></span>}
      </div>
      {parts.length === 0 ? <p className="note">The figure is nought at one of the two, so there is no ratio to split. Pick waves before it ran out.</p> : (
        <>
          {split.small && <p className="why-small">This is no more than one stretch of waves usually differs from the next by with nothing changed. It may mean nothing.</p>}
          <table className="why-parts">
            <caption className="sr-only">What the difference is made of</caption>
            <tbody>
              {rows.map((part) => (
                <tr key={part.id} className={part.left ? 'left' : part.amount < 0 ? 'less' : 'more'}>
                  <th scope="row">{part.name}{part.said && <small>{part.said}</small>}<i style={{ width: `${Math.max(1, (Math.abs(part.amount) / most) * 100)}%` }} /></th>
                  <td><b>{part.about ? 'about ' : ''}{signed(measure, part.amount)}</b><small>{times(part.factor)}</small></td>
                </tr>
              ))}
            </tbody>
          </table>
          {same.length > 0 && <p className="note">As it was: {same.map((part) => part.name.toLowerCase().replace('golden tower', 'Golden Tower').replace('spotlight', 'Spotlight')).join(', ')}.</p>}
        </>
      )}
    </>
  );
}

const levelsShown = 6;

/// What else happened between the two: none of it has an amount.
function Beside({ causes, split, measure }: { causes: Causes; split: Split; measure: CauseMeasure }) {
  const [all, setAll] = useState(false);
  const { perks, levels, happened, under, hourly: rates } = besideThem(causes, split);
  const percent = (part: number) => `${(part * 100).toFixed(1)}%`;
  const health = measure !== 'coins' && measure !== 'cells';
  const lines = [
    ...perks.map((perk) => ({ wave: perk.wave, said: /perk$/i.test(perk.name) ? perk.name : `${perk.name} perk` })),
    ...happened,
  ].sort((a, b) => a.wave - b.wave);
  const figures = health ? rates.map((each) => ({ name: `${each.name} an hour`, from: figure(Math.round(each.from)), to: figure(Math.round(each.to)) })) : under.map((each) => ({ name: `Killed under ${each.name}`, from: percent(each.from), to: percent(each.to) }));
  if (lines.length + levels.length + figures.length === 0) return <p className="note">Nothing else was recorded between them.</p>;
  return (
    <div className="why-beside">
      <h4>Also between them</h4>
      <ul>
        {figures.map((each) => <li key={each.name}><span>{each.name}</span><b>{each.from} → {each.to}</b></li>)}
        {lines.map((each, index) => <li key={`${each.wave}-${index}`}><span>{each.said}</span><b>wave {count(each.wave)}</b></li>)}
        {(all ? levels : levels.slice(0, levelsShown)).map((each) => <li key={each.name}><span>{each.name} level</span><b>{count(each.from)} → {count(each.to)}</b></li>)}
      </ul>
      {levels.length > levelsShown && <button type="button" className="chip" aria-expanded={all} onClick={() => setAll(!all)}>{all ? 'Show fewer' : `Show all ${levels.length} levels`}</button>}
    </div>
  );
}

export function Why({ played, said, measure, onMeasure, jumps, split, soFar, onJump, onOpen, onUnpin, now }: {
  played: Played;
  said: CausesSaid | null;
  measure: CauseMeasure; onMeasure: (measure: CauseMeasure) => void;
  jumps: Split[];
  /// What is split: a jump picked, or the range dragged over. Null shows the jumps; 'none' is a range with no two stretches in it.
  split: Split | 'none' | null;
  /// The graphs show an hour of the run so far, which this is not of.
  soFar: boolean;
  onJump: (jump: Split | null) => void;
  onOpen: () => void; onUnpin: () => void;
  now: number;
}) {
  const causes = said && 'causes' in said ? said.causes : null;
  return (
    <section className="perf-why" aria-label="why the pinned battle changed">
      <header>
        <h3 className="mac-section">Why it changed</h3>
        <button type="button" className="chip" onClick={onUnpin}>Unpin</button>
      </header>
      <p className="note">{whenOf(played.battle.began, now)}, wave {count(reached(played.battle))}</p>
      <div className="perf-pick" role="group" aria-label="which figure is explained">
        {measures.map((id) => <button key={id} type="button" className={'chip' + (measure === id ? ' on' : '')} aria-pressed={measure === id} onClick={() => onMeasure(id)}>{measureNames[id]}</button>)}
      </div>
      {!said ? <p className="note" role="status">Reading this battle's files…</p> : !causes ? <p className="note" role="status">{'why' in said ? said.why : ''}</p> : (
        <>
          {soFar && hourly(measure) !== '' && <p className="note">An hour here is of the waves named, and not of the run so far.</p>}
          {split === null ? <Jumps jumps={jumps} measure={measure} onPick={onJump} />
            : split === 'none' ? <p className="note">No two readings of it lie in these waves. Drag over more of them.</p>
              : <>
                <Parts split={split} measure={measure} />
                {measure === 'coins' && !causes.perks && <p className="note">No export of this battle says which perks it had: they are in the rest.</p>}
                <Beside key={`${split.from.to}-${split.to.to}-${measure}`} causes={causes} split={split} measure={measure} />
              </>}
          {split !== null && <button type="button" className="button" onClick={() => onJump(null)}>Show this battle's jumps</button>}
        </>
      )}
      <button type="button" className="button" onClick={onOpen}>Open this run</button>
    </section>
  );
}
