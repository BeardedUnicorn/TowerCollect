// The Mac app: TowerCollect's one window on the Mac. The dashboard in full (Dashboard.tsx), the
// phone's own Start and History screens, the agent: how it stands, its log, and the phone link,
// which is switched here; and the setup of this Mac's permissions (Setup.tsx).

import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import type { PhoneLinkState } from '@towercollect/protocol';
import { Toasts } from '../App';
import { RemoteContext, type Remote } from '../remote';
import { Start } from '../screens/Start';
import { standing } from '../standing';
import { EmptyState, Mark, Notice, Switch } from '../ui';
import { Dashboard } from './Dashboard';
import { logClock as clock } from './clock';
import { useKept } from './kept';
import { logOff, startUi, type DashUi } from './keys';
import { MacHistory, shownRunOf } from './MacHistory';
import { isMacApp } from './platform';
import type { MacData, MacViewer } from './macRemote';
import { Setup } from './Setup';
import { useTextSize } from './textSize';
import { stepsNeeded, useSetup, type SetupActions } from './permissions';
import './mac.css';

export type MacTab = 'dashboard' | 'start' | 'history' | 'agent' | 'setup';

const tabs: Array<{ id: MacTab; label: string }> = [
  { id: 'dashboard', label: 'Dashboard' },
  { id: 'start', label: 'Start' },
  { id: 'history', label: 'History' },
  { id: 'agent', label: 'Agent' },
  { id: 'setup', label: 'Setup' },
];

const linkWords: Record<PhoneLinkState['status'], string> = {
  off: 'Phone link off',
  connecting: 'Phone link: connecting…',
  on: 'Phone link on',
  failed: 'Phone link off',
};

/// The phone link: the switch, and how it stands. Turned on with no sign-in on this Mac, the agent
/// opens a window in the browser to sign in.
function PhoneLink({ remote, data, compact }: { remote: Remote; data: MacData; compact?: boolean }) {
  const link = data.agent?.phoneLink ?? { status: 'off' };
  const on = link.status === 'on' || link.status === 'connecting';
  const asking = remote.data.commands.some((command) => command.type === 'setPhoneLink' && (command.state === 'pending' || command.state === 'accepted' || command.state === 'running'));
  return (
    <div className={'mac-link ' + link.status + (compact ? ' compact' : '')}>
      <Switch label="phone link" on={on} disabled={!data.link.up || asking} onChange={(next) => remote.actions.send('setPhoneLink', { on: next })} />
      <span>
        <b>{linkWords[link.status]}</b>
        {link.status === 'on' && <small>{link.account ?? ''}{data.agent ? ` · ${data.agent.phonesOnline} ${data.agent.phonesOnline === 1 ? 'phone' : 'phones'} online` : ''}{data.agent && !data.agent.databaseUp ? ' · database not reached' : ''}</small>}
        {link.status === 'failed' && link.why && <small className="bad">{link.why}</small>}
      </span>
    </div>
  );
}

function AgentScreen({ remote, data, onLog }: { remote: Remote; data: MacData; onLog: () => void }) {
  const agent = data.agent;
  // The whole log is the dashboard's (its dock); here, only where it has got to.
  const last = data.agentLog.slice(-8);
  return (
    <div className="mac-agent">
      <section className="card">
        <h3>Phone link</h3>
        <p className="note">With the link on, the agent keeps the phone app told of the run by way of the Firebase database, takes its commands, and sends its alerts. With it off, nothing leaves this Mac.</p>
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
          </dl>
        ) : <EmptyState compact asking>Waiting for the agent…</EmptyState>}
      </section>
      <section className="card mac-agent-said">
        <header><h3>What the agent last said</h3><button type="button" className="text-button" onClick={onLog}>Open the agent log</button></header>
        {last.length === 0 ? <EmptyState compact>Nothing yet.</EmptyState> : (
          <div className="mac-log static">
            {last.map((line, index) => (
              <p key={`${line.at}-${index}`} className={line.warn ? 'warning' : ''}><time>{clock(line.at)}</time><em>{line.area}</em>{line.text}</p>
            ))}
          </div>
        )}
      </section>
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
  const [asked, setAsked] = useState<MacTab | null>(initialTab ?? null);
  const tab: MacTab = (asked ?? kept) === 'setup' && !setup ? 'dashboard' : asked ?? kept;
  const setTab = useCallback((next: MacTab) => { setAsked(null); keep(next); }, [keep]);
  // What the dashboard's keys have chosen is the window's, so another screen and back loses nothing.
  const dash = useState<DashUi>(startUi);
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
  // ⌘1 to ⌘5: the screens, in their order.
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
  const toAgentLog = () => {
    dash[1]((before) => ({ ...before, logFilter: logOff }));
    setTab('dashboard');
  };
  let body: ReactNode;
  if (tab === 'setup' && setup) {
    body = <Setup state={checks.state} failed={checks.failed} checkedAt={checks.checkedAt} actions={setup} onCheck={() => void checks.check()} onDone={() => setTab('dashboard')} />;
  } else if (!data.link.up && !heard) {
    body = <NoAgent why={why} onSetup={setup ? () => setTab('setup') : undefined} onRetry={onRetry} />;
  } else if (tab === 'dashboard') body = <Dashboard data={data} viewer={viewer} state={dash} stale={!data.link.up} onStart={() => setTab('start')} onHistory={() => setTab('history')} />;
  else if (tab === 'start') body = <div className="mac-narrow mac-start"><Start onStarted={() => setTab('dashboard')} /></div>;
  else if (tab === 'history') body = <MacHistory shown={shownRunOf(data, remote.data.history)} onOpen={(run) => { if (run.live) viewer.step('home'); else viewer.openRun(run.id); setTab('dashboard'); }} />;
  else body = <AgentScreen remote={remote} data={data} onLog={toAgentLog} />;
  return (
    <RemoteContext.Provider value={remote}>
      <div className={'mac-app' + (isMacApp() ? ' in-window' : '')}>
        <header className="mac-header" data-tauri-drag-region>
          <Mark />
          <h1 data-tauri-drag-region>TowerCollect</h1>
          <nav className="mac-tabs" aria-label="screens">
            {screens.map((each, index) => (
              <button key={each.id} type="button" className={tab === each.id ? 'on' : ''} aria-current={tab === each.id ? 'page' : undefined} title={`⌘${index + 1}`} onClick={() => setTab(each.id)}>
                {each.label}{each.id === 'setup' && needed.length > 0 && <i className="setup-dot" aria-label={`${needed.length} needed`} />}
              </button>
            ))}
          </nav>
          <span className="grow" data-tauri-drag-region />
          {/* (The dashboard says how the run stands itself, at more length.) */}
          {tab !== 'dashboard' && <button type="button" className={'status ' + now.tone} onClick={() => setTab('dashboard')} title="Open the dashboard"><i className="dot" /><span>{now.text}</span></button>}
          <PhoneLink remote={remote} data={data} compact />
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
