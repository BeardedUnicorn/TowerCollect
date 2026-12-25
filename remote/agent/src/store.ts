// The database, as the agent uses it: every read and write goes through here, so that one that
// fails is said in the log and not lost. Paths are the branches of protocol.ts ('status',
// 'commands/-Nx1'), under the place of the account that is signed in.

import {
  get, onChildAdded, onDisconnect, onValue, push, ref, remove, serverTimestamp, set, update, type Database,
} from 'firebase/database';
import type { Log } from './log.ts';

/// What a read found: a value, nothing there, or nothing known (it could not be read). The last
/// two are not the same: a note not found was taken; one that could not be looked at may not be.
export type Read = { found: 'value'; value: unknown } | { found: 'missing' } | { found: 'error' };

/// The value read, or null when there is none or it could not be read.
export const valueOf = (read: Read): unknown => (read.found === 'value' ? read.value : null);

export interface Store {
  /// The database's own time, put in a value for it to fill in as it writes it.
  readonly stamp: unknown;
  /// What time it is by the database's clock.
  serverNow(): number;
  /// Each write says whether it was made; none throws.
  set(path: string, value: unknown): Promise<boolean>;
  update(path: string, value: object): Promise<boolean>;
  /// The key it was added under, or null when it was not.
  push(path: string, value: unknown): Promise<string | null>;
  remove(path: string): Promise<boolean>;
  /// What is there; a read that fails is said in the log, and is no value.
  read(path: string): Promise<Read>;
  /// Calls `take` with what is there now and at every change of it.
  watch(path: string, take: (value: unknown) => void): void;
  /// Calls `take` with each child there is, and each that is added.
  watchAdded(path: string, take: (key: string, value: unknown) => void): void;
  /// Calls `take` with whether the database is reached, as that changes.
  onConnected(take: (up: boolean) => void): void;
  /// What the database is to write by itself when this connection drops.
  onAway(path: string, value: object): void;
}

const words = (problem: unknown) => (problem instanceof Error ? problem.message : String(problem));

/// What is under `root`, as the account that is signed in may read and write it. `shutOut` is
/// told when the database will no longer have the account read it.
export function databaseStore(db: Database, root: string, log: Log, shutOut: () => void): Store {
  let offset = 0;
  onValue(ref(db, '.info/serverTimeOffset'), (snapshot) => { offset = Number(snapshot.val()) || 0; });
  const at = (path: string) => ref(db, `${root}/${path}`);
  // A command's id, a frame's phone: the same trouble with each is one trouble.
  const named = (path: string) => path.split('/')[0];
  const tried = async <T>(what: string, doing: () => Promise<T>): Promise<T | null> => {
    try {
      return await doing();
    } catch (problem) {
      log.warn('database', `The database did not ${what}: ${words(problem)}`);
      return null;
    }
  };
  const made = async (what: string, doing: () => Promise<unknown>) => (await tried(what, async () => { await doing(); return true; })) === true;
  const lost = (path: string) => (problem: Error) => {
    log.warn('database', `The account may no longer read "${named(path)}" in the database: ${words(problem)}`);
    shutOut();
  };
  return {
    stamp: serverTimestamp(),
    serverNow: () => Date.now() + offset,
    set: (path, value) => made(`take a write to "${named(path)}"`, () => set(at(path), value)),
    update: (path, value) => made(`take a change to "${named(path)}"`, () => update(at(path), value)),
    push: (path, value) => tried(`take what was added to "${named(path)}"`, async () => (await push(at(path), value)).key),
    remove: (path) => made(`take away from "${named(path)}"`, () => remove(at(path))),
    read: async (path) => {
      const snapshot = await tried(`give "${named(path)}" to read`, () => get(at(path)));
      if (snapshot === null) return { found: 'error' };
      return snapshot.exists() ? { found: 'value', value: snapshot.val() as unknown } : { found: 'missing' };
    },
    watch: (path, take) => { onValue(at(path), (snapshot) => take(snapshot.val()), lost(path)); },
    watchAdded: (path, take) => { onChildAdded(at(path), (snapshot) => take(snapshot.key!, snapshot.val()), lost(path)); },
    onConnected: (take) => { onValue(ref(db, '.info/connected'), (snapshot) => take(snapshot.val() === true)); },
    onAway: (path, value) => { void made('take word for when the Mac goes', () => onDisconnect(at(path)).update(value)); },
  };
}
