// The screens' data from the Firebase database, and their asking written to it.

import { useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, sendEmailVerification, type User } from 'firebase/auth';
import {
  get, limitToLast, onDisconnect, onValue, orderByChild, push, query, ref, remove, serverTimestamp, set, update, type DatabaseReference,
} from 'firebase/database';
import {
  accountRoot, branch, type AgentState, type Catalog, type Command, type DashDetail, type DashHello, type DashPanels, type DashStatus,
  type DashViewFrame, type RemoteEvent, type RemoteStatus, type RunSummary, type ViewRequest, type WidgetSummary,
} from '@towercollect/protocol';
import { allowSpeedWidget, auth, database, leaveSpeedWidget, pushToken, signOut, speedWidget, stopSpeedWidget, updateWidgets } from './firebase';
import { deviceId, emptyData, frameReader, list, type Remote, type RemoteActions, type RemoteData, type SentCommand } from './remote';

export function useUser(): User | null | undefined {
  const [user, setUser] = useState<User | null | undefined>(undefined);
  useEffect(() => onAuthStateChanged(auth, setUser), []);
  return user;
}

function catalogOf(value: Partial<Catalog> | null): Catalog | null {
  if (!value) return null;
  return {
    cardPresets: list(value.cardPresets), cardPreset: value.cardPreset ?? null,
    workshopPresets: list(value.workshopPresets), workshopPreset: value.workshopPreset ?? null, upgradePresets: list(value.upgradePresets), dissonantPresets: value.dissonantPresets ?? null,
    tier: value.tier ?? null, updatedAt: value.updatedAt ?? 0,
    tournament: value.tournament ? { ...value.tournament, results: list(value.tournament.results) } : null, tournamentEntry: value.tournamentEntry === true, account: value.account ?? null,
  };
}

function runOf(value: RunSummary): RunSummary {
  return { ...value, folders: list(value.folders), battles: list(value.battles) };
}

/// How long a command the database refused is said, as long as a failure's toast stays.
const refusedKeptMs = 120_000;

export function useFirebaseRemote(user: User | null): Remote {
  const [data, setData] = useState<RemoteData>(emptyData);
  const device = useMemo(deviceId, []);
  /// Where this account's data is: a branch of it, by its name.
  const at = useMemo(() => (path: string) => ref(database, `${accountRoot(user?.uid ?? 'nobody')}/${path}`), [user]);
  const scopeSeq = useRef(0);
  /// How far the database's clock is from the phone's, once that is known.
  const clockOffset = useRef<number | null>(null);
  /// Commands the database refused, said here alone: kept beside those it has for two minutes (each
  /// snapshot of the commands took them away at once).
  const refusedHere = useRef<SentCommand[]>([]);
  const withRefused = (commands: SentCommand[]): SentCommand[] => {
    const since = Date.now() + (clockOffset.current ?? 0) - refusedKeptMs;
    refusedHere.current = refusedHere.current.filter((command) => command.createdAt > since);
    return refusedHere.current.length === 0 ? commands : [...refusedHere.current, ...commands].sort((a, b) => b.createdAt - a.createdAt);
  };
  /// What the Graphs screen last asked for, while it is open: asked again when the app is shown again.
  const asked = useRef<Record<string, unknown> | null>(null);
  /// Signing out: what is still heard meanwhile is not to fill the widgets again.
  const leaving = useRef(false);

  useEffect(() => {
    setData(emptyData);
    leaving.current = false;
    if (!user) return;
    let ended = false;
    const stops: Array<() => void> = [];
    const frame = frameReader();
    const patch = (part: Partial<RemoteData>) => { if (!ended) setData((before) => ({ ...before, ...part })); };
    const watch = <T,>(place: DatabaseReference | ReturnType<typeof query>, take: (value: T | null) => void) => {
      heard.push(onValue(place, (snapshot) => take(snapshot.val() as T | null), shutOut));
    };
    // Shut out while it looked on: nothing more is heard, and it is asked again in a while.
    const heard: Array<() => void> = [];
    const quiet = () => { for (const stop of heard.splice(0)) stop(); };
    const shutOut = () => {
      if (ended || heard.length === 0) return;
      quiet();
      patch({ access: 'denied' });
      again = setTimeout(ask, 8000);
    };
    stops.push(quiet);

    stops.push(onValue(ref(database, '.info/connected'), (snapshot) => patch({ connected: snapshot.val() === true })));
    stops.push(onValue(ref(database, '.info/serverTimeOffset'), (snapshot) => {
      clockOffset.current = Number(snapshot.val()) || 0;
      patch({ clockOffset: clockOffset.current });
    }));

    // An account that has not been let in is refused its own data: it is asked again, as it may
    // be let in at any time (or show its email address to be its own).
    let again: ReturnType<typeof setTimeout> | undefined;
    const ask = () => {
      get(at(branch.agent)).then(
        () => {
          if (ended) return;
          patch({ access: 'ok' });
          listen();
        },
        async (failure) => {
          if (ended) return;
          // Refused is one thing; not reached (no network, the database away) is another.
          const refused = /permission[_ ]denied/i.test(String((failure as { code?: string })?.code ?? '') + ' ' + String((failure as Error)?.message ?? ''));
          patch({ access: !refused ? 'offline' : user.emailVerified ? 'denied' : 'unverified' });
          // The link in the email is opened elsewhere: the account is looked at again, and its
          // token with it, which is what the database goes by.
          let shown = false;
          if (refused && !user.emailVerified) {
            await user.reload().catch(() => {});
            shown = user.emailVerified;
            if (shown) await user.getIdToken(true).catch(() => {});
            if (ended) return;
          }
          again = setTimeout(ask, shown ? 0 : refused ? 8000 : 4000);
        },
      );
    };
    // The agent sends the dashboard's frames only while a phone is looking: this one says when it is.
    const here = at(`${branch.devices}/${device}`);
    const request = at(`${branch.views}/${device}/request`);
    const present = () => {
      const shown = document.visibilityState !== 'hidden';
      update(here, { online: shown, seenAt: serverTimestamp() }).catch(() => {});
      if (shown) void speedWidget(user, device, clockOffset.current ?? 0).then((standing) => patch({ speedWidget: standing }));
      if (!shown) remove(request).catch(() => {});
      else if (asked.current) set(request, { ...asked.current, updatedAt: serverTimestamp() }).catch(() => {});
    };
    const listen = () => {
      onDisconnect(here).update({ online: false }).catch(() => {});
      onDisconnect(request).remove().catch(() => {});
      // (Said again each time the connection comes back: the server has by then marked it away.)
      heard.push(onValue(ref(database, '.info/connected'), (snapshot) => {
        if (snapshot.val() !== true) return;
        onDisconnect(here).update({ online: false }).catch(() => {});
        onDisconnect(request).remove().catch(() => {});
        present();
      }));
      document.addEventListener('visibilitychange', present);
      // The agent sends its notifications (a battle ended, the capture stopped) to this token.
      pushToken().then((token) => {
        if (token) update(here, { token }).catch(() => {});
      });
      heard.push(() => {
        document.removeEventListener('visibilitychange', present);
        update(here, { online: false }).catch(() => {});
      });
      watch<AgentState>(at(branch.agent), (agent) => patch({ agent }));
      watch<RemoteStatus>(at(branch.status), (status) => patch({ status }));
      watch<Record<string, string>>(at(branch.dash), (dash) => patch({
        hello: frame<DashHello>('hello', dash?.hello) ?? null,
        dashStatus: frame<DashStatus>('status', dash?.status) ?? null,
        panels: frame<DashPanels>('panels', dash?.panels) ?? null,
      }));
      watch<Partial<Catalog>>(at(branch.catalog), (catalog) => patch({ catalog: catalogOf(catalog) }));
      watch<Record<string, RunSummary>>(at(branch.history), (history) => patch({
        history: Object.values(history ?? {}).map(runOf).sort((a, b) => b.started - a.started), historyLoaded: true,
      }));
      // (For what is said on coming back to the app: away.ts.)
      watch<Record<string, RemoteEvent>>(query(at(branch.events), limitToLast(100)), (events) => patch({ events: Object.values(events ?? {}).sort((a, b) => a.at - b.at) }));
      watch<WidgetSummary>(at(branch.widget), (widget) => {
        patch({ widget });
        if (widget && !leaving.current) void updateWidgets(widget);
      });
      watch<Record<string, Command>>(query(at(branch.commands), orderByChild('createdAt'), limitToLast(30)), (commands) => patch({
        commands: withRefused(Object.entries(commands ?? {})
          .map(([id, command]): SentCommand => ({ ...command, id }))
          .filter((command) => command.device === device)
          .sort((a, b) => b.createdAt - a.createdAt)),
      }));
      watch<Record<string, string>>(at(`${branch.views}/${device}/frame`), (viewed) => patch({
        viewer: {
          view: frame<DashViewFrame>('viewer.view', viewed?.view), detail: frame<DashDetail>('viewer.detail', viewed?.detail),
          status: frame<DashStatus>('viewer.status', viewed?.status), hello: frame<DashHello>('viewer.hello', viewed?.hello),
          panels: frame<DashPanels>('viewer.panels', viewed?.panels),
        },
      }));
    };
    ask();
    return () => {
      ended = true;
      if (again) clearTimeout(again);
      stops.forEach((stop) => stop());
    };
  }, [user, device, at]);

  const actions = useMemo<RemoteActions>(() => ({
    send(type, args) {
      // The rules take a command only as it is first written: pending, and stamped by the server.
      const command: Record<string, unknown> = { type, createdAt: serverTimestamp(), state: 'pending', device };
      // (Cut off from the database, the phone keeps this and sends it when it is back, stamped then:
      // the Mac is told when it was tapped, so that it does not do it an hour late.)
      // (By the database's clock where the phone has heard it; else by the phone's own, which is
      // near enough: a command that does not say is refused, by the rules and by the agent.)
      command.askedAt = Math.round(Date.now() + (clockOffset.current ?? 0));
      if (args && Object.keys(args).length > 0) command.args = args;
      push(at(branch.commands), command).catch(() => {
        // (On the database's clock, as the commands it holds are.)
        const stamp = Date.now() + (clockOffset.current ?? 0);
        const refused: SentCommand = { id: 'refused' + stamp, type, args, createdAt: stamp, updatedAt: stamp, state: 'failed', message: 'The database refused the command.', device };
        refusedHere.current = [refused, ...refusedHere.current];
        setData((before) => ({ ...before, commands: [refused, ...before.commands] }));
      });
    },
    requestView(show, step) {
      const request: ViewRequest = { show, updatedAt: Date.now() };
      if (step) {
        scopeSeq.current += 1;
        request.scope = step.scope;
        request.scopeSeq = Date.now() * 10 + (scopeSeq.current % 10);
        if (step.run !== undefined) request.run = step.run;
        if (step.at !== undefined) request.at = step.at;
      }
      // Asked again later (the app shown again), it is the view alone: a step is taken once.
      asked.current = { show };
      set(at(`${branch.views}/${device}/request`), { ...request, updatedAt: serverTimestamp() }).catch(() => {});
    },
    leaveView() {
      asked.current = null;
      remove(at(`${branch.views}/${device}/request`)).catch(() => {});
    },
    verifyAgain() {
      if (user) void sendEmailVerification(user).catch(() => {});
    },
    async allowSpeedWidget() {
      const standing = await allowSpeedWidget();
      setData((before) => ({ ...before, speedWidget: standing }));
    },
    async stopSpeedWidget() {
      const standing = await stopSpeedWidget();
      setData((before) => ({ ...before, speedWidget: standing }));
    },
    /// The phone is nobody's after this: it is sent no more alerts, and its widgets are emptied.
    signOut() {
      leaving.current = true;
      const here = at(`${branch.devices}/${device}`);
      const gone = Promise.all([onDisconnect(here).cancel(), remove(here), remove(at(`${branch.views}/${device}`)), updateWidgets({}), leaveSpeedWidget()]);
      // (Not waited for long: there may be no connection to say it over.)
      void Promise.race([gone, new Promise((done) => setTimeout(done, 2000))]).catch(() => {}).then(signOut);
    },
  }), [device, at, user]);

  return { data, actions, user: user ? { name: user.displayName, email: user.email } : null };
}
