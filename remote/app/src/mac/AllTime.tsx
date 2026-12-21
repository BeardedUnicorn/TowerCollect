// The history taken together: the runs by the day, for as far back as they go.
//
// It is for three questions, and has nothing that does not answer one of them:
//   - what is the farm earning, and is that going up? (coins and cells by the day);
//   - how much of the time is it running, and when does it stop? (hours recorded by the day,
//     and each of the last fourteen days hour by hour);
//   - is the tower getting stronger? (coins per hour of battle, and the wave each battle reached).
//
// A day's coins are what was earned in it, not what the battles that ended in it came to: a
// battle that runs past midnight has each day's part (remote/protocol/days.ts). The three graphs
// by the day share one axis and one pointer, so a day that earned little is seen at once to be
// one the farm was not running in, or one it ran in and earned less.

import { useMemo } from 'react';
import { Bar, BarChart, CartesianGrid, Cell, ComposedChart, Line, LineChart, ReferenceLine, ResponsiveContainer, Scatter, Tooltip, XAxis, YAxis, ZAxis } from 'recharts';
import type { RunSummary } from '@towercollect/protocol';
import type { ChangesAt } from '@towercollect/protocol/changes';
import { daysOf, type Day, type Live } from '@towercollect/protocol/days';
import { abbreviated, count, figure, gained, hours } from '../blocks/format';
import { chrome, colour } from '../theme';
import { EmptyState, Stat } from '../ui';
import { dateOf, dayOf, timeOf, whenOf } from './clock';
import { CutBar } from './cutBars';
import { useKept } from './kept';
import { capOf } from '../runFilter';
import { killed } from '../ends';
import { bestTier, differenceOf, endsByLeast, kindOfBattle, tierFigures, usualOf, type TierFigures } from './runs';
import { WhatChanged } from './WhatChanged';

const hourMs = 3_600_000;
/// A day with less battle than this says nothing of what an hour earns.
const shortDayMs = 10 * 60_000;

/// How far back is shown: so many days up to today, or every day there is.
export type Range = 14 | 30 | 90 | 'all';
const ranges: Array<[Range, string]> = [[14, '14 days'], [30, '30 days'], [90, '90 days'], ['all', 'All']];
/// How many days the hour-by-hour rows go back.
const stripDays = 14;

/// What a stretch of days came to.
export interface Sum { coins: number; cells: number; gems: number; recordedMs: number; battleMs: number; ended: number; restarts: number; spanMs: number }

/// The days' figures together. `spanMs` is how long the stretch is, today counted only as far as now.
export function sumOf(days: Day[], now: number): Sum {
  const sum: Sum = { coins: 0, cells: 0, gems: 0, recordedMs: 0, battleMs: 0, ended: 0, restarts: 0, spanMs: 0 };
  for (const day of days) {
    sum.coins += day.coins;
    sum.cells += day.cells;
    sum.gems += day.gems;
    sum.recordedMs += day.recordedMs;
    sum.battleMs += day.battleMs;
    sum.ended += day.ended;
    sum.restarts += day.restarts.length;
    sum.spanMs += Math.max(0, Math.min(day.end, now) - day.start);
  }
  return sum;
}

/// The days of a range, and the same number of days before them where the history goes back that
/// far (what the range is set beside); every day for 'all', with nothing before.
export function rangeOf(days: Day[], range: Range): { shown: Day[]; before: Day[] } {
  if (range === 'all' || days.length <= range) return { shown: days, before: [] };
  const shown = days.slice(-range), earlier = days.slice(0, -range);
  return { shown, before: earlier.length >= range ? earlier.slice(-range) : [] };
}

/// Coins an hour of battle in a stretch, or null where there was too little battle to say.
const rateOf = (coins: number, battleMs: number) => (battleMs >= shortDayMs ? coins / (battleMs / hourMs) : null);

/// A figure beside the same stretch before it.
function Before({ value, before, plain }: { value: number | null; before: number | null; plain?: boolean }) {
  const difference = differenceOf(value, before, true);
  if (!difference) return null;
  return <span className={'beside ' + (plain ? 'idle' : difference.tone)} title="Beside the same number of days before these">{difference.text} vs the days before</span>;
}

/// The colours the tiers are drawn in, in the order they are met.
const tierColours = ['accent', 'good', 'fast', 'elite', 'tank', 'ranged', 'boss', 'protector'];

interface Reached { at: number; wave: number; tier: number; run: string; best: number }

/// Each battle that fell to an enemy, with the wave it reached and the best its tier had come to by then:
/// the usual battles alone (a tournament's waves and a Dissonant run's are not a tier's). One ended by hand is left
/// out: until 2026-12-21 those were drawn as waves reached, a Tier 7 battle ended at wave 283 among those past 4,000.
export function wavesReached(history: RunSummary[], from: number): Map<number, Reached[]> {
  const byTier = new Map<number, Reached[]>();
  const ended = history.flatMap((run) => run.battles.map((battle) => ({ run: run.id, battle })))
    .filter(({ battle }) => killed(battle) && kindOfBattle(battle).kind === 'battle')
    .sort((a, b) => a.battle.lastAt - b.battle.lastAt);
  const best = new Map<number, number>();
  for (const { run, battle } of ended) {
    const wave = Math.max(battle.endedAt ?? 0, battle.lastWave);
    const most = Math.max(best.get(battle.tier) ?? 0, wave);
    best.set(battle.tier, most);
    if (battle.lastAt < from) continue;
    byTier.set(battle.tier, [...(byTier.get(battle.tier) ?? []), { at: battle.lastAt, wave, tier: battle.tier, run, best: most }]);
  }
  return new Map([...byTier.entries()].sort((a, b) => a[0] - b[0]));
}

const tooltipStyle = { background: chrome.surface3, border: `1px solid ${chrome.rule2}`, borderRadius: 10, fontSize: 12 } as const;
const tick = { fill: chrome.text2, fontSize: 12 } as const;

/// One of the graphs by the day. They share their days, their pointer (`syncId`) and their left
/// edge, so a day is one column down all of them.
function ByDay({ title, note, rows, now, children, last }: {
  title: string; note?: string; rows: Array<Record<string, number | null>>; now: number; last?: boolean;
  children: (chart: { axis: React.ReactNode; grid: React.ReactNode }) => React.ReactElement;
}) {
  const axis = (
    <XAxis
      dataKey="start" tickFormatter={(at: number) => dateOf(at, now)} tick={last ? tick : false} height={last ? 24 : 6}
      // (A band to a day in every one of them, the line's too: its points stand over the bars' middles.)
      scale="band" stroke={chrome.rule} tickLine={false} minTickGap={28} interval="preserveStartEnd"
    />
  );
  const grid = <CartesianGrid stroke={chrome.line} vertical={false} />;
  return (
    <figure className="mac-byday" aria-label={`${title}, ${rows.length} days`}>
      <figcaption className="mac-section">{title}{note && <small>{note}</small>}</figcaption>
      <div className="mac-byday-plot">
        <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 900, height: 120 }}>
          {children({ axis, grid })}
        </ResponsiveContainer>
      </div>
    </figure>
  );
}

/// The last days hour by hour: a row a day, midnight to midnight, filled where a capture was
/// recording, with a tick where a recording was started again. The newest day is at the top.
function WhenItRan({ days, now, onPick }: { days: Day[]; now: number; onPick: (run: string) => void }) {
  const rows = [...days].slice(-stripDays).reverse();
  const place = (day: Day, at: number) => `${(100 * (Math.min(Math.max(at, day.start), day.end) - day.start)) / (day.end - day.start)}%`;
  return (
    <section className="mac-ran" aria-label="when a capture was recording, day by day">
      <h3 className="mac-section">When it ran<small>the last {rows.length} days, midnight to midnight · a tick where recording was started again · a stretch picks its run</small></h3>
      <div className="mac-ran-hours" aria-hidden="true"><span /><div>{[0, 6, 12, 18, 24].map((hour) => <i key={hour} style={{ left: `${(100 * hour) / 24}%` }}>{String(hour).padStart(2, '0')}</i>)}</div><span /></div>
      <ul>
        {rows.map((day) => {
          const today = now >= day.start && now < day.end;
          const stopped = stoppedIn(day, now);
          const said = `${dayOf(day.start, now)}: recorded ${hours(day.recordedMs)}`
            + (stopped ? `; longest stop ${hours(stopped[1] - stopped[0])}, from ${timeOf(stopped[0])} to ${timeOf(stopped[1])}` : '')
            + (day.restarts.length > 0 ? `; started again ${day.restarts.length === 1 ? 'once' : `${day.restarts.length} times`}` : '');
          return (
            <li key={day.start} aria-label={said} title={said}>
              <span>{dayOf(day.start, now)}</span>
              <div className="mac-ran-day">
                {day.stretches.map(([from, to], index) => (
                  <button
                    key={index} type="button" className="on" style={{ left: place(day, from), width: `calc(${place(day, to)} - ${place(day, from)})` }}
                    aria-label={`recorded from ${timeOf(from)} to ${timeOf(to)}: show its run`} title={`${timeOf(from)} – ${timeOf(to)} · show its run`}
                    onClick={() => { const run = day.stretchRuns[index]; if (run) onPick(run); }}
                  />
                ))}
                {day.restarts.map((at) => <i key={at} className="again" style={{ left: place(day, at) }} />)}
                {today && <i className="later" style={{ left: place(day, now), right: 0 }} />}
              </div>
              <b>{day.recordedMs > 0 ? hours(day.recordedMs) : '–'}</b>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

const battlesOf = (tier: TierFigures) => `${count(tier.battles)} ${tier.battles === 1 ? 'battle' : 'battles'}`;

/// The tier that made most of something an hour, in a sentence: and one that made more in too few battles to go by.
function mostWords(tiers: TierFigures[], of: 'perHour' | 'cellsPerHour', what: string): string | null {
  const most = bestTier(tiers, of);
  if (!most) return null;
  const said = most.best ? `Tier ${most.best.tier} makes most ${what} an hour (${figure(Math.round(most.best[of]!))}).` : null;
  const hint = most.hint ? `Tier ${most.hint.tier} made ${figure(Math.round(most.hint[of]!))} ${what} an hour in ${battlesOf(most.hint)}: too few to go by.` : null;
  return [said, hint].filter(Boolean).join(' ') || null;
}

/// The farm's tiers side by side, and what ends a battle on each. Which tier to farm, and what kills the runs, is what is asked
/// first of an account, and until 2026-12-21 nothing here put two tiers beside each other.
function FarmTiers({ history, now }: { history: RunSummary[]; now: number }) {
  const tiers = useMemo(() => tierFigures(history), [history]);
  if (tiers.length === 0) return null;
  const said = [mostWords(tiers, 'perHour', 'coins'), mostWords(tiers, 'cellsPerHour', 'cells')].filter(Boolean);
  return (
    <section className="mac-reached mac-farm" aria-label="the tiers side by side">
      <h3 className="mac-section">Tiers side by side<small>the middle one of each tier's newest {usualOf} battles that fell to an enemy, whatever days are shown</small></h3>
      <div className="table-scroll">
        <table className="table">
          <thead><tr><th>Tier</th><th>Battles</th><th>Wave</th><th>Coins / hour</th><th>Cells / hour</th><th>Last</th><th>What ended them</th></tr></thead>
          <tbody>
            {tiers.map((tier) => (
              <tr key={tier.tier}>
                <td>Tier {tier.tier}</td>
                <td>{count(tier.battles)}{tier.battles < endsByLeast && <small> too few to go by</small>}</td>
                <td>{count(tier.wave)}</td>
                <td className="coins">{tier.perHour != null ? figure(tier.perHour) : '–'}</td>
                <td>{tier.cellsPerHour != null ? figure(Math.round(tier.cellsPerHour)) : '–'}</td>
                <td>{dateOf(tier.lastAt, now)}</td>
                <td className="tail">{tier.fell.map((each) => `${each.by}${each.times > 1 ? ` ×${each.times}` : ''} (wave ${count(each.wave)})`).join(', ')}{tier.byHand > 0 && <small> · {count(tier.byHand)} more ended by hand, not counted</small>}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {said.map((each) => <p key={each} className="note">{each}</p>)}
      <p className="note">Battles of different days were played with different upgrades: look at when each tier's last was.</p>
    </section>
  );
}

/// The longest stretch of a day with nothing recorded, up to now for today: null where it is under an hour.
export function stoppedIn(day: Day, now: number): [number, number] | null {
  const until = Math.min(day.end, now);
  let longest: [number, number] | null = null, at = day.start;
  for (const [from, to] of [...day.stretches, [until, until] as [number, number]]) {
    if (from - at > (longest ? longest[1] - longest[0] : 0)) longest = [at, from];
    at = Math.max(at, to);
  }
  return longest && longest[1] - longest[0] >= hourMs ? longest : null;
}

export function AllTime({ history, changes = [], live, now, onPick }: {
  history: RunSummary[];
  /// What was raised in the account between its battles.
  changes?: ChangesAt[];
  /// How the battle in hand stands, with a capture running: it goes on until now.
  live: Live | null;
  now: number;
  /// A battle's dot picked: its run, to be looked at among the runs.
  onPick: (run: string) => void;
}) {
  const [range, setRange] = useKept<Range>('history.range', 30, (value) => ranges.some(([each]) => each === value));
  // (The history is told again every few minutes, and the clock every one: the days are worked out for each.)
  const all = useMemo(() => daysOf(history, live, now), [history, live, now]);
  const { shown, before } = rangeOf(all.days, range);
  const sum = sumOf(shown, now), was = before.length > 0 ? sumOf(before, now) : null;
  const capCoins = capOf(shown.map((day) => day.coins)), capCells = capOf(shown.map((day) => day.cells));
  const rows = shown.map((day) => ({
    start: day.start, coins: day.coins, cells: day.cells,
    coinsDrawn: Math.min(day.coins, capCoins ?? Infinity), cellsDrawn: Math.min(day.cells, capCells ?? Infinity), recorded: day.recordedMs / hourMs, rate: rateOf(day.coins, day.battleMs),
    today: now >= day.start && now < day.end ? 1 : 0,
  }));
  const reached = useMemo(() => wavesReached(history, shown[0]?.start ?? 0), [history, shown[0]?.start]);
  const dots = [...reached.values()].flat();
  // The days something was raised in, marked on the rate.
  const raised = shown.filter((day) => changes.some((each) => each.at >= day.start && each.at < day.end)).map((day) => day.start);

  if (all.days.length === 0) {
    return <div className="mac-alltime empty"><EmptyState title="No runs yet">Each day is drawn here once a run's first battle is read.</EmptyState></div>;
  }
  const since = all.days[0].start;
  const dayLabel = (at: unknown) => { const day = shown.find((each) => each.start === Number(at)); return day ? `${dayOf(day.start, now)}${now >= day.start && now < day.end ? ', so far' : ''}` : ''; };
  const perDay = sum.spanMs > 0 ? sum.coins / (sum.spanMs / (24 * hourMs)) : null;
  const wasPerDay = was && was.spanMs > 0 ? was.coins / (was.spanMs / (24 * hourMs)) : null;
  return (
    <div className="mac-alltime">
      <header>
        <p className="note">{count(all.battles)} {all.battles === 1 ? 'battle' : 'battles'} in {count(history.length)} {history.length === 1 ? 'run' : 'runs'} since {dateOf(since, now)} · a day's figures are what was earned in it</p>
        <div className="mac-tiers" role="group" aria-label="how far back">
          {ranges.map(([each, label]) => <button key={String(each)} type="button" className={'chip' + (range === each ? ' on' : '')} aria-pressed={range === each} onClick={() => setRange(each)}>{label}</button>)}
        </div>
      </header>

      <div className="stats mac-run-stats" aria-label={`the ${shown.length} days shown, together`}>
        <Stat big tone="coins" label="Coins" value={figure(sum.coins)} sub={<Before value={sum.coins} before={was?.coins ?? null} />} />
        <Stat big tone="coins" label="Coins / day" value={perDay != null ? figure(perDay) : '–'} sub={<Before value={perDay} before={wasPerDay} />} />
        <Stat big tone="cells" label="Cells" value={figure(Math.round(sum.cells))} sub={<Before value={sum.cells} before={was?.cells ?? null} />} />
        <Stat big tone="gems" label="Gems" value={gained(sum.gems)} />
        <Stat big label="Recorded" value={hours(sum.recordedMs)} sub={<span className="beside idle">{sum.spanMs > 0 ? `${Math.round((100 * sum.recordedMs) / sum.spanMs)}% of the time` : ''}{was && was.spanMs > 0 ? ` · ${Math.round((100 * was.recordedMs) / was.spanMs)}% before` : ''}</span>} />
        <Stat big label="Battles ended" value={count(sum.ended)} sub={sum.restarts > 0 ? <span className="beside idle">recording started again {sum.restarts === 1 ? 'once' : `${count(sum.restarts)} times`}</span> : undefined} />
      </div>

      <section className="mac-days" aria-label="the days, one by one">
        <ByDay title="Coins earned" note={'each day' + (capCoins != null ? ' · the tallest are cut short' : '')} rows={rows} now={now}>
          {({ axis, grid }) => (
            <BarChart data={rows} syncId="alltime" margin={{ top: capCoins != null ? 18 : 4, right: 8, bottom: 0, left: 0 }} barCategoryGap="16%">
              {grid}{axis}
              <YAxis width={56} tickFormatter={(value: number) => abbreviated(value)} tick={tick} axisLine={false} tickLine={false} tickCount={4} />
              <Tooltip isAnimationActive={false} cursor={{ fill: 'rgba(255, 255, 255, 0.05)' }} contentStyle={tooltipStyle} labelStyle={{ color: chrome.text2 }} labelFormatter={dayLabel} formatter={(_value, _name, item) => [`${figure((item.payload as { coins: number }).coins)} coins`, '']} separator="" />
              <Bar dataKey="coinsDrawn" isAnimationActive={false} shape={<CutBar of="coins" />}>
                {rows.map((row) => <Cell key={row.start} fill={chrome.coins} fillOpacity={row.today ? 0.55 : 1} />)}
              </Bar>
            </BarChart>
          )}
        </ByDay>
        <ByDay title="Cells earned" note={all.cellsSpread > 0 ? `each day · ${count(all.cellsSpread)} of ${count(all.battles)} battles do not say when theirs were earned: those are spread evenly over the battle` : 'each day' + (capCells != null ? ' · the tallest are cut short' : '')} rows={rows} now={now}>
          {({ axis, grid }) => (
            <BarChart data={rows} syncId="alltime" margin={{ top: capCells != null ? 18 : 4, right: 8, bottom: 0, left: 0 }} barCategoryGap="16%">
              {grid}{axis}
              <YAxis width={56} tickFormatter={(value: number) => abbreviated(value)} tick={tick} axisLine={false} tickLine={false} tickCount={4} />
              <Tooltip isAnimationActive={false} cursor={{ fill: 'rgba(255, 255, 255, 0.05)' }} contentStyle={tooltipStyle} labelStyle={{ color: chrome.text2 }} labelFormatter={dayLabel} formatter={(_value, _name, item) => [`${figure(Math.round((item.payload as { cells: number }).cells))} cells`, '']} separator="" />
              <Bar dataKey="cellsDrawn" isAnimationActive={false} shape={<CutBar of="cells" />}>
                {rows.map((row) => <Cell key={row.start} fill={chrome.cells} fillOpacity={row.today ? 0.55 : 1} />)}
              </Bar>
            </BarChart>
          )}
        </ByDay>
        <ByDay title="Hours recorded" note="of each day's 24" rows={rows} now={now}>
          {({ axis, grid }) => (
            <BarChart data={rows} syncId="alltime" margin={{ top: 4, right: 8, bottom: 0, left: 0 }} barCategoryGap="16%">
              {grid}{axis}
              <YAxis width={56} domain={[0, 24]} ticks={[0, 12, 24]} tickFormatter={(value: number) => `${value}h`} tick={tick} axisLine={false} tickLine={false} />
              <Tooltip isAnimationActive={false} cursor={{ fill: 'rgba(255, 255, 255, 0.05)' }} contentStyle={tooltipStyle} labelStyle={{ color: chrome.text2 }} labelFormatter={dayLabel} formatter={(value) => [`${hours(Number(value) * hourMs)} recorded`, '']} separator="" />
              <Bar dataKey="recorded" isAnimationActive={false} radius={[3, 3, 0, 0]}>
                {rows.map((row) => <Cell key={row.start} fill={chrome.live} fillOpacity={row.today ? 0.55 : 1} />)}
              </Bar>
            </BarChart>
          )}
        </ByDay>
        <ByDay title="Coins per hour of battle" note={'the rate, with the stopped hours left out' + (raised.length > 0 ? ' · a line where something in the account was raised' : '')} rows={rows} now={now} last>
          {({ axis, grid }) => (
            <LineChart data={rows} syncId="alltime" margin={{ top: 6, right: 8, bottom: 0, left: 0 }}>
              {grid}{axis}
              <YAxis width={56} domain={[0, 'auto']} tickFormatter={(value: number) => abbreviated(value)} tick={tick} axisLine={false} tickLine={false} tickCount={4} />
              <Tooltip isAnimationActive={false} cursor={{ stroke: chrome.text3, strokeDasharray: '3 3' }} contentStyle={tooltipStyle} labelStyle={{ color: chrome.text2 }} labelFormatter={dayLabel} formatter={(value) => [`${figure(Number(value))} / hour`, '']} separator="" />
              {raised.map((start) => <ReferenceLine key={start} x={start} stroke={chrome.text3} strokeDasharray="2 4" ifOverflow="hidden" />)}
              <Line dataKey="rate" type="linear" stroke={chrome.coins} strokeWidth={2} dot={{ r: 2.5, fill: chrome.coins }} activeDot={{ r: 4 }} connectNulls={false} isAnimationActive={false} />
            </LineChart>
          )}
        </ByDay>
      </section>

      <WhatChanged changes={changes} days={shown} history={history} now={now} />

      <WhenItRan days={shown} now={now} onPick={onPick} />

      <FarmTiers history={history} now={now} />

      <section className="mac-reached" aria-label="the wave each battle reached">
        <h3 className="mac-section">Waves reached<small>a dot for each battle that fell to an enemy · the line is its tier's best so far · a dot picks its run</small></h3>
        {dots.length === 0 ? <EmptyState compact>No battle fell to an enemy in these days.</EmptyState> : (
          <>
            <ul className="legend">
              {[...reached.keys()].map((tier, index) => <li key={tier}><i style={{ background: colour(tierColours[index % tierColours.length]) }} />Tier {tier}<b>best {count(Math.max(...reached.get(tier)!.map((each) => each.best)))}</b></li>)}
            </ul>
            <div className="mac-reached-plot">
              <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 900, height: 220 }}>
                <ComposedChart margin={{ top: 6, right: 8, bottom: 0, left: 0 }}>
                  <CartesianGrid stroke={chrome.line} vertical={false} />
                  <XAxis
                    dataKey="at" type="number" domain={[shown[0].start, Math.min(now, shown[shown.length - 1].end)]} allowDataOverflow
                    // A tick at a midnight, eight or so across however many days there are.
                    ticks={shown.filter((_, index) => index % Math.max(1, Math.ceil(shown.length / 8)) === 0).map((day) => day.start)}
                    tickFormatter={(at: number) => dateOf(at, now)} tick={tick} stroke={chrome.rule} tickLine={false} allowDuplicatedCategory={false}
                  />
                  <YAxis dataKey="wave" type="number" width={56} domain={['auto', 'auto']} tickFormatter={(value: number) => count(value)} tick={tick} axisLine={false} tickLine={false} tickCount={5} />
                  <ZAxis range={[36, 36]} />
                  <Tooltip
                    isAnimationActive={false} cursor={{ stroke: chrome.text3, strokeDasharray: '3 3' }} contentStyle={tooltipStyle}
                    content={({ active, payload }) => {
                      const dot = active ? (payload?.find((each) => (each.payload as Reached | undefined)?.run)?.payload as Reached | undefined) : undefined;
                      return dot ? <div className="mac-reached-tip" style={tooltipStyle}><b>Tier {dot.tier} · wave {count(dot.wave)}</b><span>{whenOf(dot.at, now)}</span>{dot.wave >= dot.best && <span className="beside good">the tier's best so far</span>}</div> : null;
                    }}
                  />
                  {[...reached.entries()].map(([tier, battles], index) => (
                    <Line key={`best${tier}`} data={battles} dataKey="best" type="stepAfter" stroke={colour(tierColours[index % tierColours.length])} strokeOpacity={0.45} strokeWidth={1.5} dot={false} activeDot={false} isAnimationActive={false} legendType="none" />
                  ))}
                  {[...reached.entries()].map(([tier, battles], index) => (
                    <Scatter key={`dots${tier}`} data={battles} fill={colour(tierColours[index % tierColours.length])} isAnimationActive={false} cursor="pointer" onClick={(dot) => { const run = (dot as unknown as { run?: string; payload?: { run?: string } }).run ?? (dot as unknown as { payload?: { run?: string } }).payload?.run; if (run) onPick(run); }} />
                  ))}
                </ComposedChart>
              </ResponsiveContainer>
            </div>
          </>
        )}
      </section>
    </div>
  );
}
