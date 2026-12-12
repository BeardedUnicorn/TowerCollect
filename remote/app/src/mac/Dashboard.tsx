// The terminal dashboard in a window: everything `./capture` draws, from the same frames, laid out
// as the terminal lays it out. The runs along the top; the header; THIS WAVE and TOTAL ENEMIES on
// the left with the run's controls; the views in the middle, by their groups (keys 1 to 6), with a
// wave's table over them (d); EVENTS, LAST WAVES, the run's log and the agent's along the bottom;
// the footer. Its keys are the terminal's (keys.ts).

import { useEffect, useMemo, useRef, useState } from 'react';
import type { DashShow, DashViewName } from '@towercollect/protocol';
import { BlockRenderer } from '../blocks/BlockRenderer';
import { Spans } from '../blocks/Spans';
import { Table, rowName } from '../blocks/Table';
import { speedText } from '../blocks/format';
import { keptReport, plain } from '../blocks/plain';
import { useRemote } from '../remote';
import { Enemies, Events, ThisWave } from '../screens/Live';
import { situation } from '../standing';
import { colour } from '../theme';
import { ConfirmButton, EmptyState, PauseIcon, PlayIcon, Stepper, Switch } from '../ui';
import { answered, dashKey, keyName, logReaders, logShows, showOf, startUi, viewOf, viewsOf, type DashUi, type LogFilter } from './keys';
import type { MacData, MacViewer } from './macRemote';

const logWords: Record<LogFilter, string> = { 0: 'everything', 1: 'votes and training', 2: 'off' };

const keysHelp: Array<[string, string]> = [
  ['1 – 6', 'A group of views; again for its next view'],
  ['← →, Tab', 'The view before and after (and a view\'s own graphs)'],
  [', .', 'Another enemy, section or row; in a wave\'s table, older and newer waves'],
  ['d', 'Every row of a wave\'s table (Esc closes)'],
  ['[ ]', 'The battle before and after'],
  ['{ }', 'The run before and after'],
  ['Enter', 'Open the battle or run picked'],
  ['r', 'Back to the capture and its battle in hand'],
  ['l', 'Log: everything, votes and training, off'],
  ['p u', 'Pause, and carry on'],
  ['space e', 'In a replay: pause, and jump to the end'],
  ['?', 'These keys'],
];

/// Whether a key press is the dashboard's: not typed into a field, and no dialog open.
function forTheDashboard(event: KeyboardEvent): boolean {
  if (event.metaKey || event.ctrlKey || event.altKey) return false;
  const target = event.target instanceof Element ? event.target : null;
  if (target && (target.closest('input, textarea, select, [contenteditable="true"]') || target.closest('[role="dialog"]'))) return false;
  return !document.querySelector('[role="dialog"]');
}

function RunsRow({ data, viewer }: { data: MacData; viewer: MacViewer }) {
  const runs = data.frames.status?.runs ?? [];
  if (runs.length === 0) return null;
  return (
    <nav className="mac-runs" aria-label="runs">
      <button type="button" className="chip" onClick={() => viewer.step('runBefore')} aria-label="the run before">{'{'}</button>
      <div className="mac-runs-list">
        {runs.map((run) => (
          <span key={run.name} className={'mac-run' + (run.shown ? ' shown' : '')}>{run.live && <i className="dot live" />}{run.name}</span>
        ))}
      </div>
      <button type="button" className="chip" onClick={() => viewer.step('runAfter')} aria-label="the run after">{'}'}</button>
    </nav>
  );
}

function StatusBar({ data, viewer }: { data: MacData; viewer: MacViewer }) {
  const status = data.frames.status;
  if (!status) return null;
  const away = status.scope !== '';
  return (
    <div className={'mac-statusbar ' + (status.tone || '')}>
      <span className="mark" style={{ color: colour(status.tone) }}>{status.mark}</span>
      <b className="title">{status.title}</b>
      <span className="word" style={{ color: colour(status.tone) }}>{status.word}</span>
      <span className="facts">{(status.facts ?? []).map((fact) => <span key={fact}>{plain(fact)}</span>)}</span>
      {away && <button type="button" className="button small" onClick={() => viewer.step('home')}>Back to the capture (r)</button>}
    </div>
  );
}

function Controls() {
  const { data, actions } = useRemote();
  const now = situation(data);
  const { status, phase, driving } = now;
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  useEffect(() => { if (status?.gameSpeed != null) setSpeed(status.gameSpeed); }, [status?.gameSpeed]);
  if (!status) return null;
  const changed = status.gameSpeed != null && speed !== status.gameSpeed;
  return (
    <section className="card mac-controls" aria-label="the run's controls">
      <div className="mac-control-row">
        <span className="label">Game speed{changed ? ` (now ${speedText(status.gameSpeed!)})` : ''}</span>
        <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
        {changed && <button type="button" className="button small" disabled={!driving} onClick={() => actions.send('setSpeed', { speed })}>Set</button>}
      </div>
      <div className="mac-control-row">
        <span className="label">Auto-restart</span>
        <Switch label="auto-restart" on={!!status.autoRestart} onChange={(on) => actions.send('setAutoRestart', { on })} />
      </div>
      {status.collect != null && (
        <div className="mac-control-row" title={status.collectWhy ?? ''}>
          <span className="label">Every wave{status.collect === 'lean' ? ' (lean now)' : ''}</span>
          <Switch label="every wave" on={status.collect === 'full'} disabled={!driving} onChange={(on) => actions.send('setCollection', { name: on ? 'full' : 'auto' })} />
        </div>
      )}
      {status.collectWhy && <p className="note">{status.collectWhy}</p>}
      <div className="pair">
        {phase === 'paused'
          ? <button type="button" className="button go" onClick={() => actions.send('resume')}><PlayIcon />Resume (u)</button>
          : <button type="button" className="button" disabled={phase !== 'running'} onClick={() => actions.send('pause')}><PauseIcon />Pause (p)</button>}
        <ConfirmButton
          label="End battle" tone="warn" disabled={!driving || status.tournament}
          question="End the battle in the game now? The round is over as if the tower had fallen." confirm="End the battle"
          onConfirm={() => actions.send('endBattle')}
        />
        <ConfirmButton
          label="Stop tool" tone="bad"
          question="Stop TowerCollect? It writes what it has read; the game is left as it is." confirm="Stop the tool"
          onConfirm={() => actions.send('stopTool')}
        />
      </div>
    </section>
  );
}

function ViewArea({ data, ui, setUi, viewer, current, shown }: {
  data: MacData; ui: DashUi; setUi: (ui: DashUi) => void; viewer: MacViewer; current: DashViewName | undefined; shown: DashShow;
}) {
  const { hello, view, status } = data.frames;
  const groups = hello?.groups ?? [];
  const at = groups.findIndex((group) => (group.views ?? []).some((each) => each.id === shown.view));
  const inner = current && current.inner > 1 ? (current.innerNames?.length ? current.innerNames : hello?.captureNames ?? []).slice(0, current.inner) : [];
  const frame = view && view.show.view === shown.view ? view : null;
  const picking = current?.steps === 'pick' ? { picked: ui.pick, onPick: (row: number) => setUi({ ...ui, pick: row }) } : undefined;
  const firstTable = frame?.blocks.find((block) => block.table)?.table ?? frame?.blocks.flatMap((block) => block.children ?? []).find((block) => block.table)?.table;
  const step = (by: number) => {
    if (current?.steps === 'type') setUi({ ...ui, infoType: ui.infoType + by });
    else if (current?.steps === 'section') setUi({ ...ui, trendSection: Math.max(0, ui.trendSection + by) });
    else if (current?.steps === 'pick') setUi({ ...ui, pick: Math.max(0, ui.pick + by) });
  };
  return (
    <section className="mac-views" aria-label="views">
      <nav className="mac-groups" aria-label="groups of views">
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === at ? 'on' : ''} onClick={() => setUi({ ...ui, chosen: group.views[0]?.id ?? ui.chosen, capture: 0, detail: -1 })}>
            <kbd>{index + 1}</kbd>{group.long}
          </button>
        ))}
      </nav>
      {(groups[at]?.views ?? []).length > 1 && (
        <nav className="mac-viewtabs" aria-label="views of the group">
          {(groups[at]?.views ?? []).map((each) => (
            <button key={each.id} type="button" className={'chip' + (each.id === shown.view ? ' on' : '')} onClick={() => setUi({ ...ui, chosen: each.id, capture: 0, detail: -1 })}>{each.long}</button>
          ))}
        </nav>
      )}
      <div className="mac-view-context">
        {inner.length > 0 && (
          <nav className="mac-inner" aria-label="graphs of this view">
            {inner.map((label, index) => (
              <button key={label} type="button" className={'chip' + (index === ui.capture ? ' on' : '')} onClick={() => setUi({ ...ui, capture: index })}>{label}</button>
            ))}
          </nav>
        )}
        {(current?.steps === 'type' || current?.steps === 'section' || current?.steps === 'pick') && (
          <span className="mac-steps">
            <button type="button" className="chip" onClick={() => step(-1)}>‹ ,</button>
            <button type="button" className="chip" onClick={() => step(1)}>. ›</button>
          </span>
        )}
        {current?.steps === 'pick' && (
          <button type="button" className="chip on" onClick={() => viewer.step('open', { ...shown, seq: 0 })}>
            Open {rowName(firstTable, ui.pick, 'battle') ?? `row ${ui.pick + 1}`} (Enter)
          </button>
        )}
        <span className="grow" />
        <button type="button" className="chip" onClick={() => viewer.step('battleBefore')}>[ Earlier battle</button>
        <button type="button" className="chip" onClick={() => viewer.step('battleAfter')}>Later battle ]</button>
        {status?.hasWaves && <button type="button" className="chip" onClick={() => setUi({ ...ui, detail: ui.detail >= 0 ? -1 : 0 })}>A wave's table (d)</button>}
      </div>
      <div className="mac-view-body">
        {frame
          ? <BlockRenderer blocks={frame.blocks} picking={picking} />
          : <EmptyState asking={data.link.up}>{data.link.up ? 'Asking the tool for this view…' : 'The agent is not reached.'}</EmptyState>}
      </div>
      {ui.detail >= 0 && (
        <div className="mac-detail" role="region" aria-label="a wave's table">
          <header>
            <b>{data.frames.detail ? <Spans spans={data.frames.detail.head} /> : 'A wave\'s table'}</b>
            <span className="grow" />
            <button type="button" className="chip" onClick={() => setUi({ ...ui, detail: ui.detail + 1 })}>‹ older (,)</button>
            <button type="button" className="chip" onClick={() => setUi({ ...ui, detail: Math.max(0, ui.detail - 1) })}>newer (.) ›</button>
            <button type="button" className="chip" onClick={() => setUi({ ...ui, detail: -1 })}>Close (Esc)</button>
          </header>
          {data.frames.detail ? <Table table={data.frames.detail.table} /> : <EmptyState asking>Asking for the wave's rows…</EmptyState>}
        </div>
      )}
    </section>
  );
}

/// A log that keeps to its newest line, unless it has been scrolled back.
function LogLines({ lines, label }: { lines: Array<{ key: string | number; className?: string; text: React.ReactNode }>; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const stuck = useRef(true);
  useEffect(() => {
    const element = box.current;
    if (element && stuck.current) element.scrollTop = element.scrollHeight;
  }, [lines]);
  return (
    <div className="mac-log" ref={box} aria-label={label} onScroll={(event) => {
      const element = event.currentTarget;
      stuck.current = element.scrollHeight - element.scrollTop - element.clientHeight < 24;
    }}>
      {lines.map((line) => <p key={line.key} className={line.className}>{line.text}</p>)}
    </div>
  );
}

function Footer({ data }: { data: MacData }) {
  const footer = data.frames.status?.footer;
  if (!footer) return null;
  const parts = [footer.head, footer.readers, footer.disputed, footer.waiting, footer.gems].filter((part): part is string => !!part);
  return (
    <footer className="mac-footer">
      <Spans spans={[footer.count]} />
      {footer.learned && <span><Spans spans={[footer.learned]} /></span>}
      {parts.map((part) => <span key={part}>{plain(part)}</span>)}
    </footer>
  );
}

export function Dashboard({ data, viewer }: { data: MacData; viewer: MacViewer }) {
  const { actions } = useRemote();
  const { hello, status, panels } = data.frames;
  const [ui, setUi] = useState<DashUi>(startUi);
  const [help, setHelp] = useState(false);
  const seq = useRef(0);
  const asked = useRef('');

  const shown = showOf(ui, status);
  const views = viewsOf(hello);
  const current = views.find((each) => each.id === viewOf(ui, status));

  // Asks the tool for the view shown, when it changes, and again for each new hello (another run or
  // battle shown, or the tool come back).
  useEffect(() => { asked.current = ''; }, [hello]);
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
  const latest = useRef({ ui, hello, status, shown, help });
  latest.current = { ui, hello, status, shown, help };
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
      if (outcome.step) viewer.step(outcome.step, outcome.withShow ? { ...showOf(outcome.ui, saidStatus), seq: seq.current } : undefined);
      if (outcome.command) actions.send(outcome.command);
    };
    window.addEventListener('keydown', pressed);
    return () => window.removeEventListener('keydown', pressed);
  }, [viewer, actions]);

  const runLog = useMemo(() => data.log.filter((line) => logShows(ui.logFilter, line)).map((line) => ({ key: line.id, className: line.kind, text: line.text })), [data.log, ui.logFilter]);
  const agentLog = useMemo(() => data.agentLog.map((line, index) => ({
    key: `${line.at}-${index}`, className: line.warn ? 'warning' : '',
    text: <><time>{new Date(line.at).toTimeString().slice(0, 8)}</time><em>{line.area}</em>{line.text}</>,
  })), [data.agentLog]);

  if (!hello || !status) {
    return (
      <div className="mac-dashboard empty">
        <EmptyState title={data.agent?.capture === 'starting' ? 'A capture is starting' : 'Nothing to show yet'} asking={data.link.up}>
          {data.agent?.capture === 'starting' ? 'Waiting for the tool to say where the game is.' : 'The agent starts a viewer of the past runs; with a capture running, its battle is shown here.'}
        </EmptyState>
        <section className="mac-bottom single">
          <div className="card mac-pane"><h3>AGENT LOG</h3><LogLines lines={agentLog} label="the agent's log" /></div>
        </section>
      </div>
    );
  }

  return (
    <div className="mac-dashboard">
      <RunsRow data={data} viewer={viewer} />
      <StatusBar data={data} viewer={viewer} />
      <div className="mac-main">
        <aside className="mac-side">
          <Controls />
          {panels && <ThisWave panels={panels} title="THIS WAVE" />}
          {panels && <Enemies panels={panels} report={keptReport(panels.totals.report, false)} title="TOTAL ENEMIES" />}
        </aside>
        <ViewArea data={data} ui={ui} setUi={setUi} viewer={viewer} current={current} shown={shown} />
      </div>
      <section className="mac-bottom">
        <div className="card mac-pane"><h3>EVENTS</h3>{(panels?.events ?? []).length > 0 ? <div className="mac-scroll"><Events events={panels!.events} /></div> : <EmptyState compact>Nothing yet.</EmptyState>}</div>
        <div className="card mac-pane"><h3>LAST WAVES</h3>{panels ? <div className="mac-scroll"><Table table={panels.lastWaves} /></div> : null}</div>
        <div className="card mac-pane">
          <h3>LOG <button type="button" className="chip" onClick={() => setUi({ ...ui, logFilter: ((ui.logFilter + 1) % 3) as LogFilter })}>{logWords[ui.logFilter]} (l)</button></h3>
          {ui.logFilter === 2 ? <EmptyState compact>The log is off.</EmptyState> : <LogLines lines={runLog} label={ui.logFilter === logReaders ? 'the votes and the training' : 'the run\'s log'} />}
        </div>
        <div className="card mac-pane"><h3>AGENT LOG</h3><LogLines lines={agentLog} label="the agent's log" /></div>
      </section>
      <Footer data={data} />
      {help && (
        <div className="sheet-back" onClick={() => setHelp(false)}>
          <div className="sheet mac-help" role="dialog" aria-modal="true" aria-label="the keys" onClick={(event) => event.stopPropagation()}>
            <h3>Keys</h3>
            <dl>{keysHelp.map(([keys, what]) => <div key={keys}><dt><kbd>{keys}</kbd></dt><dd>{what}</dd></div>)}</dl>
            <button type="button" className="button wide" onClick={() => setHelp(false)}>Close</button>
          </div>
        </div>
      )}
    </div>
  );
}
