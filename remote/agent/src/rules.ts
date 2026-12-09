// The agent's rules that need no database and no socket, so they can be tested alone.

import { commandMaxAgeMs, type Command, type CommandType } from '@towercollect/protocol';

/// Splits what a socket gives into lines: a line may come in pieces, and several at once.
export class LineSplitter {
  private held = '';

  push(chunk: string): string[] {
    this.held += chunk;
    const lines = this.held.split('\n');
    this.held = lines.pop() ?? '';
    return lines.filter((line) => line.length > 0);
  }
}

/// Why a command must not be acted on, or null when it may be. A command that waited longer
/// than a minute (the agent was away, the phone was offline) is refused: a tap in the game must
/// never fire long after it was asked for. `now` is by the database server's clock, as
/// `createdAt` is.
export function refusal(command: Partial<Command> | null, now: number): string | null {
  if (!command || typeof command.type !== 'string') return 'not a command';
  if (command.state !== 'pending') return 'already taken';
  if (typeof command.createdAt !== 'number') return 'the command does not say when it was sent';
  const age = now - command.createdAt;
  if (age > commandMaxAgeMs) return `sent ${Math.round(age / 1000)} seconds ago: too old to act on`;
  return null;
}

/// The name the capture tool knows a command by. The dashboard's own controls have their names.
export function toolCommandName(type: CommandType): string {
  return type === 'stopTool' ? 'stop' : type;
}

/// A database key for a run's id: the database refuses . # $ / [ and ] in keys.
export function safeKey(id: string): string {
  return id.replace(/[.#$/\[\]]/g, '_');
}

/// The speed a command may ask for: the game's own range, in halves.
export function speedAsked(value: unknown): number | null {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0 || value > 100) return null;
  return Math.round(value * 2) / 2;
}

/// The tier a command may ask for.
export function tierAsked(value: unknown): number | null {
  return typeof value === 'number' && Number.isInteger(value) && value >= 1 && value <= 99 ? value : null;
}

/// The arguments `./capture` is started with for a run on a tier.
export function captureArguments(socket: string, args: { tier: number; autoRestart: boolean; speed: number | null }): string[] {
  const said = ['--remote', socket, '--plain', '--auto-start', '--tier', String(args.tier)];
  if (args.autoRestart) said.push('--auto-restart');
  if (args.speed !== null) said.push('--speed', String(args.speed));
  return said;
}

/// Writes the newest value of each key at most once every `everyMs`: a frame that changes ten
/// times in a second is uploaded once, as it last was. A value the same as the last one written
/// is not written again.
export class Throttle {
  private waiting = new Map<string, string>();
  private written = new Map<string, string>();
  private due = new Map<string, number>();
  private timers = new Map<string, NodeJS.Timeout>();

  constructor(
    private everyMs: number,
    private write: (key: string, value: string) => void,
    private clock: () => number = Date.now,
  ) {}

  set(key: string, value: string) {
    if (this.written.get(key) === value && !this.waiting.has(key)) return;
    this.waiting.set(key, value);
    if (this.timers.has(key)) return;
    const wait = Math.max(0, (this.due.get(key) ?? 0) - this.clock());
    this.timers.set(key, setTimeout(() => this.flush(key), wait));
  }

  private flush(key: string) {
    this.timers.delete(key);
    const value = this.waiting.get(key);
    this.waiting.delete(key);
    if (value === undefined || this.written.get(key) === value) return;
    this.written.set(key, value);
    this.due.set(key, this.clock() + this.everyMs);
    this.write(key, value);
  }

  /// Lets go of everything: what was written is no longer known to be there.
  clear() {
    for (const timer of this.timers.values()) clearTimeout(timer);
    this.timers.clear();
    this.waiting.clear();
    this.written.clear();
    this.due.clear();
  }
}
