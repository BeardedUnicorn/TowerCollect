// The dashboard's first view: is this battle fine, what does it earn beside what is usual, and how far is it
// from the best. It is worked out in the app from the history (each battle's course and health, a point in
// every fifty waves), so it asks nothing of the tool. Until 2026-12-21 the dashboard opened on Enemies per wave.

import { useId, useLayoutEffect, useMemo, useRef, useState } from 'react';
import type { BattleSummary, DashStatus, RunSummary, TournamentStanding } from '@towercollect/protocol';
import { abbreviated, count, duration, figure } from '../blocks/format';
import { chrome } from '../theme';
import { EmptyState, Segmented } from '../ui';
import { useKept } from './kept';
import { alike, battlesPlayed, drawn, like, pointsOf, valueAt, type PerHour, type Points } from './likeRuns';
import { runOfTab } from './RunPicker';
import { kindOfBattle, kindWords, median, reached, tournamentBest, usualEnd, usualOf, usualOn } from './runs';
import { scaleOf, ticksOf } from './WaveGraph';

/// The battle the dashboard shows: the one its line under the views names ("battle 2 of 5"), else the run's last.
export function battleShown(status: DashStatus | null, history: RunSummary[]): { run: RunSummary; battle: BattleSummary } | null {
  const tab = (status?.runs ?? []).find((each) => each.shown);
  const run = (tab && runOfTab(tab, history)) ?? (!tab || tab.live ? history.find((each) => each.live) ?? null : null);
  if (!run || run.battles.length === 0) return null;
  const named = Number(/\bbattle (\d+)/.exec(status?.footer?.head ?? '')?.[1]);
  const battle = run.battles.find((each) => each.id === named) ?? run.battles[run.battles.length - 1];
  return { run, battle };
}

export interface Range { wave: number; low: number; middle: number; high: number }

/// Fewer battles than this at a wave say nothing of what is usual there.
export const rangeLeast = 3;

/// What some battles' lines come to together at every fiftieth wave: the middle one, and the lowest and the
/// highest. With five or more the one at each end is left out, so a single odd battle does not widen the band.
export function rangeOf(lines: Points[]): Range[] {
  const most = Math.max(0, ...lines.map((line) => line.at(-1)?.[0] ?? 0));
  const range: Range[] = [];
  for (let wave = 50; wave <= most; wave += 50) {
    const values = lines.map((line) => valueAt(line, wave)).filter((value): value is number => value != null).sort((a, b) => a - b);
    if (values.length < rangeLeast) continue;
    const off = values.length >= 5 ? 1 : 0;
    range.push({ wave, low: values[off], middle: median(values)!, high: values[values.length - 1 - off] });
  }
  return range;
}

/// The battles like one, before it and the newest of them: what is usual is said from these.
export function likeBefore(history: RunSummary[], run: RunSummary, battle: BattleSummary) {
  const all = battlesPlayed(history, []);
  const own = all.find((each) => each.run.id === run.id && each.battle.id === battle.id);
  return own ? alike(all, like(own)).filter((each) => each.id !== own.id && each.battle.began < battle.began).slice(-usualOf).map((each) => each.battle) : [];
}

interface Drawn { name: string; points: Points; colour: string; strong?: boolean }

/// Lines by the wave over the usual range, as large as the place they are in.
function RangeGraph({ label, lines, range = [], log = false, said, rangeName }: { label: string; lines: Drawn[]; range?: Range[]; log?: boolean; said: (value: number) => string; rangeName?: string }) {
  const box = useRef<HTMLDivElement>(null), clip = useId();
  const [size, setSize] = useState({ width: 560, height: 220 });
  const [at, setAt] = useState<number | null>(null);
  useLayoutEffect(() => {
    const element = box.current;
    if (!element) return;
    const look = () => { if (element.clientWidth > 0 && element.clientHeight > 0) setSize({ width: element.clientWidth, height: element.clientHeight }); };
    look();
    if (typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(look);
    watching.observe(element);
    return () => watching.disconnect();
  }, []);
  const left = 52, right = 14, top = 8, bottom = 22, { width, height } = size;
  const last = Math.max(50, ...lines.map((line) => line.points.at(-1)?.[0] ?? 0), range.at(-1)?.wave ?? 0);
  const x = (wave: number) => left + ((width - left - right) * wave) / last;
  const y = useMemo(() => scaleOf([...lines.flatMap((line) => line.points.map(([, value]) => value)), ...range.map((each) => each.high)].filter((value): value is number => value != null), log, height), [lines, range, log, height]);
  const path = (points: Points) => {
    let said_ = '', down = false;
    for (const [wave, value] of points) {
      if (value == null) { down = false; continue; }
      said_ += `${down ? 'L' : 'M'}${x(wave).toFixed(1)} ${y.at(value).toFixed(1)}`;
      down = true;
    }
    return said_;
  };
  const band = range.length < 2 ? '' : `M${range.map((each) => `${x(each.wave).toFixed(1)} ${y.at(each.high).toFixed(1)}`).join('L')}L${[...range].reverse().map((each) => `${x(each.wave).toFixed(1)} ${y.at(each.low).toFixed(1)}`).join('L')}Z`;
  const here = at == null ? [] : lines.flatMap((line) => { const value = valueAt(line.points, at); return value == null ? [] : [{ ...line, value }]; });
  const usual = at == null || range.length === 0 ? null : range.reduce((near, each) => (Math.abs(each.wave - at) < Math.abs(near.wave - at) ? each : near));
  const usualHere = usual && Math.abs(usual.wave - at!) <= 50 ? usual : null;
  return (
    <div className="overview-plot" ref={box}>
      <svg
        width={width} height={height} role="img" aria-label={label}
        onPointerMove={(event) => { const px = event.clientX - event.currentTarget.getBoundingClientRect().left; setAt(Math.round(Math.min(last, Math.max(0, ((px - left) / (width - left - right)) * last)))); }}
        onPointerLeave={() => setAt(null)}
      >
        <clipPath id={clip}><rect x={left} y={0} width={Math.max(0, width - left - right + 6)} height={Math.max(0, height - bottom + 2)} /></clipPath>
        {y.ticks.map((tick) => (
          <g key={tick}>
            <line x1={left} x2={width - right} y1={y.at(tick)} y2={y.at(tick)} stroke={chrome.line} />
            <text x={left - 8} y={y.at(tick) + 4} textAnchor="end">{said(tick)}</text>
          </g>
        ))}
        {ticksOf(0, last, Math.max(3, Math.round(width / 130))).map((tick) => <text key={tick} x={x(tick)} y={height - 5} textAnchor="middle">{count(tick)}</text>)}
        <g clipPath={`url(#${clip})`}>
          {band && <path className="overview-band" d={band} fill={chrome.text} fillOpacity={0.09} />}
          {range.length > 1 && <path d={path(range.map((each) => [each.wave, each.middle]))} fill="none" stroke={chrome.text3} strokeWidth={1.5} strokeDasharray="4 4" />}
          {lines.map((line) => <path key={line.name} className="overview-line" d={path(line.points)} fill="none" stroke={line.colour} strokeWidth={line.strong ? 2.75 : 1.75} strokeLinejoin="round" strokeLinecap="round" />)}
          {at != null && <line x1={x(at)} x2={x(at)} y1={top} y2={height - bottom} stroke={chrome.text3} strokeDasharray="3 3" />}
          {here.map((line) => <circle key={line.name} cx={x(at!)} cy={y.at(line.value)} r={4} fill={line.colour} stroke={chrome.surface1} strokeWidth={2} />)}
        </g>
      </svg>
      {at != null && (here.length > 0 || usualHere) && (
        <div className="perf-tip" style={x(at) > width / 2 ? { right: width - x(at) + 14, top: 8 } : { left: x(at) + 14, top: 8 }}>
          <span>Wave {count(at)}</span>
          <dl>
            {here.map((line) => <div key={line.name}><dt>{line.name}</dt><dd>{said(line.value)}</dd></div>)}
            {usualHere && <div><dt>{rangeName ?? 'Usual'}</dt><dd>{said(usualHere.middle)}</dd></div>}
          </dl>
        </div>
      )}
    </div>
  );
}

/// How far a battle has come: its wave on the way to the best of its kind, and where ones like it usually end.
function Progress({ wave, best, end, going, words }: { wave: number; best: number; end: { leftMs: number; wave: number; battles: number } | null; going: boolean; words: string }) {
  const most = Math.max(wave, best, end?.wave ?? 0, 1);
  const newBest = best > 0 && wave >= best;
  return (
    <section className="card overview-progress" aria-label="how far the battle has come">
      <header><h3>{going ? 'Progress' : 'How far it got'}</h3></header>
      <p className="overview-wave"><b>{count(wave)}</b><span>{best <= 0 ? `the first on ${words}` : newBest ? 'your best yet' : `of your best, ${count(best)}`}</span></p>
      <div className="overview-bar" role="img" aria-label={best > 0 ? `wave ${count(wave)} of your best ${count(best)}` : `wave ${count(wave)}`}>
        <i style={{ width: `${(100 * wave) / most}%` }} className={newBest ? 'best' : ''} />
        {end && <em style={{ left: `${(100 * end.wave) / most}%` }} title={`Battles like this one usually end at about wave ${count(end.wave)}`} />}
      </div>
      <p className="note">
        {going && end ? `Usually ends near wave ${count(end.wave)}, in about ${duration(end.leftMs)}. From the last ${count(end.battles)} like it.`
          : going ? 'Too few battles like this one have ended to say when it will.'
          : best > 0 && !newBest ? `${count(best - wave)} waves short of your best on ${words}.` : `The furthest on ${words}.`}
      </p>
    </section>
  );
}

export function Overview({ status, history, standing, wave: waveNow, cardPreset }: {
  status: DashStatus | null; history: RunSummary[]; standing?: TournamentStanding | null;
  /// The capture's own wave and cards, while its battle in hand is the one shown.
  wave?: number | null; cardPreset?: string | null;
}) {
  const [how, setHow] = useKept<PerHour>('overview.perHour', 'soFar', (value) => value === 'there' || value === 'soFar');
  const shown = useMemo(() => battleShown(status, history), [status, history]);
  const before = useMemo(() => (shown ? likeBefore(history, shown.run, shown.battle) : []), [shown, history]);
  const coins = useMemo(() => (shown ? pointsOf(shown.battle, 'coins', { perHour: how }) : []), [shown, how]);
  const usual = useMemo(() => rangeOf(before.map((each) => pointsOf(each, 'coins', { perHour: how }))), [before, how]);
  const total = useMemo(() => (shown ? pointsOf(shown.battle, 'total') : []), [shown]);
  const lowest = useMemo(() => (shown ? pointsOf(shown.battle, 'current') : []), [shown]);
  if (!shown) return <div className="overview empty"><EmptyState title="Nothing to set side by side yet">The battle shows here once the history has it, a few minutes after it begins.</EmptyState></div>;

  const { run, battle } = shown;
  const kind = kindOfBattle(battle), words = kindWords(kind, battle.tier, 'plain');
  const going = run.live && battle === run.battles[run.battles.length - 1] && battle.endedAt == null;
  const wave = going && waveNow != null ? waveNow : reached(battle);
  const best = kind.kind === 'tournament' ? tournamentBest(history.filter((each) => each.id !== run.id), standing)?.wave?.wave ?? 0
    : usualOn(history, battle.tier, { kind, except: run.id })?.bestWave ?? 0;
  const end = going ? usualEnd(history, { tier: battle.tier, kind, cardPreset: cardPreset ?? battle.cardPreset, wave }) : null;
  const line = drawn(coins), healthy = drawn(total) || drawn(lowest);
  const to = coins.at(-1)?.[0] ?? null;
  const usualName = `Usual, last ${before.length}`;
  return (
    <div className="overview">
      <section className="card overview-coins" aria-label="coins an hour by the wave">
        <header>
          <h3>Coins / hour by wave</h3>
          <Segmented label="what an hour is of" value={how} onChange={setHow} options={[{ id: 'soFar', label: 'Battle so far' }, { id: 'there', label: 'At that wave' }]} />
        </header>
        {(line || usual.length > 1) && (
          <ul className="legend">
            {line && <li><i style={{ background: chrome.coins }} />This battle{to != null && <small>to wave {count(to)}</small>}</li>}
            {usual.length > 1 && <li><i className="overview-swatch" />{usualName}<small>{words}{battle.cardPreset ? `, ${battle.cardPreset} cards` : ''}</small></li>}
          </ul>
        )}
        {line || usual.length > 1
          ? <RangeGraph label={`Coins an hour by wave${line ? `, to wave ${count(to!)}` : ''}${usual.length > 1 ? `, with the usual range of ${before.length} battles` : ''}`} lines={line ? [{ name: 'This battle', points: coins, colour: chrome.coins, strong: true }] : []} range={usual} rangeName="Usual" said={abbreviated} />
          : <EmptyState compact>{going ? 'The line starts once two readings fifty waves apart are in the history.' : 'This battle was not read at two waves fifty apart.'}</EmptyState>}
        {!line && usual.length > 1 && <p className="note">{going ? `The range is what ${words} usually earns. This battle's own line starts after its first hundred waves.` : 'This battle kept no coins by the wave: the range is of others like it.'}</p>}
      </section>
      <div className="overview-side">
        <Progress wave={wave} best={best} end={end} going={going} words={words} />
        <section className="card overview-health" aria-label="the tower's health by the wave">
          <header>
            <h3>Tower health</h3>
            {healthy && <ul className="legend"><li className="hinted" title="The least health the tower had in those waves. It can stand above the total: Recovery Packages heal past it, and nothing else does."><i style={{ background: chrome.text }} />Lowest<b>{lowest.length > 0 && lowest.at(-1)![1] != null ? figure(lowest.at(-1)![1]!) : '–'}</b></li><li><i style={{ background: chrome.text3 }} />Total<b>{total.length > 0 && total.at(-1)![1] != null ? figure(total.at(-1)![1]!) : '–'}</b></li></ul>}
          </header>
          {healthy
            ? <RangeGraph label="The tower's health by wave: the lowest it was, and its total" log said={abbreviated} lines={[{ name: 'Total', points: total, colour: chrome.text3 }, { name: 'Lowest', points: lowest, colour: chrome.text, strong: true }]} />
            : <EmptyState compact>No health was kept by the wave in this battle{going ? ' yet' : ''}.</EmptyState>}
        </section>
      </div>
    </div>
  );
}
