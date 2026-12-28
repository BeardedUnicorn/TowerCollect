// What the agent does on the Mac: the capture tool run in its several ways, and the files it
// reads. The agent's own logic (agent.ts) is apart from it, so that it can be tested with none.

import { execFile, execFileSync, spawn, type ChildProcess } from 'node:child_process';
import { appendFileSync, closeSync, existsSync, mkdirSync, openSync, readFileSync, readSync, renameSync, statSync } from 'node:fs';
import { hostname } from 'node:os';
import type { DissonantPresets, MacPower, RunSummary, TournamentStanding } from '@towercollect/protocol';
import type { Account } from '@towercollect/protocol/account';
import type { BuildStep } from '@towercollect/protocol/builds';
import type { Causes, CausesAsked } from '@towercollect/protocol/causes';
import type { ChangesAt } from '@towercollect/protocol/changes';
import { cardSwitchSaid, dissonantPresets, workshopSwitchSaid, lastWords, powerSaid, presetNames, switchNotSaid } from './rules.ts';

/// How a program the agent started came to its end.
export interface Ended {
  code: number | null;
  signal: string | null;
  /// Why it could not be started at all.
  error?: string;
  /// The last thing it printed.
  words: string | null;
}

export interface Child {
  /// Never rejects.
  ended: Promise<Ended>;
  stop(): void;
  /// Ends it without asking: for one that has not stopped when asked (a tool that has hung).
  kill?(): void;
}

/// A capture started in place of one the agent stopped: how many starts there have been, and why
/// (the tool is told it is a start again, and does not repeat what its options asked for once).
export interface StartedAgain { starts: number; reason: string }
/// The presets the agent set in the game for a start, just before the capture: said to the tool, which would else
/// read them from an export written before the switch (WorkshopPresets.swift, `presetsSetBefore`).
export interface PresetsSet { cards?: string; workshop?: string; at: number }

/// How a build of the tool went: `why` is null where there is a new one, or nothing had changed.
export interface Built { seconds: number; why: string | null }

export interface Machine {
  host: string;
  /// The upgrade presets the player has, by name.
  presets(): string[];
  /// Those of them for Dissonant runs, with their cards; null where there is none.
  dissonantPresets(): DissonantPresets | null;
  /// The runs there are. Rejects with why they could not be read.
  history(): Promise<RunSummary[]>;
  /// What the game's latest export says of the card presets and tournaments (`--catalog-json`).
  exportCatalog(): Promise<ExportCatalog>;
  /// The labs, the Dissonant runs and the labs worth most next (`account.ts`, at the root). Rejects with why not.
  account(): Promise<Account | null>;
  /// What was raised in the account between the battles recorded (`changes.ts`, at the root), the oldest first.
  changes(): Promise<ChangesAt[]>;
  /// What each battle recorded was played with (`builds.ts`, at the root), the oldest first.
  battleBuilds(): Promise<BuildStep[]>;
  /// Why one battle's figures went as they did (`causes.ts`, at the root). Rejects with why not.
  causes(asked: CausesAsked): Promise<Causes>;
  /// What the Mac runs on, or null where the system does not say.
  power(): Promise<MacPower | null>;
  /// Why a viewer of the past runs cannot be started, or null when it can.
  noViewer(): string | null;
  startViewer(): Child;
  /// Builds the capture tool where its sources have changed, and says how long it took and why it
  /// could not be. One asked for while another is under way is that one.
  build(): Promise<Built>;
  startCapture(args: string[], again?: StartedAgain, set?: PresetsSet | null): Child;
  openGame(): void;
  /// Runs the tool once to switch the game's card preset at its main menu.
  switchCards(name: string): Promise<{ done: boolean; message: string; cardPreset?: string; presets: string[] }>;
  /// Runs the tool once to switch the game's Workshop preset, with no battle in hand.
  switchWorkshop(name: string): Promise<{ done: boolean; message: string; workshopPreset?: string; presets: string[] }>;
}

/// The tool's --catalog-json: the export it would read, and what it says. `refused`: the export is
/// there and macOS refuses it (another app's data: the Mac app's Setup says how to allow it).
export interface ExportCatalog {
  found: boolean;
  refused: boolean;
  path?: string;
  ageSeconds?: number;
  cardPresets: string[];
  cardPreset?: string;
  /// The Workshop presets with levels kept, and the one in use (a tool built before 2026-12-17 does not say).
  workshopPresets?: string[];
  workshopPreset?: string;
  tournament?: TournamentStanding;
  /// Whether the tool as built can enter a tournament: said with no export too (a tool built
  /// before 2026-12-15 does not say).
  tournamentEntry?: boolean;
  gameVersion?: number;
  /// Whether a battle was on as the export was written (absent where it does not say, and from a
  /// tool built before 2026-12-17).
  roundActive?: boolean;
}

export interface Places {
  repo: string;
  /// ~/Library/Application Support/towercollect
  support: string;
  socketFile: string;
  game: string;
}

/// The capture tool as built: ./capture builds the release one. (TOWER_REMOTE_TOOL names another.)
export function toolBinary(repo: string): string | null {
  const named = process.env.TOWER_REMOTE_TOOL;
  if (named) return named;
  return ['release', 'debug'].map((kind) => `${repo}/.build/${kind}/towercollect`).find((path) => existsSync(path)) ?? null;
}

const notBuilt = 'The capture is not built yet';

/// Whether a capture is among the commands running on this Mac (`ps -axo args=`). A viewer of past
/// runs is the same program and is none: it reads no screen, so a build does it no harm.
export function captureAmong(commands: string): boolean {
  return commands.split('\n').some((line) => /^(\S.*\/)?towercollect( |$)/.test(line.trim()) && !/ --(browse|replay|catalog-json|history-json|recogniser-worker)\b/.test(line));
}

/// Builds the capture tool as the agent starts, and before a capture, so the tool it runs is never
/// older than the sources beside it (a tool from before a change knows none of the change's options).
/// It is swift's own incremental build: a second or two when nothing has changed. Says why, if it fails.
async function buildTool(repo: string): Promise<Built> {
  // At background priority with a capture running (the agent may be started again beside one): a
  // build at full speed comes with the capture's text recognition hanging. With none, at full
  // speed: until 2026-12-17 every one was in the background, and those of that day took five minutes
  // with nobody to give way to, and a start waited for them. (Where the commands cannot be read, one
  // is taken to be running.)
  const gently = await new Promise<boolean>((done) => {
    execFile('/bin/ps', ['-axo', 'args='], { timeout: 10_000, maxBuffer: 16 << 20 }, (error, stdout) => done(error ? true : captureAmong(String(stdout))));
  });
  const swift = ['swift', 'build', '-c', 'release', '--package-path', repo];
  const [program, args] = gently ? ['/usr/sbin/taskpolicy', ['-b', ...swift]] as const : ['/usr/bin/env', swift] as const;
  return new Promise((done) => {
    const began = Date.now();
    execFile(program, args, { cwd: repo, maxBuffer: 16 << 20 }, (error, stdout, stderr) => {
      const seconds = Math.round((Date.now() - began) / 1000);
      const errors = (String(stdout) + String(stderr)).split('\n').filter((line) => /error/i.test(line)).slice(0, 3).join(' | ');
      // (Which version it was built from, kept beside it for the tool to say, as ./capture does.)
      if (!error) stampTool(repo);
      done({ seconds, why: error ? errors || error.message.split('\n')[0] : null });
    });
  });
}

/// What tools/version.sh says of a checkout: its version, or its commit with --commit. Null where it says nothing.
export function versionSaid(repo: string, ...asked: string[]): string | null {
  try {
    return execFileSync(`${repo}/tools/version.sh`, asked, { encoding: 'utf8', timeout: 10_000, stdio: ['ignore', 'pipe', 'ignore'] }).trim() || null;
  } catch {
    return null;
  }
}
const stampTool = (repo: string) => { versionSaid(repo, '--stamp', `${repo}/.build/release/towercollect`); };

/// Whether there is a tool at all to go on with.
export const toolIsBuilt = (repo: string) => toolBinary(repo) !== null;

/// A program's end, heard whichever way it comes. `words` gives the last thing it printed.
function ending(child: ChildProcess, words: () => string | null): Promise<Ended> {
  return new Promise((done) => {
    child.once('error', (problem) => done({ code: null, signal: null, error: problem.message, words: null }));
    child.once('close', (code, signal) => done({ code, signal, words: words() }));
  });
}

/// What was added to a file since it was `from` bytes long, at most the last 16 KB of it.
function addedSince(file: string, from: number): string {
  try {
    const size = statSync(file).size;
    const start = Math.max(size < from ? 0 : from, size - 16_384);
    const buffer = Buffer.alloc(size - start);
    const descriptor = openSync(file, 'r');
    try {
      readSync(descriptor, buffer, 0, buffer.length, start);
    } finally {
      closeSync(descriptor);
    }
    return buffer.toString('utf8');
  } catch {
    return '';
  }
}

export function realMachine({ repo, support, socketFile, game }: Places): Machine {
  let building: Promise<Built> | null = null;
  // The runs' folder, where it is not the repository's own (for trying the agent out).
  const out = process.env.TOWER_REMOTE_OUT;
  /// What one of the scripts at the root works out with TheTowerSDK, as the line of JSON it prints. At
  /// background priority, as the tool is built: it may run beside a capture.
  const reckoned = <T>(script: string, ...asked: string[]) => new Promise<T>((done, fail) => {
    execFile('/usr/sbin/taskpolicy', ['-b', process.execPath, `${repo}/node_modules/tsx/dist/cli.mjs`, `${repo}/${script}`, ...asked], { cwd: repo, timeout: 120_000, maxBuffer: 4 << 20 }, (error, stdout, stderr) => {
      if (error) return fail(new Error(lastWords(String(stderr)) ?? error.message.split('\n')[0]));
      try {
        done(JSON.parse(stdout) as T);
      } catch (problem) {
        fail(problem);
      }
    });
  });

  return {
    host: hostname(),

    presets() {
      try {
        return presetNames(readFileSync(`${repo}/upgrade-presets.json`, 'utf8'));
      } catch {
        return [];
      }
    },

    dissonantPresets() {
      try {
        return dissonantPresets(readFileSync(`${repo}/upgrade-presets.json`, 'utf8'));
      } catch {
        return null;
      }
    },

    history() {
      const binary = toolBinary(repo);
      if (!binary) return Promise.reject(new Error(notBuilt));
      return new Promise((done, fail) => {
        execFile(binary, ['--history-json', ...(out ? [out] : [])], { cwd: repo, maxBuffer: 64 << 20 }, (error, stdout, stderr) => {
          if (error) return fail(new Error(lastWords(String(stderr)) ?? error.message.split('\n')[0]));
          try {
            done(JSON.parse(stdout) as RunSummary[]);
          } catch (problem) {
            fail(problem);
          }
        });
      });
    },

    exportCatalog() {
      const binary = toolBinary(repo);
      if (!binary) return Promise.reject(new Error(notBuilt));
      return new Promise((done, fail) => {
        execFile(binary, ['--catalog-json'], { cwd: repo, timeout: 30_000, maxBuffer: 4 << 20 }, (error, stdout, stderr) => {
          if (error) return fail(new Error(lastWords(String(stderr)) ?? error.message.split('\n')[0]));
          try {
            done(JSON.parse(stdout) as ExportCatalog);
          } catch (problem) {
            fail(problem);
          }
        });
      });
    },

    account: () => reckoned<Account | null>('account.ts', '--in-hand'),
    // (Of the runs the history is of, where they are not the repository's own.)
    changes: () => reckoned<ChangesAt[]>('changes.ts', ...(out ? [out] : [])),
    battleBuilds: () => reckoned<BuildStep[]>('builds.ts', ...(out ? [out] : [])),
    causes: (asked) => reckoned<Causes>('causes.ts', out ?? `${repo}/out`, JSON.stringify(asked)),

    power() {
      return new Promise((done) => {
        execFile('/usr/bin/pmset', ['-g', 'batt'], { timeout: 10_000 }, (error, stdout) => done(error ? null : powerSaid(String(stdout))));
      });
    },

    noViewer() {
      if (!toolBinary(repo)) return notBuilt;
      return existsSync(out ?? `${repo}/out`) ? null : 'There are no runs yet';
    },

    startViewer() {
      let printed = '';
      const child = spawn(toolBinary(repo)!, ['--browse', ...(out ? [out] : []), '--remote', socketFile], { cwd: repo, stdio: ['ignore', 'pipe', 'pipe'] });
      for (const stream of [child.stdout, child.stderr]) {
        stream.setEncoding('utf8');
        stream.on('data', (chunk: string) => { printed = (printed + chunk).slice(-4000); });
      }
      return { ended: ending(child, () => lastWords(printed)), stop: () => { child.kill('SIGTERM'); } };
    },

    build() {
      // (TOWER_REMOTE_NO_BUILD=1: the tool is gone on with as it is, for trying the agent out.)
      if (process.env.TOWER_REMOTE_NO_BUILD === '1') return Promise.resolve({ seconds: 0, why: null });
      building ??= buildTool(repo).finally(() => { building = null; });
      return building;
    },

    startCapture(args, again, set) {
      mkdirSync(support, { recursive: true });
      const file = `${support}/capture-launch.log`;
      if (existsSync(file) && statSync(file).size > 5 << 20) renameSync(file, `${file}.1`);
      appendFileSync(file, `\n=== ${new Date().toLocaleString('sv')}  ./capture ${args.join(' ')}\n`);
      const from = statSync(file).size;
      const log = openSync(file, 'a');
      // (In a group of its own: Ctrl-C in the agent's terminal is for the agent alone.)
      // (A start in place of a capture that stopped answering is said to ./capture, which says it to the tool.)
      const env = { ...process.env, ...(again ? { TOWER_CAPTURE_STARTS: String(again.starts), TOWER_CAPTURE_REASON: again.reason } : {}), ...(set ? { TOWER_PRESETS_SET: JSON.stringify(set) } : {}) };
      const child = spawn(process.env.TOWER_REMOTE_CAPTURE ?? `${repo}/capture`, args, { cwd: repo, stdio: ['ignore', log, log], detached: true, env });
      closeSync(log);
      const ended = ending(child, () => lastWords(addedSince(file, from)));
      return {
        ended,
        // To all of its group, as Ctrl-C in a terminal goes to all that runs there: ./capture
        // takes no notice itself, and waits for the tool, which saves what it has read and ends.
        stop: () => {
          if (child.pid === undefined || child.exitCode !== null || child.signalCode !== null) return;
          try {
            process.kill(-child.pid, 'SIGINT');
          } catch {
            // It has ended meanwhile.
          }
        },
        // To all of its group too: ./capture ends with the tool, and does not start it again
        // (a tool that was killed was stopped by somebody).
        kill: () => {
          if (child.pid === undefined || child.exitCode !== null || child.signalCode !== null) return;
          try {
            process.kill(-child.pid, 'SIGKILL');
          } catch {
            // It has ended meanwhile.
          }
        },
      };
    },

    openGame() {
      execFile('open', ['-ga', game], () => {});
    },

    switchCards(name) {
      const binary = toolBinary(repo);
      if (!binary) return Promise.resolve({ done: false, message: notBuilt, presets: [] });
      return new Promise((done) => {
        execFile(binary, ['--card-preset', name], { cwd: repo, timeout: 60_000, maxBuffer: 1 << 20 }, (error, stdout) => {
          const said = cardSwitchSaid(String(stdout));
          // The tool ends with a status when the switch was not made: what it printed says why.
          if (error && said.message === switchNotSaid) said.message = error.message.split('\n')[0];
          done(said);
        });
      });
    },

    switchWorkshop(name) {
      const binary = toolBinary(repo);
      if (!binary) return Promise.resolve({ done: false, message: notBuilt, presets: [] });
      return new Promise((done) => {
        execFile(binary, ['--workshop-preset', name], { cwd: repo, timeout: 60_000, maxBuffer: 1 << 20 }, (error, stdout) => {
          const said = workshopSwitchSaid(String(stdout));
          if (error && said.message === switchNotSaid) said.message = error.message.split('\n')[0];
          done(said);
        });
      });
    },
  };
}
