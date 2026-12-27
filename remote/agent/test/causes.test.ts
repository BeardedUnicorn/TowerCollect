// How a difference between two of a battle's waves is split among its causes (protocol's causes.ts), and
// what `causes.ts` (at the root) reads of a battle from its run's files.

import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { besideThem, jumpsOf, perksOn, stepsOf, whyBetween, type CausePerk, type CausePoint, type Causes, type CausesAsked, type Split } from '@towercollect/protocol/causes';
import { causesOf, levelsIn, passesOf, perksOf, saidOf, secondsOf, thinned, timeOf } from '../../../causes.ts';

const near = (value: number, wanted: number, by = 1e-6) => assert.ok(Math.abs(value - wanted) <= by * Math.max(1, Math.abs(wanted)), `${value} is not ${wanted}`);

/// A battle of so many stretches of fifty waves, each four minutes at ×5 with 7,500 enemies, whose coins an enemy are `worth`.
function battle(stretches: number, worth: (stretch: number) => number, more: Partial<Causes> = {}, each: (stretch: number, point: CausePoint) => void = () => {}): Causes {
  const points: CausePoint[] = [];
  let coins = 0;
  for (let at = 1; at <= stretches; at += 1) {
    coins += 7500 * worth(at);
    const point: CausePoint = { wave: at * 50, seconds: at * 240, game: at * 1200, coins, cells: at * 500, enemies: at * 7500, elites: at * 25, elitesDue: at * 25, under: { goldenTower: at * 1125, spotlight: null, deathWave: at * 300 }, credited: { goldenTower: null, spotlight: null }, taken: at * 1e9, packages: at * 30 };
    each(at, point);
    points.push(point);
  }
  return { run: 'r', battle: 1, at: 0, points, health: [], perks: [], worth: {}, deathWave: [], levels: [], happened: [], ...more };
}
const tradeOff = (wave: number): CausePerk => ({ perk: 41, name: '×1.93 coins', wave, on: { coins: 1.93, total: 0.3 }, acts: ['coins', 'total', 'current'] });
const allCoins = (wave: number, step: number): CausePerk => ({ perk: 3, name: 'All Coin Bonuses perk', wave, on: { coins: step }, acts: ['coins'] });
const addsUp = (split: Split) => near(split.parts.reduce((sum, part) => sum + part.amount, 0), split.to.value - split.from.value);
const part = (split: Split, id: string) => split.parts.find((each) => each.id === id);

test('a perk that is all of a jump has all of the difference, and nothing is left over', () => {
  const why = whyBetween(battle(20, (at) => (at > 10 ? 1.93e5 : 1e5), { perks: [tradeOff(501)] }), 'coins', { from: 490, to: 590 })!;
  // (A wave is at the graph's point nearest it, which stands at its stretch's last wave.)
  assert.deepEqual([why.from.from, why.from.to, why.to.from, why.to.to], [450, 500, 550, 600]);
  // 7,500 enemies in four minutes at 100K each.
  near(why.from.value, 1.125e10);
  near(part(why, 'perk/41')!.amount, why.to.value - why.from.value);
  near(part(why, 'rest')!.factor, 1);
  assert.equal(part(why, 'perk/41')!.said, 'taken at wave 501');
  addsUp(why);
});

test('the parts add up where one pulls the other way', () => {
  const why = whyBetween(battle(20, (at) => (at > 10 ? 1.93e5 : 1e5), { perks: [tradeOff(501)] }, (at, point) => { if (at > 10) { point.enemies = 75_000 + (at - 10) * 3750; point.coins! -= (at - 10) * 3750 * 1.93e5; } }), 'coins', { from: 500, to: 600 })!;
  assert.ok(part(why, 'enemies')!.amount < 0 && part(why, 'perk/41')!.amount > why.to.value - why.from.value);
  near(part(why, 'enemies')!.factor, 0.5);
  addsUp(why);
});

test('a perk taken part-way through a stretch counts for the waves after it', () => {
  // (Half the stretch from 501 to 550 is after wave 525.)
  const why = whyBetween(battle(20, (at) => (at > 11 ? 1.93e5 : at === 11 ? 1.465e5 : 1e5), { perks: [tradeOff(526)] }), 'coins', { from: 500, to: 550 })!;
  near(part(why, 'perk/41')!.factor, 1.465);
  near(part(why, 'rest')!.factor, 1);
});

test('perks that fell due on one wave are one cause of their kind, and each kind its own', () => {
  const why = whyBetween(battle(20, (at) => (at > 10 ? 1e5 * 1.3 * 1.93 : 1e5), { perks: [allCoins(501, 1.15), allCoins(501, 1.3 / 1.15), tradeOff(501)] }), 'coins', { from: 500, to: 560 })!;
  near(part(why, 'perk/3')!.factor, 1.3);
  assert.equal(part(why, 'perk/3')!.said, 'taken twice at wave 501');
  near(part(why, 'perk/41')!.factor, 1.93);
  near(part(why, 'rest')!.factor, 1);
  addsUp(why);
});

test('the game\'s speed is a cause apart from how fast its waves went by', () => {
  const why = whyBetween(battle(20, () => 1e5, {}, (at, point) => { if (at > 10) point.seconds = 2400 + (at - 10) * 200; }), 'coins', { from: 500, to: 600 })!;
  near(part(why, 'speed')!.factor, 1.2);
  assert.equal(part(why, 'speed')!.said, '×5 to ×6');
  near(part(why, 'waves')!.factor, 1);
  addsUp(why);
});

test('cells are the elites that came, by their chance and beside it, and what each gave', () => {
  const why = whyBetween(battle(20, () => 1e5, {}, (at, point) => { if (at > 10) { point.elites = 250 + (at - 10) * 40; point.elitesDue = 250 + (at - 10) * 32; point.cells = 5000 + (at - 10) * 1000; } }), 'cells', { from: 500, to: 600 })!;
  near(part(why, 'elitesDue')!.factor, 32 / 25);
  near(part(why, 'elites')!.factor, 40 / 32);
  near(part(why, 'rest')!.factor, 2 / (40 / 25));
  addsUp(why);
  // (A tier whose spawn chances are not known has the elites as one cause.)
  const plain = whyBetween(battle(20, () => 1e5, {}, (at, point) => { point.elitesDue = null; if (at > 10) point.elites = 250 + (at - 10) * 50; }), 'cells', { from: 500, to: 600 })!;
  near(part(plain, 'elites')!.factor, 2);
  addsUp(plain);
});

test('more enemies killed under Golden Tower are a cause by the part of the coins credited to it, and said to be about', () => {
  const why = whyBetween(battle(20, () => 1e5, {}, (at, point) => { point.credited.goldenTower = point.coins! / 2; if (at > 10) point.under.goldenTower = 11_250 + (at - 10) * 2250; }), 'coins', { from: 500, to: 600 })!;
  near(part(why, 'under/Golden Tower')!.factor, Math.SQRT2);
  assert.equal(part(why, 'under/Golden Tower')!.about, true);
  assert.equal(part(why, 'under/Golden Tower')!.said, '15.0% to 30.0%');
  addsUp(why);
});

const healths = (total: (at: number) => number, full: (at: number) => number = () => 16) => Array.from({ length: 20 }, (_, index) => ({ wave: (index + 1) * 50 - 1, total: total(index), last: 16 * total(index), lowest: full(index) * total(index) }));

test('the maximum health is its perks, the Health upgrade and Death Wave\'s bonus', () => {
  const causes = battle(20, () => 1e5, {
    perks: [tradeOff(510)], health: healths((at) => (at >= 10 ? 1e9 * 1.5 * 1.2 * 0.3 : 1e9)),
    worth: { total: { name: 'Health', at: [[1, 4000, 100], [499, 4000, 100], [549, 4100, 150]] } }, deathWave: [[499, 5], [549, 6]],
  });
  const why = whyBetween(causes, 'total', { from: 480, to: 540 })!;
  near(part(why, 'perk/41')!.factor, 0.3);
  near(part(why, 'level/Health')!.factor, 1.5);
  assert.equal(part(why, 'level/Health')!.said, 'level 4,000 to 4,100');
  near(part(why, 'deathWave')!.factor, 1.2);
  near(part(why, 'rest')!.factor, 1);
  addsUp(why);
  // The current health has all of these, and how full it was kept.
  const current = whyBetween({ ...causes, health: healths((at) => (at >= 10 ? 5.4e8 : 1e9), (at) => (at >= 10 ? 8 : 16)) }, 'current', { from: 480, to: 540 })!;
  near(part(current, 'rest')!.factor, 0.5);
  near(part(current, 'maximum')!.factor, 1);
  addsUp(current);
});

test('a figure at nought is not split, and a battle with none, or one stretch for both waves, has no answer', () => {
  const none = battle(20, () => 1e5, { health: healths(() => 1e9, (at) => (at === 19 ? 0 : 16)) });
  const why = whyBetween(none, 'current', { from: 900, to: 999 })!;
  assert.deepEqual([why.parts, why.to.value], [[], 0]);
  assert.equal(whyBetween(battle(20, () => 1e5), 'margin', { from: 100, to: 900 }), null);
  assert.equal(whyBetween(none, 'coins', { from: 501, to: 520 }), null);
});

test('no more than stretches usually differ by is said to be small, and is no jump', () => {
  // A fifth up and down from one stretch to the next, all along.
  const uneven = battle(24, (at) => (at % 2 ? 1e5 : 1.2e5));
  assert.equal(whyBetween(uneven, 'coins', { from: 500, to: 550 })!.small, true);
  assert.deepEqual(jumpsOf(uneven, 'coins'), []);
  const jump = battle(24, (at) => (at % 2 ? 1e5 : 1.2e5) * (at > 12 ? 1.93 : 1), { perks: [tradeOff(601)] });
  assert.equal(whyBetween(jump, 'coins', { from: 600, to: 650 })!.small, false);
});

test('a battle\'s jumps are its lasting ones, the largest first, without the stretch the change came in', () => {
  const causes = battle(40, (at) => 1e5 * (at > 12 ? 1.93 : at === 12 ? 1.465 : 1) * (at > 30 ? 1.3 : 1) * (at === 20 ? 3 : 1), { perks: [tradeOff(576), allCoins(1501, 1.3)] });
  const found = jumpsOf(causes, 'coins');
  const its = found.find((each) => part(each, 'perk/41'))!;
  assert.deepEqual([its.from.from, its.from.to, its.to.from, its.to.to], [400, 550, 600, 750]);
  near(part(its, 'perk/41')!.factor, 1.93);
  assert.ok(found.some((each) => part(each, 'perk/3')));
  // (The stretches just before it see the same perk in part: that is no second jump.)
  assert.equal(found.filter((each) => part(each, 'perk/41') && Math.abs(each.from.to - its.from.to) < 300).length, 1);
  found.forEach(addsUp);
  for (let at = 1; at < found.length; at += 1) assert.ok(Math.abs(found[at - 1].to.value - found[at - 1].from.value) >= Math.abs(found[at].to.value - found[at].from.value));
});

test('a stretch of the battle that nobody recorded is no stretch to compare', () => {
  const causes = battle(30, () => 1e5);
  causes.points = causes.points.filter((point) => point.wave <= 500 || point.wave > 1000);
  assert.ok(stepsOf(causes, 'coins').every((step) => step.to - step.from <= 200));
  assert.deepEqual(stepsOf(causes, 'coins').map((step) => step.to).filter((wave) => wave > 450 && wave < 1150), [500, 1100]);
});

test('what else happened between the two is listed, but for what has its part', () => {
  const causes = battle(20, () => 1e5, {
    perks: [tradeOff(510), { perk: 5, name: 'Interest ×1.50', wave: 520, on: {}, acts: [] }, { perk: 5, name: 'Interest ×1.50', wave: 900, on: {}, acts: [] }],
    levels: [{ wave: 450, set: { Damage: 10, 'Attack Speed': 3 } }, { wave: 540, set: { Damage: 25 } }, { wave: 800, set: { 'Attack Speed': 9 } }], happened: [{ wave: 530, said: 'Demon Mode' }, { wave: 700, said: 'Second Wind' }],
  });
  const why = whyBetween(causes, 'coins', { from: 500, to: 600 })!, also = besideThem(causes, why);
  assert.deepEqual(also.perks.map((each) => each.wave), [520]);
  assert.deepEqual(also.levels, [{ name: 'Damage', from: 10, to: 25 }]);
  assert.deepEqual(also.happened, [{ wave: 530, said: 'Demon Mode' }]);
  near(also.under.find((each) => each.name === 'Death Wave')!.to, 0.04);
  near(also.hourly.find((each) => each.name === 'Recovery Packages')!.from, 450);
  assert.deepEqual(perksOn(causes, 'coins').map((each) => each.wave), [510]);
});

// MARK: - What is read

test('a time and a stamp are read as the tool writes them', () => {
  assert.equal(secondsOf('1d 13h 45m 51s'), 86_400 + 13 * 3600 + 45 * 60 + 51);
  assert.equal(secondsOf(undefined), null);
  assert.equal(timeOf('2026-12-21T00-59-38-749'), new Date(2026, 11, 21, 0, 59, 38, 749).getTime());
  assert.ok(Number.isNaN(timeOf('yesterday')));
});

test('the points are the first pass in every fifty waves, and the last', () => {
  assert.deepEqual(thinned([1, 20, 49, 51, 77, 99, 100, 131].map((wave) => ({ wave }))).map((each) => each.wave), [1, 51, 100, 131]);
});

test('a pass of the battle before, or of the one after, is not the battle\'s', () => {
  const pass = (at: number, wave: number) => ({ at, wave, sections: {} });
  const asked = { began: 100, lastAt: 900, from: 50, to: 950, lastWave: 400 };
  // (Its last sweep, made as the battle began; one of its own, before its first row; and the next battle's first.)
  assert.deepEqual(passesOf([pass(60, 3000), pass(70, 390), pass(90, 1), pass(200, 50), pass(300, 45), pass(850, 400), pass(940, 2), pass(990, 420)], asked).map((each) => each.wave), [1, 50, 400]);
});

test('each pick of a perk says what it multiplied, by the labs, and Golden Tower\'s by the coins under it', () => {
  const picks = [{ perk: 3, wave: 100 }, { perk: 3, wave: 200 }, { perk: 41, wave: 300 }, { perk: 24, wave: 400 }, { perk: 0, wave: 500 }, { perk: 47, wave: 600 }, { perk: 5, wave: 700 }];
  const perks = perksOf(picks, { standard: 0.1, tradeOff: 0.07 }, () => 0.5);
  near(perks[0].on.coins!, 1.15 * 1.1);
  near(perks[1].on.coins!, 1.3 / 1.15);
  near(perks[2].on.coins!, 1.8 * 1.07);
  near(perks[2].on.total!, 0.3);
  assert.equal(perks[2].name, '×1.93 coins, max health −70% perk');
  near(perks[3].on.coins!, 1.25);
  assert.equal(perks[3].about, true);
  near(perks[4].on.total!, 1.2 * 1.1);
  near(perks[5].on.total!, 0.4);
  assert.deepEqual([perks[6].on, perks[6].acts], [{}, []]);
  // With no coins under Golden Tower the perk moved nothing that is known.
  assert.deepEqual(perksOf([{ perk: 24, wave: 400 }], { standard: 0, tradeOff: 0 }, () => 0)[0].on, {});
});

test('what an event says is in a few words, and most say nothing', () => {
  assert.equal(saidOf({ kind: 'gameSpeedRaised', from: 5, to: 6 }), 'Game speed set from ×5 to ×6');
  assert.equal(saidOf({ kind: 'cardSwap', done: true, in: 'Land Mine Stun', out: 'Cash' }), 'Land Mine Stun card put in for Cash');
  assert.equal(saidOf({ kind: 'cardSwap', done: false, in: 'Land Mine Stun', out: 'Cash' }), null);
  assert.equal(saidOf({ kind: 'nukeTap', buttonAfter: 'none' }), 'Nuke');
  assert.equal(saidOf({ kind: 'nukeTap', buttonAfter: 'ready' }), null);
  assert.equal(saidOf({ kind: 'gameExport' }), null);
  assert.deepEqual(levelsIn({ attackLevels: [6000, 99], utilityLevels: [1, 2, 149] }), { Damage: 6000, 'Attack Speed': 99, 'Cash Bonus': 1, 'Cash / Wave': 2, 'Coins / Kill Bonus': 149 });
});

test('a battle carried over two folders is read as one, up to its end and not into the next', () => {
  const out = mkdtempSync(path.join(tmpdir(), 'causes-'));
  try {
    const sweep = (at: string, wave: number, coins: string, minutes: number) => JSON.stringify({ kind: 'statsSweep', at, title: `Tier7-Wave${wave}`, sections: { 'Battle Report': { 'Coins Earned': coins, 'Cells Earned': '10', 'Real Time': `${minutes}m 0s`, 'Game Time': `${minutes * 5}m 0s` }, 'Total Enemies': { 'Total Enemies': String(wave * 150), Vampires: '1', Rays: '2', Scatters: '3' }, Coins: { 'Golden Tower': '1.00M' } } });
    const event = (at: string, kind: string, more: object) => JSON.stringify({ at, kind, battle: 1, ...more });
    const folder = (name: string, sweeps: string[], events: string[], health: string[]) => {
      mkdirSync(path.join(out, name));
      writeFileSync(path.join(out, name, 'stats-sections.jsonl'), sweeps.join('\n') + '\n');
      // (A line cut short as the tool was stopped.)
      writeFileSync(path.join(out, name, 'events.jsonl'), events.join('\n') + '\n{"kind":"gameExport","at":"2026');
      writeFileSync(path.join(out, name, 'health.csv'), ['capturedAt,tier,wave,current,max,currentValue,maxValue,reader,suspect', ...health].join('\n') + '\n');
    };
    folder('a', [sweep('2026-12-20T10-05-00-000', 50, '1.00M', 5), sweep('2026-12-20T10-10-00-000', 100, '2.00M', 10)],
      [event('2026-12-20T10-09-00-000', 'gameExport', { wave: 90, perksPicked: [{ perk: 3, wave: 60 }], defenseLevels: [100] })],
      ['2026-12-20T10-05-00-000,7,49,16B,1B,16000000000,1000000000,glyph,', '2026-12-20T10-06-00-000,7,60,9B,99B,9000000000,99000000000,glyph,max changed on one reader']);
    folder('b', [sweep('2026-12-20T10-15-00-000', 150, '4.00M', 15), sweep('2026-12-20T10-25-00-000', 1, '100', 1)],
      [event('2026-12-20T10-14-00-000', 'gameExport', { wave: 140, perksPicked: [{ perk: 3, wave: 60 }, { perk: 41, wave: 120 }], defenseLevels: [120] }), event('2026-12-20T10-15-30-000', 'demonMode', { wave: 151 }), event('2026-12-20T10-15-50-000', 'nukeTap', { wave: 153, buttonAfter: 'none' }), event('2026-12-20T10-16-00-000', 'battleEnded', { wave: 155 })],
      ['2026-12-20T10-15-00-000,7,149,8B,1B,8000000000,1000000000,glyph,', '2026-12-20T10-16-20-000,7,155,2M,2M,2000000,2000000,glyph,']);
    const asked: CausesAsked = { run: 'a', battle: 1, folders: ['a', 'b'], began: timeOf('2026-12-20T10-00-30'), lastAt: timeOf('2026-12-20T10-16-00'), from: timeOf('2026-12-20T10-00-00'), to: timeOf('2026-12-20T10-20-00'), lastWave: 155, tier: 7 };
    const causes = causesOf(out, asked);
    assert.deepEqual(causes.points.map((point) => [point.wave, point.coins, point.seconds, point.elites]), [[50, 1e6, 300, 6], [100, 2e6, 600, 6], [150, 4e6, 900, 6]]);
    assert.deepEqual(causes.perks?.map((perk) => [perk.perk, perk.wave]), [[3, 60], [41, 120]]);
    assert.deepEqual(causes.levels, [{ wave: 90, set: { Health: 100 } }, { wave: 140, set: { Health: 120 } }]);
    assert.deepEqual(causes.happened, [{ wave: 151, said: 'Demon Mode' }, { wave: 153, said: 'Nuke' }]);
    // The bar showed the next battle's health while the tile still had the last wave of this one.
    assert.deepEqual(causes.health, [{ wave: 49, total: 1e9, last: 16e9, lowest: 16e9 }, { wave: 149, total: 1e9, last: 8e9, lowest: 8e9 }]);
    // No export of it at all: the perks are not known, and not said to be none.
    assert.equal(causesOf(out, { ...asked, folders: ['b'], from: timeOf('2026-12-20T10-14-30') }).perks, null);
  } finally {
    rmSync(out, { recursive: true });
  }
});
