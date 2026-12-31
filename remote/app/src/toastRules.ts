// Which commands are said in a toast, for how long, and in what words. Kept apart from the
// component (Toasts.tsx) so the rules can be tested without a screen.

import { battleOf } from '@towercollect/protocol/plans';
import type { CommandType } from '@towercollect/protocol';
import { speedText } from './blocks/format';
import { collectRows } from './collect';
import { stillWaiting, waitMs, type SentCommand } from './remote';

/// The three things a toast can say: still going, done, or failed. Sending, received and working
/// follow each other within a second, so they are one step here.
export type Phase = 'working' | 'done' | 'failed';

export interface Toast {
  command: SentCommand;
  phase: Phase;
  /// When it leaves the screen by itself.
  expiresAt: number;
  /// Whether a failure can be sent again from the toast.
  retry: boolean;
}

const names: Record<CommandType, string> = {
  pause: 'Pause', resume: 'Resume', stopTool: 'Stop capture', endBattle: 'End battle', setEndWave: 'End at a wave', setSpeed: 'Game speed',
  setAutoRestart: 'Auto-restart', setUpgradePreset: 'Upgrade preset', setCardPreset: 'Card preset', setWorkshopPreset: 'Workshop preset', setCollect: 'Switch', start: 'Start', startRun: 'Start run', startMonitor: 'Start monitoring',
  refreshHistory: 'Refresh history', setPhoneLink: 'Phone link', setCollection: 'Collection',
  saveSetup: 'Save the setup', removeSetup: 'Delete the setup', queueAdd: 'Add to queue', queueEdit: 'Change in the queue', queueMove: 'Move in the queue', queueRemove: 'Take out of the queue', queueGo: 'Continue the queue',
  setGoal: 'Goal', setAlerts: 'Alerts',
};

/// The command in a few words: "Game speed 6×", "Card preset: Tournament".
export function describe(command: SentCommand): string {
  const args = command.args ?? {};
  switch (command.type) {
    case 'setSpeed': return `${names.setSpeed} ${args.speed != null ? speedText(args.speed) : ''}`.trim();
    case 'setEndWave': return args.endWave != null ? `End at wave ${args.endWave.toLocaleString('en-US')}` : `${names.setEndWave} off`;
    case 'setAutoRestart': return `${names.setAutoRestart} ${args.on ? 'on' : 'off'}`;
    case 'setCollect': return `${collectRows.find((row) => row.id === args.what)?.name ?? names.setCollect} ${args.on ? 'on' : 'off'}`;
    case 'setUpgradePreset': case 'setCardPreset': case 'setWorkshopPreset': return `${names[command.type]}: ${args.name}`;
    case 'startRun': return `Start ${args.dissonant ? 'Dissonant ' : ''}Tier ${args.tier}`;
    case 'start': return args.kind === 'inHand' ? 'Record current battle'
      : args.kind === 'tournament' ? (args.when === 'now' ? 'Enter the tournament' : 'Next: the tournament')
      : `${args.when === 'now' ? 'Start' : 'Next:'} ${args.kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${args.tier}`;
    case 'saveSetup': return `${names.saveSetup}: ${args.setup?.name ?? ''}`;
    case 'queueAdd': return args.setup ? `${args.to === 0 ? 'Next' : 'In the queue'}: ${battleOf(args.setup.start)}` : names.queueAdd;
    case 'queueEdit': return args.setup ? `Changed in the queue: ${battleOf(args.setup.start)}` : names.queueEdit;
    case 'queueRemove': return args.name ? `Out of the queue: ${args.name}` : names.queueRemove;
    case 'setGoal': return args.goal ? `Goal: ${args.goal.name}` : 'Goal taken away';
    case 'setPhoneLink': return `${names.setPhoneLink} ${args.on ? 'on' : 'off'}`;
    case 'setCollection': return args.name === 'full' ? 'Every wave on' : args.name === 'lean' ? 'Lean collection' : 'Every wave off';
    default: return names[command.type] ?? command.type;
  }
}

/// The control a command came from: a newer command from the same one says all there is to say,
/// so only the newest of each is shown. Pause and Resume are one button; so are the ways to start.
export function controlOf(command: SentCommand): string {
  switch (command.type) {
    case 'pause': case 'resume': return 'pause';
    case 'start': case 'startRun': case 'startMonitor': return 'start';
    case 'setCollect': return `setCollect:${command.args?.what ?? ''}`;
    default: return command.type;
  }
}

/// How long a command may sit unsent before the toast says it is waiting for a connection.
export const unsentAfterMs = 5_000;

/// The word beside a toast's title.
export function phaseWord(toast: Toast, now = Date.now()): string {
  if (toast.phase === 'done') return 'Done';
  if (toast.phase === 'failed') return 'Failed';
  return toast.command.state === 'pending' && now - toast.command.createdAt >= unsentAfterMs ? 'Waiting to send' : 'Working';
}

/// The Mac's reply, as a sentence: it writes them lower-case.
export function replyText(message: string | null | undefined): string | null {
  const text = message?.trim();
  if (!text) return null;
  return text[0].toUpperCase() + text.slice(1);
}

/// How long a toast stays once it has its answer: a bare Done is read at a glance, a reply in words
/// needs time to read, and a failure of before the app was opened stays two minutes (`ShowOptions.since`).
export function stayMs(command: SentCommand): number {
  if (command.state === 'failed') return 120_000;
  const reply = replyText(command.message);
  return reply ? Math.min(6_000 + reply.length * 50, 15_000) : 4_000;
}

/// Commands that asked before they were sent (they end a battle or the tool, or may spend gems on a
/// tournament's ticket): they are sent again from their own button, which asks again, never from a toast.
function askedFirst(command: SentCommand): boolean {
  return command.type === 'endBattle' || command.type === 'stopTool'
    || command.type === 'start' && (command.args?.when === 'now' || command.args?.kind === 'tournament');
}

export interface ShowOptions {
  /// When the app was opened: a failure since then stays until it is dismissed, however long that is.
  since?: number;
  /// Dismissed by hand.
  hidden?: ReadonlySet<string>;
  /// Which commands are said here at all (the Mac app says only what its controls cannot).
  only?: (command: SentCommand) => boolean;
  /// While toasts are pointed at or touched (`until` Infinity), and a little while after: what was
  /// on the screen when the hold began (`since`) stays until it ends.
  held?: { since: number; until: number };
  /// The most shown at once.
  most?: number;
}

/// The one toast that stands for all of them where there is room for one (the phone): the newest failure, else the newest.
export function foremost(toasts: readonly Toast[]): Toast | undefined {
  return toasts.filter((toast) => toast.phase === 'failed').at(-1) ?? toasts.at(-1);
}

/// The toasts to show, oldest first (the newest sits nearest the edge they are anchored to).
/// `commands` is the newest first, as `RemoteData.commands` has them.
export function toastsToShow(commands: readonly SentCommand[], now = Date.now(), options: ShowOptions = {}): Toast[] {
  const { hidden, only, held, since, most = 3 } = options;
  const seen = new Set<string>();
  const shown: Toast[] = [];
  for (const command of commands) {
    const control = controlOf(command);
    // Only the newest command of a control is said, whether or not it is shown here.
    if (seen.has(control)) continue;
    seen.add(control);
    if (hidden?.has(command.id) || (only && !only(command))) continue;
    const phase: Phase = command.state === 'done' ? 'done' : command.state === 'failed' ? 'failed' : 'working';
    if (phase === 'working' && !stillWaiting(command, now)) continue;
    const answeredAt = command.updatedAt ?? command.createdAt;
    const base = phase === 'working' ? command.createdAt + waitMs : phase === 'failed' && since != null && answeredAt >= since ? Infinity : answeredAt + stayMs(command);
    const expiresAt = held && phase !== 'working' && base > held.since ? Math.max(base, held.until) : base;
    if (expiresAt <= now) continue;
    shown.push({ command, phase, expiresAt, retry: phase === 'failed' && !askedFirst(command) });
    if (shown.length === most) break;
  }
  return shown.reverse();
}
