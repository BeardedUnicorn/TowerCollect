// The Mac agent: the one part of TowerCollect's remote that touches the network.
//
//   phone app  <->  Firebase Realtime Database  <->  this agent  <->  towercollect (--remote)
//
// It listens on a Unix socket for the capture tool, which tells it the run and takes its
// commands (Sources/towercollect/RemoteLink.swift), and mirrors both ways into the database
// (remote/protocol/protocol.ts). With no capture running it is still there: it serves the run
// history, starts a viewer of past runs when the phone asks for a graph (towercollect --browse,
// which taps nothing), and starts a capture when the phone asks for a run on a tier.
//
// Run it from a Terminal tab (pnpm agent), so a capture it starts has that terminal's Screen
// Recording and Accessibility grants.

import type { Collect, DissonantChoice } from '@towercollect/protocol';
import { execFile, spawn, type ChildProcess } from 'node:child_process';
import { existsSync, mkdirSync, openSync, readFileSync, unlinkSync } from 'node:fs';
import { connect, createServer, type Socket } from 'node:net';
import { homedir, hostname } from 'node:os';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getDatabase, ServerValue, type DataSnapshot, type Database } from 'firebase-admin/database';
import { getMessaging } from 'firebase-admin/messaging';
import {
  dashboardProtocolVersion,
  paths,
  remoteProtocolVersion,
  socketPath,
  type AgentState,
  type CaptureState,
  type Command,
  type CommandState,
  type FromTool,
  type RemoteEvent,
  type RemoteStatus,
  type RunSummary,
  type ToTool,
  type ViewRequest,
} from '@towercollect/protocol';
import { LineSplitter, PushPace, Throttle, captureArguments, cardSwitchSaid, someoneListens, dissonantAsked, refusal, withoutAsked, safeKey, speedAsked, tierAsked, toolCommandName, widgetKey, widgetSummary } from './rules.ts';

// MARK: - Where things are

const repo = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const support = `${homedir()}/Library/Application Support/towercollect`;
const socketFile = process.env.TOWER_REMOTE_SOCKET ?? socketPath(homedir());
const emulator = process.env.TOWER_REMOTE_EMULATOR === '1';
const game = process.env.TOWER_GAME_APP ?? 'The Tower';

interface Settings {
  databaseURL: string;
  serviceAccount?: string;
}

function say(text: string) {
  console.log(`${new Date().toTimeString().slice(0, 8)}  ${text}`);
}

function settings(): Settings {
  const file = `${support}/remote.json`;
  const said: Partial<Settings> = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
  return {
    databaseURL: process.env.TOWER_REMOTE_DATABASE_URL ?? said.databaseURL ?? 'https://towercollect-remote-default-rtdb.firebaseio.com',
    serviceAccount: said.serviceAccount ?? `${support}/service-account.json`,
  };
}

function openDatabase(): Database {
  const { databaseURL, serviceAccount } = settings();
  if (emulator) {
    process.env.FIREBASE_DATABASE_EMULATOR_HOST ??= '127.0.0.1:9000';
    process.env.FIREBASE_AUTH_EMULATOR_HOST ??= '127.0.0.1:9099';
    initializeApp({ projectId: 'towercollect-remote', databaseURL: 'http://127.0.0.1:9000/?ns=towercollect-remote-default-rtdb' });
    say('using the Firebase emulators on this Mac: nothing goes to the cloud');
    return getDatabase();
  }
  if (!serviceAccount || !existsSync(serviceAccount)) {
    console.error(
      `The agent needs the Firebase project's service-account key at\n  ${serviceAccount}\n` +
        'Download it from the Firebase console: Project settings → Service accounts → Generate new private key,\n' +
        'and save the file there. (TOWER_REMOTE_EMULATOR=1 runs against the local emulators instead.)',
    );
    process.exit(2);
  }
  initializeApp({ credential: cert(JSON.parse(readFileSync(serviceAccount, 'utf8'))), databaseURL });
  return getDatabase();
}

/// The capture tool as built: ./capture builds the release one.
function toolBinary(): string | null {
  for (const kind of ['release', 'debug']) {
    const path = `${repo}/.build/${kind}/towercollect`;
    if (existsSync(path)) return path;
  }
  return null;
}

/// Builds the capture tool as the agent starts, so the tool it runs is never older than the
/// sources beside it (a tool from before a change knows none of the change's options). It is
/// swift's own incremental build: a second or two when nothing has changed. A build that fails
/// is said, and the agent goes on with the tool there is. TOWER_REMOTE_NO_BUILD=1 skips it.
function buildTool(): Promise<void> {
  return new Promise((done) => {
    if (process.env.TOWER_REMOTE_NO_BUILD === '1') return done();
    say('building the capture tool (swift build -c release)');
    const began = Date.now();
    execFile('swift', ['build', '-c', 'release', '--package-path', repo], { cwd: repo, maxBuffer: 16 << 20 }, (error, stdout, stderr) => {
      const seconds = Math.round((Date.now() - began) / 1000);
      if (error) {
        const why = (String(stdout) + String(stderr)).split('\n').filter((line) => /error/i.test(line)).slice(0, 3).join(' | ') || String(error.message).split('\n')[0];
        say(`the capture tool did not build (${seconds}s): ${why}. ` + (toolBinary() ? 'Going on with the tool already built.' : 'There is no tool to go on with.'));
      } else {
        say(`the capture tool is built (${seconds}s)`);
      }
      done();
    });
  });
}

// MARK: - State

const db = openDatabase();
let serverOffset = 0;
const serverNow = () => Date.now() + serverOffset;

/// The tool on the socket, when there is one, and what it said it is.
let tool: { socket: Socket; mode: 'capture' | 'replay' | 'browse'; pid: number } | null = null;
/// A capture this agent started (`./capture`), and a viewer of past runs it started.
let capture: ChildProcess | null = null;
let viewer: ChildProcess | null = null;
let captureState: CaptureState = 'none';
let lastExit: string | null = null;
/// Commands sent to the tool and not yet answered, by their id.
const inHand = new Map<string, NodeJS.Timeout>();
/// A startRun waiting for the capture it started to say hello.
let starting: { id: string; timer: NodeJS.Timeout } | null = null;
/// The devices that are online, and the one whose view request is the newest.
let devicesOnline = 0;
let viewing: { device: string; request: ViewRequest } | null = null;
let lastScopeSeq = new Map<string, number>();
let viewerIdle: NodeJS.Timeout | null = null;

/// The dashboard's frames are uploaded at most once every two seconds each, and only while a
/// phone is there to see them.
const frames = new Throttle(2000, (key, value) => {
  db.ref(key).set(value).catch(() => {});
});

// MARK: - The database: presence, the owner, the clock

async function tellAgent() {
  const state: AgentState = { online: true, lastSeen: ServerValue.TIMESTAMP as unknown as number, host: hostname(), version: remoteProtocolVersion, capture: captureState, lastExit };
  await db.ref(paths.agent).set(state);
}

function setCapture(state: CaptureState, exit?: string | null) {
  captureState = state;
  if (exit !== undefined) lastExit = exit;
  db.ref(paths.agent).update({ capture: state, lastExit, lastSeen: ServerValue.TIMESTAMP }).catch(() => {});
  // The widgets say whether a capture is running: its start and its end go to them at once.
  tellWidget(true);
}

db.ref('.info/serverTimeOffset').on('value', (snapshot) => {
  serverOffset = snapshot.val() ?? 0;
});

db.ref('.info/connected').on('value', (snapshot) => {
  if (snapshot.val() !== true) return;
  // Said again on every connection: the database clears it when this one drops.
  db.ref(paths.agent).onDisconnect().update({ online: false, lastSeen: ServerValue.TIMESTAMP });
  tellAgent().catch((error) => say(`could not tell the database the agent is here: ${error}`));
});

/// The data is one account's. The first time the project has exactly one signed-in user, that
/// account is made the owner; from then on only it may read the run or send commands
/// (remote/firebase/database.rules.json).
async function claimOwner() {
  const owner = (await db.ref(paths.owner).get()).val();
  if (owner) return true;
  const { users } = await getAuth().listUsers(2);
  if (users.length === 1) {
    await db.ref(paths.owner).set(users[0].uid);
    say('the account that signed in on the phone is now the owner of this TowerCollect');
    return true;
  }
  if (users.length > 1) say('more than one account has signed in and none is the owner: set /owner to the right uid in the Firebase console');
  return false;
}

async function waitForOwner() {
  let told = false;
  while (!(await claimOwner().catch(() => false))) {
    if (!told) say('waiting for the first sign-in on the phone, to make that account the owner');
    told = true;
    await new Promise((done) => setTimeout(done, 15_000));
  }
}

// MARK: - Notifications

/// The phones' push tokens, by device (tc/devices/{device}/token).
let pushTokens = new Map<string, string>();

/// What the tool last said of the run in hand, and the runs as the history was last read.
let statusNow: RemoteStatus | null = null;
let runsNow: RunSummary[] = [];
/// The summary as it was last written to the database, and the pace of its pushes.
let widgetWritten: string | null = null;
const widgetPace = new PushPace(60_000);

/// One data message to every phone. There is never a `notification` payload: the phone's own
/// service reads the data, feeds the widgets, and posts the alert itself when there is a
/// title. (Not under the emulators, which have no push.) A token the phone has let go is forgotten.
async function push(data: Record<string, string>, priority: 'high' | 'normal') {
  if (emulator || pushTokens.size === 0) return;
  const devices = [...pushTokens.keys()];
  try {
    const sent = await getMessaging().sendEachForMulticast({
      tokens: devices.map((device) => pushTokens.get(device)!),
      data,
      android: { priority },
    });
    sent.responses.forEach((response, index) => {
      const code = response.error?.code ?? '';
      if (code.includes('registration-token-not-registered') || code.includes('invalid-argument')) {
        db.ref(`${paths.devices}/${devices[index]}/token`).remove().catch(() => {});
      }
    });
  } catch (problem) {
    say(`a message to the phone could not be sent: ${problem}`);
  }
}

/// The figures the phone's widgets show (tc/widget), made again when the status, the history
/// or the capture's state changes. Written when they differ from what was last written; pushed
/// to the phones at most once a minute, or at once when `urgent` (a battle started or ended,
/// the capture started or stopped).
function tellWidget(urgent = false) {
  const summary = widgetSummary(statusNow, captureState, runsNow, serverNow());
  const key = widgetKey(summary);
  if (key !== widgetWritten) {
    widgetWritten = key;
    db.ref(paths.widget).set(summary).catch(() => {});
  }
  if (widgetPace.take(key, Date.now(), urgent)) push({ widget: JSON.stringify(summary) }, 'normal');
}

/// An alert to every phone: a battle ended, the capture stopped, something needs a look. The
/// widgets' figures go with it.
async function notify(title: string, body: string) {
  const summary = widgetSummary(statusNow, captureState, runsNow, serverNow());
  await push({ title, body, widget: JSON.stringify(summary) }, 'high');
}

/// What the status last said, for telling a change from more of the same.
let recogniserFailing = false;

// MARK: - History and the catalog

let historyRunning = false;
let historyAgain = false;

/// The runs under out/, as the tool reads them (towercollect --history-json), into the database.
function refreshHistory(): Promise<string | null> {
  return new Promise((done) => {
    const binary = toolBinary();
    if (!binary) return done('the capture tool is not built yet (./capture builds it)');
    if (historyRunning) {
      historyAgain = true;
      return done(null);
    }
    historyRunning = true;
    execFile(binary, ['--history-json'], { cwd: repo, maxBuffer: 64 << 20 }, async (error, stdout) => {
      historyRunning = false;
      if (historyAgain) {
        historyAgain = false;
        refreshHistory();
      }
      if (error) return done(`the run history could not be read: ${error.message}`);
      try {
        const runs = (JSON.parse(stdout) as RunSummary[]).slice(-200);
        const byKey: Record<string, RunSummary> = {};
        for (const run of runs) byKey[safeKey(run.id)] = run;
        runsNow = runs;
        tellWidget();
        await db.ref(paths.history).set(byKey);
        done(null);
      } catch (problem) {
        done(`the run history could not be written: ${problem}`);
      }
    });
  });
}

/// The upgrade presets the player has (upgrade-presets.json), by name, for when no capture is
/// there to say.
function upgradePresetNames(): string[] {
  try {
    const said = JSON.parse(readFileSync(`${repo}/upgrade-presets.json`, 'utf8'));
    const presets = Array.isArray(said) ? said : (said.presets ?? []);
    return presets.map((preset: { name?: string }) => preset.name).filter((name: unknown): name is string => typeof name === 'string');
  } catch {
    return [];
  }
}

// MARK: - The tool's socket

function toTool(message: ToTool): boolean {
  if (!tool) return false;
  tool.socket.write(JSON.stringify(message) + '\n');
  return true;
}

function wantsFrames(): boolean {
  return devicesOnline > 0;
}

function fromTool(message: FromTool) {
  switch (message.type) {
    case 'remoteHello':
      if (!tool) return;
      tool.mode = message.mode;
      tool.pid = message.pid;
      say(`the tool is here: a ${message.mode} of ${message.folder || 'no folder yet'}`);
      if (message.mode === 'capture') {
        setCapture('running', null);
        if (starting) {
          clearTimeout(starting.timer);
          finish(starting.id, 'done', 'the capture has started');
          starting = null;
        }
      } else if (captureState === 'none') {
        setCapture('viewer');
      }
      toTool({ type: 'ready', v: dashboardProtocolVersion });
      if (viewing) toTool({ type: 'show', show: viewing.request.show });
      break;
    case 'remoteStatus':
      // A viewer of past runs is not the run in hand: the Live screen is not told of it.
      if (tool?.mode === 'browse') return;
      db.ref(paths.status).set({ ...message.status, updatedAt: ServerValue.TIMESTAMP }).catch(() => {});
      statusNow = { ...message.status, updatedAt: serverNow() };
      tellWidget();
      if (message.status.recogniserFailing && !recogniserFailing) {
        notify('TowerCollect: text recognition is failing', 'The capture reads by glyph meanwhile and starts itself again if it does not come back.');
      }
      recogniserFailing = message.status.recogniserFailing;
      break;
    case 'catalog': {
      const { type: _type, ...catalog } = message;
      const upgradePresets = catalog.upgradePresets.length ? catalog.upgradePresets : upgradePresetNames();
      if (tool?.mode === 'browse') return;
      db.ref(paths.catalog).update({ ...catalog, upgradePresets, updatedAt: ServerValue.TIMESTAMP }).catch(() => {});
      break;
    }
    case 'event':
      tellEvent(message.event);
      break;
    case 'reply': {
      const timer = inHand.get(message.id);
      if (message.state === 'done' || message.state === 'failed') {
        if (timer) clearTimeout(timer);
        inHand.delete(message.id);
      }
      finish(message.id, message.state, message.message ?? null);
      break;
    }
    case 'hello':
    case 'status':
    case 'panels':
    case 'view':
    case 'detail': {
      if (!wantsFrames()) return;
      const line = JSON.stringify(message);
      // The always-there frames, for the Live screen, when they are of the capture itself.
      if (tool?.mode !== 'browse' && message.type !== 'view' && message.type !== 'detail') frames.set(`${paths.dash}/${message.type}`, line);
      if (viewing) frames.set(`${paths.views}/${viewing.device}/frame/${message.type}`, line);
      break;
    }
  }
}

async function tellEvent(event: RemoteEvent) {
  const events = db.ref(paths.events);
  await events.push(event);
  // The last hundred are kept.
  const all = await events.orderByKey().get();
  const keys = Object.keys(all.val() ?? {});
  for (const key of keys.slice(0, Math.max(0, keys.length - 100))) events.child(key).remove().catch(() => {});
  // A battle's start and its end go to the widgets at once, and again when the history has them.
  if (event.kind === 'battleEnded' || event.kind === 'battleStarted') {
    tellWidget(true);
    refreshHistory().then(() => tellWidget(true));
  }
  if (event.kind === 'battleEnded') notify(`TowerCollect: ${event.tier ? `Tier ${event.tier} ` : ''}battle ended`, event.title);
  if (event.kind === 'relaunched') notify('TowerCollect: the capture was started again', event.title);
}

function toolGone() {
  const was = tool?.mode;
  tool = null;
  frames.clear();
  for (const [id, timer] of inHand) {
    clearTimeout(timer);
    finish(id, 'failed', 'the capture tool went away before it answered');
  }
  inHand.clear();
  if (was) say(`the tool has gone (${was})`);
  if (was === 'capture') {
    // ./capture may start it again after a crash; if it does not, its exit says so below.
    if (!capture) {
      setCapture('none');
      // A capture started by hand has no exit for the agent to see: its going is the news.
      notify('TowerCollect: the capture has stopped', 'The capture tool is no longer running on the Mac.');
    }
    db.ref(paths.status).update({ state: 'stopped', updatedAt: ServerValue.TIMESTAMP }).catch(() => {});
    if (statusNow) statusNow = { ...statusNow, state: 'stopped' };
    tellWidget(true);
    refreshHistory();
  } else if (captureState === 'viewer') {
    setCapture('none');
  }
}

function listen() {
  mkdirSync(dirname(socketFile), { recursive: true });
  if (existsSync(socketFile)) unlinkSync(socketFile);
  const server = createServer((socket) => {
    // One tool at a time: a capture takes the place of a viewer.
    if (tool) tool.socket.destroy();
    const mine = { socket, mode: 'capture' as const, pid: 0 };
    tool = mine;
    const lines = new LineSplitter();
    socket.setEncoding('utf8');
    socket.on('data', (chunk: string) => {
      if (tool !== mine) return;
      for (const line of lines.push(chunk)) {
        try {
          fromTool(JSON.parse(line) as FromTool);
        } catch (problem) {
          say(`a line from the tool was not understood: ${problem}`);
        }
      }
    });
    const gone = () => {
      if (tool === mine) toolGone();
    };
    socket.on('close', gone);
    socket.on('error', gone);
  });
  server.listen(socketFile, () => say(`listening for the capture tool on ${socketFile}`));
  return server;
}

// MARK: - Starting a capture, and a viewer

function stopViewer() {
  if (viewerIdle) clearTimeout(viewerIdle);
  viewerIdle = null;
  if (!viewer) return;
  viewer.kill('SIGTERM');
  viewer = null;
}

/// A viewer of past runs, for a phone that asks for a graph while no capture runs. It reads the
/// runs' folders and taps nothing.
function startViewer() {
  if (tool || viewer || capture) return;
  const binary = toolBinary();
  if (!binary) return say('a graph was asked for, but the capture tool is not built yet (./capture builds it)');
  if (!existsSync(`${repo}/out`)) return say('a graph was asked for, but there are no runs under out/ yet');
  say('starting a viewer of the past runs (it taps nothing)');
  const child = spawn(binary, ['--browse', '--remote', socketFile], { cwd: repo, stdio: 'ignore' });
  viewer = child;
  child.on('exit', () => {
    if (viewer === child) viewer = null;
  });
}

/// The viewer is let go a few minutes after the last phone has left.
function settleViewer() {
  if (viewerIdle) clearTimeout(viewerIdle);
  viewerIdle = null;
  if (viewing && devicesOnline > 0) return startViewer();
  if (viewer) viewerIdle = setTimeout(stopViewer, 5 * 60_000);
}

function startCapture(id: string, tier: number | null, autoRestart: boolean, speed: number | null, without: Collect[], dissonant?: DissonantChoice) {
  stopViewer();
  mkdirSync(support, { recursive: true });
  const log = openSync(`${support}/capture-launch.log`, 'a');
  const args = captureArguments(socketFile, { tier, autoRestart, speed, dissonant, without });
  say(`starting a capture: ./capture ${args.join(' ')}`);
  setCapture('starting', null);
  // The game is opened if it is not running; the tool waits for its window. (Not for a monitor:
  // it is there to watch the game as it stands, and starts nothing.)
  if (tier !== null) execFile('open', ['-ga', game], () => {});
  // (In a group of its own: Ctrl-C in the agent's terminal is for the agent alone.)
  const child = spawn(`${repo}/capture`, args, { cwd: repo, stdio: ['ignore', log, log], detached: true });
  capture = child;
  starting = {
    id,
    // The build, the game's start and the main menu can take a while.
    timer: setTimeout(() => {
      if (starting?.id !== id) return;
      starting = null;
      finish(id, 'failed', `the capture did not start within five minutes (see ${support}/capture-launch.log)`);
    }, 5 * 60_000),
  };
  child.on('exit', (code, signal) => {
    if (capture === child) capture = null;
    const why = signal ? `it was stopped (${signal})` : code === 0 ? null : `it ended with status ${code} (see ${support}/capture-launch.log and the run's capture.log)`;
    say(`the capture has ended${why ? `: ${why}` : ''}`);
    setCapture('none', why);
    if (why) notify('TowerCollect: the capture stopped', why);
    if (starting) {
      clearTimeout(starting.timer);
      finish(starting.id, 'failed', why ?? 'the capture ended before it started a battle');
      starting = null;
    }
    refreshHistory();
  });
}

// MARK: - Commands

function finish(id: string, state: CommandState, message: string | null) {
  db.ref(`${paths.commands}/${id}`)
    .update({ state, message, updatedAt: ServerValue.TIMESTAMP })
    .catch(() => {});
}

async function take(snapshot: DataSnapshot) {
  const id = snapshot.key!;
  const command = snapshot.val() as Command;
  if (command?.state !== 'pending') return;
  const why = refusal(command, serverNow());
  if (why) return finish(id, 'failed', why);
  say(`command: ${command.type}${command.args ? ' ' + JSON.stringify(command.args) : ''}`);
  finish(id, 'accepted', null);

  switch (command.type) {
    case 'refreshHistory': {
      const problem = await refreshHistory();
      return finish(id, problem ? 'failed' : 'done', problem);
    }
    case 'startRun': {
      const tier = tierAsked(command.args?.tier);
      if (tier === null) return finish(id, 'failed', 'a run needs a tier from 1 to 99');
      const speed = command.args?.speed === undefined ? null : speedAsked(command.args.speed);
      if (command.args?.speed !== undefined && speed === null) return finish(id, 'failed', 'the speed asked for is not one the game has');
      const dissonant = dissonantAsked(command.args?.dissonant);
      if (dissonant === null) return finish(id, 'failed', 'a Dissonant run disables attack, defense, utility or weapons');
      const without = withoutAsked(command.args?.without);
      if (without === null) return finish(id, 'failed', 'a run is started without gems, demon or upgrades, and nothing else');
      if (tool?.mode === 'capture' || capture) break;
      if (starting) return finish(id, 'failed', 'a capture is already being started');
      finish(id, 'running', 'building the tool and starting the capture');
      return startCapture(id, tier, command.args?.on === true, speed, without, dissonant);
    }
    case 'startMonitor': {
      if (tool?.mode === 'capture' || capture) return finish(id, 'failed', 'a capture is already running');
      if (starting) return finish(id, 'failed', 'a capture is already being started');
      const without = withoutAsked(command.args?.without);
      if (without === null) return finish(id, 'failed', 'a run is started without gems, demon or upgrades, and nothing else');
      finish(id, 'running', 'building the tool and starting a monitor: it records the battle in hand and starts none');
      return startCapture(id, null, command.args?.on === true, null, without);
    }
    default:
      break;
  }

  // The game's card preset can be changed with no capture: the tool is run once to switch it
  // from the main menu, and says how it went.
  if (command.type === 'setCardPreset' && tool?.mode !== 'capture' && !capture) return switchCards(id, command.args?.name);

  // Everything else is the running capture's to do.
  if (tool?.mode !== 'capture') return finish(id, 'failed', 'no capture is running on the Mac');
  toTool({ type: 'cmd', name: toolCommandName(command.type), id, args: command.args });
  inHand.set(
    id,
    setTimeout(() => {
      inHand.delete(id);
      finish(id, 'failed', 'the capture tool did not answer within three minutes');
    }, 180_000),
  );
}

/// With no capture: the tool is run once to switch the card preset at the game's main menu.
let switchingCards = false;
function switchCards(id: string, name: unknown) {
  if (typeof name !== 'string' || name.trim() === '') return finish(id, 'failed', 'no preset was named');
  if (starting) return finish(id, 'failed', 'a capture is being started: ask again when it has reached the game');
  if (switchingCards) return finish(id, 'failed', 'another card preset is being switched');
  const binary = toolBinary();
  if (!binary) return finish(id, 'failed', 'the capture tool is not built yet (./capture builds it)');
  switchingCards = true;
  finish(id, 'running', 'switching the cards at the game\'s main menu');
  say(`switching the card preset with no capture: towercollect --card-preset ${name}`);
  execFile(binary, ['--card-preset', name.trim()], { cwd: repo, timeout: 60_000, maxBuffer: 1 << 20 }, (error, stdout) => {
    switchingCards = false;
    const said = cardSwitchSaid(String(stdout));
    // The tool ends with a status when the switch was not made: what it printed says why.
    if (error && said.message === 'the tool did not say how the switch went') said.message = String(error.message).split('\n')[0];
    say(`the card preset: ${said.done ? 'done' : 'not done'}: ${said.message}`);
    const news: Record<string, unknown> = { updatedAt: ServerValue.TIMESTAMP };
    if (said.cardPreset) news.cardPreset = said.cardPreset;
    if (said.presets.length >= 2) news.cardPresets = said.presets;
    if (said.cardPreset || said.presets.length >= 2) db.ref(paths.catalog).update(news).catch(() => {});
    finish(id, said.done ? 'done' : 'failed', said.message);
  });
}

/// Finished commands are kept a day, for the phone to show what became of them.
async function sweepCommands() {
  const all = (await db.ref(paths.commands).get()).val() as Record<string, Command> | null;
  const now = serverNow();
  for (const [id, command] of Object.entries(all ?? {})) {
    if (now - (command.updatedAt ?? command.createdAt ?? 0) > 24 * 3600_000) db.ref(`${paths.commands}/${id}`).remove().catch(() => {});
  }
}

// MARK: - The phone's devices and what they are looking at

function watchDevices() {
  db.ref(paths.devices).on('value', (snapshot) => {
    const devices = (snapshot.val() ?? {}) as Record<string, { online?: boolean; token?: string }>;
    const online = Object.values(devices).filter((device) => device?.online === true).length;
    pushTokens = new Map(Object.entries(devices).flatMap(([device, said]) => (typeof said?.token === 'string' && said.token ? [[device, said.token] as [string, string]] : [])));
    if (online > 0 && devicesOnline === 0) {
      // A phone has come: it is told everything again.
      frames.clear();
      if (tool) toTool({ type: 'ready', v: dashboardProtocolVersion });
    }
    devicesOnline = online;
    settleViewer();
  });

  db.ref(paths.views).on('value', (snapshot) => {
    const all = (snapshot.val() ?? {}) as Record<string, { request?: ViewRequest }>;
    // The newest request is the one shown: the tool has one remote viewer.
    let newest: { device: string; request: ViewRequest } | null = null;
    for (const [device, said] of Object.entries(all)) {
      if (!said?.request?.show) continue;
      if (!newest || (said.request.updatedAt ?? 0) > (newest.request.updatedAt ?? 0)) newest = { device, request: said.request };
    }
    const before = viewing;
    viewing = newest;
    if (newest) {
      const seq = newest.request.scopeSeq ?? 0;
      const seen = lastScopeSeq.get(newest.device);
      if (before?.device !== newest.device) {
        // Another phone, or the first: it is told everything again, the view it asks for included
        // (the tool does not send again what it has already sent, and nobody was there to get it).
        frames.clear();
        toTool({ type: 'ready', v: dashboardProtocolVersion });
        toTool({ type: 'show', show: newest.request.show });
      } else if (JSON.stringify(before?.request.show) !== JSON.stringify(newest.request.show)) {
        toTool({ type: 'show', show: newest.request.show });
      }
      // A step to another battle or run is made once for each change of its count. (The first
      // one seen after the agent starts is not made: it may be an old one.)
      if (seen !== undefined && seq !== seen && newest.request.scope) {
        // A run opened by its id (History's rows), or the dashboard's own steps.
        if (newest.request.scope === 'open' && newest.request.run) toTool({ type: 'cmd', name: 'openRun', args: { name: newest.request.run } });
        else toTool({ type: 'cmd', name: newest.request.scope, show: newest.request.show });
      }
      lastScopeSeq.set(newest.device, seq);
    }
    settleViewer();
  });
}

// MARK: - Start

async function main() {
  // One agent to a Mac. Two would each do every command the phone sends: two captures started
  // and tapping the same game, two tools switching the cards at once (2026-12-09).
  if (existsSync(socketFile) && (await someoneListens(socketFile, (path) => connect(path)))) {
    say('another agent is already running on this Mac (it is listening on ' + socketFile + '). Stop that one first: two would each do every command.');
    process.exit(1);
  }
  const server = listen();
  // The history and the viewer are the tool's to give: it is built first, while the database
  // is being reached (a capture started from the phone builds the tool too, by ./capture).
  const built = buildTool();
  await tellAgent();
  db.ref(paths.catalog).update({ upgradePresets: upgradePresetNames(), updatedAt: ServerValue.TIMESTAMP }).catch(() => {});
  built.then(() => refreshHistory()).then((problem) => problem && say(problem));
  waitForOwner();
  watchDevices();
  db.ref(paths.commands).on('child_added', (snapshot) => {
    take(snapshot).catch((problem) => finish(snapshot.key!, 'failed', String(problem)));
  });
  sweepCommands().catch(() => {});
  setInterval(() => sweepCommands().catch(() => {}), 3600_000);
  // Still here, for a phone that only looks at when the agent was last seen.
  setInterval(() => db.ref(paths.agent).update({ lastSeen: ServerValue.TIMESTAMP }).catch(() => {}), 60_000);

  const leave = async () => {
    say('leaving');
    stopViewer();
    // A capture this agent started is the run's own business: it is left running, and a new
    // agent is told of it when the tool connects again.
    server.close();
    if (existsSync(socketFile)) unlinkSync(socketFile);
    await db
      .ref(paths.agent)
      .update({ online: false, lastSeen: ServerValue.TIMESTAMP })
      .catch(() => {});
    process.exit(0);
  };
  process.on('SIGINT', leave);
  process.on('SIGTERM', leave);
  say(`the agent is up${emulator ? ' (emulators)' : ''}; Ctrl-C to leave`);
}

main().catch((problem) => {
  console.error(problem);
  process.exit(1);
});
