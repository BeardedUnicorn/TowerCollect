// The Unix socket the capture tool talks to the agent over: who is on it, and its lines.
//
// A connection is nobody until it says hello (a second agent looking whether there is a first
// connects too, and goes: it must not take the place of a capture). One tool has the socket at a
// time; which of two it is, `mayAttach` says (rules.ts). Every tool tries again when it is let go.

import { existsSync, mkdirSync, unlinkSync } from 'node:fs';
import { connect, createServer, type Server, type Socket } from 'node:net';
import { dirname } from 'node:path';
import type { FromTool, SocketHello, ToTool } from '@towercollect/protocol';
import { LineSplitter, mayAttach, someoneListens } from './rules.ts';

export interface AttachedTool {
  readonly hello: SocketHello;
  readonly mode: SocketHello['mode'];
  send(message: ToTool): void;
}

export interface ToolHandlers {
  /// A tool has the socket. `again`: it is the one that had it last, come back.
  attached(tool: AttachedTool, again: boolean): void;
  message(message: Exclude<FromTool, SocketHello>, tool: AttachedTool): void;
  /// The tool is no longer there; `by` is the one that has taken its place, when one has.
  gone(tool: AttachedTool, by: SocketHello | null): void;
  /// A tool was not let in, because of the one there is. (Said once for each: it goes on trying.)
  refused(hello: SocketHello, by: AttachedTool): void;
  /// A line that could not be taken, or a fault of the socket's own.
  trouble(what: string): void;
}

class Attached implements AttachedTool {
  constructor(readonly hello: SocketHello, readonly socket: Socket) {}
  get mode() { return this.hello.mode; }
  send(message: ToTool) {
    if (this.socket.writable) this.socket.write(JSON.stringify(message) + '\n');
  }
}

export class ToolSocket {
  private now: Attached | null = null;
  private lastPid: number | null = null;
  private refusedPids = new Set<number>();
  private server: Server;

  constructor(private handlers: ToolHandlers) {
    this.server = createServer((socket) => this.connected(socket));
  }

  get tool(): AttachedTool | null { return this.now; }

  /// Listens, in place of a file left there by an agent that is gone. Rejects when it cannot, and
  /// when an agent is listening there: two started together each found no other before they
  /// signed in (main.ts), and the second would have taken the file from the first.
  async listen(path: string): Promise<void> {
    mkdirSync(dirname(path), { recursive: true });
    if (existsSync(path)) {
      if (await someoneListens(path, (at) => connect(at))) throw new Error('Another agent is already running on the Mac: stop that one first');
      unlinkSync(path);
    }
    await new Promise<void>((done, fail) => {
      this.server.once('error', fail);
      this.server.listen(path, () => {
        this.server.off('error', fail);
        this.server.on('error', (problem) => this.handlers.trouble(`The link to the capture has a fault: ${problem.message}`));
        done();
      });
    });
  }

  close() {
    if (this.server.listening) this.server.close();
    this.now?.socket.destroy();
  }

  private connected(socket: Socket) {
    let mine: Attached | null = null;
    const lines = new LineSplitter();
    socket.setEncoding('utf8');
    socket.on('error', () => {});
    socket.on('close', () => {
      if (mine === null || this.now !== mine) return;
      this.now = null;
      this.handlers.gone(mine, null);
    });
    socket.on('data', (chunk: string) => {
      for (const line of lines.push(chunk)) {
        if (mine !== null && this.now !== mine) return;
        let message: FromTool;
        try {
          message = JSON.parse(line) as FromTool;
        } catch {
          this.handlers.trouble(`A line from the capture could not be read: ${line.slice(0, 80)}`);
          continue;
        }
        try {
          if (mine !== null) {
            if (message.type !== 'remoteHello') this.handlers.message(message, mine);
          } else if (message.type === 'remoteHello') {
            mine = this.hello(message, socket);
            if (mine === null) return;
          }
        } catch (problem) {
          this.handlers.trouble(`A line from the capture could not be acted on (${message.type}): ${problem}`);
        }
      }
    });
  }

  private hello(hello: SocketHello, socket: Socket): Attached | null {
    const before = this.now;
    if (before && !mayAttach(before.hello, hello)) {
      if (!this.refusedPids.has(hello.pid)) {
        this.refusedPids.add(hello.pid);
        this.handlers.refused(hello, before);
      }
      socket.destroy();
      return null;
    }
    const mine = new Attached(hello, socket);
    const same = before?.hello.pid === hello.pid;
    const again = this.lastPid === hello.pid;
    this.now = mine;
    this.lastPid = hello.pid;
    this.refusedPids.delete(hello.pid);
    if (before) {
      before.socket.destroy();
      if (!same) this.handlers.gone(before, hello);
    }
    this.handlers.attached(mine, again);
    return mine;
  }
}
