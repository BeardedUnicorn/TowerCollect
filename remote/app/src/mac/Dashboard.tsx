// The terminal dashboard in a window: everything `./capture` draws, from the same frames, laid out
// as the terminal lays it out. The runs along the top; the header; THIS WAVE and TOTAL ENEMIES on
// the left with the run's controls; the views in the middle, by their groups (keys 1 to 6), with a
// wave's table over them (d); the waves and the logs in the dock along the bottom (Dock.tsx); the
// footer. Its keys are the terminal's (keys.ts).

import { useEffect, useRef, useState, type Dispatch, type SetStateAction } from 'react';
import type { DashShow, DashViewName } from '@towercollect/protocol';
import { BlockRenderer } from '../blocks/BlockRenderer';
import { Spans } from '../blocks/Spans';
import { Table, rowName } from '../blocks/Table';
import { figure, gained, speedText } from '../blocks/format';
import { keptReport, plain } from '../blocks/plain';
import { useRemote } from '../remote';
import { Enemies, ThisWave } from '../screens/Live';
import { situation } from '../standing';
import { colour } from '../theme';
import { Chevron, ConfirmButton, EmptyState, Mark, PauseIcon, PlayIcon, Stepper, Switch } from '../ui';
import { Dock } from './Dock';
import { answered, dashKey, keyName, logOff, showOf, startUi, viewOf, viewsOf, type DashUi, type LogFilter } from './keys';
import type { MacData, MacViewer } from './macRemote';
import { RunsStrip } from './RunsStrip';

const keysHelp: Array<[string, string]> = [
  ['1 – 6', 'A group of views; again for its next view'],
  ['← →, Tab', 'The view before and after (and a view\'s own graphs)'],
  [', .', 'Another enemy, section or row; in a wave\'s table, older and newer waves'],
  ['d', 'Every row of a wave\'s table (Esc closes)'],
  ['[ ]', 'The battle before and after'],
  ['{ }', 'The run before and after'],
  ['Enter', 'Open the battle or run picked'],
  ['r', 'Back to the capture and its battle in hand'],
  ['l', 'The logs: the run\'s, its votes and training, the agent\'s'],
  ['p u', 'Pause, and carry on'],
  ['space e', 'In a replay: pause, and jump to the end'],
  ['⌘1 – ⌘5', 'The screens: Dashboard, Start, History, Agent, Setup'],
  ['?', 'These keys'],
];

/// Whether a key press is the dashboard's: not typed into a field, and no dialog open.
function forTheDashboard(event: KeyboardEvent): boolean {
  if (event.metaKey || event.ctrlKey || event.altKey) return false;
  const target = event.target instanceof Element ? event.target : null;
  if (target && (target.closest('input, textarea, select, [contenteditable="true"]') || target.closest('[role="dialog"]'))) return false;
  return !document.querySelector('[role="dialog"]');
}

/// How the run stands, without the terminal's keys the tool says with it ("a finished run · { }
/// other runs · [ ] its battles", "another run · r returns"): the window has buttons for those.
export function wordOf(word: string): string {
  const parts = word.split(' · ');
  const kept = parts.filter((part, index) => index === 0 || !/^(\{ \}|\[ \]|r) /.test(part.trim()));
  return kept.join(' · ');
}

/// How the run shown stands, with what the capture has earned beside it. The figures are the
/// capture's own, so they are left out while another run or battle is looked at.
function StatusBar({ data, viewer }: { data: MacData; viewer: MacViewer }) {
  const { data: remote } = useRemote();
  const status = data.frames.status;
  if (!status) return null;
  const away = status.scope !== '';
  const run = away ? null : situation(remote).status;
  return (
    <div className={'mac-statusbar ' + (status.tone || '')}>
      <div className="mac-standing">
        <b className="title">{status.title}</b>
        <span className="word" style={{ color: colour(status.tone) }}><i className="dot" style={{ background: colour(status.tone) }} />{wordOf(status.word)}</span>
      </div>
      {run && (
        <dl className="mac-kpis" aria-label="what the run has earned">
          <div className="coins"><dt>{run.coinsEarnedText ? 'Coins earned' : 'Coins'}</dt><dd>{run.coinsEarnedText ?? run.coinsText ?? '–'}</dd></div>
          <div className="coins"><dt>Coins / hour</dt><dd>{run.coinsPerHour != null ? figure(run.coinsPerHour) : '–'}</dd></div>
          <div><dt>Cells</dt><dd>{run.cellsEarned != null ? figure(run.cellsEarned) : '–'}</dd></div>
          <div className="gems"><dt>Gems</dt><dd>{run.gemsGained != null ? gained(run.gemsGained) : '–'}</dd></div>
        </dl>
      )}
      <span className="facts">{(status.facts ?? []).map(plain).filter((fact) => fact !== '').map((fact) => <span key={fact}>{fact}</span>)}</span>
      {away && <button type="button" className="button small" onClick={() => viewer.step('home')}>{(status.runs ?? []).some((each) => each.live) ? 'Back to the capture' : 'Back to the latest run'}<kbd>r</kbd></button>}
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
        <span className="label">Game speed{changed && <small> now {speedText(status.gameSpeed!)}</small>}</span>
        {changed && <button type="button" className="button small solid" disabled={!driving} onClick={() => actions.send('setSpeed', { speed })}>Set</button>}
        <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
      </div>
      <div className="mac-control-row">
        <span className="label">Auto-restart</span>
        <Switch label="auto-restart" on={!!status.autoRestart} onChange={(on) => actions.send('setAutoRestart', { on })} />
      </div>
      {status.collect != null && (
        <div className="mac-control-row" title={status.collectWhy ?? ''}>
          <span className="label">Every wave{status.collect === 'lean' && <small> lean now</small>}</span>
          <Switch label="every wave" on={status.collect === 'full'} disabled={!driving} onChange={(on) => actions.send('setCollection', { name: on ? 'full' : 'auto' })} />
        </div>
      )}
      {status.collectWhy && <p className="note">{status.collectWhy}</p>}
      {!driving && <p className="note">Watching only: the tool is not driving the game.</p>}
      <div className="mac-actions">
        {phase === 'paused'
          ? <button type="button" className="button go" onClick={() => actions.send('resume')}><PlayIcon />Resume<kbd>u</kbd></button>
          : <button type="button" className="button" disabled={phase !== 'running'} onClick={() => actions.send('pause')}><PauseIcon />Pause<kbd>p</kbd></button>}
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

/// What , and . step through in a view, in a word.
const stepNouns: Record<string, string> = { type: 'Enemy', section: 'Section', pick: 'Row' };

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
  const noun = current?.steps ? stepNouns[current.steps] : undefined;
  const step = (by: number) => {
    if (current?.steps === 'type') setUi({ ...ui, infoType: ui.infoType + by });
    else if (current?.steps === 'section') setUi({ ...ui, trendSection: Math.max(0, ui.trendSection + by) });
    else if (current?.steps === 'pick') setUi({ ...ui, pick: Math.max(0, ui.pick + by) });
  };
  const views = groups[at]?.views ?? [];
  const sole = frame != null && frame.blocks.length === 1 && frame.blocks[0].k === 'chart';
  return (
    <section className="mac-views" aria-label="views">
      <nav className="mac-groups" aria-label="groups of views">
        {groups.map((group, index) => (
          <button key={group.long} type="button" className={index === at ? 'on' : ''} aria-current={index === at ? 'true' : undefined} onClick={() => setUi({ ...ui, chosen: group.views[0]?.id ?? ui.chosen, capture: 0, detail: -1 })}>
            <kbd>{index + 1}</kbd>{group.long}
          </button>
        ))}
      </nav>
      <div className="mac-view-bar">
        <div className="mac-view-which">
        {views.length > 1 && (
          <nav className="mac-viewtabs" aria-label="views of the group">
            {views.map((each) => (
              <button key={each.id} type="button" className={each.id === shown.view ? 'on' : ''} onClick={() => setUi({ ...ui, chosen: each.id, capture: 0, detail: -1 })}>{each.long}</button>
            ))}
          </nav>
        )}
        {views.length <= 1 && inner.length === 0 && <span className="mac-view-name">{current?.long}</span>}
        {inner.length > 0 && (
          <nav className="mac-viewtabs mac-inner" aria-label="graphs of this view">
            {inner.map((label, index) => (
              <button key={label} type="button" className={index === ui.capture ? 'on' : ''} onClick={() => setUi({ ...ui, capture: index })}>{label}</button>
            ))}
          </nav>
        )}
        </div>
        <div className="mac-view-tools">
        {noun && (current?.steps !== 'pick' || firstTable) && (
          <span className="mac-stepper" role="group" aria-label={`another ${noun.toLowerCase()}`}>
            <button type="button" onClick={() => step(-1)} aria-label={`the ${noun.toLowerCase()} before`} title={`The ${noun.toLowerCase()} before  ,`}><Chevron back /></button>
            <span>{noun}</span>
            <button type="button" onClick={() => step(1)} aria-label={`the ${noun.toLowerCase()} after`} title={`The ${noun.toLowerCase()} after  .`}><Chevron /></button>
          </span>
        )}
        {current?.steps === 'pick' && firstTable && (
          <button type="button" className="button small solid" onClick={() => viewer.step('open', { ...shown, seq: 0 })}>
            Open {rowName(firstTable, ui.pick, 'battle') ?? rowName(firstTable, ui.pick, 'run') ?? `row ${ui.pick + 1}`}<kbd>↵</kbd>
          </button>
        )}
        <span className="mac-stepper" role="group" aria-label="another battle">
          <button type="button" onClick={() => viewer.step('battleBefore')} aria-label="the battle before" title="The battle before  ["><Chevron back /></button>
          <span>Battle</span>
          <button type="button" onClick={() => viewer.step('battleAfter')} aria-label="the battle after" title="The battle after  ]"><Chevron /></button>
        </span>
        {status?.hasWaves && (
          <button type="button" className={'button small' + (ui.detail >= 0 ? ' pressed' : '')} aria-pressed={ui.detail >= 0} onClick={() => setUi({ ...ui, detail: ui.detail >= 0 ? -1 : 0 })} title="Every row of one wave's table">
            Wave table<kbd>d</kbd>
          </button>
        )}
        </div>
      </div>
      <div className="mac-view-stage">
        <div className={'mac-view-body' + (sole ? ' sole' : '')}>
          {frame
            ? <BlockRenderer blocks={frame.blocks} picking={picking} />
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
              <button type="button" className="button small" onClick={() => setUi({ ...ui, detail: -1 })}>Close<kbd>esc</kbd></button>
            </header>
            {data.frames.detail ? <Table table={data.frames.detail.table} /> : <EmptyState asking>Asking for the wave's rows…</EmptyState>}
          </div>
        )}
      </div>
    </section>
  );
}

function Footer({ data, onKeys }: { data: MacData; onKeys: () => void }) {
  const footer = data.frames.status?.footer;
  const parts = footer ? [footer.head, footer.readers, footer.disputed, footer.waiting, footer.gems].map((part) => (part ? plain(part).replace(/^[\s·]+|[\s·]+$/g, '') : '')).filter((part) => part !== '') : [];
  return (
    <footer className="mac-footer">
      {footer && <Spans spans={[footer.count]} />}
      {footer?.learned && <span><Spans spans={[footer.learned]} /></span>}
      {parts.map((part) => <span key={part}>{part}</span>)}
      <span className="grow" />
      <button type="button" className="text-button" onClick={onKeys}>Keys<kbd>?</kbd></button>
    </footer>
  );
}

export function Dashboard({ data, viewer, onStart, state }: {
  data: MacData; viewer: MacViewer; onStart?: () => void;
  /// What the keys have chosen, where the window keeps it (MacApp); else the dashboard's own.
  state?: [DashUi, Dispatch<SetStateAction<DashUi>>];
}) {
  const { actions, data: { history } } = useRemote();
  const { hello, status, panels } = data.frames;
  const own = useState<DashUi>(startUi);
  const [ui, setUi] = state ?? own;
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

  // The room the views and the dock share, so the dock can give way in a short window.
  const main = useRef<HTMLDivElement>(null);
  const [room, setRoom] = useState<number | undefined>(undefined);
  useEffect(() => {
    const box = main.current;
    if (!box || typeof ResizeObserver === 'undefined') return;
    const watching = new ResizeObserver(() => setRoom(box.clientHeight));
    watching.observe(box);
    return () => watching.disconnect();
  }, [hello != null && status != null]);

  if (!hello || !status) {
    const starting = data.agent?.capture === 'starting';
    return (
      <div className="mac-dashboard empty">
        <div className="mac-gate">
          <Mark className={data.link.up ? 'waiting' : ''} />
          <h2>{starting ? 'A capture is starting' : 'Nothing to show yet'}</h2>
          <p className="note">{starting ? 'Waiting for the tool to say where the game is.' : 'The agent starts a viewer of the past runs; with a capture running, its battle is shown here.'}</p>
          {!starting && onStart && <button type="button" className="button solid" onClick={onStart}>Start a run</button>}
        </div>
        <Dock data={data} logFilter={logOff} onLogFilter={() => {}} />
      </div>
    );
  }

  return (
    <div className="mac-dashboard">
      <RunsStrip runs={runs} history={history} viewer={viewer} />
      <StatusBar data={data} viewer={viewer} />
      <div className="mac-main" ref={main}>
        <aside className="mac-side">
          <Controls />
          {panels && <ThisWave panels={panels} title="This wave" />}
          {panels && <Enemies panels={panels} report={keptReport(panels.totals.report, false)} title="Total enemies" />}
        </aside>
        <ViewArea data={data} ui={ui} setUi={setUi} viewer={viewer} current={current} shown={shown} />
        <Dock data={data} logFilter={ui.logFilter} onLogFilter={setLogFilter} room={room} />
      </div>
      <Footer data={data} onKeys={() => setHelp(true)} />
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
