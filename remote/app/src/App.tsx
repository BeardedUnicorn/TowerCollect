import { useRef, useState } from 'react';
import type { CommandType, DashShow, RunSummary } from '@towercollect/protocol';
import { RemoteContext, useRemote, type Remote, type RemoteData, type SentCommand } from './remote';
import { Mark, ago } from './ui';
import { Graphs, type ScopeOnce } from './screens/Graphs';
import { History } from './screens/History';
import { Live } from './screens/Live';
import { Presets } from './screens/Presets';
import { Start } from './screens/Start';

type Tab = 'live' | 'start' | 'presets' | 'history' | 'graphs';

const tabs: Array<{ id: Tab; label: string; icon: string }> = [
  { id: 'live', label: 'Live', icon: 'M3 12h4l3-8 4 16 3-8h4' },
  { id: 'start', label: 'Start', icon: 'M7 4v16l13-8z' },
  { id: 'presets', label: 'Presets', icon: 'M4 6h10M18 6h2M4 12h2M10 12h10M4 18h8M16 18h4M14 4v4M6 10v4M12 16v4' },
  { id: 'history', label: 'History', icon: 'M12 7v5l3 2M4 12a8 8 0 1 0 2.5-5.8M4 4v4h4' },
  { id: 'graphs', label: 'Graphs', icon: 'M4 20V4M4 20h16M8 16v-5M12 16V8M16 16v-3' },
];

const names: Record<CommandType, string> = {
  pause: 'Pause', resume: 'Resume', stopTool: 'Stop tool', endBattle: 'End battle', setSpeed: 'Game speed',
  setAutoRestart: 'Auto-restart', setUpgradePreset: 'Upgrade preset', setCardPreset: 'Card preset', startRun: 'Start run', startMonitor: 'Start monitoring',
  refreshHistory: 'Refresh history',
};

function describe(command: SentCommand): string {
  const args = command.args ?? {};
  switch (command.type) {
    case 'setSpeed': return `${names.setSpeed} x${args.speed?.toFixed(1)}`;
    case 'setAutoRestart': return `${names.setAutoRestart} ${args.on ? 'on' : 'off'}`;
    case 'setUpgradePreset': case 'setCardPreset': return `${names[command.type]}: ${args.name}`;
    case 'startRun': return `Start ${args.dissonant ? 'a Dissonant run' : ''} on Tier ${args.tier}`.replace('  ', ' ');
    default: return names[command.type] ?? command.type;
  }
}

/// How the Mac and the capture stand, in a few words: shown at the top of every screen.
export function standing(data: RemoteData, now = Date.now()): { tone: 'good' | 'warn' | 'bad' | 'idle'; text: string } {
  const { agent, status } = data;
  if (!data.connected) return { tone: 'bad', text: 'No connection' };
  if (!agent?.online) return { tone: 'bad', text: 'Mac offline' + (agent?.lastSeen ? ' · seen ' + ago(agent.lastSeen, now) : '') };
  const running = !!status && status.state !== 'stopped' && (agent.capture === 'running' || agent.capture === 'starting' || agent.capture === 'stopping');
  if (!running) return { tone: 'idle', text: agent.capture === 'starting' ? 'Starting a capture' : 'No capture running' };
  const where = status.tier != null ? `Tier ${status.tier}` + (status.wave != null ? ` · Wave ${status.wave.toLocaleString()}` : '') : status.state;
  if (status.state === 'paused') return { tone: 'warn', text: 'Paused · ' + where };
  if (status.recogniserFailing) return { tone: 'warn', text: 'Reader failing · ' + where };
  return { tone: 'good', text: where };
}

function Header({ title, onStatus }: { title: string; onStatus: () => void }) {
  const { data } = useRemote();
  const now = standing(data);
  return (
    <header className="header">
      <Mark />
      <h1>{title}</h1>
      <button type="button" className={'status ' + now.tone} onClick={onStatus} aria-label={`${now.text}. Open Live`}><i /><span>{now.text}</span></button>
    </header>
  );
}

/// What became of the last few commands: pending, accepted, running, done or failed.
function Toasts() {
  const { data } = useRemote();
  const [hidden, setHidden] = useState<Set<string>>(new Set());
  const now = Date.now();
  const shown = data.commands
    .filter((command) => !hidden.has(command.id))
    .filter((command) => (command.state !== 'done' && command.state !== 'failed') || now - (command.updatedAt ?? command.createdAt) < 12_000 || command.state === 'failed' && now - command.createdAt < 120_000)
    .slice(0, 3);
  if (shown.length === 0) return null;
  return (
    <ul className="toasts" aria-live="polite">
      {shown.map((command) => (
        <li key={command.id} className={command.state}>
          <i />
          <span>{describe(command)}</span>
          <em>{command.state}</em>
          <button type="button" aria-label="dismiss" onClick={() => setHidden(new Set(hidden).add(command.id))}>×</button>
          {command.message && <p>{command.message}</p>}
        </li>
      ))}
    </ul>
  );
}

function Gate({ children }: { children: React.ReactNode }) {
  const { data, actions, user } = useRemote();
  if (data.access === 'ok') return <>{children}</>;
  return (
    <div className="gate">
      <Mark className={data.access === 'loading' ? 'waiting' : ''} />
      {data.access === 'loading' && <p>Asking the database who owns this TowerCollect…</p>}
      {data.access === 'offline' && (
        <>
          <h2>Can't reach the database</h2>
          <p>Check the phone's connection. This page tries again by itself every few seconds.</p>
        </>
      )}
      {data.access === 'unclaimed' && (
        <>
          <h2>No owner yet</h2>
          <p>The agent on the Mac has not claimed an owner. Start it (pnpm agent) now that you have signed in: the first account to sign in becomes the owner.</p>
        </>
      )}
      {data.access === 'denied' && (
        <>
          <h2>This account is not the owner of this TowerCollect</h2>
          <p>Only the owner's account may see it. If this is a new set-up, the agent on the Mac may not have claimed an owner yet: start it and this page tries again by itself.</p>
        </>
      )}
      {user?.email && <p className="who">{user.email}</p>}
      <button type="button" className="button" onClick={actions.signOut}>Sign out</button>
    </div>
  );
}

export function App({ remote }: { remote: Remote }) {
  const [tab, setTab] = useState<Tab>('live');
  const [show, setShow] = useState<DashShow | null>(null);
  const scopeOnce = useRef<ScopeOnce | null>(null);

  // A run opened from History: the All runs view has it as a row, and the row is opened, as
  // Enter does in the terminal. (The run's id goes too, for an agent that opens runs by id.)
  const openRun = (run: RunSummary) => {
    const hello = remote.data.viewer.hello ?? remote.data.hello;
    const runsView = hello?.groups.flatMap((group) => group.views).find((view) => view.long === 'All runs');
    const oldestFirst = [...remote.data.history].sort((a, b) => a.started - b.started);
    const pick = Math.max(0, oldestFirst.findIndex((each) => each.id === run.id));
    scopeOnce.current = { scope: 'open', run: run.id };
    setShow({ view: runsView?.id ?? 0, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick, seq: (show?.seq ?? 0) + 1 });
    setTab('graphs');
  };

  return (
    <RemoteContext.Provider value={remote}>
      <div className="app">
        <Gate>
          <Header title={tabs.find((each) => each.id === tab)!.label} onStatus={() => setTab('live')} />
          <main>
            {tab === 'live' && <Live />}
            {tab === 'start' && <Start />}
            {tab === 'presets' && <Presets />}
            {tab === 'history' && <History onOpen={openRun} />}
            {tab === 'graphs' && <Graphs show={show} setShow={setShow} scopeOnce={scopeOnce} />}
          </main>
          <Toasts />
          <nav className="tabbar" aria-label="screens">
            {tabs.map((each) => (
              <button key={each.id} type="button" className={tab === each.id ? 'on' : ''} onClick={() => setTab(each.id)} aria-current={tab === each.id ? 'page' : undefined}>
                <svg viewBox="0 0 24 24" aria-hidden="true"><path d={each.icon} /></svg>
                <span>{each.label}</span>
              </button>
            ))}
          </nav>
        </Gate>
      </div>
    </RemoteContext.Provider>
  );
}
