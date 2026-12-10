// Keeps the Mac awake while the agent runs, with macOS's own caffeinate: a Mac asleep hears
// nothing from a phone. The display may still go dark; a capture keeps that on too (./capture).

import { spawn, type ChildProcess } from 'node:child_process';
import type { Log } from './log.ts';

export interface Awake { stop(): void }

/// `-i` no idle sleep, `-m` nor the disk's, `-s` none at all on the mains; `-w` ends it with the
/// agent, however the agent ends. One that dies is started again. (It is in a group of its own:
/// Ctrl-C is for the agent, which may have a capture to see to the end of first.)
export function keepAwake(log: Log, pid: number, start: (args: string[]) => ChildProcess = (args) => spawn('/usr/bin/caffeinate', args, { stdio: 'ignore', detached: true }), againMs = 5000): Awake {
  let child: ChildProcess | null = null;
  let timer: NodeJS.Timeout | null = null;
  let stopped = false;
  const run = (first: boolean) => {
    timer = null;
    let failed = false;
    const mine = start(['-ims', '-w', String(pid)]);
    child = mine;
    const over = (why: string) => {
      if (failed || stopped || child !== mine) return;
      failed = true;
      child = null;
      log.warn('agent', `caffeinate has stopped (${why}), so this Mac could go to sleep: starting it again`);
      timer = setTimeout(() => run(false), againMs);
      timer.unref();
    };
    mine.once('spawn', () => log.say('agent', first ? 'this Mac is kept awake while the agent runs (caffeinate)' : 'this Mac is kept awake again'));
    mine.once('error', (problem) => over(problem.message));
    mine.once('exit', (code, signal) => over(signal ?? `status ${code}`));
  };
  run(true);
  return {
    stop() {
      stopped = true;
      if (timer) clearTimeout(timer);
      child?.kill();
      child = null;
    },
  };
}
