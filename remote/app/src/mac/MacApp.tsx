import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { macLinkVersion, type PhoneLinkState, type RunSummary, type TournamentStanding } from '@towercollect/protocol';
import { Toasts } from '../Toasts';
import { count, duration, figure } from '../blocks/format';
import { RemoteContext, type Remote } from '../remote';
import { Start, useRestartKept } from '../screens/Start';
import { situation, standing } from '../standing';
import { EmptyState, Icon, Mark, Notice, Switch } from '../ui';
import { dayOf, whenOf } from './clock';
import { Dashboard } from './Dashboard';
import { LogLines, LogTools, agentLines, found } from './Dock';
import { readKept, useKept, writeKept } from './kept';
import { startUi, type DashUi } from './keys';
import { MacHistory, shownRunOf } from './MacHistory';
import { Performance } from './Performance';
import { isMacApp } from './platform';
import type { MacData, MacViewer } from './macRemote';
import { bestTier, kindWords, tabName, tabOf, tierFigures, tournamentBest, usualOn, type Kind } from './runs';
import { Setup } from './Setup';
import { textSizeEvent, useTextSize } from './textSize';
import { stepsNeeded, useSetup, type SetupActions } from './permissions';
import { idleSlots } from '../upcoming';
import { Upcoming } from './Upcoming';
import './mac.css';

export type MacTab = 'dashboard' | 'start' | 'history' | 'upcoming' | 'performance' | 'agent' | 'setup';

/// The screens, in the order of their keys (⌘1 to ⌘7). The first five are where a day with the
/// tool is spent, and lead the header; the agent and the setup are this Mac's plumbing, and stand
/// apart at its other end.
const tabs: Array<{ id: MacTab; label: string; minor?: boolean }> = [
  { id: 'dashboard', label: 'Dashboard' },
  { id: 'start', label: 'Start' },
  { id: 'history', label: 'History' },
  { id: 'upcoming', label: 'Upcoming' },
  { id: 'performance', label: 'Performance' },
  { id: 'agent', label: 'Agent', minor: true },
  { id: 'setup', label: 'Setup', minor: true },
];

const linkWords: Record<PhoneLinkState['status'], string> = {
  off: 'Phone link off',
  connecting: 'Phone link: connecting…',
  on: 'Phone link on',
  failed: 'Phone link off',
};

/// The phone link: the switch, and how it stands. Turned on with no sign-in on this Mac, the agent
/// opens a window in the browser to sign in.
function PhoneLink({ remote, data }: { remote: Remote; data: MacData }) {
  const link = data.agent?.phoneLink ?? { status: 'off' };
  const on = link.status === 'on' || link.status === 'connecting';
  const asking = remote.data.commands.some((command) => command.type === 'setPhoneLink' && (command.state === 'pending' || command.state === 'accepted' || command.state === 'running'));
  return (
    <div className={'mac-link ' + link.status + (asking ? ' busy' : '')}>
      <Switch label="phone link" on={on} disabled={!data.link.up || asking} onChange={(next) => remote.actions.send('setPhoneLink', { on: next })} />
      <span>
        <b>{linkWords[link.status]}</b>
        {link.status === 'on' && <small>{link.account ?? ''}{data.agent ? ` · ${data.agent.phonesOnline} ${data.agent.phonesOnline === 1 ? 'phone' : 'phones'} online` : ''}{data.agent && !data.agent.databaseUp ? ' · database not reached' : ''}</small>}
        {link.status === 'failed' && link.why && <small className="bad">{link.why}</small>}
      </span>
    </div>
  );
}

const linkNote = 'With the link on, the agent keeps the phone app told of the run by way of the Firebase database, takes its commands, and sends its alerts. With it off, nothing leaves this Mac.';

/// The phone link in the header: how it stands, in a word; a click opens the switch, with what it
/// does. (The switch is not in the title bar itself: turned on, it opens a sign-in in the browser,
/// and that is not for a stray click.)
function PhoneLinkChip({ remote, data }: { remote: Remote; data: MacData }) {
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const link = data.agent?.phoneLink ?? { status: 'off' };
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => { if (!box.current?.contains(event.target as Node)) setOpen(false); };
    const key = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      setOpen(false);
      box.current?.querySelector<HTMLElement>('.mac-link-chip')?.focus();
    };
    window.addEventListener('pointerdown', outside);
    window.addEventListener('keydown', key);
    return () => { window.removeEventListener('pointerdown', outside); window.removeEventListener('keydown', key); };
  }, [open]);
  const phones = data.agent?.phonesOnline ?? 0;
  const word = link.status === 'on' ? `Phone link on${phones > 0 ? ` · ${phones} ${phones === 1 ? 'phone' : 'phones'}` : ''}` : linkWords[link.status];
  return (
    <div className="mac-link-box" ref={box}>
      <button type="button" className={'mac-link-chip ' + link.status} aria-haspopup="dialog" aria-expanded={open} onClick={() => setOpen(!open)} title="The phone link: open to switch it">
        <Icon name="phone" /><span>{word}</span>
      </button>
      {open && (
        <div className="mac-link-pop" role="dialog" aria-label="the phone link">
          <PhoneLink remote={remote} data={data} />
          <p className="note">{linkNote}</p>
        </div>
      )}
    </div>
  );
}

/// Which build this window is, for telling it from the agent's: the two are built apart.
function buildWords(now: number): string {
  const build = typeof __APP_BUILD__ === 'undefined' ? null : __APP_BUILD__;
  return build ? `${build.version} · built ${whenOf(build.at, now)}` : 'not known';
}

function AgentScreen({ remote, data }: { remote: Remote; data: MacData }) {
  const agent = data.agent;
  const [find, setFind] = useState('');
  const lines = useMemo(() => found(agentLines(data.agentLog), find), [data.agentLog, find]);
  const now = Date.now();
  return (
    <div className="mac-agent">
      <section className="card">
        <h3>Phone link</h3>
        <p className="note">{linkNote}</p>
        <PhoneLink remote={remote} data={data} />
      </section>
      <section className="card">
        <h3>The agent</h3>
        {agent ? (
          <dl className="facts-list rows">
            <div><dt>Mac</dt><dd>{agent.host}</dd></div>
            <div><dt>Capture</dt><dd>{agent.capture}{agent.startedCapture ? ' (started here)' : ''}</dd></div>
            <div><dt>Tool on the line</dt><dd>{agent.tool ?? 'none'}</dd></div>
            <div><dt>Shown in the dashboard</dt><dd>{agent.shown ? `${agent.shown.mode} ${agent.shown.folder ? `· ${agent.shown.folder.split('/').pop()}` : ''}` : 'nothing'}</dd></div>
            {agent.lastExit && <div><dt>Last stop</dt><dd>{agent.lastExit}</dd></div>}
            <div><dt>Last heard</dt><dd>{data.link.up ? whenOf(agent.updatedAt, now) : `${whenOf(agent.updatedAt, now)} (not reached now)`}</dd></div>
            <div title="The app and the agent are built apart: an agent left running by an older build speaks another version of the link, and is refused."><dt>This app</dt><dd>{buildWords(now)} · link v{macLinkVersion}</dd></div>
          </dl>
        ) : <EmptyState compact asking>Waiting for the agent…</EmptyState>}
      </section>
      <section className="mac-agent-log" aria-label="the agent's log">
        <header>
          <h3 className="mac-section">Agent log<small>{data.agentLog.length} {data.agentLog.length === 1 ? 'line' : 'lines'}</small></h3>
          <span className="grow" />
          <LogTools find={find} onFind={setFind} lines={lines} />
        </header>
        <LogLines lines={lines} label="Agent log" empty={find.trim() !== '' ? `No line has "${find.trim()}".` : 'The agent has said nothing yet.'} />
      </section>
    </div>
  );
}

/// What to expect of what Start is set to, from the runs there have been of its kind: a tier's
/// usual battles, its Dissonant runs without the tab chosen, or the tournaments. Under the tier.
function Expect({ tier, kind, tab, history, standing, now }: {
  tier: number; kind: 'battle' | 'dissonant' | 'tournament'; tab?: string; history: RunSummary[]; standing?: TournamentStanding | null; now: number;
}) {
  if (kind === 'tournament') {
    const best = tournamentBest(history, standing);
    return (
      <div className="mac-expect" aria-label="your best in tournaments">
        <h4>Your best in tournaments</h4>
        {best ? (
          <dl>
            <div><dt>Highest league</dt><dd>{best.league ?? '–'}</dd></div>
            <div><dt>Best rank</dt><dd>{best.rank ? <>{count(best.rank.rank)}{best.rank.league && <small>in {best.rank.league}</small>}</> : '–'}</dd></div>
            <div><dt>Best wave</dt><dd>{best.wave ? <>{count(best.wave.wave)}{best.wave.league && <small>in {best.wave.league}</small>}</> : '–'}</dd></div>
            <div><dt>{best.entered === 1 ? '1 tournament' : `${best.entered} tournaments`}</dt><dd>{best.lastAt != null ? `last ${dayOf(best.lastAt, now)}` : 'from the game'}</dd></div>
          </dl>
        ) : <p className="note">No tournament is known of yet: none recorded here, and none in the game's export.</p>}
      </div>
    );
  }
  // A Dissonant run is set beside those that went without the same tab; where there is none, beside
  // any Dissonant run on the tier, and the card says which.
  const asked: Kind = kind === 'dissonant' ? { kind, tab: tabOf(tab) } : { kind };
  const exact = usualOn(history, tier, { kind: asked });
  const any = !exact && asked.kind === 'dissonant' && asked.tab ? usualOn(history, tier, { kind: { kind: 'dissonant' } }) : null;
  const usual = exact ?? any;
  const words = kindWords(asked, tier);
  // For scale, with no Dissonant run to go by: what the tier's usual battles reached.
  const battles = !usual && kind === 'dissonant' ? usualOn(history, tier) : null;
  // The tier that makes most an hour, where it is another than this one.
  const tiers = kind === 'battle' ? tierFigures(history) : [];
  const most = ([['perHour', 'coins'], ['cellsPerHour', 'cells']] as const).flatMap(([of, what]) => {
    const best = bestTier(tiers, of)?.best;
    return best && best.tier !== tier ? [`most ${what} an hour on Tier ${best.tier} (${figure(Math.round(best[of]!))})`] : [];
  });
  return (
    <div className="mac-expect" aria-label={`what to expect on ${words.toLowerCase()}`}>
      <h4>What to expect on {words}{usual && usual.runs > 0 ? <small> · from {usual.runs === 1 ? '1 run' : `the last ${usual.runs} runs`}</small> : null}</h4>
      {usual ? (
        <>
          {any && asked.tab && <p className="note">None without {tabName(asked.tab)} yet: these are of every Dissonant run on Tier {tier}.</p>}
          <dl>
            <div><dt>Last run</dt><dd>{dayOf(usual.lastAt, now)}</dd></div>
            <div title={usual.bestAt != null ? `Reached ${whenOf(usual.bestAt, now)}` : undefined}><dt>Best wave</dt><dd>{count(usual.bestWave)}</dd></div>
            <div className="coins"><dt>Coins / hour</dt><dd>{usual.perHour != null ? figure(usual.perHour) : '–'}</dd></div>
            <div><dt>A run lasts</dt><dd>{usual.length != null ? duration(usual.length) : '–'}</dd></div>
          </dl>
        </>
      ) : kind === 'dissonant' ? (
        <p className="note">No Dissonant run on Tier {tier} yet.{battles ? ` A usual battle on it has reached wave ${count(battles.bestWave)}.` : ''}</p>
      ) : <p className="note">No run on Tier {tier} yet: every wave of it is filmed.</p>}
      {most.length > 0 && <p className="note">Your newest battles made {most.join(' and ')}. The tiers are side by side in History, All time.</p>}
    </div>
  );
}

/// The agent is not found, and nothing has been heard from one yet. It is looked for every moment
/// or two; when that has gone on a while, the screen says what to look at.
function NoAgent({ why, onSetup, onRetry }: { why?: string; onSetup?: () => void; onRetry?: () => void }) {
  const [long, setLong] = useState(false);
  useEffect(() => {
    const timer = setTimeout(() => setLong(true), 15_000);
    return () => clearTimeout(timer);
  }, []);
  return (
    <div className="mac-gate">
      <Mark className="waiting" />
      <h2>{long ? 'The agent is not answering' : 'Looking for the agent on this Mac'}</h2>
      <p className="note">{long ? 'TowerCollect starts its agent by itself, and it has not come up. It still tries every moment or two.' : 'TowerCollect starts one by itself in a moment.'}</p>
      {long && (
        <ul className="mac-checks">
          {why && <li><b>What it says</b>{capitalised(why)}.</li>}
          <li><b>The folder and its tools</b>The agent runs from the TowerCollect folder with Node.js: Setup shows whether both are found.</li>
          <li><b>Its own log</b>~/Library/Application Support/towercollect/agent-app.log has what the agent said as it started.</li>
        </ul>
      )}
      {!long && why && <p className="note quiet">{capitalised(why)}</p>}
      <div className="mac-gate-buttons">
        {onSetup && <button type="button" className={'button' + (long ? ' solid' : '')} onClick={onSetup}>Open Setup</button>}
        {long && onRetry && <button type="button" className="button" onClick={onRetry}>Try again now</button>}
      </div>
    </div>
  );
}

const capitalised = (text: string) => text.charAt(0).toUpperCase() + text.slice(1).replace(/\.$/, '');

export function MacApp({ remote, data, viewer, initialTab, setup = null, onRetry }: {
  remote: Remote; data: MacData; viewer: MacViewer; initialTab?: MacTab; setup?: SetupActions | null;
  /// Looks for the agent again at once (it is looked for every moment or two as it is).
  onRetry?: () => void;
}) {
  // The screen is left as it was; one asked for by name (the fixture's, a test's) is opened on instead.
  const [kept, keep] = useKept<MacTab>('screen', 'dashboard', (value) => tabs.some((each) => each.id === value));
  const { history } = remote.data;
  useRestartKept(situation(remote.data).status);
  const [asked, setAsked] = useState<MacTab | null>(initialTab ?? null);
  const tab: MacTab = (asked ?? kept) === 'setup' && !setup ? 'dashboard' : asked ?? kept;
  const setTab = useCallback((next: MacTab) => { setAsked(null); keep(next); }, [keep]);
  // What the dashboard's keys have chosen is the window's, so another screen and back loses nothing.
  // The view last shown is kept between openings, like the screen.
  const dash = useState<DashUi>(() => ({ ...startUi, chosen: readKept<number | null>('view', null, (value) => value === null || typeof value === 'number'), capture: readKept<number>('view.graph', 0, (value) => typeof value === 'number' && value >= 0) }));
  const { chosen, capture } = dash[0];
  useEffect(() => { writeKept('view', chosen); writeKept('view.graph', capture); }, [chosen, capture]);
  // (The phone's words for a lost line are of a database and a phone's connection.)
  const now = data.link.up ? standing(remote.data) : { tone: 'bad' as const, text: 'Agent not reached' };
  useTextSize();
  // Whether anything has been heard from an agent: with the link lost after that, the screens stay
  // as they were last heard, and say so.
  const heard = data.agent != null || data.frames.hello != null || remote.data.historyLoaded;
  const lost = !data.link.up && heard;
  const why = data.link.up ? undefined : data.link.why;
  // The capture running, for the setup's check of whose permissions it has.
  const capturePid = data.agent?.shown?.mode === 'capture' ? data.agent.shown.pid : null;
  const checks = useSetup(setup, capturePid, tab === 'setup' ? 2000 : 30_000);
  const needed = checks.state ? stepsNeeded(checks.state) : [];
  // Opened on the setup once, when the first check finds something a capture cannot do without.
  const opened = useRef(false);
  useEffect(() => {
    if (opened.current || !checks.state) return;
    opened.current = true;
    if (stepsNeeded(checks.state).length > 0) setTab('setup');
  }, [checks.state, setTab]);
  const screens = tabs.filter((each) => each.id !== 'setup' || setup);
  // ⌘1 to ⌘7: the screens, in their order.
  const order = useRef(screens);
  order.current = screens;
  useEffect(() => {
    const pressed = (event: KeyboardEvent) => {
      if (!event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
      const screen = order.current[Number(event.key) - 1];
      if (!screen) return;
      event.preventDefault();
      setTab(screen.id);
    };
    window.addEventListener('keydown', pressed);
    return () => window.removeEventListener('keydown', pressed);
  }, [setTab]);
  // What the menus ask (the menu bar's View, Run and Help, and the menu bar item's own): each is
  // done as its button in the window would do it. In a browser there are no menus, and the keys do.
  const [keysAsked, setKeysAsked] = useState(0);
  const keysShown = useRef(0);
  const asks = useRef<(id: string) => void>(() => {});
  asks.current = (id) => {
    const screen = id.startsWith('screen-') ? order.current.find((each) => each.id === id.slice(7)) : undefined;
    if (screen) setTab(screen.id);
    else if (id === 'text-larger' || id === 'text-smaller' || id === 'text-actual') window.dispatchEvent(new CustomEvent(textSizeEvent, { detail: id === 'text-larger' ? 1 : id === 'text-smaller' ? -1 : 0 }));
    else if (id === 'run-pause' && data.link.up) remote.actions.send('pause');
    else if (id === 'run-resume' && data.link.up) remote.actions.send('resume');
    else if (id === 'run-start') setTab('start');
    else if (id === 'run-back') { viewer.step('home'); setTab('dashboard'); }
    else if (id === 'help-keys') { setTab('dashboard'); setKeysAsked((times) => times + 1); }
  };
  // In full screen the window's three buttons are gone, and the header needs no room for them.
  const [fullScreen, setFullScreen] = useState(false);
  useEffect(() => {
    if (!isMacApp()) return;
    let gone = false;
    let stop: (() => void) | undefined;
    void import('@tauri-apps/api/event').then(({ listen }) => listen<string>('mac-menu', (event) => asks.current(event.payload))).then((unlisten) => { if (gone) unlisten(); else stop = unlisten; }).catch(() => {});
    const look = () => { void import('@tauri-apps/api/window').then(({ getCurrentWindow }) => getCurrentWindow().isFullscreen()).then((is) => { if (!gone) setFullScreen(is); }).catch(() => {}); };
    look();
    window.addEventListener('resize', look);
    return () => { gone = true; stop?.(); window.removeEventListener('resize', look); };
  }, []);
  const idle = idleSlots(remote.data.catalog?.account).length;
  const tabButton = (each: (typeof tabs)[number]) => (
    <button key={each.id} type="button" className={tab === each.id ? 'on' : ''} aria-current={tab === each.id ? 'page' : undefined} title={`⌘${screens.indexOf(each) + 1}`} onClick={() => setTab(each.id)}>
      {each.label}{each.id === 'setup' && needed.length > 0 && <i className="setup-dot" role="img" aria-label={`${needed.length} needed`} />}
      {each.id === 'upcoming' && idle > 0 && <i className="setup-dot" role="img" aria-label={`${idle} lab ${idle === 1 ? 'slot stands' : 'slots stand'} idle`} />}
    </button>
  );
  let body: ReactNode;
  if (tab === 'setup' && setup) {
    body = <Setup state={checks.state} failed={checks.failed} checkedAt={checks.checkedAt} actions={setup} onCheck={() => void checks.check()} onDone={() => setTab('dashboard')} />;
  } else if (!data.link.up && !heard) {
    body = <NoAgent why={why} onSetup={setup ? () => setTab('setup') : undefined} onRetry={onRetry} />;
  } else if (tab === 'dashboard') body = <Dashboard data={data} viewer={viewer} state={dash} keysAsked={keysAsked} keysShown={keysShown} stale={!data.link.up} onStart={() => setTab('start')} onHistory={() => setTab('history')} />;
  else if (tab === 'start') body = <div className="mac-narrow mac-start"><Start roomy onStarted={() => setTab('dashboard')} expect={(tier, kind, tab) => <Expect tier={tier} kind={kind} tab={tab} history={history} standing={remote.data.catalog?.tournament} now={Date.now()} />} /></div>;
  else if (tab === 'history') body = <MacHistory known={data.frames.status?.runs?.length} shown={shownRunOf(data, remote.data.history)} onOpen={(run) => { if (run.live) viewer.step('home'); else viewer.openRun(run.id); setTab('dashboard'); }} />;
  else if (tab === 'upcoming') body = <Upcoming onStart={() => setTab('start')} onSetup={setup ? () => setTab('setup') : undefined} />;
  else if (tab === 'performance') {
    body = <Performance history={history} loaded={remote.data.historyLoaded} builds={remote.data.builds} ask={viewer.causes} onOpen={(run) => {
      // (The History opens on what it was left at: the run picked, among every tier's.)
      writeKept('history.picked', run); writeKept('history.tier', null); writeKept('history.mode', 'runs');
      setTab('history');
    }} />;
  } else body = <AgentScreen remote={remote} data={data} />;
  return (
    <RemoteContext.Provider value={remote}>
      <div className={'mac-app' + (isMacApp() && !fullScreen ? ' in-window' : '')}>
        <header className="mac-header" data-tauri-drag-region>
          <Mark />
          <h1 data-tauri-drag-region>TowerCollect</h1>
          <nav className="mac-tabs" aria-label="screens">
            {screens.filter((each) => !each.minor).map((each) => tabButton(each))}
          </nav>
          <span className="grow" data-tauri-drag-region />
          {/* (The dashboard says how the run stands itself, at more length.) */}
          {tab !== 'dashboard' && <button type="button" className={'status ' + now.tone} onClick={() => setTab('dashboard')} title="Open the dashboard"><i className="dot" /><span>{now.text}</span></button>}
          <PhoneLinkChip remote={remote} data={data} />
          <nav className="mac-tabs minor" aria-label="this Mac">
            {screens.filter((each) => each.minor).map((each) => tabButton(each))}
          </nav>
        </header>
        {lost && tab !== 'setup' && (
          <div className="mac-banner" role="status">
            <Notice tone="warn"><b>Reconnecting to the agent…</b> What is shown is what it last said{why ? ` (${why})` : ''}. Nothing can be asked of the run until it answers.</Notice>
          </div>
        )}
        {!lost && data.agent?.phoneLink.status === 'failed' && data.agent.phoneLink.why && tab !== 'agent' && (
          <div className="mac-banner"><Notice tone="warn">The phone link is off: {data.agent.phoneLink.why}</Notice></div>
        )}
        <main className={'mac-body' + (lost ? ' lost' : '')}>{body}</main>
        {/* A control says for itself that it is waiting: only a failure, or an answer in words, is said here. */}
        <Toasts only={(command) => command.state === 'failed' || (command.state === 'done' && !!command.message)} />
      </div>
    </RemoteContext.Provider>
  );
}
