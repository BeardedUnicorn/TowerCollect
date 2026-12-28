// The Mac app's line to the agent on this Mac (remote/agent/src/macLink.ts): a WebSocket on
// 127.0.0.1, at the port and with the token the agent wrote to ui.json. It is the Mac's answer to
// the database the phone reads: the same branches, watched; commands added; and, as the tool's
// terminal viewer, the dashboard's frames and the run's log as they come.
//
// The line is kept: when the agent goes (stopped, or started again), it is looked for again every
// second or two, and everything watched is watched again once it is back.

import type { Causes } from '@towercollect/protocol/causes';
import type { PresetsRead, PresetsSaved, PresetTried } from '@towercollect/protocol/presets';
import { macLinkVersion, type AgentLogLine, type DashLog, type FromMac, type MacLinkPlace, type SocketFrame, type ToMac } from '@towercollect/protocol';

export type LinkState = { up: true } | { up: false; why: string };

/// Where the agent listens: asked of the app's own side (the Mac app reads ui.json), or of the dev
/// server (vite.config.ts, with VITE_LOCAL=1). Null while there is no agent.
export type FindPlace = () => Promise<MacLinkPlace | null>;

/// A battle's causes, or why there are none.
export type CausesSaid = { causes: Causes } | { why: string };

type Question = Extract<FromMac, { op: 'ask' }> extends infer Each ? (Each extends unknown ? Omit<Each, 'op' | 'rid'> : never) : never;
type ViewerAsk = Extract<FromMac, { op: 'viewer' }>['message'];

export class MacConnection {
  private socket: WebSocket | null = null;
  private nextId = 1;
  private watches = new Map<number, { path: string; kind: 'watch' | 'added'; take: (value: unknown, key?: string) => void }>();
  private written = new Map<number, (result: { ok: boolean; key?: string | null; why?: string }) => void>();
  private asked = new Map<number, (said: { value: unknown } | { why: string }) => void>();
  private stateTakers = new Set<(state: LinkState) => void>();
  private frameTakers = new Set<(frame: SocketFrame | DashLog) => void>();
  private agentLogTakers = new Set<(lines: AgentLogLine[]) => void>();
  private viewerReady: number | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private closed = false;
  private finding = false;
  state: LinkState = { up: false, why: 'looking for the agent on this Mac' };

  constructor(private find: FindPlace, private retryMs = 1500, private answerMs = 45_000) {}

  start() {
    this.closed = false;
    void this.connect();
  }

  /// Looks for the agent now, not at the next try (it is looked for every moment or two as it is).
  retry() {
    if (this.closed || this.state.up || this.finding || this.socket) return;
    if (this.timer) clearTimeout(this.timer);
    void this.connect();
  }

  close() {
    this.closed = true;
    if (this.timer) clearTimeout(this.timer);
    this.socket?.close();
    this.socket = null;
  }

  onState(take: (state: LinkState) => void): () => void {
    this.stateTakers.add(take);
    take(this.state);
    return () => { this.stateTakers.delete(take); };
  }
  onFrame(take: (frame: SocketFrame | DashLog) => void): () => void {
    this.frameTakers.add(take);
    return () => { this.frameTakers.delete(take); };
  }
  onAgentLog(take: (lines: AgentLogLine[]) => void): () => void {
    this.agentLogTakers.add(take);
    return () => { this.agentLogTakers.delete(take); };
  }

  /// What is at `path` now and at every change; the function returned stops it.
  watch(path: string, take: (value: unknown) => void): () => void {
    return this.listen(path, 'watch', take);
  }
  /// Each child of `path`, there now and added.
  added(path: string, take: (key: string, value: unknown) => void): () => void {
    return this.listen(path, 'added', (value, key) => take(key!, value));
  }

  private listen(path: string, kind: 'watch' | 'added', take: (value: unknown, key?: string) => void): () => void {
    const id = this.nextId++;
    this.watches.set(id, { path, kind, take });
    this.send({ op: kind, id, path });
    return () => {
      this.watches.delete(id);
      this.send({ op: 'unwatch', id });
    };
  }

  /// Adds a command. Gives whether the agent took it, and its key.
  push(path: string, value: unknown): Promise<{ ok: boolean; key?: string | null; why?: string }> {
    const rid = this.nextId++;
    return new Promise((done) => {
      if (!this.state.up) return done({ ok: false, why: 'the agent on this Mac is not reached' });
      this.written.set(rid, done);
      this.send({ op: 'write', rid, kind: 'push', path, value });
    });
  }

  /// Why a battle's figures went as they did, read from its files as it is asked for. An agent from before
  /// 2026-12-21 lets the question go by, so it is not waited for without end.
  async causes(run: string, battle: number): Promise<CausesSaid> {
    const said = await this.ask<Causes>({ what: 'causes', run, battle });
    return 'value' in said ? { causes: said.value } : said;
  }

  /// The player's upgrade presets, for the editor (since 2026-12-21).
  async presets(): Promise<PresetsRead | { why: string }> {
    const said = await this.ask<PresetsRead>({ what: 'presets' });
    return 'value' in said ? said.value : said;
  }
  async savePresets(text: string, stamp: string): Promise<PresetsSaved> {
    const said = await this.ask<PresetsSaved>({ what: 'presetsSave', text, stamp });
    return 'value' in said ? said.value : { ok: false, why: said.why };
  }
  async tryPreset(text: string, preset: string, run: string): Promise<PresetTried | { why: string }> {
    const said = await this.ask<PresetTried>({ what: 'presetTry', text, preset, run });
    return 'value' in said ? said.value : said;
  }

  private ask<T>(question: Question): Promise<{ value: T } | { why: string }> {
    const rid = this.nextId++;
    return new Promise((done) => {
      if (!this.state.up) return done({ why: 'The agent on this Mac is not reached.' });
      const late = setTimeout(() => said({ why: 'The agent has not answered. One started before this version of the app does not know the question: stop the agent from the menu bar and open TowerCollect again. A capture that is running goes on.' }), this.answerMs);
      const said = (what: { value: unknown } | { why: string }) => { clearTimeout(late); this.asked.delete(rid); done(what as { value: T } | { why: string }); };
      this.asked.set(rid, said);
      this.send({ op: 'ask', rid, ...question } as FromMac);
    });
  }

  /// A request of the tool as its terminal viewer (ready, show, the steps between battles and runs).
  viewer(message: ViewerAsk) {
    if (message.type === 'ready') this.viewerReady = message.v ?? 0;
    this.send({ op: 'viewer', message });
  }

  private send(message: FromMac) {
    if (this.socket && this.socket.readyState === WebSocket.OPEN && this.state.up) this.socket.send(JSON.stringify(message));
  }

  private say(state: LinkState) {
    this.state = state;
    for (const take of this.stateTakers) take(state);
  }

  private again(why: string) {
    if (this.closed) return;
    if (this.state.up || (!this.state.up && this.state.why !== why)) this.say({ up: false, why });
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => void this.connect(), this.retryMs);
  }

  private async connect() {
    if (this.closed) return;
    let place: MacLinkPlace | null = null;
    // Why the app could not start it, where it said: "node was not found", "the agent is not in …". (Dropped until
    // 2026-12-27: whatever was wrong, the window said only that the agent is not running.)
    let why: string | null = null;
    this.finding = true;
    try {
      place = await this.find();
    } catch (problem) {
      place = null;
      why = typeof problem === 'string' ? problem : problem instanceof Error ? problem.message : null;
    }
    this.finding = false;
    if (this.closed) return;
    if (!place) return this.again(why ? `the agent on this Mac is not running: ${why}` : 'the agent on this Mac is not running');
    if (place.v !== macLinkVersion) return this.again(`the agent speaks version ${place.v} of the Mac link, and this app ${macLinkVersion}: build both from one checkout`);
    const socket = new WebSocket(`ws://127.0.0.1:${place.port}`);
    this.socket = socket;
    socket.onopen = () => socket.send(JSON.stringify({ op: 'hello', token: place!.token, v: macLinkVersion } satisfies FromMac));
    socket.onmessage = (event) => {
      let message: ToMac;
      try {
        message = JSON.parse(String(event.data)) as ToMac;
      } catch {
        return;
      }
      this.heard(message);
    };
    socket.onclose = () => {
      if (this.socket !== socket) return;
      this.socket = null;
      for (const done of this.written.values()) done({ ok: false, why: 'the agent went away' });
      for (const said of [...this.asked.values()]) said({ why: 'The agent went away before it answered.' });
      this.written.clear();
      this.again('the agent on this Mac has gone: looking for it again');
    };
    socket.onerror = () => {};
  }

  private heard(message: ToMac) {
    switch (message.op) {
      case 'welcome':
        this.say({ up: true });
        // Everything watched is watched again, and the tool told the viewer is there.
        for (const [id, each] of this.watches) this.send({ op: each.kind, id, path: each.path });
        if (this.viewerReady !== null) this.send({ op: 'viewer', message: { type: 'ready', v: this.viewerReady } });
        break;
      case 'refused':
        // The agent closes the line next: that is not to say "gone" over why it refused.
        if (this.socket) this.socket.onclose = null;
        this.socket = null;
        for (const done of this.written.values()) done({ ok: false, why: message.why });
        this.written.clear();
        this.again(message.why);
        break;
      case 'value':
        this.watches.get(message.id)?.take(message.value);
        break;
      case 'child':
        this.watches.get(message.id)?.take(message.value, message.key);
        break;
      case 'written': {
        const done = this.written.get(message.rid);
        this.written.delete(message.rid);
        done?.({ ok: message.ok, key: message.key, why: message.why });
        break;
      }
      case 'answer':
        this.asked.get(message.rid)?.(message.value ? { value: message.value } : { why: message.why ?? 'The agent gave no answer.' });
        break;
      case 'frame':
        for (const take of this.frameTakers) take(message.frame);
        break;
      case 'agentLog':
        for (const take of this.agentLogTakers) take(message.lines);
        break;
    }
  }
}
