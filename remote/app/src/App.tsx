import { useEffect, useRef, useState } from 'react';
import type { CommandType, DashShow, RunSummary } from '@towercollect/protocol';
import { speedText } from './blocks/format';
import { collectRows } from './collect';
import { commandWords } from './labels';
import { openedEvent, openedOn } from './native';
import { RemoteContext, useRemote, type Remote, type SentCommand } from './remote';
import { situation, standing } from './standing';
import { Mark } from './ui';
import { Graphs, type ScopeOnce } from './screens/Graphs';
import { History } from './screens/History';
import { Live } from './screens/Live';
import { Presets } from './screens/Presets';
import { Start } from './screens/Start';

export { standing } from './standing';

export type Tab = 'live' | 'start' | 'presets' | 'history' | 'graphs';

const tabs: Array<{ id: Tab; label: string; icon: string }> = [
  { id: 'live', label: 'Live', icon: 'M3 12h4l3-8 4 16 3-8h4' },
  { id: 'start', label: 'Start', icon: 'M7 4v16l13-8z' },
  { id: 'presets', label: 'Presets', icon: 'M4 6h10M18 6h2M4 12h2M10 12h10M4 18h8M16 18h4M14 4v4M6 10v4M12 16v4' },
  { id: 'history', label: 'History', icon: 'M12 7v5l3 2M4 12a8 8 0 1 0 2.5-5.8M4 4v4h4' },
  { id: 'graphs', label: 'Graphs', icon: 'M4 20V4M4 20h16M8 16v-5M12 16V8M16 16v-3' },
];

const names: Record<CommandType, string> = {
  pause: 'Pause', resume: 'Resume', stopTool: 'Stop tool', endBattle: 'End battle', setSpeed: 'Game speed',
  setAutoRestart: 'Auto-restart', setUpgradePreset: 'Upgrade preset', setCardPreset: 'Card preset', setCollect: 'Switch', startRun: 'Start run', startMonitor: 'Start monitoring',
  refreshHistory: 'Refresh history',
};

function describe(command: SentCommand): string {
  const args = command.args ?? {};
  switch (command.type) {
    case 'setSpeed': return `${names.setSpeed} ${args.speed != null ? speedText(args.speed) : ''}`.trim();
    case 'setAutoRestart': return `${names.setAutoRestart} ${args.on ? 'on' : 'off'}`;
    case 'setCollect': return `${collectRows.find((row) => row.id === args.what)?.name ?? names.setCollect} ${args.on ? 'on' : 'off'}`;
    case 'setUpgradePreset': case 'setCardPreset': return `${names[command.type]}: ${args.name}`;
    case 'startRun': return `Start ${args.dissonant ? 'Dissonant ' : ''}Tier ${args.tier}`;
    default: return names[command.type] ?? command.type;
  }
}

/// Where one is, and how the Mac and the capture stand. On Live the screen itself says how the
/// capture stands, so the header says only which Mac it is and whether it is there.
function Header({ title, live, onStatus }: { title: string; live: boolean; onStatus: () => void }) {
  const { data } = useRemote();
  const now = standing(data);
  const online = situation(data).online;
  return (
    <header className="header">
      <Mark />
      <h1>{title}</h1>
      {live
        ? data.agent?.host && <span className={'host ' + (online ? 'good' : 'bad')}><i className="dot" /><span>{data.agent.host}</span></span>
        : <button type="button" className={'status ' + now.tone} onClick={onStatus} aria-label={`${now.text}. Open Live`}><i className="dot" /><span>{now.text}</span></button>}
    </header>
  );
}

/// What became of the last few commands: sent, received, working, done or failed.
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
          <i className="dot" />
          <span>{describe(command)}</span>
          <em>{commandWords[command.state]}</em>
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

export function App({ remote, initialTab = 'live' }: { remote: Remote; initialTab?: Tab }) {
  const [tab, setTab] = useState<Tab>(initialTab);
  const [show, setShow] = useState<DashShow | null>(null);
  const scopeOnce = useRef<ScopeOnce | null>(null);

  // A home-screen widget opens the app on its own screen: the stats widget on History, the run
  // widget on Live. Asked once as the app starts, and again when the phone says a widget was
  // tapped with the app already open.
  useEffect(() => {
    let gone = false;
    const take = () => {
      void openedOn().then((asked) => {
        const wanted = tabs.find((each) => each.id === asked);
        if (wanted && !gone) setTab(wanted.id);
      });
    };
    take();
    window.addEventListener(openedEvent, take);
    return () => { gone = true; window.removeEventListener(openedEvent, take); };
  }, []);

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
          <Header title={tabs.find((each) => each.id === tab)!.label} live={tab === 'live'} onStatus={() => setTab('live')} />
          <main>
            {tab === 'live' && <Live go={setTab} />}
            {tab === 'start' && <Start onStarted={() => setTab('live')} />}
            {tab === 'presets' && <Presets />}
            {tab === 'history' && <History onOpen={openRun} />}
            {tab === 'graphs' && <Graphs show={show} setShow={setShow} scopeOnce={scopeOnce} />}
          </main>
          <Toasts />
          <nav className="tabbar" aria-label="screens">
            <div className="dock">
              {tabs.map((each) => (
                <button key={each.id} type="button" className={tab === each.id ? 'on' : ''} onClick={() => setTab(each.id)} aria-current={tab === each.id ? 'page' : undefined}>
                  <i><svg viewBox="0 0 24 24" aria-hidden="true"><path d={each.icon} /></svg></i>
                  <span>{each.label}</span>
                </button>
              ))}
            </div>
          </nav>
        </Gate>
      </div>
    </RemoteContext.Provider>
  );
}
