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
//   pnpm agent                       runs it, signed in as last time
//   pnpm agent --login               signs in first, in a window of the browser
//   pnpm agent --plain               runs it with its log as plain lines (also with --login)
//   pnpm agent --logout              forgets the sign-in on this Mac
//   pnpm agent --invite EMAIL        lets an account in (--uninvite EMAIL shuts it out): its owner only
//
// Run it from a Terminal tab, so a capture it starts has that terminal's Screen Recording and
// Accessibility grants. In a terminal it shows the capture's own dashboard, with its log as the
// last panel (screen.ts). This file puts it together; what it does is agent.ts.

import { accountRoot, branch, inviteKey, invitesPath, socketPath } from '@towercollect/protocol';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import { connect } from 'node:net';
import { homedir } from 'node:os';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deleteApp, initializeApp, setLogLevel, type FirebaseApp } from 'firebase/app';
import { connectAuthEmulator, initializeAuth, onIdTokenChanged, type Auth, type User } from 'firebase/auth';
import { connectDatabaseEmulator, get, getDatabase, ref, remove, set, type Database } from 'firebase/database';
import { Agent } from './agent.ts';
import { keepAwake, type Awake } from './awake.ts';
import { Log, colourful } from './log.ts';
import { askToSignIn, type WebConfig } from './login.ts';
import { buildDashboard, buildTool, dashboardBinary, dashboardIsCurrent, realMachine, toolIsBuilt } from './machine.ts';
import { askedFor, someoneListens } from './rules.ts';
import { Screen, dashboardProcess, restoreTerminal, type Standing } from './screen.ts';
import { fileKeep, keychain, persistence, type Keep } from './session.ts';
import { databaseStore } from './store.ts';

// MARK: - Where things are

const env = process.env;
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
// (TOWER_REMOTE_SUPPORT names another place, for trying the agent out beside the one in use.)
const support = env.TOWER_REMOTE_SUPPORT ?? `${homedir()}/Library/Application Support/towercollect`;
const socketFile = env.TOWER_REMOTE_SOCKET ?? socketPath(homedir());
const emulator = env.TOWER_REMOTE_EMULATOR === '1';
const signInEmulator = 'http://127.0.0.1:9099';

mkdirSync(support, { recursive: true });
// (Trying it out on the emulators leaves the real log alone.)
const logFile = env.TOWER_REMOTE_LOG ?? (emulator ? undefined : `${support}/agent.log`);
const log = new Log({
  file: logFile,
  verbose: env.TOWER_REMOTE_VERBOSE === '1',
  colour: colourful(env, process.stdout.isTTY === true),
});
// What Firebase itself would warn of is said here, where it is known what it means.
setLogLevel('error');

const words = (problem: unknown) => (problem instanceof Error ? problem.message : String(problem));
function stop(text: string, status: number): never {
  log.warn('agent', text);
  process.exit(status);
}

/// The Firebase project's web app: from remote.json beside the agent's other files, or from the
/// phone app's own settings (remote/app/.env).
function webConfig(): WebConfig | null {
  if (emulator) return { apiKey: 'emulator', projectId: 'towercollect-remote', databaseURL: 'http://127.0.0.1:9000?ns=towercollect-remote-default-rtdb' };
  const file = `${support}/remote.json`;
  const said: Partial<WebConfig> = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
  const app = `${repo}/remote/app/.env`;
  const lines = new Map((existsSync(app) ? readFileSync(app, 'utf8') : '').split('\n').flatMap((line) => {
    const found = /^\s*(VITE_FIREBASE_\w+)\s*=\s*"?([^"]*?)"?\s*$/.exec(line);
    return found && found[2] !== '' ? [[found[1], found[2]] as const] : [];
  }));
  const apiKey = said.apiKey ?? lines.get('VITE_FIREBASE_API_KEY');
  const projectId = said.projectId ?? lines.get('VITE_FIREBASE_PROJECT_ID');
  const databaseURL = env.TOWER_REMOTE_DATABASE_URL ?? said.databaseURL ?? lines.get('VITE_FIREBASE_DATABASE_URL');
  if (!apiKey || !projectId || !databaseURL) return null;
  return { apiKey, projectId, databaseURL, authDomain: said.authDomain ?? lines.get('VITE_FIREBASE_AUTH_DOMAIN'), appId: said.appId ?? lines.get('VITE_FIREBASE_APP_ID') };
}

/// This Mac's own id, made the first time.
function machineId(): string {
  const file = `${support}/machine-id`;
  if (existsSync(file)) return readFileSync(file, 'utf8').trim();
  const id = randomUUID();
  writeFileSync(file, id + '\n');
  return id;
}

// MARK: - Signing in

const keep: Keep = emulator ? fileKeep(`${support}/sign-in.json`) : keychain;

interface SignedIn { app: FirebaseApp; auth: Auth; user: User; db: Database }

/// The sign-in kept on this Mac, taken up again, or null when there is none that is any good.
async function restored(config: WebConfig): Promise<SignedIn | null> {
  const app = initializeApp(config);
  const auth = initializeAuth(app, { persistence: persistence(keep) });
  if (emulator) connectAuthEmulator(auth, signInEmulator, { disableWarnings: true });
  await auth.authStateReady();
  const user = auth.currentUser;
  if (!user) {
    await deleteApp(app);
    return null;
  }
  const db = getDatabase(app);
  if (emulator) connectDatabaseEmulator(db, '127.0.0.1', 9000);
  return { app, auth, user, db };
}

/// Signed in as last time, or the program ends saying what to do.
async function signedIn(config: WebConfig): Promise<SignedIn> {
  const kept = (await keep.read()) !== null;
  const account = await restored(config);
  return account ?? stop(kept ? 'the sign-in kept on this Mac is no longer good: run pnpm agent --login' : 'nobody is signed in on this Mac: run pnpm agent --login', 2);
}

const named = (user: User) => user.email ?? user.uid;
const refused = (problem: unknown) => /permission.denied/i.test(words(problem));

/// Why the account may not be used here, or null when it may. (A database not reached yet is no refusal.)
async function notLetIn({ user, db }: SignedIn): Promise<string | null> {
  try {
    await get(ref(db, `${accountRoot(user.uid)}/${branch.agent}`));
    return null;
  } catch (problem) {
    if (!refused(problem)) return null;
    return `${named(user)} has not been let in to this TowerCollect` + (user.emailVerified ? '' : ' (its email address has not been shown to be its own either)')
      + `. Its owner can, with: pnpm agent --invite ${user.email ?? 'your email'}`;
  }
}

/// Signs in, in a window of the browser. The window is told how it went here, and stays for
/// another try when the account has not been let in.
async function login(config: WebConfig): Promise<SignedIn> {
  log.say('sign-in', 'opening a window in the browser to sign in (five minutes)');
  let account: SignedIn | null = null;
  await askToSignIn(config, {
    emulator: emulator ? signInEmulator : undefined,
    // (TOWER_REMOTE_NO_BROWSER=1: no window is opened, and its address is only said.)
    ...(env.TOWER_REMOTE_NO_BROWSER === '1' ? { open: () => {} } : {}),
    // (Printed, and not logged: the address has the window's one-time code in it.)
    opened: (address) => console.log(`                     if it does not open, go to ${address}`),
    async accept(user) {
      try {
        await keep.write(JSON.stringify(user));
      } catch (problem) {
        log.warn('sign-in', words(problem));
        return { status: 500, text: 'Signed in, but the Mac could not keep the sign-in. The Terminal says why.' };
      }
      const tried = await restored(config);
      if (!tried) return { status: 500, text: 'The sign-in did not hold. Try again.' };
      const why = await notLetIn(tried);
      if (why === null) {
        account = tried;
        return null;
      }
      log.warn('sign-in', why);
      await tried.auth.signOut();
      await deleteApp(tried.app);
      return { status: 409, text: why };
    },
  }).catch((problem) => stop(`not signed in: ${words(problem)}`, 2));
  return account!;
}

async function invite({ db }: SignedIn, email: string, letIn: boolean): Promise<never> {
  const place = ref(db, `${invitesPath}/${inviteKey(email)}`);
  try {
    await (letIn ? set(place, true) : remove(place));
  } catch (problem) {
    return stop(refused(problem) ? 'only the owner of this TowerCollect may let people in or shut them out' : `could not be done: ${words(problem)}`, 1);
  }
  log.event('sign-in', letIn ? `${email} may now sign in, on a phone and on a Mac` : `${email} is shut out from now on`);
  process.exit(0);
}

// MARK: - The screen

/// Whether there is a terminal for the agent's screen to draw on.
const terminal = process.stdin.isTTY === true && process.stdout.isTTY === true && env.TERM !== 'dumb';

/// The dashboard's program, built when its sources are newer, or null when there is none to run.
async function readyDashboard(): Promise<string | null> {
  if (env.TOWER_REMOTE_NO_BUILD !== '1' && !dashboardIsCurrent(repo)) {
    log.say('agent', 'building the dashboard (go build)');
    const { seconds, why } = await buildDashboard(repo);
    if (why) log.warn('agent', `the dashboard did not build (${seconds}s): ${why}`);
    else log.say('agent', `the dashboard is built (${seconds}s)`);
  }
  const binary = dashboardBinary(repo);
  return existsSync(binary) ? binary : null;
}

/// A path as it is short to read: the home folder as ~.
const shortPath = (path: string) => (path.startsWith(homedir()) ? `~${path.slice(homedir().length)}` : path);

// MARK: - Start

async function run(login_: boolean, plain: boolean, config: WebConfig) {
  // One agent to a Mac. Two would each do every command the phone sends: two captures started
  // and tapping the same game, two tools switching the cards at once (2026-12-09).
  if (existsSync(socketFile) && (await someoneListens(socketFile, (path) => connect(path)))) {
    stop(`another agent is already running on this Mac (it is listening on ${socketFile}). Stop that one first: two would each do every command.`, 1);
  }
  if (emulator) log.say('agent', 'using the Firebase emulators on this Mac: nothing goes to the cloud');
  const account = login_ ? await login(config) : await signedIn(config);
  const why = login_ ? null : await notLetIn(account);
  if (why) stop(why, 2);
  log.event('sign-in', `signed in as ${named(account.user)}`);
  const dashboard = !plain && terminal ? await readyDashboard() : null;
  if (!plain && terminal && !dashboard) log.warn('agent', 'there is no dashboard to show (./capture builds it, and needs Go): the log goes on as plain lines');

  let awake: Awake | null = null;
  let leaving = false;
  let toldAt = 0;
  // The first Ctrl-C stops the capture the agent started, which saves what it has read, and leaves
  // in good order, in two seconds at most (a Mac that is offline has no database to say goodbye
  // to); the second leaves at once. A terminal that is closed leaves the capture running.
  const leave = async (status = 0, stopCapture = false) => {
    if (leaving) {
      // (One Ctrl-C can come twice: from the terminal, and from what ran this.)
      if (Date.now() - toldAt < 1000) return;
      screen?.abandon();
      process.exit(130);
    }
    leaving = true;
    toldAt = Date.now();
    if (stopCapture && agent.startedCapture) {
      log.event('agent', 'stopping the capture: it saves what it has read (Ctrl-C again leaves without waiting)');
      if (!(await agent.stopCapture())) log.warn('agent', 'the capture has not stopped yet');
    }
    log.event('agent', 'leaving');
    awake?.stop();
    await Promise.race([agent.leave(), new Promise((done) => setTimeout(done, 2000))]);
    if (existsSync(socketFile)) unlinkSync(socketFile);
    await screen?.close();
    process.exit(status);
  };
  // The capture's dashboard, in this terminal, with the agent's log under it.
  const screen = dashboard === null ? null : new Screen({
    log,
    start: () => dashboardProcess(dashboard, `${support}/agent-dash.log`),
    standing: () => standing(),
    // q or Ctrl-C with no capture shown: one this agent started that is still starting is
    // stopped; with none, the agent leaves.
    nothingToStop() {
      if (!agent.startedCapture) return void leave(0);
      log.event('agent', 'stopping the capture that is starting (q); the agent goes on');
      void agent.stopCapture();
    },
    logFile: logFile && shortPath(logFile),
    errorLog: shortPath(`${support}/agent-dash.log`),
    restoreTerminal,
    print: (line) => console.log(line),
  });
  /// The header of the screen with no capture to show.
  const standing = (): Standing => {
    const now = agent.standing();
    const facts = [`signed in as ${named(account.user)}`, now.phonesOnline === 0 ? 'no phone online' : `${now.phonesOnline} ${now.phonesOnline === 1 ? 'phone' : 'phones'} online`];
    if (!now.databaseUp) facts.push('database not reached');
    if (now.tool === 'capture' || now.tool === 'replay') {
      // (Shown, this is the header for the moment before its own comes.)
      const shown = screen?.showing !== null;
      return { mark: '●', word: `${now.tool === 'replay' ? 'a replay' : 'a capture'} is running`, tone: 'good', facts: shown ? facts : [...facts, 'its tool is of another version: build both from one checkout to see it here'] };
    }
    if (now.tool === 'browse') facts.push('a viewer of past runs serves the phone');
    if (now.startedCapture) return { mark: '◌', word: 'a capture is starting', tone: 'warn', facts };
    return { mark: '○', word: 'no capture running', tone: 'muted', facts };
  };
  const agent = new Agent({
    store: databaseStore(account.db, accountRoot(account.user.uid), log, () => {
      if (leaving) return;
      log.warn('sign-in', `${named(account.user)} is no longer let in to this TowerCollect`);
      void leave(2);
    }),
    machine: realMachine({ repo, support, socketFile, game: env.TOWER_GAME_APP ?? 'The Tower' }),
    log, socketFile, machineId: machineId(),
    ...(screen ? { terminal: screen } : {}),
    elsewhere(host) {
      log.warn('agent', `${host} is already running an agent for ${named(account.user)}. An account has one Mac at a time: two would each do every command. Stop that one first.`);
      void leave(1);
    },
  });
  process.on('SIGINT', () => void leave(0, true));
  for (const signal of ['SIGTERM', 'SIGHUP'] as const) process.on(signal, () => void leave());
  process.on('unhandledRejection', (problem) => log.warn('agent', `something went wrong, and the agent goes on: ${problem instanceof Error ? problem.stack ?? problem.message : problem}`));
  onIdTokenChanged(account.auth, (user) => {
    if (user || leaving) return;
    log.warn('sign-in', 'the sign-in is no longer good (signed out elsewhere, or its password changed): run pnpm agent --login');
    void leave(2);
  });

  log.start();
  if (screen && !screen.start()) log.warn('agent', `the dashboard could not be started (${dashboard}): the log goes on as plain lines`);
  if (env.TOWER_REMOTE_ALLOW_SLEEP !== '1') awake = keepAwake(log, process.pid);
  await agent.start();
  log.event('agent', `the agent is up${emulator ? ' (emulators)' : ''}; ` + (screen?.up ? 'q or Ctrl-C stops the capture shown, and with none the agent' : 'Ctrl-C stops it, and a capture it started'));
  if (env.TOWER_REMOTE_NO_BUILD !== '1') {
    // The history and the viewer are the tool's to give: it is built first (a capture started
    // from the phone builds the tool too, by ./capture). One that fails is gone on without.
    log.say('agent', 'building the capture tool (swift build -c release)');
    const { seconds, why } = await buildTool(repo);
    if (why) log.warn('agent', `the capture tool did not build (${seconds}s): ${why}. ${toolIsBuilt(repo) ? 'Going on with the tool already built.' : 'There is no tool to go on with.'}`);
    else log.say('agent', `the capture tool is built (${seconds}s)`);
  }
  await agent.refreshHistory();
}

async function main() {
  const asked = askedFor(process.argv.slice(2));
  if (asked.what === 'wrong') {
    console.error(`${asked.why}\n\n  pnpm agent                  run it, signed in as last time\n  pnpm agent --login          sign in first, in a window of the browser\n  pnpm agent --plain          run it with its log as plain lines, not the dashboard (also with --login)\n  pnpm agent --logout         forget the sign-in on this Mac\n  pnpm agent --invite EMAIL   let an account in (--uninvite EMAIL shuts it out)`);
    process.exit(2);
  }
  if (asked.what === 'logout') {
    await keep.clear();
    log.event('sign-in', 'signed out on this Mac');
    process.exit(0);
  }
  const config = webConfig();
  if (!config) return stop(`the Firebase project's settings are not here: copy remote/app/.env.example to remote/app/.env and fill it in, or put them in ${support}/remote.json`, 2);
  if (asked.what === 'run') return run(asked.login, asked.plain, config);
  await invite(await signedIn(config), asked.email, asked.what === 'invite');
}

main().catch((problem) => stop(`the agent could not start: ${words(problem)}`, 1));
