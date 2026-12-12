// The agent's screen: the capture's own dashboard (towercollect-dash, dashboard/) drawn in the
// agent's terminal, with the agent's log as its last panel, AGENT LOG.
//
//   towercollect ──remote socket──► agent ──fd 3──► towercollect-dash --agent
//
// The tool that has the agent's line sends the frames of a viewer of its own for this screen
// ({"type":"terminal","frame":…}, RemoteLink.swift); they go to the dashboard as they are. What
// the dashboard asks (ready, show, its keys) goes back to the tool as that viewer's. A capture or
// a replay is shown; a viewer of past runs, which serves the phone's Graphs, is not. With nothing
// to show, the dashboard is the agent's header and its log alone.
//
// q and Ctrl-C stop the capture shown, as they do in the capture's own screen, and the agent goes
// on; with none, they are the agent's (main.ts). A dashboard that dies is started once more; a
// second death gives the terminal back to the plain log.

import { execFileSync, spawn } from 'node:child_process';
import { closeSync, openSync } from 'node:fs';
import type { Socket } from 'node:net';
import type { DashShow, ToTool } from '@towercollect/protocol';
import { clockTime, type Log, type LogEntry } from './log.ts';
import { LineSplitter } from './rules.ts';
import type { AttachedTool } from './toolSocket.ts';

/// The dashboard's program as the screen drives it.
export interface Dashboard {
  /// Each line it says (its requests).
  heard(each: (line: string) => void): void;
  send(line: string): void;
  /// It has ended; `clean` when in good order, having put the terminal back itself.
  ended: Promise<{ clean: boolean }>;
  stop(): void;
}

/// How the agent stands, for the header when there is no capture to show.
export interface Standing { mark: string; word: string; tone: string; facts: string[] }

export interface ScreenParts {
  log: Log;
  /// Starts the dashboard's program with the terminal, or null when it cannot be.
  start(): Dashboard | null;
  standing(): Standing;
  /// q or Ctrl-C with no capture shown: the agent's own to act on.
  nothingToStop(): void;
  /// Where the agent's log is kept, for the panel's heading.
  logFile?: string;
  /// Where the dashboard's own complaints go, to say so when it dies.
  errorLog?: string;
  /// The terminal as it was, after a dashboard that did not leave it so.
  restoreTerminal(): void;
  /// A line to the terminal, once the screen has given it back.
  print(line: string): void;
  /// How often the header is looked at again.
  everyMs?: number;
}

/// A line of the agent's log as the dashboard takes it (proto.AgentLine).
export interface AgentLine { at: string; area: string; warn?: boolean; text: string }

/// The first version of the remote protocol whose tools have a viewer for this screen.
export const terminalViewerSince = 2;

/// What the dashboard asks, as far as it is read.
interface Asked { type?: string; v?: number; name?: string; show?: DashShow }

const keptLines = 500;
const pause = (ms: number) => new Promise<void>((done) => setTimeout(done, ms).unref());

export class Screen {
  private dash: Dashboard | null = null;
  private deaths = 0;
  /// The screen has given the terminal back, for good.
  private over = false;
  private lines: AgentLine[] = [];
  private lastSaid: LogEntry[] = [];
  /// The dashboard's own version, from its "ready", which the tool is told; and the view it shows.
  private readyV: number | null = null;
  private show: DashShow | null = null;
  private tool: AttachedTool | null = null;
  private stopAsked = false;
  private stateSaid = '';
  private timer: NodeJS.Timeout | null = null;
  private consoleWas: Pick<Console, 'log' | 'info' | 'warn' | 'error'> | null = null;

  constructor(private parts: ScreenParts) {}

  /// Whether the screen has the terminal.
  get up(): boolean { return this.dash !== null; }
  /// The capture or replay the screen shows.
  get showing(): AttachedTool | null { return this.tool; }

  /// Takes the terminal. False when the dashboard could not be started: the log is left as it was.
  start(): boolean {
    if (this.over || !this.spawn()) return false;
    this.parts.log.divert((entry) => this.said(entry));
    // Anything else that prints would write over the screen: it goes into the log instead.
    this.consoleWas = { log: console.log, info: console.info, warn: console.warn, error: console.error };
    const words = (items: unknown[]) => items.map((item) => (item instanceof Error ? item.message : typeof item === 'string' ? item : JSON.stringify(item))).join(' ');
    console.log = console.info = (...items: unknown[]) => this.parts.log.say('agent', words(items));
    console.warn = console.error = (...items: unknown[]) => this.parts.log.warn('agent', words(items));
    this.timer = setInterval(() => this.tellState(), this.parts.everyMs ?? 1000);
    this.timer.unref();
    return true;
  }

  /// The tool that has the agent's line now, or null when none has.
  shown(tool: AttachedTool | null) {
    if (this.over) return;
    const next = tool !== null && tool.mode !== 'browse' && tool.hello.v >= terminalViewerSince ? tool : null;
    if (next === this.tool) return;
    this.tool = next;
    this.stopAsked = false;
    // Said first: with no tool, what the last one sent is let go; with one, its frames follow.
    this.tellState();
    if (next && this.readyV !== null) {
      this.toTool({ type: 'ready', v: this.readyV });
      if (this.show) this.toTool({ type: 'show', show: this.show });
    }
  }

  /// A frame `from` sent for this screen.
  frame(frame: object, from: AttachedTool) {
    if (from !== this.tool || !this.dash) return;
    this.dash.send(JSON.stringify(frame));
  }

  /// Gives the terminal back: the dashboard leaves the screen, and the last lines of the log are
  /// printed, so the terminal says how the agent ended.
  async close(): Promise<void> {
    if (this.over) return;
    this.over = true;
    const dash = this.dash;
    this.dash = null;
    if (dash) {
      dash.send('{"type":"bye"}');
      const clean = await Promise.race([dash.ended.then((how) => how.clean), pause(1000).then(() => null)]);
      if (clean === null) {
        dash.stop();
        await Promise.race([dash.ended, pause(300)]);
      }
      if (clean !== true) this.parts.restoreTerminal();
    }
    this.giveBack();
    for (const entry of this.lastSaid) this.parts.print(this.parts.log.printed(entry));
  }

  /// Gives the terminal back at once, for an agent that leaves without waiting.
  abandon() {
    if (this.over) return;
    this.over = true;
    const dash = this.dash;
    this.dash = null;
    dash?.stop();
    this.parts.restoreTerminal();
    this.giveBack();
  }

  // MARK: - The dashboard

  private spawn(): boolean {
    const dash = this.parts.start();
    if (!dash) return false;
    this.dash = dash;
    dash.heard((line) => this.heard(line, dash));
    void dash.ended.then(({ clean }) => this.ended(dash, clean));
    // A dashboard started again is told everything the agent has to tell.
    this.stateSaid = '';
    this.tellState();
    if (this.lines.length > 0) dash.send(JSON.stringify({ type: 'agentLog', lines: this.lines }));
    return true;
  }

  private heard(line: string, from: Dashboard) {
    if (from !== this.dash) return;
    let asked: Asked;
    try {
      asked = JSON.parse(line) as Asked;
    } catch {
      return;
    }
    switch (asked.type) {
      case 'ready':
        // Whether the dashboard is of the tool's version is the tool's to judge, as at its own terminal.
        this.readyV = asked.v ?? 0;
        this.toTool({ type: 'ready', v: this.readyV });
        break;
      case 'show':
        if (!asked.show) return;
        this.show = asked.show;
        this.toTool({ type: 'show', show: asked.show });
        break;
      case 'cmd':
        if (asked.name === 'stop') return this.stop();
        if (asked.name) this.toTool({ type: 'cmd', name: asked.name, ...(asked.show ? { show: asked.show } : {}) });
        break;
    }
  }

  /// q or Ctrl-C: the capture shown is stopped, as its own q stops it; with none, the agent's.
  private stop() {
    const tool = this.tool;
    if (!tool) return this.parts.nothingToStop();
    const what = tool.mode === 'replay' ? 'the replay' : 'the capture';
    if (this.stopAsked) {
      this.parts.log.say('agent', `${what} is stopping already: it reads and writes what it has screenshotted first`);
      return;
    }
    this.stopAsked = true;
    this.parts.log.event('agent', `stopping ${what} (q): it reads and writes what it has screenshotted, then ends; the agent goes on`);
    this.toTool({ type: 'cmd', name: 'stop' });
  }

  private toTool(message: ToTool) {
    this.tool?.send({ ...message, viewer: 'terminal' });
  }

  private ended(dash: Dashboard, clean: boolean) {
    if (dash !== this.dash) return;
    this.dash = null;
    if (!clean) this.parts.restoreTerminal();
    this.deaths += 1;
    const where = this.parts.errorLog ? ` (its complaints, if it made any, are in ${this.parts.errorLog})` : '';
    if (this.deaths < 2 && this.spawn()) {
      this.parts.log.warn('agent', `the screen stopped${where}, and is started again`);
      return;
    }
    this.over = true;
    this.giveBack();
    this.parts.log.warn('agent', `the screen stopped${this.deaths > 1 ? ' twice' : ''}${where}: the log goes on as plain lines`);
  }

  /// The terminal is the plain log's again, and the tool draws for this screen no more.
  private giveBack() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    if (this.consoleWas) Object.assign(console, this.consoleWas);
    this.consoleWas = null;
    this.parts.log.divert(null);
    // (A viewer of another version than the tool's is sent no frames.)
    this.toTool({ type: 'ready', v: 0 });
    this.tool = null;
  }

  // MARK: - What the dashboard is told

  private said(entry: LogEntry) {
    const line: AgentLine = { at: clockTime(entry.at), area: entry.area, text: entry.text, ...(entry.warning ? { warn: true } : {}) };
    this.lines.push(line);
    if (this.lines.length > keptLines) this.lines.splice(0, this.lines.length - keptLines);
    this.lastSaid.push(entry);
    if (this.lastSaid.length > 5) this.lastSaid.shift();
    this.dash?.send(JSON.stringify({ type: 'agentLog', lines: [line] }));
  }

  private tellState() {
    if (!this.dash) return;
    const line = JSON.stringify({
      type: 'agentState', tool: this.tool !== null, title: 'TowerCollect agent', ...this.parts.standing(),
      ...(this.parts.logFile ? { logFile: this.parts.logFile } : {}),
    });
    if (line === this.stateSaid) return;
    this.stateSaid = line;
    this.dash.send(line);
  }
}

// MARK: - On this Mac

/// The dashboard's program, started with the agent's terminal as its screen and a socket as its
/// file 3. Null when there is no program there to start.
export function dashboardProcess(binary: string, errorLog: string): Dashboard | null {
  let errors: number | 'ignore' = 'ignore';
  try {
    errors = openSync(errorLog, 'a');
  } catch {
    // Its complaints go nowhere, then.
  }
  let child;
  try {
    child = spawn(binary, ['--fd', '3', '--agent'], { stdio: ['inherit', 'inherit', errors, 'pipe'] });
  } catch {
    return null;
  } finally {
    if (typeof errors === 'number') closeSync(errors);
  }
  const link = child.stdio[3] as Socket;
  link.setEncoding('utf8');
  link.on('error', () => {});
  const lines = new LineSplitter();
  const listeners: Array<(line: string) => void> = [];
  link.on('data', (chunk: string) => {
    for (const line of lines.push(chunk)) for (const each of listeners) each(line);
  });
  const ended = new Promise<{ clean: boolean }>((done) => {
    child.once('error', () => done({ clean: false }));
    child.once('exit', (code, signal) => done({ clean: code === 0 && signal === null }));
  });
  return {
    heard: (each) => { listeners.push(each); },
    send: (line) => { if (link.writable) link.write(line + '\n'); },
    ended,
    stop: () => { child.kill('SIGTERM'); },
  };
}

/// The terminal as a shell wants it, after a dashboard that crashed with it in its own state.
export function restoreTerminal() {
  try {
    execFileSync('stty', ['sane'], { stdio: ['inherit', 'ignore', 'ignore'] });
  } catch {
    // No terminal to put back.
  }
  process.stdout.write('\x1b[?1049l\x1b[?25h\x1b[0m\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l\x1b[?2004l\r\n');
}
