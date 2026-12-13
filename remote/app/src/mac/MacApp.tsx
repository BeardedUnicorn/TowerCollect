// The Mac app: TowerCollect's one window on the Mac. The dashboard in full (Dashboard.tsx), the
// phone's own Start and History screens, and the agent: how it stands, its log, and the phone link,
// which is switched here.

import { useState, type ReactNode } from 'react';
import type { PhoneLinkState } from '@towercollect/protocol';
import { Toasts } from '../App';
import { RemoteContext, type Remote } from '../remote';
import { History } from '../screens/History';
import { Start } from '../screens/Start';
import { standing } from '../standing';
import { EmptyState, Mark, Notice, Switch } from '../ui';
import { Dashboard } from './Dashboard';
import type { MacData, MacViewer } from './macRemote';
import './mac.css';

export type MacTab = 'dashboard' | 'start' | 'history' | 'agent';

const tabs: Array<{ id: MacTab; label: string }> = [
  { id: 'dashboard', label: 'Dashboard' },
  { id: 'start', label: 'Start' },
  { id: 'history', label: 'History' },
  { id: 'agent', label: 'Agent' },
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

function AgentScreen({ remote, data }: { remote: Remote; data: MacData }) {
  const agent = data.agent;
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
      <section className="card mac-pane tall">
        <h3>AGENT LOG</h3>
        <div className="mac-log">
          {data.agentLog.map((line, index) => (
            <p key={`${line.at}-${index}`} className={line.warn ? 'warning' : ''}><time>{new Date(line.at).toTimeString().slice(0, 8)}</time><em>{line.area}</em>{line.text}</p>
          ))}
        </div>
      </section>
    </div>
  );
}

export function MacApp({ remote, data, viewer, initialTab = 'dashboard' }: { remote: Remote; data: MacData; viewer: MacViewer; initialTab?: MacTab }) {
  const [tab, setTab] = useState<MacTab>(initialTab);
  const now = standing(remote.data);
  let body: ReactNode;
  if (!data.link.up) {
    body = (
      <div className="mac-gate">
        <Mark className="waiting" />
        <h2>Looking for the agent on this Mac</h2>
        <p className="note">{data.link.why}</p>
      </div>
    );
  } else if (tab === 'dashboard') body = <Dashboard data={data} viewer={viewer} />;
  else if (tab === 'start') body = <div className="mac-narrow"><Start onStarted={() => setTab('dashboard')} /></div>;
  else if (tab === 'history') body = <div className="mac-narrow"><History onOpen={(run) => { viewer.openRun(run.id); setTab('dashboard'); }} /></div>;
  else body = <AgentScreen remote={remote} data={data} />;
  return (
    <RemoteContext.Provider value={remote}>
      <div className="mac-app">
        <header className="mac-header">
          <Mark />
          <h1>TowerCollect</h1>
          <nav className="mac-tabs" aria-label="screens">
            {tabs.map((each) => (
              <button key={each.id} type="button" className={tab === each.id ? 'on' : ''} aria-current={tab === each.id ? 'page' : undefined} onClick={() => setTab(each.id)}>{each.label}</button>
            ))}
          </nav>
          <span className="grow" />
          <span className={'status ' + now.tone}><i className="dot" /><span>{now.text}</span></span>
          <PhoneLink remote={remote} data={data} compact />
        </header>
        {data.agent?.phoneLink.status === 'failed' && data.agent.phoneLink.why && tab !== 'agent' && (
          <div className="mac-banner"><Notice tone="warn">The phone link is off: {data.agent.phoneLink.why}</Notice></div>
        )}
        <main className="mac-body">{body}</main>
        <Toasts />
      </div>
    </RemoteContext.Provider>
  );
}
