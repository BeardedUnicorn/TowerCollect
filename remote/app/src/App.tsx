import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { buildSaid, type DashShow, type RemoteEvent, type RunSummary } from '@towercollect/protocol';
import { AlertSettings } from './AlertSettings';
import { AwayCard } from './AwayCard';
import { useAway, type Stretch } from './away';
import { openedEvent, openedOn } from './native';
import { plansOf } from './plans';
import { RemoteContext, useRemote, type Remote, type Step } from './remote';
import { situation, standing } from './standing';
import { signInTrouble } from './signInWords';
import { GoogleLogo, Mark, Notice, Sheet, useDismiss } from './ui';
import { Toasts } from './Toasts';
import { Graphs } from './screens/Graphs';
import { History, type HistoryPlace } from './screens/History';
import { Live } from './screens/Live';
import { Start, useRestartKept } from './screens/Start';

export { standing } from './standing';

export type Tab = 'live' | 'start' | 'history' | 'graphs';

const tabs: Array<{ id: Tab; label: string; icon: string }> = [
  { id: 'live', label: 'Live', icon: 'M3 12h4l3-8 4 16 3-8h4' },
  { id: 'start', label: 'Start', icon: 'M7 4v16l13-8z' },
  { id: 'history', label: 'History', icon: 'M12 7v5l3 2M4 12a8 8 0 1 0 2.5-5.8M4 4v4h4' },
  { id: 'graphs', label: 'Graphs', icon: 'M4 20V4M4 20h16M8 16v-5M12 16V8M16 16v-3' },
];

/// Whose app this is, behind a button: the account, its Mac, and the way out.
function Account({ onSpeedWidget }: { onSpeedWidget: () => void }) {
  const { data, actions, user } = useRemote();
  const [open, setOpen] = useState(false), [alerts, setAlerts] = useState(false);
  const host = data.agent?.host, plans = plansOf(data.agent), online = situation(data).online;
  return (
    <>
      <button type="button" className="account" aria-label="Account" onClick={() => setOpen(true)}>
        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8M4.5 20a7.5 7.5 0 0 1 15 0" /></svg>
      </button>
      <Sheet open={open} onClose={() => setOpen(false)} label="account">
        <div>
          <h3>{user?.email ?? 'Signed in'}</h3>
          {host && <p className="note">{situation(data).online ? `Connected to ${host}.` : `${host} can't be reached.`} The Mac has to be signed in to the same account.</p>}
        </div>
        {plans.known && <button type="button" className="button wide" onClick={() => { setOpen(false); setAlerts(true); }}>Alerts and quiet hours</button>}
        {data.speedWidget?.placed && data.speedWidget.possible && !data.speedWidget.allowed && (
          <button type="button" className="button wide" onClick={() => { setOpen(false); onSpeedWidget(); }}>Set up the game speed widget</button>
        )}
        {data.speedWidget?.allowed && (
          <button type="button" className="button wide" onClick={() => void actions.stopSpeedWidget().catch(() => {})}>Turn off the game speed widget</button>
        )}
        <p className="note">This app: {buildSaid(__APP_BUILD__)}</p>
        <p>If you sign out, this phone gets no more alerts and its widgets are emptied.</p>
        <div className="sheet-buttons">
          <button type="button" className="button" onClick={() => setOpen(false)}>Close</button>
          <button type="button" className="button bad" onClick={() => { setOpen(false); actions.signOut(); }}>Sign out</button>
        </div>
      </Sheet>
      <Sheet open={alerts} onClose={() => setAlerts(false)} label="alerts">
        <div><h3>Alerts</h3><p className="note">{online ? 'The same on the Mac and on every phone.' : 'The Mac can\'t be reached: it has to be, to change them.'}</p></div>
        <AlertSettings phone choices={plans.alerts} online={online} onChange={(next) => actions.send('setAlerts', { alerts: next })} />
        <button type="button" className="button wide" onClick={() => setAlerts(false)}>Done</button>
      </Sheet>
    </>
  );
}

/// Lets the game speed widget change the speed. It works with the app closed, where the page's
/// sign-in is out of its reach: the phone signs in for it, once.
function SpeedWidgetSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { data, actions, user } = useRemote();
  const [busy, setBusy] = useState(false);
  const [trouble, setTrouble] = useState<string | null>(null);
  const allowed = data.speedWidget?.allowed === true;
  const close = () => { setTrouble(null); onClose(); };
  const allow = async () => {
    setBusy(true);
    setTrouble(null);
    try {
      await actions.allowSpeedWidget();
    } catch (problem) {
      setTrouble(signInTrouble(problem));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Sheet open={open} onClose={close} label="game speed widget">
      <h3>{allowed ? 'The widget is ready' : 'Change the speed from the home screen'}</h3>
      <p>{allowed
        ? 'Pick a speed with − and +, then tap Set. Nothing changes in the game until you do.'
        : `The game speed widget works with the app closed, so it needs its own Google sign-in, once. Use ${user?.email ?? 'the same account'}.`}</p>
      {trouble && <Notice tone="bad">{trouble}</Notice>}
      {!allowed && (
        <button type="button" className={'google' + (busy ? ' pressed' : '')} disabled={busy} aria-busy={busy} onClick={() => void allow()}>
          <GoogleLogo /><span>Sign in with Google</span>
        </button>
      )}
      <button type="button" className="button wide" onClick={close}>{allowed ? 'Close' : 'Not now'}</button>
    </Sheet>
  );
}

/// Where one is, and how the Mac and the capture stand. On Live the screen itself says how they
/// stand, so the account is there instead.
function Header({ title, live, onStatus, onSpeedWidget }: { title: string; live: boolean; onStatus: () => void; onSpeedWidget: () => void }) {
  const { data } = useRemote();
  const now = standing(data);
  return (
    <header className="header">
      <Mark />
      <h1>{title}</h1>
      {live
        ? <Account onSpeedWidget={onSpeedWidget} />
        : <button type="button" className={'status ' + now.tone} onClick={onStatus} aria-label={`${now.text}. Open Live`}><i className="dot" /><span>{now.text}</span></button>}
    </header>
  );
}

function Gate({ children }: { children: React.ReactNode }) {
  const { data, actions, user } = useRemote();
  if (data.access === 'ok') return <>{children}</>;
  return (
    <div className="gate">
      <Mark className={data.access === 'loading' ? 'waiting' : ''} />
      {data.access === 'loading' && <p>Asking the database for your runs…</p>}
      {data.access === 'offline' && (
        <>
          <h2>Can't reach the database</h2>
          <p>Check the phone's connection. This page tries again by itself every few seconds.</p>
        </>
      )}
      {data.access === 'unverified' && (
        <>
          <h2>Check your email</h2>
          <p>A link is on its way to you. Open it to show the address is yours, then come back: this page goes on by itself.</p>
          <button type="button" className="button solid" onClick={actions.verifyAgain}>Send it again</button>
        </>
      )}
      {data.access === 'denied' && (
        <>
          <h2>This account has not been let in</h2>
          <p>The owner of this TowerCollect lets people in from the Mac, with a command in Terminal in the TowerCollect folder: <code>pnpm agent --invite {user?.email ?? 'your email'}</code>. This page goes on by itself once that is done.</p>
        </>
      )}
      {user?.email && <p className="who">{user.email}</p>}
      <button type="button" className="button" onClick={actions.signOut}>Sign out</button>
    </div>
  );
}

const noEvents: RemoteEvent[] = [];

export function App({ remote, initialTab = 'live', awayFor }: { remote: Remote; initialTab?: Tab; awayFor?: Stretch }) {
  const [tab, setTab] = useState<Tab>(initialTab);
  const [show, setShow] = useState<DashShow | null>(null);
  const stepOnce = useRef<Step | null>(null);
  // Where one was in History, and how far down: a run is opened in Graphs and come back from. The other screens
  // are opened at their top.
  const [place, setPlace] = useState<HistoryPlace>({ open: null, all: false });
  const main = useRef<HTMLElement>(null), down = useRef(0);
  useLayoutEffect(() => { if (main.current) main.current.scrollTop = tab === 'history' ? down.current : 0; }, [tab]);
  // Graphs opened on a run from History: the phone's Back goes back there. Opened by its tab, Back leaves the app.
  const [fromHistory, setFromHistory] = useState(false);
  useEffect(() => { if (tab !== 'graphs') setFromHistory(false); }, [tab]);
  useDismiss(fromHistory && tab === 'graphs', () => setTab('history'));
  const [speedWidget, setSpeedWidget] = useState(false);
  useRestartKept(situation(remote.data).status, plansOf(remote.data.agent).queue.entries.length > 0);
  const away = useAway(remote.data.history, remote.data.events ?? noEvents, awayFor);

  // A home-screen widget opens the app on its own screen: the stats widget on History, the run
  // widget on Live. Asked once as the app starts, and again when the phone says a widget was
  // tapped with the app already open.
  useEffect(() => {
    let gone = false;
    const take = () => {
      void openedOn().then((asked) => {
        const wanted = tabs.find((each) => each.id === asked);
        if (wanted && !gone) setTab(wanted.id);
        // The speed widget, yet to be let change the speed, asks for that.
        if (asked === 'speed' && !gone) {
          setTab('live');
          setSpeedWidget(true);
        }
      });
    };
    take();
    window.addEventListener(openedEvent, take);
    return () => { gone = true; window.removeEventListener(openedEvent, take); };
  }, []);

  // A run opened from History: Graphs opens on it, at whichever view the tool shows first.
  const openRun = (run: RunSummary) => {
    stepOnce.current = { scope: 'open', run: run.id };
    setShow(null);
    setFromHistory(true);
    setTab('graphs');
  };

  return (
    <RemoteContext.Provider value={remote}>
      <div className="app">
        <Gate>
          <Header title={tabs.find((each) => each.id === tab)!.label} live={tab === 'live'} onStatus={() => setTab('live')} onSpeedWidget={() => setSpeedWidget(true)} />
          <main ref={main} onScroll={(event) => { if (tab === 'history') down.current = event.currentTarget.scrollTop; }}>
            {tab === 'live' && away.report && <AwayCard report={away.report} onDismiss={away.dismiss} onHistory={() => setTab('history')} />}
            {tab === 'live' && <Live go={setTab} />}
            {tab === 'start' && <Start onStarted={() => setTab('live')} />}
            {tab === 'history' && <History onOpen={openRun} place={place} onPlace={setPlace} />}
            {tab === 'graphs' && <Graphs show={show} setShow={setShow} stepOnce={stepOnce} />}
          </main>
          <Toasts />
          <SpeedWidgetSheet open={speedWidget && remote.data.speedWidget !== null} onClose={() => setSpeedWidget(false)} />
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
