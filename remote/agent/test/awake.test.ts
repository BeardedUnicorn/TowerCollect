import { execFileSync, spawn } from 'node:child_process';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { keepAwake } from '../src/awake.ts';
import { Log } from '../src/log.ts';

const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));
function quiet() {
  const said: string[] = [];
  return { said, log: new Log({ verbose: false, colour: false, print: (line) => said.push(line.slice(21)) }) };
}

test('the Mac is kept awake until the agent stops, and by caffeinate again if it dies', async () => {
  const { said, log } = quiet();
  const asked: string[][] = [];
  const children: ReturnType<typeof spawn>[] = [];
  const awake = keepAwake(log, 4242, (args) => {
    asked.push(args);
    const child = spawn('sleep', ['30']);
    children.push(child);
    return child;
  }, 30);
  await pause(60);
  assert.deepEqual(asked, [['-ims', '-w', '4242']]);
  assert.deepEqual(said, ['this Mac is kept awake while the agent runs (caffeinate)']);
  children[0].kill();
  await pause(150);
  assert.equal(asked.length, 2);
  assert.deepEqual(said.slice(1), ['caffeinate has stopped (SIGTERM), so this Mac could go to sleep: starting it again', 'this Mac is kept awake again']);
  awake.stop();
  await pause(100);
  assert.equal(asked.length, 2);
  assert.ok(children[1].killed);
});

test('a caffeinate that cannot be started is said, and does not end the agent', async () => {
  const { said, log } = quiet();
  const awake = keepAwake(log, 1, () => spawn('/nowhere/caffeinate'), 10_000);
  await pause(60);
  assert.match(said[0], /caffeinate has stopped \(spawn \/nowhere\/caffeinate ENOENT\)/);
  awake.stop();
});

test("macOS's own caffeinate holds the Mac awake, and goes with the process it waits on", { skip: process.platform !== 'darwin' }, async () => {
  const { log } = quiet();
  // A stand-in for the agent: caffeinate is to end when it does.
  const agent = spawn('sleep', ['30']);
  const awake = keepAwake(log, agent.pid!);
  await pause(400);
  const held = () => execFileSync('/usr/bin/pmset', ['-g', 'assertions'], { encoding: 'utf8' }).includes(`caffeinate asserting on behalf of Process ID ${agent.pid}`);
  assert.equal(held(), true);
  awake.stop();
  await pause(300);
  assert.equal(held(), false);
  agent.kill();
});
