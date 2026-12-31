// The agent's rules that need no database and no socket, so they can be tested alone.

import {
  type MacPower,
  maxTicketGems,
  type BattleSummary,
  collects,
  inviteKey,
  commandMaxAgeMs,
  dissonantChoices,
  highestEndWave,
  lowestEndWave,
  startKinds,
  type AgentState,
  type CaptureState,
  type Collect,
  type Command,
  type CommandArgs,
  type CommandType,
  type DissonantChoice,
  type DissonantPresets,
  type CollectAsked,
  type StartKind,
  type StartWhen,
  type RemoteStatus,
  type RunSummary,
  type SocketHello,
  type Totals,
  type Trouble,
  type ViewRequest,
  type WidgetAsked,
  type WidgetBattle,
  type WidgetSummary,
} from '@towercollect/protocol';
import { alertRows, battleOf, endsAt, longestName, type AlertChoices, type AlertKind, type Goal, type SetupStart, type StartSetup } from '@towercollect/protocol/plans';
import { earnedBetween, earnedBy, gameLength, localMidnight } from '@towercollect/protocol/days';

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

// MARK: - How a message is worded
//
// Since 2026-12-24 what the agent says is written for the Mac app and the phone, which show it as it is
// (docs/development.md, "How a message is worded"): a sentence with a capital first, no full stop after one
// alone, and nothing of the command line or the disk.

/// A message as it is shown: with a capital first. (What the system says of a fault, and a capture of before
/// 2026-12-24, begin as they like.)
export function sentence(text: string): string {
  const said = text.trim();
  return said === '' ? '' : said[0].toUpperCase() + said.slice(1);
}

/// A sentence set after a colon in a longer one: its first word small again, where it is a word that has a
/// capital only for beginning a sentence. A name stays as it is (Tier 9, Workshop, BATTLE, Auto-restart).
export function afterColon(text: string): string {
  const said = text.trim();
  return /^(The|A|An|It|Its|No|Nothing|Nobody|Another|That|This|There|Those|Not|Only|Something)\b/.test(said) ? said[0].toLowerCase() + said.slice(1) : said;
}

/// Sentences as one message: one alone has no full stop, two and more have one each.
export function sentences(...parts: Array<string | null | undefined | false>): string {
  const said = parts.filter((each): each is string => typeof each === 'string' && each.trim() !== '').map(sentence);
  if (said.length === 0) return '';
  if (said.length === 1 && !/[.!?] /.test(said[0])) return said[0].replace(/\.$/, '');
  return said.map((each) => (/[.!?]$/.test(each) ? each : `${each}.`)).join(' ');
}

const collectWords: Record<string, string> = { gems: 'Gems', demon: 'Demon Mode', upgrades: 'Upgrade buying' };
const tabWords: Record<string, string> = { attack: 'Attack', defense: 'Defense', utility: 'Utility', weapons: 'UW' };

/// A capture as it is started, in the words of the controls it was asked for with: "Tier 1, Auto-restart on". The
/// log's line of a start: the arguments themselves are in the launch's own file (machine.ts `startCapture`).
export function launchWords(args: { tier: number | null; autoRestart: boolean; speed: number | null; dissonant?: DissonantChoice; endWave?: number; without?: Collect[]; upgrades?: string | null; when?: StartWhen; kind?: StartKind; ticketGems?: number; collect?: CollectAsked }): string {
  const tournament = args.kind === 'tournament', inHand = !tournament && args.tier === null;
  const tab = args.dissonant && tabWords[args.dissonant];
  const without = args.without ?? [];
  return [
    inHand ? 'the current battle, as it stands' : tournament ? 'Tournament' : `${args.dissonant ? 'Dissonant ' : ''}Tier ${args.tier}${tab ? `, no ${tab}` : ''}`,
    args.dissonant && args.endWave ? endsAt(args.endWave) : null,
    tournament && args.ticketGems ? `a ticket for up to ${args.ticketGems} gems` : null,
    !inHand && args.when === 'now' ? 'ending the current battle first' : null,
    `Auto-restart ${args.autoRestart ? 'on' : 'off'}`,
    !inHand && args.speed !== null ? `Game speed x${args.speed}` : null,
    args.upgrades && !without.includes('upgrades') ? `upgrade preset ${args.upgrades}` : null,
    ...without.map((each) => `${collectWords[each] ?? each} off`),
    args.collect === 'full' ? 'Every wave on' : args.collect === 'lean' ? 'lean collection' : null,
  ].filter((each): each is string => each !== null).join(', ');
}

/// A command in a few words, as the log says it: what was pressed, and what of its details matters ("Game speed
/// x4.5", "Card preset Farm", "Start Tier 9 next"). Said before the command is looked at, so of whatever was sent.
export function commandWords(type: string, args?: unknown): string {
  const said = (args && typeof args === 'object' ? args : {}) as Record<string, unknown>;
  const name = typeof said.name === 'string' ? ` ${said.name}` : '';
  const on = said.on === true ? 'on' : 'off';
  const setup = said.setup && typeof said.setup === 'object' ? (said.setup as { name?: unknown; start?: unknown }) : null;
  const start = setup?.start && typeof setup.start === 'object' ? (setup.start as SetupStart) : null;
  const battle = start && ['battle', 'dissonant', 'tournament'].includes(start.kind) ? battleOf(start).replace(' · ', ', ') : 'a battle';
  const tier = `${said.dissonant || said.kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${typeof said.tier === 'number' ? said.tier : '?'}`;
  const when = said.when === 'now' ? 'now' : 'next';
  switch (type) {
    case 'pause': return 'Pause';
    case 'resume': return 'Resume';
    case 'stopTool': return 'Stop';
    case 'endBattle': return 'End battle';
    case 'setEndWave': return typeof said.endWave === 'number' ? `End at wave ${said.endWave.toLocaleString('en-US')}` : 'End at a wave off';
    case 'setSpeed': return `Game speed${typeof said.speed === 'number' ? ` x${said.speed}` : ''}`;
    case 'setAutoRestart': return `Auto-restart ${on}`;
    case 'setUpgradePreset': return `Upgrade preset${name}`;
    case 'setCardPreset': return `Card preset${name}`;
    case 'setWorkshopPreset': return `Workshop preset${name}`;
    case 'setCollect': return `${collectWords[String(said.what)] ?? 'Switch'} ${on}`;
    case 'setCollection': return said.name === 'full' ? 'Every wave on' : said.name === 'lean' ? 'Lean collection' : 'Every wave off';
    case 'startMonitor': return 'Record the current battle';
    case 'startRun': return `Start ${tier}`;
    case 'start':
      if (said.kind === 'inHand' || (said.kind === undefined && said.tier === undefined && !said.dissonant)) return 'Record the current battle';
      if (said.kind === 'tournament') return `Enter the tournament ${when}` + (typeof said.ticketGems === 'number' && said.ticketGems > 0 ? `, a ticket for up to ${said.ticketGems} gems` : '');
      return `Start ${tier} ${when}` + (said.kind === 'dissonant' && typeof said.endWave === 'number' ? `, ${endsAt(said.endWave)}` : '');
    case 'refreshHistory': return 'Refresh history';
    case 'setPhoneLink': return `Phone link ${on}`;
    case 'saveSetup': return `Save the setup${typeof setup?.name === 'string' && setup.name.trim() !== '' ? ` ${setup.name.trim()}` : ''}`;
    case 'removeSetup': return 'Delete a setup';
    case 'queueAdd': return `Add ${battle} to the queue${said.to === 0 ? ', as the next battle' : ''}`;
    case 'queueEdit': return `Change ${battle} in the queue`;
    case 'queueMove': return 'Move a battle in the queue';
    case 'queueRemove': return 'Take a battle out of the queue';
    case 'queueGo': return 'Continue the queue';
    case 'setGoal': return said.goal ? 'Set a goal' : 'Take the goal away';
    case 'setAlerts': return 'Change the alerts';
    default: return `Command ${type}`;
  }
}

/// Who a command came from, for the log's line of it: "the Mac app", "the phone dk3j9".
export function senderWords(from: 'mac' | 'phone', device: string | undefined): string {
  if (from === 'mac') return 'the Mac app';
  // (A phone that gives the Mac app's name is refused: the line of it does not take its word.)
  if (device === 'mac') return 'a phone calling itself the Mac app';
  return device ? `the ${phoneName(device)}` : 'a phone';
}

/// Why a command must not be acted on, or null when it may be. A command that waited longer
/// than a minute (the agent was away, the phone was offline) is refused: a tap in the game must
/// never fire long after it was asked for. `now` is by the database server's clock, as
/// `createdAt` is. A phone that was cut off sends its command when it is back, and the database
/// stamps it then: when it was tapped (`askedAt`) is what counts.
export function refusal(command: Partial<Command> | null, now: number): string | null {
  if (!command || typeof command.type !== 'string') return 'This is not a command';
  if (command.state !== 'pending') return 'This command was already taken';
  if (typeof command.createdAt !== 'number') return 'The command does not say when it was sent';
  // When it was tapped is what its age is counted from, and a command must say it: one that does
  // not, queued on a phone that was cut off, is stamped by the database only when the phone is
  // back, and would be done an hour late as if it were new. (An app older than 2026-12-14 leaves
  // it out when it has not yet heard the database's clock: such a command is refused.)
  if (typeof command.askedAt !== 'number') return 'The command does not say when it was asked for: update the app that sent it';
  const asked = Math.min(command.askedAt, command.createdAt);
  const age = now - asked;
  if (age > commandMaxAgeMs) return `Not done: this was sent ${Math.round(age / 1000)} seconds ago, too long ago to act on`;
  return argsProblem(command.args);
}

/// The type each of a command's arguments is read as (CommandArgs here, RemoteArgs in Swift).
const argTypes: Record<keyof CommandArgs, (value: unknown) => boolean> = {
  speed: (value) => typeof value === 'number' && Number.isFinite(value),
  on: (value) => typeof value === 'boolean',
  what: (value) => typeof value === 'string',
  without: (value) => Array.isArray(value) && value.every((each) => typeof each === 'string'),
  withSwitches: (value) => typeof value === 'boolean',
  upgrades: (value) => typeof value === 'string',
  name: (value) => typeof value === 'string',
  tier: (value) => typeof value === 'number' && Number.isInteger(value),
  dissonant: (value) => typeof value === 'string',
  endWave: (value) => typeof value === 'number' && Number.isInteger(value) && value >= lowestEndWave && value <= highestEndWave,
  kind: (value) => typeof value === 'string',
  when: (value) => value === 'next' || value === 'now',
  ticketGems: (value) => typeof value === 'number' && Number.isInteger(value) && value >= 0 && value <= maxTicketGems,
  collect: (value) => value === 'auto' || value === 'full' || value === 'lean',
  cards: (value) => typeof value === 'string',
  workshop: (value) => typeof value === 'string',
  setup: (value) => typeof value === 'object',
  id: (value) => typeof value === 'string',
  to: (value) => typeof value === 'number' && Number.isInteger(value),
  goal: (value) => typeof value === 'object',
  alerts: (value) => typeof value === 'object',
};

/// What is wrong with a command's arguments, or null. The tool cannot decode a command one of
/// whose arguments is of another type than it reads it as: it is refused here, and not sent.
export function argsProblem(args: unknown): string | null {
  if (args === undefined || args === null) return null;
  if (typeof args !== 'object' || Array.isArray(args)) return 'The details of the command are not of a shape the agent can read';
  for (const [name, value] of Object.entries(args)) {
    const fits = argTypes[name as keyof CommandArgs];
    if (fits && value !== null && !fits(value)) return `What was sent as ${name} is not of the kind the capture takes (${JSON.stringify(value)})`;
  }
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

/// The speed a command may ask for: the game's own range, in halves. One over the fastest it goes by halves (x6.0,
/// with the speed perk) is the control's top, which is no half (x6.1 on 2026-12-27): it is kept, to the tenth the
/// game writes, as the tool keeps it (`speedAsked` in RemoteCommands.swift).
export function speedAsked(value: unknown): number | null {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0 || value > 100) return null;
  return value > 6 ? Math.round(value * 10) / 10 : Math.round(value * 2) / 2;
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
  const { now, ...said } = switchSaid(stdout, 'cardPreset');
  return { ...said, ...(now !== undefined ? { cardPreset: now } : {}) };
}

/// What `towercollect --workshop-preset` printed, the same way: the Workshop's presets as its page
/// showed them (since 2026-12-17).
export function workshopSwitchSaid(stdout: string): { done: boolean; message: string; workshopPreset?: string; presets: string[] } {
  const { now, ...said } = switchSaid(stdout, 'workshopPreset');
  return { ...said, ...(now !== undefined ? { workshopPreset: now } : {}) };
}

/// What is said of a switch the tool did not answer for: machine.ts puts the program's own error in its place.
export const switchNotSaid = 'The capture did not say how the switch went';

function switchSaid(stdout: string, key: 'cardPreset' | 'workshopPreset'): { done: boolean; message: string; now?: string; presets: string[] } {
  const lines = stdout.split('\n').map((line) => line.trim()).filter((line) => line.startsWith('{'));
  try {
    const said = JSON.parse(lines[lines.length - 1] ?? '') as Record<string, unknown>;
    const now = said[key];
    return {
      done: said.done === true,
      message: typeof said.message === 'string' ? said.message : switchNotSaid,
      ...(typeof now === 'string' ? { now } : {}),
      presets: Array.isArray(said.presets) ? said.presets.filter((each): each is string => typeof each === 'string') : [],
    };
  } catch {
    return { done: false, message: switchNotSaid, presets: [] };
  }
}

/// What a command asked a run to be started without, or null for something it could not mean.
export function withoutAsked(value: unknown): Collect[] | null {
  if (value === undefined || value === null) return [];
  if (!Array.isArray(value) || value.some((each) => !(collects as unknown[]).includes(each))) return null;
  return collects.filter((each) => value.includes(each));
}

/// The upgrade presets' names, from upgrade-presets.json: an object of presets by name, in which
/// what begins with _ or $ is a note (Upgrades.swift's `parsePresets` reads it the same way).
export function presetNames(json: string): string[] {
  try {
    const said: unknown = JSON.parse(json);
    if (typeof said !== 'object' || said === null || Array.isArray(said)) return [];
    return Object.keys(said).filter((name) => !/^[_$]/.test(name));
  } catch {
    return [];
  }
}

/// The presets for Dissonant runs, by the tab each goes without, as `parsePresets` reads them; null
/// where there is none. (What the tool would refuse is left out: the app only shows them.)
export function dissonantPresets(json: string): DissonantPresets | null {
  const found: DissonantPresets = {};
  try {
    const said = JSON.parse(json) as Record<string, { dissonant?: unknown; cards?: { preset?: unknown; equip?: unknown } } | null>;
    for (const name of presetNames(json)) {
      const tab = dissonantAsked(typeof said[name]?.dissonant === 'string' ? (said[name].dissonant as string).trim().toLowerCase() : null);
      if (!tab || tab === 'keep' || found[tab]) continue;
      const { preset, equip } = said[name]?.cards ?? {};
      const cards = typeof preset === 'string' && Array.isArray(equip) && equip.length > 0 && equip.every((each) => typeof each === 'string')
        ? { cards: { in: preset.trim(), equip: equip as string[] } } : {};
      found[tab] = { upgrades: name, ...cards };
    }
  } catch {
    return null;
  }
  return Object.keys(found).length > 0 ? found : null;
}

/// The upgrade preset a run is asked to buy by: null for the card preset's own ("auto"). One
/// that is not in the file would end the run as it starts, so it is left out, and named in `missing`.
export function presetAsked(value: unknown, names: string[]): { name: string | null; missing?: string } {
  const key = (name: string) => name.trim().toLowerCase();
  if (typeof value !== 'string' || key(value) === '' || key(value) === 'auto') return { name: null };
  const found = names.find((name) => key(name) === key(value));
  return found === undefined ? { name: null, missing: value.trim() } : { name: found };
}

/// A start as the agent takes it, whichever of its names it came by: `start` (with its kind),
/// `startRun` (a battle or a Dissonant run on a tier: with a capture `attached`, the battle in hand
/// is ended first, as the phone's confirm said; with none, an older app said nothing of one, and
/// it is recorded first), or `startMonitor` (the battle in hand, recorded as it stands). Gives why
/// it cannot be, instead.
export interface StartAsked {
  kind: StartKind;
  /// The tier asked for; null for the battle in hand.
  tier: number | null;
  when: StartWhen;
  autoRestart: boolean;
  speed: number | null;
  dissonant?: DissonantChoice;
  /// The wave a Dissonant run is ended at; said of any other battle it is let go.
  endWave?: number;
  without: Collect[];
  upgrades: unknown;
  /// A tournament's: the most gems a ticket may cost, with no free one (0: the free ticket only).
  ticketGems?: number;
  /// How much it films, when not left to auto.
  collect?: CollectAsked;
}

export function startAsked(type: 'start' | 'startRun' | 'startMonitor', args: CommandArgs, attached = false): StartAsked | string {
  const kind: StartKind = type === 'startMonitor' ? 'inHand'
    : type === 'startRun' ? (args.dissonant ? 'dissonant' : 'battle')
    : (args.kind ?? (args.dissonant ? 'dissonant' : args.tier !== undefined ? 'battle' : 'inHand'));
  if (!(startKinds as string[]).includes(kind)) return `Nothing was started: a start is of a battle, a Dissonant run, a tournament or the current battle, not ${JSON.stringify(kind)}`;
  const without = withoutAsked(args.without);
  if (without === null) return 'Nothing was started: only gems, Demon Mode and upgrade buying can be switched off for a run';
  const when: StartWhen = type === 'startRun' ? (attached ? 'now' : 'next') : args.when ?? 'next';
  const base = { kind, when, autoRestart: args.on === true, without, upgrades: args.upgrades, ...(args.collect && args.collect !== 'auto' ? { collect: args.collect } : {}) };
  if (kind === 'inHand') return { ...base, tier: null, speed: null };
  if (kind === 'tournament') {
    const speed = args.speed === undefined ? null : speedAsked(args.speed);
    if ((args.ticketGems ?? 0) > maxTicketGems) return `Nothing was started: no more than ${maxTicketGems} gems may be allowed for a ticket`;
    return { ...base, tier: null, speed, ticketGems: Math.max(0, args.ticketGems ?? 0) };
  }
  const tier = tierAsked(args.tier);
  if (tier === null) return 'Nothing was started: a battle needs a tier from 1 to 99';
  const speed = args.speed === undefined ? null : speedAsked(args.speed);
  if (args.speed !== undefined && speed === null) return 'Nothing was started: the game speed asked for is not one the game has';
  const dissonant = kind === 'dissonant' ? dissonantAsked(args.dissonant ?? 'keep') : undefined;
  if (dissonant === null) return 'Nothing was started: a Dissonant run disables attack, defense, utility or weapons';
  return { ...base, tier, speed, ...(dissonant ? { dissonant, ...(args.endWave != null ? { endWave: args.endWave } : {}) } : {}) };
}

/// A setup to be kept, or put in the queue: what of it is known, and nothing else of what was sent; or why it
/// is none. It is held to what a start is held to, so that one kept is one that can be started.
export function setupAsked(value: unknown): StartSetup | string {
  const said = value as { id?: unknown; name?: unknown; start?: Record<string, unknown> } | null;
  if (!said || typeof said !== 'object' || typeof said.start !== 'object' || said.start === null) return 'No setup was sent';
  if (typeof said.id !== 'string' || !/^[\w-]{1,40}$/.test(said.id)) return 'The setup has no id';
  const args = Object.fromEntries(Object.entries(said.start).filter(([, each]) => each !== null)) as CommandArgs;
  const wrong = argsProblem(args);
  if (wrong) return wrong;
  if (args.kind !== 'battle' && args.kind !== 'dissonant' && args.kind !== 'tournament') return 'A setup is of a battle, a Dissonant run or a tournament';
  const asked = startAsked('start', args);
  if (typeof asked === 'string') return asked;
  const name = (each: unknown) => (typeof each === 'string' && each.trim() !== '' ? each.trim().slice(0, 100) : undefined);
  const start: SetupStart = {
    kind: args.kind,
    ...(asked.tier !== null ? { tier: asked.tier } : {}), ...(asked.dissonant ? { dissonant: asked.dissonant } : {}), ...(asked.endWave ? { endWave: asked.endWave } : {}),
    ...(name(args.cards) ? { cards: name(args.cards) } : {}), ...(name(args.workshop) ? { workshop: name(args.workshop) } : {}), ...(name(args.upgrades) ? { upgrades: name(args.upgrades) } : {}),
    ...(asked.speed !== null ? { speed: asked.speed } : {}), ...(args.on !== undefined ? { on: args.on } : {}), ...(asked.collect ? { collect: asked.collect } : {}),
    ...(args.without ? { without: asked.without } : {}), ...(asked.ticketGems ? { ticketGems: asked.ticketGems } : {}),
  };
  return { id: said.id, name: (name(said.name) ?? '').slice(0, longestName), start };
}

/// A goal as it was asked for, or why it is none.
export function goalAsked(value: unknown, now: number): Goal | string {
  const said = value as { name?: unknown; coins?: unknown } | null;
  if (typeof said?.coins !== 'number' || !Number.isFinite(said.coins) || said.coins <= 0) return 'Not set: a goal is a number of coins';
  const name = typeof said.name === 'string' ? said.name.trim().slice(0, longestName) : '';
  return { name: name || 'Coins', coins: said.coins, setAt: now };
}

/// The alerts wanted, as they were asked for, or null for what could not be them.
export function alertsAsked(value: unknown): AlertChoices | null {
  const said = value as { off?: unknown; quiet?: { from?: unknown; to?: unknown } | null; urgentToo?: unknown } | null;
  if (!said || typeof said !== 'object') return null;
  const minute = (each: unknown): each is number => typeof each === 'number' && Number.isInteger(each) && each >= 0 && each < 1440;
  const off = Array.isArray(said.off) ? said.off : [];
  const quiet = said.quiet && minute(said.quiet.from) && minute(said.quiet.to) ? { from: said.quiet.from, to: said.quiet.to } : null;
  if (said.quiet && !quiet) return null;
  return { off: alertRows.map((row) => row.id).filter((id: AlertKind) => off.includes(id)), quiet, urgentToo: said.urgentToo === true };
}

/// The arguments `./capture` is started with. With a tier: a run on it, started from the main
/// menu (a Dissonant run when one is asked for); a battle the game is already in is recorded
/// first and the one asked for started when it ends, or with `when` 'now' it is ended first. With
/// none: the battle in hand, recorded as it stands at the speed it is found at, starting none.
export function captureArguments(socket: string, args: { tier: number | null; autoRestart: boolean; speed: number | null; dissonant?: DissonantChoice; endWave?: number; without?: Collect[]; upgrades?: string | null; when?: StartWhen; kind?: StartKind; ticketGems?: number; collect?: CollectAsked }): string[] {
  const said = ['--remote', socket, '--plain'];
  // How much it films, when not left to auto (Collection.swift).
  if (args.collect && args.collect !== 'auto') said.push('--collect', args.collect);
  // What the phone's switches leave out: --no-gems, --no-demon, --no-upgrades.
  for (const each of args.without ?? []) said.push(`--no-${each}`);
  // (A preset named beside --no-upgrades would be bought by all the same.)
  if (args.upgrades && !args.without?.includes('upgrades')) said.push('--upgrades', args.upgrades);
  if (args.kind === 'tournament') {
    said.push('--auto-start', '--tournament');
    if (args.ticketGems) said.push('--ticket-gems', String(args.ticketGems));
    if (args.when === 'now') said.push('--start-when', 'now');
    if (args.autoRestart) said.push('--auto-restart');
    if (args.speed !== null) said.push('--speed', String(args.speed));
    return said;
  }
  if (args.tier === null) {
    said.push('--keep-speed');
    if (args.autoRestart) said.push('--auto-restart');
    return said;
  }
  said.push('--auto-start', '--tier', String(args.tier));
  if (args.dissonant) said.push(...(args.dissonant === 'keep' ? ['--dissonant'] : ['--dissonant', args.dissonant]));
  if (args.dissonant && args.endWave) said.push('--end-at-wave', String(args.endWave));
  if (args.when === 'now') said.push('--start-when', 'now');
  if (args.autoRestart) said.push('--auto-restart');
  if (args.speed !== null) said.push('--speed', String(args.speed));
  return said;
}

/// Whether a tool that has said hello may have the socket, with `now` the one that has it. A
/// capture comes before a replay, and a replay before a viewer of past runs; of two alike the
/// first stays. (They all try again when they are let go: two that took the socket from one
/// another did so every second, 2026-12-09.) The same tool come back is always let in.
export function mayAttach(now: Pick<SocketHello, 'mode' | 'pid'> | null, came: Pick<SocketHello, 'mode' | 'pid'>): boolean {
  const rank = { browse: 1, replay: 2, capture: 3 };
  return now === null || now.pid === came.pid || rank[came.mode] > rank[now.mode];
}

/// Whether a request's step to another battle or run has yet to be taken: `seen` is the count of
/// the last one taken for its phone. The first from a phone is taken if it was asked for within
/// the minute: an older one was there when the agent started.
///
/// A step is one of `viewSteps` and nothing else: its name goes to the tool as a command's, and
/// the tool does whatever command it is given by name ("endBattle" asked for as a step ended the
/// battle, with no age checked and no command recorded). And the first is not one from the
/// future: `updatedAt` is the phone's own word, and one set ahead was taken at every start.
export function stepIsNew(request: ViewRequest, seen: number | undefined, now: number): boolean {
  if (!request.scope || request.scopeSeq === undefined || !(viewSteps as readonly string[]).includes(request.scope)) return false;
  if (seen !== undefined) return request.scopeSeq !== seen;
  const age = now - request.updatedAt;
  return age < commandMaxAgeMs && age > -commandMaxAgeMs;
}

/// The steps a viewer may ask of what is shown: to another battle or run, a row opened, the run in hand.
export const viewSteps = ['battleBefore', 'battleAfter', 'runBefore', 'runAfter', 'open', 'home'] as const;

/// What of a message is known: no nulls, and no empty lists. (A capture that is still waiting
/// for a battle has no card presets to tell of yet: it must not take away the ones there are.)
export function filled<T extends object>(said: T): Partial<T> {
  return Object.fromEntries(Object.entries(said).filter(([, value]) => value !== null && value !== undefined && !(Array.isArray(value) && value.length === 0))) as Partial<T>;
}

/// Why a capture ended, in its own words: the last line it printed (or the last error of a
/// build), without its colours and what it says of the picture it kept.
export function lastWords(printed: string): string | null {
  const lines = printed.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '').split('\n').map((line) => line.trim()).filter((line) => line !== '');
  const last = lines.at(-1);
  if (last === undefined) return null;
  const error = lines.slice(-20).findLast((line) => /^error: /.test(line));
  return (error ?? last).replace(/ \(The game's window as it was is kept as [^)]*\)$/, '').slice(0, 300);
}

/// The Mac that is at work for an account, by name, when it is not this one: it says it is
/// there, and has within the last minutes. (One that was cut off is said to be gone by the database.)
export function otherMac(agent: Partial<AgentState> | null, machine: string, now: number): string | null {
  if (agent?.online !== true || !agent.machine || agent.machine === machine) return null;
  return now - (agent.lastSeen ?? 0) < 150_000 ? agent.host || 'another Mac' : null;
}

/// What the agent was asked on its command line, or why it makes no sense. `plain`: the log as
/// lines in the terminal, as before the agent had a screen (--plain).
export type Asked = { what: 'run'; login: boolean; plain: boolean } | { what: 'logout' } | { what: 'invite' | 'uninvite'; email: string } | { what: 'wrong'; why: string };

export function askedFor(args: string[]): Asked {
  const given = args.filter((arg) => arg !== '--');
  // (--plain goes with running it, signed in or signing in first.)
  const plain = given.includes('--plain');
  const [first, second, ...more] = given.filter((arg) => arg !== '--plain');
  if (plain && first !== undefined && first !== '--login') return { what: 'wrong', why: `--plain goes with running the agent, not with ${first}` };
  if (first === undefined) return { what: 'run', login: false, plain };
  const alone = second === undefined;
  if (first === '--login' && alone) return { what: 'run', login: true, plain };
  if (first === '--logout' && alone) return { what: 'logout' };
  if (first === '--invite' || first === '--uninvite') {
    if (second === undefined || second.startsWith('--') || more.length > 0) return { what: 'wrong', why: `${first} needs one email address` };
    if (inviteKey(second) === null) return { what: 'wrong', why: `${second} is not an email address that can be let in` };
    return { what: first === '--invite' ? 'invite' : 'uninvite', email: second.trim() };
  }
  return { what: 'wrong', why: `the agent does not know "${args.join(' ')}"` };
}

/// A phone, as the log names it: its id is long, and means nothing to anybody.
export function phoneName(device: string | undefined): string {
  if (device === 'mac') return 'the Mac app';
  return device ? `phone ${device.slice(0, 5)}` : 'a phone';
}

/// What has changed in a run that is worth a line of the log: how it stands, not how far it has got.
export function statusNews(before: RemoteStatus | null, now: RemoteStatus): Array<{ text: string; warning: boolean }> {
  const news: Array<{ text: string; warning: boolean }> = [];
  const say = (text: string, warning = false) => news.push({ text, warning });
  if (before?.state !== now.state) {
    const where = now.tier != null ? `: Tier ${now.tier}` + (now.wave != null ? `, wave ${now.wave}` : '') : '';
    if (now.state === 'starting') say('Waiting for a battle');
    else if (now.state === 'capturing') say('Capturing' + where);
    else say(sentence(now.state));
  }
  if (now.recogniserFailing !== (before?.recogniserFailing ?? false)) {
    say(now.recogniserFailing ? 'Text recognition is failing' : 'Text recognition is working again', now.recogniserFailing);
  }
  const quiet = before?.quiet ?? 0;
  if (now.quiet > quiet) say(now.quiet >= 2 ? 'Stalled: no new wave' : 'No new wave for a while', true);
  else if (now.quiet === 0 && quiet > 0) say('Waves are coming again');
  return news;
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

/// The runs with the one being captured marked, by the folder the tool says it writes to.
/// (`towercollect --history-json` reads the folders from outside: it cannot know.)
export function markLive(runs: RunSummary[], folder: string | null): RunSummary[] {
  const name = (folder ?? '').split('/').filter((part) => part !== '').at(-1);
  return runs.map((run) => ({ ...run, live: name !== undefined && (run.folders ?? []).includes(name) }));
}

const dayMs = 24 * 60 * 60_000;

export { localMidnight };

/// What was earned today, yesterday, and in the seven days ending now.
///
/// Coins and cells are a period's when they were earned in it (days.ts): a battle that went past
/// midnight has each day's part set on that day, read off its course, where until 2026-12-14 all
/// of it was the day's it was last seen in, which left one day empty and the next doubled. Gems
/// are whole, and a battle's are the period's it was last seen in (`lastAt`), as its count toward
/// `battles` is. The time captured is a battle's part inside the period, less what of it went
/// unrecorded. With `live` (a capture is running), the live run's last battle, unless it has
/// ended, is still going: it lasts until `now`, and its coins and cells are the status's when
/// those are more.
/// `dayStart` is today's midnight and `dayBefore` yesterday's (the Mac's local days unless given:
/// yesterday's is not always 24 hours before today's).
export function periodTotals(runs: RunSummary[], live: LiveEarnings | null, now: number, dayStart = localMidnight(now), dayBefore = localMidnight(dayStart - 1)): { today: Totals; yesterday: Totals; week: Totals } {
  const none = (): Totals => ({ coins: 0, cells: 0, gems: 0, capturedMs: 0, battles: 0 });
  const today = none(), yesterday = none(), week = none();
  // Each period, from its first moment up to the one after its last.
  const periods: Array<[Totals, number, number]> = [
    [today, dayStart, Infinity],
    [yesterday, dayBefore, dayStart],
    [week, now - 7 * dayMs, Infinity],
  ];
  for (const run of runs) {
    const battles = run.battles ?? [];
    battles.forEach((battle, index) => {
      const going = live !== null && run.live && index === battles.length - 1 && battle.endedAt == null;
      const lastAt = going ? Math.max(battle.lastAt, now) : battle.lastAt;
      const earned = earnedBy(battle, going ? { end: now, coins: live.coinsEarned, cells: live.cellsEarned } : {});
      for (const [total, start, end] of periods) {
        const within = (from: number, to: number) => Math.max(0, Math.min(to, end) - Math.max(from, start));
        const gaps = (battle.gaps ?? []).reduce((sum, [from, to]) => sum + within(from, to), 0);
        total.capturedMs += Math.max(0, within(battle.began, lastAt) - gaps);
        const part = earnedBetween(earned, start, end);
        total.coins += part.coins;
        total.cells += part.cells;
        if (lastAt < start || lastAt >= end) continue;
        total.gems += earned.gems;
        total.battles += 1;
      }
    });
  }
  return { today, yesterday, week };
}

// MARK: - A capture that has stopped answering

/// How the agent watches a capture by its heartbeat (`SocketBeat`, every ten seconds): how long
/// without one is silence, how old the capture thread's own stamp may be before it is stuck (a
/// set-up or a long list filmed is well under this), how long a stall must last before the
/// capture is stopped and started again, how long it is given to stop when asked before it is
/// ended, and how often the agent looks.
export interface StallTimes { silentMs: number; stuckMs: number; restartMs: number; stopMs: number; everyMs: number }
export const stallTimes: StallTimes = { silentMs: 30_000, stuckMs: 180_000, restartMs: 5 * 60_000, stopMs: 15_000, everyMs: 10_000 };

/// The last heartbeat heard: when, and how old the capture thread's stamp was then.
export interface Beat { at: number; loopAge: number | null }

/// Whether a capture has stopped answering, and how: 'silent' when no heartbeat has come for too
/// long (the tool's main thread is held, or the tool is gone without its socket closing), 'stuck'
/// when they come and the capture thread has not moved (held in a call that does not return).
/// Null while it answers, and before its first heartbeat: an older tool sends none. `capturing`
/// is whether the run says it is capturing: one that is paused, starting or stopping has a
/// capture thread that waits, and is not stuck.
export function stallOf(beat: Beat | null, capturing: boolean, now: number, times: StallTimes = stallTimes): { kind: 'silent' | 'stuck'; forMs: number } | null {
  if (!beat) return null;
  const quiet = now - beat.at;
  if (quiet >= times.silentMs) return { kind: 'silent', forMs: quiet };
  const age = beat.loopAge === null ? null : beat.loopAge * 1000 + quiet;
  return capturing && age !== null && age >= times.stuckMs ? { kind: 'stuck', forMs: age } : null;
}

/// What is wrong with a run, by its status: null when nothing is. (A paused run has no new wave to come.)
export function troubleOf(status: RemoteStatus): Trouble | null {
  if (status.recogniserFailing) return 'reader';
  return status.state === 'capturing' && status.quiet >= 2 ? 'stalled' : null;
}

/// The battle in hand, as the history has it: the live run's last, unless it is over.
function inHand(runs: RunSummary[]): BattleSummary | null {
  for (const run of runs) {
    const last = run.battles?.at(-1);
    if (run.live && last && last.endedAt == null) return last;
  }
  return null;
}

/// A battle's tier and kind as one word: a tournament's waves and a Dissonant run's are not a
/// usual battle's, and the best of one says nothing of another.
const kindKey = (battle: Pick<BattleSummary, 'tier' | 'tournament' | 'dissonant'>) => `${battle.tier}${battle.tournament ? '+' : battle.dissonant ? '~' : ''}`;

/// The highest wave seen on each tier in each kind of battle, in every battle but `without`.
function bestWaves(runs: RunSummary[], without: BattleSummary | null): Map<string, number> {
  const best = new Map<string, number>();
  for (const battle of runs.flatMap((run) => run.battles ?? [])) {
    if (battle !== without && battle.lastWave > (best.get(kindKey(battle)) ?? 0)) best.set(kindKey(battle), battle.lastWave);
  }
  return best;
}

/// How long a battle took: the game's own word for it ("5h 59m", "41m 0s"), or how long it was seen for.
export function battleMs(battle: BattleSummary): number {
  const said = gameLength(battle.realTime);
  if (said !== null) return said;
  const gaps = (battle.gaps ?? []).reduce((sum, [from, to]) => sum + to - from, 0);
  return Math.max(0, battle.lastAt - battle.began - gaps);
}

/// A figure as the game writes it, or undefined for one misread ("2.19฿").
const figureRead = (text: string | null | undefined) => (text && /^\d[\d.,]*[KMBTqQsSOND]?$/.test(text) ? text : undefined);

/// How many battles the battles widget has room for at its largest.
const battlesListed = 6;

/// The last battles, the newest first, for the battles widget. `live` is the status of the run in
/// hand: its battle comes first, as the status has it (the history is a few minutes behind).
export function widgetBattles(runs: RunSummary[], live: RemoteStatus | null): WidgetBattle[] {
  const going = live ? inHand(runs) : null;
  const best = bestWaves(runs, going);
  // A battle of one wave is one that was stopped as it began.
  const over = runs.flatMap((run) => run.battles ?? []).filter((battle) => battle !== going && battle.lastWave > 1);
  over.sort((a, b) => b.lastAt - a.lastAt);
  const said: WidgetBattle[] = [];
  if (going && live) {
    said.push(known({ tier: going.tier, tierLabel: live.tournament ? `${going.tier}+` : undefined, wave: Math.max(going.lastWave, live.wave ?? 0), coins: figureRead(live.coinsEarnedText ?? going.coins), best: best.get(kindKey({ ...going, tournament: going.tournament || live.tournament, dissonant: going.dissonant ?? live.dissonant })), began: going.began }));
  }
  for (const battle of over.slice(0, battlesListed - said.length)) {
    said.push(known({
      tier: battle.tier, tierLabel: battle.tournament ? `${battle.tier}+` : undefined, wave: battle.lastWave, coins: figureRead(battle.coins), perHour: figureRead(battle.coinsPerHourGame),
      best: best.get(kindKey(battle)), at: battle.lastAt, ms: Math.round(battleMs(battle) / 60_000) * 60_000,
    }));
  }
  return said;
}

/// Without what is not known: a message to a phone is short.
function known<T extends object>(said: T): T {
  return Object.fromEntries(Object.entries(said).filter(([, value]) => value !== undefined && value !== null)) as T;
}

/// The figures the phone's widgets show. The run is null unless a capture is running and the
/// status is a capture's own (not a replay's or a viewer's). `asked` is what became of the last
/// game speed the phone asked for.
export function widgetSummary(status: RemoteStatus | null, capture: CaptureState, runs: RunSummary[], now: number, dayStart = localMidnight(now), asked: WidgetAsked | null = null): WidgetSummary {
  const running = status !== null && status.mode === 'capture' && status.state !== 'stopped' && (capture === 'running' || capture === 'starting');
  const totals = periodTotals(runs, running ? status : null, now, dayStart);
  const battles = widgetBattles(runs, running ? status : null);
  const best = running && status.tier != null ? bestWaves(runs, inHand(runs)).get(kindKey({ tier: status.tier, tournament: status.tournament, dissonant: status.dissonant })) : undefined;
  const trouble = running ? troubleOf(status) : null;
  return {
    run: running
      ? {
          state: status.state,
          tier: status.tier ?? null,
          ...(status.tournament && status.tier != null ? { tierLabel: `${status.tier}+` } : {}),
          ...(status.tournament && status.league ? { league: status.league } : {}),
          wave: status.wave ?? null,
          battle: status.battle,
          coinsEarnedText: status.coinsEarnedText ?? null,
          coinsPerHour: status.coinsPerHour ?? null,
          ...(trouble ? { trouble } : {}),
          ...(best !== undefined ? { best } : {}),
          key: `${status.folder.split('/').filter((part) => part !== '').at(-1) ?? ''}#${status.battle}`,
          // (Absent, not null, from a tool that does not know it: Swift leaves out what is nil.)
          ...(status.gameSpeed != null ? { speed: status.gameSpeed } : {}),
          ...(status.driving ? { driving: true as const } : {}),
        }
      : null,
    today: totals.today,
    yesterday: totals.yesterday,
    week: totals.week,
    ...(battles.length > 0 ? { battles } : {}),
    ...(running && asked ? { asked } : {}),
    at: now,
  };
}

/// What of a summary matters for telling a change: all but when it was made, and the time
/// captured to the minute (it grows with every look at a running battle).
export function widgetKey(summary: WidgetSummary): string {
  const minutes = (totals: Totals) => ({ ...totals, capturedMs: Math.floor(totals.capturedMs / 60_000) });
  const { run, today, yesterday, week, battles, asked } = summary;
  return JSON.stringify({ run, today: minutes(today), yesterday: yesterday && minutes(yesterday), week: minutes(week), battles, asked });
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

/// What `pmset -g batt` says the Mac runs on ("Now drawing from 'Battery Power'", and a line for the
/// battery with "58%;"), or null where it says neither.
export function powerSaid(text: string): MacPower | null {
  const from = /drawing from '([^']+)'/.exec(text)?.[1];
  if (!from) return null;
  const charge = /InternalBattery[^\n]*?(\d{1,3})%/.exec(text)?.[1];
  return { onBattery: from === 'Battery Power', charge: charge ? Number(charge) : null };
}
