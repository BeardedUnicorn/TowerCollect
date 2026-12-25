// The Mac app's link to the agent: a WebSocket on 127.0.0.1, for this Mac alone.
//
// Where it listens is written to ui.json beside the agent's other files (`macLinkFile`), with a
// token made afresh at each start; the file is this user's alone. The app reads it, connects, and
// says the token first: a page in a browser that happens on the port knows no token, and one that
// is not this Mac's own app or its dev server is refused by its origin before that.
//
// What the app may do over it: watch parts of the agent's tree (localStore.ts), add a command (as a
// phone adds one to the database: the agent takes it as it takes theirs), ask the tool for views
// as its terminal viewer (macViewer.ts), ask for one battle's causes (causes.ts at the root), and read and
// save the upgrade presets (presets.ts). It is sent the viewer's frames and the agent's log.

import { randomBytes, timingSafeEqual } from 'node:crypto';
import { existsSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import { WebSocketServer, type WebSocket } from 'ws';
import { branch, macDevice, macLinkVersion, type AgentLogLine, type FromMac, type MacLinkPlace, type ToMac } from '@towercollect/protocol';
import type { LocalStore } from './localStore.ts';
import type { Log, LogEntry } from './log.ts';
import { MacViewer } from './macViewer.ts';
import type { Presets } from './presets.ts';

/// The pages that may connect: the Mac app (tauri://localhost, or http://tauri.localhost), and the
/// app's dev server on this Mac. No Origin at all is a program, not a page: it still needs the token.
export function originAllowed(origin: string | undefined): boolean {
  if (origin === undefined || origin === '') return true;
  return /^(tauri:\/\/localhost|https?:\/\/tauri\.localhost|https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?)$/.test(origin);
}

/// The agent's log lines the app is given when it comes.
const keptLines = 500;

interface Client {
  socket: WebSocket;
  ready: boolean;
  watches: Map<number, () => void>;
}

export interface MacLinkParts {
  local: LocalStore;
  log: Log;
  /// Where the port and token are written (ui.json).
  file: string;
  /// Told when the Mac app comes or goes, or what it is shown changes.
  changed?: () => void;
  /// Why a battle's figures went as they did: a Causes, or a rejection that says why there is none.
  causes?: (run: string, battle: number) => Promise<unknown>;
  /// The player's upgrade presets, for the editor. The Mac app's alone: no command of a phone's comes to them.
  presets?: Pick<Presets, 'read' | 'save' | 'try'>;
}

export class MacLink {
  readonly viewer: MacViewer;
  private server: WebSocketServer | null = null;
  private clients = new Set<Client>();
  private token = randomBytes(24).toString('hex');
  private lines: AgentLogLine[] = [];
  private stopListening: (() => void) | null = null;

  constructor(private parts: MacLinkParts) {
    this.viewer = new MacViewer((frame) => this.broadcast({ op: 'frame', frame: frame as Extract<ToMac, { op: 'frame' }>['frame'] }), () => parts.changed?.());
    this.stopListening = parts.log.listen((entry) => this.said(entry));
  }

  /// How many Mac apps are there.
  get connected(): number { return [...this.clients].filter((client) => client.ready).length; }

  /// Listens on a port of its own, and writes where. Gives the port.
  async listen(port = 0): Promise<number> {
    const server = new WebSocketServer({
      host: '127.0.0.1', port, maxPayload: 1 << 20,
      verifyClient: ({ origin }: { origin?: string }) => originAllowed(origin),
    });
    this.server = server;
    await new Promise<void>((done, failed) => {
      server.once('listening', done);
      server.once('error', failed);
    });
    const at = (server.address() as AddressInfo).port;
    const place: MacLinkPlace = { port: at, token: this.token, pid: process.pid, v: macLinkVersion };
    writeFileSync(this.parts.file, JSON.stringify(place) + '\n', { mode: 0o600 });
    server.on('connection', (socket) => this.came(socket));
    return at;
  }

  /// Stops listening, lets every app go, and takes the file away (when it is still this agent's).
  async close() {
    this.stopListening?.();
    this.stopListening = null;
    for (const client of this.clients) client.socket.terminate();
    this.clients.clear();
    this.viewer.gone();
    const server = this.server;
    this.server = null;
    if (server) await new Promise<void>((done) => server.close(() => done()));
    try {
      if (existsSync(this.parts.file) && (JSON.parse(readFileSync(this.parts.file, 'utf8')) as MacLinkPlace).pid === process.pid) unlinkSync(this.parts.file);
    } catch {
      // Not there, or not ours to take.
    }
  }

  private came(socket: WebSocket) {
    const client: Client = { socket, ready: false, watches: new Map() };
    this.clients.add(client);
    // A page that says nothing is let go.
    const silent = setTimeout(() => { if (!client.ready) socket.close(4001, 'no hello'); }, 10_000);
    socket.on('message', (data) => {
      let message: FromMac;
      try {
        message = JSON.parse(String(data)) as FromMac;
      } catch {
        return;
      }
      // Anything but an object is let go: "null" read as a message threw, and took the agent with
      // it, before any token was asked for.
      if (!message || typeof message !== 'object' || Array.isArray(message)) return;
      // What a message leads to may throw (a shape nobody thought of has, twice): it is said, and
      // the agent goes on. The page is let go, so that it starts again from a clean state.
      try {
        if (!client.ready) {
          clearTimeout(silent);
          this.hello(client, message);
        } else {
          this.heard(client, message);
        }
      } catch (problem) {
        this.failed(socket, problem);
      }
    });
    socket.on('close', () => {
      clearTimeout(silent);
      for (const stop of client.watches.values()) stop();
      client.watches.clear();
      this.clients.delete(client);
      if (client.ready) {
        this.parts.log.say('agent', 'The Mac app has closed its window');
        if (this.connected === 0) this.viewer.gone();
        this.parts.changed?.();
      }
    });
    socket.on('error', () => {});
  }

  /// A message from the Mac app that threw as it was acted on: said, and the page let go.
  private failed(socket: WebSocket, problem: unknown) {
    this.parts.log.warn('agent', `A message from the Mac app could not be acted on: ${problem instanceof Error ? problem.message : String(problem)}`);
    try {
      socket.close(4005, 'a message failed');
    } catch {
      // It has gone already.
    }
  }

  private hello(client: Client, message: FromMac) {
    const given = message.op === 'hello' && typeof message.token === 'string' ? Buffer.from(message.token) : Buffer.alloc(0);
    const ours = Buffer.from(this.token);
    if (given.length !== ours.length || !timingSafeEqual(given, ours)) {
      this.send(client, { op: 'refused', why: 'Refused: the app did not give this agent\'s key' });
      return client.socket.close(4003, 'refused');
    }
    if (message.op === 'hello' && message.v !== macLinkVersion) {
      this.send(client, { op: 'refused', why: `The app speaks version ${message.v} of its link to the agent, and the agent version ${macLinkVersion}: build both from the same version of TowerCollect` });
      return client.socket.close(4004, 'another version');
    }
    client.ready = true;
    this.send(client, { op: 'welcome', v: macLinkVersion, now: Date.now() });
    if (this.lines.length > 0) this.send(client, { op: 'agentLog', lines: this.lines });
    this.parts.log.say('agent', 'The Mac app is open');
    this.parts.changed?.();
  }

  private heard(client: Client, message: FromMac) {
    const { local } = this.parts;
    // A watch names a path: one with none threw in the store (and took the agent with it).
    if ((message.op === 'watch' || message.op === 'added') && typeof message.path !== 'string') return;
    switch (message.op) {
      case 'watch':
        client.watches.get(message.id)?.();
        client.watches.set(message.id, local.watch(message.path, (value) => this.send(client, { op: 'value', id: message.id, value })));
        break;
      case 'added':
        client.watches.get(message.id)?.();
        client.watches.set(message.id, local.watchAdded(message.path, (key, value) => this.send(client, { op: 'child', id: message.id, key, value })));
        break;
      case 'unwatch':
        client.watches.get(message.id)?.();
        client.watches.delete(message.id);
        break;
      case 'write':
        this.write(client, message).catch((problem) => this.failed(client.socket, problem));
        break;
      case 'ask':
        void this.answer(client, message);
        break;
      case 'viewer':
        if (message.message && typeof message.message.type === 'string') this.viewer.ask(message.message);
        break;
    }
  }

  private async answer(client: Client, question: Extract<FromMac, { op: 'ask' }>) {
    const { rid } = question;
    try {
      this.send(client, { op: 'answer', rid, value: await this.found(question) });
    } catch (problem) {
      this.send(client, { op: 'answer', rid, why: problem instanceof Error ? problem.message : String(problem) });
    }
  }

  /// What the Mac app asks for. It names a run, a battle's number or a preset, and no place on the disk: the
  /// agent looks runs up among those it knows, and has the one presets file.
  private async found(question: Extract<FromMac, { op: 'ask' }>): Promise<unknown> {
    const { causes, presets } = this.parts;
    const words = (...each: unknown[]) => each.every((one) => typeof one === 'string');
    if (question.what === 'causes' && causes && words(question.run) && typeof question.battle === 'number') return causes(question.run, question.battle);
    if (question.what === 'presets' && presets) return presets.read();
    if (question.what === 'presetsSave' && presets && words(question.text, question.stamp)) return presets.save(question.text, question.stamp);
    if (question.what === 'presetTry' && presets && words(question.text, question.preset, question.run)) return presets.try(question.text, question.preset, question.run);
    throw new Error('The agent does not know what was asked for');
  }

  /// A command from the Mac app, added to the tree for the agent to take (agent.ts).
  private async write(client: Client, message: Extract<FromMac, { op: 'write' }>) {
    const refuse = (why: string) => this.send(client, { op: 'written', rid: message.rid, ok: false, why });
    if (message.kind !== 'push' || message.path !== branch.commands) return refuse('The Mac app may only add commands');
    const value = message.value as Record<string, unknown> | null;
    if (!value || typeof value !== 'object' || typeof value.type !== 'string') return refuse('This is not a command');
    const now = Date.now();
    const command = {
      ...value,
      state: 'pending',
      device: macDevice,
      createdAt: now,
      askedAt: typeof value.askedAt === 'number' ? Math.min(value.askedAt, now) : now,
    };
    const key = await this.parts.local.push(branch.commands, command);
    this.send(client, { op: 'written', rid: message.rid, ok: key !== null, key });
  }

  private said(entry: LogEntry) {
    const line: AgentLogLine = { at: entry.at.getTime(), area: entry.area, text: entry.text, ...(entry.warning ? { warn: true } : {}) };
    this.lines.push(line);
    if (this.lines.length > keptLines) this.lines.splice(0, this.lines.length - keptLines);
    this.broadcast({ op: 'agentLog', lines: [line] });
  }

  private broadcast(message: ToMac) {
    if (this.clients.size === 0) return;
    const text = JSON.stringify(message);
    for (const client of this.clients) if (client.ready && client.socket.readyState === client.socket.OPEN) client.socket.send(text);
  }

  private send(client: Client, message: ToMac) {
    if (client.socket.readyState === client.socket.OPEN) client.socket.send(JSON.stringify(message));
  }
}
