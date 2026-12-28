import { execFileSync } from 'node:child_process';
import { chmodSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { captureAmong, realMachine } from '../src/machine.ts';

const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));

test('stopping a capture stops the tool ./capture runs, as Ctrl-C in its terminal would', async () => {
  const folder = mkdtempSync(`${tmpdir()}/tc-machine-`);
  // As ./capture is: a script that takes no notice of Ctrl-C itself, and waits for the tool it runs.
  const tool = `${folder}/tool.sh`, script = `${folder}/capture`;
  writeFileSync(tool, `#!/bin/sh\ntrap 'echo "Stopped. Readings are in out/x."; exit 0' INT\necho running\nwhile :; do sleep 0.1; done\n`);
  writeFileSync(script, `#!/bin/sh\ntrap : INT HUP\n"${tool}" "$@"\nexit $?\n`);
  for (const file of [tool, script]) chmodSync(file, 0o755);
  process.env.TOWER_REMOTE_CAPTURE = script;
  try {
    const machine = realMachine({ repo: folder, support: folder, socketFile: `${folder}/s.sock`, game: 'None' });
    const capture = machine.startCapture(['--plain']);
    const running = () => execFileSync('/bin/ps', ['-axo', 'command'], { encoding: 'utf8' }).split('\n').filter((line) => line.includes(folder)).length;
    // (Waited for, up to five seconds: half a second flat was not enough on a Mac busy with a capture and a build,
    // twice on 2026-12-27.)
    for (let waited = 0; waited < 5000 && running() < 2; waited += 100) await pause(100);
    assert.ok(running() >= 2, 'the script and its tool are running');
    capture.stop();
    const how = await capture.ended;
    assert.deepEqual([how.code, how.signal, how.words], [0, null, 'Stopped. Readings are in out/x.']);
    assert.equal(running(), 0);
    // Stopped already: nothing to stop, and no fuss.
    capture.stop();
  } finally {
    delete process.env.TOWER_REMOTE_CAPTURE;
  }
});

test('a build gives way to a capture, and not to a viewer of past runs', () => {
  const tool = '/Users/me/code/TowerCollect/.build/release/towercollect';
  assert.equal(captureAmong(`/bin/sh /Users/me/code/TowerCollect/capture --plain\n${tool} --remote /Users/me/Library/Application Support/towercollect/remote.sock --plain --keep-speed`), true);
  assert.equal(captureAmong(`${tool} --browse --remote /Users/me/Library/Application Support/towercollect/remote.sock`), false);
  assert.equal(captureAmong(`${tool} --history-json\n/Applications/TowerCollect.app/Contents/MacOS/towercollect-remote\nnode /Users/me/code/towercollect/x.ts`), false);
});
