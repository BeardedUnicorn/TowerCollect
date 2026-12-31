// What the phone, the Mac agent and the capture tool say to one another.
//
// Three hops:
//   app  <-> Firebase Realtime Database  <-> agent (remote/agent)  <-> towercollect (a Unix socket)
//
// The database holds each account's data under /users/{uid}, which only that account may read;
// /owner (the uid of the account that may let others in) and /invites (those it has). In what
// follows "tc/" stands for an account's own place. The shapes of the dashboard's frames (Dash*) are the Swift tool's own
// (Sources/towercollect/DashboardProtocol.swift): the app draws the same frames the terminal
// dashboard does. In the database a frame is kept as its line of JSON (a string), because the
// database drops empty lists and would change a frame's shape.

import type { Account } from './account.ts';
import type { AlertChoices, PlansSaid, StartSetup } from './plans.ts';

/// 2: the agent's own screen is a viewer of its own (`viewer: 'terminal'`, `SocketTerminal`).
export const remoteProtocolVersion = 2;
/// The dashboard protocol the frames are of (`dashboardProtocolVersion` in Swift).
export const dashboardProtocolVersion = 3;

// MARK: - The database

/// The parts of an account's data, by their names under its own place (`accountRoot`).
export const branch = {
  agent: 'agent',
  status: 'status',
  /// The dashboard's hello, status and panels frames, each a JSON string.
  dash: 'dash',
  events: 'events',
  history: 'history',
  catalog: 'catalog',
  commands: 'commands',
  devices: 'devices',
  /// A WidgetSummary: the figures the phone's home-screen widgets and the History totals show.
  widget: 'widget',
  /// views/{device}/request (a ViewRequest, from the app) and views/{device}/frame (JSON strings).
  views: 'views',
  /// Messages for the account's phones (an OutboxNote), which the Cloud Function sends and takes away.
  outbox: 'outbox',
} as const;

/// Where an account's data is kept: only that account may read or write it.
export const accountRoot = (uid: string) => `users/${uid}`;

/// The uid of the account that may let others in, and the addresses it has let in.
export const ownerPath = 'owner';
export const invitesPath = 'invites';

/// An address as the database keeps it: the rules make the same of the one an account signed in
/// with (remote/firebase/database.rules.json). Null for one that cannot be a key.
export function inviteKey(email: string): string | null {
  const key = email.trim().toLowerCase().replace(/\./g, ',');
  return /^[^\s@]+@[^\s@]+$/.test(key) && !/[#$/[\]\x00-\x1f]/.test(key) ? key : null;
}

/// The longest each of a note's texts may be (remote/firebase/database.rules.json holds the same).
/// FCM takes 4096 bytes of data at most, keys and values together: the three at their longest
/// are 3915 bytes of ASCII. (The agent's own words are ASCII but for a rare one; a widget's JSON
/// is under 1200 characters at its largest.)
export const outboxLimits = { title: 100, body: 600, widget: 3200 } as const;

/// {account}/outbox/{pushId}: a message for every phone of the account. `widget` is a
/// WidgetSummary as JSON; with a title it is an alert as well.
export interface OutboxNote {
  at: unknown;
  priority: 'high' | 'normal';
  widget: string;
  title?: string;
  body?: string;
}

export type CaptureState = 'none' | 'starting' | 'running' | 'stopping' | 'viewer';

/// tc/agent: the agent on the Mac, and whether a capture is under it.
export interface AgentState {
  online: boolean;
  /// Milliseconds since 1970, by the server's clock.
  lastSeen: number;
  host: string;
  version: number;
  capture: CaptureState;
  /// Why the last capture ended, when it did not end by being asked to.
  lastExit?: string | null;
  /// Which Mac this is, by an id of its own: an account has one Mac at a time.
  machine?: string;
  /// Since when (by the server's clock) the push messages the agent leaves have not reached the
  /// phones; null or absent while they do.
  pushFailingSince?: number | null;
  /// 'lost' is written by the database itself when this Mac's line drops: the Mac slept, its battery
  /// ran out, or the network went. The Cloud Function `macgone` tells the phones of it when a capture
  /// was running. Absent while the line is up.
  away?: 'lost' | null;
  /// The agent was stopped, or its phone link turned off: its line drops after that, and is no news.
  quit?: boolean | null;
  /// What the Mac runs on (absent where it could not be read, and from an older agent).
  power?: MacPower | null;
  /// Since when the tool is being built for a capture that was asked for and waits for it; null or
  /// absent otherwise. `capture` is 'starting' meanwhile.
  buildingSince?: number | null;
  /// Since when no battle has been on in the game on this Mac, once that has been told (idle.ts);
  /// null or absent otherwise.
  idleSince?: number | null;
  /// The saved setups, the queue, the goal and the alerts wanted (plans.ts; since 2026-12-21).
  plans?: PlansSaid | null;
  /// The agent keeps such things, though there may be none yet: an empty branch is not kept by the database.
  plansKept?: boolean;
}

/// What the Mac runs on: its battery or the mains, and the battery's charge in hundredths (null in
/// a Mac with none).
export interface MacPower { onBattery: boolean; charge: number | null }

export type RunState = 'starting' | 'capturing' | 'paused' | 'stopping' | 'stopped';

/// tc/status: the run in hand in plain figures, for the Live screen and for what to notify of.
/// What the tool does not know is left out: Swift's encoder omits a field that is nil, so a
/// field typed `?: T | null` comes absent (undefined), never null, from the tool. Test such a
/// field with `== null` / `!= null`, never `=== null`; and the database refuses `undefined`.
export interface RemoteStatus {
  v: number;
  mode: 'capture' | 'replay' | 'browse';
  state: RunState;
  folder: string;
  /// Milliseconds since 1970.
  startedAt?: number | null;
  /// When the agent was last told (the tool does not say it).
  updatedAt: number;
  tier?: number | null;
  wave?: number | null;
  /// The battle of the run in hand (1 is the first).
  battle: number;
  cashText?: string | null;
  coinsText?: string | null;
  coinsPerHour?: number | null;
  wavesPerHour?: number | null;
  gameSpeed?: number | null;
  /// The fastest the battle in hand goes, once the game has said (since 2026-12-27): with the speed perk it is no
  /// half (x6.1), and the steppers end at it. Absent while it is not known, and from a tool before that.
  gameSpeedTop?: number | null;
  autoRestart: boolean;
  cardPreset?: string | null;
  /// A card preset asked for during a battle: taken at the main menu before the next battle.
  cardPresetNext?: string | null;
  /// The Workshop preset in use, and one asked for during a battle, taken as the card preset is
  /// (since 2026-12-17; absent from an older tool).
  workshopPreset?: string | null;
  workshopPresetNext?: string | null;
  /// A battle asked for waits in the tool for the battle in hand to end (since 2026-12-28): true while one does,
  /// absent otherwise and from a tool before that. The queue hands nothing over in the place of one it did not give.
  startNext?: boolean | null;
  /// The tab the Dissonant run in hand goes without ("Utility"; "on" when not known), or null for a usual battle.
  dissonant?: string | null;
  /// The wave that run is ended at (since 2026-12-30), or absent where it goes on until the tower falls.
  endWave?: number | null;
  upgradePreset?: string | null;
  /// Why that upgrade preset, or none, in the tool's words ("the card preset in use is Farm"), and how the
  /// perks of a preset were last set at the main menu (since 2026-12-25; absent from an older tool, and
  /// `perksSet` until the tool has set any).
  upgradePresetWhy?: string | null;
  perksSet?: PerksSet | null;
  gemsGained?: number | null;
  /// The coins the battle in hand has earned so far, as the game writes them ("544.82M") and as a number.
  coinsEarnedText?: string | null;
  coinsEarned?: number | null;
  /// The cells the battle in hand has earned so far.
  cellsEarned?: number | null;
  tournament: boolean;
  /// In a tournament battle: its league ("Gold"), the wave the heat next steps up at, how many
  /// conditions the heat has and their last change, and the rank once the end box gives it.
  league?: string | null;
  heatNextWave?: number | null;
  heatConditions?: number | null;
  heatChange?: string | null;
  rank?: number | null;
  /// How much the battle in hand is filmed: every wave ('full') or a film every so many waves and what
  /// the run decides by ('lean'), and why (auto chooses by the battles already recorded of its kind).
  collect?: 'full' | 'lean' | null;
  collectWhy?: string | null;
  /// What was asked: 'full' (Every wave on), 'lean', or 'auto'. The Every wave switch shows this, not
  /// what auto chose: shown by the mode, it stood on once auto chose full, and turning it off did nothing.
  collectAsked?: 'auto' | 'full' | 'lean' | null;
  recogniserFailing: boolean;
  relaunches: number;
  /// 0, or 1 and 2 as the capture goes longer without a new wave.
  quiet: number;
  /// Whether the tool drives the game (false under --no-stats, a replay or a browse).
  driving: boolean;
  /// Whether the run takes gems, taps Demon Mode after Second Wind, and buys upgrades. Absent
  /// from a tool too old to say, which cannot be told to change them either.
  gems?: boolean;
  demon?: boolean;
  buying?: boolean;
}

/// tc/devices/{device}: a phone with the app in front. The agent uploads the dashboard's frames
/// only while one is online. (`token` is its push token, when it has one.)
export interface Device {
  online: boolean;
  seenAt: number;
  token?: string | null;
}

/// tc/events/{pushId}
export interface RemoteEvent {
  at: number;
  kind: string;
  title: string;
  battle?: number | null;
  wave?: number | null;
  tier?: number | null;
  /// Why, where the agent acts on it: a `relaunched`'s "recognition" or "crash".
  reason?: string | null;
  /// How long, where it is of a stretch of time: the sleep a `slept` tells of.
  seconds?: number | null;
  /// What started a battle, for a `battleStarted`: "BATTLE", "RETRY", "Tournament", "Dissonant Run", or "seen" for
  /// one the capture only saw begin (since 2026-12-24; until then the agent read it out of the title).
  by?: string | null;
}

/// How the perks of an upgrade preset were last set: whose, whether all were as asked after, and why not.
/// `banSlots` and `rankSlots` (since 2026-12-27) are how many of the preset's bans and ranks the game has room for,
/// as the PERKS box showed: a preset may name more, for when a lab gives more. Absent for a list it leaves out.
export interface PerksSet { preset: string; done: boolean; why?: string | null; banSlots?: number | null; rankSlots?: number | null }
/// The perks an upgrade preset is played with: those never offered, and the order Auto Pick takes them in.
/// Either list may be absent (the database keeps no empty one).
export interface PresetPerks { preset: string; ban?: string[]; rank?: string[] }

/// tc/catalog. Only what is known is written, and the database keeps no null and no empty list:
/// each may be absent.
export interface Catalog {
  cardPresets?: string[];
  cardPreset?: string | null;
  /// The Workshop presets with levels kept, and the one in use (since 2026-12-17).
  workshopPresets?: string[];
  workshopPreset?: string | null;
  upgradePresets?: string[];
  /// The perks of each upgrade preset that says any (since 2026-12-25). Absent where none does.
  upgradePresetPerks?: PresetPerks[] | null;
  /// What each kind of Dissonant run is bought for by and played with, by the tab it goes without
  /// (upgrade-presets.json). Absent where no preset is for one.
  dissonantPresets?: DissonantPresets | null;
  tier?: number | null;
  /// The account's tournaments, from the game's export.
  tournament?: TournamentStanding | null;
  /// Whether the tool can enter a tournament from the game's main menu yet.
  tournamentEntry?: boolean;
  /// The lab slots, what Dissonant runs have given and would give, and the labs worth most next.
  account?: Account | null;
  updatedAt: number;
}

/// A Dissonant run's own upgrade preset, and the cards the tool puts into a card preset of the game
/// for it (`in`), in the order they are wanted. A preset may have no cards: the game's are then left.
export interface DissonantPreset { upgrades: string; cards?: { in: string; equip: string[] } }
export type DissonantPresets = Partial<Record<Exclude<DissonantChoice, 'keep'>, DissonantPreset>>;

/// The account's tournaments, as the game's export says them.
export interface TournamentStanding {
  league?: string | null;
  highestLeague?: string | null;
  /// The tournament under way, when the export names one, and whether a run has been entered in it.
  number?: number | null;
  joined?: boolean | null;
  /// The last results, the newest last.
  results?: Array<{ number: number; date: string; league?: string | null; wave: number; rank: number }>;
}

/// When the next tournament opens: every Wednesday and Saturday at 00:00 UTC (TheTowerSDK's oracle, the wiki).
export function nextTournamentOpening(now: number): number {
  const day = 86_400_000;
  const midnight = Math.floor(now / day) * day;
  for (let ahead = 1; ahead <= 7; ahead += 1) {
    const at = midnight + ahead * day;
    const weekday = new Date(at).getUTCDay();
    if (weekday === 3 || weekday === 6) return at;
  }
  return midnight + 7 * day;
}

/// Since when the tournament now open has been, if one opened in the last day (Wednesday or Saturday 00:00 UTC).
export function tournamentOpenSince(now: number): number | null {
  const day = 86_400_000;
  const midnight = Math.floor(now / day) * day;
  const weekday = new Date(midnight).getUTCDay();
  return weekday === 3 || weekday === 6 ? midnight : null;
}

// MARK: - Commands

export type CommandType =
  | 'pause'
  | 'resume'
  | 'stopTool'
  | 'endBattle'
  /// The wave the Dissonant run in hand is ended at (`endWave`; absent: none), since 2026-12-30.
  | 'setEndWave'
  | 'setSpeed'
  | 'setAutoRestart'
  | 'setUpgradePreset'
  | 'setCardPreset'
  /// The game's Workshop preset, only with no battle in hand: asked for during one, it is taken at
  /// the main menu before the next battle the tool starts (since 2026-12-17).
  | 'setWorkshopPreset'
  /// Switches something the run does in the game off or on (what --no-gems, --no-demon and
  /// --no-upgrades say at the start), while it runs.
  | 'setCollect'
  /// Starts a run (or asks the run in hand for its next battle): one command for every kind of
  /// start, `kind` saying which. `startRun` and `startMonitor` are its older names, still taken.
  | 'start'
  | 'startRun'
  /// With no capture running: start one that records the battle in hand, starting and ending none.
  | 'startMonitor'
  | 'refreshHistory'
  /// From the Mac app alone: turns the phone link (the database, the phones' commands, the alerts) on or off.
  | 'setPhoneLink'
  /// How much the run in hand films (`name`: 'auto', 'full' for every wave, or 'lean').
  | 'setCollection'
  /// What the agent keeps for the runs to come (plans.ts; since 2026-12-21): a setup saved (`setup`, over the
  /// one of its id) or taken away (`id`); a battle put at the end of the queue (`setup`) or at a place in it (`to`,
  /// since 2026-12-23), put in place of the one of its id (`queueEdit`, since 2026-12-23), moved to a place in it
  /// (`id`, `to`) or taken out (`id`); the queue gone on with after it stood still; the goal set, or taken away
  /// with none given; and the alerts wanted.
  | 'saveSetup'
  | 'removeSetup'
  | 'queueAdd'
  | 'queueEdit'
  | 'queueMove'
  | 'queueRemove'
  | 'queueGo'
  | 'setGoal'
  | 'setAlerts';


/// The most gems that may be allowed for a tournament ticket (`ticketGems`). The app's stepper
/// stops here, the agent refuses a start that asks for more, and so does the tool (`maxTicketGems`
/// in Tournament.swift): a limit asked for by mistake, or by a client that checks nothing, stops here.
export const maxTicketGems = 200;
export interface CommandArgs {
  /// setSpeed, startRun
  speed?: number;
  /// setAutoRestart, setCollect, startRun, setPhoneLink
  on?: boolean;
  /// setCollect: what is switched.
  what?: Collect;
  /// startRun, startMonitor: what the run is started without.
  without?: Collect[];
  /// start, to a capture in hand: `without` and `collect` are all of how the battle is to be recorded (nothing
  /// left out, and "auto", where they are absent: the database keeps no empty list), and the capture is switched to
  /// them by the agent once the start's presets are set (since 2026-12-27). Absent: its switches are left as they are.
  withSwitches?: boolean;
  /// start, startRun, startMonitor: the upgrade preset the run buys by. Absent or "auto": the card preset's own.
  /// (Since 2026-12-27 the tool is told it with the start, and keeps it for the battle it is for: `RemoteArgs.upgrades`.)
  upgrades?: string;
  /// setUpgradePreset ("auto" follows the card preset), setCardPreset, setWorkshopPreset
  name?: string;
  /// startRun
  tier?: number;
  /// startRun: a Dissonant run, with the upgrade tab to disable, or 'keep' for the one the game
  /// last had. Absent: a usual battle.
  dissonant?: DissonantChoice;
  /// start of a Dissonant run, setEndWave: the wave it is ended at, as if the tower had fallen there. Absent: none.
  endWave?: number;
  /// start: the battle asked for (`StartKind`).
  kind?: StartKind;
  /// start: with a battle in hand, whether the battle asked for comes after it ends ('next', the
  /// default) or it is ended first ('now'; never a tournament's).
  when?: StartWhen;
  /// start a tournament: with no free ticket, the most gems one may be bought for (0 or absent: the free ticket only).
  ticketGems?: number;
  /// start: how much the run films ('auto' when absent; 'full' is every wave).
  collect?: CollectAsked;
  /// start: the card preset and the Workshop preset to set in the game first. Refused either, nothing is started.
  cards?: string;
  workshop?: string;
  /// saveSetup, queueAdd, queueEdit
  setup?: StartSetup;
  /// removeSetup, queueMove, queueRemove; and queueMove's and queueAdd's place, from 0 (absent from queueAdd: the end).
  id?: string;
  to?: number;
  /// setGoal (absent: none), setAlerts
  goal?: { name: string; coins: number };
  alerts?: AlertChoices;
}

/// How much a run films: chosen by what is already recorded ('auto'), every wave ('full'), or lean.
export type CollectAsked = 'auto' | 'full' | 'lean';

/// What a start asks for: a battle on a tier, a Dissonant run on a tier, or the battle the game is
/// already in, recorded as it stands, starting and ending none ('inHand': what monitoring was).
export type StartKind = 'battle' | 'dissonant' | 'tournament' | 'inHand';
export const startKinds: StartKind[] = ['battle', 'dissonant', 'tournament', 'inHand'];
export type StartWhen = 'next' | 'now';

/// What a run does in the game besides reading it, each of which can be left out: taking the
/// ad gem and floating gems, tapping Demon Mode after Second Wind, buying upgrades.
export type Collect = 'gems' | 'demon' | 'upgrades';
export const collects: Collect[] = ['gems', 'demon', 'upgrades'];

/// The tab a Dissonant run goes without ('weapons' is Ultimate Weapons), or the game's own last choice.
export type DissonantChoice = 'keep' | 'attack' | 'defense' | 'utility' | 'weapons';
export const dissonantChoices: DissonantChoice[] = ['keep', 'attack', 'defense', 'utility', 'weapons'];

/// The waves a Dissonant run may be asked to end at (`endWaves` in EndWave.swift).
export const lowestEndWave = 2, highestEndWave = 99_999;
/// Where a Dissonant run's boost stops growing: a run gains nothing by going on past it.
export const dissonantTopWave = 5000;

export type CommandState = 'pending' | 'accepted' | 'running' | 'done' | 'failed';

/// tc/commands/{pushId}. The app writes it as 'pending' with createdAt the server's time; the
/// agent alone changes it afterwards. A command older than `commandMaxAgeMs` when the agent
/// first sees it is failed without being acted on: a tap must never fire long after it was asked.
export interface Command {
  type: CommandType;
  args?: CommandArgs;
  /// When the database got it, by the database's clock. A command sent while the phone was cut
  /// off is kept on the phone and written when it is back: this is then much later than the tap.
  createdAt: number;
  /// When it was tapped, by the phone's clock set to the database's. A command that does not say
  /// is refused, by the database's rules and by the agent (an app older than 2026-12-14 leaves it
  /// out when it has not heard the database's clock: that app's command is then not done).
  askedAt?: number;
  state: CommandState;
  message?: string | null;
  updatedAt?: number;
  device?: string;
}

export const commandMaxAgeMs = 60_000;

/// The commands that click in the game (and so need a capture that drives it).
export const tappingCommands: CommandType[] = ['pause', 'resume', 'endBattle', 'setSpeed', 'setCardPreset', 'setWorkshopPreset', 'start', 'startRun'];

// MARK: - History

/// One battle (Swift's `BattleSummary`). Dates (`began`, `lastAt`) are milliseconds since 1970.
export interface BattleSummary {
  id: number;
  tier: number;
  firstWave: number;
  lastWave: number;
  rows: number;
  skipped: number;
  began: number;
  lastAt: number;
  enemies?: string | null;
  coins?: string | null;
  /// `coins` and `cells` as numbers (the tool reads the game's notation; nothing else does).
  coinsValue?: number | null;
  cellsValue?: number | null;
  /// The wave the battle ended at (a wave number, not a date); absent while it goes on.
  endedAt?: number | null;
  endedBy?: string | null;
  /// A tournament battle (absent for any other), its league and its rank.
  tournament?: boolean | null;
  league?: string | null;
  rank?: number | null;
  /// A Dissonant run (absent for any other): the upgrade tab it goes without ("Utility"), as the
  /// game's export said it in the battle.
  dissonant?: string | null;
  gems: number;
  upgradeLevels: number;
  upgradeCost: number;
  cells?: string | null;
  coinsPerHourGame?: string | null;
  cellsPerHourGame?: string | null;
  gameTime?: string | null;
  realTime?: string | null;
  /// The stretches of it with nothing recorded, each its start and its end. Absent when there is
  /// none, and from a tool too old to say.
  gaps?: Array<[number, number]> | null;
  /// The card preset it was played with ("Farm"), where the game's export or the tool said.
  cardPreset?: string | null;
  /// Its course: [wave, coins earned by it, seconds run by the game's Real Time], at the first pass
  /// through STATS in every fifty waves and at the last, with the cells earned by it as a fourth
  /// figure where the pass said them (a tool since 2026-12-14). For setting a battle in hand beside
  /// others where they stood at the same wave, and its coins and cells on the days they were
  /// earned (days.ts). It is the Mac app's and the agent's: the agent leaves it out of the copy
  /// the phones are sent. Absent for a battle with no pass, and from an older tool.
  course?: Array<[wave: number, coins: number, seconds: number, cells?: number]> | null;
  /// The tower's health by the wave, a point in every fifty waves: [wave, the total (maximum) health,
  /// the current health, both as last read in those waves, and the least the current health was in
  /// them]. The Mac app's alone, as the course is. Absent where no reading of the bar was kept, and
  /// from a tool before 2026-12-18.
  health?: Array<[wave: number, total: number, current: number, lowest: number]> | null;
}

/// tc/history/{id}: one run (Swift's `RunSummary`).
export interface RunSummary {
  id: string;
  folders: string[];
  started: number;
  lastAt: number;
  battles: BattleSummary[];
  restarts: number;
  live: boolean;
}

// MARK: - The widgets

/// What was earned and how long was captured in a period.
export interface Totals {
  coins: number;
  cells: number;
  gems: number;
  /// Milliseconds of battles recorded inside the period.
  capturedMs: number;
  battles: number;
}

/// What is wrong with a run that is going: the tool cannot read the game's text, or no new wave
/// has come for so long that it is stuck.
export type Trouble = 'reader' | 'stalled';

/// The run in hand as a widget shows it, or null when no capture is running.
export interface WidgetRun {
  state: RunState;
  tier: number | null;
  /// In a tournament battle: its tier as the game writes it ("5+"), and its league.
  tierLabel?: string;
  league?: string;
  wave?: number | null;
  battle: number;
  coinsEarnedText: string | null;
  coinsPerHour?: number | null;
  /// Absent when nothing is wrong, and from an older agent.
  trouble?: Trouble;
  /// The highest wave the history has for another battle on this tier; absent when it has none.
  best?: number;
  /// Tells this battle from any other: its run's folder, and its number there.
  key?: string;
  /// The game speed the run keeps to, and whether it may be told another (a run that drives the
  /// game): the game speed widget's. Absent when not known or not so, and from an older agent.
  speed?: number;
  driving?: true;
}

/// What became of the last game speed asked for: the id of its command, and whether it was done.
export interface WidgetAsked {
  id: string;
  done: boolean;
}

/// A battle as the battles widget lists it.
export interface WidgetBattle {
  tier: number;
  /// A tournament's: its tier as the game writes it ("5+").
  tierLabel?: string;
  wave: number;
  /// What it earned, as the game writes it.
  coins?: string;
  perHour?: string;
  /// The highest wave the history has on its tier, its own among them (but for the battle in hand).
  best?: number;
  /// When it was last seen, and how long it took (milliseconds). Of the battle in hand, when it began.
  at?: number;
  ms?: number;
  /// Only of the battle in hand, which comes first.
  began?: number;
}

/// tc/widget, and the `widget` field (a JSON string) of a data push to the phone.
/// `today` is the Mac's local day and `yesterday` the one before it (absent from an agent too old
/// to say); `week` is the seven days ending now.
export interface WidgetSummary {
  run: WidgetRun | null;
  today: Totals;
  yesterday?: Totals;
  week: Totals;
  /// The last battles, the newest first (absent from an agent too old to say, and when there are none).
  battles?: WidgetBattle[];
  /// What became of the last game speed asked for during the run in hand.
  asked?: WidgetAsked;
  /// Milliseconds since 1970, when the agent made it.
  at: number;
}

// MARK: - The dashboard's views

/// What a view is of (Swift's `DashShow`).
export interface DashShow {
  view: number;
  capture: number;
  infoType: number;
  trendSection: number;
  detail: number;
  pick: number;
  seq: number;
  /// A range of the battle's waves to draw, in place of all of them (the Mac app's graphs,
  /// sliced): its first wave and its last. In the tool's answer it is the range drawn (held to the
  /// battle's waves and to twenty at the least), and absent where the view is not one by wave.
  from?: number | null;
  to?: number | null;
}

export const defaultShow: DashShow = { view: 0, capture: 0, infoType: 0, trendSection: 0, detail: -1, pick: 0, seq: 0 };

/// tc/views/{device}/request. `scope` steps what is shown to another battle or run, once per
/// change of `scopeSeq`; `run` opens a run by its id ("" is the capture's own).
export interface ViewRequest {
  show: DashShow;
  scope?: 'battleBefore' | 'battleAfter' | 'runBefore' | 'runAfter' | 'open' | 'home' | null;
  scopeSeq?: number;
  /// With scope 'open': the id of the run to open (History's rows), in place of the row picked.
  run?: string | null;
  /// With scope 'open': the table and the row picked in it, when `show` is already of what is
  /// to be shown next.
  at?: DashShow | null;
  updatedAt: number;
}

/// tc/views/{device}/frame: each a frame's line of JSON.
export interface ViewFrames {
  view?: string;
  detail?: string;
  /// The status frame as this viewer sees it (its scope and the strip of runs).
  status?: string;
  hello?: string;
  panels?: string;
}

export interface DashSpan { t: string; c?: string; b?: boolean }
export interface DashColumn { title: string; w: number; right: boolean; c?: string; min?: number }
export interface DashRow { cells: DashSpan[]; tail?: DashSpan[] }
export interface DashTable { cols: DashColumn[]; rows: DashRow[]; keep: 'head' | 'tail'; tailTitle?: string; empty?: string; focus?: number }
/// `pts` are [x, value] pairs: x is a wave unless the block's `x` says "battle".
export interface DashSeries { name: string; c: string; pts: number[][] }
export interface DashBar { name: string; c: string; cur: number; base: number }
/// One state to a wave: 0 by glyph, 1 by vote, 2 incomplete, 3 no reading, 4 skipped (never shown, or passed over by the tool).
export interface DashStripRow { label: string; states: number[] }
export interface DashSectionRow { label: string; value: string; odd?: boolean }
export interface DashSection { name: string; rows: DashSectionRow[] }

/// A card equipped: its template's id ("dmg", the name of its picture), name, rarity, its level of
/// `max`, its value and effect at that level, and its mastery's name when the mastery is unlocked.
export interface DashCard {
  id: string;
  name: string;
  rarity: 'common' | 'rare' | 'epic' | string;
  level: number;
  max: number;
  value: string;
  effect: string;
  mastery?: string;
}

export type DashBlockKind = 'text' | 'chart' | 'table' | 'bars' | 'strip' | 'sections' | 'cards' | 'row';

export interface DashBlock {
  k: DashBlockKind;
  spans?: DashSpan[];
  title?: string;
  series?: DashSeries[];
  from?: number;
  to?: number;
  /// "auto", "percent" or "hidden".
  y?: string;
  zero?: boolean;
  table?: DashTable;
  bars?: DashBar[];
  note?: string;
  strip?: DashStripRow[];
  sections?: DashSection[];
  cards?: DashCard[];
  wave?: number;
  pass?: number;
  children?: DashBlock[];
  first?: number;
  minRest?: number;
  x?: string;
}

export interface DashViewName {
  id: number;
  long: string;
  mid: string;
  short: string;
  inner: number;
  /// "page", "type", "section" or "pick".
  steps?: string;
  innerNames?: string[];
}
export interface DashGroupName { long: string; short: string; views: DashViewName[] }

export interface DashHello {
  type: 'hello';
  v: number;
  folder: string;
  replaying: boolean;
  motion: boolean;
  logLimit: number;
  groups: DashGroupName[];
  captureNames: string[];
}

export interface DashFooter { head: string; count: DashSpan; readers: string; learned?: DashSpan; disputed?: string; waiting?: string; gems?: string }
export interface DashRunTab { name: string; shown: boolean; live: boolean }

export interface DashStatus {
  type: 'status';
  title: string;
  mark: string;
  word: string;
  tone: string;
  facts: string[];
  folder: string;
  state: RunState;
  quiet: number;
  hasWaves: boolean;
  hasStats: boolean;
  defaultView: number;
  wave?: number;
  incomplete: number;
  learned: number;
  footer: DashFooter;
  scope: string;
  runs: DashRunTab[];
}

export interface DashChance { name: string; text: string; lit: boolean; zero: boolean }
export interface DashFactLine { label: string; facts: DashSpan[] }
export interface DashThisWave {
  chances: DashChance[];
  elites: string;
  fleets: string;
  boss: boolean;
  speed: string;
  speedLit: boolean;
  rate: string;
  rateLit: boolean;
  skips: string;
  active?: string;
  lines: DashFactLine[];
}
export interface DashTotalRow { name: string; count: string; share: string; gain: string; spark: number[] }
export interface DashTotals { note: string; none: boolean; total: string; gain: string; ratio: string; rows: DashTotalRow[]; others: string; report?: string }
/// `routine`: said of every wave (a film of STATS, a card's level, a buy), as the tool tells it.
export interface DashEvent { wave?: number; text: string; routine?: boolean; kind: 'change' | 'warning' | 'problem' | 'note' | 'game' }
export interface DashPanels {
  type: 'panels';
  modeNote: string;
  notes: string[];
  thisWave: DashThisWave;
  totals: DashTotals;
  events: DashEvent[];
  lastWaves: DashTable;
}
export interface DashViewFrame { type: 'view'; show: DashShow; blocks: DashBlock[] }
export interface DashDetail { type: 'detail'; back: number; head: DashSpan[]; table: DashTable }
/// A line of the run's log (capture.log), for the agent's own screen alone.
export interface DashLogLine { id: number; kind: string; text: string; routine?: boolean }
export interface DashLog { type: 'log'; lines: DashLogLine[] }

/// The dashboard's palette: a colour's name (as the tool's frames say it), and what it looks like.
export const palette: Record<string, string> = {
  basic: '#FF5F5F',
  fast: '#FFD75F',
  tank: '#FF8700',
  ranged: '#5FD7D7',
  boss: '#D787D7',
  protector: '#87D787',
  text: '#D7DCE2',
  muted: '#8A93A0',
  rule: '#4E5866',
  accent: '#5FAFFF',
  good: '#5FD787',
  warn: '#FFFF87',
  bad: '#FF3355',
  elite: '#AF87FF',
  fleet: '#D7AF87',
  ink: '#0B1220',
  panel: '#1B2330',
};

export function colour(name?: string | null): string {
  return (name && palette[name]) || palette.text;
}

// MARK: - The socket between the agent and towercollect
//
// towercollect --remote connects to the agent's Unix socket. One JSON object to a line.

/// From towercollect, first: what it is.
export interface SocketHello {
  type: 'remoteHello';
  v: number;
  pid: number;
  mode: 'capture' | 'replay' | 'browse';
  folder: string;
  /// Which build of the tool it is (`Build`). A tool older than 2026-12-23 says neither.
  version?: string | null;
  commit?: string | null;
}
/// From towercollect: tc/status.
export interface SocketStatus { type: 'remoteStatus'; status: RemoteStatus }
/// From towercollect: an event of the game or the run (events.jsonl's kinds).
export interface SocketEvent { type: 'event'; event: RemoteEvent }
/// From towercollect: what became of a command.
export interface SocketReply { type: 'reply'; id: string; state: CommandState; message?: string }
/// From towercollect: the catalog's part it knows (the card presets, the upgrade presets).
export interface SocketCatalog { type: 'catalog'; cardPresets: string[]; cardPreset?: string | null; workshopPresets?: string[]; workshopPreset?: string | null; upgradePresets: string[]; upgradePresetPerks?: PresetPerks[]; tier?: number | null; tournament?: TournamentStanding | null; tournamentEntry?: boolean }
/// From towercollect: a dashboard frame for the remote viewer ("hello", "status", "panels",
/// "view", "detail"), as the dashboard is sent them.
export type SocketFrame = DashHello | DashStatus | DashPanels | DashViewFrame | DashDetail;
/// From towercollect: a frame for the agent's own screen (its terminal viewer), as the dashboard
/// is sent it, the run's log among them. Passed to the dashboard program as it is.
export interface SocketTerminal { type: 'terminal'; frame: SocketFrame | DashLog }

/// From towercollect, every ten seconds whether or not anything has changed: that it is going,
/// and how long since its capture thread last showed it was (`loopAge`, in seconds; absent from a
/// replay, a viewer of past runs, and a capture not yet begun). A tool older than 2026-12-14
/// sends none, and is not watched.
export interface SocketBeat { type: 'beat'; loopAge?: number | null }

export type FromTool = SocketHello | SocketStatus | SocketEvent | SocketReply | SocketCatalog | SocketFrame | SocketTerminal | SocketBeat;

/// To towercollect: the dashboard's own requests ("ready", "show", "cmd"), with a command's id
/// and arguments when it is one of the phone's. `viewer: 'terminal'` is the agent's own screen's.
export interface ToTool {
  type: 'ready' | 'show' | 'cmd';
  v?: number;
  name?: string;
  show?: DashShow;
  id?: string;
  args?: CommandArgs;
  /// With a command the capture thread is to do: the time (ms, by this Mac's clock) past which
  /// the agent has given it up, and the tool must not do it after all.
  notAfter?: number;
  viewer?: 'terminal';
}

export const socketPath = (home: string) => `${home}/Library/Application Support/towercollect/remote.sock`;

// MARK: - The Mac app's link to the agent
//
// The agent serves the Mac app on this Mac alone: a WebSocket on 127.0.0.1, at the port and with
// the token in `macLinkFile` (readable by this user only). One JSON object to a message.
//
// The app says `hello` with the token first. It then watches parts of the agent's tree, under the
// same branches as the database (`branch`, and `macBranch`), adds its commands to `commands` (as a
// phone does, with `device: 'mac'`), and is the tool's terminal viewer: it asks for views as the
// dashboard does (`viewer`), and is sent that viewer's frames and the run's log as they come.

export const macLinkVersion = 1;

/// Which build a part is: the version tools/version.sh works out from git, the same for the Mac app,
/// the phone's, the agent and the tool when all are built from one checkout, and the commit ("-dirty"
/// with changes not committed). Null where it was not known.
export interface Build { version?: string | null; commit?: string | null }

/// "0.2.7 (a5ced3c)", or "0.2.7 (a5ced3c, with changes)".
export function buildSaid(build: Build | null | undefined): string {
  if (!build?.version) return 'version not known';
  return build.version + (build.commit ? ` (${build.commit.replace(/-dirty$/, ', with changes')})` : '');
}
export const macLinkFile = (home: string) => `${home}/Library/Application Support/towercollect/ui.json`;
/// What `macLinkFile` holds.
export interface MacLinkPlace { port: number; token: string; pid: number; v: number }

/// The agent's own branches, kept on this Mac alone.
export const macBranch = {
  /// A MacAgentState.
  agent: 'mac/agent',
  /// What was raised in the account between its battles: a ChangesAt[] (changes.ts).
  changes: 'mac/changes',
  /// What each battle was played with: a BuildStep[] (builds.ts).
  builds: 'mac/builds',
} as const;

/// The device the Mac app's commands are said to come from.
export const macDevice = 'mac';

/// How the phone link stands: off; connecting (signing in, reaching the database); on; or failed,
/// with why (it is then off).
export type PhoneLinkStatus = 'off' | 'connecting' | 'on' | 'failed';
export interface PhoneLinkState {
  status: PhoneLinkStatus;
  /// The account signed in, while on.
  account?: string | null;
  why?: string | null;
}

/// How the agent stands, for the Mac app's header.
export interface MacAgentState {
  host: string;
  /// Which build the agent is, as it was when it started, and which the tool on the line is. Absent
  /// from an agent older than 2026-12-23.
  build?: Build | null;
  toolBuild?: Build | null;
  capture: CaptureState;
  lastExit: string | null;
  /// A capture this agent started is running or starting.
  startedCapture: boolean;
  /// What has the tool's line, if anything.
  tool: SocketHello['mode'] | null;
  /// The tool shown in the Mac app's dashboard (a capture or a replay of this version), if any.
  shown: { mode: SocketHello['mode']; pid: number; folder: string } | null;
  phoneLink: PhoneLinkState;
  databaseUp: boolean;
  phonesOnline: number;
  /// What the Mac runs on, once it has been read.
  power?: MacPower | null;
  /// Since when a capture asked for waits for the tool to be built (as AgentState's).
  buildingSince?: number | null;
  /// Since when the tower has stood idle, once that has been told (as AgentState's).
  idleSince?: number | null;
  /// The last alert of an open tournament, for the Mac app to give while the phone link is off (tournament.ts).
  tournamentNews?: { at: number; title: string; body: string } | null;
  /// The saved setups, the queue, the goal and the alerts wanted (plans.ts).
  plans?: PlansSaid | null;
  updatedAt: number;
}

/// A line of the agent's log, for the Mac app's AGENT LOG.
export interface AgentLogLine { at: number; area: string; text: string; warn?: boolean }

/// From the Mac app.
export type FromMac =
  | { op: 'hello'; token: string; v: number }
  | { op: 'watch'; id: number; path: string }
  | { op: 'added'; id: number; path: string }
  | { op: 'unwatch'; id: number }
  /// Only `push` to `commands` is taken.
  | { op: 'write'; rid: number; kind: 'push'; path: string; value: unknown }
  /// Why a battle's figures went as they did (causes.ts), a battle by its run's id and its number there. An
  /// agent older than 2026-12-21 lets it go by unanswered.
  | { op: 'ask'; rid: number; what: 'causes'; run: string; battle: number }
  /// The upgrade presets (presets.ts): read, checked and saved over the file they were read from, and one
  /// of them played on a kept run.
  | { op: 'ask'; rid: number; what: 'presets' }
  | { op: 'ask'; rid: number; what: 'presetsSave'; text: string; stamp: string }
  | { op: 'ask'; rid: number; what: 'presetTry'; text: string; preset: string; run: string }
  /// The dashboard's own requests of the tool, as the terminal viewer's: ready, show, and the steps
  /// to other battles and runs (`macViewerSteps`).
  | { op: 'viewer'; message: { type: 'ready' | 'show' | 'cmd'; v?: number; name?: string; show?: DashShow; args?: { name?: string } } };

/// The dashboard's steps the Mac app may ask of the tool as its viewer (and `openRun`, a run by its
/// id, from History). Nothing in them taps the game.
export const macViewerSteps = ['battleBefore', 'battleAfter', 'runBefore', 'runAfter', 'open', 'home', 'openRun', 'replayPause', 'replayEnd'];

/// To the Mac app.
export type ToMac =
  | { op: 'welcome'; v: number; now: number }
  | { op: 'refused'; why: string }
  | { op: 'value'; id: number; value: unknown }
  | { op: 'child'; id: number; key: string; value: unknown }
  | { op: 'written'; rid: number; ok: boolean; key?: string | null; why?: string }
  /// What was asked for (a Causes, a PresetsRead, a PresetsSaved, a PresetTried), or why there is none.
  | { op: 'answer'; rid: number; value?: unknown; why?: string }
  /// A frame of the tool's terminal viewer, as the dashboard program is sent it (the run's log among them).
  | { op: 'frame'; frame: SocketFrame | DashLog }
  /// The agent's log, the last lines first when the app comes, then each as it is said.
  | { op: 'agentLog'; lines: AgentLogLine[] };

// MARK: - What the tool's messages may say
//
// The names of the fields the capture tool's messages have, for the test that holds the lines
// Swift writes (fixtures/remote-messages.ndjson) to the shapes above: a field Swift adds and
// these shapes do not have fails there. Each list is held to its shape by the compiler: a name
// that is no field of it, or a field left out of the list, does not compile.
type Listed<Shape, Names extends ReadonlyArray<keyof Shape>> = Exclude<keyof Shape, Names[number]> extends never ? true : never;
export const remoteStatusFields = ['v', 'mode', 'state', 'folder', 'startedAt', 'updatedAt', 'tier', 'wave', 'battle', 'cashText', 'coinsText', 'coinsPerHour', 'wavesPerHour', 'gameSpeed', 'gameSpeedTop', 'autoRestart', 'cardPreset', 'cardPresetNext', 'workshopPreset', 'workshopPresetNext', 'startNext', 'dissonant', 'endWave', 'upgradePreset', 'upgradePresetWhy', 'perksSet', 'gemsGained', 'coinsEarnedText', 'coinsEarned', 'cellsEarned', 'tournament', 'league', 'heatNextWave', 'heatConditions', 'heatChange', 'rank', 'collect', 'collectWhy', 'collectAsked', 'recogniserFailing', 'relaunches', 'quiet', 'driving', 'gems', 'demon', 'buying'] as const satisfies ReadonlyArray<keyof RemoteStatus>;
export const remoteStatusFieldsWhole: Listed<RemoteStatus, typeof remoteStatusFields> = true;
export const remoteEventFields = ['at', 'kind', 'title', 'battle', 'wave', 'tier', 'reason', 'seconds', 'by'] as const satisfies ReadonlyArray<keyof RemoteEvent>;
export const remoteEventFieldsWhole: Listed<RemoteEvent, typeof remoteEventFields> = true;
export const socketHelloFields = ['type', 'v', 'pid', 'mode', 'folder', 'version', 'commit'] as const satisfies ReadonlyArray<keyof SocketHello>;
export const socketHelloFieldsWhole: Listed<SocketHello, typeof socketHelloFields> = true;
