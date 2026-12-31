// What the agent does: it runs the capture tool, keeps the Mac app told of the run (its own tree,
// localStore.ts, served by macLink.ts), and, while the phone link is on, a phone too by way of the
// database; and it brings the commands of both to the tool. Everything it touches is handed to it
// (main.ts): the database while the link is on (store.ts), the Mac (machine.ts), the pushes, the log.

import {
  type MacPower,
  branch,
  dashboardProtocolVersion,
  macBranch,
  macDevice,
  outboxLimits,
  buildSaid,
  remoteProtocolVersion,
  type AgentState,
  type CaptureState,
  type Catalog,
  type Command,
  type CommandArgs,
  type CommandState,
  type DashHello,
  type FromTool,
  type Build,
  type MacAgentState,
  type OutboxNote,
  type PhoneLinkState,
  type RemoteEvent,
  type RemoteStatus,
  type RunSummary,
  type SocketHello,
  type SocketReply,
  type ToTool,
  type ViewRequest,
  type WidgetAsked,
  tournamentOpenSince,
} from '@towercollect/protocol';
import { basename } from 'node:path';
import { lasted, type Log } from './log.ts';
import type { Child, Ended, ExportCatalog, Machine, PresetsSet } from './machine.ts';
import {
  PushPace, Throttle, afterColon, captureArguments, commandWords, filled, launchWords, markLive, otherMac, phoneName, presetAsked, refusal, safeKey, senderWords, sentence, sentences, stallOf, stallTimes, startAsked, statusNews, alertsAsked, goalAsked, setupAsked,
  stepIsNew, toolCommandName, troubleOf, widgetKey, widgetSummary, type Beat, type StallTimes, type StartAsked,
} from './rules.ts';
import { outageNews, type Outage } from '@towercollect/protocol/outage';
import { sleepIsNews, sleptTitle } from '@towercollect/protocol/sleep';
import { tournamentNews, type TournamentNews, type TournamentTold } from '@towercollect/protocol/tournament';
import { boostNews, forPhones, labNews, type Account, type BoostTold } from '@towercollect/protocol/account';
import type { Causes } from '@towercollect/protocol/causes';
import { idleAfter, idleBody, idleTitle, notIdle, type Idle, type IdleLook, type IdleTimes } from '@towercollect/protocol/idle';
import { alertWanted, battleNotStartedTitle, goalForPhones, goalStanding, mostSetups, presetNotSetTitle, tierNotAsAskedTitle, type AlertChoices, type AlertKind, type Goal, type PlansSaid, type StartQueue, type StartSetup } from '@towercollect/protocol/plans';
import { BattleQueue, type Said } from './queue.ts';
import { LocalStore, noStore } from './localStore.ts';
import { valueOf, type Store } from './store.ts';
import { ToolSocket, type AttachedTool } from './toolSocket.ts';

export interface Parts {
  /// The database, while the phone link is on (or later, by `useCloud`). None: the link is off.
  store?: Store | null;
  /// This Mac's own tree, which the Mac app is drawn from. One is made when none is given.
  local?: LocalStore;
  /// The phone link's standing, and its switch (main.ts), for the Mac app.
  phoneLink?: PhoneLinkSwitch;
  machine: Machine;
  log: Log;
  socketFile: string;
  /// This Mac, by an id of its own: an account has one at a time.
  machineId: string;
  /// Which build this agent is (main.ts reads it as it starts: the checkout may go on under it).
  build?: Build | null;
  /// Another Mac is at work for this account: this one is to leave.
  elsewhere(host: string): void;
  /// How long a push message is left for the Cloud Function before it is taken back (a minute).
  pushWaitMs?: number;
  /// How long the capture tool is given to say how a command went (three minutes).
  toolWaitMs?: number;
  /// How a capture is watched by its heartbeat (rules.ts `stallTimes`).
  stallTimes?: StallTimes;
  /// How long no battle must have been on to be told (the tests' are short).
  idleTimes?: IdleTimes;
  /// What has been told of a tournament, kept from one start of the agent to the next (main.ts). With none, it
  /// is told of at every start.
  told?: { read(): unknown; write(value: unknown): void };
  /// What is kept for the runs to come (plans.ts): the setups, the queue, the goal, the alerts wanted.
  plans?: { read(): unknown; write(value: unknown): void };
  /// What has been told of the labs, the speed-ups and an idle tower, kept from one start of the agent to the next
  /// (main.ts), as `told` keeps the tournament's. With none, they are told again at every start.
  accountTold?: { read(): unknown; write(value: unknown): void };
  /// How long a capture this agent did not start is waited for after its tool has gone, before it is said to have
  /// stopped: `./capture` may be starting the tool again (a minute; the tests' is short).
  adoptedGoneMs?: number;
  /// How long after a battle is started the queue's next is handed to the tool (the tests' is short).
  queueSettleMs?: number;
  /// How long a start that ends the battle in hand may have waited for the build and still do so.
  endsWithinMs?: number;
  /// The tool's terminal viewer: the Mac app's dashboard (macViewer.ts), when there is one.
  terminal?: TerminalViewer;
}

/// The tool's terminal viewer, as the agent tells it of the tool (macViewer.ts).
export interface TerminalViewer {
  /// The tool that has the line now, or null when none has.
  shown(tool: AttachedTool | null): void;
  /// A frame the tool sent for the viewer.
  frame(frame: object, from: AttachedTool): void;
  /// The tool the viewer shows, if any.
  readonly showing?: AttachedTool | null;
  /// Whether somebody is looking (the Mac app is open): a viewer of past runs is then wanted.
  readonly watched?: boolean;
}

/// The phone link, as the agent sees it: how it stands, and the switch the Mac app throws.
export interface PhoneLinkSwitch {
  state(): PhoneLinkState;
  /// Turns it on or off; gives why it could not be, or null.
  set(on: boolean): Promise<string | null>;
}

/// Where a command came from: the Mac app (this Mac's tree) or a phone (the database).
type Origin = 'mac' | 'phone';

/// How the agent stands, for its screen's header.
export interface AgentStanding {
  phonesOnline: number;
  databaseUp: boolean;
  capture: CaptureState;
  /// A capture this agent started is running or starting.
  startedCapture: boolean;
  /// What has the tool's line, if anything.
  tool: SocketHello['mode'] | null;
}

interface Phone { online: boolean; since: number; token: string | null }

const toolNames: Record<SocketHello['mode'], string> = { capture: 'a capture', replay: 'a replay', browse: 'a viewer of past runs' };
const stepWords: Record<string, string> = {
  battleBefore: 'the battle before', battleAfter: 'the battle after', runBefore: 'the run before', runAfter: 'the run after', open: 'the row picked', home: 'the current run',
};
const minute = 60_000;
/// An event of the tool's older than this as the agent hears it is none to alert of (`tellEvent`).
const staleEventMs = 10 * minute;
/// (The capture is told the time too, `notAfter`, and does not do it after.)
const notAnswered = 'The capture did not answer within three minutes, so this was given up';

/// A preset to be set in the game before a start: the cards', the Workshop's.
interface PresetFirst { what: 'card' | 'Workshop'; name: string }
const presetCommand = (what: PresetFirst['what']) => (what === 'card' ? 'setCardPreset' : 'setWorkshopPreset');
const presetsFirst = (args: { cards?: string; workshop?: string }): PresetFirst[] =>
  ([['card', args.cards], ['Workshop', args.workshop]] as const).flatMap(([what, name]) => (name?.trim() ? [{ what, name: name.trim() }] : []));
/// A start that was given up for a preset: that nothing was started, which preset, and why in the words of what
/// was to set it.
const notSet = (preset: PresetFirst, said: Said) => sentences(`Nothing was started: the ${preset.what} preset ${preset.name} could not be set`, said.message);
/// How many runs the phones are sent, the newest: the database is paid for by what it holds.
export const phoneHistoryRuns = 200;

/// Why a program ended, as a sentence of `what` it was ("The capture"), or null when it ended as it should. Its own
/// last words are said as it said them.
export function endedBadly(how: Ended, what = 'The capture'): string | null {
  if (how.error) return `${what} could not be started: ${afterColon(how.error)}`;
  if (how.signal) return `${what} was stopped from outside (${how.signal})`;
  return how.code === 0 ? null : how.words ? sentence(how.words) : `${what} ended with an error (status ${how.code})`;
}

/// Why the last capture stopped, as the apps show it where a run would be (`lastExit`).
export function stoppedWords(why: string): string {
  return sentences(/^The capture /.test(why) ? why : `The capture stopped: ${afterColon(why)}`);
}

/// What a command is answered with when the agent itself failed at it.
const wentWrong = (problem: unknown) => `Something went wrong in the agent: ${problem instanceof Error ? problem.message : String(problem)}`;

/// A battle's causes: how long before its first row and after its last its own files may go, how long an
/// answer of the battle in hand stands, and how many answers are kept.
const causesEarlyMs = 15 * 60_000, causesLateMs = 5 * 60_000, causesFreshMs = 60_000, causesMost = 20;

export class Agent {
  /// The database while the phone link is on; null while it is off.
  private cloud: Store | null;
  /// This Mac's own tree: always there.
  private local: LocalStore;
  private log: Log;
  private machine: Machine;
  private socket: ToolSocket;

  /// Whether the database is reached, and since when it is not.
  private up = false;
  private everUp = false;
  private lostAt = 0;
  /// Those waiting for a write the database may never hear (`unlessAway`): let go as the line drops.
  private awayWaits = new Set<() => void>();
  /// Whether the database has this Mac down as the account's.
  private known = false;

  /// A capture this agent started (`./capture`), and a viewer of past runs it started.
  private capture: Child | null = null;
  private viewer: Child | null = null;
  private viewerNotBefore = 0;
  /// The game's export as last read for the catalog (readExport): when, what it said, and whether
  /// macOS refusing it has been said; and whether the Mac app was open at the last word of it.
  private exportReadAt = 0;
  private exportTold = '';
  private exportRefusedSaid = false;
  private macWatched = false;
  private viewerIdle: NodeJS.Timeout | null = null;
  private captureState: CaptureState = 'none';
  /// A capture told to stop with the agent: however it ends, it was asked to.
  private stopping: Child | null = null;
  private lastExit: string | null = null;
  /// The upgrade preset last asked for from the phone, for a capture this agent started.
  private presetWanted: string | null = null;
  /// Auto-restart as the capture this agent started last said it, for the tool ./capture starts again after a crash
  /// with the options of its first start (since 2026-12-23).
  private restartWanted: boolean | null = null;
  /// What was switched in the capture in hand since it was started: whether gems are taken, Demon Mode tapped and
  /// upgrades bought, how much is filmed, and the game's speed. ./capture starts the tool again with the options of
  /// the first start, so they are sent again as it comes up. (Until 2026-12-27 only the preset and the auto-restart
  /// were: with Demon Mode or buying switched off from the phone, a tool started again after a recognition outage
  /// tapped and bought as it was first told to.)
  private switchedSince = new Map<string, { name: string; args: CommandArgs }>();
  /// The tool that was sent the auto-restart wanted as it came up, until its status says it has it: what it says
  /// before that is the option it was started with, and is not what is wanted. (Taken for it until 2026-12-27: a
  /// tool that went away again before it had done the command was sent its own first option the next time.)
  private puttingBack: AttachedTool | null = null;
  /// A startRun waiting for the capture it started to say hello.
  private starting: { id: string; timer: NodeJS.Timeout } | null = null;
  /// A capture asked for that waits for the tool to be built: nothing is launched yet.
  private building: { id: string; since: number } | null = null;
  /// A one-shot switch of a preset (the cards' or the Workshop's) is tapping the game: one at a time,
  /// and no capture started meanwhile.
  private switching: 'card' | 'Workshop' | null = null;
  /// The tools that said another version of the remote protocol: each is said once.
  private otherVersions = new Set<number>();

  /// The commands taken and not yet answered for good; and, of those, the ones the tool has.
  private taken = new Map<string, { what: string; words: string; at: number }>();
  /// Where each command came from, the last few hundred: its answers are written back there.
  private origins = new Map<string, Origin>();
  /// The widget's figures as last written to this Mac's tree.
  private macWidget: string | null = null;
  private inHand = new Map<string, NodeJS.Timeout>();
  /// Commands sent to the tool and given up on (it did not answer in time, or went away): how one
  /// ended may still come, and is then said. Anything else of them is too late to hear.
  private givenUp = new Map<string, { what: string; words: string; at: number }>();
  /// What became of the last game speed asked for: the widget that asked says so.
  private speedAsked: WidgetAsked | null = null;

  private phones = new Map<string, Phone>();
  private phonesHeard = false;
  /// The view asked for last, of all the phones': the tool has one remote viewer.
  private viewing: { device: string; request: ViewRequest } | null = null;
  private requestsSeen = '';
  private lookedAt = '';
  private lastScopeSeq = new Map<string, number>();
  /// A step to another run or battle asked for with no tool there yet to take it.
  private stepWaiting: { message: ToTool; at: number } | null = null;
  private homeTimer: NodeJS.Timeout | null = null;
  /// Which run and battle the tool's frames are of: '' is the capture's own.
  private scope = '';
  private viewNames = new Map<number, string>();

  /// What the tool last said of the run in hand, and the runs as the history was last read.
  private status: RemoteStatus | null = null;
  private statusSaid: RemoteStatus | null = null;
  /// A recognition outage the phones have been told of, until they are told it is over.
  private outage: Outage | null = null;
  /// When the last sleep of the Mac was heard of (sleep.ts), by the event's own time.
  private sleptAt: number | null = null;
  /// The account as last read from the game's export (readAccount), and whether it could not be, as said.
  private account: Account | null = null;
  private accountUnreadSaid = false;
  /// What changed between the battles is being read (readChanges).
  private changesReading = false;
  /// The battles whose causes were asked for, the last asked last (causes).
  private causesKept = new Map<string, { at: number; lastAt: number; causes: Promise<Causes> }>();
  /// The lab speed-ups whose end has been told of.
  private boostsTold: BoostTold[] = [];
  /// The lab slots as an agent before this one last read them (`accountTold`): what the first reading of this one
  /// is held against, so that a slot it found idle, and told of, is not news again.
  private labsBefore: Account['labs'] | null = null;
  /// A capture this agent did not start: one from a terminal, or one that outlived the agent before this. While
  /// its tool is attached, and for a while after it has gone (`adoptedGone`), it is treated as one of this agent's
  /// own is: what was switched in it is kept and sent again, and the queue waits for it.
  ///
  /// Until 2026-12-27 it was not: each time `./capture` started its tool again the phone was told "The capture
  /// stopped", the queue stood still until Continue, and neither the preset nor the auto-restart was put back.
  /// The presets last set in the game by a tool of this agent's own, with no capture (`switched`).
  private presetsSet: PresetsSet | null = null;
  private adopted = false;
  private adoptedGone: NodeJS.Timeout | null = null;
  private get ours(): boolean { return this.capture !== null || this.adopted; }
  /// The last alert of an open tournament, and the start that last asked for one, unless it failed: it is then
  /// not told of.
  private tournamentSaid: (TournamentNews & { at: number }) | null = null;
  private tournamentAsked: { id: string; at: number } | null = null;
  /// Since when no battle has been on with no capture running (idle.ts).
  private idle: Idle = notIdle;
  /// What the Mac runs on, as last read.
  private power: MacPower | null = null;
  /// The capture's last heartbeat (none from a tool that sends none, and none yet from one just
  /// attached), and, while it has stopped answering, since when.
  private beat: Beat | null = null;
  private stall: { since: number } | null = null;
  /// The arguments the capture in hand was started with, and how many times it has been started
  /// again in place of one that stopped answering.
  private captureArgs: string[] | null = null;
  private captureStarts = 0;
  /// When the capture's heartbeat was last looked at (`watchCapture`).
  private watchedAt = Date.now();
  private restarting = false;
  private waveSeen = '';
  private runs: RunSummary[] = [];
  private runsSaid = -1;
  /// The reading of the history in hand, and the one to follow it, which those who asked
  /// meanwhile wait for (what they asked for is the history as it is now, not as it was).
  private historyRunning: Promise<string | null> | null = null;
  private historyNext: Promise<string | null> | null = null;
  private historyAsked = false;

  private widgetWritten: string | null = null;
  private widgetWriting: string | null = null;
  private widgetPace = new PushPace(minute);
  /// Figures that were to go to the phones at once came due with the database away.
  private urgentMissed = false;
  /// Since when, by the server's clock, the push messages have not been taken, and the alerts
  /// that were lost meanwhile; null while they are taken.
  private unsent: { since: number; lost: string[] } | null = null;
  /// The dashboard's frames are uploaded at most once every two seconds each, and only while a
  /// phone is there to see them.
  private frames: Throttle;
  private timers: NodeJS.Timeout[] = [];
  private left = false;
  /// What the player has asked to be kept (plans.ts), and the queue, which keeps its own.
  private setups: StartSetup[] = [];
  private goal: Goal | null = null;
  private alerts: AlertChoices | null = null;
  private queue: BattleQueue;
  /// Questions of this agent's own to the tool, by their ids: who waits for the answer.
  private asked = new Map<string, (said: Said) => void>();
  private askedCount = 0;
  /// The starts by hand the capture in hand has yet to answer, and Continue, where it started a capture.
  private startsByHand = new Map<string, string>();
  /// The presets asked of the capture for a start by hand it has yet to answer, each with the one that stood for
  /// the next battle before: asked back where the start is refused (since 2026-12-24; until then only a preset
  /// that was itself refused put the others back, and a start the capture refused left the farm's next battle
  /// with other cards, or a Workshop switch that can cost coins).
  private presetsOfStart = new Map<string, PresetFirst[]>();
  private queueStart: string | null = null;
  /// A start waiting for the presets it is to be played with to be set in the game.
  private readying: { id: string } | null = null;

  constructor(private parts: Parts) {
    this.queue = new BattleQueue({
      ask: (name, args) => this.askTool(name, args),
      tell: (name, args) => {
        // (An upgrade preset is kept as one chosen on its own is: ./capture starts the tool again with it.)
        if (name === 'setUpgradePreset' && this.ours && args.name) this.presetWanted = args.name;
        this.noteSwitched(name, args);
        this.tool?.send({ type: 'cmd', name, args });
      },
      attached: () => this.tool?.mode === 'capture',
      status: () => (this.tool?.mode === 'capture' && this.status?.state !== 'stopped' ? this.status : null),
      changed: () => this.plansChanged(),
      waits: (why, news) => {
        this.log.event('agent', `The queue is waiting: ${afterColon(why)}`, news);
        if (news) this.notify('capture', 'The queue is waiting', sentences(why, 'Press Continue to go on with it'));
      },
      settleMs: parts.queueSettleMs,
    });
    const kept = (parts.plans?.read() ?? null) as { setups?: StartSetup[]; queue?: StartQueue; goal?: Goal; alerts?: AlertChoices } | null;
    this.setups = Array.isArray(kept?.setups) ? kept.setups : [];
    this.goal = kept?.goal ?? null;
    this.alerts = kept?.alerts ?? null;
    this.queue.restore(kept?.queue);
    // What an agent before this one had told of the account (`keepTold`).
    const told = (parts.accountTold?.read() ?? null) as { labs?: Account['labs'] | null; boosts?: BoostTold[]; idle?: Idle } | null;
    if (Array.isArray(told?.labs)) this.labsBefore = told.labs;
    if (Array.isArray(told?.boosts)) this.boostsTold = told.boosts.filter((each) => typeof each?.slot === 'number' && typeof each?.endsAt === 'number');
    if (told?.idle && typeof told.idle.told === 'boolean') this.idle = { since: typeof told.idle.since === 'number' ? told.idle.since : null, told: told.idle.told };
    this.cloud = parts.store ?? null;
    this.local = parts.local ?? new LocalStore();
    this.log = parts.log;
    this.machine = parts.machine;
    this.frames = new Throttle(2000, (key, value) => { if (this.up) void this.store.set(key, value); });
    this.socket = new ToolSocket({
      attached: (tool, again) => this.attached(tool, again),
      message: (message, tool) => this.heard(message, tool),
      gone: (tool, by) => this.toolGone(tool, by),
      refused: (hello, by) => this.log.warn('tool', hello.mode === 'capture'
        ? 'A second capture is running, and is left out while the first is connected. Two would tap the same game: stop one.'
        : `${sentence(toolNames[hello.mode])} is left out while ${toolNames[by.mode]} is connected`),
      trouble: (what) => this.log.warn('tool', what),
    });
  }

  /// What is kept is another than it was: written down, and told to the Mac app and the phones.
  private plansChanged() {
    this.parts.plans?.write({ setups: this.setups, queue: this.queue.said(), goal: this.goal, alerts: this.alerts });
    this.tellPlans();
  }

  private tellPlans() {
    if (this.up && this.known) void this.store.update(branch.agent, { plans: this.plansSaid('phones') });
    this.tellMac();
  }

  /// What is kept, as it is told: to the phones with nothing of what is in hand.
  private plansSaid(to: 'mac' | 'phones'): PlansSaid {
    const goal = this.goal && goalStanding(this.goal, this.account);
    return { setups: this.setups, queue: this.queue.said(), goal: goal && to === 'phones' ? goalForPhones(goal) : goal, alerts: this.alerts };
  }

  private get tool(): AttachedTool | null { return this.socket.tool; }
  /// The database, or none (every write not made) while the phone link is off.
  private get store(): Store { return this.cloud ?? noStore; }
  private get online(): number { return [...this.phones.values()].filter((phone) => phone.online).length; }

  /// Takes up its work. Rejects when it cannot listen for the tool.
  async start() {
    await this.socket.listen(this.parts.socketFile);
    this.log.say('tool', 'Listening for a capture');
    this.log.detail('tool', `Detail: listening on ${this.parts.socketFile}`);
    // The Mac app's commands, as a phone's come from the database.
    this.local.watchAdded(branch.commands, (id, value) => {
      this.take(id, value as Command | null, 'mac').catch((problem) => this.finish(id, 'failed', wentWrong(problem), 'mac'));
    });
    this.tellPresets();
    void this.readExport('the agent started', true);
    this.tellMac();
    if (this.cloud) this.watchCloud(this.cloud);
    this.every(60 * minute, () => void this.sweepCommands());
    // Still here. (Said whole: a Mac once taken for gone is not left so.) And the day may have
    // turned, which changes what "today" is with no run to say so.
    void this.readPower();
    this.every(minute, () => {
      void this.readPower();
      if (this.up && this.known) void this.store.update(branch.agent, { online: true, lastSeen: this.store.stamp });
      this.tellWidget();
      this.tellMac();
      this.tellBoosts();
      this.tellTournament();
    });
    this.every(5 * minute, () => { if (this.captureState === 'running') void this.refreshHistory(); });
    // The game writes its export every five minutes while it runs: read again as often.
    this.every(5 * minute, () => void this.readExport('every five minutes'));
    // The labs and what is worth doing next: some seconds of reckoning, so half as often.
    void this.readAccount();
    void this.readChanges();
    this.every(10 * minute, () => void this.readAccount());
    // A capture is watched by its heartbeat: one that stops answering is said, and started again.
    this.every((this.parts.stallTimes ?? stallTimes).everyMs, () => this.watchCapture());
  }

  /// The phone link is on: this is the database from now on. (One there before is let go first.)
  async useCloud(store: Store) {
    if (this.left) return;
    if (this.cloud) await this.dropCloud();
    this.cloud = store;
    this.watchCloud(store);
    this.tellMac();
  }

  /// The phone link is off: the database is told this Mac has gone, and is spoken to no more. The
  /// phones are forgotten; the Mac app and the capture go on as before.
  async dropCloud() {
    const store = this.cloud;
    if (!store) return;
    // (Two seconds at most: a write the database never hears, with the line down, never settles.)
    if (this.up && this.known) {
      let timer: NodeJS.Timeout | undefined;
      await Promise.race([store.update(branch.agent, { online: false, quit: true, lastSeen: store.stamp }), new Promise((done) => { timer = setTimeout(done, 2000); })]);
      clearTimeout(timer);
    }
    this.cloud = null;
    this.up = false;
    this.letGo();
    this.everUp = false;
    this.known = false;
    this.frames.clear();
    this.phones.clear();
    this.phonesHeard = false;
    this.viewing = null;
    this.requestsSeen = '';
    this.lookedAt = '';
    this.unsent = null;
    this.widgetWritten = null;
    this.widgetWriting = null;
    this.settleScope();
    this.settleViewer();
    this.tellMac();
  }

  private watchCloud(store: Store) {
    store.onConnected((up) => { if (this.cloud === store) void this.connected(up); });
    const timer = setTimeout(() => {
      if (this.cloud === store && !this.everUp) this.log.warn('database', 'The database is not reached yet: is the Mac online?');
    }, 10_000);
    timer.unref();
    this.timers.push(timer);
  }

  /// The tool has been built as the agent started (main.ts): what it says is asked again, for the
  /// one asked before was the last build.
  toolBuilt() { void this.readExport('the capture was built', true); }

  /// How the phone link stands changed (main.ts): the Mac app is told.
  phoneLinkChanged() { this.tellMac(); }

  /// Once this Mac is known to be the account's: what the phones say is heard from here on. (A
  /// second Mac, told to leave, must not answer for what the first has in hand.)
  private begin() {
    const store = this.store;
    this.tellPresets();
    // What was said before the link was on went nowhere: the status, the export's card presets
    // (told once, to no database) and the runs are said to this one now.
    if (this.status) void store.set(branch.status, { ...this.status, updatedAt: store.stamp });
    // (The catalog this Mac holds, the tool's word on the card presets among it, as it stands.)
    // Less what is in hand, which stays here.
    const catalog = this.local.get(branch.catalog) as Partial<Catalog> | null;
    if (catalog && typeof catalog === 'object') void store.update(branch.catalog, { ...catalog, ...(catalog.account ? { account: forPhones(catalog.account) } : {}), updatedAt: store.stamp });
    this.exportTold = '';
    void this.readExport('the phone link is on', true);
    void this.refreshHistory();
    store.watch(branch.devices, (value) => { if (this.cloud === store) this.phonesAre(value); });
    store.watch(branch.views, (value) => { if (this.cloud === store) this.viewsAre(value); });
    store.watchAdded(branch.commands, (id, value) => {
      if (this.cloud !== store) return;
      this.take(id, value as Command | null, 'phone').catch((problem) => this.finish(id, 'failed', wentWrong(problem), 'phone'));
    });
    void this.sweepCommands();
  }

  /// Whether a capture this agent started is running.
  get startedCapture(): boolean { return this.capture !== null; }

  standing(): AgentStanding {
    return { phonesOnline: this.online, databaseUp: this.up, capture: this.captureState, startedCapture: this.capture !== null, tool: this.tool?.mode ?? null };
  }

  /// Stops the capture this agent started, if there is one: it saves what it has read, and ends.
  /// False when it has not ended in time. (One started in a terminal of its own is left alone.)
  async stopCapture(withinMs = 30_000): Promise<boolean> {
    const capture = this.capture;
    if (!capture) return true;
    this.stopping = capture;
    capture.stop();
    let timer: NodeJS.Timeout | undefined;
    const late = new Promise<false>((done) => { timer = setTimeout(() => done(false), withinMs); });
    const ended = await Promise.race([capture.ended.then(() => true), late]);
    clearTimeout(timer);
    return ended;
  }

  /// Lets go of everything. A capture still running goes on without it.
  async leave() {
    if (this.left) return;
    this.left = true;
    if (this.tool?.mode === 'capture') {
      this.log.event('capture', 'The capture goes on without the agent. To stop it, hold Escape for a second, or start the agent again and press Stop.', true);
    }
    for (const timer of this.timers) clearInterval(timer);
    for (const timer of [this.viewerIdle, this.homeTimer, this.adoptedGone, this.starting?.timer, ...this.inHand.values()]) if (timer) clearTimeout(timer);
    this.frames.clear();
    this.stopViewer();
    this.socket.close();
    for (const id of [...this.taken.keys()]) this.finish(id, 'failed', 'The agent on the Mac was stopped before it heard how this went');
    if (this.up && this.known) await this.store.update(branch.agent, { online: false, quit: true, lastSeen: this.store.stamp });
  }

  private every(ms: number, work: () => void) {
    this.timers.push(setInterval(work, ms));
  }

  // MARK: - The database

  private async connected(up: boolean) {
    if (this.left) return;
    const before = this.up;
    this.up = up;
    if (!up) {
      this.letGo();
      if (before) {
        this.lostAt = Date.now();
        this.log.event('database', 'The connection is lost: phones see the Mac as offline until it is back', true);
        this.tellMac();
      }
      return;
    }
    // Two Macs of one account would each do every command.
    const other = otherMac(valueOf(await this.store.read(branch.agent)) as Partial<AgentState> | null, this.parts.machineId, this.store.serverNow());
    if (this.left || !this.up) return;
    if (other !== null) {
      // (The account is the other's now: that this Mac goes is not to be written over it. A Mac that
      // came back to find another at work did, and the phones saw that one as offline.)
      this.known = false;
      return this.parts.elsewhere(other);
    }
    const first = !this.known;
    this.known = true;
    // Said again on every connection: the database clears it when this one drops.
    // (With the word that the line was lost: the phones are told of it when a capture was running. It is
    // gone again with the whole of it written below. An agent that is stopped says `quit` first.)
    this.store.onAway(branch.agent, { online: false, away: 'lost', lastSeen: this.store.stamp });
    void this.store.set(branch.agent, {
      online: true, lastSeen: this.store.stamp, host: this.machine.host, version: remoteProtocolVersion, capture: this.captureState, lastExit: this.lastExit,
      machine: this.parts.machineId, pushFailingSince: this.unsent?.since ?? null, power: this.power, idleSince: this.idleSince, buildingSince: this.building?.since ?? null, plans: this.plansSaid('phones'), plansKept: true,
    });
    // A note left while the line was down was never taken back: it is too late for it now.
    void this.sweepOutbox();
    this.log.event('database', this.everUp ? `Connected again after ${lasted(Date.now() - this.lostAt)}` : 'Connected');
    if (this.everUp) {
      // What changed meanwhile was not written: it is as it now stands that counts.
      if (this.status) void this.store.set(branch.status, { ...this.status, updatedAt: this.store.stamp });
      this.widgetWritten = null;
      this.widgetWriting = null;
      this.tellWidget(this.urgentMissed);
      this.urgentMissed = false;
      this.frames.clear();
      this.tool?.send({ type: 'ready', v: dashboardProtocolVersion });
    }
    this.everUp = true;
    if (first) this.begin();
    this.tellMac();
  }

  /// Waits for a write, but not past the line's dropping: the SDK keeps one made with the line down and
  /// sends it when the line is back, and until then never says whether it was made. Null where that
  /// is not known.
  private async unlessAway(write: Promise<boolean>): Promise<boolean | null> {
    if (!this.up) return null;
    let away = () => {};
    const dropped = new Promise<null>((done) => { away = () => done(null); });
    this.awayWaits.add(away);
    try {
      return await Promise.race([write, dropped]);
    } finally {
      this.awayWaits.delete(away);
    }
  }

  private letGo() {
    for (const away of [...this.awayWaits]) away();
  }

  private setCapture(state: CaptureState, exit?: string | null) {
    if (state === this.captureState && (exit === undefined || exit === this.lastExit)) return;
    this.captureState = state;
    if (exit !== undefined) this.lastExit = exit;
    void this.store.update(branch.agent, { capture: state, lastExit: this.lastExit, lastSeen: this.store.stamp });
    // The widgets say whether a capture is running: its start and its end go to them at once.
    this.tellWidget(true);
    this.tellMac();
    if (this.capturing) this.lookIdle({ ageMs: null });
  }

  /// What the Mac runs on: Start says on battery that a closed lid stops the farm.
  private async readPower() {
    const power = await this.machine.power();
    if (this.left || JSON.stringify(power) === JSON.stringify(this.power)) return;
    this.power = power;
    if (this.up && this.known) void this.store.update(branch.agent, { power });
    this.tellMac();
  }

  /// The folders a run of the history is in, by its id.
  foldersOf(runId: string): string[] | null { return this.runs.find((each) => each.id === runId)?.folders ?? null; }

  tellPresets() {
    const upgradePresets = this.machine.presets();
    if (upgradePresets.length === 0) return;
    // (Null takes away what an older file said.)
    const dissonantPresets = this.machine.dissonantPresets();
    void this.local.update(branch.catalog, { upgradePresets, dissonantPresets, updatedAt: this.local.stamp });
    void this.store.update(branch.catalog, { upgradePresets, dissonantPresets, updatedAt: this.store.stamp });
  }

  /// How the agent stands, for the Mac app's header (mac/agent).
  private tellMac() {
    if (this.left) return;
    const shown = this.parts.terminal?.showing ?? null;
    const state: MacAgentState = {
      host: this.machine.host, build: this.parts.build ?? null, toolBuild: this.tool ? { version: this.tool.hello.version ?? null, commit: this.tool.hello.commit ?? null } : null,
      capture: this.captureState, lastExit: this.lastExit, startedCapture: this.capture !== null,
      tool: this.tool?.mode ?? null, shown: shown ? { mode: shown.mode, pid: shown.hello.pid, folder: shown.hello.folder } : null,
      phoneLink: this.parts.phoneLink?.state() ?? { status: this.cloud ? 'on' : 'off' }, databaseUp: this.up, phonesOnline: this.online, power: this.power, idleSince: this.idleSince, buildingSince: this.building?.since ?? null, tournamentNews: this.tournamentSaid, plans: this.plansSaid('mac'), updatedAt: Date.now(),
    };
    void this.local.set(macBranch.agent, state);
  }

  /// The Mac app has come or gone, or what it is shown has changed (macLink.ts).
  macChanged() {
    this.tellMac();
    this.settleViewer();
    const watched = this.parts.terminal?.watched ?? false;
    if (watched && !this.macWatched) void this.readExport('the Mac app opened');
    this.macWatched = watched;
  }

  /// The card presets (the names, the one in use) and the account's tournaments, from the game's
  /// latest export, so that the phone and the Mac app have them before any battle: when the agent
  /// starts, when the Mac app opens, when the phone link comes on, and every five minutes. Not with
  /// a capture attached: it sends its own as it reads the export. At most once a minute unless
  /// `now`. An export macOS refuses is said once, until one is read.
  ///
  /// With them comes whether the tool can enter a tournament (`tournamentEntry`). Until 2026-12-15
  /// only a capture said so: with the agent started again and no capture since, Start refused every
  /// tournament, the one open that evening among them.
  private async readExport(why: string, now = false) {
    if (this.tool?.mode === 'capture') return;
    if (!now && Date.now() - this.exportReadAt < minute) return;
    this.exportReadAt = Date.now();
    let said: ExportCatalog;
    try {
      said = await this.machine.exportCatalog();
    } catch (problem) {
      this.log.detail('agent', `The game's export was not read (${why}): ${String(problem)}`);
      return;
    }
    if (!said.found) {
      if (said.refused && !this.exportRefusedSaid) {
        this.exportRefusedSaid = true;
        this.log.warn('agent', 'The game\'s export cannot be read: macOS refuses it as another app\'s data. Setup in the Mac app says how to allow it. Until then the card presets are known only from a battle.');
      }
    } else this.exportRefusedSaid = false;
    this.lookIdle({ ageMs: said.ageSeconds == null ? null : said.ageSeconds * 1000, ...(said.roundActive == null ? {} : { battle: said.roundActive }) });
    // (What the tool as built can do is its own word, with or without an export.)
    const news = filled({
      ...(said.found ? { cardPresets: said.cardPresets, cardPreset: said.cardPreset ?? null, workshopPresets: said.workshopPresets ?? [], workshopPreset: said.workshopPreset ?? null, tournament: said.tournament ?? null } : {}),
      tournamentEntry: said.tournamentEntry ?? null,
    });
    if (Object.keys(news).length === 0) return;
    const told = JSON.stringify(news);
    if (told === this.exportTold) return;
    this.exportTold = told;
    void this.local.update(branch.catalog, { ...news, updatedAt: this.local.stamp });
    void this.store.update(branch.catalog, { ...news, updatedAt: this.store.stamp });
    if (!said.found) return;
    const age = said.ageSeconds == null ? '' : `, written ${lasted(said.ageSeconds * 1000)} ago`;
    this.log.say('agent', `The game's export was read (${why}${age}): card preset ${said.cardPreset ?? 'not said'} of ${said.cardPresets.length}${said.tournament?.league ? `, ${said.tournament.league} league` : ''}`);
  }

  /// The labs, the Dissonant runs and the labs worth most next, from the game's export by TheTowerSDK
  /// (`account.ts`). With a capture too: it does not read these. What has become of a lab slot since the
  /// last reading is told to the phones.
  private async readAccount() {
    let account: Account | null;
    try {
      account = await this.machine.account();
    } catch (problem) {
      // (Said once: with no export yet, or one macOS refuses, every reading fails alike.)
      if (!this.accountUnreadSaid) this.log.detail('agent', `The labs were not read from the game's export: ${String(problem)}`);
      this.accountUnreadSaid = true;
      return;
    }
    if (this.left || !account || account.exportedAt === this.account?.exportedAt) return;
    this.accountUnreadSaid = false;
    // (The first reading of this agent is held against what the one before it last read: `labsBefore`.)
    const before = this.account ?? (this.labsBefore ? ({ labs: this.labsBefore } as Account) : null);
    for (const { title, body } of labNews(before, account)) {
      this.log.event('agent', body);
      this.notify('labs', title, body);
    }
    this.account = account;
    this.keepTold();
    void this.local.update(branch.catalog, { account, updatedAt: this.local.stamp });
    void this.store.update(branch.catalog, { account: forPhones(account), updatedAt: this.store.stamp });
    if (this.goal) this.tellPlans();
    this.tellBoosts();
    this.tellTournament();
  }

  /// What was raised in the account between its battles (`changes.ts`), and then what each battle was played
  /// with (`builds.ts`), for the Mac app's All time and Performance alone. They read one or two copies of the
  /// export for every battle there is: as the agent starts, and as one ends. One after the other, beside a
  /// capture; one that fails does not keep the other back.
  private async readChanges() {
    if (this.changesReading) return;
    this.changesReading = true;
    try {
      const changes = await this.machine.changes();
      if (!this.left) void this.local.set(macBranch.changes, changes);
    } catch (problem) {
      this.log.detail('agent', `What changed in the account was not read: ${String(problem)}`);
    }
    try {
      if (!this.left) {
        const builds = await this.machine.battleBuilds();
        if (!this.left) void this.local.set(macBranch.builds, builds);
      }
    } catch (problem) {
      this.log.detail('agent', `What the battles were played with was not read: ${String(problem)}`);
    } finally {
      this.changesReading = false;
    }
  }

  /// Why a battle's figures went as they did, for the Mac app's Performance: read from the run's files as it is
  /// asked for (`causes.ts`), one battle at a time, and kept until the battle has gone on. The run and the
  /// battle are looked up among those of the history: nothing but them is read.
  async causes(runId: string, battleId: number): Promise<Causes> {
    const run = this.runs.find((each) => each.id === runId), at = run?.battles.findIndex((each) => each.id === battleId) ?? -1;
    if (!run || at < 0) throw new Error('That battle is not among the runs the agent knows');
    const battle = run.battles[at], before = run.battles[at - 1], next = run.battles[at + 1];
    const folder = this.liveFolder(), live = !next && folder !== null && run.folders.includes(folder);
    const key = `${runId}#${battleId}`, now = Date.now(), kept = this.causesKept.get(key);
    if (kept && kept.lastAt === battle.lastAt && (!live || now - kept.at < causesFreshMs)) return kept.causes;
    const causes = this.machine.causes({
      run: run.id, battle: battle.id, folders: run.folders, began: battle.began, lastAt: battle.lastAt,
      // (Its set-up is before its first row. One in hand has gone on since the history was read.)
      from: Math.max(battle.began - causesEarlyMs, before?.lastAt ?? 0), to: live ? now : next?.began ?? battle.lastAt + causesLateMs,
      lastWave: live ? 1_000_000 : Math.max(battle.lastWave, battle.endedAt ?? 0), tier: battle.tier,
      ...(battle.tournament ? { tournament: true } : {}), ...(battle.league ? { league: battle.league } : {}),
    });
    this.causesKept.delete(key);
    this.causesKept.set(key, { at: now, lastAt: battle.lastAt, causes });
    if (this.causesKept.size > causesMost) this.causesKept.delete(this.causesKept.keys().next().value!);
    try {
      return await causes;
    } catch (problem) {
      if (this.causesKept.get(key)?.causes === causes) this.causesKept.delete(key);
      this.log.detail('agent', `Why battle ${battleId} of the run ${runId} went as it did was not read: ${String(problem)}`);
      throw problem;
    }
  }

  /// What has been told of the account is kept for the agent after this one: the lab slots as last read, the
  /// speed-ups told of, and whether the idle tower was. (Until 2026-12-27 only the tournament's was kept: every
  /// start of the agent told of each idle lab slot, of the speed-ups ending within the hour, and of the idle
  /// tower, again.)
  private keepTold() {
    this.parts.accountTold?.write({ labs: this.account?.labs ?? this.labsBefore ?? null, boosts: this.boostsTold, idle: this.idle });
  }

  /// The lab speed-ups about to end, told once. Asked every minute: the export they were read from may
  /// not have changed since, and the hour goes on.
  private tellBoosts() {
    const { news, told } = boostNews(this.account, this.boostsTold, Date.now());
    if (JSON.stringify(told) !== JSON.stringify(this.boostsTold)) {
      this.boostsTold = told;
      this.keepTold();
    }
    if (!news) return;
    this.log.event('agent', news.body);
    this.notify('labs', news.title, news.body);
  }

  /// An open tournament that has not been entered, told twice at the most. What has been told is kept on disk:
  /// the agent is started again several times a day, and each would tell of it afresh.
  private tellTournament() {
    const catalog = this.local.get(branch.catalog) as Catalog | null, status = this.tool?.mode === 'capture' ? this.status : null;
    const opened = tournamentOpenSince(Date.now());
    const before = (this.parts.told?.read() ?? null) as TournamentTold | null;
    const { news, told } = tournamentNews({
      standing: catalog?.tournament, exportedAt: this.account?.exportedAt, canEnter: catalog?.tournamentEntry === true,
      asked: opened !== null && (this.tournamentAsked?.at ?? 0) >= opened, playing: status?.tournament === true,
      battle: status?.tier != null && status.wave != null && status.state !== 'stopped' ? `Tier ${status.tier}, wave ${status.wave.toLocaleString('en-US')}` : null,
    }, before, Date.now());
    if (!news) return;
    this.parts.told?.write(told);
    this.log.event('agent', news.body);
    this.notify('tournament', news.title, news.body);
    this.tournamentSaid = { ...news, at: Date.now() };
    this.tellMac();
  }

  /// A capture this agent has started, or will once the tool is built.
  private get coming(): boolean { return this.capture !== null || this.building !== null || this.readying !== null; }

  /// A capture is running, or on its way.
  get capturing(): boolean { return this.tool?.mode === 'capture' || ['starting', 'running', 'stopping'].includes(this.captureState); }

  /// Since when the tower has stood idle, once that has been told.
  private get idleSince(): number | null { return this.idle.told ? this.idle.since : null; }

  /// What a reading of the export, or a capture, says of whether the tower stands idle: told once.
  private lookIdle(look: IdleLook) {
    const before = this.idleSince;
    const { idle, tell } = idleAfter(this.idle, this.capturing, look, Date.now(), this.parts.idleTimes);
    const changed = idle.told !== this.idle.told || idle.since !== this.idle.since;
    this.idle = idle;
    if (changed) this.keepTold();
    if (tell) {
      this.log.event('agent', idleBody(idle.since!));
      this.notify('idle', idleTitle, idleBody(idle.since!));
    }
    if (this.idleSince === before) return;
    if (this.up && this.known) void this.store.update(branch.agent, { idleSince: this.idleSince });
    this.tellMac();
  }

  // MARK: - Pushes

  /// A message to every phone, left for the Cloud Function that sends it (remote/firebase/functions).
  /// One it does not take is taken back: an alert is not to come hours late. That they are not
  /// taken is said once, and when they are again (on 2026-12-11 it was said every minute for
  /// eight and a half hours, while the project's billing was off).
  private async push(note: Omit<OutboxNote, 'at'>) {
    const phones = [...this.phones.values()].filter((phone) => phone.token).length;
    if (phones === 0) {
      if (note.title) this.log.event('push', `The alert "${note.title}" was sent to nobody: no phone has signed up for notifications`, true);
      return;
    }
    if (!this.up) {
      if (note.title) this.log.event('push', `The alert "${note.title}" was sent to nobody: the database is not reached`, true);
      return;
    }
    const key = await this.store.push(branch.outbox, { ...note, at: this.store.stamp });
    if (key === null) return;
    const said = `${phones} ${phones === 1 ? 'phone' : 'phones'}`;
    if (note.title) this.log.event('push', `The alert "${note.title}" was sent on to ${said}`);
    else this.log.detail('push', `The widgets' figures were sent on to ${said}`);
    const wait = this.parts.pushWaitMs ?? minute;
    const timer = setTimeout(() => void this.takeBack(`${branch.outbox}/${key}`, note.title, wait), wait);
    timer.unref();
  }

  private async takeBack(path: string, title: string | undefined, wait: number) {
    if (this.left || !this.up) return;
    const read = await this.store.read(path);
    if (this.left) return;
    if (read.found === 'missing') return this.pushesBack();
    // Taken back all the same: an alert is not to come late.
    void this.store.remove(path);
    // Whether the Cloud Function took it is not known: the messages are as they were said to be.
    if (read.found === 'error') return;
    if (this.unsent) {
      if (title) this.unsent.lost.push(title);
      this.log.detail('push', title ? `The alert "${title}" did not reach the phone either` : 'The widgets\' figures did not reach the phone either');
      return;
    }
    this.unsent = { since: this.store.serverNow() - wait, lost: title ? [title] : [] };
    void this.store.update(branch.agent, { pushFailingSince: this.unsent.since });
    this.log.warn('push', 'Messages are not reaching the phone: the Cloud Function left one unsent for a minute. It is not deployed, it is failing, or the Firebase project\'s billing is off: the function\'s own log says which. This is said again when they get through.');
  }

  /// The notes in the outbox older than the Cloud Function is given are taken away: an alert is
  /// not to come late. (One is left there when the line drops before it is taken back, and by an
  /// agent that was stopped.)
  private async sweepOutbox() {
    const read = await this.store.read(branch.outbox);
    if (read.found !== 'value' || this.left) return;
    const wait = this.parts.pushWaitMs ?? minute;
    const now = this.store.serverNow();
    const stale = Object.entries((read.value ?? {}) as Record<string, Partial<OutboxNote> | null>)
      .filter(([, note]) => typeof note?.at !== 'number' || now - note.at > wait);
    for (const [key] of stale) void this.store.remove(`${branch.outbox}/${key}`);
    if (stale.length > 0) this.log.detail('push', `Took back ${stale.length} ${stale.length === 1 ? 'message' : 'messages'} left unsent for the phone`);
  }

  /// With no phone signed up for notifications, nothing is failing to reach one: what was said
  /// of the messages no longer holds (and a phone that signs up again starts afresh).
  private noPhoneToFail() {
    if (!this.unsent) return;
    this.unsent = null;
    void this.store.update(branch.agent, { pushFailingSince: null });
    this.log.event('push', 'No phone is signed up for notifications any more: the messages are no longer said to be failing');
  }

  /// The Cloud Function takes the messages again.
  private pushesBack() {
    const unsent = this.unsent;
    if (!unsent) return;
    this.unsent = null;
    void this.store.update(branch.agent, { pushFailingSince: null });
    const { lost } = unsent;
    const named = lost.slice(0, 5).map((title) => `"${title}"`).join(', ') + (lost.length > 5 ? ` and ${lost.length - 5} more` : '');
    this.log.event('push', `Messages reach the phone again, after ${lasted(this.store.serverNow() - unsent.since)}` + (lost.length > 0 ? `; ${lost.length === 1 ? 'this alert' : 'these alerts'} did not: ${named}` : ''));
  }

  private summary() {
    return widgetSummary(this.status, this.captureState, markLive(this.runs, this.liveFolder()), this.store.serverNow(), undefined, this.speedAsked);
  }

  /// The folder being captured to, or null when nothing is.
  private liveFolder(): string | null {
    const status = this.status;
    return this.captureState === 'running' && status?.mode === 'capture' && status.state !== 'stopped' ? basename(status.folder) : null;
  }

  /// The figures the phone's widgets show (tc/widget), made again when the status, the history
  /// or the capture's state changes. Written when they differ from what was last written; pushed
  /// to the phones at most once a minute, or at once and at high priority when `urgent` (a battle
  /// started or ended, the capture started or stopped, the run was paused or something is wrong
  /// with it, its speed changed or was asked to): Android holds an ordinary message back while a phone sleeps.
  private tellWidget(urgent = false) {
    const summary = this.summary();
    const key = widgetKey(summary);
    if (key !== this.macWidget) {
      this.macWidget = key;
      void this.local.set(branch.widget, summary);
    }
    if (this.up && key !== this.widgetWritten && key !== this.widgetWriting) {
      // Taken as written once it is: one the database refused is written again the next time.
      this.widgetWriting = key;
      void this.store.set(branch.widget, summary).then((made) => {
        if (this.widgetWriting === key) this.widgetWriting = null;
        if (made) this.widgetWritten = key;
      });
    }
    // (With the line down nothing is sent, and nothing is taken as sent: they go when it is back, at
    // once where they would have gone at once.)
    if (!this.up) this.urgentMissed ||= urgent;
    if (this.up && this.widgetPace.take(key, Date.now(), urgent)) void this.push({ widget: JSON.stringify(summary), priority: urgent ? 'high' : 'normal' });
  }

  /// An alert to every phone: a battle ended, the capture stopped, something needs a look. The
  /// widgets' figures go with it.
  /// One of a kind that is not wanted, or not at this hour, is not given: the figures go alone.
  private notify(kind: AlertKind, title: string, body: string) {
    if (!alertWanted(this.alerts, kind)) {
      this.log.detail('push', `The alert "${title}" is not sent: such alerts are switched off, or it is the quiet hours`);
      return void this.push({ widget: JSON.stringify(this.summary()), priority: 'high' });
    }
    void this.push({ title: title.slice(0, outboxLimits.title), body: body.slice(0, outboxLimits.body), widget: JSON.stringify(this.summary()), priority: 'high' });
  }

  // MARK: - History

  /// The runs under out/, as the tool reads them, into the database. Gives why not, if not.
  refreshHistory(asked = false): Promise<string | null> {
    if (asked) this.historyAsked = true;
    if (this.historyNext) return this.historyNext;
    if (this.historyRunning) {
      const after = () => this.readHistoryNow();
      this.historyNext = this.historyRunning.then(after, after);
      return this.historyNext;
    }
    return this.readHistoryNow();
  }

  private readHistoryNow(): Promise<string | null> {
    this.historyNext = null;
    const asked = this.historyAsked;
    this.historyAsked = false;
    const reading = this.readHistory(asked).finally(() => {
      if (this.historyRunning === reading) this.historyRunning = null;
    });
    this.historyRunning = reading;
    return reading;
  }

  private async readHistory(asked: boolean): Promise<string | null> {
    try {
      this.runs = await this.machine.history();
    } catch (problem) {
      const why = `The run history could not be read: ${afterColon(problem instanceof Error ? problem.message : String(problem))}`;
      this.log.warn('history', why);
      return why;
    }
    const live = markLive(this.runs, this.liveFolder());
    const byKey = Object.fromEntries(live.map((run) => [safeKey(run.id), run]));
    this.tellWidget();
    void this.local.set(branch.history, byKey);
    // The Mac app has every run there is (its All time view is of all of them); the phones are
    // sent the newest `phoneHistoryRuns`, and without their battles' courses and health by the wave: only the Mac sets a
    // battle beside others by the wave and its earnings on their days, and a course is fifty
    // numbers and more to a battle.
    const forPhones = Object.fromEntries(live.slice(-phoneHistoryRuns).map((run) => [safeKey(run.id), { ...run, battles: run.battles.map(({ course: _course, health: _health, ...battle }) => battle) }]));
    // (Not waited for with the line down: the next reading waits for this one, and the Mac app's own
    // history stood still until the line was back, or for good once the link was turned off.)
    const written = this.cloud ? await this.unlessAway(this.store.set(branch.history, forPhones)) : null;
    if (written === false) return 'The run history was read, and could not be sent to the phone';
    const said = `Read ${this.runs.length} ${this.runs.length === 1 ? 'run' : 'runs'}` + (written ? ', and sent them to the phone' : this.cloud ? ': they go to the phone when the database is reached' : '');
    if (asked || this.runs.length !== this.runsSaid) this.log.event('history', said);
    else this.log.detail('history', said);
    this.runsSaid = this.runs.length;
    return null;
  }

  // MARK: - The tool

  private attached(tool: AttachedTool, again: boolean) {
    const { mode, pid, folder } = tool.hello;
    this.log.say('tool', `${sentence(toolNames[mode])} is connected${again ? ' again' : ''}` + (tool.hello.version ? ` (build ${buildSaid(tool.hello)})` : ''));
    this.log.detail('tool', `Detail: process ${pid}` + (mode === 'browse' ? '' : `, ${folder || 'no folder yet'}`));
    this.scope = '';
    // Its lines are of the protocol it says: one of another may say what this agent cannot read.
    if (tool.hello.v !== remoteProtocolVersion && !this.otherVersions.has(pid)) {
      this.otherVersions.add(pid);
      this.log.warn('tool', `${sentence(toolNames[mode])} speaks version ${tool.hello.v} of the link to the agent, and the agent version ${remoteProtocolVersion}: build both from the same version of TowerCollect`);
    }
    if (mode === 'capture') {
      // A viewer the agent started has nothing more to show: the capture has the runs too.
      this.stopViewer();
      this.setCapture('running', null);
      // The capture has come up, and has yet to find the game: the start is answered when it has (`reachedTheGame`).
      // (Until 2026-12-24 it was answered here, "The capture has started", before the game's window was looked for.)
      if (this.starting) this.finish(this.starting.id, 'running', 'The capture is up, and is looking for the game');
      // One ./capture started again after a crash has the preset it was first started with.
      // (A capture this agent did not start is one of its own from here: `adopted`.)
      if (this.adoptedGone) clearTimeout(this.adoptedGone);
      this.adoptedGone = null;
      if (!this.capture) this.adopted = true;
      if (this.ours && this.presetWanted) this.sendPreset(tool, this.presetWanted);
      // So has it the auto-restart: turned off for the queue, or by hand, it was on again after a crash. (With battles
      // queued the queue sees to it, once the tool has its next battle again.)
      if (this.ours && this.restartWanted !== null && !this.queue.first) {
        tool.send({ type: 'cmd', name: 'setAutoRestart', args: { on: this.restartWanted } });
        this.puttingBack = tool;
      }
      // And what else was switched in it since (`switchedSince`).
      if (this.ours) for (const each of this.switchedSince.values()) tool.send({ type: 'cmd', name: each.name, args: each.args });
    } else if (this.captureState === 'none') {
      this.setCapture('viewer');
    }
    tool.send({ type: 'ready', v: dashboardProtocolVersion });
    if (this.viewing) tool.send({ type: 'show', show: this.viewing.request.show });
    const step = this.stepWaiting;
    this.stepWaiting = null;
    if (step && this.viewing && Date.now() - step.at < minute) tool.send(step.message);
    this.parts.terminal?.shown(tool);
    this.tellMac();
  }

  private sendPreset(tool: AttachedTool, name: string) {
    tool.send({ type: 'cmd', name: 'setUpgradePreset', args: { name } });
  }

  private heard(message: Exclude<FromTool, SocketHello>, tool: AttachedTool) {
    switch (message.type) {
      case 'terminal':
        // The agent's own screen's frames: passed to it as they are.
        this.parts.terminal?.frame(message.frame, tool);
        break;
      case 'remoteStatus':
        // A viewer of past runs is not the run in hand: the Live screen is not told of it.
        if (tool.mode !== 'browse') this.statusIs(message.status, tool);
        break;
      case 'catalog': {
        if (tool.mode === 'browse') return;
        const { type: _type, ...catalog } = message;
        const upgradePresets = catalog.upgradePresets.length > 0 ? catalog.upgradePresets : this.machine.presets();
        const known: Partial<Catalog> = filled({ ...catalog, upgradePresets });
        // The last preset with perks gone from the file: the list kept is taken away, not left as it was. (A tool
        // that names no preset has not read the file yet, and takes nothing away.)
        if (catalog.upgradePresets.length > 0 && catalog.upgradePresetPerks?.length === 0) known.upgradePresetPerks = null;
        if (Object.keys(known).length > 0) {
          // What the export said is no longer what is told: read again, it is told again.
          this.exportTold = '';
          void this.local.update(branch.catalog, { ...known, updatedAt: this.local.stamp });
          void this.store.update(branch.catalog, { ...known, updatedAt: this.store.stamp });
        }
        break;
      }
      case 'event':
        void this.tellEvent(message.event);
        break;
      case 'beat':
        // The capture says it is going on (a viewer of past runs has nothing to hang in).
        if (tool.mode === 'capture') this.beat = { at: Date.now(), loopAge: typeof message.loopAge === 'number' ? message.loopAge : null };
        break;
      case 'reply': {
        const own = this.asked.get(message.id);
        if (own) {
          if (message.state !== 'done' && message.state !== 'failed') break;
          own({ done: message.state === 'done', message: message.message ?? '' });
          break;
        }
        const byHand = this.startsByHand.get(message.id);
        if (byHand && (message.state === 'done' || message.state === 'failed')) {
          this.startsByHand.delete(message.id);
          if (message.state === 'done') this.queue.startedByHand(byHand);
          this.startAnswered(message.id, message.state === 'done');
        }
        const timer = this.inHand.get(message.id);
        // Not waited for: the phone has been told it failed, or it is no command of the phone's.
        if (!timer) return this.lateReply(message);
        if (message.state === 'done' || message.state === 'failed') {
          clearTimeout(timer);
          this.inHand.delete(message.id);
        }
        this.finish(message.id, message.state, message.message ?? null);
        break;
      }
      case 'hello':
      case 'status':
      case 'panels':
      case 'view':
      case 'detail': {
        if (message.type === 'hello') this.namesAre(message);
        if (message.type === 'status') {
          this.scope = message.scope ?? '';
          this.settleScope();
        }
        if (this.online === 0) return;
        const line = JSON.stringify(message);
        // The always-there frames, for the Live screen, when they are of the battle being captured:
        // a past one opened in Graphs is told of in the same frames, and they say so by their scope.
        const live = tool.mode !== 'browse' && this.scope === '';
        if (live && message.type !== 'view' && message.type !== 'detail') this.frames.set(`${branch.dash}/${message.type}`, line);
        if (this.viewing) this.frames.set(`${branch.views}/${this.viewing.device}/frame/${message.type}`, line);
        break;
      }
    }
  }

  private namesAre(hello: DashHello) {
    this.viewNames = new Map((hello.groups ?? []).flatMap((group) => (group.views ?? []).map((view) => [view.id, view.long] as const)));
  }

  private statusIs(status: RemoteStatus, tool: AttachedTool) {
    const failing = this.status?.recogniserFailing ?? false;
    // How the run stands, as a widget's colour says it, and the game speed one can set.
    const standing = (said: RemoteStatus) => `${said.state} ${troubleOf(said)} ${said.gameSpeed ?? null}`;
    const stood = this.status && standing(this.status);
    this.status = { ...status, updatedAt: this.store.serverNow() };
    void this.local.set(branch.status, { ...status, updatedAt: this.local.stamp });
    if (this.up) void this.store.set(branch.status, { ...status, updatedAt: this.store.stamp });
    for (const { text, warning } of statusNews(this.statusSaid, status)) this.log.event('run', text, warning);
    this.statusSaid = status;
    if (tool.mode === 'capture' && this.ours && !(this.puttingBack === tool && this.restartWanted !== null && status.autoRestart !== this.restartWanted)) {
      this.puttingBack = null;
      this.restartWanted = status.autoRestart;
    }
    this.tellWidget(tool.mode === 'capture' && stood !== null && stood !== standing(status));
    if (tool.mode === 'capture') this.queue.look();
    // A battle found in the game, or one the capture started and has set up: it is at the game, and recording.
    if (tool.mode === 'capture' && status.wave != null) this.reachedTheGame(`The capture has reached the game, and is recording${status.tier != null ? ` Tier ${status.tier}` : ''} at wave ${status.wave}`);
    // An outage is news once when it begins and once when it is over, however many times the tool
    // is started again inside it (outage.ts `outageNews`).
    if (status.recogniserFailing && !failing) this.outageSeen('failing');
    else if (!status.recogniserFailing && tool.mode === 'capture' && status.state === 'capturing' && status.wave != null) this.outageSeen('reading');
    // A battle's first wave: its row is in the run's folder a moment later, and the run in the history.
    const seen = status.wave != null && tool.mode === 'capture' ? `${status.folder}#${status.battle}` : this.waveSeen;
    if (seen !== this.waveSeen) {
      this.waveSeen = seen;
      const timer = setTimeout(() => { if (!this.left) void this.refreshHistory(); }, 15_000);
      timer.unref();
    }
  }

  /// A recognition outage showing, or a capture reading: the phones are told when one begins and
  /// when it is over.
  private outageSeen(what: 'failing' | 'relaunched' | 'reading') {
    const before = this.outage;
    const { outage, say } = outageNews(before, what, Date.now());
    this.outage = outage;
    if (say === 'out') {
      this.notify('reading', 'Text recognition is out', 'The capture reads by glyph meanwhile, and is started again until text recognition is back. Nothing needs doing.');
    } else if (say === 'back' && before) {
      this.log.event('run', `Text recognition is back after ${lasted(Date.now() - before.since)}`);
      this.notify('reading', 'Text recognition is back', `It was out for ${lasted(Date.now() - before.since)}`);
    }
  }

  /// A start that began a capture has its answer: the capture has reached the game, and says what it found there.
  private reachedTheGame(found: string) {
    if (!this.starting) return;
    clearTimeout(this.starting.timer);
    const { id } = this.starting;
    this.starting = null;
    this.finish(id, 'done', found);
  }

  private async tellEvent(event: RemoteEvent) {
    if (event.kind === 'battleStarted') this.reachedTheGame(event.title);
    if (event.kind === 'waitingForBattle') this.reachedTheGame('The capture has reached the game. No battle is showing, and it waits for one');
    // Where it was, but for the events whose words say it themselves.
    const where = event.tier != null && event.kind !== 'tierPicked' ? ` (Tier ${event.tier}` + (event.wave != null && event.kind !== 'battleEnded' ? `, wave ${event.wave})` : ')') : '';
    this.log.event('run', event.title + where, event.kind === 'relaunched');
    // (The boost of a Dissonant run, and the coins of any, are in the export written at its end.)
    if (event.kind === 'battleEnded') {
      void this.readAccount();
      void this.readChanges();
    }
    // What the tool held while the agent was away comes all at once as it is back (the last twenty, RemoteLink.swift):
    // it is logged and kept as ever, and is no news. (Until 2026-12-27 a farm that had restarted itself through the
    // night alerted the phone of each battle's end as the agent was started in the morning.)
    const news = Date.now() - event.at < staleEventMs;
    const notify = (kind: AlertKind, title: string, body: string) => { if (news) this.notify(kind, title, body); };
    if (event.kind === 'battleEnded') notify('battle', `Battle ended${event.tier ? ` on Tier ${event.tier}` : ''}`, event.title);
    if (event.kind === 'batteryLow') notify('power', 'The Mac\'s battery is low', event.title);
    if (event.kind === 'tournamentHeld') notify('tournament', 'The tournament is waiting', event.title);
    if (event.kind === 'presetNotSet') notify('capture', presetNotSetTitle, event.title);
    // A battle that was to come and did not (RETRY's box stayed, the main menu was not reached), and one that began
    // on another tier than was asked: the run ends on either, and by its status nothing went wrong, so "The capture
    // stopped" is not said. Until 2026-12-27 the phone heard "Battle ended" and then nothing, until the tower was idle.
    if (event.kind === 'battleNotStarted') notify('capture', battleNotStartedTitle, event.title);
    if (event.kind === 'tierNotAsAsked') notify('capture', tierNotAsAskedTitle, event.title);
    if (event.kind === 'slept') {
      if (news && sleepIsNews(this.sleptAt, event)) this.notify('power', sleptTitle, event.title);
      this.sleptAt = event.at;
    }
    if (event.kind === 'tournamentHeld') this.queue.tournamentHeld();
    if (event.kind === 'waitingForBattle' && news) this.queue.toolWaits();
    // (A tool of before 2026-12-24 said what started it in the title alone.)
    if (event.kind === 'battleStarted') this.queue.begun(event.by ?? /\(([^)]*)\)$/.exec(event.title)?.[1] ?? '', event.by != null ? event.tier ?? null : null);
    if (event.kind === 'relaunched') {
      // A start after a recognition outage is part of the outage: said once, when it began.
      if (event.reason === 'recognition') this.outageSeen('relaunched');
      else notify('capture', 'The capture was started again', event.title);
    }
    // A battle's start and its end go to the widgets at once, and again when the history has them.
    if (event.kind === 'battleEnded' || event.kind === 'battleStarted') {
      this.tellWidget(true);
      void this.refreshHistory().then(() => this.tellWidget(true));
    }
    // The last hundred are kept, on this Mac as in the database.
    await this.local.push(branch.events, event);
    this.local.trim(branch.events, 100);
    if (!this.cloud) return;
    if ((await this.store.push(branch.events, event)) === null) return;
    // The last hundred are kept.
    const all = await this.store.read(branch.events);
    if (all.found === 'error') return;
    const keys = Object.keys((valueOf(all) ?? {}) as object).sort();
    for (const key of keys.slice(0, Math.max(0, keys.length - 100))) void this.store.remove(`${branch.events}/${key}`);
  }

  /// A capture this agent did not start has stayed gone: it is over, and said to be.
  private adoptedOver() {
    this.adoptedGone = null;
    if (this.left || this.tool?.mode === 'capture') return;
    this.adopted = false;
    this.presetWanted = null;
    this.restartWanted = null;
    this.switchedSince.clear();
    this.puttingBack = null;
    this.queue.gone(true);
    this.notify('capture', 'The capture stopped', 'The capture is no longer running on the Mac');
  }

  private toolGone(tool: AttachedTool, by: SocketHello | null) {
    this.frames.clear();
    // (A heartbeat is the tool's that sent it: the next tool's first is waited for.)
    this.beat = null;
    this.stall = null;
    // (A tool that took its place is shown as it is attached.)
    if (!by) {
      this.parts.terminal?.shown(null);
      this.tellMac();
    }
    for (const [id, timer] of this.inHand) {
      clearTimeout(timer);
      this.giveUp(id, 'The capture went away before it answered');
    }
    this.inHand.clear();
    this.startsByHand.clear();
    // (With the capture gone there is nobody to ask them back of: the game has what it has.)
    this.presetsOfStart.clear();
    for (const answer of [...this.asked.values()]) answer({ done: false, message: 'The capture went away before it answered' });
    if (this.left) return;
    // (A capture this agent started may be on its way back: its end says when it is not.)
    if (tool.mode === 'capture' && !by) this.queue.gone(!this.ours);
    this.log.say('tool', `${sentence(toolNames[tool.mode])} is no longer connected` + (by ? `: ${toolNames[by.mode]} has taken its place` : ''));
    if (by) return;
    if (tool.mode === 'capture') {
      // ./capture may start it again after a crash; if it does not, its exit says so below.
      if (!this.capture) {
        this.setCapture('none');
        // A capture started by hand has no exit for the agent to see: its going is the news, once it has stayed
        // gone for as long as `./capture` may take to start its tool again.
        if (this.adoptedGone) clearTimeout(this.adoptedGone);
        this.adoptedGone = setTimeout(() => this.adoptedOver(), this.parts.adoptedGoneMs ?? minute);
      }
      if (this.status) this.status = { ...this.status, state: 'stopped' };
      this.statusSaid = null;
      void this.local.update(branch.status, { state: 'stopped', updatedAt: this.local.stamp });
      void this.store.update(branch.status, { state: 'stopped', updatedAt: this.store.stamp });
      this.tellWidget(true);
      void this.refreshHistory();
      // The Mac app's dashboard, or a phone at the graphs, is still looking: the past runs are
      // theirs to open again (a capture the agent started is waited for: its exit does this).
      this.settleViewer();
    } else if (this.captureState === 'viewer') {
      this.setCapture('none');
    }
  }

  // MARK: - A viewer of past runs, and a capture

  private stopViewer() {
    if (this.viewerIdle) clearTimeout(this.viewerIdle);
    this.viewerIdle = null;
    const viewer = this.viewer;
    this.viewer = null;
    viewer?.stop();
  }

  /// A viewer of past runs, for a phone that asks for a graph while no capture runs. It reads the
  /// runs' folders and taps nothing. One that ends by itself is tried again half a minute later.
  private startViewer() {
    if (this.tool || this.viewer || this.coming || this.left || Date.now() < this.viewerNotBefore) return;
    const why = this.machine.noViewer();
    if (why) {
      this.viewerNotBefore = Date.now() + minute / 2;
      this.log.warn('viewer', `A graph was asked for, but ${afterColon(why)}`);
      return;
    }
    this.log.say('viewer', 'Starting a viewer of the past runs (it taps nothing)');
    const viewer = this.machine.startViewer();
    this.viewer = viewer;
    void viewer.ended.then((how) => {
      if (this.viewer !== viewer) return;
      this.viewer = null;
      this.viewerNotBefore = Date.now() + minute / 2;
      this.log.warn('viewer', sentences(`The viewer ended by itself: ${afterColon(endedBadly(how, 'It') ?? 'it gave no reason')}`, 'Trying again in half a minute, if a graph is still asked for'));
      setTimeout(() => this.settleViewer(), minute / 2 + 100).unref();
    });
  }

  /// The viewer is let go a few minutes after the last phone has left.
  private settleViewer() {
    if (this.viewerIdle) clearTimeout(this.viewerIdle);
    this.viewerIdle = null;
    if (this.left) return;
    // Asked for by a phone at the graphs, or by the Mac app's dashboard, open with no capture to show.
    if ((this.viewing && this.online > 0) || this.parts.terminal?.watched === true) return this.startViewer();
    if (!this.viewer) return;
    this.viewerIdle = setTimeout(() => {
      this.log.say('viewer', 'The viewer is let go: nobody has looked at the graphs for five minutes');
      this.stopViewer();
    }, 5 * minute);
  }

  private async startCapture(id: string, asked: StartAsked) {
    this.stopViewer();
    const preset = presetAsked(asked.upgrades, this.machine.presets());
    if (preset.missing) this.log.event('capture', `There is no upgrade preset named ${preset.missing}: the run buys by the card preset's own`, true);
    // Kept for when buying is switched on later, or the capture is started again after a crash.
    this.presetWanted = preset.name;
    this.restartWanted = null;
    this.switchedSince.clear();
    this.puttingBack = null;
    if (this.adoptedGone) clearTimeout(this.adoptedGone);
    this.adoptedGone = null;
    this.adopted = false;
    const args = captureArguments(this.parts.socketFile, { ...asked, upgrades: preset.name });
    // (In the controls' words. The arguments themselves are in the launch's own file: machine.ts `startCapture`.)
    this.log.event('capture', `Starting a capture: ${launchWords({ ...asked, upgrades: preset.name })}`);
    this.setCapture('starting', null);
    // The game is opened if it is not running; the tool waits for its window. (Not for the battle in
    // hand: that is there to be watched as it stands, and nothing is started. A tournament has no
    // tier, and until 2026-12-16 was left to wait for a window nobody opened.)
    if (asked.kind !== 'inHand') this.machine.openGame();
    this.captureStarts = 0;
    // The tool is built here and not by ./capture alone, which then finds nothing to do: a build can
    // take minutes, and the five a start is given were counted with it (on 2026-12-14 one was said to have
    // failed as it built, and two of 2026-12-17 came nine seconds short of that).
    const building = { id, since: Date.now() };
    this.setBuilding(building);
    const { why } = await this.machine.build();
    // (Called off by Stop capture, or the agent has left: that has been answered.)
    if (this.left || this.building !== building) return;
    const waited = Date.now() - building.since;
    this.setBuilding(null);
    if (why) this.log.warn('capture', sentences(`The capture did not build: ${why}`, 'Going on with the one already built, if there is one'));
    else if (waited >= 5000) this.log.say('capture', `The capture is built, after ${lasted(waited)}: starting it`);
    // One begun in a terminal meanwhile has the game.
    if (this.tool?.mode === 'capture') return this.finish(id, 'failed', 'Another capture was started while this one was being built: ask again, and it takes the start');
    // A battle is not ended long after it was asked for: whatever is on now was not what was looked at.
    if (asked.when === 'now' && asked.kind !== 'inHand' && waited > (this.parts.endsWithinMs ?? minute)) {
      const late = `The battle was not ended: the capture took ${lasted(waited)} to build, too long after it was asked for. It is ready now: ask again.`;
      this.setCapture('none', null);
      this.finish(id, 'failed', late);
      return this.settleViewer();
    }
    this.launch(args, id);
  }

  /// A start waits for the build, or no longer does: the screens say so, and since when.
  private setBuilding(building: { id: string; since: number } | null) {
    this.building = building;
    if (this.up && this.known) void this.store.update(branch.agent, { buildingSince: building?.since ?? null });
    this.tellMac();
  }

  /// Stop capture, with the capture still waiting for the build: it is not started.
  private callOff(id: string) {
    const { id: start } = this.building!;
    this.setBuilding(null);
    this.setCapture('none', null);
    this.finish(start, 'failed', 'The start was called off before the capture was built');
    this.finish(id, 'done', 'The capture was not started');
    this.settleViewer();
  }

  /// Starts ./capture with `args`, and takes its end. `id` is the command that asked for it (none
  /// for a start in place of a capture that stopped answering: `again` says so to the tool).
  private launch(args: string[], id: string | null, again?: { starts: number; reason: string }) {
    const began = Date.now();
    let capture: Child;
    try {
      // (With the presets this agent set for it a moment ago: the export the tool reads is from before them.)
      const set = this.presetsSet && Date.now() - this.presetsSet.at < 10 * minute ? this.presetsSet : null;
      capture = this.machine.startCapture(args, again, set);
    } catch (problem) {
      // (A full disk: its log could not be opened. The capture was left "starting" until another was.)
      const why = `The capture could not be started: ${afterColon(problem instanceof Error ? problem.message : String(problem))}`;
      this.log.event('capture', why, true);
      this.setCapture('none', stoppedWords(why));
      if (id !== null) this.finish(id, 'failed', why);
      return;
    }
    this.capture = capture;
    this.captureArgs = args;
    if (id !== null) {
      this.starting = {
        id,
        // The game's start and the main menu can take a while. (The build is over by now: startCapture.)
        timer: setTimeout(() => {
          if (this.starting?.id !== id) return;
          this.starting = null;
          this.finish(id, 'failed', 'The capture did not start within five minutes, and is still trying: check on the Mac that the game is open');
        }, 5 * minute),
      };
    }
    void capture.ended.then((how) => {
      if (this.capture === capture) this.capture = null;
      if (this.left) return;
      const why = this.stopping === capture ? null : endedBadly(how);
      this.log.event('capture', sentences(`The capture ended after ${lasted(Date.now() - began)}`, why), why !== null);
      this.setCapture('none', why === null ? null : stoppedWords(why));
      if (why) this.notify('capture', 'The capture stopped', sentences(why));
      // (An outage ends with the capture it was in: the next capture's is told afresh.)
      this.outage = null;
      if (id !== null && this.starting?.id === id) {
        clearTimeout(this.starting.timer);
        this.starting = null;
        this.finish(id, 'failed', why ?? 'The capture ended before it started a battle');
      }
      void this.refreshHistory();
      // With the capture gone the runs have no tool to show them: a viewer is started for whoever
      // is still looking (the Mac app's dashboard, a phone at the graphs). Not while the capture
      // is being started again: the next one is on its way.
      if (!this.restarting) {
        this.queue.gone(true);
        this.settleViewer();
      }
    });
  }

  // MARK: - A capture that has stopped answering

  /// Looks at the capture's heartbeat (every ten seconds): one that has stopped answering is said,
  /// once, and after five minutes of it a capture this agent started is stopped and started again.
  /// A capture started in a terminal is said and left: it is its player's to stop.
  private watchCapture() {
    const tool = this.tool;
    const times = this.parts.stallTimes ?? stallTimes;
    const now = Date.now(), away = now - this.watchedAt;
    this.watchedAt = now;
    if (this.left || this.restarting || !tool || tool.mode !== 'capture') return;
    // This agent has not looked for long enough to make a heartbeat old by itself: the Mac slept, and
    // the tool with it. The silence is counted from the wake. (Eight hours with the lid closed were
    // told to the phones as eight hours without an answer.)
    if (away >= times.silentMs - times.everyMs) {
      if (this.beat) this.beat = { ...this.beat, at: now };
      if (this.stall) this.stall.since += away;
      return;
    }
    const stalled = stallOf(this.beat, this.status?.state === 'capturing', now, times);
    if (!stalled) {
      if (this.stall) {
        this.log.event('capture', `The capture answers again, after ${lasted(now - this.stall.since)}`);
        this.notify('capture', 'The capture answers again', `It had stopped answering for ${lasted(now - this.stall.since)}`);
        this.stall = null;
      }
      return;
    }
    if (!this.stall) {
      this.stall = { since: now };
      const how = stalled.kind === 'silent' ? `Nothing has been heard from the capture for ${lasted(stalled.forMs)}` : `The capture has not moved for ${lasted(stalled.forMs)}`;
      const next = this.capture ? `It is stopped and started again if it stays so for ${lasted(times.restartMs)}` : 'It was started in a terminal: stop it there and start it again';
      this.log.event('capture', `The capture has stopped answering: ${afterColon(how)}`, true);
      this.notify('capture', 'The capture has stopped answering', sentences(how, next));
      return;
    }
    if (this.capture && now - this.stall.since >= times.restartMs) void this.restartCapture();
  }

  /// Stops the capture this agent started, which has stopped answering, and starts it again with
  /// what it was started with. The tool is told it is a start again: it carries on from the
  /// screen the game is on, and does not repeat what its options asked for once.
  private async restartCapture() {
    const capture = this.capture, args = this.captureArgs;
    if (!capture || !args || this.restarting) return;
    this.restarting = true;
    this.log.event('capture', 'The capture has not answered for too long: it is stopped, and started again', true);
    try {
      // Asked first, as from the phone; a tool that has hung does not hear, and is ended.
      if (!(await this.stopCapture((this.parts.stallTimes ?? stallTimes).stopMs))) {
        capture.kill?.();
        await Promise.race([capture.ended, new Promise((done) => setTimeout(done, 5_000))]);
      }
      this.stopping = null;
      this.stall = null;
      this.beat = null;
      if (this.left || this.capture !== null) return;
      this.stopViewer();
      this.captureStarts += 1;
      this.setCapture('starting', null);
      this.launch(args, null, { starts: this.captureStarts, reason: 'stalled' });
    } finally {
      this.restarting = false;
    }
  }

  // MARK: - Commands

  /// Says what has become of a command, where it came from (the phone, or the Mac app) and, when it
  /// is over, in the log.
  private finish(id: string, state: CommandState, message: string | null, from?: Origin) {
    const where = (this.origins.get(id) ?? from ?? 'phone') === 'mac' ? this.local : this.store;
    if (state === 'failed' && this.tournamentAsked?.id === id) this.tournamentAsked = null;
    if ((state === 'done' || state === 'failed') && this.queueStart === id) {
      this.queueStart = null;
      if (state === 'failed') this.queue.notStarted(message ?? 'The capture could not be started');
    }
    if (state === 'done' || state === 'failed') {
      const command = this.taken.get(id);
      this.taken.delete(id);
      if (command) this.log.event('command', sentences(`${command.words}: ${state} in ${lasted(Date.now() - command.at)}`, message), state === 'failed');
      if (command?.what === 'setSpeed') this.speedWas(id, state === 'done');
    }
    void where.update(`${branch.commands}/${id}`, { state, message, updatedAt: where.stamp });
  }

  /// A game speed asked for was set, or was not: the widget that asked waits to hear. (The tool
  /// answers a moment before its status has the new speed, and the two go together.)
  private speedWas(id: string, done: boolean) {
    this.speedAsked = { id, done };
    setTimeout(() => { if (!this.left) this.tellWidget(true); }, done ? 1500 : 0).unref();
  }

  private async take(id: string, command: Command | null, from: Origin = 'phone') {
    if (!command || this.left) return;
    this.origins.set(id, from);
    for (const old of [...this.origins.keys()].slice(0, Math.max(0, this.origins.size - 500))) this.origins.delete(old);
    if (command.state === 'accepted' || command.state === 'running') {
      // Taken by an agent that is gone: nobody is left to say how it went.
      if (!this.taken.has(id)) this.finish(id, 'failed', 'The agent on the Mac was started again before this was done');
      return;
    }
    if (command.state !== 'pending') return;
    // (In words, since 2026-12-24: until then its name and its arguments as they were sent.)
    const words = commandWords(command.type, command.args);
    const said = `${words}, from ${senderWords(from, command.device)}`;
    const why = from === 'phone' && command.device === macDevice ? 'A phone may not send commands as the Mac app'
      : refusal(command, from === 'mac' ? this.local.serverNow() : this.store.serverNow());
    if (why) {
      this.log.event('command', sentences(`${said}: refused`, why), true);
      if (command.type === 'setSpeed') this.speedWas(id, false);
      return this.finish(id, 'failed', why);
    }
    this.log.event('command', said);
    this.taken.set(id, { what: command.type, words, at: Date.now() });
    this.finish(id, 'accepted', null);
    const fail = (message: string) => this.finish(id, 'failed', message);
    const tool = this.tool?.mode === 'capture' ? this.tool : null;
    const args = command.args ?? {};

    switch (command.type) {
      case 'setPhoneLink': {
        if (from !== 'mac') return fail('The phone link is turned on and off in the Mac app');
        if (!this.parts.phoneLink) return fail('This agent has no phone link');
        const on = args.on === true;
        this.finish(id, 'running', on ? 'Signing in and reaching the database' : 'Turning the phone link off');
        const problem = await this.parts.phoneLink.set(on);
        this.tellMac();
        return this.finish(id, problem ? 'failed' : 'done', problem ?? (on ? 'The phone link is on' : 'The phone link is off'));
      }
      case 'refreshHistory': {
        const problem = await this.refreshHistory(true);
        return this.finish(id, problem ? 'failed' : 'done', problem);
      }
      case 'start':
      case 'startRun':
      case 'startMonitor': {
        const asked = startAsked(command.type, args, tool !== null);
        if (typeof asked === 'string') return fail(asked);
        // (Off while battles are queued, whatever the start says: queue.ts.)
        if (this.queue.first) asked.autoRestart = false;
        if (asked.kind === 'tournament') this.tournamentAsked = { id, at: Date.now() };
        const presets = asked.kind === 'inHand' ? [] : presetsFirst(args);
        if (tool) {
          // Its presets first: with a battle in hand they are taken before the next, which this one is.
          if (presets.length > 0) {
            this.finish(id, 'running', 'Setting the presets it is played with');
            const set = await this.setInTool(presets);
            if (set.why) return fail(set.why);
            if (this.tool !== tool) return fail('Nothing was started: the capture went away after the presets were set');
            this.presetsOfStart.set(id, set.back);
          }
          this.startsByHand.set(id, asked.kind);
          // The run in hand takes it: the battle asked for comes after the battle in hand, or ends
          // it first ('now'). Its preset goes with it, and the tool keeps it for that battle. (Until 2026-12-27 it
          // was sent on its own, at once: the battle in hand was bought by the next battle's list from there on.)
          let upgrades: string | undefined;
          if (args.upgrades !== undefined) {
            const preset = presetAsked(args.upgrades, this.machine.presets());
            if (!preset.missing) {
              upgrades = preset.name ?? 'auto';
              // (Kept as one chosen on its own is: ./capture starts the tool again with the first start's.)
              if (this.ours) this.presetWanted = upgrades;
            }
          }
          const { kind, tier, when, autoRestart, speed, dissonant, endWave, ticketGems } = asked;
          // (The battle in hand, recorded as it stands, is the one the preset is for: it is told at once.)
          if (kind === 'inHand' && upgrades !== undefined) this.sendPreset(tool, upgrades);
          // What Start shows of gems, Demon Mode and buying goes with the start, and is switched here, now that the
          // presets are set and nothing of this agent's stands in the start's way. (Until 2026-12-27 the app sent
          // each as a command of its own before the start: refused for a preset, the start left the capture in hand
          // switched for a battle that never came; and a capture with no status yet was sent none.)
          const switched = args.withSwitches === true && kind !== 'inHand';
          if (switched) {
            for (const what of ['gems', 'demon', 'upgrades'] as const) {
              const on = !asked.without.includes(what);
              this.noteSwitched('setCollect', { what, on });
              tool.send({ type: 'cmd', name: 'setCollect', args: { what, on } });
            }
          }
          // (Said with no id: it is the start's, which is what is answered.)
          const collect = asked.collect ?? (switched ? 'auto' : undefined);
          if (collect) {
            this.noteSwitched('setCollection', { name: collect });
            tool.send({ type: 'cmd', name: 'setCollection', args: { name: collect } });
          }
          return this.toTool(tool, id, 'start', {
            kind, when, on: autoRestart, ...(tier !== null ? { tier } : {}), ...(speed !== null ? { speed } : {}), ...(dissonant ? { dissonant } : {}), ...(endWave ? { endWave } : {}),
            ...(ticketGems ? { ticketGems } : {}), ...(upgrades !== undefined && kind !== 'inHand' ? { upgrades } : {}),
          });
        }
        if (this.capture || this.starting || this.building) return fail('A capture is already starting: wait for it to reach the game');
        // The one-shot card switch is tapping the game: two of the tool at once would tap it both.
        if (this.switching || this.readying) return fail(`The ${this.switching ?? 'card'} preset is being switched: wait for it, then start`);
        if (presets.length > 0 && !(await this.setInGame(id, presets))) return;
        this.finish(id, 'running', asked.kind === 'inHand' ? 'Getting the capture ready to record the current battle: no battle is started' : 'Getting the capture ready, then starting it');
        return void this.startCapture(id, asked);
      }
      case 'saveSetup': {
        const setup = setupAsked(args.setup);
        if (typeof setup === 'string') return fail(setup);
        if (setup.name === '') return fail('Not saved: a setup needs a name');
        const at = this.setups.findIndex((each) => each.id === setup.id);
        if (at < 0 && this.setups.length >= mostSetups) return fail(`Not saved: ${mostSetups} setups are kept at the most, so delete one first`);
        this.setups = at < 0 ? [...this.setups, setup] : this.setups.map((each, index) => (index === at ? setup : each));
        this.plansChanged();
        return this.finish(id, 'done', null);
      }
      case 'removeSetup':
        this.setups = this.setups.filter((each) => each.id !== args.id);
        this.plansChanged();
        return this.finish(id, 'done', null);
      case 'queueAdd':
      case 'queueEdit': {
        const setup = setupAsked(args.setup);
        if (typeof setup === 'string') return fail(setup);
        const entry = { id: setup.id, start: setup.start };
        const said = await (command.type === 'queueAdd' ? this.queue.add(entry, args.to) : this.queue.edit(entry));
        return this.finish(id, said.done ? 'done' : 'failed', said.done ? null : said.message);
      }
      case 'queueMove':
      case 'queueRemove': {
        if (typeof args.id !== 'string') return fail('No battle of the queue was named');
        const said = await (command.type === 'queueMove' ? this.queue.move(args.id, args.to ?? 0) : this.queue.remove(args.id));
        return this.finish(id, said.done ? 'done' : 'failed', said.message || null);
      }
      case 'queueGo': {
        if (tool) {
          const said = await this.queue.go();
          return this.finish(id, said.done ? 'done' : 'failed', said.message);
        }
        const entry = this.queue.first;
        if (!entry) return fail('The queue is empty');
        if (this.coming || this.starting) return fail('A capture is already starting: wait for it to reach the game');
        if (this.switching) return fail(`The ${this.switching} preset is being switched: wait for it`);
        const asked = startAsked('start', { ...entry.start, when: 'next', on: false });
        if (typeof asked === 'string') return fail(asked);
        if (asked.kind === 'tournament') this.tournamentAsked = { id, at: Date.now() };
        this.queueStart = id;
        this.queue.startedWith(entry);
        const presets = presetsFirst(entry.start);
        if (presets.length > 0 && !(await this.setInGame(id, presets))) return;
        this.finish(id, 'running', 'Getting the capture ready, then starting it');
        return void this.startCapture(id, asked);
      }
      case 'setGoal': {
        const goal = args.goal ? goalAsked(args.goal, Date.now()) : null;
        if (typeof goal === 'string') return fail(goal);
        this.goal = goal;
        this.plansChanged();
        return this.finish(id, 'done', null);
      }
      case 'setAlerts': {
        const alerts = alertsAsked(args.alerts);
        if (!alerts) return fail('Not changed: those are not alerts the agent knows');
        this.alerts = alerts;
        this.plansChanged();
        return this.finish(id, 'done', null);
      }
      case 'setAutoRestart':
        if (args.on === true && this.queue.first) return fail('Battles are queued: Auto-restart stays off until the queue is empty');
        break;
      case 'setUpgradePreset':
        if (this.coming && typeof args.name === 'string') this.presetWanted = args.name;
        if (!tool && this.coming) return this.finish(id, 'done', `The capture is starting: it buys by the upgrade preset ${args.name} from its first battle`);
        break;
      case 'setCardPreset':
        // The game's card preset can be changed with no capture: the tool is run once to switch
        // it from the main menu, and says how it went.
        if (!tool && !this.coming) return this.switchPreset('card', id, args.name);
        break;
      case 'setWorkshopPreset':
        // So can the Workshop's (since 2026-12-17), with no battle in hand.
        if (!tool && !this.coming) return this.switchPreset('Workshop', id, args.name);
        break;
      case 'stopTool':
        if (!tool && this.building) return this.callOff(id);
        if (!tool && this.readying) return this.callOffReadying(id);
        break;
      default:
        break;
    }

    // Everything else is the running capture's to do.
    if (!tool) return fail(this.coming ? 'The capture is still starting: try again when it has reached the game' : 'No capture is running on the Mac');
    this.toTool(tool, id, toolCommandName(command.type), command.args);
  }

  /// A question of this agent's own to the capture in hand, and its answer.
  private askTool(name: string, args: CommandArgs): Promise<Said> {
    const tool = this.tool;
    if (tool?.mode !== 'capture') return Promise.resolve({ done: false, message: 'No capture is running on the Mac' });
    const wait = this.parts.toolWaitMs ?? 3 * minute, id = `agent-${++this.askedCount}`;
    return new Promise((done) => {
      const timer = setTimeout(() => answer({ done: false, message: notAnswered }), wait);
      const answer = (said: Said) => { clearTimeout(timer); this.asked.delete(id); done(said); };
      this.asked.set(id, answer);
      tool.send({ type: 'cmd', name, id, notAfter: Date.now() + wait, args });
    });
  }

  /// The presets a start is played with, asked of the capture in hand; or what is said of one that was refused.
  /// The ones set before it are then asked back.
  /// `back` is what puts them as they were, for a start that is then refused (`presetsBack`).
  private async setInTool(presets: PresetFirst[]): Promise<{ why: string | null; back: PresetFirst[] }> {
    // (What stood for the next battle: one the queue had asked for, else the one in use.)
    const before = { card: this.status?.cardPresetNext ?? this.status?.cardPreset, Workshop: this.status?.workshopPresetNext ?? this.status?.workshopPreset };
    const back: PresetFirst[] = [];
    for (const preset of presets) {
      const said = await this.askTool(presetCommand(preset.what), { name: preset.name });
      if (said.done) {
        const was = before[preset.what];
        if (was && was !== preset.name) back.push({ what: preset.what, name: was });
        continue;
      }
      await this.presetsBack(back);
      return { why: notSet(preset, said), back: [] };
    }
    return { why: null, back };
  }

  /// Asks the capture for the presets that stood before a start that did not come about.
  private async presetsBack(back: PresetFirst[]) {
    for (const each of back) await this.askTool(presetCommand(each.what), { name: each.name });
  }

  /// A start by hand has its answer, or is given up: where it was not taken, its presets are asked back.
  private startAnswered(id: string, taken: boolean) {
    const back = this.presetsOfStart.get(id);
    this.presetsOfStart.delete(id);
    if (back && !taken) void this.presetsBack(back);
  }

  /// The same with no capture: the tool is run once for each at the game's main menu. False when one was
  /// refused, or the start was called off meanwhile: it has then been answered.
  private async setInGame(id: string, presets: PresetFirst[]): Promise<boolean> {
    const readying = { id };
    this.readying = readying;
    this.setCapture('starting', null);
    for (const preset of presets) {
      this.finish(id, 'running', `Setting the ${preset.what} preset ${preset.name} first`);
      const said = await this.switched(preset.what, preset.name);
      if (this.left || this.readying !== readying) return false;
      if (said.done) continue;
      this.readying = null;
      this.setCapture('none', null);
      this.finish(id, 'failed', notSet(preset, said));
      this.settleViewer();
      return false;
    }
    this.readying = null;
    if (this.tool?.mode !== 'capture') return true;
    // One begun in a terminal meanwhile has the game.
    this.finish(id, 'failed', 'Another capture was started while the presets were being set: ask again, and it takes the start');
    return false;
  }

  /// Stop capture, with the presets of a start still being set: it is not started.
  private callOffReadying(id: string) {
    const { id: start } = this.readying!;
    this.readying = null;
    this.setCapture('none', null);
    this.finish(start, 'failed', 'The start was called off before the capture was started');
    this.finish(id, 'done', 'The capture was not started');
    this.settleViewer();
  }

  /// A command for the tool, waited on for three minutes.
  /// Keeps what a command switches in the capture in hand, for a tool that ./capture starts again (`switchedSince`).
  private noteSwitched(name: string, args?: CommandArgs) {
    if (!this.ours || !args) return;
    if (name === 'setCollect' && typeof args.what === 'string' && typeof args.on === 'boolean') this.switchedSince.set(`collect ${args.what}`, { name, args: { what: args.what, on: args.on } });
    if (name === 'setCollection' && typeof args.name === 'string') this.switchedSince.set('collection', { name, args: { name: args.name } });
    if (name === 'setSpeed' && typeof args.speed === 'number') this.switchedSince.set('speed', { name, args: { speed: args.speed } });
    // (Asked for anew: the tool's own word is taken again from here.)
    if (name === 'setAutoRestart') this.puttingBack = null;
  }

  private toTool(tool: AttachedTool, id: string, name: string, args?: CommandArgs) {
    this.noteSwitched(name, args);
    const wait = this.parts.toolWaitMs ?? 3 * minute;
    // The tool is told how long the command stands (`notAfter`, by this Mac's clock, which is the
    // tool's too): past that it is given up here, and the tool must not then do it after all.
    tool.send({ type: 'cmd', name, id, notAfter: Date.now() + wait, ...(args ? { args } : {}) });
    this.inHand.set(
      id,
      setTimeout(() => {
        this.inHand.delete(id);
        this.giveUp(id, notAnswered);
      }, wait),
    );
  }

  /// A command sent to the tool is said to have failed, with no answer from it.
  private giveUp(id: string, why: string) {
    const command = this.taken.get(id);
    if (command) {
      this.givenUp.set(id, command);
      // (Kept for the last few only: a tool that never answers does not fill the agent up.)
      for (const old of [...this.givenUp.keys()].slice(0, Math.max(0, this.givenUp.size - 50))) this.givenUp.delete(old);
    }
    // (A start not answered in its time is not done after it, `notAfter`: its presets are not left behind either.)
    this.startAnswered(id, false);
    this.finish(id, 'failed', why);
  }

  /// A reply for a command no longer waited for. How it ended is said in its place; that it is
  /// under way is not (it would undo the "failed" the phone was told), nor is anything of a
  /// command the agent did not send.
  private lateReply(reply: SocketReply) {
    const command = this.givenUp.get(reply.id);
    if (!command || (reply.state !== 'done' && reply.state !== 'failed')) return;
    this.givenUp.delete(reply.id);
    const message = reply.message ?? null;
    this.log.event('command', sentences(`${command.words}: ${reply.state} after all, ${lasted(Date.now() - command.at)} after it was asked`, message), reply.state === 'failed');
    if (command.what === 'setSpeed') this.speedWas(reply.id, reply.state === 'done');
    const where = this.origins.get(reply.id) === 'mac' ? this.local : this.store;
    void where.update(`${branch.commands}/${reply.id}`, { state: reply.state, message, updatedAt: where.stamp });
  }

  /// With no capture: the tool is run once to switch the card preset at the game's main menu, or the
  /// Workshop preset on its page, and says how it went. One at a time: each taps the game.
  private async switchPreset(what: 'card' | 'Workshop', id: string, name: unknown) {
    const fail = (message: string) => this.finish(id, 'failed', message);
    if (typeof name !== 'string' || name.trim() === '') return fail('No preset was named');
    if (this.switching) return fail(`The ${this.switching} preset is being switched: wait for it`);
    this.finish(id, 'running', what === 'card' ? 'Switching the card preset at the game\'s main menu' : 'Switching the Workshop preset, with no battle on');
    const said = await this.switched(what, name.trim());
    this.finish(id, said.done ? 'done' : 'failed', said.message);
  }

  private async switched(what: 'card' | 'Workshop', name: string): Promise<Said> {
    this.switching = what;
    try {
      let news: Partial<Catalog>;
      let said: { done: boolean; message: string };
      if (what === 'card') {
        const cards = await this.machine.switchCards(name);
        news = filled({ cardPreset: cards.cardPreset, cardPresets: cards.presets.length >= 2 ? cards.presets : [] });
        said = cards;
      } else {
        const workshop = await this.machine.switchWorkshop(name);
        // (The page shows the presets that are unlocked: its list is the one to offer.)
        news = filled({ workshopPreset: workshop.workshopPreset, workshopPresets: workshop.presets.length >= 2 ? workshop.presets : [] });
        said = workshop;
      }
      // Kept for the capture that is started next (`launch`). The game writes its export every five minutes: a
      // capture started within that of a switch read the preset before it, bought the battle's first minutes by the
      // old card preset's list, and took the old Workshop's levels for the stats' own (until 2026-12-27).
      if (said.done) this.presetsSet = { ...(this.presetsSet && Date.now() - this.presetsSet.at < minute ? this.presetsSet : {}), ...(what === 'card' ? { cards: name } : { workshop: name }), at: Date.now() };
      if (Object.keys(news).length > 0) {
        this.exportTold = '';
        void this.local.update(branch.catalog, { ...news, updatedAt: this.local.stamp });
        void this.store.update(branch.catalog, { ...news, updatedAt: this.store.stamp });
      }
      return said;
    } finally {
      this.switching = null;
    }
  }

  /// Finished commands are kept a day, for the phone to show what became of them.
  private async sweepCommands() {
    for (const store of [this.local, this.store]) {
      const all = valueOf(await store.read(branch.commands)) as Record<string, Command> | null;
      const now = store.serverNow();
      for (const [id, command] of Object.entries(all ?? {})) {
        if (now - (command.updatedAt ?? command.createdAt ?? 0) > 24 * 60 * minute) void store.remove(`${branch.commands}/${id}`);
      }
    }
  }

  // MARK: - The phones, and what they are looking at

  private phonesAre(value: unknown) {
    if (this.left) return;
    const before = this.phones;
    const wasOnline = this.online;
    const now = Date.now();
    this.phones = new Map(Object.entries((value ?? {}) as Record<string, { online?: boolean; token?: string } | null>).map(([device, said]) => {
      const online = said?.online === true;
      const was = before.get(device);
      return [device, { online, token: typeof said?.token === 'string' && said.token ? said.token : null, since: was && was.online === online ? was.since : now }];
    }));
    for (const [device, phone] of this.phones) {
      const was = before.get(device);
      const named = sentence(phoneName(device));
      if (phone.online && !was?.online) this.log.event('phone', `${named} ${this.phonesHeard ? 'opened the app' : 'has the app open'}`);
      if (!phone.online && was?.online) this.log.event('phone', `${named} left the app after ${lasted(now - was.since)}`);
      if (phone.token && !was?.token && this.phonesHeard) this.log.event('phone', `${named} can be sent notifications`);
      if (phone.token && was?.token && phone.token !== was.token) this.log.event('phone', `${named} has a new address for its notifications`);
      if (!phone.token && was?.token) this.log.event('phone', `${named} can no longer be sent notifications`);
    }
    for (const device of before.keys()) if (!this.phones.has(device)) this.log.event('phone', `${sentence(phoneName(device))} signed out`);
    if (![...this.phones.values()].some((phone) => phone.token)) this.noPhoneToFail();
    if (!this.phonesHeard) {
      this.phonesHeard = true;
      const signed = [...this.phones.values()].filter((phone) => phone.token).length;
      this.log.say('phone', signed === 0 ? 'No phone has signed up for notifications yet' : `Notifications can be sent to ${signed} ${signed === 1 ? 'phone' : 'phones'}`);
    }
    if (this.online !== wasOnline) this.tellMac();
    if (this.online > 0 && wasOnline === 0) {
      // A phone has come: it is told everything again.
      this.frames.clear();
      this.tool?.send({ type: 'ready', v: dashboardProtocolVersion });
      this.settleScope();
    }
    this.settleViewer();
  }

  private viewsAre(value: unknown) {
    if (this.left) return;
    const all = (value ?? {}) as Record<string, { request?: ViewRequest } | null>;
    // The frames the agent writes are in there too: they are not news.
    const requests = Object.entries(all).flatMap(([device, said]) => (said?.request?.show ? [{ device, request: said.request }] : []));
    const key = JSON.stringify(requests);
    if (key === this.requestsSeen) return;
    this.requestsSeen = key;
    // The newest request is the one shown: the tool has one remote viewer.
    const newest = requests.reduce<typeof this.viewing>((most, each) => (!most || (each.request.updatedAt ?? 0) > (most.request.updatedAt ?? 0) ? each : most), null);
    const before = this.viewing;
    this.viewing = newest;
    if (newest) {
      const { device, request } = newest;
      if (before?.device !== device) {
        // Another phone, or the first: it is told everything again, the view it asks for included
        // (the tool does not send again what it has already sent, and nobody was there to get it).
        this.frames.clear();
        this.tool?.send({ type: 'ready', v: dashboardProtocolVersion });
        this.tool?.send({ type: 'show', show: request.show });
      } else if (JSON.stringify(before.request.show) !== JSON.stringify(request.show)) {
        this.tool?.send({ type: 'show', show: request.show });
      }
      this.looksAt(device, request);
      // A step to another battle or run is made once for each change of its count.
      if (stepIsNew(request, this.lastScopeSeq.get(device), this.store.serverNow())) this.step(device, request);
      this.lastScopeSeq.set(device, request.scopeSeq ?? 0);
    } else if (before) {
      this.lookedAt = '';
      this.log.event('phone', `${sentence(phoneName(before.device))} left the graphs`);
    }
    this.settleScope();
    this.settleViewer();
  }

  private looksAt(device: string, request: ViewRequest) {
    const name = this.viewNames.get(request.show.view);
    const at = `${device} ${request.show.view} ${request.show.capture}`;
    if (at === this.lookedAt) return;
    this.lookedAt = at;
    this.log.event('phone', `${sentence(phoneName(device))} is looking at ${name ? `the graph "${name}"` : 'the graphs'}`);
  }

  private step(device: string, request: ViewRequest) {
    const opens = request.scope === 'open' && request.run;
    this.log.event('phone', `${sentence(phoneName(device))} asks for ${opens ? `the run ${request.run}` : stepWords[request.scope!] ?? request.scope}`);
    // A run opened by its id (History's rows), or the dashboard's own steps.
    const message: ToTool = opens
      ? { type: 'cmd', name: 'openRun', args: { name: request.run! } }
      : { type: 'cmd', name: request.scope!, show: request.at ?? request.show };
    if (this.tool) this.tool.send(message);
    else this.stepWaiting = { message, at: Date.now() };
  }

  /// With nobody at the graphs any more but a phone still there, the tool goes back to the battle
  /// being captured: its frames are what the Live screen is drawn from. (A moment is waited: a
  /// phone taken up again says it is there before it says what it looks at.)
  private settleScope() {
    if (this.homeTimer) clearTimeout(this.homeTimer);
    this.homeTimer = null;
    if (this.left || this.viewing || this.online === 0 || this.scope === '' || this.tool?.mode !== 'capture') return;
    this.homeTimer = setTimeout(() => {
      if (!this.viewing && this.tool?.mode === 'capture') this.tool.send({ type: 'cmd', name: 'home' });
    }, 1500);
  }
}
