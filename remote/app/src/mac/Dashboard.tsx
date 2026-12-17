// The terminal dashboard in a window: everything `./capture` draws, from the same frames. The runs
// along the top; how the run stands and what it has earned; down the left, at the window's whole
// height, the run's controls with THIS WAVE and TOTAL ENEMIES; beside them the views, by their
// groups (keys 1 to 7), with a wave's table over them (d), and under those the waves and the logs
// in the dock (Dock.tsx); the footer. Its keys are the terminal's (keys.ts).
//
// Each state of a run has its own screen here, and says what to do next: none running (start
// one), one starting (how far it has got), one in trouble (why, and the log), another run looked
// at (which, and the way back), the agent lost (what is shown is the last that was heard).

import { useEffect, useRef, useState, type Dispatch, type ReactNode, type SetStateAction } from 'react';
import type { DashShow, DashStatus, DashViewFrame, DashViewName, RunSummary } from '@towercollect/protocol';
import { BlockRenderer, hasGraphByWave } from '../blocks/BlockRenderer';
import { Spans } from '../blocks/Spans';
import { Table, rowName } from '../blocks/Table';
import { count, figure, figureRead, gained, speedText } from '../blocks/format';
import { gameCoinsPerHour, keptReport, plain, plainSpans } from '../blocks/plain';
import { Labs, NextMoves } from '../account';
import { Building } from '../Building';
import { stillWaiting, useRemote } from '../remote';
import { Enemies } from '../screens/Live';
import { endBattleQuestion, offered, situation } from '../standing';
import { colour, enemyColour } from '../theme';
import { Chevron, ConfirmButton, EmptyState, Icon, Mark, PauseIcon, PlayIcon, Sheet, Stepper, Switch } from '../ui';
import { whenOf } from './clock';
import { Dock } from './Dock';
import { answered, dashKey, keyName, logAll, logOff, showOf, sliceOf, startUi, viewOf, viewsOf, type DashUi, type LogFilter, type WaveSlice } from './keys';
import type { MacData, MacViewer } from './macRemote';
import { RunsStrip, runOfTab, tabTime } from './RunsStrip';
import { differenceOf, kindWords, tabOf, tournamentBest, usualAt, usualOn, type Kind } from './runs';

const keysHelp: Array<[string, string]> = [
  ['1 – 6', 'A group of views; again for its next view'],
  ['← →, Tab', 'The view before and after (and a view\'s own graphs)'],
  [', .', 'Another enemy, section or row; in a wave\'s table, older and newer waves'],
  ['d', 'Every row of a wave\'s table (Esc closes)'],
  ['drag', 'Across a graph: only those waves, in every graph of the battle (Esc: every wave)'],
  ['[ ]', 'The battle before and after'],
  ['{ }', 'The run before and after'],
  ['Enter', 'Open the battle or run picked'],
  ['r', 'Back to the capture and its battle in hand'],
  ['l', 'The logs: the run\'s, its votes and training, the agent\'s'],
  ['p u', 'Pause, and carry on'],
  ['space e', 'In a replay: pause, and jump to the end'],
  ['⌘1 – ⌘5', 'The screens: Dashboard, Start, History, Agent, Setup'],
  ['⌘+ ⌘− ⌘0', 'Larger and smaller text, and the size it came with'],
  ['?', 'These keys'],
];

/// What the last waves' terse headings mean, said on hover.
const waveHints: Record<string, string> = {
  skip: 'Waves the game or the tool passed over before this one',
  added: 'Enemies this wave added to the total (STATS: Total Enemies)',
  coins: 'Coins as they stood at this wave',
  secs: 'The seconds the wave took',
  rate: 'The spawn rate the wave was read at',
  'read by': 'How WAVE INFO and STATS were read: by glyph (matched against drawings the tool has learned), or by a vote of text-recognition passes',
};

/// Whether a key press is the dashboard's: not typed into a field, and no dialog open.
function forTheDashboard(event: KeyboardEvent): boolean {
  if (event.metaKey || event.ctrlKey || event.altKey) return false;
  const target = event.target instanceof Element ? event.target : null;
  if (target && (target.closest('input, textarea, select, [contenteditable="true"]') || target.closest('[role="dialog"]'))) return false;
  return !document.querySelector('[role="dialog"]');
}

/// How the run stands, without the terminal's keys the tool says with it ("a finished run · { }
/// other runs · [ ] its battles", "another run · r returns", "paused · u carries on"): the window
/// has buttons for those.
export function wordOf(word: string): string {
  const parts = word.split(' · ');
  const kept = parts.filter((part, index) => index === 0 || !/^(\{ \}|\[ \]|r|u) /.test(part.trim()));
  return kept.join(' · ');
}

/// Where the capture has got to, as the tool says it beside another run's standing ("another run
/// · the capture goes on: Tier 1 · Wave 320 · r returns"); null when it says nothing of one.
export function captureGoesOn(word: string): string | null {
  const found = /the capture goes on: (.*?)(?: · r returns.*)?$/.exec(word);
  return found ? found[1] : null;
}

/// A figure of four digits or more with its commas ("Tier 7 · Wave 1,184"), as the rest of the
/// window writes them: the tool's title has none.
export function thousands(text: string): string {
  return text.replace(/\b\d{4,}\b/g, (digits) => Number(digits).toLocaleString('en-US'));
}

/// A name with its first letter a capital: the tool writes some of its views' names for a
/// terminal's status line ("how each wave was read").
export function capital(name: string): string {
  return name.charAt(0).toUpperCase() + name.slice(1);
}

/// What is wrong with the capture, in a sentence; null when nothing is.
function troubleOf(status: DashStatus, failing: boolean): { tone: 'warn' | 'bad'; text: string } | null {
  if (failing) return { tone: 'bad', text: 'Text recognition is failing. The capture reads by glyph meanwhile, and starts itself again if it does not come back.' };
  if (status.quiet >= 2) return { tone: 'bad', text: 'The capture has stalled: no new wave is being read from the game.' };
  if (status.quiet === 1) return { tone: 'warn', text: 'No new wave has been read for a while.' };
  return null;
}

/// How the run shown stands, with what the capture has earned beside it. The figures are the
/// capture's own, so they are left out while another run or battle is looked at: then the bar says
/// which run it is, that it is not the capture, and the way back.
function StatusBar({ data, viewer, history, onSeeLog, now }: { data: MacData; viewer: MacViewer; history: RunSummary[]; onSeeLog: () => void; now: number }) {
  const { data: remote } = useRemote();
  const status = data.frames.status;
  if (!status) return null;
  const away = status.scope !== '';
  const run = away ? null : situation(remote).status;
  const live = (status.runs ?? []).some((each) => each.live);
  const trouble = away ? null : troubleOf(status, !!run?.recogniserFailing);
  // A capture on its way, with the last one's frames still on the screen: the tool's word for
  // those ("stopped", "a finished run") is not how this one stands, and is not said of it.
  const starting = !away && data.agent?.capture === 'starting';
  const tone = starting ? 'info' : trouble?.tone ?? (away ? 'info' : status.tone || '');
  const wordTone = starting ? 'accent' : trouble?.tone ?? status.tone;
  // Coins an hour, beside the title, is the game's own where it has been read (over the whole
  // battle, as the Battle stats and the History have it). The tool's is of what it has seen earned
  // since the capture began: said among the facts, as that, when the two are not one figure.
  const gameRate = run ? gameCoinsPerHour(data.frames.panels?.totals.report) : null;
  const perHour = gameRate != null ? figureRead(gameRate) : run?.coinsPerHour ?? null;
  const facts = (status.facts ?? []).map(plain).filter((fact) => fact !== '' && !(run?.coinsPerHour != null && gameRate == null && /\bcoins\/h$/.test(fact.trim())))
    .map((fact) => (gameRate != null && /\bcoins\/h$/.test(fact.trim()) ? `${fact.trim()} since the capture began` : fact));
  // The run looked at, by its tab among the runs.
  const tab = (status.runs ?? []).find((each) => each.shown);
  const known = tab ? runOfTab(tab, history) : null;
  const at = known?.started ?? (tab ? tabTime(tab.name, now) : null);
  const goesOn = captureGoesOn(status.word);
  // Coins an hour is set beside what battles like this one had come to at the same wave: the same
  // tier, the same kind (a Dissonant run beside those without the same tab) and the same card
  // preset. Where none has been at this wave, nothing is said beside it.
  const kind: Kind = run?.tournament ? { kind: 'tournament', league: run.league ?? null } : run?.dissonant ? { kind: 'dissonant', tab: tabOf(run.dissonant) } : { kind: 'battle' };
  const usual = run?.tier != null ? usualOn(history, run.tier, { kind }) : null;
  // (The game's rate is of the wave its Battle Report was read at, which the line says.)
  const saidAt = gameRate != null ? figureRead(/\bat wave ([\d,]+)/.exec(data.frames.panels?.totals.report ?? '')?.[1]) : null;
  const wave = saidAt ?? run?.wave ?? null;
  const usualHere = run ? usualAt(history, { tier: run.tier, kind, cardPreset: run.cardPreset, wave }) : null;
  const beside = differenceOf(perHour, usualHere?.perHour, true);
  const like = (many: boolean) => `${kindWords(kind, run?.tier ?? null, 'plain')} ${many ? 'battles' : 'battle'} with the ${run?.cardPreset ?? ''} cards`;
  // What there is to beat: the best wave of its kind on the tier, or a tournament's best wave and rank.
  const best = run?.tournament ? tournamentBest(history.filter((each) => !each.live), remote.catalog?.tournament) : null;
  const toBeat = run?.tournament
    ? [best?.wave ? `best wave ${count(best.wave.wave)}` : null, best?.rank ? `best rank ${count(best.rank.rank)}${best.rank.league ? ` in ${best.rank.league}` : ''}` : null].filter(Boolean).join(' · ')
    : usual && usual.bestWave > 0 ? `best wave on ${kindWords(kind, run?.tier ?? null, 'plain')} ${count(usual.bestWave)}` : '';
  if (toBeat !== '') facts.push(toBeat);
  return (
    <div className={'mac-statusbar ' + tone + (away ? ' away' : '')}>
      {away && (
        <p className="mac-away" role="status">
          <Icon name="back" />
          <span>
            Viewing <b>{at != null ? whenOf(at, now) : tab?.name ?? 'another run'}</b>, not the live capture
            {goesOn && <small> · the capture goes on: {goesOn}</small>}
          </span>
          <button type="button" className="button small solid" aria-keyshortcuts="r" onClick={() => viewer.step('home')}>{live ? 'Back to the capture' : 'Back to the latest run'}<kbd aria-hidden="true">r</kbd></button>
        </p>
      )}
      <div className="mac-standing">
        <b className="title">{thousands(status.title)}</b>
        <span className="word" aria-live="polite" style={{ color: colour(wordTone) }}><i className="dot" style={{ background: colour(wordTone) }} />{starting ? 'a capture is starting' : wordOf(status.word).replace(/ · the capture goes on: .*$/, '')}</span>
      </div>
      {(run || facts.length > 0) && (
        <div className={'mac-earned' + (run ? '' : ' bare')}>
          {run && (
            <dl className="mac-kpis" aria-label="what the run has earned">
              <div className="coins"><dt>{run.coinsEarnedText ? 'Coins earned' : 'Coins'}</dt><dd>{run.coinsEarnedText ?? run.coinsText ?? '–'}</dd></div>
              <div className="coins">
                <dt title={[
                  gameRate != null ? 'The game\'s own figure, over the whole battle (Battle Report: Coins Per Hour)' : null,
                  !usualHere && wave != null ? (run.cardPreset ? `No other ${like(false)} has been at wave ${count(wave)} yet: there is nothing to set it beside` : 'The card preset in use is not known: there is nothing to set it beside') : null,
                ].filter(Boolean).join('. ') || undefined}>Coins / hour</dt><dd>{gameRate ?? (run.coinsPerHour != null ? figure(run.coinsPerHour) : '–')}</dd>
                {beside && usualHere && wave != null && (
                  <dd className={'beside ' + beside.tone} title={usualHere.battles > 1 ? `The middle one of the last ${usualHere.battles} ${like(true)} had earned ${figure(usualHere.perHour)} an hour by wave ${count(wave)}` : `1 ${like(false)} had earned ${figure(usualHere.perHour)} an hour by wave ${count(wave)}`}>
                    {beside.text} vs {run.cardPreset} at this wave
                  </dd>
                )}
              </div>
              <div><dt>Cells</dt><dd>{run.cellsEarned != null ? figure(run.cellsEarned) : '–'}</dd></div>
              <div className="gems"><dt>Gems</dt><dd>{run.gemsGained != null ? gained(run.gemsGained) : '–'}</dd></div>
            </dl>
          )}
          {facts.length > 0 && <p className="facts">{facts.map((fact) => <span key={fact}>{fact}</span>)}</p>}
        </div>
      )}
      {trouble && (
        <div className={'mac-trouble ' + trouble.tone} role="alert">
          <Icon name="alert" />
          <span>{trouble.text}</span>
          <button type="button" className="button small" onClick={onSeeLog}><Icon name="log" />See the log</button>
        </div>
      )}
    </div>
  );
}

/// The capture's controls. They are the capture's whatever run is looked at, and say so then. A
/// control whose command has yet to be answered waits where it was pressed.
function Controls({ away, stale, onStart }: { away: boolean; stale: boolean; onStart?: () => void }) {
  const { data, actions } = useRemote();
  const now = situation(data);
  const { status, phase, driving } = now;
  const may = offered(now);
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  useEffect(() => { if (status?.gameSpeed != null) setSpeed(status.gameSpeed); }, [status?.gameSpeed]);
  const waiting = (type: string) => data.commands.some((command) => command.type === type && stillWaiting(command));
  // With the agent lost nothing is known of the capture: it is not said to have stopped.
  if (stale) {
    return (
      <section className="card mac-controls idle" aria-label="the run's controls">
        <h3>The agent is not reached</h3>
        <p className="note">The run's controls are back as soon as it answers. A capture that was running goes on meanwhile.</p>
      </section>
    );
  }
  if (!status) {
    const starting = phase === 'starting';
    return (
      <section className="card mac-controls idle" aria-label="the run's controls">
        <h3>{starting ? 'A capture is starting' : 'No capture running'}</h3>
        {starting && data.agent?.buildingSince != null ? <Building since={data.agent.buildingSince} small />
          : <p className="note">{starting ? 'Waiting for the tool to say where the game is.' : data.agent?.lastExit ?? 'Start a run, or record the battle the game is already in.'}</p>}
        {!starting && onStart && <button type="button" className="button solid wide" disabled={stale} onClick={onStart}><PlayIcon />Start a run</button>}
      </section>
    );
  }
  const changed = status.gameSpeed != null && speed !== status.gameSpeed;
  const where = status.tier != null ? `Tier ${status.tier}${status.wave != null ? ` · Wave ${status.wave.toLocaleString('en-US')}` : ''}` : null;
  return (
    <section className={'card mac-controls' + (away ? ' away' : '')} aria-label="the run's controls">
      {away && <h3 className="mac-controls-of"><i className="dot live" />Live capture{where && <small>{where}</small>}</h3>}
      <div className="mac-control-row">
        <span className="label">Game speed{changed && <small> now {speedText(status.gameSpeed!)}</small>}</span>
        {changed && <button type="button" className={'button small solid' + (waiting('setSpeed') ? ' busy' : '')} disabled={!driving || stale || waiting('setSpeed')} onClick={() => actions.send('setSpeed', { speed })}>{waiting('setSpeed') ? 'Setting…' : 'Set'}</button>}
        <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
      </div>
      <div className="mac-control-pair">
        <label className={waiting('setAutoRestart') ? 'busy' : ''} title="Start the same battle again each time one ends">
          <span>Auto-restart</span>
          <Switch label="auto-restart" on={!!status.autoRestart} disabled={!may.autoRestart || stale || waiting('setAutoRestart')} onChange={(on) => actions.send('setAutoRestart', { on })} />
        </label>
        {status.collect != null && (
          <label className={waiting('setCollection') ? 'busy' : ''} title={status.collectWhy ?? (status.collect === 'lean' ? 'Lean now: a full film every so many waves' : 'Every wave is filmed')}>
            <span>Every wave{status.collect === 'lean' && <small> lean</small>}</span>
            <Switch label="every wave" on={(status.collectAsked ?? status.collect) === 'full'} disabled={!may.collection || stale || waiting('setCollection')} onChange={(on) => actions.send('setCollection', { name: on ? 'full' : 'auto' })} />
          </label>
        )}
      </div>
      {status.collectWhy && <p className="note">{status.collectWhy}</p>}
      {!driving && <p className="note">Watching only: the tool is not driving the game.</p>}
      <div className="mac-actions">
        {phase === 'paused'
          ? <button type="button" className={'button go' + (waiting('resume') ? ' busy' : '')} disabled={stale || waiting('resume')} aria-busy={waiting('resume') || undefined} aria-keyshortcuts="u" onClick={() => actions.send('resume')}><PlayIcon />{waiting('resume') ? 'Resuming…' : 'Resume'}<kbd aria-hidden="true">u</kbd></button>
          : <button type="button" className={'button' + (waiting('pause') ? ' busy' : '')} disabled={phase !== 'running' || stale || waiting('pause')} aria-busy={waiting('pause') || undefined} aria-keyshortcuts="p" onClick={() => actions.send('pause')}><PauseIcon />{waiting('pause') ? 'Pausing…' : 'Pause'}<kbd aria-hidden="true">p</kbd></button>}
        <ConfirmButton
          label="End battle" className="quiet warn" tone="warn" disabled={!may.endBattle || stale} busy={waiting('endBattle')}
          title={may.endBattleWhy ?? 'End the battle now?'} question={endBattleQuestion} confirm="End the battle"
          onConfirm={() => actions.send('endBattle')}
        />
        <ConfirmButton
          label="Stop tool" className="quiet bad" tone="bad" disabled={stale} busy={waiting('stopTool')}
          title="Stop the tool?" question="The capture writes what it has read and ends. The game is left as it is, and nothing more is recorded." confirm="Stop the tool"
          onConfirm={() => actions.send('stopTool')}
        />
      </div>
    </section>
  );
}

/// The wave in hand, in the side column's width: the chances; the short facts two to a row; the
/// run's own lines, each under its name; and the tool's notes.
function ThisWave({ panels, live }: {
  panels: NonNullable<MacData['frames']['panels']>;
  /// The capture is running and this is its wave: otherwise it is the last wave that was read,
  /// and what was due next is no longer.
  live: boolean;
}) {
  const wave = panels.thisWave;
  const pairs: Array<[string, ReactNode, string?]> = [];
  if (wave.elites) pairs.push(['Elites', <span style={{ color: colour('elite') }}>{wave.elites}</span>]);
  if (wave.fleets) pairs.push(['Fleets', <span style={{ color: colour('fleet') }}>{wave.fleets}</span>]);
  pairs.push(['Speed', wave.speed, wave.speedLit ? 'lit' : '']);
  pairs.push(['Spawn rate', wave.rate, wave.rateLit ? 'lit' : '']);
  pairs.push(['Skips', wave.skips]);
  if (wave.active) pairs.push(['Active', wave.active]);
  const lines = (wave.lines ?? []).map((line) => ({ label: capital(line.label), said: plainSpans(line.facts) })).filter((line) => line.said.length > 0 && (live || line.label !== 'Next'));
  const notes = (panels.notes ?? []).map(plain).filter((note) => note !== '');
  return (
    <section className="card mac-wave">
      <header><h3>{live ? 'This wave' : 'The last wave read'}</h3>{panels.modeNote && <span className="aside" title={panels.modeNote}>{panels.modeNote}</span>}</header>
      {(wave.chances ?? []).length > 0 && (
        <div className="chances">
          {wave.chances.map((chance) => (
            <span key={chance.name} className={(chance.lit ? 'lit ' : '') + (chance.zero ? 'zero' : '')}>
              <em><i className="dot" style={{ background: enemyColour(chance.name) }} />{chance.name}</em>{chance.text}
            </span>
          ))}
        </div>
      )}
      <dl className="mac-pairs">
        {pairs.map(([label, value, lit]) => <div key={label}><dt>{label}</dt><dd className={lit || undefined}>{value}</dd></div>)}
      </dl>
      {lines.length > 0 && (
        <dl className="mac-lines">
          {lines.map((line) => (
            <div key={line.label}><dt>{line.label}</dt><dd>{line.said.map((fact, at) => <span key={at}>{at > 0 && <span className="fact-gap"> · </span>}<Spans spans={[fact]} /></span>)}</dd></div>
          ))}
        </dl>
      )}
      {notes.length > 0 && (
        <details className="mac-notes">
          <summary>{notes.length === 1 ? '1 note from the tool' : `${notes.length} notes from the tool`}</summary>
          {notes.map((note, index) => <p key={index} className="note">{note}</p>)}
        </details>
      )}
    </section>
  );
}

/// The range of waves the graphs are cut to, in the view's bar: its two ends, each a field to
/// type a wave into (Enter or leaving the field takes it), and a button for every wave. On a view
/// that is not drawn by the wave it is dimmed, and says so: the range waits for the views that are.
function SliceTools({ slice, onSlice, applies }: { slice: WaveSlice; onSlice: (slice: WaveSlice | null) => void; applies: boolean }) {
  const [typed, setTyped] = useState<{ from: string; to: string } | null>(null);
  const from = typed?.from ?? String(slice.from), to = typed?.to ?? String(slice.to);
  const take = () => {
    if (!typed) return;
    setTyped(null);
    const next = sliceOf(Number(typed.from), Number(typed.to));
    if (next && (next.from !== slice.from || next.to !== slice.to)) onSlice(next);
  };
  const field = (which: 'from' | 'to', label: string) => (
    <input
      type="text" inputMode="numeric" aria-label={label} value={which === 'from' ? from : to} size={5}
      onChange={(event) => setTyped({ from, to, [which]: event.target.value.replace(/[^0-9]/g, '') })}
      onBlur={take}
      onKeyDown={(event) => {
        if (event.key === 'Enter') { event.preventDefault(); take(); }
        if (event.key === 'Escape') { event.preventDefault(); setTyped(null); (event.target as HTMLElement).blur(); }
      }}
    />
  );
  return (
    <span className={'mac-slice' + (applies ? '' : ' idle')} role="group" aria-label="the waves the graphs show" title={applies ? undefined : 'This view is of the whole battle: the range is for the graphs by wave'}>
      <span>Waves</span>
      {field('from', 'the first wave shown')}
      <span aria-hidden="true">–</span>
      {field('to', 'the last wave shown')}
      <button type="button" onClick={() => onSlice(null)} title="Every wave of the battle  Esc">All waves</button>
    </span>
  );
}

/// What , and . step through in a view, in a word.
const stepNouns: Record<string, string> = { type: 'Enemy', section: 'Section', pick: 'Row' };
/// How long the view before is left showing, dimmed, while the one asked for is on its way.
const staleMs = 1000;

function ViewArea({ data, ui, setUi, viewer, current, shown }: {
  data: MacData; ui: DashUi; setUi: (ui: DashUi) => void; viewer: MacViewer; current: DashViewName | undefined; shown: DashShow;
}) {
  const { hello, view, status } = data.frames;
  const groups = hello?.groups ?? [];
  const at = groups.findIndex((group) => (group.views ?? []).some((each) => each.id === shown.view));
  const inner = current && current.inner > 1 ? (current.innerNames?.length ? current.innerNames : hello?.captureNames ?? []).slice(0, current.inner) : [];
  const answer = view && view.show.view === shown.view ? view : null;
  // The view before stays, dimmed, for a moment while the one asked for is on its way: a change
  // of view does not pass through an empty stage.
  const last = useRef<DashViewFrame | null>(null);
  const [, tick] = useState(0);
  const since = useRef(0);
  if (answer) {
    last.current = answer;
    since.current = 0;
  } else if (since.current === 0 && last.current) since.current = Date.now();
  const waiting = !answer && last.current != null && Date.now() - since.current < staleMs;
  useEffect(() => {
    if (!waiting) return;
    const timer = setTimeout(() => tick((times) => times + 1), staleMs);
    return () => clearTimeout(timer);
  }, [waiting, shown.view]);
  const frame = answer ?? (waiting ? last.current : null);

  const picking = current?.steps === 'pick' && answer ? { picked: ui.pick, onPick: (row: number) => setUi({ ...ui, pick: row }) } : undefined;
  const firstTable = answer?.blocks.find((block) => block.table)?.table ?? answer?.blocks.flatMap((block) => block.children ?? []).find((block) => block.table)?.table;
  const noun = current?.steps ? stepNouns[current.steps] : undefined;
  const step = (by: number) => {
    if (current?.steps === 'type') setUi({ ...ui, infoType: ui.infoType + by });
    else if (current?.steps === 'section') setUi({ ...ui, trendSection: Math.max(0, ui.trendSection + by) });
    else if (current?.steps === 'pick') setUi({ ...ui, pick: Math.max(0, ui.pick + by) });
  };
  const views = groups[at]?.views ?? [];
  const sole = frame != null && frame.blocks.length === 1 && frame.blocks[0].k === 'chart';
  // A range of waves, dragged on a graph or typed: the graphs by wave are cut to it, whichever view they are in.
  const setSlice = (slice: WaveSlice | null) => setUi({ ...ui, slice });
  const slicing = { range: ui.slice, onSlice: setSlice };
  // A view that is words alone (a run that kept none of what it draws) is said in the middle of
  // the stage, as any empty place is.
  const words = frame != null && frame.blocks.length > 0 && frame.blocks.every((block) => block.k === 'text')
    ? frame.blocks.map((block) => plainSpans(block.spans).map((span) => span.t).join('')).filter((text) => text.trim() !== '') : null;
  return (
    <section className="mac-views" aria-label="views">
      <nav className="mac-groups" aria-label="groups of views">
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === at ? 'on' : ''} aria-current={index === at ? 'true' : undefined} aria-keyshortcuts={String(index + 1)} onClick={() => setUi({ ...ui, chosen: group.views[0]?.id ?? ui.chosen, capture: 0, detail: -1 })}>
            <kbd aria-hidden="true">{index + 1}</kbd>{capital(group.long)}
          </button>
        ))}
      </nav>
      <div className="mac-view-bar">
        <div className="mac-view-which">
          {views.length > 1 && (
            <nav className="mac-viewtabs" aria-label="views of the group">
              {views.map((each) => (
                <button key={each.id} type="button" className={each.id === shown.view ? 'on' : ''} aria-current={each.id === shown.view ? 'true' : undefined} onClick={() => setUi({ ...ui, chosen: each.id, capture: 0, detail: -1 })}>{capital(each.long)}</button>
              ))}
            </nav>
          )}
          {views.length <= 1 && inner.length === 0 && <span className="mac-view-name">{capital(current?.long ?? '')}</span>}
          {inner.length > 0 && (
            <nav className="mac-viewtabs mac-inner" aria-label="graphs of this view">
              {inner.map((label, index) => (
                <button key={label} type="button" className={index === ui.capture ? 'on' : ''} aria-current={index === ui.capture ? 'true' : undefined} onClick={() => setUi({ ...ui, capture: index })}>{capital(label)}</button>
              ))}
            </nav>
          )}
        </div>
        <div className="mac-view-tools">
          {ui.slice && <SliceTools key={`${ui.slice.from}-${ui.slice.to}`} slice={ui.slice} onSlice={setSlice} applies={hasGraphByWave(frame?.blocks)} />}
          {noun && (current?.steps !== 'pick' || firstTable) && (
            <span className="mac-stepper" role="group" aria-label={`another ${noun.toLowerCase()}`}>
              <button type="button" onClick={() => step(-1)} aria-label={`the ${noun.toLowerCase()} before`} title={`The ${noun.toLowerCase()} before  ,`}><Chevron back /></button>
              <span>{noun}</span>
              <button type="button" onClick={() => step(1)} aria-label={`the ${noun.toLowerCase()} after`} title={`The ${noun.toLowerCase()} after  .`}><Chevron /></button>
            </span>
          )}
          {current?.steps === 'pick' && firstTable && (
            <button type="button" className="button small solid" onClick={() => viewer.step('open', { ...shown, seq: 0 })}>
              Open {rowName(firstTable, ui.pick, 'battle') ?? rowName(firstTable, ui.pick, 'run') ?? `row ${ui.pick + 1}`}<kbd aria-hidden="true">↵</kbd>
            </button>
          )}
          <span className="mac-stepper" role="group" aria-label="another battle">
            <button type="button" onClick={() => viewer.step('battleBefore')} aria-label="the battle before" title="The battle before  ["><Chevron back /></button>
            <span>Battle</span>
            <button type="button" onClick={() => viewer.step('battleAfter')} aria-label="the battle after" title="The battle after  ]"><Chevron /></button>
          </span>
          {status?.hasWaves && (
            <button type="button" className={'button small' + (ui.detail >= 0 ? ' pressed' : '')} aria-pressed={ui.detail >= 0} aria-keyshortcuts="d" onClick={() => setUi({ ...ui, detail: ui.detail >= 0 ? -1 : 0 })} title="Every row of one wave's table">
              Wave table<kbd aria-hidden="true">d</kbd>
            </button>
          )}
        </div>
      </div>
      <div className="mac-view-stage">
        <div className={'mac-view-body' + (sole ? ' sole' : '') + (waiting ? ' waiting' : '')} aria-busy={waiting || undefined}>
          {frame && words && words.length > 2 ? (
            // Several lines of facts are read as a list, each under its name, not as one run of words.
            <div className="mac-words">
              <h3>{capital(inner[shown.capture] ?? current?.long ?? '')}</h3>
              <dl>
                {words.map((line, index) => {
                  const named = /^([^:·]{3,40}): (.+)$/.exec(line);
                  return <div key={index}>{named ? <><dt>{capital(named[1])}</dt><dd>{capital(named[2])}</dd></> : <dd className="whole">{capital(line)}</dd>}</div>;
                })}
              </dl>
            </div>
          ) : frame && words ? <EmptyState title={capital(inner[shown.capture] ?? current?.long ?? 'Nothing here')}>{words.map(capital).join(' ')}</EmptyState>
            : frame ? <BlockRenderer blocks={frame.blocks} picking={picking} slicing={slicing} />
            : <EmptyState asking={data.link.up}>{data.link.up ? 'Asking the tool for this view…' : 'The agent is not reached.'}</EmptyState>}
        </div>
        {ui.detail >= 0 && (
          <div className="mac-detail" role="region" aria-label="a wave's table">
            <header>
              <b>{data.frames.detail ? <Spans spans={data.frames.detail.head} /> : 'A wave\'s table'}</b>
              <span className="grow" />
              <span className="mac-stepper" role="group" aria-label="another wave">
                <button type="button" onClick={() => setUi({ ...ui, detail: ui.detail + 1 })} aria-label="an older wave" title="An older wave  ,"><Chevron back /></button>
                <span>Wave</span>
                <button type="button" disabled={ui.detail === 0} onClick={() => setUi({ ...ui, detail: Math.max(0, ui.detail - 1) })} aria-label="a newer wave" title="A newer wave  ."><Chevron /></button>
              </span>
              <button type="button" className="button small" onClick={() => setUi({ ...ui, detail: -1 })}>Close<kbd aria-hidden="true">esc</kbd></button>
            </header>
            {data.frames.detail ? <Table table={data.frames.detail.table} /> : <EmptyState asking>Asking for the wave's rows…</EmptyState>}
          </div>
        )}
      </div>
    </section>
  );
}

/// The terminal's status line, its parts apart and each saying on hover what it counts.
function Footer({ data, onKeys }: { data: MacData; onKeys: () => void }) {
  const footer = data.frames.status?.footer;
  const tidy = (part: string | undefined) => (part ? plain(part).replace(/^[\s·]+|[\s·]+$/g, '') : '');
  const parts: Array<{ key: string; hint: string; text: ReactNode }> = [];
  if (footer) {
    parts.push({ key: 'count', hint: 'Readings of a wave, or of STATS, that could not be completed', text: <Spans spans={[footer.count]} /> });
    if (tidy(footer.head)) parts.push({ key: 'head', hint: 'The battle shown, and the waves read in it', text: tidy(footer.head) });
    if (tidy(footer.readers)) parts.push({ key: 'readers', hint: 'How the readings were made: by glyph (matched against drawings the tool has learned), or settled by a vote of text-recognition passes', text: tidy(footer.readers) });
    if (footer.learned) parts.push({ key: 'learned', hint: 'Drawings the glyph matcher has learned in this run', text: <Spans spans={[footer.learned]} /> });
    if (tidy(footer.disputed)) parts.push({ key: 'disputed', hint: 'Votes that contradicted a drawing the matcher has', text: tidy(footer.disputed) });
    if (tidy(footer.waiting)) parts.push({ key: 'waiting', hint: 'Drawings waiting to be named the same a second time before they are kept', text: tidy(footer.waiting) });
    if (tidy(footer.gems)) parts.push({ key: 'gems', hint: 'Gems gained in this run, and how many there are now', text: tidy(footer.gems) });
  }
  return (
    <footer className="mac-footer">
      <p className="mac-footer-parts">{parts.map((part) => <span key={part.key} title={part.hint}>{part.text}</span>)}</p>
      <button type="button" className="text-button" onClick={onKeys}>Keys<kbd aria-hidden="true">?</kbd></button>
    </footer>
  );
}

/// A capture on its way: how far it has got, a step to a line, and what the agent last said.
function Starting({ data }: { data: MacData }) {
  const steps: Array<[string, boolean]> = [
    ['The agent is up', data.link.up && data.agent != null],
    ['The capture tool is built', data.agent != null && data.agent.buildingSince == null],
    ['The capture tool is started', data.agent?.tool != null],
    ['The game is found', data.frames.hello != null],
    ['The first wave is read', data.frames.status?.wave != null],
  ];
  const doing = steps.findIndex(([, done]) => !done);
  const said = data.agentLog.at(-1);
  return (
    <div className="mac-gate mac-starting">
      <Mark className="waiting" />
      <h2>A capture is starting</h2>
      <ol className="mac-steps" aria-label="how far it has got">
        {steps.map(([label], index) => (
          <li key={label} className={index < doing || doing < 0 ? 'done' : index === doing ? 'doing' : ''}>
            <i aria-hidden="true">{(index < doing || doing < 0) && <Icon name="check" />}</i>{label}
          </li>
        ))}
      </ol>
      {data.agent?.buildingSince != null && <Building since={data.agent.buildingSince} />}
      {said && <p className="mac-said" title="The agent's latest line">{said.text}</p>}
    </div>
  );
}

export function Dashboard({ data, viewer, onStart, onHistory, state, stale = false, keysAsked = 0, keysShown: shownElsewhere }: {
  data: MacData; viewer: MacViewer; onStart?: () => void; onHistory?: () => void;
  /// What the keys have chosen, where the window keeps it (MacApp); else the dashboard's own.
  state?: [DashUi, Dispatch<SetStateAction<DashUi>>];
  /// The agent is not reached: what is shown is the last that was heard, and nothing can be asked.
  stale?: boolean;
  /// When it changes: the keys are shown (the menu bar's Help asks for them).
  keysAsked?: number;
  /// The last of those askings that was answered. The window's, as the count is: a dashboard drawn anew
  /// with one not answered yet (Help > Keys, from another screen) shows them.
  keysShown?: { current: number };
}) {
  const { actions, data: remote } = useRemote();
  const { history } = remote;
  const { hello, status, panels } = data.frames;
  const own = useState<DashUi>(startUi);
  const [ui, setUi] = state ?? own;
  const [help, setHelp] = useState(false);
  const [reveal, setReveal] = useState(0);
  const ownShown = useRef(keysAsked);
  const keysShown = shownElsewhere ?? ownShown;
  useEffect(() => {
    if (keysAsked === keysShown.current) return;
    keysShown.current = keysAsked;
    setHelp(true);
  }, [keysAsked, keysShown]);
  const seq = useRef(0);
  const asked = useRef('');

  const shown = showOf(ui, status);
  const views = viewsOf(hello);
  const current = views.find((each) => each.id === viewOf(ui, status));

  // A view kept from another opening that this tool does not have is let go: its first is shown.
  useEffect(() => {
    if (hello && ui.chosen != null && !views.some((each) => each.id === ui.chosen)) setUi((before) => ({ ...before, chosen: null, capture: 0 }));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hello, ui.chosen]);

  // Asks the tool for the view shown, when it changes, and again for each new hello (another run or
  // battle shown, or the tool come back).
  useEffect(() => { asked.current = ''; }, [hello]);
  // A range of waves is of the battle it was made in: with another battle or run shown, or the
  // next battle begun (its waves start again from the first), it is let go.
  const scopeShown = status?.scope ?? '', waveShown = status?.wave ?? null;
  const shownBefore = useRef({ scope: scopeShown, wave: waveShown });
  useEffect(() => {
    const was = shownBefore.current;
    shownBefore.current = { scope: scopeShown, wave: waveShown };
    if (was.scope === scopeShown && !(was.wave != null && waveShown != null && waveShown < was.wave)) return;
    setUi((before) => (before.slice ? { ...before, slice: null } : before));
  }, [scopeShown, waveShown, setUi]);
  useEffect(() => {
    if (!hello || !data.link.up) return;
    const key = JSON.stringify(shown);
    if (key === asked.current) return;
    asked.current = key;
    seq.current += 1;
    viewer.show({ ...shown, seq: seq.current });
  });
  // What the tool put right in its answer to the newest asking is taken, and not asked for again.
  useEffect(() => {
    if (!data.frames.view) return;
    const next = answered(ui, data.frames.view.show, seq.current);
    if (next === ui) return;
    asked.current = JSON.stringify(showOf(next, status));
    setUi(next);
    // (Only a new answer is taken.)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [data.frames.view]);

  // The terminal's keys.
  const latest = useRef({ ui, hello, status, shown, help, stale });
  latest.current = { ui, hello, status, shown, help, stale };
  useEffect(() => {
    const pressed = (event: KeyboardEvent) => {
      // Any key puts the keys away, as in the terminal.
      if (latest.current.help) {
        setHelp(false);
        event.preventDefault();
        return;
      }
      if (!forTheDashboard(event)) return;
      const key = keyName(event.key);
      const { ui: before, hello: saidHello, status: saidStatus } = latest.current;
      if (key === '?') {
        setHelp((open) => !open);
        event.preventDefault();
        return;
      }
      const outcome = dashKey(key, { ...before, help: false }, saidHello, saidStatus);
      if (['tab', 'space', 'left', 'right', 'enter'].includes(key)) event.preventDefault();
      setUi(outcome.ui);
      // With the agent lost there is nobody to ask.
      if (latest.current.stale) return;
      if (outcome.step) viewer.step(outcome.step, outcome.withShow ? { ...showOf(outcome.ui, saidStatus), seq: seq.current } : undefined);
      if (outcome.command) actions.send(outcome.command);
    };
    window.addEventListener('keydown', pressed);
    return () => window.removeEventListener('keydown', pressed);
  }, [viewer, actions, setUi]);

  // The list of all runs opens on the run that is shown, not on its first row.
  const runs = status?.runs ?? [];
  const shownRun = runs.findIndex((run) => run.shown);
  const listsRuns = current?.steps === 'pick' && /\bruns\b/i.test(current.long);
  useEffect(() => {
    if (!listsRuns || shownRun < 0) return;
    // (The newest is the list's first row.)
    setUi((before) => ({ ...before, pick: runs.length - 1 - shownRun }));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [listsRuns, shownRun]);

  const setLogFilter = (logFilter: LogFilter) => setUi((before) => ({ ...before, logFilter }));
  // "See the log": the run's log, opened at its newest warning.
  const seeLog = () => {
    setLogFilter(logAll);
    setReveal((times) => times + 1);
  };

  // The room the views and the dock share, so the dock can give way in a short window.
  const main = useRef<HTMLDivElement>(null);
  const [room, setRoom] = useState<number | undefined>(undefined);
  const drawn = hello != null && status != null;
  useEffect(() => {
    const box = main.current;
    if (!box || typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(() => setRoom(box.clientHeight));
    watching.observe(box);
    return () => watching.disconnect();
  }, [drawn]);

  // The time, for what is said looking back from now ("Today 15:15", how long a run has gone on).
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 60_000);
    return () => clearInterval(timer);
  }, []);

  // The keys, whatever the dashboard has to show (the menu bar's Help asks for them too).
  const keys = (
    <Sheet open={help} onClose={() => setHelp(false)} label="the keys" className="mac-help">
      <h3>Keys</h3>
      <dl>{keysHelp.map(([each, what]) => <div key={each}><dt><kbd>{each}</kbd></dt><dd>{what}</dd></div>)}</dl>
      <button type="button" className="button wide" data-autofocus onClick={() => setHelp(false)}>Close</button>
    </Sheet>
  );

  if (!hello || !status) {
    const starting = data.agent?.capture === 'starting';
    const fresh = !starting && remote.historyLoaded && history.length === 0;
    return (
      <div className={'mac-dashboard idle' + (stale ? ' stale' : '')}>
        {starting ? <Starting data={data} /> : (
          <div className="mac-gate">
            <Mark className={data.link.up ? '' : 'waiting'} />
            <h2>{fresh ? 'Welcome to TowerCollect' : 'No capture running'}</h2>
            {fresh ? (
              <ol className="mac-how">
                <li><b>Set up</b>Let TowerCollect see the game and tap in it: the Setup screen checks each permission.</li>
                <li><b>Start a run</b>Pick a tier and what the run is started with. The tool opens the game and starts the battle.</li>
                <li><b>Leave it running</b>Every wave is read and kept. Close the window whenever you like: the run goes on.</li>
              </ol>
            ) : <p className="note">{remote.agent?.lastExit ?? 'Start a run, or record the battle the game is already in. The runs so far are in the History.'}</p>}
            {onStart && <button type="button" className="button solid" disabled={stale} onClick={onStart}><PlayIcon />Start a run</button>}
          </div>
        )}
        <Dock data={data} logFilter={logOff} onLogFilter={() => {}} />
        {keys}
      </div>
    );
  }

  const away = status.scope !== '';
  return (
    <div className={'mac-dashboard' + (stale ? ' stale' : '')}>
      <RunsStrip runs={runs} history={history} viewer={viewer} onHistory={onHistory} now={now} />
      <StatusBar data={data} viewer={viewer} history={history} onSeeLog={seeLog} now={now} />
      <div className="mac-main" ref={main}>
        <aside className="mac-side">
          <Controls away={away} stale={stale} onStart={onStart} />
          {/* (With no capture the frames are a viewer's, of the run last captured: the agent says which.) */}
          {panels && <ThisWave panels={panels} live={!away && (data.agent == null || data.agent.capture === 'running' || data.agent.capture === 'starting')} />}
          {panels && <Enemies panels={panels} report={keptReport(panels.totals.report, !away && !!situation(remote).status?.coinsEarnedText)} title="Total enemies" />}
          <Labs account={remote.catalog?.account} now={Date.now()} />
          <NextMoves account={remote.catalog?.account} />
        </aside>
        <ViewArea data={data} ui={ui} setUi={setUi} viewer={viewer} current={current} shown={shown} />
        <Dock data={data} logFilter={ui.logFilter} onLogFilter={setLogFilter} room={room} reveal={reveal} waveHints={waveHints} />
      </div>
      <Footer data={data} onKeys={() => setHelp(true)} />
      {keys}
    </div>
  );
}
