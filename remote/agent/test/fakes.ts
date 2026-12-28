// An agent with nothing real under it but its socket: a database in memory, a Mac that starts
// nothing, and a tool that says what it is told to.

import { mkdtempSync } from 'node:fs';
import { connect, type Socket } from 'node:net';
import { tmpdir } from 'node:os';
import { remoteProtocolVersion, type Build, type Command, type CommandArgs, type CommandType, type DissonantPresets, type MacPower, type OutboxNote, type RemoteStatus, type RunSummary, type SocketHello, type ToTool } from '@towercollect/protocol';
import type { Account } from '@towercollect/protocol/account';
import type { BuildStep } from '@towercollect/protocol/builds';
import type { Causes, CausesAsked } from '@towercollect/protocol/causes';
import type { ChangesAt } from '@towercollect/protocol/changes';
import type { IdleTimes } from '@towercollect/protocol/idle';
import { Agent, type TerminalViewer } from '../src/agent.ts';
import { LocalStore } from '../src/localStore.ts';
import { Log } from '../src/log.ts';
import type { Child, Ended, ExportCatalog, Machine } from '../src/machine.ts';
import { LineSplitter, type StallTimes } from '../src/rules.ts';
import type { Read, Store } from '../src/store.ts';

export const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));

type Tree = { [key: string]: unknown };

/// What the Firebase SDK does with a value that has `undefined` in it: it throws, and nothing is
/// written ("set failed: value argument contains undefined in property 'widget.run.speed'").
function refuseUndefined(what: string, value: unknown, at: string) {
  if (value === undefined) throw new Error(`${what} failed: value argument contains undefined in property '${at}'`);
  if (value === null || typeof value !== 'object') return;
  for (const [key, each] of Object.entries(value)) refuseUndefined(what, each, `${at}.${key}`);
}

/// The database, in memory, with the rules of the real one that matter: no empty lists and no
/// nulls are kept, a value with `undefined` in it is refused as the SDK refuses it, and a watcher
/// is told of every change under what it watches.
export class FakeStore implements Store {
  tree: Tree = {};
  /// Paths whose writes fail (the database said no), and the branches whose reads fail (a path
  /// and everything under it).
  failWrites = new Set<string>();
  failReads = new Set<string>();
  /// Paths whose writes are heard by nobody: made here, and never answered, as the SDK's are with
  /// the line down.
  unheard = new Set<string>();
  private unreadable(path: string) { return [...this.failReads].some((each) => path === each || path.startsWith(`${each}/`)); }
  readonly stamp = { '.sv': 'timestamp' };
  writes: string[] = [];
  private watchers: Array<{ path: string; take: (value: unknown) => void; last: string }> = [];
  private adders: Array<{ path: string; take: (key: string, value: unknown) => void; seen: Set<string> }> = [];
  private heard: ((up: boolean) => void) | null = null;
  private count = 0;

  serverNow() { return Date.now(); }

  private clean(value: unknown): unknown {
    if (value === this.stamp) return Date.now();
    if (value === null || value === undefined) return undefined;
    if (Array.isArray(value)) return value.length === 0 ? undefined : value.map((each) => this.clean(each));
    if (typeof value !== 'object') return value;
    const kept = Object.entries(value).map(([key, each]) => [key, this.clean(each)] as const).filter(([, each]) => each !== undefined);
    return kept.length === 0 ? undefined : Object.fromEntries(kept);
  }

  at(path: string): unknown {
    return path.split('/').reduce<unknown>((tree, key) => (tree as Tree | undefined)?.[key], this.tree);
  }

  private put(path: string, value: unknown) {
    const keys = path.split('/');
    const last = keys.pop()!;
    let tree = this.tree;
    for (const key of keys) tree = (tree[key] ??= {}) as Tree;
    const cleaned = this.clean(value);
    if (cleaned === undefined) delete tree[last]; else tree[last] = cleaned;
  }

  private tell() {
    for (const each of this.watchers) {
      const now = JSON.stringify(this.at(each.path) ?? null);
      if (now === each.last) continue;
      each.last = now;
      each.take(JSON.parse(now));
    }
    for (const each of this.adders) {
      for (const [key, value] of Object.entries((this.at(each.path) ?? {}) as Tree)) {
        if (each.seen.has(key)) continue;
        each.seen.add(key);
        each.take(key, structuredClone(value));
      }
    }
  }

  async set(path: string, value: unknown) {
    refuseUndefined('set', value, path.replaceAll('/', '.'));
    if (this.failWrites.has(path)) return false;
    this.writes.push(path);
    this.put(path, value);
    this.tell();
    if (this.unheard.has(path)) await new Promise(() => {});
    return true;
  }
  async update(path: string, value: object) {
    refuseUndefined('update', value, path.replaceAll('/', '.'));
    if (this.failWrites.has(path)) return false;
    this.writes.push(path);
    for (const [key, each] of Object.entries(value)) this.put(`${path}/${key}`, each);
    this.tell();
    return true;
  }
  async push(path: string, value: unknown) {
    const key = `k${String(++this.count).padStart(4, '0')}`;
    await this.set(`${path}/${key}`, value);
    return key;
  }
  async remove(path: string) { return this.set(path, null); }
  async read(path: string): Promise<Read> {
    if (this.unreadable(path)) return { found: 'error' };
    const value = this.at(path);
    return value === undefined ? { found: 'missing' } : { found: 'value', value: structuredClone(value) };
  }
  watch(path: string, take: (value: unknown) => void) {
    const now = JSON.stringify(this.at(path) ?? null);
    this.watchers.push({ path, take, last: now });
    take(JSON.parse(now));
  }
  watchAdded(path: string, take: (key: string, value: unknown) => void) {
    this.adders.push({ path, take, seen: new Set() });
    this.tell();
  }
  onConnected(take: (up: boolean) => void) { this.heard = take; take(true); }
  /// What the database writes by itself when the line drops.
  away: Array<{ path: string; value: object }> = [];
  onAway(path: string, value: object) { this.away.push({ path, value }); }
  /// The line to the database drops, or is back.
  reach(up: boolean) { this.heard?.(up); }
}

export class FakeChild implements Child {
  stopped = false;
  killed = false;
  /// A tool that has hung does not stop when asked: only when it is ended.
  deaf = false;
  private over!: (how: Ended) => void;
  ended = new Promise<Ended>((done) => { this.over = done; });
  stop() { this.stopped = true; if (!this.deaf) this.end({ code: null, signal: 'SIGTERM' }); }
  kill() { this.killed = true; this.end({ code: null, signal: 'SIGKILL' }); }
  end(how: Partial<Ended>) { this.over({ code: null, signal: null, words: null, ...how }); }
}

export class FakeMachine implements Machine {
  host = 'studio.local';
  upgradePresets = ['Farm', 'Push'];
  runs: RunSummary[] = [];
  whyNoViewer: string | null = null;
  /// How long the history takes to read (the tool reads every run's folder).
  historyMs = 0;
  captures: Array<FakeChild & { args: string[]; again?: { starts: number; reason: string } }> = [];
  viewers: FakeChild[] = [];
  presets() { return this.upgradePresets; }
  forDissonant: DissonantPresets | null = null;
  dissonantPresets() { return this.forDissonant; }
  /// What the game's export says (--catalog-json), and how often it was asked.
  exported: ExportCatalog = { found: false, refused: false, cardPresets: [] };
  exportAsks = 0;
  async exportCatalog() { this.exportAsks += 1; return structuredClone(this.exported); }
  async history() {
    const runs = structuredClone(this.runs);
    if (this.historyMs > 0) await pause(this.historyMs);
    return runs;
  }
  /// What the export says of the labs and the Dissonant runs (account.ts): none to be read until one is given.
  accounts: Account[] = [];
  async account() { const next = this.accounts.length > 1 ? this.accounts.shift()! : this.accounts[0]; if (!next) throw new Error('no export of the game was found'); return structuredClone(next); }
  /// What was raised between the battles (changes.ts), and how often it was asked.
  raised: ChangesAt[] = [];
  changesAsks = 0;
  async changes() { this.changesAsks += 1; return structuredClone(this.raised); }
  /// What each battle was played with (builds.ts).
  played: BuildStep[] = [];
  buildsAsks = 0;
  async battleBuilds() { this.buildsAsks += 1; return structuredClone(this.played); }
  /// What was asked of a battle's causes (causes.ts), and why there is no answer, when there is none.
  causesAsked: CausesAsked[] = [];
  whyNoCauses: string | null = null;
  async causes(asked: CausesAsked): Promise<Causes> {
    this.causesAsked.push(asked);
    if (this.whyNoCauses) throw new Error(this.whyNoCauses);
    return { run: asked.run, battle: asked.battle, at: Date.now(), points: [], health: [], perks: [], worth: {}, deathWave: [], levels: [], happened: [] };
  }
  powered: MacPower | null = { onBattery: false, charge: 100 };
  async power() { return this.powered; }
  noViewer() { return this.whyNoViewer; }
  startViewer() { const child = new FakeChild(); this.viewers.push(child); return child; }
  /// How long the tool takes to build, why it does not, and how often it was asked for.
  buildMs = 0;
  whyNotBuilt: string | null = null;
  builds = 0;
  async build() { this.builds += 1; if (this.buildMs > 0) await pause(this.buildMs); return { seconds: 0, why: this.whyNotBuilt }; }
  startCapture(args: string[], again?: { starts: number; reason: string }, set?: { cards?: string; workshop?: string; at: number } | null) { if (this.whyNoCapture) throw new Error(this.whyNoCapture); const child = Object.assign(new FakeChild(), { args, again, set }); this.captures.push(child); return child; }
  /// How often the game was opened, and why a capture cannot be started at all, when it cannot.
  gameOpened = 0;
  whyNoCapture: string | null = null;
  openGame() { this.gameOpened += 1; }
  /// What was switched, in its order; and why a switch is refused, by the preset's name.
  switches: string[] = [];
  refuses: Record<string, string> = {};
  async switchCards(name: string) { this.switches.push(`cards ${name}`); if (this.refuses[name]) return { done: false, message: this.refuses[name], presets: [] }; return { done: true, message: `the game is on the card preset ${name}`, cardPreset: name, presets: ['Farm', 'Push'] }; }
  async switchWorkshop(name: string) { this.switches.push(`workshop ${name}`); if (this.refuses[name]) return { done: false, message: this.refuses[name], presets: [] }; return { done: true, message: `the game is on the Workshop preset ${name}`, workshopPreset: name, presets: ['Farm', 'Dissonant'] }; }
}

/// A capture's status as the tool sends it. Swift's encoder leaves out a field that is nil: what
/// is not known is absent here, never null.
export const status: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: '/out/2026-12-09T19-42-43', startedAt: 1, updatedAt: 1, tier: 7, wave: 320, battle: 1,
  coinsPerHour: 1000, wavesPerHour: 400, gameSpeed: 5, autoRestart: true,
  gemsGained: 0, tournament: false, recogniserFailing: false, relaunches: 0, quiet: 0, driving: true,
};

/// The status of a capture under --no-stats: it reads the waves and drives nothing, and knows no
/// game speed (absent, as Swift leaves it out).
export const watchingStatus: RemoteStatus = (() => {
  const { gameSpeed: _speed, coinsPerHour: _coins, wavesPerHour: _waves, ...rest } = status;
  return { ...rest, driving: false };
})();

export async function anAgent(prepare: (parts: { store: FakeStore; machine: FakeMachine }) => void = () => {}, more: { pushWaitMs?: number; toolWaitMs?: number; endsWithinMs?: number; told?: { read(): unknown; write(value: unknown): void }; plans?: { read(): unknown; write(value: unknown): void }; accountTold?: { read(): unknown; write(value: unknown): void }; adoptedGoneMs?: number; queueSettleMs?: number; terminal?: TerminalViewer; stallTimes?: StallTimes; idleTimes?: IdleTimes; local?: LocalStore } = {}) {
  const store = new FakeStore();
  const machine = new FakeMachine();
  const said: string[] = [];
  const log = new Log({ verbose: false, colour: false, print: (line) => said.push(line.slice(9)) });
  const socketFile = `${mkdtempSync(`${tmpdir()}/tc-agent-`)}/remote.sock`;
  prepare({ store, machine });
  const elsewhere: string[] = [];
  // (A capture the agent did not start is said to have stopped at once here, unless a test waits for it.)
  const agent = new Agent({ store, machine, log, socketFile, machineId: 'this-mac', elsewhere: (host) => elsewhere.push(host), adoptedGoneMs: 0, ...more });
  await agent.start();
  await pause(5);
  let sent = 0;
  return {
    agent, store, machine, said, socketFile, elsewhere,
    /// The messages left for the phone.
    get pushed() { return Object.values((store.at('outbox') ?? {}) as Record<string, OutboxNote>); },
    /// The phone taps something: the command's id.
    async tap(type: CommandType, args?: CommandArgs, more: Partial<Command> = {}): Promise<string> {
      const id = `c${++sent}`;
      await store.set(`commands/${id}`, { type, ...(args ? { args } : {}), createdAt: Date.now(), askedAt: Date.now(), state: 'pending', device: 'dk3j9x0a1', ...more });
      await pause(5);
      return id;
    },
    command: (id: string) => store.at(`commands/${id}`) as Command,
    /// The phone looks at something in Graphs.
    async look(request: object, device = 'dk3j9x0a1') {
      await store.set(`views/${device}/request`, { updatedAt: Date.now(), ...request });
      await pause(5);
    },
    async leaveGraphs(device = 'dk3j9x0a1') { await store.remove(`views/${device}/request`); await pause(5); },
    async phone(online: boolean, device = 'dk3j9x0a1', token: string | null = 'token') { await store.update(`devices/${device}`, { online, token }); await pause(5); },
  };
}

/// A capture tool on the agent's socket: what the agent has sent it, and saying things back.
export async function aTool(socketFile: string, mode: SocketHello['mode'], pid = 1, v = remoteProtocolVersion, build: Build = {}) {
  const heard: ToTool[] = [];
  const lines = new LineSplitter();
  const socket: Socket = connect(socketFile);
  socket.setEncoding('utf8');
  socket.on('data', (chunk: string) => { for (const line of lines.push(chunk)) heard.push(JSON.parse(line) as ToTool); });
  socket.on('error', () => {});
  const say = async (message: object) => { socket.write(JSON.stringify(message) + '\n'); await pause(25); };
  await say({ type: 'remoteHello', v, pid, mode, folder: '/out/2026-12-09T19-42-43', ...build });
  return { heard, say, gone: async () => { socket.destroy(); await pause(25); }, get closed() { return socket.destroyed; } };
}
