// The agent's own tree, on this Mac: what the Mac app is drawn from (macLink.ts), under the same
// branches the database has (protocol.ts `branch`). It is always there, signed in or not; the
// database is a copy of part of it for the phones, kept only while the phone link is on.
//
// A watcher is told the value at its path now and at every change under it (or above it), as the
// database tells one; a watcher of children is told each child there is and each that is added.

import type { Read, Store } from './store.ts';

type Tree = { [key: string]: unknown };

/// The time a write is made, put in a value for the tree to fill in (the database's own stamp).
const stampMark = Object.freeze({ '.sv': 'timestamp' });

/// Whether a write at `a` can change what is at `b`: one is under the other, or they are the same.
const touches = (a: string, b: string) => a === b || a.startsWith(`${b}/`) || b.startsWith(`${a}/`) || a === '' || b === '';

/// A key `push` makes: in the order made, however many in a millisecond.
function keyMaker() {
  let last = 0;
  let count = 0;
  return () => {
    const now = Date.now();
    count = now === last ? count + 1 : 0;
    last = now;
    return `${now.toString(36).padStart(9, '0')}${count.toString(36).padStart(4, '0')}`;
  };
}

export class LocalStore implements Store {
  private tree: Tree = {};
  readonly stamp: unknown = stampMark;
  private watchers = new Set<{ path: string; take: (value: unknown) => void; last: string }>();
  private adders = new Set<{ path: string; take: (key: string, value: unknown) => void; seen: Set<string> }>();
  private nextKey = keyMaker();

  serverNow() { return Date.now(); }

  /// What is at `path` now (a copy), or null.
  get(path: string): unknown {
    const found = this.at(path);
    return found === undefined ? null : structuredClone(found);
  }

  private at(path: string): unknown {
    if (path === '') return this.tree;
    return path.split('/').reduce<unknown>((tree, key) => (tree !== null && typeof tree === 'object' ? (tree as Tree)[key] : undefined), this.tree);
  }

  /// A value as it is kept: the stamp is the time, and nothing is kept of null, undefined or an empty branch.
  private clean(value: unknown, now: number): unknown {
    if (value === stampMark) return now;
    if (value === null || value === undefined) return undefined;
    if (Array.isArray(value)) return value.map((each) => this.clean(each, now) ?? null);
    if (typeof value !== 'object') return value;
    const kept = Object.entries(value).map(([key, each]) => [key, this.clean(each, now)] as const).filter(([, each]) => each !== undefined);
    return kept.length === 0 ? undefined : Object.fromEntries(kept);
  }

  private put(path: string, value: unknown) {
    const keys = path.split('/').filter((key) => key !== '');
    const cleaned = this.clean(value, Date.now());
    if (keys.length === 0) {
      this.tree = (cleaned as Tree | undefined) ?? {};
      return;
    }
    const last = keys.pop()!;
    if (cleaned === undefined) {
      // Taken away, with any branch it leaves empty (the database keeps no empty branch either).
      const trail: Tree[] = [this.tree];
      for (const key of keys) {
        const next = trail[trail.length - 1][key];
        if (next === null || typeof next !== 'object' || Array.isArray(next)) return;
        trail.push(next as Tree);
      }
      delete trail[trail.length - 1][last];
      for (let at = keys.length - 1; at >= 0; at -= 1) {
        if (Object.keys(trail[at + 1]).length > 0) break;
        delete trail[at][keys[at]];
      }
      return;
    }
    let tree = this.tree;
    for (const key of keys) {
      const next = tree[key];
      tree = (next !== null && typeof next === 'object' && !Array.isArray(next) ? next : (tree[key] = {})) as Tree;
    }
    tree[last] = cleaned;
  }

  private tell(changed: string) {
    for (const each of this.watchers) {
      if (!touches(changed, each.path)) continue;
      const now = JSON.stringify(this.at(each.path) ?? null);
      if (now === each.last) continue;
      each.last = now;
      each.take(JSON.parse(now));
    }
    for (const each of this.adders) {
      if (!touches(changed, each.path)) continue;
      const children = this.at(each.path);
      if (children === null || typeof children !== 'object') continue;
      for (const [key, value] of Object.entries(children as Tree)) {
        if (each.seen.has(key)) continue;
        each.seen.add(key);
        each.take(key, structuredClone(value));
      }
    }
  }

  async set(path: string, value: unknown): Promise<boolean> {
    this.put(path, value);
    this.tell(path);
    return true;
  }

  async update(path: string, value: object): Promise<boolean> {
    for (const [key, each] of Object.entries(value)) this.put(path === '' ? key : `${path}/${key}`, each);
    this.tell(path);
    return true;
  }

  async push(path: string, value: unknown): Promise<string | null> {
    const key = this.nextKey();
    this.put(`${path}/${key}`, value);
    this.tell(`${path}/${key}`);
    return key;
  }

  async remove(path: string): Promise<boolean> {
    this.put(path, null);
    this.tell(path);
    return true;
  }

  async read(path: string): Promise<Read> {
    const found = this.at(path);
    return found === undefined ? { found: 'missing' } : { found: 'value', value: structuredClone(found) };
  }

  /// Watches what is at `path`; the function returned stops it.
  watch(path: string, take: (value: unknown) => void): () => void {
    const watcher = { path, take, last: JSON.stringify(this.at(path) ?? null) };
    this.watchers.add(watcher);
    take(JSON.parse(watcher.last));
    return () => { this.watchers.delete(watcher); };
  }

  /// Watches the children of `path`, those there now and each added; the function returned stops it.
  watchAdded(path: string, take: (key: string, value: unknown) => void): () => void {
    const adder = { path, take, seen: new Set<string>() };
    this.adders.add(adder);
    const children = this.at(path);
    if (children !== null && typeof children === 'object') {
      for (const [key, value] of Object.entries(children as Tree)) {
        adder.seen.add(key);
        take(key, structuredClone(value));
      }
    }
    return () => { this.adders.delete(adder); };
  }

  /// This Mac's own tree is always reached.
  onConnected(take: (up: boolean) => void): void { take(true); }
  onAway(): void {}

  /// Keeps the last `most` children of `path`, by their keys' order (a push's keys are in the order made).
  trim(path: string, most: number) {
    const children = this.at(path);
    if (children === null || typeof children !== 'object') return;
    const keys = Object.keys(children as Tree).sort();
    const gone = keys.slice(0, Math.max(0, keys.length - most));
    for (const key of gone) delete (children as Tree)[key];
    if (gone.length > 0) this.tell(path);
  }
}

/// No database: the phone link is off. Every write is not made, every read finds nothing known,
/// and nothing is ever heard.
export const noStore: Store = {
  stamp: 0,
  serverNow: () => Date.now(),
  set: async () => false,
  update: async () => false,
  push: async () => null,
  remove: async () => false,
  read: async () => ({ found: 'error' }),
  watch: () => {},
  watchAdded: () => {},
  onConnected: () => {},
  onAway: () => {},
};
