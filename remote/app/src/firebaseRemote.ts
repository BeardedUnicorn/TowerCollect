// The screens' data from the Firebase database, and their asking written to it.

import { useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, type User } from 'firebase/auth';
import {
  get, limitToLast, onDisconnect, onValue, orderByChild, push, query, ref, remove, serverTimestamp, set, update, type DatabaseReference,
} from 'firebase/database';
import {
  paths, type AgentState, type Catalog, type Command, type DashDetail, type DashHello, type DashPanels, type DashStatus,
  type DashViewFrame, type RemoteStatus, type RunSummary, type ViewRequest, type WidgetSummary,
} from '@towercollect/protocol';
import { auth, database, pushToken, signOut, updateWidgets } from './firebase';
import { deviceId, emptyData, list, parseFrame, type Remote, type RemoteActions, type RemoteData, type SentCommand } from './remote';

export function useUser(): User | null | undefined {
  const [user, setUser] = useState<User | null | undefined>(undefined);
  useEffect(() => onAuthStateChanged(auth, setUser), []);
  return user;
}

function catalogOf(value: Partial<Catalog> | null): Catalog | null {
  if (!value) return null;
  return {
    cardPresets: list(value.cardPresets), cardPreset: value.cardPreset ?? null, upgradePresets: list(value.upgradePresets),
    tier: value.tier ?? null, updatedAt: value.updatedAt ?? 0,
  };
}

function runOf(value: RunSummary): RunSummary {
  return { ...value, folders: list(value.folders), battles: list(value.battles) };
}

export function useFirebaseRemote(user: User | null): Remote {
  const [data, setData] = useState<RemoteData>(emptyData);
  const device = useMemo(deviceId, []);
  const scopeSeq = useRef(0);
  /// What the Graphs screen last asked for, while it is open: asked again when the app is shown again.
  const asked = useRef<Record<string, unknown> | null>(null);

  useEffect(() => {
    setData(emptyData);
    if (!user) return;
    let ended = false;
    const stops: Array<() => void> = [];
    const patch = (part: Partial<RemoteData>) => { if (!ended) setData((before) => ({ ...before, ...part })); };
    const watch = <T,>(at: DatabaseReference | ReturnType<typeof query>, take: (value: T | null) => void) => {
      stops.push(onValue(at, (snapshot) => take(snapshot.val() as T | null), () => patch({ access: 'denied' })));
    };

    stops.push(onValue(ref(database, '.info/connected'), (snapshot) => patch({ connected: snapshot.val() === true })));

    // The owner's uid can be read by the owner alone. An owner not yet claimed is refused as
    // another account is, so the first refusal is asked about again as the agent may claim one.
    let again: ReturnType<typeof setTimeout> | undefined;
    const ask = () => {
      get(ref(database, paths.owner)).then(
        (snapshot) => {
          if (ended) return;
          if (snapshot.val() == null) {
            patch({ access: 'unclaimed' });
            again = setTimeout(ask, 5000);
            return;
          }
          patch({ access: 'ok' });
          listen();
        },
        (failure) => {
          // Refused is one thing; not reached (no network, the database away) is another.
          const refused = /permission[_ ]denied/i.test(String((failure as { code?: string })?.code ?? '') + ' ' + String((failure as Error)?.message ?? ''));
          patch({ access: refused ? 'denied' : 'offline' });
          again = setTimeout(ask, refused ? 8000 : 4000);
        },
      );
    };
    // The agent sends the dashboard's frames only while a phone is looking: this one says when it is.
    const here = ref(database, `${paths.devices}/${device}`);
    const request = ref(database, `${paths.views}/${device}/request`);
    const present = () => {
      const shown = document.visibilityState !== 'hidden';
      update(here, { online: shown, seenAt: serverTimestamp() }).catch(() => {});
      if (!shown) remove(request).catch(() => {});
      else if (asked.current) set(request, { ...asked.current, updatedAt: serverTimestamp() }).catch(() => {});
    };
    const listen = () => {
      onDisconnect(here).update({ online: false }).catch(() => {});
      onDisconnect(request).remove().catch(() => {});
      // (Said again each time the connection comes back: the server has by then marked it away.)
      stops.push(onValue(ref(database, '.info/connected'), (snapshot) => {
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
      stops.push(() => {
        document.removeEventListener('visibilitychange', present);
        update(here, { online: false }).catch(() => {});
      });
      watch<AgentState>(ref(database, paths.agent), (agent) => patch({ agent }));
      watch<RemoteStatus>(ref(database, paths.status), (status) => patch({ status }));
      watch<Record<string, string>>(ref(database, paths.dash), (dash) => patch({
        hello: parseFrame<DashHello>(dash?.hello) ?? null,
        dashStatus: parseFrame<DashStatus>(dash?.status) ?? null,
        panels: parseFrame<DashPanels>(dash?.panels) ?? null,
      }));
      watch<Partial<Catalog>>(ref(database, paths.catalog), (catalog) => patch({ catalog: catalogOf(catalog) }));
      watch<Record<string, RunSummary>>(ref(database, paths.history), (history) => patch({
        history: Object.values(history ?? {}).map(runOf).sort((a, b) => b.started - a.started), historyLoaded: true,
      }));
      watch<WidgetSummary>(ref(database, paths.widget), (widget) => {
        patch({ widget });
        if (widget) void updateWidgets(widget);
      });
      watch<Record<string, Command>>(query(ref(database, paths.commands), orderByChild('createdAt'), limitToLast(30)), (commands) => patch({
        commands: Object.entries(commands ?? {})
          .map(([id, command]): SentCommand => ({ ...command, id }))
          .filter((command) => command.device === device)
          .sort((a, b) => b.createdAt - a.createdAt),
      }));
      watch<Record<string, string>>(ref(database, `${paths.views}/${device}/frame`), (frame) => patch({
        viewer: {
          view: parseFrame<DashViewFrame>(frame?.view), detail: parseFrame<DashDetail>(frame?.detail),
          status: parseFrame<DashStatus>(frame?.status), hello: parseFrame<DashHello>(frame?.hello),
          panels: parseFrame<DashPanels>(frame?.panels),
        },
      }));
    };
    ask();
    return () => {
      ended = true;
      if (again) clearTimeout(again);
      stops.forEach((stop) => stop());
    };
  }, [user, device]);

  const actions = useMemo<RemoteActions>(() => ({
    send(type, args) {
      // The rules take a command only as it is first written: pending, and stamped by the server.
      const command: Record<string, unknown> = { type, createdAt: serverTimestamp(), state: 'pending', device };
      if (args && Object.keys(args).length > 0) command.args = args;
      push(ref(database, paths.commands), command).catch(() => {
        setData((before) => ({
          ...before,
          commands: [{ id: 'refused' + Date.now(), type, args, createdAt: Date.now(), state: 'failed', message: 'The database refused the command.', device }, ...before.commands],
        }));
      });
    },
    requestView(show, scope, run) {
      const request: ViewRequest & { run?: string } = { show, updatedAt: Date.now() };
      if (scope) {
        scopeSeq.current += 1;
        request.scope = scope;
        request.scopeSeq = Date.now() * 10 + (scopeSeq.current % 10);
        if (run !== undefined) request.run = run;
      }
      // Asked again later (the app shown again), it is the view alone: a step is taken once.
      asked.current = { show };
      set(ref(database, `${paths.views}/${device}/request`), { ...request, updatedAt: serverTimestamp() }).catch(() => {});
    },
    leaveView() {
      asked.current = null;
      remove(ref(database, `${paths.views}/${device}/request`)).catch(() => {});
    },
    signOut() {
      void signOut();
    },
  }), [device]);

  return { data, actions, user: user ? { name: user.displayName, email: user.email } : null };
}
