// What the screens are drawn from, and what they may ask for. Two things fill it: the Firebase
// database (firebaseRemote.ts), or a kept stream of the dashboard's frames (fixtureRemote.ts).

import { createContext, useContext } from 'react';
import type {
  AgentState, Catalog, Command, CommandArgs, CommandType, DashDetail, DashHello, DashPanels, DashShow, DashStatus,
  DashViewFrame, RemoteEvent, RemoteStatus, RunSummary, ViewRequest, WidgetSummary,
} from '@towercollect/protocol';
import type { BuildStep } from '@towercollect/protocol/builds';
import type { ChangesAt } from '@towercollect/protocol/changes';

/// "ok": this account has been let in. "denied": it has not. "unverified": its email address has
/// yet to be shown to be its own. "offline": the database could not be reached to ask.
export type Access = 'loading' | 'ok' | 'denied' | 'unverified' | 'offline';

export interface SentCommand extends Command { id: string }

/// The frames of what the Graphs screen asked for: of its own battle and run.
export interface ViewerFrames {
  view?: DashViewFrame;
  detail?: DashDetail;
  status?: DashStatus;
  hello?: DashHello;
  panels?: DashPanels;
}

/// The phone's game speed widget: whether it is on a home screen, whether it may change the speed,
/// and whether it ever could (an account that signs in with Google).
export interface SpeedWidget {
  placed: boolean;
  allowed: boolean;
  possible: boolean;
}

export interface RemoteData {
  access: Access;
  connected: boolean;
  agent: AgentState | null;
  status: RemoteStatus | null;
  hello: DashHello | null;
  dashStatus: DashStatus | null;
  panels: DashPanels | null;
  catalog: Catalog | null;
  /// The run's events that are news, the newest last (the phone's: the Mac app has its own list).
  events?: RemoteEvent[];
  /// The newest first.
  history: RunSummary[];
  /// Whether the history has been heard at all (an empty one is then no runs, not no answer yet).
  historyLoaded: boolean;
  /// What was raised in the account between its battles, the oldest first: the Mac app's alone.
  changes?: ChangesAt[];
  /// What each battle was played with, the oldest first: the Mac app's alone.
  builds?: BuildStep[];
  /// Today's and the week's totals, as the widgets show them.
  widget: WidgetSummary | null;
  /// Null in a browser, and until it is known.
  speedWidget: SpeedWidget | null;
  /// This phone's commands, the newest first.
  commands: SentCommand[];
  viewer: ViewerFrames;
  /// How far the database's clock is ahead of the phone's (milliseconds): the agent's times are the
  /// database's. Nought until it is known.
  clockOffset: number;
}

/// How long a command is waited for: the Mac that took it may have gone before it could answer.
export const waitMs = 5 * 60_000;

/// Whether a command has yet to be answered, and may still be.
export function stillWaiting(command: SentCommand, now = Date.now()): boolean {
  return command.state !== 'done' && command.state !== 'failed' && now - command.createdAt < waitMs;
}

/// Whether something asked of the Mac has yet to be answered: its control waits where it was pressed, in both apps
/// (the phone's since 2026-12-28; until then only a toast said that Pause was sent, and it could be sent twice).
export function waitingFor(commands: SentCommand[], type: CommandType): boolean {
  return commands.some((command) => command.type === type && stillWaiting(command));
}

/// A step to another battle or run: `run` is the one to open by its id, `at` the row picked.
export interface Step {
  scope: NonNullable<ViewRequest['scope']>;
  run?: string;
  at?: DashShow;
}

export interface RemoteActions {
  send(type: CommandType, args?: CommandArgs): void;
  /// Asks for a view, and for a step to another battle or run on the way to it.
  requestView(show: DashShow, step?: Step): void;
  /// Nobody is looking at the graphs: nothing more is to be sent for them.
  leaveView(): void;
  /// Sends the email that shows the address to be this account's, again.
  verifyAgain(): void;
  /// Lets the game speed widget change the speed. Rejects with why it could not be.
  allowSpeedWidget(): Promise<void>;
  /// The game speed widget may change it no more, until it is let again.
  stopSpeedWidget(): Promise<void>;
  signOut(): void;
}

export const emptyData: RemoteData = {
  access: 'loading', connected: false, agent: null, status: null, hello: null, dashStatus: null, panels: null,
  catalog: null, history: [], historyLoaded: false, widget: null, speedWidget: null, commands: [], viewer: {},
  clockOffset: 0,
};

export interface Remote { data: RemoteData; actions: RemoteActions; user: { name: string | null; email: string | null } | null }

export const RemoteContext = createContext<Remote | null>(null);

export function useRemote(): Remote {
  const remote = useContext(RemoteContext);
  if (!remote) throw new Error('no remote');
  return remote;
}

/// A frame kept in the database as its line of JSON.
export function parseFrame<T>(line: unknown): T | undefined {
  if (typeof line !== 'string' || line === '') return undefined;
  try {
    return JSON.parse(line) as T;
  } catch {
    return undefined;
  }
}

/// Frames read as they are heard, where a line heard again gives what it gave before: the screens
/// are handed the same object, and have nothing to draw again for it. (A snapshot of the frames
/// comes whole each time one of them changes.)
export function frameReader() {
  const kept = new Map<string, { line: unknown; value: unknown }>();
  return <T,>(place: string, line: unknown): T | undefined => {
    const before = kept.get(place);
    if (before && before.line === line) return before.value as T | undefined;
    const value = parseFrame<T>(line);
    kept.set(place, { line, value });
    return value;
  };
}

/// The database drops empty lists: a list that should be there is put back.
export function list<T>(value: T[] | Record<string, T> | null | undefined): T[] {
  if (!value) return [];
  return Array.isArray(value) ? value.filter((each) => each != null) : Object.values(value);
}

/// The catalog as the screens read it, from the database or from the agent's own tree: a list is a list however it was
/// kept, and what is absent is null. One reader for both since 2026-12-27: each had its own, a list of the catalog's
/// fields, and the presets' perks (in the catalog since 2026-12-25) were in neither, so that both apps said of every
/// upgrade preset that it names no perks, and never how the tool's setting of them went.
export function catalogOf(value: Partial<Catalog> | null): Catalog | null {
  if (!value) return null;
  const perks = list(value.upgradePresetPerks).map((each) => ({ preset: each.preset, ban: list(each.ban), rank: list(each.rank) }));
  return {
    cardPresets: list(value.cardPresets), cardPreset: value.cardPreset ?? null,
    workshopPresets: list(value.workshopPresets), workshopPreset: value.workshopPreset ?? null, upgradePresets: list(value.upgradePresets),
    upgradePresetPerks: perks.length > 0 ? perks : null, dissonantPresets: value.dissonantPresets ?? null,
    tier: value.tier ?? null, updatedAt: value.updatedAt ?? 0,
    tournament: value.tournament ? { ...value.tournament, results: list(value.tournament.results) } : null, tournamentEntry: value.tournamentEntry === true, account: value.account ?? null,
  };
}

export function deviceId(): string {
  const key = 'towercollect.device';
  let id = localStorage.getItem(key);
  if (!id) {
    id = 'd' + Math.random().toString(36).slice(2, 10) + Date.now().toString(36);
    localStorage.setItem(key, id);
  }
  return id;
}
