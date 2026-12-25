// The upgrade presets, read and saved for the Mac app's editor (presets.ts): with a stand-in for the tool, which
// refuses a file that names "Coins Kil" as the real one does.

import assert from 'node:assert/strict';
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, renameSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { test } from 'node:test';
import { triedOf, type PresetsSaved } from '@towercollect/protocol/presets';
import { Presets, refusalOf } from '../src/presets.ts';

const first = '{\n  "Farm": {\n    "notes": "mine",\n    "buy": []\n  }\n}\n', second = first.replace('mine', 'mine too');

function aDesk(script = `
if grep -q "Coins Kil" "$file"; then echo '--upgrades-plan: preset Farm, buy entry 2: no upgrade is called "Coins Kil"' >&2; exit 1; fi
echo "export: here"`) {
  const repo = mkdtempSync(`${tmpdir()}/tc-presets-test-`);
  const tool = `${repo}/tool`, file = `${repo}/upgrade-presets.json`;
  writeFileSync(tool, `#!/bin/bash\necho "$@" >> "${repo}/asked"\nfor file; do :; done\n${script}\n`);
  chmodSync(tool, 0o755);
  writeFileSync(file, first);
  writeFileSync(`${repo}/in-run-upgrades.json`, JSON.stringify({ upgrades: [{ tab: 'attack', index: 0, name: 'Damage', stat: 'Damage', maxLevel: 6000, prices: [10] }] }));
  writeFileSync(`${repo}/upgrade-presets.example.json`, '{ "Example": { "buy": [] } }\n');
  const state = { capturing: false, built: true, saved: 0 };
  const presets = new Presets({
    repo, out: `${repo}/out`, tool: () => (state.built ? tool : null), capturing: () => state.capturing,
    // (Every save and trial on GitHub's Linux failed for want of macOS's taskpolicy, from 2026-12-21 on.)
    ...(existsSync('/usr/sbin/taskpolicy') ? {} : { gently: ['/usr/bin/env'] }),
    folders: (run) => (run === 'known' ? ['one', 'two'] : null), saved: () => { state.saved += 1; },
  });
  return { repo, file, presets, state, asked: () => (existsSync(`${repo}/asked`) ? readFileSync(`${repo}/asked`, 'utf8') : '') };
}
const kept = (repo: string) => (existsSync(`${repo}/out/presets-backup`) ? readdirSync(`${repo}/out/presets-backup`) : []);

test('a save writes the file, keeps the one before it, and says the new stamp', async () => {
  const { repo, file, presets, state } = aDesk();
  const read = presets.read();
  assert.deepEqual(read.stats, [{ name: 'Damage', tab: 'attack', max: 6000 }]);
  const said = await presets.save(second, read.stamp);
  assert.ok(said.ok);
  assert.equal(readFileSync(file, 'utf8'), second);
  assert.equal(readFileSync(`${repo}/${said.backup}`, 'utf8'), first);
  assert.equal(presets.read().stamp, said.stamp);
  assert.equal(state.saved, 1);
  // Another at once is kept beside the first.
  assert.ok((await presets.save(first, said.stamp)).ok);
  assert.equal(kept(repo).length, 2);
});

test('the perks are named, with as many slots as the newest export\'s labs give, and are left out where not known', () => {
  const { repo, presets } = aDesk();
  assert.ok(!('perks' in presets.read()));
  writeFileSync(`${repo}/perks.json`, JSON.stringify({ perks: [{ index: 0, name: 'x1.20 Max Health' }, { index: 7, name: 'Orbs +1' }] }));
  assert.deepEqual([presets.read().perks, presets.read().perkSlots], [['x1.20 Max Health', 'Orbs +1'], undefined]);
  const kept = (run: string, name: string, ban: number) => {
    mkdirSync(`${repo}/out/${run}/exports`, { recursive: true });
    const labs = Array.from({ length: 160 }, () => 0);
    [labs[87], labs[153]] = [ban, 7];
    writeFileSync(`${repo}/out/${run}/exports/${name}.json`, JSON.stringify({ ResearchLevel: labs }));
  };
  kept('2026-12-22T10-00-00', 'b1-2026-12-22T10-05-00-000-start', 1);
  kept('2026-12-23T10-00-00', 'b2-2026-12-23T11-05-00-000-start', 2);
  kept('2026-12-23T10-00-00', 'b10-2026-12-23T19-05-00-000-rewrite', 3);
  kept('2026-12-23T10-00-00', 'b9-2026-12-23T18-05-00-000-rewrite', 2);
  // (A run kept without exports, and a folder that is no run.)
  mkdirSync(`${repo}/out/2026-12-24T10-00-00`);
  mkdirSync(`${repo}/out/presets-backup`);
  assert.deepEqual(presets.read().perkSlots, { ban: 3, rank: 7 });
});

test('a preset file changed elsewhere is not overwritten', async () => {
  const { repo, file, presets, asked } = aDesk();
  const { stamp } = presets.read();
  writeFileSync(file, first.replace('mine', 'by hand'));
  const said = await presets.save(second, stamp) as Extract<PresetsSaved, { ok: false }>;
  assert.equal(said.changed, true);
  assert.match(readFileSync(file, 'utf8'), /by hand/);
  assert.deepEqual([kept(repo), asked()], [[], '']);
});

test('one changed while the tool was looking is not overwritten either', async () => {
  const { repo, file, presets } = aDesk('sleep 0.4; echo "export: here"');
  const saving = presets.save(second, presets.read().stamp);
  assert.deepEqual(await presets.save(second, presets.read().stamp), { ok: false, why: 'Not saved: another save is under way' });
  writeFileSync(file, first.replace('mine', 'by hand'));
  assert.equal((await saving as { changed?: true }).changed, true);
  assert.match(readFileSync(file, 'utf8'), /by hand/);
  assert.deepEqual(kept(repo), []);
});

test('what the tool will not read is not saved, and the entry at fault is named', async () => {
  const { file, presets } = aDesk();
  const said = await presets.save('{ "Farm": { "buy": [{}, { "stat": "Coins Kil" }] } }', presets.read().stamp);
  assert.deepEqual(said, { ok: false, why: 'no upgrade is called "Coins Kil"', preset: 'Farm', entry: 2 });
  assert.equal(readFileSync(file, 'utf8'), first);
});

test('a tool that finds no export of the game has read the presets all the same', async () => {
  const { file, presets } = aDesk('echo "--upgrades-plan: the game\'s export (tool_export.json) was not found or could not be read." >&2; exit 1');
  assert.ok((await presets.save(second, presets.read().stamp)).ok);
  assert.equal(readFileSync(file, 'utf8'), second);
});

test('with no tool to check it, nothing is saved', async () => {
  const { file, presets, state } = aDesk();
  state.built = false;
  await assert.rejects(presets.save(second, presets.read().stamp), /not built yet/);
  assert.equal(readFileSync(file, 'utf8'), first);
});

test('with no file yet the example is shown, and a save makes the file unless one has come meanwhile', async () => {
  const { repo, file, presets } = aDesk();
  renameSync(file, `${repo}/gone`);
  const read = presets.read();
  assert.deepEqual([read.missing, /Example/.test(read.text)], [true, true]);
  const said = await presets.save(second, read.stamp);
  assert.ok(said.ok && said.backup === null);
  assert.equal((await presets.save(first, read.stamp) as { changed?: true }).changed, true);
  assert.equal(readFileSync(file, 'utf8'), second);
});

test('a presets file that is a link stays one', async () => {
  const { repo, file, presets } = aDesk();
  mkdirSync(`${repo}/elsewhere`);
  renameSync(file, `${repo}/elsewhere/mine.json`);
  symlinkSync(`${repo}/elsewhere/mine.json`, file);
  assert.ok((await presets.save(second, presets.read().stamp)).ok);
  assert.ok(lstatSync(file).isSymbolicLink());
  assert.equal(readFileSync(`${repo}/elsewhere/mine.json`, 'utf8'), second);
});

test('a past battle is played again only with no capture running, and only one the agent knows', async () => {
  const { presets, state, asked } = aDesk('echo "run: played"');
  assert.deepEqual(await presets.try(second, 'Farm', 'known'), { text: 'run: played\n' });
  assert.match(asked(), /^--upgrades-replay \S+\/out\/two Farm --upgrade-presets \S+\n$/);
  await assert.rejects(presets.try(second, 'Farm', '../../etc'), /not among those/);
  await assert.rejects(presets.try(second, '--prune', 'known'), /dash/);
  state.capturing = true;
  await assert.rejects(presets.try(second, 'Farm', 'known'), /capture is running/);
  assert.equal(asked().split('\n').length, 2);
});

test('what the tool said is told apart: an entry, a preset, or the file', () => {
  assert.deepEqual(refusalOf('--upgrades-plan: preset A, B, buy entry 12 has no "stat"'), { why: 'has no "stat"', preset: 'A, B', entry: 12 });
  assert.deepEqual(refusalOf('--upgrades-plan: preset Farm: keepCash is an amount of cash'), { why: 'keepCash is an amount of cash', preset: 'Farm' });
  assert.deepEqual(refusalOf('--upgrades-plan: the presets are not JSON: Unexpected end of file'), { why: 'the presets are not JSON: Unexpected end of file' });
});

test('the tool\'s two tables are read beside each other', () => {
  const text = `run: out/x, battle 1: tier 6, 95 exports to wave 4471, $887.06M earned in 7h 26m
preset Farm (asked for) from x: 2 entries, a strict order; 373 buying visits, about 12m of the game paused

the preset, replayed: levels gained
   wave      Health      Damage      spent  buffer    skipH    skipA
    100          64          69     $1.89M   x1.27      3.6      2.0
   4471        2163        3167   $886.42M  x38.97   1150.3   1100.2

the run as it was, by its exports
   wave      Health      Damage      spent  buffer
    139          62          63              x1.45
   4471        2147        3179             x37.77

The cash is the run's own`;
  const tried = triedOf(text, 2)!;
  assert.deepEqual([tried.visits, tried.about], [373, 'battle 1: tier 6, 95 exports to wave 4471, $887.06M earned in 7h 26m']);
  assert.deepEqual(tried.rows[1], { wave: 4471, gained: [2163, 3167], spent: '$886.42M', buffer: 'x38.97', was: [2147, 3179], wasBuffer: 'x37.77' });
  assert.equal(triedOf('nothing of the kind', 2), null);
});
