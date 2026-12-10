// What the agent says: one line to an event, in the terminal and in a file.
//
//   19:42:43   command   endBattle from phone d3f2
//   19:42:47 ! command   endBattle failed in 4.1s: the game's menu did not open
//
// The time, a "!" for what went wrong, what part of the agent it is about, and what happened.
// A line said again within a minute is folded: it is printed once, and how often it was said is
// added when the minute is up. (On 2026-12-09 one line came every second for 48 seconds.)

import { appendFileSync, renameSync, statSync } from 'node:fs';

export type Area = 'agent' | 'database' | 'sign-in' | 'phone' | 'command' | 'tool' | 'run' | 'capture' | 'viewer' | 'history' | 'push';

/// One line of the log. What it quotes may have lines of its own: they are joined.
export function logLine(at: Date, area: Area, text: string, warning: boolean): string {
  const one = text.split('\n').map((line) => line.trim()).filter((line) => line !== '').join(' | ');
  return `${at.toTimeString().slice(0, 8)} ${warning ? '!' : ' '} ${area.padEnd(8)}  ${one}`;
}

/// Tells a line said again within `windowMs` of its first saying from one that is news.
export class RepeatFolder {
  private said = new Map<string, { key: string; text: string; since: number; more: number }>();

  constructor(private windowMs = 60_000) {}

  /// The lines to print now: this one, or nothing when it has just been said.
  take(key: string, text: string, now: number): string[] {
    const id = key + '\0' + text;
    const before = this.said.get(id);
    if (before && now - before.since < this.windowMs) {
      before.more += 1;
      return [];
    }
    this.said.set(id, { key, text, since: now, more: 0 });
    return [text];
  }

  /// What to add for the lines whose minute is up: how often each was said besides. Those said
  /// once only are let go without a word.
  due(now: number): Array<{ key: string; text: string }> {
    const out: Array<{ key: string; text: string }> = [];
    for (const [id, each] of this.said) {
      if (now - each.since < this.windowMs) continue;
      if (each.more > 0) out.push({ key: each.key, text: `${each.text} (${each.more} more ${each.more === 1 ? 'time' : 'times'} in the last minute)` });
      this.said.delete(id);
    }
    return out;
  }
}

export interface LogOptions {
  /// Where it is kept as well; none is kept without one.
  file?: string;
  /// Says the detail too (TOWER_REMOTE_VERBOSE=1).
  verbose: boolean;
  colour: boolean;
  print?: (line: string) => void;
  clock?: () => Date;
  /// The file is started again when it is over this, and the old one kept beside it.
  maxBytes?: number;
}

export class Log {
  private folder = new RepeatFolder();
  private filing: boolean;
  private print: (line: string) => void;
  private clock: () => Date;

  constructor(private options: LogOptions) {
    this.filing = options.file !== undefined;
    this.print = options.print ?? ((line) => console.log(line));
    this.clock = options.clock ?? (() => new Date());
  }

  /// Says how often the folded lines were said, as their minutes run out.
  start() {
    setInterval(() => this.settle(), 5000).unref();
  }

  settle() {
    for (const { key, text } of this.folder.due(this.clock().getTime())) {
      const warning = key.startsWith('!');
      this.write(key.replace(/^!/, '') as Area, text, warning);
    }
  }

  /// Something that is news once: said again within a minute, it is folded.
  say(area: Area, text: string) { this.fold(area, text, false); }
  /// Something that went wrong, folded in the same way.
  warn(area: Area, text: string) { this.fold(area, text, true); }
  /// Something somebody did: said every time, however often.
  event(area: Area, text: string, warning = false) { this.write(area, text, warning); }
  /// Something only worth saying to somebody who is looking for a fault.
  detail(area: Area, text: string) { if (this.options.verbose) this.fold(area, text, false); }

  private fold(area: Area, text: string, warning: boolean) {
    for (const line of this.folder.take((warning ? '!' : '') + area, text, this.clock().getTime())) this.write(area, line, warning);
  }

  private write(area: Area, text: string, warning: boolean) {
    const at = this.clock();
    const line = logLine(at, area, text, warning);
    this.print(this.options.colour ? paint(line, warning) : line);
    this.keep(`${day(at)} ${line}\n`);
  }

  private keep(line: string) {
    const { file, maxBytes = 5 << 20 } = this.options;
    if (!file || !this.filing) return;
    try {
      if (size(file) >= maxBytes) renameSync(file, `${file}.1`);
      appendFileSync(file, line, { mode: 0o600 });
    } catch (problem) {
      // Said once: a log that cannot be kept is no reason to stop, or to say so at every line.
      this.filing = false;
      this.write('agent', `the log could not be written to ${file}, and is only shown here: ${problem instanceof Error ? problem.message : problem}`, true);
    }
  }
}

function day(at: Date): string {
  const two = (value: number) => String(value).padStart(2, '0');
  return `${at.getFullYear()}-${two(at.getMonth() + 1)}-${two(at.getDate())}`;
}

function size(file: string): number {
  try {
    return statSync(file).size;
  } catch {
    return 0;
  }
}

/// The time and the area dimmed, a warning in yellow.
function paint(line: string, warning: boolean): string {
  if (warning) return `\x1b[33m${line}\x1b[0m`;
  return `\x1b[2m${line.slice(0, 21)}\x1b[0m${line.slice(21)}`;
}

/// A length of time in few characters, for a line of the log: "0.4s", "42s", "4m 12s", "3h 05m".
export function lasted(ms: number): string {
  const seconds = Math.max(0, ms) / 1000;
  if (seconds < 10) return `${seconds.toFixed(1)}s`;
  if (seconds < 60) return `${Math.round(seconds)}s`;
  const whole = Math.round(seconds);
  if (whole < 3600) return `${Math.floor(whole / 60)}m ${String(whole % 60).padStart(2, '0')}s`;
  return `${Math.floor(whole / 3600)}h ${String(Math.floor((whole % 3600) / 60)).padStart(2, '0')}m`;
}
