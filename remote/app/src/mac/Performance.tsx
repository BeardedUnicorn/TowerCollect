// Like runs beside each other, by the wave: is this kind of run getting better, at which waves, and what was
// other in the tower when it did? Battles are chosen by what they were (a tier's, a Dissonant run's, a
// tournament's) and the cards they were played with, and every one of them is a line in each graph, the
// oldest dim and the newest bright. A click pins one of them, and Why.tsx says what made its figures go
// as they did.
//
// A change to the tower (a card, the Workshop, a relic, a lab, a weapon, a module) can be picked from the
// list of what was other from one of those battles to the next. The battles before it are then drawn in
// one colour and those from it on in another, with the nearest of each side by side in figures, and beside
// them what else had changed: it is before and after, and not cause.

import { useEffect, useMemo, useState, type ReactNode } from 'react';
import type { RunSummary } from '@towercollect/protocol';
import { jumpsOf, perksOn, whyBetween, type Split } from '@towercollect/protocol/causes';
import { buildsOf, partKinds, type BuildStep, type PartKind } from '@towercollect/protocol/builds';
import { abbreviated, count, figure } from '../blocks/format';
import { chrome } from '../theme';
import { EmptyState, Page, Segmented } from '../ui';
import { dateOf, dayOf, whenOf } from './clock';
import { useKept } from './kept';
import {
  alike, battlesPlayed, beforeAndAfter, besideLeast, buildSaid, changeSaid, changesAmong, choicesOf, drawn, isFilter, like, pointsFrom, pointsOf, settled, usualWave, valueAt,
  type ChangedAt, type Current, type Filter, type Measure, type PerHour, type Played, type Points, type Side,
} from './likeRuns';
import { differenceOf, kindWords, reached, tabName } from './runs';
import { DotGraph, pinnedColour, WaveGraph, type Dot, type Line, type Lit, type Waves } from './WaveGraph';
import { useCauses, Why, type AskCauses } from './Why';

/// The lines' colours, from the oldest battle's to the newest's: a quiet grey for the ones gone by, so that the newest
/// and the one pinned are what is seen (since 2026-12-21; they were all blue), and a hue on each side of a change that
/// is picked. (Blue and orange are told apart by every kind of colour sight.)
const newestColour = '#b4ccff';
const ramps = { one: ['#4b4b55', '#8b8b96'], before: ['#6b4522', '#ffa65c'], after: ['#3a4f7a', '#b4ccff'] } as const;
type Ramp = keyof typeof ramps;

function shade(ramp: Ramp, part: number): string {
  const [from, to] = ramps[ramp].map((hex) => [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16)));
  return `rgb(${from.map((each, at) => Math.round(each + (to[at] - each) * part)).join(', ')})`;
}
const place = (index: number, of: number) => (of <= 1 ? 1 : index / (of - 1));

/// The bar beside a ramp's name: the oldest's colour to the newest's.
const Shade = ({ ramp }: { ramp: Ramp }) => <i className="perf-shade" style={{ background: `linear-gradient(to right, ${ramps[ramp][0]}, ${ramps[ramp][1]})` }} />;

const measures = ['coins', 'cells', 'total', 'current', 'margin'] as const;
type AtWave = 'coins' | 'cells' | 'total';
const atWaveNames: Record<AtWave, string> = { coins: 'Coins / hour', cells: 'Cells / hour', total: 'Total health' };
const kindNames: Record<PartKind, string> = { card: 'Cards', workshop: 'Workshop', relic: 'Relics', lab: 'Labs', weapon: 'Weapons', module: 'Modules', bot: 'Bots', guardian: 'Guardian', setting: 'Settings' };
const times = (value: number) => `${Number(value >= 10 ? value.toFixed(0) : value.toFixed(1))}×`;

/// A row of choices of which one is taken, or any of them.
function Pick<T extends string | number>({ label, any, value, among, said, onPick }: { label: string; any: string; value: T | null; among: T[]; said: (each: T) => string; onPick: (value: T | null) => void }) {
  if (among.length === 0) return null;
  return (
    <div className="perf-pick" role="group" aria-label={label}>
      <span>{label}</span>
      {[null, ...among].map((each) => <button key={String(each)} type="button" className={'chip' + (value === each ? ' on' : '')} aria-pressed={value === each} onClick={() => onPick(each)}>{each === null ? any : said(each)}</button>)}
    </div>
  );
}

/// What is said of a battle as it is lit.
function Tip({ played, wave, figures, perks = [], changed, now }: { played: Played; wave: number | null; figures: Array<[string, string]>; perks?: string[]; changed?: ChangedAt; now: number }) {
  const { battle, build, run } = played;
  const said = build ? buildSaid(build) : null;
  return (
    <>
      <b>{whenOf(battle.began, now)}</b>
      <span>{battle.endedAt == null ? (run.live && battle === run.battles[run.battles.length - 1] ? 'going on, at' : 'last seen at') : 'reached'} wave {count(reached(battle))}</span>
      {figures.length > 0 && <dl>{figures.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>}
      {perks.map((each) => <small key={each} className="new">{each}</small>)}
      {wave != null && figures.length === 0 && <span>nothing read at wave {count(wave)}</span>}
      {said ? (
        <small>{battle.cardPreset ? `${battle.cardPreset}: ` : ''}{said.cards} cards, {said.cardLevels} levels<br />Workshop {count(said.workshop)} levels<br />{said.relics} relics, coins +{Math.round(said.coinRelics * 100)}%</small>
      ) : <small>{battle.cardPreset ? `${battle.cardPreset} cards. ` : ''}Its build was not kept.</small>}
      {changed && <small className="new">New in it: {changed.changes.slice(0, 3).map(changeSaid).join('; ')}{changed.changes.length > 3 ? `; ${changed.changes.length - 3} more` : ''}</small>}
    </>
  );
}

/// The battles before the change picked beside those after it, at one wave.
function Compared({ before, after, also, wave, onClear }: { before: Side; after: Side; also: string[]; wave: number; onClear: () => void }) {
  const [all, setAll] = useState(false);
  const rows: Array<[string, (side: Side) => number | null, (value: number) => string]> = [
    ['Coins / hour', (side) => side.coins, figure], ['Cells / hour', (side) => side.cells, (value) => figure(Math.round(value))],
    ['Total health', (side) => side.total, figure], ['Wave reached', (side) => side.reached, count],
  ];
  const few = Math.min(before.battles, after.battles) < besideLeast;
  return (
    <div className="perf-compared" aria-label="before the change and after it">
      <table>
        <thead><tr><th scope="col">At wave {count(wave)}</th><th scope="col"><Shade ramp="before" />Before</th><th scope="col"><Shade ramp="after" />After</th><th scope="col"><span className="sr-only">Difference</span></th></tr></thead>
        <tbody>
          {rows.map(([name, of, said]) => {
            const [was, is] = [of(before), of(after)], difference = differenceOf(is, was, true);
            return <tr key={name}><th scope="row">{name}</th><td>{was != null ? said(was) : '–'}</td><td>{is != null ? said(is) : '–'}</td><td>{difference && <span className={'beside ' + difference.tone}>{difference.text}</span>}</td></tr>;
          })}
          <tr className="of"><th scope="row">Battles</th><td>{before.battles}</td><td>{after.battles}</td><td /></tr>
        </tbody>
      </table>
      <p className="note">The middle one of the battles nearest the change on each side that got to wave {count(wave)}, five at most.{few ? ` A figure needs ${besideLeast} on a side: try a lower wave.` : ''} Wave reached is of those an enemy ended.</p>
      <h4>{also.length === 0 ? 'Nothing else is known to have changed between them' : `${also.length} other ${also.length === 1 ? 'thing' : 'things'} changed between them`}</h4>
      {also.length > 0 && <ul>{(all ? also : also.slice(0, 6)).map((each) => <li key={each}>{each}</li>)}</ul>}
      {also.length > 6 && <button type="button" className="chip" aria-expanded={all} onClick={() => setAll(!all)}>{all ? 'Show fewer' : `Show all ${also.length}`}</button>}
      <p className="note">Before and after, not cause: two battles alike can earn two or three times each other by their perks.</p>
      <button type="button" className="button" onClick={onClear}>Show the runs together again</button>
    </div>
  );
}

/// How many of the battles something was new in are listed until all are asked for.
const newestChanges = 5;

/// What was other in the tower from one of the battles to the next, the newest first; one can be picked.
function Changes({ changes, picked, onPick, known, now }: { changes: ChangedAt[]; picked: string | null; onPick: (id: string | null) => void; known: boolean; now: number }) {
  const [only, setOnly] = useKept<PartKind | null>('performance.changes', null, (value) => value === null || partKinds.includes(value as PartKind));
  const kinds = partKinds.filter((kind) => changes.some((each) => each.changes.some((change) => change.kind === kind)));
  const kind = only && kinds.includes(only) ? only : null;
  const [every, setEvery] = useState(false);
  const all = [...changes].reverse().filter((each) => !kind || each.changes.some((change) => change.kind === kind));
  // (The one picked is listed, however old it is.)
  const rows = every ? all : all.filter((each, index) => index < newestChanges || each.id === picked);
  return (
    <section className="perf-changes" aria-label="what changed from battle to battle">
      <h3 className="mac-section">What changed</h3>
      {changes.length === 0 ? (
        <p className="note">{known ? 'The tower was the same in each of these battles, as far as their exports say.' : 'What these battles were played with is not known: it is read from the copies of the game\'s export kept with each run, as the agent starts and as a battle ends.'}</p>
      ) : (
        <>
          <p className="note">Pick one to see the runs before it and after it apart.</p>
          <div className="perf-pick" role="group" aria-label="the kind of change listed">
            {[null, ...kinds].map((each) => <button key={String(each)} type="button" className={'chip' + (kind === each ? ' on' : '')} aria-pressed={kind === each} onClick={() => setOnly(each)}>{each ? kindNames[each] : 'All'}</button>)}
          </div>
          <ul>
            {rows.map((each) => {
              const on = each.id === picked;
              // Those of the kind listed are said first; the rest came with them.
              const some = kind ? [...each.changes.filter((change) => change.kind === kind), ...each.changes.filter((change) => change.kind !== kind)] : each.changes;
              const listed = on ? some : some.slice(0, 3);
              return (
                <li key={each.id}>
                  <button type="button" className={on ? 'on' : ''} aria-pressed={on} onClick={() => onPick(on ? null : each.id)}>
                    <b>{dayOf(each.at, now)}</b>
                    {listed.map((change) => <span key={change.key}>{changeSaid(change)}</span>)}
                    {some.length > listed.length && <small>and {some.length - listed.length} more</small>}
                  </button>
                </li>
              );
            })}
          </ul>
          {all.length > newestChanges && <button type="button" className="button small" aria-expanded={every} onClick={() => setEvery(!every)}>{every ? 'Show the newest alone' : `Show all ${all.length}`}</button>}
        </>
      )}
    </section>
  );
}

/// How many runs the table lists until all are asked for.
const listed = 12;

export function Performance({ history, loaded, builds: steps, ask, now = Date.now(), onOpen }: {
  history: RunSummary[];
  /// Whether the history has been heard at all.
  loaded: boolean;
  /// What each battle was played with, as the agent sends it.
  builds?: BuildStep[];
  /// Asks the agent why a battle's figures went as they did.
  ask?: AskCauses;
  now?: number;
  /// A run to be looked at in the History.
  onOpen: (run: string) => void;
}) {
  const played = useMemo(() => battlesPlayed(history, buildsOf(steps ?? [])), [history, steps]);
  // Until something is chosen the battles are those like the newest there is a line to draw of, whatever it is
  // by then: one that has just begun, or was stopped in its first waves, would open on graphs of nothing.
  const [kept, keep] = useKept<Filter | null>('performance.filter', null, (value) => value === null || isFilter(value));
  const newest = useMemo(() => [...played].reverse().find((each) => drawn(pointsOf(each.battle, 'coins'))) ?? played[played.length - 1], [played]);
  const filter = useMemo(() => (newest ? settled(played, kept && played.some((each) => each.kind.kind === kept.kind) ? kept : like(newest)) : null), [played, kept, newest]);
  const battles = useMemo(() => (filter ? alike(played, filter) : []), [played, filter]);
  const choices = useMemo(() => (filter ? choicesOf(played, filter) : null), [played, filter]);

  const [perHour, setPerHour] = useKept<PerHour>('performance.perHour', 'there', (value) => value === 'there' || value === 'soFar');
  const [current, setCurrent] = useKept<Current>('performance.current', 'lowest', (value) => value === 'lowest' || value === 'last');
  const [atWhat, setAtWhat] = useKept<AtWave>('performance.atWave', 'coins', (value) => value === 'coins' || value === 'cells' || value === 'total');
  const [lit, setLit] = useState<Lit | null>(null);
  const [range, setRange] = useState<Waves | null>(null);
  const [wavePicked, setWavePicked] = useState<number | null>(null);
  const [changePicked, setChangePicked] = useState<string | null>(null);
  const [everyRow, setEveryRow] = useState(false);
  const [pinnedId, setPinnedId] = useState<string | null>(null);
  const [whyOf, setWhyOf] = useKept<Measure>('performance.why', 'coins', (value) => measures.includes(value as Measure));
  const [jump, setJump] = useState<Split | null>(null);
  const pinned = battles.find((each) => each.id === pinnedId) ?? null;
  const said = useCauses(ask, pinned), causes = said && 'causes' in said ? said.causes : null;
  const pin = (id: string | null) => { setPinnedId(id); setJump(null); };
  const choose = (next: Partial<Filter>) => {
    keep({ ...filter!, ...next });
    // (Another kind's waves and changes are not these.)
    setRange(null); setWavePicked(null); setChangePicked(null); setLit(null); pin(null);
  };
  useEffect(() => {
    if (!range && !pinned) return;
    // (The waves first, and then the battle.)
    const key = (event: KeyboardEvent) => { if (event.key !== 'Escape') return; if (range) setRange(null); else pin(null); };
    window.addEventListener('keydown', key);
    return () => window.removeEventListener('keydown', key);
  }, [range, pinned]);

  const changes = useMemo(() => changesAmong(battles), [battles]);
  const change = changes.find((each) => each.id === changePicked) ?? null;
  const points = useMemo(() => new Map(battles.map((each) => [each.id, Object.fromEntries(measures.map((measure) => [measure, causes && each.id === pinnedId ? pointsFrom(causes, measure, { perHour, current }) : pointsOf(each.battle, measure, { perHour, current })])) as Record<Measure, Points>])), [battles, perHour, current, causes, pinnedId]);
  const split = change ? battles.findIndex((each) => each.id === change.id) : -1;
  // Each battle's colour is its place among those on its side.
  const colours = useMemo(() => new Map(battles.map((each, index) => [each.id, split < 0 ? (index === battles.length - 1 ? newestColour : shade('one', place(index, battles.length))) : index < split ? shade('before', place(index, split)) : shade('after', place(index - split, battles.length - split))])), [battles, split]);
  const lines = useMemo(() => {
    const of = (measure: Measure): Line[] => {
      const some = battles.map((each) => ({ id: each.id, points: points.get(each.id)![measure], colour: colours.get(each.id)! })).filter((line) => drawn(line.points));
      return some.map((line, index) => ({
        ...line, newest: index === some.length - 1,
        ...(index === some.length - 1 || line.id === pinnedId ? { end: dayOf(battles.find((each) => each.id === line.id)!.battle.began, now) } : {}),
      }));
    };
    return Object.fromEntries(measures.map((measure) => [measure, of(measure)])) as Record<Measure, Line[]>;
  }, [battles, points, colours, pinnedId, now]);
  const furthest = useMemo(() => Math.max(50, ...battles.filter((each) => measures.some((measure) => drawn(points.get(each.id)![measure]))).map((each) => Math.max(reached(each.battle), points.get(each.id)!.coins.at(-1)?.[0] ?? 0))), [battles, points]);
  const usual = useMemo(() => usualWave(battles), [battles]);
  const compared = useMemo(() => (change ? beforeAndAfter(battles, change.id, Math.min(wavePicked ?? usual, furthest), perHour) : null), [battles, change, wavePicked, usual, furthest, perHour]);

  const jumps = useMemo(() => (causes ? jumpsOf(causes, whyOf, current) : []), [causes, whyOf, current]);
  const between = useMemo(() => (causes && range ? whyBetween(causes, whyOf, range, current) ?? 'none' : null), [causes, whyOf, range, current]);
  const explained = jump ?? between;

  if (!newest || !filter || !choices) {
    return <Page title="Performance" className="mac-performance empty"><EmptyState title={loaded ? 'No runs yet' : undefined} asking={!loaded}>{loaded ? 'Like runs are set beside each other here once there are some.' : 'Waiting for the history…'}</EmptyState></Page>;
  }

  const wave = Math.min(wavePicked ?? usual, furthest);
  const waves = range ?? { from: 0, to: furthest };
  const charted = battles.filter((each) => measures.some((measure) => drawn(points.get(each.id)![measure]))).length;
  const withHealth = battles.filter((each) => drawn(points.get(each.id)!.total)).length;
  const byId = new Map(battles.map((each) => [each.id, each]));
  const changedIn = new Map(changes.map((each) => [each.id, each]));
  const open = (id: string) => { const run = byId.get(id)?.run.id; if (run) onOpen(run); };
  const health = (value: number) => abbreviated(value);
  const tip = (id: string, at: number | null): ReactNode => {
    const each = byId.get(id);
    if (!each) return null;
    const of = points.get(id)!, figures: Array<[string, string]> = [];
    const put = (name: string, measure: Measure, said: (value: number) => string) => { const value = valueAt(of[measure], at ?? wave); if (value != null) figures.push([name, said(value)]); };
    put('Coins / hour', 'coins', figure);
    put('Cells / hour', 'cells', (value) => figure(Math.round(value)));
    put('Total health', 'total', figure);
    put(current === 'lowest' ? 'Lowest health' : 'Current health', 'current', figure);
    // (A perk marked within a hair of the pointer is named.)
    const near = (waves.to - waves.from) * 0.012;
    const perks = causes?.perks && id === pinnedId && at != null ? [...new Set(causes.perks.filter((perk) => perk.acts.length > 0 && Math.abs(perk.wave - at) <= near).map((perk) => `${perk.name}, wave ${count(perk.wave)}`))] : [];
    return <Tip played={each} wave={at ?? wave} figures={figures} perks={perks} changed={changedIn.get(id)} now={now} />;
  };
  const bands = explained && explained !== 'none' ? [explained.from, explained.to] : [];
  // What a graph of one measure is given: a drag across it asks why of that measure.
  const graph = (measure: Measure) => ({
    waves, lit, pinned: pinnedId, bands, marks: causes ? perksOn(causes, measure) : [], onLit: setLit, onPick: pin, tip,
    onRange: (next: Waves) => { setRange(next); setJump(null); if (pinned) setWhyOf(measure); },
  });
  const dots = (of: (each: Played) => number | null, hollow?: (each: Played) => boolean): Dot[] => battles.flatMap((each) => {
    const value = of(each);
    return value == null ? [] : [{ id: each.id, value, colour: colours.get(each.id)!, hollow: hollow?.(each), day: dateOf(each.battle.began, now) }];
  });
  const what = [
    filter.kind === 'battle' ? (filter.tier != null ? `Tier ${filter.tier}` : 'Every tier') : filter.kind === 'tournament' ? (filter.league ? kindWords({ kind: 'tournament', league: filter.league }, null) : 'Tournaments, every league')
      : `${kindWords({ kind: 'dissonant', tab: filter.tab }, filter.tier)}${filter.tier == null ? ', every tier' : ''}`,
    filter.cards ? `${filter.cards} cards` : null,
  ].filter(Boolean).join(' · ');
  const noun = (some: number) => `${count(some)} ${some === 1 ? 'battle' : 'battles'}`;
  const noHealth = 'No reading of the tower\'s health was kept by the wave in these battles.';
  const tooShort = 'None of these battles was read at two waves fifty apart.';
  const rows = [...battles].reverse();

  return (
    <Page title="Performance" className="mac-performance" context={<>{what} · {noun(battles.length)} since {dateOf(battles[0]?.battle.began ?? now, now)}{charted < battles.length ? ` · ${count(charted)} long enough to draw, the others are listed below` : ''}{withHealth < charted ? ` · health in ${count(withHealth)}` : ''}</>}>

      <section className="perf-filters" aria-label="which runs">
        <Segmented
          label="the kind of run" value={filter.kind} onChange={(kind) => choose({ kind, tier: null, league: null, tab: null, cards: null })}
          options={([['battle', 'Tier runs'], ['dissonant', 'Dissonant'], ['tournament', 'Tournaments']] as Array<[Filter['kind'], string]>).filter(([kind]) => played.some((each) => each.kind.kind === kind)).map(([id, label]) => ({ id, label }))}
        />
        <Pick label="Tier" any="Any" value={filter.tier} among={choices.tiers} said={String} onPick={(tier) => choose({ tier })} />
        <Pick label="League" any="Any" value={filter.league} among={choices.leagues} said={String} onPick={(league) => choose({ league })} />
        <Pick label="Without" any="Any" value={filter.tab} among={choices.tabs} said={tabName} onPick={(tab) => choose({ tab })} />
        <Pick label="Cards" any="Any" value={filter.cards} among={choices.cards} said={String} onPick={(cards) => choose({ cards })} />
      </section>

      <div className="perf-columns">
        <div className="perf-graphs">
          <div className="perf-bar">
            <ul className="legend" aria-label="the lines">
              {split < 0
                ? <><li><Shade ramp="one" />Battles gone by, the oldest darkest</li><li><i style={{ background: newestColour }} />The newest</li>{pinned && <li><i style={{ background: pinnedColour }} />The one pinned</li>}</>
                : <><li><Shade ramp="before" />Before the change<b>{split}</b></li><li><Shade ramp="after" />From it on<b>{battles.length - split}</b></li></>}
            </ul>
            <span className="grow" />
            {range ? <button type="button" className="chip on" onClick={() => setRange(null)}>Waves {count(range.from)} to {count(range.to)} · show all</button> : <small className="perf-hint">{pinned ? 'Drag across a graph to set its first wave against its last · Esc unpins' : 'Click a line to see why it jumps · drag for a range of waves'}</small>}
            <Segmented label="what an hour is of" value={perHour} onChange={setPerHour} options={[{ id: 'there', label: 'At that wave' }, { id: 'soFar', label: 'Run so far' }]} />
          </div>
          <div className="perf-grid">
            <WaveGraph {...graph('coins')} title="Coins / hour" note={perHour === 'there' ? 'over the fifty waves before each point' : 'over the run so far'} lines={lines.coins} said={abbreviated} empty={tooShort} />
            <WaveGraph {...graph('cells')} title="Cells / hour" note={perHour === 'there' ? 'over the fifty waves before each point' : 'over the run so far'} lines={lines.cells} said={abbreviated} empty="No battle of these says the cells it had earned by the wave." />
            <WaveGraph {...graph('total')} title="Total health" note="scale of tens" lines={lines.total} log said={health} empty={noHealth} />
            <WaveGraph
              {...graph('current')} title="Current health" note="scale of tens" lines={lines.current} log said={health} empty={noHealth}
              aside={<Segmented label="which reading of the current health" value={current} onChange={setCurrent} options={[{ id: 'lowest', label: 'Lowest' }, { id: 'last', label: 'At the wave' }]} />}
            />
            <WaveGraph {...graph('margin')} title="Health margin" note="lowest health as a multiple of total" lines={lines.margin} said={times} empty={noHealth} />
            <DotGraph
              title="Wave reached" note="hollow: not seen to end" dots={dots((each) => reached(each.battle), (each) => each.battle.endedAt == null)} said={count}
              lit={lit ?? (pinnedId ? { id: pinnedId, wave: null } : null)} onLit={setLit} onPick={pin} tip={(id) => tip(id, null)} empty="No battle."
            />
          </div>
          <section className="perf-at" aria-label="the battles at one wave">
            <div className="perf-at-wave">
              <label htmlFor="perf-wave">At wave</label>
              <input id="perf-wave" type="range" min={50} max={Math.max(50, Math.floor(furthest / 50) * 50)} step={50} value={wave} onChange={(event) => setWavePicked(Number(event.target.value))} aria-valuetext={`wave ${count(wave)}`} />
              <b>{count(wave)}</b>
              <Segmented label="what is set side by side" value={atWhat} onChange={setAtWhat} options={(Object.keys(atWaveNames) as AtWave[]).map((id) => ({ id, label: atWaveNames[id] }))} />
            </div>
            <DotGraph
              title={`${atWaveNames[atWhat]} at wave ${count(wave)}`} note="battle by battle, the oldest at the left" dots={dots((each) => valueAt(points.get(each.id)![atWhat], wave))} said={abbreviated}
              lit={lit ?? (pinnedId ? { id: pinnedId, wave: null } : null)} onLit={setLit} onPick={pin} tip={(id) => tip(id, null)} empty={`None of these battles has a figure at wave ${count(wave)}.`}
            />
          </section>
          <section className="perf-runs" aria-label="the battles, one by one">
            <h3 className="mac-section">The battles<small>figures at wave {count(wave)} · a row opens its run</small></h3>
            <div className="perf-table">
              <table>
                <thead><tr>{['Began', 'Wave', 'Coins / hour', 'Cells / hour', 'Total health', 'Card levels', 'Workshop', 'Relics', 'New in it'].map((name) => <th key={name} scope="col">{name}</th>)}</tr></thead>
                <tbody>
                  {(everyRow ? rows : rows.slice(0, listed)).map((each) => {
                    const of = points.get(each.id)!, said = each.build ? buildSaid(each.build) : null, fresh = changedIn.get(each.id)?.changes ?? [];
                    const at = (measure: Measure, write: (value: number) => string) => { const value = valueAt(of[measure], wave); return value == null ? '–' : write(value); };
                    return (
                      <tr key={each.id} className={lit?.id === each.id ? 'lit' : ''} onPointerEnter={() => setLit({ id: each.id, wave: null })} onPointerLeave={() => setLit(null)}>
                        <th scope="row"><button type="button" onClick={() => open(each.id)} onFocus={() => setLit({ id: each.id, wave: null })} onBlur={() => setLit(null)}><i style={{ background: colours.get(each.id) }} />{whenOf(each.battle.began, now)}</button></th>
                        <td>{count(reached(each.battle))}</td>
                        <td>{at('coins', figure)}</td><td>{at('cells', (value) => figure(Math.round(value)))}</td><td>{at('total', figure)}</td>
                        <td>{said ? count(said.cardLevels) : '–'}</td><td>{said ? count(said.workshop) : '–'}</td><td>{said ? count(said.relics) : '–'}</td>
                        <td title={fresh.map(changeSaid).join('\n') || undefined}>{fresh.length === 0 ? '' : `${changeSaid(fresh[0])}${fresh.length > 1 ? `, ${fresh.length - 1} more` : ''}`}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            {rows.length > listed && <button type="button" className="button" aria-expanded={everyRow} onClick={() => setEveryRow(!everyRow)}>{everyRow ? 'Show the newest alone' : `Show all ${rows.length}`}</button>}
          </section>
        </div>
        <aside>
          {pinned && <Why
            key={pinned.id} played={pinned} said={said} measure={whyOf} onMeasure={(next) => { setWhyOf(next); setJump(null); }} jumps={jumps} split={explained} soFar={perHour === 'soFar'}
            onJump={(next) => { setJump(next); if (!next) setRange(null); }} onOpen={() => onOpen(pinned.run.id)} onUnpin={() => pin(null)} now={now}
          />}
          {compared && <section className="perf-changes" aria-label="the change picked"><h3 className="mac-section">Before and after {dayOf(change!.at, now)}</h3><Compared key={change!.id} {...compared} also={compared.also.map(changeSaid)} wave={wave} onClear={() => setChangePicked(null)} /></section>}
          <Changes changes={changes} picked={change?.id ?? null} onPick={setChangePicked} known={battles.some((each) => each.build)} now={now} />
        </aside>
      </div>
    </Page>
  );
}
