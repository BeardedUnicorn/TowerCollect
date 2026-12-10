// The agent's rules that need no database and no socket, so they can be tested alone.

import {
  collects,
  commandMaxAgeMs,
  dissonantChoices,
  type CaptureState,
  type Collect,
  type Command,
  type CommandType,
  type DissonantChoice,
  type RemoteStatus,
  type RunSummary,
  type Totals,
  type WidgetSummary,
} from '@towercollect/protocol';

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

/// The Dissonant choice a command asked for, or null for one it could not mean (none asked is undefined).
export function dissonantAsked(value: unknown): DissonantChoice | null | undefined {
  if (value === undefined || value === null || value === '') return undefined;
  return typeof value === 'string' && (dissonantChoices as string[]).includes(value) ? (value as DissonantChoice) : null;
}

/// Whether something is listening on a Unix socket: an agent already running takes its tool
/// there. A file nobody answers on (left by an agent that was killed) is not one.
export function someoneListens(path: string, connect: (path: string) => { once(event: string, heard: () => void): unknown; destroy(): void; setTimeout(ms: number, late: () => void): unknown }): Promise<boolean> {
  return new Promise((answer) => {
    const socket = connect(path);
    const say = (there: boolean) => { socket.destroy(); answer(there); };
    socket.once('connect', () => say(true));
    socket.once('error', () => say(false));
    socket.setTimeout(1000, () => say(false));
  });
}

/// What `towercollect --card-preset` printed: whether the game's card preset was switched, what
/// to say of it, and the presets the Cards screen showed. Its last line is one of JSON; with none
/// that can be read, the switch is not known to have been made.
export function cardSwitchSaid(stdout: string): { done: boolean; message: string; cardPreset?: string; presets: string[] } {
  const lines = stdout.split('\n').map((line) => line.trim()).filter((line) => line.startsWith('{'));
  try {
    const said = JSON.parse(lines[lines.length - 1] ?? '') as { done?: unknown; message?: unknown; cardPreset?: unknown; presets?: unknown };
    return {
      done: said.done === true,
      message: typeof said.message === 'string' ? said.message : 'the tool did not say how the switch went',
      ...(typeof said.cardPreset === 'string' ? { cardPreset: said.cardPreset } : {}),
      presets: Array.isArray(said.presets) ? said.presets.filter((each): each is string => typeof each === 'string') : [],
    };
  } catch {
    return { done: false, message: 'the tool did not say how the switch went', presets: [] };
  }
}

/// What a command asked a run to be started without, or null for something it could not mean.
export function withoutAsked(value: unknown): Collect[] | null {
  if (value === undefined || value === null) return [];
  if (!Array.isArray(value) || value.some((each) => !(collects as unknown[]).includes(each))) return null;
  return collects.filter((each) => value.includes(each));
}

/// The arguments `./capture` is started with. With a tier: a run on it, started from the main
/// menu (a Dissonant run when one is asked for). With none: a monitor, which starts no battle
/// and keeps the game at the speed it finds.
export function captureArguments(socket: string, args: { tier: number | null; autoRestart: boolean; speed: number | null; dissonant?: DissonantChoice; without?: Collect[] }): string[] {
  const said = ['--remote', socket, '--plain'];
  // What the phone's switches leave out: --no-gems, --no-demon, --no-upgrades.
  for (const each of args.without ?? []) said.push(`--no-${each}`);
  if (args.tier === null) {
    said.push('--keep-speed');
    if (args.autoRestart) said.push('--auto-restart');
    return said;
  }
  said.push('--auto-start', '--tier', String(args.tier));
  if (args.dissonant) said.push(...(args.dissonant === 'keep' ? ['--dissonant'] : ['--dissonant', args.dissonant]));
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

// MARK: - The widgets' figures

/// What the battle in hand has earned so far, as the status says it: newer than the history,
/// which is read again only when a battle starts or ends.
export interface LiveEarnings {
  coinsEarned?: number | null;
  cellsEarned?: number | null;
}

const dayMs = 24 * 60 * 60_000;

/// Midnight, by this machine's clock, of the day `now` is in.
export function localMidnight(now: number): number {
  const day = new Date(now);
  day.setHours(0, 0, 0, 0);
  return day.getTime();
}

/// What was earned today and in the seven days ending now.
///
/// A battle counts toward a period when it was last seen inside it (`lastAt`): a battle that
/// went past midnight is today's, whole, but for the time captured, which is only its part
/// inside the period. With `live` (a capture is running), the live run's last battle is still
/// going: it lasts until `now`, and its coins and cells are the status's when those are more.
/// `dayStart` is today's midnight (the Mac's local day unless given).
export function periodTotals(runs: RunSummary[], live: LiveEarnings | null, now: number, dayStart = localMidnight(now)): { today: Totals; week: Totals } {
  const today: Totals = { coins: 0, cells: 0, gems: 0, capturedMs: 0, battles: 0 };
  const week: Totals = { coins: 0, cells: 0, gems: 0, capturedMs: 0, battles: 0 };
  const weekStart = now - 7 * dayMs;
  const amount = (value: number | null | undefined) => (typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 0);
  for (const run of runs) {
    const battles = run.battles ?? [];
    battles.forEach((battle, index) => {
      const going = live !== null && run.live && index === battles.length - 1;
      const lastAt = going ? Math.max(battle.lastAt, now) : battle.lastAt;
      const coins = Math.max(amount(battle.coinsValue), going ? amount(live.coinsEarned) : 0);
      const cells = Math.max(amount(battle.cellsValue), going ? amount(live.cellsEarned) : 0);
      for (const [total, start] of [[today, dayStart], [week, weekStart]] as const) {
        if (lastAt < start) continue;
        total.coins += coins;
        total.cells += cells;
        total.gems += amount(battle.gems);
        total.capturedMs += Math.max(0, lastAt - Math.max(battle.began, start));
        total.battles += 1;
      }
    });
  }
  return { today, week };
}

/// The figures the phone's widgets show. The run is null unless a capture is running and the
/// status is a capture's own (not a replay's or a viewer's).
export function widgetSummary(status: RemoteStatus | null, capture: CaptureState, runs: RunSummary[], now: number, dayStart = localMidnight(now)): WidgetSummary {
  const running = status !== null && status.mode === 'capture' && status.state !== 'stopped' && (capture === 'running' || capture === 'starting');
  const totals = periodTotals(runs, running ? status : null, now, dayStart);
  return {
    run: running
      ? {
          state: status.state,
          tier: status.tier ?? null,
          wave: status.wave ?? null,
          battle: status.battle,
          coinsEarnedText: status.coinsEarnedText ?? null,
          coinsPerHour: status.coinsPerHour ?? null,
        }
      : null,
    today: totals.today,
    week: totals.week,
    at: now,
  };
}

/// What of a summary matters for telling a change: all but when it was made, and the time
/// captured to the minute (it grows with every look at a running battle).
export function widgetKey(summary: WidgetSummary): string {
  const minutes = (totals: Totals) => ({ ...totals, capturedMs: Math.floor(totals.capturedMs / 60_000) });
  return JSON.stringify({ run: summary.run, today: minutes(summary.today), week: minutes(summary.week) });
}

/// When a summary is pushed to the phones: at once when it is urgent (a battle started or
/// ended, the capture stopped, an alert goes with it); otherwise only when it has changed, and
/// at most once every `everyMs`.
export class PushPace {
  private lastAt = -Infinity;
  private lastKey: string | null = null;

  constructor(private everyMs = 60_000) {}

  /// True when this summary is to be sent now (and it is then taken as sent).
  take(key: string, now: number, urgent = false): boolean {
    if (!urgent && (key === this.lastKey || now - this.lastAt < this.everyMs)) return false;
    this.lastAt = now;
    this.lastKey = key;
    return true;
  }
}
