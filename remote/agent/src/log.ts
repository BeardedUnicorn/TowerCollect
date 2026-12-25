// What the agent says: one line to an event, in the terminal and in a file.
//
//   19:42:43   command   End battle, from the phone d3f2
//   19:42:47 ! command   End battle: failed in 4.1s. The game's menu did not open.
//
// The time, a "!" for what went wrong, what part of the agent it is about, and what happened, in the words the
// apps have for it (since 2026-12-24; rules.ts `commandWords`): the Mac app shows these lines.
// A line said again within a minute is folded: it is printed once, and how often it was said is
// added when the minute is up. (On 2026-12-09 one line came every second for 48 seconds.)
//
// The Mac app is told every line as well (`listen`, macLink.ts): its AGENT LOG. The file has them
// all, whoever else does.

import { appendFileSync, renameSync, statSync } from 'node:fs';

export type Area = 'agent' | 'database' | 'sign-in' | 'phone' | 'command' | 'tool' | 'run' | 'capture' | 'viewer' | 'history' | 'push';

/// What is said, on one line: what it quotes may have lines of its own, and they are joined.
export function oneLine(text: string): string {
  return text.split('\n').map((line) => line.trim()).filter((line) => line !== '').join(' | ');
}

/// One line of the log.
export function logLine(at: Date, area: Area, text: string, warning: boolean): string {
  return `${clockTime(at)} ${warning ? '!' : ' '} ${area.padEnd(8)}  ${oneLine(text)}`;
}

/// "19:42:43".
export const clockTime = (at: Date) => at.toTimeString().slice(0, 8);

/// A line of the log, for the Mac app to draw.
export interface LogEntry { at: Date; area: Area; text: string; warning: boolean }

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
  private sink: ((entry: LogEntry) => void) | null = null;
  /// Those told of every line as well, wherever it goes (the Mac app's AGENT LOG).
  private listeners = new Set<(entry: LogEntry) => void>();
  /// The last lines said, for a sink that comes after them.
  private recent: LogEntry[] = [];

  constructor(private options: LogOptions) {
    this.filing = options.file !== undefined;
    this.print = options.print ?? ((line) => console.log(line));
    this.clock = options.clock ?? (() => new Date());
  }

  /// From here on each line goes to `sink` in place of the terminal (the agent's screen has the
  /// terminal), the last hundred said before it first; null gives them back to it. The file is
  /// written as before.
  divert(sink: ((entry: LogEntry) => void) | null) {
    this.sink = sink;
    if (sink) for (const entry of this.recent) sink(entry);
  }

  /// Tells `each` of every line from here on, the last hundred said before it first. The function
  /// returned stops it.
  listen(each: (entry: LogEntry) => void): () => void {
    for (const entry of this.recent) each(entry);
    this.listeners.add(each);
    return () => { this.listeners.delete(each); };
  }

  /// A line as the terminal is given it: in colour where it has colour.
  printed({ at, area, text, warning }: LogEntry): string {
    return this.options.colour ? paintedLine(at, area, text, warning) : logLine(at, area, text, warning);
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
    const entry = { at, area, text: oneLine(text), warning };
    this.recent.push(entry);
    if (this.recent.length > 100) this.recent.shift();
    if (this.sink) this.sink(entry);
    else this.print(this.printed(entry));
    for (const each of this.listeners) each(entry);
    this.keep(`${day(at)} ${logLine(at, area, text, warning)}\n`);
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

// MARK: - In colour
//
// For the terminal alone, in its own sixteen colours, so they suit whatever theme it has. A colour
// says which part of the agent a line is of; yellow is trouble, whichever part it is of.

/// What a phone did is cyan, the game and the tool that works it green, and the cloud magenta.
const areaColours: Record<Area, string> = {
  agent: '1',
  phone: '1;36', command: '1;36',
  tool: '1;32', run: '1;32', capture: '1;32', viewer: '1;32',
  database: '1;35', push: '1;35', history: '1;35', 'sign-in': '1;35',
};

/// Text in a colour, and then `base`, the colour of what it is in the midst of.
const inked = (codes: string, text: string, base = '') => `\x1b[${codes}m${text}\x1b[0m${base && `\x1b[${base}m`}`;

/// The line as `logLine` has it, in colour.
export function paintedLine(at: Date, area: Area, text: string, warning: boolean): string {
  const line = logLine(at, area, text, warning);
  const time = line.slice(0, 8), said = line.slice(21);
  const mark = warning ? inked('1;33', '!') : ' ';
  return `${inked('2', time)} ${mark} ${inked(areaColours[area], area)}${' '.repeat(21 - 11 - area.length)}${warning ? `\x1b[33m${wording(area, said, '33')}\x1b[0m` : wording(area, said, '')}`;
}

/// The words that matter in what is said: a command's name, how it ended, and the phone it is of.
function wording(area: Area, text: string, base: string): string {
  const phones = (part: string) => part.replace(/\bphone \w+/g, (phone) => inked('36', phone, base));
  if (area !== 'command') return area === 'phone' ? phones(text) : text;
  // (The command in its words, up to who sent it or how it ended: "Game speed x4.5, from …", "End battle: failed …".)
  const [, name, rest = ''] = /^(.*?)(, from .*|: .*)?$/.exec(text)!;
  let ended = false;
  const told = rest.replace(/: (done|failed|refused)\b|\bphone \w+/g, (all, how: string | undefined) => {
    if (!how) return ended ? all : inked('36', all, base);
    // (Once: what is said of it after may have the same word.)
    if (ended) return all;
    ended = true;
    return `: ${inked(how === 'done' ? '32' : '1;31', how, base)}`;
  });
  return inked(base ? `1;${base}` : '1', name, base) + told;
}

/// Whether to say things in colour: in a terminal, unless it is told not to (NO_COLOR, TERM=dumb);
/// FORCE_COLOR settles it either way.
export function colourful(env: Record<string, string | undefined>, terminal: boolean): boolean {
  if (env.FORCE_COLOR) return env.FORCE_COLOR !== '0';
  return terminal && !env.NO_COLOR && env.TERM !== 'dumb';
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
