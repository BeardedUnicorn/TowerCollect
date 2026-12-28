// The terminal dashboard in a window: everything `./capture` draws, from the same frames, with the app's own
// Overview before it (since 2026-12-21). At the top which run and battle are shown, and how the run stands with
// what it has earned; down the left, at the window's whole height, the run's controls with THIS WAVE and TOTAL
// ENEMIES; beside them the Overview (0) and the views, by their groups (keys 1 to 7), with a wave's table over
// them (d), and under those the last waves and the events (Dock.tsx). The logs open over the views (l). Its keys
// are the terminal's (keys.ts).
//
// Each state of a run has its own screen here, and says what to do next: none running (start
// one), one starting (how far it has got), one in trouble (why, and the log), another run looked
// at (which, and the way back), the agent lost (what is shown is the last that was heard).

import { NextUp, StartAgain } from '../screens/Queue';
import { RunDoes } from '../screens/RunDoes';
import { plansOf } from '../plans';
import { Fragment, useEffect, useRef, useState, type Dispatch, type ReactNode, type SetStateAction } from 'react';
import type { DashShow, DashStatus, DashViewFrame, DashViewName, RunSummary } from '@towercollect/protocol';
import { BlockRenderer, hasGraphByWave } from '../blocks/BlockRenderer';
import { Spans } from '../blocks/Spans';
import { Table, rowName } from '../blocks/Table';
import { count, figure, figureRead, gained, speedText } from '../blocks/format';
import { gameCoinsPerHour, keptReport, modeWords, namedFacts, nothingRead, orUnread, plain, plainSpans, skipWords, wordsAlone, type NamedFact } from '../blocks/plain';
import { Building } from '../Building';
import { useRemote, waitingFor } from '../remote';
import { useSpeedPicked } from '../useSpeedPicked';
import { Enemies } from '../screens/Live';
import { captureTrouble, endBattleQuestion, offered, situation } from '../standing';
import { colour, enemyColour } from '../theme';
import { Chevron, ConfirmButton, EmptyState, Icon, Mark, PauseIcon, PlayIcon, Setting, Sheet, SpeedStepper, Switch } from '../ui';
import { whenOf } from './clock';
import { Dock, Logs, useLogNews, type LogNews } from './Dock';
import { answered, dashKey, keyName, logAll, logOff, showOf, sliceOf, startUi, viewOf, viewsOf, type DashUi, type LogFilter, type WaveSlice } from './keys';
import type { MacData, MacViewer } from './macRemote';
import { Overview, battleShown } from './Overview';
import { RunPicker, runOfTab, tabTime } from './RunPicker';
import { differenceOf, kindWords, tabOf, tournamentBest, usualAt, usualOn, type Kind } from './runs';

/// The keys, said on ? : `groups` is how many groups of views the tool has.
const keysHelp = (groups: number): Array<[string, string]> => [
  ['0', 'The Overview'],
  [groups > 1 ? `1 – ${groups}` : '1', 'A group of views; again for its next view'],
  ['← →, Tab', 'The view before and after (and a view\'s own graphs)'],
  [', .', 'Another enemy, section or row; in a wave\'s table, older and newer waves'],
  ['d', 'Every row of a wave\'s table (Esc closes)'],
  ['drag', 'Across a graph: only those waves, in every graph of the battle (Esc: every wave)'],
  ['[ ]', 'The battle before and after'],
  ['{ }', 'The run before and after'],
  ['Enter', 'Open the battle or run picked'],
  ['r', 'Back to the capture and its current battle'],
  ['l', 'The logs: the run\'s, its votes and training, the agent\'s, and shut (Esc shuts them)'],
  ['p u', 'Pause, and carry on'],
  ['space e', 'In a replay: pause, and jump to the end'],
  ['⌘1 – ⌘5', 'The screens: Dashboard, Start, History, Upcoming, Performance'],
  ['⌘,', 'Settings: alerts, the phone link, text size, permissions, the agent'],
  ['⌘+ ⌘− ⌘0', 'Larger and smaller text, and the size it came with'],
  ['?', 'These keys'],
];

/// What the last waves' terse headings mean, said on hover.
/// (A tool built before 2026-12-25 heads two of them "skip" and "secs".)
const waveHints: Record<string, string> = {
  skipped: 'Waves the game or the capture passed over before this one',
  skip: 'Waves the game or the capture passed over before this one',
  added: 'Enemies this wave added to the total (STATS: Total Enemies)',
  coins: 'Coins as they stood at this wave',
  seconds: 'The seconds the wave took',
  secs: 'The seconds the wave took',
  rate: 'The spawn rate the wave was read at',
  'read by': 'How WAVE INFO and STATS were read: by glyph (matched against drawings the capture has learned), or by a vote of text-recognition passes',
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

/// A chance as a number, from the tool's words for it ("52%", "0.5%"); null for one not read ("?").
export function shareOf(text: string): number | null {
  const found = /^\s*(\d+(?:\.\d+)?)\s*%\s*$/.exec(text);
  return found ? Number(found[1]) : null;
}

/// What is wrong with the capture, in a sentence; null when nothing is.
function troubleOf(status: DashStatus, failing: boolean): { tone: 'warn' | 'bad'; text: string } | null {
  const wrong = captureTrouble(status.quiet, failing);
  if (wrong?.tone === 'bad') return wrong;
  if (status.footer?.count?.c === 'bad') return { tone: 'warn', text: `Several readings in a row could not be completed: ${plain(status.footer.count.t).trim()}.` };
  return wrong;
}

/// How the run shown stands, with what the capture has earned beside it. The figures are the
/// capture's own, so they are left out while another run or battle is looked at: then the bar says
/// which run it is, that it is not the capture, and the way back.
function StatusBar({ data, viewer, history, onSeeLog, now, stale }: {
  data: MacData; viewer: MacViewer; history: RunSummary[]; onSeeLog: () => void; now: number;
  /// The agent is not reached: the figures are the last that were heard, and are said as that.
  stale: boolean;
}) {
  const { data: remote } = useRemote();
  const status = data.frames.status;
  if (!status) return null;
  const away = status.scope !== '';
  const run = away ? null : stale ? (remote.status?.state === 'stopped' ? null : remote.status) : situation(remote).status;
  const live = (status.runs ?? []).some((each) => each.live);
  const trouble = away || stale ? null : troubleOf(status, !!run?.recogniserFailing);
  // A capture on its way, with the last one's frames still on the screen: the tool's word for
  // those ("stopped", "a finished run") is not how this one stands, and is not said of it.
  const starting = !away && data.agent?.capture === 'starting';
  const tone = stale ? '' : starting ? 'info' : trouble?.tone ?? (away ? 'info' : status.tone || '');
  const wordTone = stale ? 'muted' : starting ? 'accent' : trouble?.tone ?? status.tone;
  // Coins an hour, beside the title, is the game's own where it has been read (over the whole
  // battle, as the Battle stats and the History have it). The tool's is of what it has seen earned
  // since the capture began: said as that on hover, when the two are not one figure.
  const gameRate = run ? gameCoinsPerHour(data.frames.panels?.totals.report) : null;
  const perHour = gameRate != null ? figureRead(gameRate) : run?.coinsPerHour ?? null;
  const { named, said } = namedFacts(status.facts);
  const sinceBegan = gameRate != null && run?.coinsPerHour != null ? `${figure(run.coinsPerHour)} since the capture began` : null;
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
  const toBeat: NamedFact[] = run?.tournament
    ? [...(best?.wave ? [{ name: 'Best wave', value: count(best.wave.wave) }] : []), ...(best?.rank ? [{ name: 'Best rank', value: count(best.rank.rank), hint: best.rank.league ? `In ${best.rank.league}` : undefined }] : [])]
    : usual && usual.bestWave > 0 ? [{ name: 'Best wave', value: count(usual.bestWave), hint: `The furthest on ${kindWords(kind, run?.tier ?? null, 'plain')}` }] : [];
  const figures = [...toBeat, ...named];
  // A battle that is not the capture's own (a finished run, an earlier battle) has its earnings from the history, as
  // the game's Battle Report had them (since 2026-12-28: the bar had none, of the very run that was opened to be looked at).
  const past = !run && !starting ? battleShown(status, history)?.battle ?? null : null;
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
        <span className="word" aria-live="polite" style={{ color: colour(wordTone) }}><i className="dot" style={{ background: colour(wordTone) }} />{stale ? `last heard ${data.agent ? whenOf(data.agent.updatedAt, now) : 'a while ago'}` : starting ? 'a capture is starting' : [wordOf(status.word).replace(/ · the capture goes on: .*$/, ''), ...said].join(' · ')}</span>
      </div>
      {(run || past || figures.length > 0) && (
        <div className={'mac-earned' + (run || past ? '' : ' bare')}>
          {past && (
            <dl className="mac-kpis" aria-label="what the battle earned">
              <div className="coins"><dt>Coins</dt><dd>{past.coins ?? '–'}</dd></div>
              <div className="coins"><dt>Coins / hour</dt><dd>{past.coinsPerHourGame ?? '–'}</dd></div>
              <div className="cells"><dt>Cells</dt><dd>{past.cellsValue != null ? figure(past.cellsValue) : past.cells ?? '–'}</dd></div>
              <div className="gems"><dt>Gems</dt><dd>{gained(past.gems)}</dd></div>
            </dl>
          )}
          {run && (
            <dl className="mac-kpis" aria-label="what the run has earned">
              <div className="coins"><dt>{run.coinsEarnedText ? 'Coins earned' : 'Coins'}</dt><dd>{run.coinsEarnedText ?? run.coinsText ?? '–'}</dd></div>
              <div className="coins">
                <dt title={[
                  gameRate != null ? 'The game\'s own figure, over the whole battle (Battle Report: Coins Per Hour)' : 'What the capture has seen earned since it began',
                  sinceBegan,
                  !usualHere && wave != null ? (run.cardPreset ? `No other ${like(false)} has been at wave ${count(wave)} yet: there is nothing to set it beside` : 'The card preset in use is not known: there is nothing to set it beside') : null,
                ].filter(Boolean).join('. ') || undefined}>Coins / hour{gameRate == null && run.coinsPerHour != null && <small> since capture began</small>}</dt><dd>{gameRate ?? (run.coinsPerHour != null ? figure(run.coinsPerHour) : '–')}</dd>
                {beside && usualHere && wave != null && (
                  <dd className={'beside ' + beside.tone} title={usualHere.battles > 1 ? `The middle one of the last ${usualHere.battles} ${like(true)} had earned ${figure(usualHere.perHour)} an hour by wave ${count(wave)}` : `1 ${like(false)} had earned ${figure(usualHere.perHour)} an hour by wave ${count(wave)}`}>
                    {beside.text} vs {run.cardPreset} at this wave
                  </dd>
                )}
              </div>
              <div className="cells"><dt>Cells</dt><dd>{run.cellsEarned != null ? figure(run.cellsEarned) : '–'}</dd></div>
              <div className="gems"><dt>Gems</dt><dd>{run.gemsGained != null ? gained(run.gemsGained) : '–'}</dd></div>
            </dl>
          )}
          {/* (One row at every width: what has no room in it is left out, the last of them first.) */}
          {figures.length > 0 && <dl className="mac-facts" aria-label="how the run is going">{figures.map((each) => <div key={each.name} title={each.hint}><dt>{each.name}</dt><dd>{each.value}</dd></div>)}</dl>}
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
  const may = offered(now, plansOf(data.agent).queue.entries.length > 0);
  const { speed, changed, pick, sent } = useSpeedPicked(status?.gameSpeed);
  const waiting = (type: Parameters<typeof waitingFor>[1]) => waitingFor(data.commands, type);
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
          : <p className="note">{starting ? 'Waiting for the capture to find the game.' : data.agent?.lastExit ?? 'Start a run, or record the battle the game is already in.'}</p>}
        {!starting && onStart && <StartAgain queue={plansOf(data.agent).queue} onStart={onStart} className="wide" />}
      </section>
    );
  }
  const where = status.tier != null ? `Tier ${status.tier}${status.wave != null ? ` · Wave ${status.wave.toLocaleString('en-US')}` : ''}` : null;
  return (
    <section className={'card mac-controls' + (away ? ' away' : '')} aria-label="the run's controls">
      {away && <h3 className="mac-controls-of"><i className="dot live" />Live capture{where && <small>{where}</small>}</h3>}
      <Setting label="Game speed" hint={changed ? `now ${speedText(status.gameSpeed!)}` : undefined}>
        {changed && <button type="button" className={'button small solid' + (waiting('setSpeed') ? ' busy' : '')} disabled={!driving || stale || waiting('setSpeed')} onClick={() => { sent(); actions.send('setSpeed', { speed }); }}>{waiting('setSpeed') ? 'Setting…' : 'Set'}</button>}
        <SpeedStepper value={speed} top={status.gameSpeedTop} onChange={pick} />
      </Setting>
      <div className={waiting('setAutoRestart') ? 'busy' : ''} title="Start the same battle again each time one ends">
        <Setting label="Auto-restart" hint={may.autoRestartWhy ?? undefined}>
          <Switch label="auto-restart" on={!!status.autoRestart} disabled={!may.autoRestart || stale || waiting('setAutoRestart')} onChange={(on) => actions.send('setAutoRestart', { on })} />
        </Setting>
      </div>
      {status.collect != null && (
        <div className={waiting('setCollection') ? 'busy' : ''} title={status.collectWhy ? undefined : status.collect === 'lean' ? 'Lean now: a full film every so many waves' : 'Every wave is filmed'}>
          <Setting label="Every wave">
            <Switch label="every wave" on={(status.collectAsked ?? status.collect) === 'full'} disabled={!may.collection || stale || waiting('setCollection')} onChange={(on) => actions.send('setCollection', { name: on ? 'full' : 'auto' })} />
          </Setting>
          {/* (Why it films as it does is a sentence or two, the tool's own. Under the row it has the card's width:
              beside the switch it was three short lines, and the switch stood out of line with the one above.) */}
          {(status.collectWhy || status.collect === 'lean') && <p className="note mac-setting-why">{status.collectWhy || 'Lean now: a full film every so many waves'}</p>}
        </div>
      )}
      <RunDoes />
      {!driving && <p className="note">Watching only: the capture does not play the game.</p>}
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
          label="Stop capture" className="quiet bad" tone="bad" disabled={stale} busy={waiting('stopTool')}
          title="Stop the capture?" question="It writes what it has read and ends. The game is left as it is, and nothing more is recorded." confirm="Stop the capture"
          onConfirm={() => actions.send('stopTool')}
        />
      </div>
    </section>
  );
}

/// The wave in hand, in the side column's width: the chances; the short facts two to a row; the
/// run's own lines, each under its name; and the tool's notes.
/// The chances are one bar, cut by them, over their names and figures (since 2026-12-25). Until then each was a
/// tile, four to a row: a fifth (Protector, from the tier it comes at) stood alone under them at half the width.
/// The bar is drawn where every chance was read; the names and figures are there either way.
export function ThisWave({ panels, live }: {
  panels: NonNullable<MacData['frames']['panels']>;
  /// The capture is running and this is its wave: otherwise it is the last wave that was read,
  /// and what was due next is no longer.
  live: boolean;
}) {
  const wave = panels.thisWave, none = nothingRead(wave);
  const pairs: Array<[string, ReactNode, string?]> = [];
  if (wave.elites) pairs.push(['Elites', <span style={{ color: colour('elite') }}>{orUnread(wave.elites)}</span>]);
  if (wave.fleets) pairs.push(['Fleets', <span style={{ color: colour('fleet') }}>{orUnread(wave.fleets)}</span>]);
  pairs.push(['Speed', orUnread(wave.speed), wave.speedLit ? 'lit' : '']);
  pairs.push(['Spawn rate', orUnread(wave.rate), wave.rateLit ? 'lit' : '']);
  if (wave.active) pairs.push(['Active', wave.active]);
  pairs.push(['Skips', skipWords(wave.skips), 'whole']);
  const lines = (wave.lines ?? []).map((line) => ({ label: capital(line.label), said: plainSpans(line.facts) })).filter((line) => line.said.length > 0 && (live || line.label !== 'Next'));
  const notes = (panels.notes ?? []).map(plain).filter((note) => note !== '');
  const shares = (wave.chances ?? []).map((chance) => shareOf(chance.text));
  const mixed = shares.length > 0 && shares.every((share) => share != null) && shares.some((share) => share! > 0);
  return (
    <section className="card mac-wave">
      <header><h3>{live ? 'This wave' : 'The last wave read'}</h3>{panels.modeNote && <span className="aside" title={panels.modeNote}>{modeWords(panels.modeNote)}</span>}</header>
      {none && <p className="note">{live ? 'Not read yet: the first wave read fills this in.' : 'No wave of it was read.'}</p>}
      {!none && (wave.chances ?? []).length > 0 && (
        <div className="chances">
          {mixed && <div className="mix" aria-hidden="true">{wave.chances.map((chance, at) => shares[at]! > 0 && <i key={chance.name} style={{ flexGrow: shares[at]!, background: enemyColour(chance.name) }} />)}</div>}
          {wave.chances.map((chance) => (
            <span key={chance.name} className={(chance.lit ? 'lit ' : '') + (chance.zero ? 'zero' : '')}>
              <em><i className="dot" style={{ background: enemyColour(chance.name) }} />{chance.name}</em>{chance.text.trim() === '?' ? '–' : chance.text.trim()}
            </span>
          ))}
        </div>
      )}
      {!none && <dl className="mac-pairs">
        {pairs.map(([label, value, how]) => <div key={label} className={how === 'whole' ? 'whole' : undefined}><dt>{label}</dt><dd className={how === 'lit' ? 'lit' : undefined}>{value}</dd></div>)}
      </dl>}
      {lines.length > 0 && (
        <dl className="mac-lines">
          {lines.map((line) => (
            // A fact goes to the next line whole, and the dot between two stays with the one before it: no line begins with a dot.
            <div key={line.label}><dt>{line.label}</dt><dd>{line.said.map((fact, at) => <Fragment key={at}><span className="fact"><Spans spans={[fact]} />{at < line.said.length - 1 && <span className="fact-gap"> ·</span>}</span>{' '}</Fragment>)}</dd></div>
          ))}
        </dl>
      )}
      {notes.length > 0 && (
        <details className="mac-notes">
          <summary><Chevron />{notes.length === 1 ? '1 note from the capture' : `${notes.length} notes from the capture`}</summary>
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

/// Whether a row that scrolls sideways has more to either side, to fade it there; the button lit is kept in sight.
function useMore(lit: unknown) {
  const row = useRef<HTMLElement>(null);
  const [more, setMore] = useState('');
  useEffect(() => {
    const element = row.current;
    if (!element) return;
    const look = () => setMore([element.scrollLeft > 4 ? 'before' : '', element.scrollWidth - element.clientWidth - element.scrollLeft > 4 ? 'after' : ''].filter(Boolean).join(' '));
    look();
    element.addEventListener('scroll', look, { passive: true });
    const watching = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(look);
    watching?.observe(element);
    return () => { element.removeEventListener('scroll', look); watching?.disconnect(); };
  }, []);
  useEffect(() => {
    const on = row.current?.querySelector<HTMLElement>('.on');
    if (on && typeof on.scrollIntoView === 'function') on.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  }, [lit]);
  return { row, more };
}

function ViewArea({ data, ui, setUi, viewer, current, shown, overview }: {
  data: MacData; ui: DashUi; setUi: (ui: DashUi) => void; viewer: MacViewer; current: DashViewName | undefined; shown: DashShow;
  /// What the Overview draws, for when it is the one shown.
  overview: ReactNode;
}) {
  const { hello, view, status } = data.frames;
  const groups = hello?.groups ?? [];
  const at = ui.overview ? -1 : groups.findIndex((group) => (group.views ?? []).some((each) => each.id === shown.view));
  const { row: groupsRow, more } = useMore(at);
  const capturing = /^capture$/i.test(groups[at]?.long ?? '');
  const choose = (id: number) => setUi({ ...ui, overview: false, chosen: id, capture: 0, detail: -1 });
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
  const words = wordsAlone(frame?.blocks);
  return (
    <section className="mac-views" aria-label="views">
      <nav className={'mac-groups ' + more} aria-label="groups of views" ref={groupsRow}>
        <button type="button" className={ui.overview ? 'on' : ''} aria-current={ui.overview ? 'true' : undefined} aria-keyshortcuts="0" onClick={() => setUi({ ...ui, overview: true, detail: -1 })}><kbd aria-hidden="true">0</kbd>Overview</button>
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === at ? 'on' : ''} aria-current={index === at ? 'true' : undefined} aria-keyshortcuts={String(index + 1)} onClick={() => { if (group.views[0]) choose(group.views[0].id); }}>
            <kbd aria-hidden="true">{index + 1}</kbd>{capital(group.long)}
          </button>
        ))}
      </nav>
      {!ui.overview && <div className="mac-view-bar">
        <div className="mac-view-which">
          {/* (In a narrow window the views of a group are a menu, not two rows of buttons.) */}
          {views.length > 1 && (
            <select className="mac-view-menu" aria-label="the view" value={shown.view} onChange={(event) => choose(Number(event.target.value))}>
              {views.map((each) => <option key={each.id} value={each.id}>{capital(each.long)}</option>)}
            </select>
          )}
          {views.length > 1 && (
            <nav className="mac-viewtabs" aria-label="views of the group">
              {views.map((each) => (
                <button key={each.id} type="button" className={each.id === shown.view ? 'on' : ''} aria-current={each.id === shown.view ? 'true' : undefined} onClick={() => choose(each.id)}>{capital(each.long)}</button>
              ))}
            </nav>
          )}
          {views.length <= 1 && inner.length === 0 && <span className="mac-view-name">{capital(current?.long ?? '')}</span>}
          {inner.length > 0 && (
            <select className="mac-view-menu" aria-label="the graph" value={ui.capture} onChange={(event) => setUi({ ...ui, capture: Number(event.target.value) })}>
              {inner.map((label, index) => <option key={label} value={index}>{capital(label)}</option>)}
            </select>
          )}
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
          {status?.hasWaves && (
            <button type="button" className={'button small' + (ui.detail >= 0 ? ' pressed' : '')} aria-pressed={ui.detail >= 0} aria-keyshortcuts="d" onClick={() => setUi({ ...ui, detail: ui.detail >= 0 ? -1 : 0 })} title="Every row of one wave's table">
              Wave table<kbd aria-hidden="true">d</kbd>
            </button>
          )}
        </div>
      </div>}
      {capturing && status && <Readers status={status} />}
      <div className="mac-view-stage">
        {ui.overview ? overview : <div className={'mac-view-body' + (sole ? ' sole' : '') + (waiting ? ' waiting' : '')} aria-busy={waiting || undefined}>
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
            : frame ? <BlockRenderer blocks={frame.blocks} picking={picking} slicing={slicing} open />
            : <EmptyState asking={data.link.up}>{data.link.up ? 'Asking the capture for this view…' : 'The agent is not reached.'}</EmptyState>}
        </div>}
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

/// How the readings were made, over the Capture group's graphs: what the terminal had in its status line. Until
/// 2026-12-21 it stood along the foot of the window, under every view.
function Readers({ status }: { status: DashStatus }) {
  const footer = status.footer;
  if (!footer) return null;
  const tidy = (part: string | undefined) => (part ? plain(part).replace(/^[\s·]+|[\s·]+$/g, '') : '');
  const parts: Array<{ name: string; hint: string; text: ReactNode }> = [{ name: 'Not completed', hint: 'Readings of a wave, or of STATS, that could not be completed', text: <Spans spans={[footer.count]} /> }];
  const add = (name: string, hint: string, text: ReactNode | '') => { if (text !== '') parts.push({ name, hint, text }); };
  add('How they were read', 'By glyph (matched against drawings the capture has learned), or settled by a vote of text-recognition passes', tidy(footer.readers));
  if (footer.learned) add('Drawings', 'Drawings the glyph matcher has learned in this run', <Spans spans={[footer.learned]} />);
  add('Disputed', 'Votes that contradicted a drawing the matcher has', tidy(footer.disputed));
  add('Waiting', 'Drawings waiting to be named the same a second time before they are kept', tidy(footer.waiting));
  return <dl className="mac-readers" aria-label="how the readings were made">{parts.map((part) => <div key={part.name} title={part.hint}><dt>{part.name}</dt><dd>{part.text}</dd></div>)}</dl>;
}

/// A capture on its way: how far it has got, a step to a line, and what the agent last said.
function Starting({ data }: { data: MacData }) {
  const steps: Array<[string, boolean]> = [
    ['The agent is up', data.link.up && data.agent != null],
    ['The capture is built', data.agent != null && data.agent.buildingSince == null],
    ['The capture is started', data.agent?.tool != null],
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

/// Which battle of the run is shown: "Battle 2 of 5"; the capture's own is the last there is.
export function battleWords(status: DashStatus, battles: number | undefined): string {
  const said = /\bbattle (\d+)(?: of (\d+))?/.exec(status.footer?.head ?? '');
  const all = said?.[2] != null ? Number(said[2]) : battles;
  if (!said) return all != null && all > 1 ? `Battle ${all} of ${all}` : 'Battle 1';
  return all != null && all >= Number(said[1]) ? `Battle ${said[1]} of ${all}` : `Battle ${said[1]}`;
}

/// Opens the logs, and has a mark while one of them has warnings not yet seen.
function LogsButton({ open, news, name, onClick }: { open: boolean; news: LogNews; name: string; onClick: () => void }) {
  return <button type="button" className={'text-button' + (open ? ' pressed' : '')} aria-expanded={open} aria-keyshortcuts="l" onClick={onClick}><Icon name="log" />{name}{(news.run || news.agent) && <i className="tab-mark" role="img" aria-label="new warnings" />}<kbd aria-hidden="true">l</kbd></button>;
}

export function Dashboard({ data, viewer, onStart, onHistory, onSetup, onRetry, state, stale = false, keysAsked = 0, keysShown: shownElsewhere }: {
  data: MacData; viewer: MacViewer; onStart?: () => void; onHistory?: () => void;
  /// Given while a permission a capture needs is missing: the way to it comes before a start.
  onSetup?: () => void;
  /// Looks for the agent again at once.
  onRetry?: () => void;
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
  // (How the run stands, for the keys that ask something of it.)
  const phase = situation(remote).phase;
  const latest = useRef({ ui, hello, status, shown, help, stale, phase });
  latest.current = { ui, hello, status, shown, help, stale, phase };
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
      // p and u are the Pause and Resume buttons' keys, and ask only what the buttons would: with nothing running,
      // or nothing paused, the button is not offered, and a key that asked all the same got a refusal for an answer
      // (until 2026-12-27).
      const asks = outcome.command === 'pause' ? latest.current.phase === 'running' : outcome.command === 'resume' ? latest.current.phase === 'paused' : true;
      if (outcome.command && asks) actions.send(outcome.command);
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
  const news = useLogNews(data, ui.logFilter, ui.logs);
  const revealed = useRef<number | undefined>(0);
  const logs = ui.logs && <Logs data={data} logFilter={ui.logFilter} onLogFilter={setLogFilter} onClose={() => setUi((before) => ({ ...before, logs: false }))} news={news} reveal={reveal} revealed={revealed} />;
  // "See the log": the run's log, opened at its newest warning.
  const seeLog = () => {
    setUi((before) => ({ ...before, logs: true, logFilter: logAll }));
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
      {/* (The keyboard starts on the title, not on Close: any key puts these away as it is.) */}
      <h3 tabIndex={-1} data-autofocus>Keys</h3>
      <dl>{keysHelp(hello?.groups.length ?? 7).map(([each, what]) => <div key={each}><dt><kbd>{each}</kbd></dt><dd>{what}</dd></div>)}</dl>
      <button type="button" className="button" onClick={() => setHelp(false)}>Close</button>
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
            <h2>{stale ? 'Not connected to the agent' : fresh ? 'Welcome to TowerCollect' : 'No capture running'}</h2>
            {stale ? <p className="note">Whether a capture is running is not known until the agent answers. One that was running goes on meanwhile.</p> : fresh ? (
              <ol className="mac-how">
                <li><b>Set up</b>Let TowerCollect see the game and tap in it: Settings, under Permissions, checks each one.</li>
                <li><b>Start a run</b>Pick a tier and what the run is started with. The capture opens the game and starts the battle.</li>
                <li><b>Leave it running</b>Every wave is read and kept. Close the window whenever you like: the run goes on.</li>
              </ol>
            ) : <p className="note">{remote.agent?.lastExit ?? 'Start a run, or record the battle the game is already in. The runs so far are in the History.'}</p>}
            <div className="mac-gate-buttons">
              {stale ? onRetry && <button type="button" className="button solid" onClick={onRetry}>Try again now</button>
                : onSetup ? <button type="button" className="button solid" onClick={onSetup}>Open Permissions</button>
                : onStart && <button type="button" className="button solid" onClick={onStart}><PlayIcon />Start a run</button>}
            </div>
          </div>
        )}
        {/* (With no capture shown there are no waves: the log there is is the agent's.) */}
        <footer className="mac-idle-foot"><LogsButton open={ui.logs} news={news} name="Agent log" onClick={() => setUi((before) => ({ ...before, logs: !before.logs, logFilter: logOff }))} /></footer>
        {logs}
        {keys}
      </div>
    );
  }

  const away = status.scope !== '';
  const shownBattle = battleShown(status, history);
  // The first battle has none before it, and the run's last (no battle named in the scope) none after: the tool takes
  // neither step (`ShownScope`, RunLibrary.swift).
  const scopeBattle = /#(\d+)$/.exec(status.scope)?.[1];
  const battleAt = Number(scopeBattle ?? /\bbattle (\d+)/.exec(status.footer?.head ?? '')?.[1] ?? shownBattle?.run.battles.length ?? NaN);
  return (
    <div className={'mac-dashboard' + (stale ? ' stale' : '')}>
      <div className="mac-which">
        <RunPicker runs={runs} history={history} viewer={viewer} onHistory={onHistory} now={now} />
        <span className="mac-stepper" role="group" aria-label="another battle">
          <button type="button" disabled={battleAt <= 1} onClick={() => viewer.step('battleBefore')} aria-label="the battle before" title="The battle before  ["><Chevron back /></button>
          <span>{battleWords(status, shownBattle?.run.battles.length)}</span>
          <button type="button" disabled={!scopeBattle} onClick={() => viewer.step('battleAfter')} aria-label="the battle after" title="The battle after  ]"><Chevron /></button>
        </span>
        <span className="grow" />
        {!away && <NextUp queue={plansOf(remote.agent).queue} status={remote.status} on={!stale && situation(remote).phase !== 'none'} onOpen={() => onStart?.()} />}
        <LogsButton open={ui.logs} news={news} name="Logs" onClick={() => setUi((before) => ({ ...before, logs: !before.logs, logFilter: before.logs ? before.logFilter : logAll }))} />
        <button type="button" className="text-button" onClick={() => setHelp(true)}>Keys<kbd aria-hidden="true">?</kbd></button>
      </div>
      <StatusBar data={data} viewer={viewer} history={history} onSeeLog={seeLog} now={now} stale={stale} />
      <div className="mac-main" ref={main}>
        <aside className="mac-side">
          <Controls away={away} stale={stale} onStart={onStart} />
          {/* (With no capture the frames are a viewer's, of the run last captured: the agent says which.) */}
          {panels && <ThisWave panels={panels} live={!away && (data.agent == null || data.agent.capture === 'running' || data.agent.capture === 'starting')} />}
          {panels && <Enemies panels={panels} report={keptReport(panels.totals.report, !away && !!situation(remote).status?.coinsEarnedText)} title="Total enemies" />}
        </aside>
        <ViewArea data={data} ui={ui} setUi={setUi} viewer={viewer} current={current} shown={shown} overview={
          <Overview status={status} history={history} standing={remote.catalog?.tournament} wave={away ? null : remote.status?.wave ?? status.wave} cardPreset={away ? null : remote.status?.cardPreset} />
        } />
        <Dock data={data} room={room} waveHints={waveHints} />
        {logs}
      </div>
      {keys}
    </div>
  );
}
