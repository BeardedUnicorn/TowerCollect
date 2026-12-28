// The one screen for what is set once and left (since 2026-12-21): the alerts, the phone link, the size of the text,
// what macOS has to allow, and the agent with its log. Until then the link and the agent were a screen of their
// own and the permissions another, both in the header beside the screens a day is spent on.

import { useMemo, useState, type ReactNode } from 'react';
import { buildSaid, macLinkVersion, type Build, type PhoneLinkState } from '@towercollect/protocol';
import { AlertSettings } from '../AlertSettings';
import { plansOf } from '../plans';
import type { Remote } from '../remote';
import { EmptyState, Page, Setting, Switch } from '../ui';
import { whenOf } from './clock';
import { agentLines, found, LogLines, LogTools, useWrap } from './Dock';
import type { MacData } from './macRemote';
import { textSizeEvent, textSizes, useTextSizeNow } from './textSize';

export type Section = 'alerts' | 'link' | 'text' | 'permissions' | 'agent';
const sections: Array<{ id: Section; label: string }> = [
  { id: 'alerts', label: 'Alerts' }, { id: 'link', label: 'Phone link' }, { id: 'text', label: 'Text size' }, { id: 'permissions', label: 'Permissions' }, { id: 'agent', label: 'Agent and its log' },
];
export const isSection = (value: unknown): value is Section => sections.some((each) => each.id === value);

/// How the phone link stands. With the agent not reached it is not known: it was said to be off, and may well be on.
export function linkOf(data: MacData): { status: PhoneLinkState['status'] | 'unknown'; account?: string | null; why?: string | null } {
  if (!data.link.up || !data.agent) return { status: 'unknown' };
  return data.agent.phoneLink;
}

export const linkWords: Record<PhoneLinkState['status'] | 'unknown', string> = {
  unknown: 'Phone link not known',
  off: 'Phone link off',
  connecting: 'Phone link: connecting…',
  on: 'Phone link on',
  failed: 'Phone link off',
};

/// The phone link: the switch, and how it stands. Turned on with no sign-in on this Mac, the agent
/// opens a window in the browser to sign in.
export function PhoneLink({ remote, data }: { remote: Remote; data: MacData }) {
  const link = linkOf(data);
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

export const linkNote = 'With the link on, the agent keeps the phone app told of the run by way of the Firebase database, takes its commands, and sends its alerts. With it off, nothing leaves this Mac.';

/// Whether the parts whose commit is known are of different ones. (One that does not say is not held to be another.)
export function buildsDiffer(...builds: Array<Build | null | undefined>): boolean {
  return new Set(builds.flatMap((build) => build?.commit ?? [])).size > 1;
}

function AgentPart({ data }: { data: MacData }) {
  const agent = data.agent;
  const [find, setFind] = useState('');
  const [wrap, setWrap] = useWrap();
  const lines = useMemo(() => found(agentLines(data.agentLog), find), [data.agentLog, find]);
  const now = Date.now();
  const app = __APP_BUILD__;
  return (
    <div className="mac-agent">
      <section className="card">
        <h3>The agent</h3>
        {agent ? (
          <dl className="facts-list rows">
            <div><dt>Mac</dt><dd>{agent.host}</dd></div>
            <div><dt>Capture</dt><dd>{agent.capture}{agent.startedCapture ? ' (started here)' : ''}</dd></div>
            <div><dt>Capture on the line</dt><dd>{agent.tool ? `${agent.tool} · ${buildSaid(agent.toolBuild)}` : 'none'}</dd></div>
            <div><dt>Shown in the dashboard</dt><dd>{agent.shown ? `${agent.shown.mode} ${agent.shown.folder ? `· ${agent.shown.folder.split('/').pop()}` : ''}` : 'nothing'}</dd></div>
            {agent.lastExit && <div><dt>Last stop</dt><dd>{agent.lastExit}</dd></div>}
            <div><dt>Last heard</dt><dd>{data.link.up ? whenOf(agent.updatedAt, now) : `${whenOf(agent.updatedAt, now)} (not reached now)`}</dd></div>
            <div title="The app and the agent are built apart: an agent left running by an older build speaks another version of the link, and is refused."><dt>This app</dt><dd>{buildSaid(app)} · built {whenOf(app.at, now)} · link v{macLinkVersion}</dd></div>
            <div><dt>The agent</dt><dd>{buildSaid(agent.build)}</dd></div>
          </dl>
        ) : <EmptyState compact asking>Waiting for the agent…</EmptyState>}
        {agent && buildsDiffer(app, agent.build, agent.toolBuild) && <p className="note under">The app, the agent and the capture are not all of the same commit: an older one lacks what was changed since. The agent is brought up to date by starting it again, and the app by building it.</p>}
      </section>
      <section className="mac-agent-log" aria-label="the agent's log">
        <header>
          <h3 className="mac-section">Agent log<small>{data.agentLog.length} {data.agentLog.length === 1 ? 'line' : 'lines'}</small></h3>
          <span className="grow" />
          <LogTools find={find} onFind={setFind} lines={lines} wrap={wrap} onWrap={setWrap} />
        </header>
        <LogLines lines={lines} wrap={wrap} label="Agent log" empty={find.trim() !== '' ? `No line has "${find.trim()}".` : 'The agent has said nothing yet.'} />
      </section>
    </div>
  );
}

function TextPart({ inTheApp }: { inTheApp: boolean }) {
  const size = useTextSizeNow();
  const step = (by: 1 | -1 | 0) => window.dispatchEvent(new CustomEvent(textSizeEvent, { detail: by }));
  return (
    <section className="card">
      <h3>Text size</h3>
      <div className="rows">
        <Setting label="Everything in the window" hint={inTheApp ? 'Also ⌘+ and ⌘−, and ⌘0 for the size it came with' : 'In a browser the browser\'s own ⌘+ and ⌘− do this'}>
          <div className="stepper" role="group" aria-label="text size">
            <button type="button" aria-label="smaller text" disabled={!inTheApp || size <= textSizes[0]} onClick={() => step(-1)}>−</button>
            <output>{Math.round(size * 100)}%</output>
            <button type="button" aria-label="larger text" disabled={!inTheApp || size >= textSizes[textSizes.length - 1]} onClick={() => step(1)}>+</button>
          </div>
        </Setting>
      </div>
      {size !== 1 && inTheApp && <button type="button" className="button small" onClick={() => step(0)}>Back to 100%</button>}
    </section>
  );
}

export function Settings({ remote, data, section, onSection, permissions, needed, inTheApp }: {
  remote: Remote; data: MacData; section: Section; onSection: (section: Section) => void;
  /// The permissions' own part, in the Mac app alone, and how many of its steps need something.
  permissions: ReactNode | null; needed: number; inTheApp: boolean;
}) {
  const shown = sections.filter((each) => each.id !== 'permissions' || permissions != null);
  const at = shown.some((each) => each.id === section) ? section : 'alerts';
  const plans = plansOf(remote.data.agent);
  const waiting = <EmptyState compact asking>Waiting for the agent…</EmptyState>;
  return (
    <Page title="Settings" width="read" className="mac-settings">
      <div className="mac-settings-panes">
        <nav aria-label="settings">
          {shown.map((each) => <button key={each.id} type="button" className={at === each.id ? 'on' : ''} aria-current={at === each.id ? 'true' : undefined} onClick={() => onSection(each.id)}>{each.label}{each.id === 'permissions' && needed > 0 && <em>{needed} needed</em>}</button>)}
        </nav>
        <div className="mac-settings-part">
          {at === 'alerts' && (
            <section className="card">
              <h3>Alerts</h3>
              <p className="note">{linkOf(data).status === 'on' ? 'They go to your phones while the phone link is on.' : 'They come up on this Mac while the phone link is off.'} An alert turned off here is off on every device.</p>
              {!data.agent ? waiting : plans.known ? <AlertSettings choices={plans.alerts} online={data.link.up} onChange={(alerts) => remote.actions.send('setAlerts', { alerts })} />
                : <p className="note warn">The agent running is of an older build, and gives every alert. Restart it under Permissions to choose.</p>}
            </section>
          )}
          {at === 'link' && <section className="card"><h3>Phone link</h3><p className="note">{linkNote}</p><PhoneLink remote={remote} data={data} /></section>}
          {at === 'text' && <TextPart inTheApp={inTheApp} />}
          {at === 'permissions' && permissions}
          {at === 'agent' && <AgentPart data={data} />}
        </div>
      </div>
    </Page>
  );
}
