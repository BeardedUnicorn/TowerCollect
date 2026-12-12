// What the agent does on the Mac: the capture tool run in its several ways, and the files it
// reads. The agent's own logic (agent.ts) is apart from it, so that it can be tested with none.

import { execFile, spawn, type ChildProcess } from 'node:child_process';
import { appendFileSync, closeSync, existsSync, mkdirSync, openSync, readdirSync, readFileSync, readSync, renameSync, statSync } from 'node:fs';
import { hostname } from 'node:os';
import type { RunSummary } from '@towercollect/protocol';
import { cardSwitchSaid, lastWords, presetNames } from './rules.ts';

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
}

export interface Machine {
  host: string;
  /// The upgrade presets the player has, by name.
  presets(): string[];
  /// The runs there are. Rejects with why they could not be read.
  history(): Promise<RunSummary[]>;
  /// Why a viewer of the past runs cannot be started, or null when it can.
  noViewer(): string | null;
  startViewer(): Child;
  startCapture(args: string[]): Child;
  openGame(): void;
  /// Runs the tool once to switch the game's card preset at its main menu.
  switchCards(name: string): Promise<{ done: boolean; message: string; cardPreset?: string; presets: string[] }>;
}

export interface Places {
  repo: string;
  /// ~/Library/Application Support/towercollect
  support: string;
  socketFile: string;
  game: string;
}

/// The capture tool as built: ./capture builds the release one. (TOWER_REMOTE_TOOL names another.)
function toolBinary(repo: string): string | null {
  const named = process.env.TOWER_REMOTE_TOOL;
  if (named) return named;
  return ['release', 'debug'].map((kind) => `${repo}/.build/${kind}/towercollect`).find((path) => existsSync(path)) ?? null;
}

const notBuilt = 'the capture tool is not built yet (./capture builds it)';

/// Builds the capture tool as the agent starts, so the tool it runs is never older than the
/// sources beside it (a tool from before a change knows none of the change's options). It is
/// swift's own incremental build: a second or two when nothing has changed. Says why, if it fails.
export function buildTool(repo: string): Promise<{ seconds: number; why: string | null }> {
  return new Promise((done) => {
    const began = Date.now();
    execFile('swift', ['build', '-c', 'release', '--package-path', repo], { cwd: repo, maxBuffer: 16 << 20 }, (error, stdout, stderr) => {
      const seconds = Math.round((Date.now() - began) / 1000);
      const errors = (String(stdout) + String(stderr)).split('\n').filter((line) => /error/i.test(line)).slice(0, 3).join(' | ');
      done({ seconds, why: error ? errors || error.message.split('\n')[0] : null });
    });
  });
}

/// Whether there is a tool at all to go on with.
export const toolIsBuilt = (repo: string) => toolBinary(repo) !== null;

/// The dashboard's program (dashboard/, in Go), where ./capture builds it. (TOWER_DASHBOARD_BIN names another.)
export function dashboardBinary(repo: string): string {
  return process.env.TOWER_DASHBOARD_BIN || `${repo}/.build/dash/towercollect-dash`;
}

/// When the dashboard's newest source was changed (its .go files, go.mod and go.sum).
function newestDashboardSource(folder: string): number {
  let newest = 0;
  for (const entry of readdirSync(folder, { withFileTypes: true })) {
    const path = `${folder}/${entry.name}`;
    if (entry.isDirectory()) newest = Math.max(newest, newestDashboardSource(path));
    else if (/\.go$|^go\.(mod|sum)$/.test(entry.name)) newest = Math.max(newest, statSync(path).mtimeMs);
  }
  return newest;
}

/// Whether the dashboard's program is newer than its sources (or is one named elsewhere).
export function dashboardIsCurrent(repo: string): boolean {
  const binary = dashboardBinary(repo);
  if (process.env.TOWER_DASHBOARD_BIN) return true;
  return existsSync(binary) && statSync(binary).mtimeMs >= newestDashboardSource(`${repo}/dashboard`);
}

/// Builds the dashboard's program for the agent's screen when its sources are newer than it, as
/// ./capture does (`go build`; the first build fetches its libraries). Says why, if it fails;
/// `built` is false when nothing needed building.
export function buildDashboard(repo: string): Promise<{ seconds: number; built: boolean; why: string | null }> {
  const binary = dashboardBinary(repo);
  if (dashboardIsCurrent(repo)) return Promise.resolve({ seconds: 0, built: false, why: null });
  return new Promise((done) => {
    const began = Date.now();
    execFile('go', ['build', '-C', `${repo}/dashboard`, '-o', binary, './cmd/towercollect-dash'], { cwd: repo, maxBuffer: 16 << 20 }, (error, stdout, stderr) => {
      const seconds = Math.round((Date.now() - began) / 1000);
      if (!error) return done({ seconds, built: true, why: null });
      const missing = (error as NodeJS.ErrnoException).code === 'ENOENT';
      const said = (String(stdout) + String(stderr)).split('\n').filter((line) => line.trim() !== '').slice(0, 3).join(' | ');
      done({ seconds, built: true, why: missing ? 'Go is needed to build it (brew install go)' : said || error.message.split('\n')[0] });
    });
  });
}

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
  // The runs' folder, where it is not the repository's own (for trying the agent out).
  const out = process.env.TOWER_REMOTE_OUT;
  return {
    host: hostname(),

    presets() {
      try {
        return presetNames(readFileSync(`${repo}/upgrade-presets.json`, 'utf8'));
      } catch {
        return [];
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

    noViewer() {
      if (!toolBinary(repo)) return notBuilt;
      return existsSync(out ?? `${repo}/out`) ? null : 'there are no runs under out/ yet';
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

    startCapture(args) {
      mkdirSync(support, { recursive: true });
      const file = `${support}/capture-launch.log`;
      if (existsSync(file) && statSync(file).size > 5 << 20) renameSync(file, `${file}.1`);
      appendFileSync(file, `\n=== ${new Date().toLocaleString('sv')}  ./capture ${args.join(' ')}\n`);
      const from = statSync(file).size;
      const log = openSync(file, 'a');
      // (In a group of its own: Ctrl-C in the agent's terminal is for the agent alone.)
      const child = spawn(process.env.TOWER_REMOTE_CAPTURE ?? `${repo}/capture`, args, { cwd: repo, stdio: ['ignore', log, log], detached: true });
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
          if (error && said.message === 'the tool did not say how the switch went') said.message = error.message.split('\n')[0];
          done(said);
        });
      });
    },
  };
}
