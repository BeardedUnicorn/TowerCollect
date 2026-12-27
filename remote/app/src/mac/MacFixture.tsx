// The Mac app on the kept sample (remote/protocol/fixtures/play320.ndjson), with no agent: for looking
// at it in a browser (pnpm dev:fixture, #scene=mac), in each state it has a screen for
// (&state=paused: `macStates`). The viewer answers each view asked for with the sample's frame of
// it, as the tool would. Fixture builds only.

import type { PresetStat } from '@towercollect/protocol/presets';
import type { PresetsDesk } from './PresetEditor';
import { fileOf, presetIn, statsOf } from './presetEdit';
import type { Section } from './Settings';
import { useMemo, useState } from 'react';
import type { AgentLogLine, DashPanels, DashRunTab, DashShow, DashStatus, DashViewFrame, MacAgentState, RunSummary } from '@towercollect/protocol';
import text from '../../../protocol/fixtures/play320.ndjson?raw';
import { readFixture } from '../fixtureFrames';
import { buildSteps, type Build, type BuildStep } from '@towercollect/protocol/builds';
import type { ChangesAt } from '@towercollect/protocol/changes';
import { useFixtureRemote } from '../fixtureRemote';
import { backEvents } from '../fixtureScenes';
import type { CausesSaid } from './link';
import { MacApp, type MacTab } from './MacApp';
import type { MacData, MacViewer } from './macRemote';
import type { SetupActions, SetupState } from './permissions';

const frames = readFixture(text);

/// The sample's frame for a view asked for: its own graph, else its first.
export function fixtureView(show: DashShow): DashViewFrame | null {
  const all = frames.views.filter((each) => each.show.view === show.view);
  const found = all.find((each) => each.show.capture === show.capture) ?? all[0];
  return found ? { ...found, show: { ...found.show, ...show, capture: found.show.capture } } : null;
}

/// Past runs, the oldest first, so the runs along the top and the history are seen at the length
/// they come to: two a day for three weeks before the sample's own.
const day = 86_400_000;
const stamp = (at: number) => {
  const d = new Date(at), two = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}T${two(d.getHours())}-${two(d.getMinutes())}-${two(d.getSeconds())}`;
};
/// A battle's course as the tool keeps one: a point in every fifty waves and at its last, here
/// with its coins earned evenly over its time, and its cells mostly late in it (as they are).
const courseOf = (waves: number, coins: number, seconds: number, cells: number): Array<[number, number, number, number]> =>
  [...Array.from({ length: Math.floor(waves / 50) + 1 }, (_, at) => Math.max(1, at * 50)), waves]
    .filter((wave, at, all) => all.indexOf(wave) === at)
    .map((wave) => [wave, (coins * wave) / waves, (seconds * wave) / waves, Math.round(cells * (wave / waves) ** 2)]);

/// A farm's: its coins an hour go up a little with the All Coin Bonuses perk, and to near twice with the coin
/// trade-off, which takes seven tenths of its health. (What a battle pinned in Performance is explained by.)
const perksAt = (waves: number) => ({ allCoins: Math.round(waves * 0.35), tradeOff: Math.round(waves * 0.6) });
const farmCourseOf = (waves: number, coins: number, seconds: number, cells: number): Array<[number, number, number, number]> => {
  const { allCoins, tradeOff } = perksAt(waves), by = [0];
  for (let wave = 1; wave <= waves; wave += 1) by.push(by[wave - 1] + (1 + 0.12 * Math.sin(wave / 19)) * (wave > allCoins ? 1.27 : 1) * (wave > tradeOff ? 1.93 : 1));
  return courseOf(waves, coins, seconds, cells).map(([wave, , at, had]) => [wave, (coins * by[wave]) / by[waves], at, had]);
};
const farmHealthOf = (waves: number, most: number) => healthOf(waves, most).map(([wave, ...figures]): [number, number, number, number] => {
  const [total, last, lowest] = figures.map((each) => each * (wave > perksAt(waves).tradeOff ? 0.3 : 1));
  return [wave, total, last, lowest];
});

/// The agent's answer for one of the past runs. (The sample's own battle has none, and says so.)
async function madeUpCauses(run: string, id: number): Promise<CausesSaid> {
  const battle = pastRuns.find((each) => each.id === run)?.battles.find((each) => each.id === id);
  await new Promise((done) => setTimeout(done, 250));
  if (!battle?.course || battle.cardPreset !== 'Farming') return { why: 'that battle is not among the runs the agent knows' };
  const waves = battle.endedAt!, { allCoins, tradeOff } = perksAt(waves), farm = battle.tier !== 1;
  const level = (wave: number) => Math.min(6000, 3400 + wave);
  return { causes: {
    run, battle: id, at: Date.now(),
    points: battle.course.map(([wave, coins, seconds, cells]) => {
      const killed = wave * 148 + Math.round(400 * Math.sin(wave / 90));
      return { wave, coins, seconds, game: seconds * 4.9, cells: cells ?? null, enemies: killed, elites: Math.round(wave * wave / 9000), elitesDue: wave * wave / 9100, under: { goldenTower: killed * 0.155, spotlight: killed * 0.29, deathWave: killed * 0.04 }, credited: { goldenTower: coins * 0.6, spotlight: coins * 0.22 }, taken: wave ** 3, packages: wave * 0.52 };
    }),
    health: (battle.health ?? []).map(([wave, total, last, lowest]) => ({ wave, total, last, lowest })),
    perks: farm ? [
      { perk: 5, name: 'Interest ×1.50', wave: Math.round(waves * 0.2), on: {}, acts: [] },
      { perk: 3, name: 'All Coin Bonuses perk', wave: allCoins, on: { coins: 1.27 }, acts: ['coins'] },
      { perk: 14, name: '×1.15 Defense Absolute', wave: Math.round(waves * 0.58), on: {}, acts: [] },
      { perk: 41, name: '×1.93 coins, max health −70% perk', wave: tradeOff, on: { coins: 1.93, total: 0.3 }, acts: ['coins', 'total', 'current'] },
      { perk: 43, name: 'Enemies Damage −50%, but Tower Damage −50%', wave: Math.round(waves * 0.75), on: {}, acts: ['current', 'margin'] },
    ] : null,
    worth: { total: { name: 'Health', at: battle.course.map(([wave]): [number, number, number] => [wave, level(wave), 1 + (wave / waves) ** 2]) } },
    deathWave: [], levels: battle.course.map(([wave]) => ({ wave, set: { Health: level(wave), 'Defense Absolute': 900 + Math.round(wave * 0.8), 'Health Regen': 300 + Math.round(wave / 2) } })),
    happened: [{ wave: Math.round(waves * 0.61), said: 'Second Wind' }, { wave: Math.round(waves * 0.62), said: 'Demon Mode' }, { wave: Math.round(waves * 0.63), said: 'Nuke' }],
  } };
}

/// Its health by the wave: the maximum growing as it goes, the current sixteen times it until the last
/// waves, where it falls to nothing.
const healthOf = (waves: number, most: number): Array<[number, number, number, number]> =>
  Array.from({ length: Math.ceil(waves / 50) }, (_, at) => Math.min(waves, at * 50 + 49)).map((wave) => {
    const total = most * (0.02 + 0.98 * (wave / waves) ** 2), left = Math.min(1, (waves - wave) / (waves * 0.12));
    return [wave, total, total * 16.5 * Math.max(0.02, left), wave === waves ? 0 : total * 16.5 * left ** 2];
  });

export const pastRuns: RunSummary[] = Array.from({ length: 42 }, (_, index) => {
  const started = Date.now() - (43 - index) * (day / 2) - 3_600_000;
  // Some are Dissonant runs (most without Utility, one without Attack), and some tournaments.
  const dissonant = index % 10 === 3 ? 'Utility' : index === 26 ? 'Attack' : null;
  // Those without Utility are like the sample's own battle (Tier 1, the Farming cards), so its
  // coins an hour has others to be set beside at its wave.
  const alike = dissonant === 'Utility';
  const tier = alike ? 1 : 5 + (index % 4), wave = 1800 + ((index * 137) % 900), coins = alike ? (1.45 + (index % 7) * 0.06) * 1e9 : (9 + (index % 7) * 1.7) * 1e6;
  const tournament = index % 13 === 8;
  if (tournament) {
    const reached = 700 + ((index * 53) % 240);
    return {
      id: stamp(started), folders: [stamp(started)], started, lastAt: started + 3_600_000, restarts: 0, live: false,
      battles: [{ id: 1, tier: 5, firstWave: 1, lastWave: reached, rows: reached, skipped: 0, began: started, lastAt: started + 3_600_000, coins: '12.65M', coinsValue: 12.65e6, cells: '310', cellsValue: 310,
        endedAt: reached, endedBy: 'Ranged', tournament: true, league: index < 20 ? 'Gold' : 'Platinum', cardPreset: 'Tournament', course: courseOf(reached, 12.65e6, 58 * 60, 310), health: healthOf(reached, 4e8 + index * 3e7), rank: 4 + (index % 9), gems: 0, upgradeLevels: 120, upgradeCost: 2e9, realTime: '58m 0s' }],
    };
  }
  // One run in nine had its recording started again: an hour and a half in, after forty minutes with nothing recorded.
  const again = index % 9 === 4;
  return {
    id: stamp(started), folders: again ? [stamp(started), stamp(started + 90 * 60_000)] : [stamp(started)], started, lastAt: started + 4 * 3_600_000, restarts: again ? 1 : 0, live: false,
    battles: [{ id: 1, tier, firstWave: 1, lastWave: wave, rows: wave, skipped: 0, began: started, lastAt: started + 4 * 3_600_000, coins: `${(coins / 1e6).toFixed(2)}M`, coinsValue: coins, ...(dissonant ? { dissonant } : {}),
      ...(again ? { gaps: [[started + 50 * 60_000, started + 90 * 60_000] as [number, number]] } : {}),
      cells: String(600 + index * 11), cellsValue: 600 + index * 11, endedAt: wave, endedBy: index % 3 === 0 ? 'Boss' : 'Ranged', gems: index % 5, upgradeLevels: 300, upgradeCost: 4e9,
      coinsPerHourGame: `${(coins / 4e6).toFixed(2)}M`, cellsPerHourGame: '52.1', gameTime: '17h 40m', realTime: '3h 58m',
      cardPreset: 'Farming', course: (alike ? courseOf : farmCourseOf)(wave, coins, 3 * 3600 + 58 * 60, 600 + index * 11),
      // (The first of them are of before the health was kept by the wave.)
      ...(index >= 4 ? { health: (alike ? healthOf : farmHealthOf)(wave, (3 + index * 0.6) * 1e9) } : {}) }],
  };
});
const nameOf = (id: string) => `${id.slice(5, 10)} ${id.slice(11, 16).replace('-', ':')}`;
/// The runs along the top: `shownAt` from the newest (0 the capture's own).
export function fixtureRuns(shownAt = 0): DashRunTab[] {
  const all: DashRunTab[] = [...pastRuns.map((run) => ({ name: nameOf(run.id), shown: false, live: false })), { name: 'play320', shown: false, live: true }];
  all[all.length - 1 - shownAt].shown = true;
  return all;
}

const agentLog: AgentLogLine[] = [
  { at: Date.now() - 64_000, area: 'agent', text: 'The agent is up, version 0.2.7 (a5ced3c)' },
  { at: Date.now() - 60_000, area: 'command', text: 'Start Tier 1, from the Mac app' },
  { at: Date.now() - 58_000, area: 'capture', text: 'Starting a capture: Tier 1, Auto-restart on' },
  { at: Date.now() - 41_000, area: 'run', text: 'Capturing: Tier 1, wave 1' },
  { at: Date.now() - 12_000, area: 'push', text: 'Messages are not reaching the phone', warn: true },
];

/// Lines of the shapes a real run's log has (2026-12-21): longer than the drawer is wide, the setting up's steps,
/// which have no time, and one that goes with the wave before it.
const shapes: Array<[kind: string, text: string]> = [
  ['note', 'Getting ready…'],
  ['note', '  ✓ glyph templates loaded (9613 drawings)'],
  ['note', ''],
  ['note', '  collect    auto: every wave while this tier on this build has under 3 battles recorded in full (always for a tournament), lean after: a film every 50 waves'],
  ['warning', '  ! paused at wave 5682: waves 1 to 5681 of this battle were over before the script could pause it.'],
  ['note', '  ✓ All Coins Bonuses: Disable ads x1.50, Starter pack x2.00, Epic pack x3.00, Active cards x1.45, Modules x1.283, Difficulty Tier x5.00, Themes Bonus x1.362, Relics Bonus x1.26, Enhancement Bonus x1.04, Dissonant Coin Bonus x1.84 = x275.01'],
  ['note', '16:59:13  ⓘ Health at wave 5682: level 6000 of 6000 (Bonus from Death Wave (Maxed) x9.50)'],
  ['vote', '          · W5682 STATS list noted for training: $ ]  (29 drawings waiting for a second sighting)'],
  ['wave', '16:59:42  T6 W 5684 │ chances as before                             │ speed  6.55 rate 52 │ 806,742  +9,167 since W5683 │ glyph/glyph'],
  ['problem', '17:00:02  ✗ text recognition gave no answer in 8 s, for the third time: the capture reads by glyph alone and starts itself again if it does not come back within two minutes'],
  ...Array.from({ length: 24 }, (_, at): [string, string] => ['note', `17:0${1 + Math.floor(at / 6)}:${10 + (at % 6) * 8}  ♥ max health ${(17.67 + at * 0.2).toFixed(2)}B → ${(17.87 + at * 0.2).toFixed(2)}B (x1.011), now ${76 + at}.97B / ${(17.87 + at * 0.2).toFixed(2)}B`]),
  ['note', '17:06:12  counts: Second Wind and Demon Mode are read on each wave\'s film of STATS, and each time either fires is recorded with its wave; when Second Wind fires Demon Mode\'s button is watched from home, and tapped once the tower is under half its health, or, where bosses come every 9 waves, at the wave before the next boss'],
];
// (Which are routine the tool says: here, by the marks it gives them.)
const shapedLog = shapes.map(([kind, text], at) => ({ id: 100_000 + at, kind, text, ...(/^\d\d:\d\d:\d\d\s+[♥ⓘ▲⇩]/.test(text) ? { routine: true } : {}) }));

/// How the run stands, for looking at each state the window has a screen for
/// (#scene=mac&state=paused). `down` is the agent lost with a run on the screen, `noagent` the
/// agent never found, `away` another run looked at while the capture goes on.
export const macStates = ['running', 'paused', 'quiet', 'stalled', 'failing', 'starting', 'ready', 'stopped', 'fresh', 'away', 'back', 'tournament', 'down', 'noagent', 'toasts'] as const;
export type MacState = (typeof macStates)[number];

/// The phone's scene (fixtureScenes.ts) each state is drawn over: the run's own status.
const sceneOf: Record<MacState, string> = {
  running: 'running', paused: 'paused', quiet: 'quiet', stalled: 'stalled', failing: 'failing', starting: 'starting', ready: 'running', stopped: 'stopped', fresh: 'fresh',
  away: 'running', back: 'back', tournament: 'tournament', down: 'running', noagent: 'running', toasts: 'toasts',
};

/// What the tool says of Demon Mode, Nuke and the Energy Shield (`gameEvent`): the sample's battle had none of them.
const madeUpTaps: DashPanels['events'] = [
  { kind: 'game', wave: 319, text: '☢️ Nuke tapped: health 41%' },
  { kind: 'game', wave: 317, text: '🛡️ Nuke waits: the Energy Shield is ready to take the next hit' },
  { kind: 'game', wave: 311, text: '😈 Demon Mode tapped: boss due at wave 312' },
];

/// The panels in a state: with no wave read yet, as a capture has them while it gets ready; and with some waves
/// read incompletely, where the recogniser fails.
export function panelsOf(state: MacState, panels: DashPanels): DashPanels {
  if (state === 'ready') {
    const wave = panels.thisWave;
    return { ...panels, thisWave: { ...wave, chances: wave.chances.map((chance) => ({ ...chance, text: '?', lit: false })), elites: '?', fleets: '?', speed: '?', rate: '?', skips: 'atk ? · hp ?', active: undefined }, lastWaves: { ...panels.lastWaves, rows: [] } };
  }
  if (state === 'running') return { ...panels, events: [...madeUpTaps, ...panels.events] };
  if (state !== 'failing') return panels;
  return { ...panels, lastWaves: { ...panels.lastWaves, rows: panels.lastWaves.rows.map((row, at) => (at === 1 || at === 4 ? { ...row, tail: [{ t: '  ✗ incomplete', c: 'bad' }] } : row)) } };
}

/// The tool's own words for a state (DashboardSnapshot.swift's `dashStatus`).
function saidOf(state: MacState, status: DashStatus): DashStatus {
  switch (state) {
    case 'paused': return { ...status, state: 'paused', mark: '‖', word: 'paused · u carries on', tone: 'warn' };
    case 'ready': return { ...status, title: 'TowerCollect', word: 'getting ready', tone: 'warn', wave: undefined };
    case 'quiet': return { ...status, quiet: 1, word: 'capturing · no new wave for 0:48', tone: 'warn' };
    case 'stalled': return { ...status, quiet: 2, word: 'stalled: no new wave for 2:14', tone: 'bad' };
    case 'stopped': return { ...status, mark: '■', word: 'a finished run · { } other runs · [ ] its battles', tone: 'muted' };
    case 'tournament': return { ...status, title: 'Tier 5 · Wave 751' };
    default: return status;
  }
}

/// What was raised in the account, on some of the sample's days.
function madeUpChanges(): ChangesAt[] {
  const at = (daysAgo: number) => Date.now() - daysAgo * 24 * 3600_000;
  return [
    { at: at(9), changes: [{ kind: 'lab', what: 'Golden Tower Duration', from: 18, to: 19 }] },
    { at: at(6), changes: [{ kind: 'weapon', what: 'Death Wave Cooldown', from: 0, to: 3 }, { kind: 'workshop', what: 'Defense', from: 0, to: 300 }, { kind: 'dissonant', what: 'Tier 7 without Utility', from: 2080, to: 2423 }] },
    { at: at(5), changes: [{ kind: 'bonus', what: 'Relics', from: 1.16, to: 1.21 }, { kind: 'card', what: 'Cells', from: 6, to: 7 }, { kind: 'lab', what: 'Improve Trade-off Perks', from: 6, to: 7 }] },
    { at: at(1), changes: [{ kind: 'card', what: 'Ultimate Crit', from: 0, to: 1 }, { kind: 'lab', what: 'Death Wave Coin Bonus', from: 12, to: 13 }] },
  ];
}

/// What each of the past runs was played with: the Workshop a little higher from one to the next, and now and
/// then a card, a relic, a lab, a weapon's stat, a bot's, a chip or the Extra Orbs' range.
function madeUpBuilds(): BuildStep[] {
  return buildSteps(pastRuns.map((run, index) => {
    const build: Build = {
      'card/Coins': 7, 'card/Health': 7, 'card/Damage': 7, 'card/Cells': index < 14 ? 5 : index < 30 ? 6 : 7, 'card/Critical Coin': 6, ...(index >= 22 ? { 'card/Wave Accelerator': 2 } : {}),
      'workshop/Defense/Health': 1800 + index * 40, 'workshop/Attack/Damage': 2000 + Math.floor(index / 3) * 100, 'workshop/Utility/Coins / Kill Bonus': 149,
      'relic/CoinBonus/Silver Badge': 0.05, 'relic/TowerHealth/Iron Heart': 0.05, ...(index >= 26 ? { 'relic/CoinBonus/Rainfall': 0.05 } : {}),
      'lab/Golden Tower Duration': index < 18 ? 18 : 19, 'weapon/Death Wave Cooldown': index < 33 ? 2 : 3, 'module/Nano Intercept (Legendary)': 100,
      'bot/Golden Bot/in use': 1, 'bot/Golden Bot/Bonus': index < 20 ? 5 : 6, [`guardian/${index < 31 ? 'Attack' : 'Scout'}/in use`]: 1, 'setting/Extra Orb range': index < 24 ? 6 : 7.21,
    };
    return { folder: run.id, at: run.started + 5 * 60_000, build };
  }));
}

const madeUpPerks = [
  'x1.20 Max Health', 'x1.15 Damage', 'Orbs +1', 'Defense Percent +4.00%', 'Perk Wave Requirement -20.00%', 'Increase Max Game Speed by +1.00', 'Free Upgrade Chance for All +5.0%', 'Golden Tower Bonus x1.5',
  'x1.80 Coins, but Tower Max Health -70%', 'Enemies Speed -40%, but Enemies Damage x2.5', 'Tower Health Regen x8.00, but Tower Max Health -60%', 'Enemies Damage -50%, but Tower Damage -50%', 'Enemies Have -50% Health, but Tower Health Regen and Lifesteal -90%',
];
/// Presets like a player's, and an agent that keeps a save as long as the page is open. It refuses a "Cash Bonus"
/// gained by a thousand, to see a refusal; and tries a preset with figures of no battle's.
let madeUpPresets = JSON.stringify({
  _about: 'A sample.',
  Farm: {
    notes: 'Tier 7 farm. The cheap rows of every stat first, so that free levels land on dearer ones; then the two Enemy Level Skips together.',
    freeHorizonWaves: 100, everyWaves: 12, keepCash: 0, cardPresets: ['DISSONANT'], lateSwap: { out: 'Cash', in: 'Land Mine Stun', wave: 3000 },
    buy: [
      { stat: 'Critical Factor', to: 'max', why: "20 levels for $1.5K; maxed, its share of free attack levels goes to Damage and Super Crit" }, { stat: 'Bounce Shot Range', to: 'max', why: '8 levels for $674' },
      ...[50, 100, 200, 300, 400, 600, 800, 1000].flatMap((gain) => [{ stat: 'Health', gain, ...(gain === 50 ? { why: 'the first cheap rows' } : {}) }, { stat: 'Damage', gain }, { stat: 'Enemy Health Level Skip', gain: gain / 2 }]),
      { stat: 'Damage', to: 'max', fromWave: 500 }, { stat: 'Health', to: 'max' },
    ],
  },
  Push: { freeHorizonWaves: 30, keepCash: '1.00M', bracketMinutes: 0.5, afterDemonMode: { out: 'Cash', in: 'Land Mine Stun', waves: 5 }, buy: [{ stat: 'Health', to: 'max' }, { stat: 'Defense Absolute', to: 'max' }, { stat: 'Damage', to: 'max' }] },
  'Dissonant Attack': { dissonant: 'attack', freeHorizonWaves: 100, cards: { preset: 'DISSONANT', equip: ['Health', 'Extra Defense', 'Second Wind', 'Extra Orb', 'Plasma Cannon', 'Slow Aura'] }, perks: { ban: [madeUpPerks[8], madeUpPerks[10], madeUpPerks[9]], rank: [4, 11, 3, 0, 2, 5, 6, 1].map((at) => madeUpPerks[at]), why: 'Orbs do the damage there, so half the tower\'s own is a small price for half the enemies\'.' }, buy: [{ stat: 'Health', gain: 50 }, { stat: 'Enemy Attack Level Skip', to: 60 }] },
}, null, 2) + '\n';
const madeUpStats: PresetStat[] = [
  ...[['Damage', 6000], ['Attack Speed', 99], ['Critical Chance', 79], ['Critical Factor', 150], ['Bounce Shot Range', 60], ['Super Crit Mult', 120]].map(([name, max]) => ({ name: name as string, tab: 'attack', max: max as number })),
  ...[['Health', 6000], ['Health Regen', 6000], ['Defense Absolute', 5000], ['Land Mine Damage', 200]].map(([name, max]) => ({ name: name as string, tab: 'defense', max: max as number })),
  ...[['Cash Bonus', 149], ['Recovery Amount', 300], ['Max Recovery', 500], ['Enemy Attack Level Skip', 699], ['Enemy Health Level Skip', 699]].map(([name, max]) => ({ name: name as string, tab: 'utility', max: max as number })),
];
const soon = (ms: number) => new Promise((done) => setTimeout(done, ms));
export const madeUpDesk = (capturing: boolean): PresetsDesk => ({
  read: async () => ({ text: madeUpPresets, stamp: 'sample', stats: madeUpStats, perks: madeUpPerks, perkSlots: { ban: 2, rank: 7 }, capturing }),
  save: async (text) => {
    await soon(400);
    const root = JSON.parse(text) as Record<string, { buy?: Array<{ stat: string; gain?: number }> }>;
    for (const [preset, { buy }] of Object.entries(root)) {
      const at = buy?.findIndex((entry) => entry.stat === 'Cash Bonus' && (entry.gain ?? 0) > 100) ?? -1;
      if (at >= 0) return { ok: false, preset, entry: at + 1, why: 'Cash Bonus is refused by this sample above 100' };
    }
    madeUpPresets = text;
    return { ok: true, stamp: 'sample', backup: 'out/presets-backup/upgrade-presets-2026-12-21T16-05-00.json' };
  },
  try: async (text, preset) => {
    await soon(700);
    const file = fileOf(text);
    const stats = 'why' in file ? [] : statsOf(presetIn(file, preset), madeUpStats);
    const row = (wave: number, by: number) => [wave, ...stats.map((_, at) => Math.round(wave * (0.6 - at * 0.05) * by))].join(' ');
    const waves = [100, 500, 1000, 2000, 2681];
    return { text: ['run: out/sample, battle 1: tier 7', 'preset; 214 buying visits', '', 'the preset, replayed', 'wave', ...waves.map((wave) => `${row(wave, 1.02)} $${(wave / 5).toFixed(2)}M x${(1 + wave / 400).toFixed(2)} 1.0 1.0`), '', 'the run as it was', 'wave', ...waves.map((wave) => `${row(wave, 0.98)} x${(1 + wave / 430).toFixed(2)}`)].join('\n') };
  },
});

export function useFixtureMac(linkStatus: MacAgentState['phoneLink']['status'] = 'on', state: MacState = 'running'): { data: MacData; viewer: MacViewer } {
  const [view, setView] = useState<DashViewFrame | null>(null);
  // The run shown, counted back from the newest: the strip's arrows and a run opened move it.
  const [shownAt, setShownAt] = useState(state === 'away' ? 3 : 0);
  const running = !['starting', 'stopped', 'fresh'].includes(state);
  const agent: MacAgentState = {
    host: 'studio.local', build: __APP_BUILD__, toolBuild: running || state === 'stopped' ? { version: '0.2.0', commit: 'a5ced3c' } : null, capture: state === 'starting' ? 'starting' : running ? 'running' : 'none',
    lastExit: state === 'stopped' ? 'The game closed, and the capture ended with it.' : null, startedCapture: running || state === 'starting', tool: running ? 'capture' : state === 'stopped' ? 'browse' : null,
    shown: running ? { mode: 'capture', pid: 4242, folder: 'out/play320' } : state === 'stopped' ? { mode: 'browse', pid: 4243, folder: 'out/play320' } : null,
    phoneLink: linkStatus === 'on' ? { status: 'on', account: 'player@example.com' } : linkStatus === 'failed' ? { status: 'failed', why: 'nobody is signed in on this Mac: turn the phone link on to sign in' } : { status: linkStatus },
    databaseUp: linkStatus === 'on', phonesOnline: linkStatus === 'on' ? 1 : 0, updatedAt: Date.now(),
  };
  const nothing = state === 'starting' || state === 'fresh' || state === 'noagent';
  const past = shownAt > 0 ? pastRuns[pastRuns.length - shownAt] : null;
  const runs = fixtureRuns(shownAt).map((run) => (running ? run : { ...run, live: false }));
  const status: DashStatus = past
    ? { ...frames.status, title: `Tier ${past.battles[0].tier} · Wave ${past.battles[0].lastWave}`, mark: '◂', word: 'another run · the capture goes on: Tier 1 · Wave 320 · r returns', tone: 'accent', runs, scope: 'another run' }
    : { ...saidOf(state, frames.status), runs, scope: '' };
  const data: MacData = {
    link: state === 'down' ? { up: false, why: 'the agent on this Mac stopped answering' } : state === 'noagent' ? { up: false, why: 'looking for the agent on this Mac' } : { up: true },
    agent: state === 'noagent' ? null : agent,
    frames: nothing ? { hello: null, status: null, panels: null, view: null, detail: null } : { hello: frames.hello, status, panels: panelsOf(state, frames.panels), view, detail: null },
    log: nothing ? [] : [...(frames.log?.lines ?? []), ...shapedLog],
    agentLog: state === 'noagent' ? [] : state === 'starting' ? agentLog.slice(0, 3) : state === 'fresh' ? agentLog.slice(0, 1) : agentLog,
    events: state === 'back' ? backEvents() : [],
  };
  const viewer = useMemo<MacViewer>(() => ({
    show: (show) => setView(fixtureView(show)),
    step: (name) => {
      if (name === 'home') setShownAt(0);
      if (name === 'runBefore') setShownAt((at) => Math.min(pastRuns.length, at + 1));
      if (name === 'runAfter') setShownAt((at) => Math.max(0, at - 1));
    },
    openRun: (id) => {
      const at = pastRuns.findIndex((run) => run.id === id);
      setShownAt(at < 0 ? 0 : pastRuns.length - at);
    },
    causes: madeUpCauses,
    presets: madeUpDesk(running),
  }), [running]);
  return { data, viewer };
}

const ready: SetupState = {
  screenRecording: true, accessibility: true, gameData: 'ok', exportPath: '/Users/player/Library/Containers/…/tool_export.json', exportAgeSeconds: 140,
  gameInstalled: true, gameRunning: true, agent: 'here', agentPid: 4100, agentBy: null, capture: 'here',
  repo: '/Users/player/code/TowerCollect', repoOk: true, node: true, swift: true, bundleId: 'com.towercollect.mac',
};

/// The setup's checks as a stand-in: #scene=mac-setup starts with the permissions missing and the
/// agent another's, and each button does what macOS would (a grant asked for is given).
export function fixtureSetup(start: SetupState): SetupActions {
  let state = { ...start };
  return {
    check: async () => ({ ...state }),
    ask: async (what) => {
      if (what === 'screen') state = { ...state, screenRecording: true };
      if (what === 'accessibility') state = { ...state, accessibility: true };
    },
    open: async (pane) => { if (pane === 'disk') state = { ...state, gameData: 'ok', exportAgeSeconds: 200 }; },
    reset: async () => { state = { ...state, screenRecording: false, accessibility: false, gameData: 'refused' }; return 'ScreenCapture, Accessibility, SystemPolicyAllFiles'; },
    relaunch: async () => {},
    restartAgent: async () => { state = { ...state, agent: 'here', agentBy: null, agentPid: 4200 }; },
  };
}

export default function MacFixture({ tab, section, editing, scene, state = 'running' }: { tab?: MacTab; section?: Section; editing?: boolean; scene: string; state?: MacState }) {
  const given = useFixtureRemote(sceneOf[state]);
  // The sample's two runs, and three weeks of runs before them. (A fresh install has none.)
  const remote = useMemo(() => {
    // (The course and the health of the battle in hand are the Mac's alone, as the balances are.)
    const inHand = (run: RunSummary) => ({ ...run, battles: run.battles.map((battle) => (battle.id !== 2 || battle.course ? battle : { ...battle, course: courseOf(320, 544.82e6, 4393, 240), health: healthOf(2231, 41e6).filter(([wave]) => wave <= 320) })) });
    const live = given.data.history.filter((run) => run.live).map(inHand).map((run) => (['stopped'].includes(state) ? { ...run, live: false } : run));
    // (What is in hand is the Mac's alone: the phone's sample has none, as the phone has none.)
    const catalog = given.data.catalog?.account ? { ...given.data.catalog, account: { ...given.data.catalog.account, balances: { coins: 99.45e9, cells: 66_554, stones: 669 } } } : given.data.catalog;
    return { ...given, data: { ...given.data, catalog, changes: state === 'fresh' ? [] : madeUpChanges(), builds: state === 'fresh' ? [] : madeUpBuilds(), connected: state !== 'down' && state !== 'noagent', history: state === 'fresh' ? [] : [...live, ...[...pastRuns].reverse()] } };
  }, [given, state]);
  const { data, viewer } = useFixtureMac(scene === 'mac-off' ? 'off' : scene === 'mac-failed' ? 'failed' : 'on', state);
  const setup = useMemo(() => fixtureSetup(scene === 'mac-setup'
    ? { ...ready, screenRecording: false, accessibility: false, gameData: 'refused', agent: 'elsewhere', agentBy: 'node', capture: 'elsewhere' }
    : ready), [scene]);
  const back = useMemo(() => ({ from: Date.now() - 30 * 3_600_000, to: Date.now() }), []);
  return <MacApp initialEditing={editing} remote={remote} data={data} viewer={viewer} initialTab={tab} initialSection={section} setup={setup} awayFor={state === 'back' ? back : undefined} />;
}
