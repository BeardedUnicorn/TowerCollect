// The Mac agent: it runs TowerCollect's captures, serves the Mac app, and is the one part of
// TowerCollect that touches the network (only while the phone link is on).
//
//   Mac app  <->  this agent (macLink.ts, on this Mac alone)
//   phone app  <->  Firebase Realtime Database  <->  this agent   (the phone link: phoneLink.ts)
//   this agent  <->  towercollect --remote   (its Unix socket: toolSocket.ts)
//
// It listens on a Unix socket for the capture tool, which tells it the run and takes its commands
// (Sources/towercollect/RemoteLink.swift). The Mac app is drawn from what it keeps (the run, the
// history, its own log) and the tool's dashboard, and its commands are taken as a phone's are. With
// no capture running it is still there: it serves the run history, starts a viewer of past runs for
// the dashboards (towercollect --browse, which taps nothing), and starts a capture when asked.
//
//   pnpm agent                       runs it, the phone link as it was last left
//   pnpm agent --login               signs in first, in a window of the browser, and turns the link on
//   pnpm agent --logout              forgets the sign-in on this Mac
//   pnpm agent --invite EMAIL        lets an account in (--uninvite EMAIL shuts it out): its owner only
//
// The Mac app starts it by itself (and a capture it starts then has the app's Screen Recording and
// Accessibility grants). Run by hand from a Terminal tab, a capture has that terminal's. Its log is
// plain lines in the terminal (--plain is still taken, and changes nothing), and in agent.log.

import { buildSaid, inviteKey, invitesPath, macLinkFile, socketPath } from '@towercollect/protocol';
import type { Causes } from '@towercollect/protocol/causes';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { connect } from 'node:net';
import { homedir } from 'node:os';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setLogLevel } from 'firebase/app';
import { ref, remove, set } from 'firebase/database';
import { Agent } from './agent.ts';
import { keepAwake, type Awake } from './awake.ts';
import { LocalStore } from './localStore.ts';
import { Log, colourful } from './log.ts';
import { MacLink } from './macLink.ts';
import { realMachine, toolBinary, toolIsBuilt, versionSaid } from './machine.ts';
import { Presets } from './presets.ts';
import { PhoneLink, inviteHint, named, notLetIn, restored, webConfig } from './phoneLink.ts';
import { askedFor, someoneListens } from './rules.ts';
import { fileKeep, keychain, type Keep } from './session.ts';

// MARK: - Where things are

const env = process.env;
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
// (TOWER_REMOTE_SUPPORT names another place, for trying the agent out beside the one in use.)
const support = env.TOWER_REMOTE_SUPPORT ?? `${homedir()}/Library/Application Support/towercollect`;
const socketFile = env.TOWER_REMOTE_SOCKET ?? socketPath(homedir());
const macFile = env.TOWER_REMOTE_SUPPORT ? `${support}/ui.json` : macLinkFile(homedir());
const emulator = env.TOWER_REMOTE_EMULATOR === '1';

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

/// This Mac's own id, made the first time.
function machineId(): string {
  const file = `${support}/machine-id`;
  if (existsSync(file)) return readFileSync(file, 'utf8').trim();
  const id = randomUUID();
  writeFileSync(file, id + '\n');
  return id;
}

const keep: Keep = emulator ? fileKeep(`${support}/sign-in.json`) : keychain;

// MARK: - Letting people in

async function invite(email: string, letIn: boolean): Promise<never> {
  const config = webConfig(support, repo, env, emulator);
  if (!config) return stop(`The Firebase project's settings are not here: copy remote/app/.env.example to remote/app/.env and fill it in, or put them in ${support}/remote.json`, 2);
  const account = await restored(config, keep, emulator);
  if (!account) return stop('Nobody is signed in on this Mac: run pnpm agent --login', 2);
  const why = await notLetIn(account);
  if (why) return stop(`${why} ${inviteHint(account.user)}`, 2);
  const place = ref(account.db, `${invitesPath}/${inviteKey(email)}`);
  try {
    await (letIn ? set(place, true) : remove(place));
  } catch (problem) {
    return stop(/permission.denied/i.test(words(problem)) ? 'Only the owner of this TowerCollect may let people in or shut them out' : `That could not be done: ${words(problem)}`, 1);
  }
  log.event('sign-in', `The account ${email} ${letIn ? 'may now sign in, on a phone and on a Mac' : 'is shut out from now on'} (asked by ${named(account.user)})`);
  process.exit(0);
}

// MARK: - Start

async function run(login: boolean) {
  // One agent to a Mac. Two would each do every command: two captures started and tapping the
  // same game, two tools switching the cards at once (2026-12-09).
  if (existsSync(socketFile) && (await someoneListens(socketFile, (path) => connect(path)))) {
    stop(`Another agent is already running on this Mac (it is listening on ${socketFile}). Stop that one first: two would each do every command.`, 1);
  }

  let awake: Awake | null = null;
  let leaving = false;
  let toldAt = 0;
  const phoneLink = new PhoneLink({
    log, keep, emulator, support, repo, env,
    noBrowser: env.TOWER_REMOTE_NO_BROWSER === '1',
    // (Printed, and not logged: the address has the window's one-time code in it.)
    opened: (address) => console.log(`                     if it does not open, go to ${address}`),
  });
  // What the Mac app is drawn from: the agent's own tree, on this Mac.
  const local = new LocalStore();
  const mac: MacLink = new MacLink({ local, log, file: macFile, changed: () => agent.macChanged(), causes: (run, battle): Promise<Causes> => agent.causes(run, battle),
    presets: new Presets({
      repo, out: env.TOWER_REMOTE_OUT ?? `${repo}/out`, tool: () => toolBinary(repo), capturing: () => agent.capturing, folders: (run) => agent.foldersOf(run),
      saved: (backup) => {
        log.event('agent', `The upgrade presets were saved from the Mac app${backup ? ', and a copy of them as they were is kept' : ''}`);
        if (backup) log.detail('agent', `Detail: the copy is ${backup}`);
        agent.tellPresets();
      },
    }) });
  const toldFile = `${support}/tournament-told.json`;
  const told = {
    read: (): unknown => { try { return JSON.parse(readFileSync(toldFile, 'utf8')); } catch { return null; } },
    write: (value: unknown) => { try { writeFileSync(toldFile, JSON.stringify(value) + '\n'); } catch (problem) { log.detail('agent', `What was told of the tournament was not kept: ${words(problem)}`); } },
  };
  // What was told of the labs, the speed-ups and an idle tower, kept the same way.
  const accountToldFile = `${support}/account-told.json`;
  const accountTold = {
    read: (): unknown => { try { return JSON.parse(readFileSync(accountToldFile, 'utf8')); } catch { return null; } },
    write: (value: unknown) => { try { writeFileSync(accountToldFile, JSON.stringify(value) + '\n'); } catch (problem) { log.detail('agent', `What was told of the labs was not kept: ${words(problem)}`); } },
  };
  // What the player has asked to be kept (plans.ts): written whole, beside its place, and put there in one step.
  const plansFile = `${support}/plans.json`;
  const plans = {
    read: (): unknown => { try { return JSON.parse(readFileSync(plansFile, 'utf8')); } catch { return null; } },
    write: (value: unknown) => {
      try {
        writeFileSync(`${plansFile}.new`, JSON.stringify(value, null, 2) + '\n', { mode: 0o600 });
        renameSync(`${plansFile}.new`, plansFile);
      } catch (problem) { log.warn('agent', `The setups, the queue and the goal were not kept: ${words(problem)}`); }
    },
  };
  const machine = realMachine({ repo, support, socketFile, game: env.TOWER_GAME_APP ?? 'The Tower' });
  const build = { version: versionSaid(repo), commit: versionSaid(repo, '--commit') };
  const agent: Agent = new Agent({
    store: null,
    local,
    phoneLink,
    machine,
    told,
    accountTold,
    plans,
    log, socketFile, machineId: machineId(), build,
    terminal: mac.viewer,
    elsewhere(host) {
      void phoneLink.off(`Another Mac (${host}) is already running an agent for this account. An account has one Mac at a time: stop that one first.`);
    },
  });
  phoneLink.agent = agent;

  // The first Ctrl-C stops the capture the agent started, which saves what it has read, and leaves
  // in good order, in two seconds at most (a Mac that is offline has no database to say goodbye
  // to); the second leaves at once. A terminal that is closed leaves the capture running.
  const leave = async (status = 0, stopCapture = false) => {
    if (leaving) {
      // (One Ctrl-C can come twice: from the terminal, and from what ran this.)
      if (Date.now() - toldAt < 1000) return;
      process.exit(130);
    }
    leaving = true;
    toldAt = Date.now();
    if (stopCapture && agent.startedCapture) {
      log.event('agent', 'Stopping the capture: it saves what it has read');
      if (!(await agent.stopCapture())) log.warn('agent', 'The capture has not stopped yet');
    }
    log.event('agent', 'The agent is stopping');
    awake?.stop();
    await Promise.race([agent.leave(), new Promise((done) => setTimeout(done, 2000))]);
    await phoneLink.close();
    await mac.close();
    if (existsSync(socketFile)) unlinkSync(socketFile);
    process.exit(status);
  };
  process.on('SIGINT', () => void leave(0, true));
  for (const signal of ['SIGTERM', 'SIGHUP'] as const) process.on(signal, () => void leave());
  process.on('unhandledRejection', (problem) => log.warn('agent', `Something went wrong, and the agent goes on: ${problem instanceof Error ? problem.stack ?? problem.message : problem}`));

  log.start();
  if (env.TOWER_REMOTE_ALLOW_SLEEP !== '1') awake = keepAwake(log, process.pid);
  await agent.start();
  const port = await mac.listen().catch((problem) => {
    log.warn('agent', `The Mac app cannot be connected: ${words(problem)}`);
    return null;
  });
  log.event('agent', `The agent is up, ${build.version ? 'version ' : ''}${buildSaid(build)}${emulator ? ' (emulators)' : ''}`);
  if (port) log.detail('agent', `Detail: the Mac app is served on 127.0.0.1:${port}`);
  // The phone link, as it was left: no window opens by itself (--login asks for one).
  if (login) void phoneLink.on({ login: true }).then((why) => { if (why === null) phoneLink.keepOn(); });
  else if (await phoneLink.wasOn()) void phoneLink.on();
  else log.say('sign-in', 'The phone link is off: the Mac app turns it on');
  if (env.TOWER_REMOTE_NO_BUILD !== '1') {
    // The history and the viewer are the tool's to give: it is built first. (A capture asked for
    // meanwhile waits for this same build: agent.ts `startCapture`.) One that fails is gone on without.
    log.say('agent', 'Building the capture');
    const { seconds, why } = await machine.build();
    if (why) log.warn('agent', `The capture did not build (${seconds}s): ${why}. ${toolIsBuilt(repo) ? 'Going on with the one already built.' : 'There is none to go on with.'}`);
    else {
      log.say('agent', `The capture is built (${seconds}s)`);
      agent.toolBuilt();
    }
  }
  await agent.refreshHistory();
}

async function main() {
  const asked = askedFor(process.argv.slice(2));
  if (asked.what === 'wrong') {
    console.error(`${asked.why}\n\n  pnpm agent                  run it, the phone link as it was last left\n  pnpm agent --login          sign in first, in a window of the browser, and turn the phone link on\n  pnpm agent --logout         forget the sign-in on this Mac\n  pnpm agent --invite EMAIL   let an account in (--uninvite EMAIL shuts it out)`);
    process.exit(2);
  }
  if (asked.what === 'logout') {
    await keep.clear();
    log.event('sign-in', 'Signed out on this Mac');
    process.exit(0);
  }
  if (asked.what === 'run') return run(asked.login);
  await invite(asked.email, asked.what === 'invite');
}

main().catch((problem) => stop(`The agent could not start: ${words(problem)}`, 1));
