// The history as the Mac has room for it: every run in a list on the left, the newest first, and
// the one picked in full on the right. It opens on the run the dashboard is showing (the capture's
// own, or the newest), lit and in sight. A run is not read alone: the runs are drawn side by side
// by what each earned an hour, the list can be kept to one tier, and the run picked says how it
// did beside the others on its tier. The battles are the phone's own (History.tsx).
//
// Beside the runs one by one there is all of them together, by the day (AllTime.tsx): "Runs" and
// "All time" at the top change between the two, and a battle picked there is shown here.

import { useEffect, useMemo, useRef } from 'react';
import { Bar, BarChart, Cell, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import type { RunSummary, TournamentStanding } from '@towercollect/protocol';
import { abbreviated, count, duration, figure, gained } from '../blocks/format';
import { useRemote } from '../remote';
import { Battle, TotalsCard } from '../screens/History';
import { chrome } from '../theme';
import { EmptyState, Pill, Skeleton, Stat } from '../ui';
import { AllTime } from './AllTime';
import { dayOf, whenOf } from './clock';
import { useKept } from './kept';
import type { MacData } from './macRemote';
import { runOfTab } from './RunsStrip';
import { asItStands, bestWaveOf, cellsOf, coinsOf, differenceOf, gemsOf, kindOf, kindWords, lengthOf, perHourOf, tabName, tierOf, tiersIn, tournamentBest, usualOn, type Difference, type Kind } from './runs';

/// The run the dashboard is showing, as the history knows it: by its tab among the runs, else the
/// one being captured.
export function shownRunOf(data: MacData, history: RunSummary[]): string | null {
  const tab = (data.frames.status?.runs ?? []).find((run) => run.shown);
  const known = tab ? runOfTab(tab, history) : null;
  return known?.id ?? (tab?.live || !tab ? history.find((run) => run.live)?.id ?? null : null);
}

function where(run: RunSummary): string {
  const last = run.battles[run.battles.length - 1];
  if (!last) return 'No battle read';
  const one = run.battles.length === 1;
  return [
    kindWords(kindOf(run), last.tier, 'plain'),
    one ? null : `${run.battles.length} battles`,
    `${one ? 'wave' : 'best wave'} ${count(bestWaveOf(run))}`,
  ].filter(Boolean).join(' · ');
}

/// Which of the history's two views is shown.
type Mode = 'runs' | 'all';

/// The two views' names, the one shown lit.
function Modes({ mode, onMode }: { mode: Mode; onMode: (mode: Mode) => void }) {
  return (
    <nav className="mac-viewtabs mac-history-modes" aria-label="the history's views">
      {([['runs', 'Runs'], ['all', 'All time']] as Array<[Mode, string]>).map(([each, label]) => (
        <button key={each} type="button" className={mode === each ? 'on' : ''} aria-current={mode === each ? 'true' : undefined} onClick={() => onMode(each)}>{label}</button>
      ))}
    </nav>
  );
}

/// How many runs the chart draws at the most: the newest of those listed.
const charted = 60;

/// The runs side by side, the oldest first: what each earned an hour of real time. The one picked
/// is lit, and a bar picks its run.
function RunByRun({ runs, picked, onPick, now }: { runs: RunSummary[]; picked: string | null; onPick: (id: string) => void; now: number }) {
  const data = useMemo(() => [...runs].slice(0, charted).reverse().map((run) => ({ id: run.id, perHour: perHourOf(run) ?? 0, started: run.started, tier: tierOf(run), live: run.live })), [runs]);
  // A day is named once along the bottom, under the first of its runs.
  const days = useMemo(() => data.filter((each, index) => index === 0 || dayOf(each.started, now) !== dayOf(data[index - 1].started, now)).map((each) => each.started), [data, now]);
  if (data.filter((each) => each.perHour > 0).length < 2) return null;
  return (
    <figure className="mac-runchart" aria-label={`coins an hour, run by run: ${data.length} runs, the one picked lit`}>
      <figcaption className="mac-section">Run by run<small>coins an hour of real time · a bar picks its run</small></figcaption>
      <div className="mac-runchart-plot">
        <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 600, height: 140 }}>
          <BarChart data={data} margin={{ top: 4, right: 4, bottom: 0, left: 0 }} barCategoryGap="18%">
            <XAxis dataKey="started" tickFormatter={(at: number) => dayOf(at, now)} tick={{ fill: chrome.text2, fontSize: 12 }} stroke={chrome.rule} tickLine={false} ticks={days} interval={0} />
            <YAxis width={48} tickFormatter={(value: number) => abbreviated(value)} tick={{ fill: chrome.text2, fontSize: 12 }} axisLine={false} tickLine={false} tickCount={4} />
            <Tooltip
              isAnimationActive={false} cursor={{ fill: 'rgba(255, 255, 255, 0.05)' }}
              contentStyle={{ background: chrome.surface3, border: `1px solid ${chrome.rule2}`, borderRadius: 10, fontSize: 12 }}
              labelStyle={{ color: chrome.text2 }} labelFormatter={(at) => whenOf(Number(at), now)}
              formatter={(value, _name, item) => [`${figure(Number(value))} / hour`, (item?.payload as { tier?: number | null })?.tier != null ? `Tier ${(item.payload as { tier: number }).tier}` : '']}
            />
            <Bar dataKey="perHour" isAnimationActive={false} radius={[3, 3, 0, 0]} onClick={(entry) => { const id = (entry as unknown as { id?: string; payload?: { id?: string } }).id ?? (entry as unknown as { payload?: { id?: string } }).payload?.id; if (id) onPick(id); }} cursor="pointer">
              {data.map((each) => <Cell key={each.id} fill={each.id === picked ? chrome.coins : each.live ? chrome.live : chrome.bar} />)}
            </Bar>
          </BarChart>
        </ResponsiveContainer>
      </div>
    </figure>
  );
}

/// A figure's difference from what is usual of its kind on its tier, under the figure.
function Beside({ difference, tier, kind, plain }: { difference: Difference | null; tier: number | null; kind: Kind; plain?: boolean }) {
  if (!difference || tier == null) return null;
  return <span className={'beside ' + (plain ? 'idle' : difference.tone)} title={`Beside the middle one of the runs before it on ${kindWords(kind, tier)}`}>{difference.text} vs {kindWords(kind, tier, 'short')}</span>;
}

function RunDetail({ run, shown, onOpen, history, standing, listed, onPick, now }: {
  run: RunSummary; shown: boolean; onOpen: (run: RunSummary) => void; history: RunSummary[]; standing?: TournamentStanding | null; listed: RunSummary[]; onPick: (id: string) => void; now: number;
}) {
  const last = run.battles[run.battles.length - 1];
  const one = run.battles.length === 1;
  const tiers = new Set(run.battles.map((battle) => battle.tier)).size > 1;
  const coins = coinsOf(run), cells = cellsOf(run), gems = gemsOf(run), perHour = perHourOf(run);
  const tier = tierOf(run);
  // What the finished runs on its tier just before it came to. A run still going is not set beside
  // them for what it has earned so far, only for what it earns an hour.
  // They are the others of its kind: a Dissonant run's are those that went without the same tab.
  const kind = kindOf(run);
  const usual = usualOn(history, tier, { kind, except: run.id, before: run.started });
  const whole = !run.live;
  // A tournament is not set beside a tier's runs: it has its rank and its wave, and the best of each.
  const tournament = kind.kind === 'tournament';
  const best = tournament ? tournamentBest(history, standing) : null;
  const rank = last?.rank ?? null, wave = bestWaveOf(run);
  const others = usual && usual.runs > 0 ? `the ${usual.runs === 1 ? '' : `${usual.runs} `}${kind.kind === 'dissonant' ? 'Dissonant ' : ''}${usual.runs === 1 ? 'run' : 'runs'} before it on Tier ${tier}${kind.kind === 'dissonant' && kind.tab ? ` without ${tabName(kind.tab)}` : ''}` : null;
  return (
    <section className="mac-history-detail" aria-label="the run picked">
      <header>
        <div>
          <h2>{whenOf(run.started, now)}{run.live && <Pill tone="good" dot pulse>Live</Pill>}{shown && <Pill tone="info">In the dashboard</Pill>}</h2>
          <p className="note">{where(run)}{run.restarts > 0 ? ` · recording restarted ${run.restarts === 1 ? 'once' : `${run.restarts} times`}` : ''}{others ? ` · beside ${others}` : ''}{best && best.entered > 1 ? ` · one of ${best.entered} tournaments known` : ''}</p>
        </div>
        <button type="button" className="button solid" onClick={() => onOpen(run)}>{shown ? 'Go to the dashboard' : 'Open in the dashboard'}</button>
      </header>
      <div className="stats mac-run-stats">
        {tournament && <Stat big label="Rank" value={rank != null ? count(rank) : '–'} sub={best?.rank ? <span className={'beside ' + (rank != null && rank <= best.rank.rank ? 'good' : 'idle')}>{rank != null && rank <= best.rank.rank ? 'your best' : `best ${count(best.rank.rank)}`}{best.rank.league ? ` in ${best.rank.league}` : ''}</span> : undefined} />}
        {tournament && <Stat big label="Wave" value={wave > 0 ? count(wave) : '–'} sub={best?.wave ? <span className={'beside ' + (wave >= best.wave.wave ? 'good' : 'idle')}>{wave >= best.wave.wave ? 'your best' : `best ${count(best.wave.wave)}`}</span> : undefined} />}
        <Stat big tone="coins" label="Coins" value={coins != null ? figure(coins) : '–'} sub={whole ? <Beside difference={differenceOf(coins, usual?.coins)} tier={tier} kind={kind} /> : undefined} />
        {!tournament && <Stat big tone="coins" label="Coins / hour" value={perHour != null ? figure(perHour) : '–'} sub={<Beside difference={differenceOf(perHour, usual?.perHour)} tier={tier} kind={kind} />} />}
        <Stat big label="Cells" value={cells > 0 ? figure(cells) : last?.cells != null ? '0' : '–'} sub={whole ? <Beside difference={differenceOf(cells, usual?.cells)} tier={tier} kind={kind} /> : undefined} />
        {!tournament && <Stat big tone="gems" label="Gems" value={gained(gems)} />}
        <Stat big label={run.live ? 'Running for' : 'Lasted'} value={duration(lengthOf(run))} sub={whole ? <Beside plain difference={differenceOf(lengthOf(run), usual?.length)} tier={tier} kind={kind} /> : undefined} />
      </div>
      <RunByRun runs={listed} picked={run.id} onPick={onPick} now={now} />
      <h3 className="mac-section">{one ? 'The battle' : `${run.battles.length} battles`}</h3>
      {run.battles.length === 0
        ? <EmptyState compact>No battle of this run was read.</EmptyState>
        : <ul className="runs mac-battles">{[...run.battles].reverse().map((battle) => <Battle key={battle.id} battle={battle} head={!one} tier={tiers} going={run.live && battle === last && battle.endedAt == null} />)}</ul>}
    </section>
  );
}

export function MacHistory({ shown, onOpen, known, now = Date.now() }: {
  shown: string | null; onOpen: (run: RunSummary) => void;
  /// How many runs the dashboard has along its top: a run with no battle read is there, and not here.
  known?: number;
  now?: number;
}) {
  const { data } = useRemote();
  // The run being captured is listed as the capture says it stands now, not as the history last wrote it.
  const history = data.history.map((run) => asItStands(run, data.status, now));
  // The run picked and the tier listed are the window's to keep, like its screen.
  const [picked, setPicked] = useKept<string | null>('history.picked', null, (value) => value === null || typeof value === 'string');
  const [only, setOnly] = useKept<number | null>('history.tier', null, (value) => value === null || typeof value === 'number');
  const [mode, setMode] = useKept<Mode>('history.mode', 'runs', (value) => value === 'runs' || value === 'all');
  const tiers = tiersIn(history);
  const tier = only != null && tiers.includes(only) ? only : null;
  const listed = tier == null ? history : history.filter((run) => tierOf(run) === tier);
  // Opened on the run the dashboard shows, else the newest; a run picked stays picked.
  const at = listed.find((run) => run.id === picked) ?? listed.find((run) => run.id === shown) ?? listed[0] ?? null;
  const list = useRef<HTMLUListElement>(null);
  const first = useRef(true);
  useEffect(() => {
    const row = list.current?.querySelector<HTMLElement>('[aria-current="true"]');
    if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: first.current ? 'center' : 'nearest' });
    if (row) first.current = false;
  }, [at?.id]);
  // The arrows go down and up the list, and the focus goes with them.
  const step = (by: number | 'first' | 'last') => {
    const index = listed.findIndex((run) => run.id === at?.id);
    const next = listed[by === 'first' ? 0 : by === 'last' ? listed.length - 1 : Math.min(listed.length - 1, Math.max(0, index + by))];
    if (!next) return;
    setPicked(next.id);
    requestAnimationFrame(() => list.current?.querySelector<HTMLElement>('[aria-current="true"]')?.focus());
  };
  if (mode === 'all') {
    // Every run, as the history has them (the battle in hand goes on until now, by the capture's own word).
    const going = data.history.some((run) => run.live) && data.status != null && data.status.state !== 'stopped';
    return (
      <div className="mac-history all">
        <div className="mac-history-top"><Modes mode={mode} onMode={setMode} /></div>
        <AllTime
          history={data.history} changes={data.changes} now={now}
          live={going ? { coinsEarned: data.status!.coinsEarned, cellsEarned: data.status!.cellsEarned } : null}
          onPick={(run) => { setPicked(run); setOnly(null); setMode('runs'); }}
        />
      </div>
    );
  }
  return (
    <div className="mac-history">
      <aside className="mac-history-list">
        <Modes mode={mode} onMode={setMode} />
        {data.widget && <TotalsCard widget={data.widget} />}
        {tiers.length > 1 && (
          <div className="mac-tiers" role="group" aria-label="the tier listed">
            <button type="button" className={'chip' + (tier == null ? ' on' : '')} aria-pressed={tier == null} onClick={() => setOnly(null)}>All</button>
            {tiers.map((each) => <button key={each} type="button" className={'chip' + (tier === each ? ' on' : '')} aria-pressed={tier === each} onClick={() => setOnly(each)}>Tier {each}</button>)}
          </div>
        )}
        <h3 className="mac-section">{listed.length === 0 ? 'Runs' : `${listed.length} ${listed.length === 1 ? 'run' : 'runs'}${tier != null ? ` on Tier ${tier}` : ''}`}<small>{tier == null && known != null && known > listed.length ? `${known - listed.length} more had no battle read · ` : ''}newest first</small></h3>
        {!data.historyLoaded && <><Skeleton height={56} /><Skeleton height={56} /><Skeleton height={56} /></>}
        {data.historyLoaded && history.length === 0 && <EmptyState title="No runs yet">A run is listed here as soon as its first battle is read.</EmptyState>}
        <ul className="mac-run-rows" ref={list} aria-label="runs" onKeyDown={(event) => {
          if (event.key === 'ArrowDown') { event.preventDefault(); step(1); }
          if (event.key === 'ArrowUp') { event.preventDefault(); step(-1); }
          if (event.key === 'Home') { event.preventDefault(); step('first'); }
          if (event.key === 'End') { event.preventDefault(); step('last'); }
        }}>
          {listed.map((run) => {
            const coins = coinsOf(run), perHour = perHourOf(run);
            return (
              <li key={run.id}>
                <button
                  type="button" className={'mac-run-row' + (run.id === at?.id ? ' on' : '')} aria-current={run.id === at?.id ? 'true' : undefined} tabIndex={run.id === at?.id ? 0 : -1}
                  onClick={() => setPicked(run.id)} onDoubleClick={() => onOpen(run)} title="Double-click to open it in the dashboard"
                >
                  <b>{whenOf(run.started, now)}{run.live && <Pill tone="good" dot pulse>Live</Pill>}{run.id === shown && !run.live && <Pill tone="info">Shown</Pill>}</b>
                  <span>{where(run)}</span>
                  {coins != null && <strong aria-label={`${figure(coins)} coins`}>{figure(coins)}</strong>}
                  {perHour != null && <em aria-label={`${figure(perHour)} coins an hour`}>{figure(perHour)}/h</em>}
                </button>
              </li>
            );
          })}
        </ul>
      </aside>
      {at
        ? <RunDetail key={at.id} run={at} shown={at.id === shown} onOpen={onOpen} history={history} standing={data.catalog?.tournament} listed={listed} onPick={setPicked} now={now} />
        : <section className="mac-history-detail empty"><EmptyState title="No run picked">Pick a run on the left to see its battles.</EmptyState></section>}
    </div>
  );
}
