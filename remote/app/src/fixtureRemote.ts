// The screens fed from a kept stream of the dashboard's frames, with no Firebase: for looking
// at the app in a browser (pnpm dev:fixture). Commands are played out by a timer.

import { useEffect, useMemo, useState } from 'react';
import type { Catalog, RemoteStatus, RunSummary, WidgetSummary } from '@towercollect/protocol';
import real from 'virtual:real-fixture';
import text from '../../protocol/fixtures/play320.ndjson?raw';
import { figureRead } from './blocks/format';
import { readFixture } from './fixtureFrames';
import { playPlans, somePlans } from './fixturePlans';
import { scenes } from './fixtureScenes';
import type { Remote, RemoteActions, RemoteData, SentCommand } from './remote';

// The made-up battle, or a sample made of real runs where the build was given one (VITE_FIXTURE_REAL).
const frames = readFixture(real?.frames ?? text);
const now = Date.now();
let sent = 0;

const madeUp: RemoteStatus = {
  v: 1, mode: 'capture', state: 'capturing', folder: 'out/play320', startedAt: now - 2564_000, updatedAt: now,
  tier: 1, wave: 320, battle: 2, cashText: '$1.25M', coinsText: '48.2K', coinsPerHour: 446.51e6, wavesPerHour: 450,
  gameSpeed: 5, autoRestart: true, cardPreset: 'Farming', workshopPreset: 'Farm', upgradePreset: 'Farming', upgradePresetWhy: 'the card preset in use is Farming', perksSet: { preset: 'Farming', done: true }, gemsGained: 5, tournament: false,
  recogniserFailing: false, relaunches: 0, quiet: 0, driving: true, gems: true, demon: true, buying: true, dissonant: 'Utility', coinsEarnedText: '544.82M', coinsEarned: 544.82e6, cellsEarned: 240,
};

const madeUpWidget: WidgetSummary = {
  run: { state: 'capturing', tier: 1, wave: 320, battle: 2, coinsEarnedText: '544.82M', coinsPerHour: 446.51e6 },
  today: { coins: 544.82e6, cells: 240, gems: 5, capturedMs: 2564_000, battles: 2 },
  yesterday: { coins: 18.42e9, cells: 1210, gems: 14, capturedMs: 14_280_000, battles: 1 },
  week: { coins: 19.6e9, cells: 1450, gems: 19, capturedMs: 16_964_000, battles: 3 },
  at: now,
};

const madeUpCatalog: Catalog = {
  cardPresets: ['Farming', 'Tournament', 'Milestones'], cardPreset: 'Farming', workshopPresets: ['Farm', 'Dissonant'], workshopPreset: 'Farm', upgradePresets: ['Farming', 'Push', 'No attack'], tier: 1, updatedAt: now,
  upgradePresetPerks: [{ preset: 'Farming', ban: ['x1.80 Coins, but Tower Max Health -70%', "x12.00 Cash Per Wave, but Enemy Kills Don't Give Cash"], rank: ['Perk Wave Requirement -20.00%', 'x1.15 All Coin Bonuses', 'Golden Tower Bonus x1.5', 'Increase Max Game Speed by +1.00'] }],
  dissonantPresets: { attack: { upgrades: 'No attack', cards: { in: 'Milestones', equip: ['Health', 'Extra Defense', 'Recovery Package Chance', 'Second Wind', 'Demon Mode', 'Extra Orb', 'Plasma Cannon', 'Slow Aura', 'Wave Skip'] } } },
  tournament: { league: 'Gold', highestLeague: 'Gold', joined: false, results: [{ number: 323, date: '2026-12-05T00:00:00.000Z', league: 'Gold', wave: 771, rank: 7 }, { number: 324, date: '2026-12-09T00:00:00.000Z', league: 'Gold', wave: 702, rank: 9 }] },
  // (As a tool of today says it: Start's tournament can be looked at here. A tool that has not said so is a test's.)
  tournamentEntry: true,
  account: {
    exportedAt: now - 120_000, coinsPerDay: 10.7e9, coinsPerDayBand: [6.1e9, 13.8e9], hoursPerDay: 18.7, hoursOverDays: 5,
    labs: [
      { slot: 1, name: 'Golden Tower Bonus', level: 18, endsAt: now + 54 * 3600_000, keptEndsAt: now + 33 * 3600_000, boost: 2, boostEndsAt: now + 12 * 3600_000 },
      { slot: 2, name: 'Coins / Kill Bonus', level: 69, endsAt: now + 156 * 3600_000, keptEndsAt: now + 64 * 3600_000, boost: 2, boostEndsAt: now + 11 * 3600_000 },
      { slot: 3, name: 'Spotlight Coin Bonus', level: 18, endsAt: now + 216 * 3600_000 },
      { slot: 4, name: 'Workshop Enhancements', level: 1, endsAt: now + 5.2 * 3600_000, boost: 3, boostEndsAt: now + 16 * 3600_000 },
      { slot: 5 },
    ],
    nextLabs: [
      { name: 'Coins / Kill Bonus', level: 70, coins: 1_388_800, hours: 218, gain: 1.02e9, paybackDays: 0, covered: true },
      { name: 'Gold Bot - Duration', level: 1, coins: 86.8e9, hours: 86, gain: 1.04e9, paybackDays: 83.3, covered: true },
      { name: 'Death Wave Coin Bonus', level: 14, coins: 1.32e9, hours: 121, gain: 440.9e6, paybackDays: 2.9, covered: true },
      { name: 'Spotlight Coin Bonus', level: 19, coins: 16.44e9, hours: 288, gain: 976.6e6, paybackDays: 16.2, covered: true },
    ],
    labPlan: [
      { slot: 1, name: 'Golden Tower Bonus', level: 19, startsAt: now + 33 * 3600_000, endsAt: now + 134 * 3600_000, coins: 5.97e9, gain: 952e6, paybackDays: 6.3 },
      { slot: 2, name: 'Coins / Kill Bonus', level: 70, startsAt: now + 64 * 3600_000, endsAt: now + 141 * 3600_000, coins: 1_388_800, gain: 1.02e9, paybackDays: 0 },
      { slot: 4, name: 'Death Wave Coin Bonus', level: 14, startsAt: now + 5.2 * 3600_000, endsAt: now + 64 * 3600_000, coins: 1.32e9, gain: 440.9e6, paybackDays: 2.9 },
      { slot: 5, name: 'Labs Speed', level: 58, startsAt: now, endsAt: now + 125 * 3600_000, coins: 3_133_480, faster: 0.0093 },
    ],
    unlocks: [
      { kind: 'weapon', currency: 'stones', name: 'Ultimate Weapon 7', price: 1750, covered: false },
      { kind: 'workshop', currency: 'coins', name: 'Wall Health, Wall Rebuild', price: 500e6, covered: true },
      { kind: 'workshop', currency: 'coins', name: 'Rend Armor Chance, Rend Armor Mult', price: 500e9, covered: false },
    ],
    milestones: [
      { tier: 12, wave: 750, best: 747, reward: '15 Stones' },
      { tier: 11, wave: 1000, best: 858, reward: '10 Stones' },
      { tier: 9, wave: 2000, best: 1823, reward: '85 Gems' },
    ],
    sdkBehind: true,
    nextBuys: [{ name: 'Coin Bonus enhancement 0 → 1', coins: 55e9, gain: 2.5e9, paybackDays: 22, paybackDaysAtMost: 44, covered: true, afterLab: 'Workshop Enhancements', first: ['more than 50B spent on other Utility enhancements'] }],
    boosts: { slots: [2, 3, 3, 2, 3].map((boost, index) => ({ slot: index + 1, boost })), cellsADay: 65_280, earned: 79_521, earnedLow: 38_305, leanSlots: [2, 2, 3, 2, 2].map((boost, index) => ({ slot: index + 1, boost })) },
    weapons: [
      { name: 'Death Wave', stats: [{ name: 'Damage', level: 1, stones: 5 }, { name: 'Quantity', level: 2, stones: 500 }, { name: 'Cooldown', level: 4, stones: 56 }] },
      { name: 'Golden Tower', stats: [{ name: 'Multiplier', level: 11, stones: 138 }, { name: 'Duration', level: 7, stones: 59 }, { name: 'Cooldown', level: 4, stones: 64 }] },
    ],
    leagues: [
      { name: 'Gold', up: { to: 'Platinum', rank: 4 }, prizes: [[1, 1, 80, 300], [2, 2, 70, 250], [3, 4, 60, 200], [5, 6, 40, 150], [7, 8, 30, 125], [9, 10, 28, 100], [11, 12, 26, 90], [13, 15, 24, 80], [16, 22, 22, 70], [23, 30, 20, 50]].map(([from, to, stones, gems]) => ({ from, to, stones, gems })) },
    ],
    unranked: [
      { name: 'Module slot levels', why: 'no model here turns a module slot level into coins per day' },
      { name: 'Workshop unlocks, such as the Wall', why: 'the wave survival model does not read the Wall, so its extra waves cannot be priced' },
    ],
    dissonant: [
      { tier: 1, tab: 'attack', wave: 2113, boost: 1.89, rows: [{ wave: 2500, gain: 0.17 }, { wave: 3000, gain: 0.4 }, { wave: 3500, gain: 0.66 }] },
      { tier: 1, tab: 'defense', wave: 0, boost: 1, rows: [{ wave: 1000, gain: 0.24 }, { wave: 1500, gain: 0.49 }, { wave: 2000, gain: 0.8 }] },
      { tier: 1, tab: 'utility', wave: 3051, boost: 1.84, rows: [{ wave: 3500, gain: 0.13, days: 2.6 }, { wave: 4000, gain: 0.28, days: 1.2 }, { wave: 4500, gain: 0.44, days: 0.8 }] },
      { tier: 1, tab: 'weapons', wave: 5000, boost: 5 },
    ],
  },
};

const madeUpHistory: RunSummary[] = [
  {
    id: 'play320', folders: ['play320'], started: now - 4497_000, lastAt: now, restarts: 0, live: true,
    battles: [
      { id: 1, tier: 1, firstWave: 1, lastWave: 12, rows: 12, skipped: 0, began: now - 4497_000, lastAt: now - 4393_000, coins: '310', coinsValue: 310, cells: '0', endedAt: 12, endedBy: 'Fast', gems: 0, upgradeLevels: 4, upgradeCost: 120, coinsPerHourGame: '2.1K', gameTime: '8m 40s', realTime: '1m 44s' },
      // (The figures are those of the kept frames' Battle Report: until 2026-12-21 they were another battle's.)
      { id: 2, tier: 1, firstWave: 1, lastWave: 320, rows: 320, skipped: 0, began: now - 4393_000, lastAt: now, coins: '544.82M', coinsValue: 544.82e6, cells: '240', cellsValue: 240, gems: 5, upgradeLevels: 61, upgradeCost: 912_000, coinsPerHourGame: '446.51M', cellsPerHourGame: '197', gameTime: '4h 55m 33s', realTime: '1h 13m 13s', dissonant: 'Utility', cardPreset: 'Farming' },
    ],
  },
  {
    id: '2026-12-08T23-00-15', folders: ['2026-12-08T23-00-15', '2026-12-08T23-41-02'], started: now - 30 * 3600_000, lastAt: now - 26 * 3600_000, restarts: 1, live: false,
    battles: [
      { id: 1, tier: 7, firstWave: 1, lastWave: 2243, rows: 2190, skipped: 53, began: now - 30 * 3600_000, lastAt: now - 26 * 3600_000, coins: '18.42B', coinsValue: 18.42e9, cells: '1.21K', cellsValue: 1210, endedAt: 2243, endedBy: 'Boss', gems: 14, upgradeLevels: 482, upgradeCost: 9.4e9, coinsPerHourGame: '4.64B', cellsPerHourGame: '305', gameTime: '18h 2m', realTime: '3h 58m' },
    ],
  },
];

/// How a capture of the newest real run would stand: the figures are its last battle's.
function standingOf(run: RunSummary, cards: Catalog | null): RemoteStatus {
  const battle = run.battles[run.battles.length - 1];
  const hours = Math.max(1, run.lastAt - run.started) / 3_600_000;
  return {
    v: 1, mode: 'capture', state: 'capturing', folder: `out/${run.folders[run.folders.length - 1] ?? run.id}`, startedAt: run.started, updatedAt: now,
    tier: battle?.tier ?? null, wave: battle?.lastWave ?? null, battle: run.battles.length, coinsText: battle?.coins ?? null, coinsEarnedText: battle?.coins ?? null, coinsEarned: battle?.coinsValue ?? null,
    coinsPerHour: figureRead(battle?.coinsPerHourGame), wavesPerHour: battle ? Math.round((battle.lastWave - battle.firstWave) / hours) : null, cellsEarned: battle?.cellsValue ?? null,
    gemsGained: run.battles.reduce((sum, each) => sum + (each.gems ?? 0), 0), gameSpeed: 5, autoRestart: false, cardPreset: cards?.cardPreset ?? null, upgradePreset: null,
    tournament: !!battle?.tournament, recogniserFailing: false, relaunches: run.restarts, quiet: 0, driving: true, gems: true, demon: true, buying: true,
  };
}

const history: RunSummary[] = real && real.history.length > 0 ? real.history.map((run, index) => (index === 0 ? { ...run, live: true } : run)) : madeUpHistory;
const catalog: Catalog = real?.catalog ? { ...madeUpCatalog, ...real.catalog } : madeUpCatalog;
const widget: WidgetSummary = real?.widget ?? madeUpWidget;
const status: RemoteStatus = real?.status ?? (real && real.history.length > 0 ? standingOf(history[0], catalog) : madeUp);

export function useFixtureRemote(scene = 'running'): Remote {
  const [commands, setCommands] = useState<SentCommand[]>([]);
  const [stopped, setStopped] = useState(false);
  const [live, setLive] = useState(status);
  const [view, setView] = useState(frames.views[0]);
  const [plans, setPlans] = useState(somePlans);
  // (As the agent does: off once a battle is queued, and left off after the last.)
  const queued = (plans.queue?.entries.length ?? 0) > 0;
  useEffect(() => { if (queued) setLive((before) => ({ ...before, autoRestart: false })); }, [queued]);

  const actions = useMemo<RemoteActions>(() => ({
    send(type, args) {
      const id = 'c' + ++sent;
      const step = (state: SentCommand['state'], message?: string) =>
        setCommands((before) => before.map((each) => (each.id === id ? { ...each, state, message } : each)));
      setCommands((before) => [{ id, type, args, createdAt: Date.now(), state: 'pending' }, ...before]);
      setTimeout(() => step('accepted'), 400);
      setTimeout(() => step('running'), 900);
      setTimeout(() => {
        if (type === 'setCardPreset') setLive((before) => ({ ...before, cardPresetNext: args?.name ?? null }));
        if (type === 'setCardPreset') return step('done', 'the game changes cards only between battles: ' + (args?.name ?? 'it') + ' is taken at the main menu before the next battle the capture starts');
        if (type === 'setWorkshopPreset') setLive((before) => ({ ...before, workshopPresetNext: args?.name ?? null }));
        if (type === 'setWorkshopPreset') return step('done', 'the Workshop preset is changed only between battles: ' + (args?.name ?? 'it') + ' is taken at the main menu before the next battle the capture starts');
        step('done');
        setPlans((before) => playPlans(before, type, args, true, catalog.account ?? null));
        if (type === 'stopTool') setStopped(true);
        // (`start` is every kind of start; the other two are an older app's.)
        const starts = type === 'start' || type === 'startRun' || type === 'startMonitor';
        if (starts) setStopped(false);
        setLive((before) => ({
          ...before,
          state: type === 'pause' ? 'paused' : type === 'resume' || starts ? 'capturing' : type === 'stopTool' ? 'stopped' : before.state,
          tier: type === 'startRun' || type === 'start' ? (args?.tier ?? before.tier) : before.tier,
          autoRestart: type === 'setAutoRestart' ? !!args?.on : type === 'start' && args?.on !== undefined ? !!args.on : before.autoRestart,
          // How much is filmed, as the switch asked: every wave, or left to the tool (which films a new tier in full).
          ...(type === 'setCollection' ? { collectAsked: args?.name === 'full' ? 'full' as const : 'auto' as const, collect: args?.name === 'lean' ? 'lean' as const : 'full' as const } : {}),
          endWave: type === 'setEndWave' ? (args?.endWave ?? null) : before.endWave,
          gameSpeed: type === 'setSpeed' ? (args?.speed ?? before.gameSpeed) : before.gameSpeed,
          gems: type === 'setCollect' && args?.what === 'gems' ? !!args.on : before.gems,
          demon: type === 'setCollect' && args?.what === 'demon' ? !!args.on : before.demon,
          buying: type === 'setCollect' && args?.what === 'upgrades' ? !!args.on : before.buying,
          upgradePreset: type === 'setUpgradePreset' ? (args?.name ?? null) : before.upgradePreset,
        }));
      }, 1700);
    },
    requestView(show) {
      const of = frames.views.filter((each) => each.show.view === show.view);
      const found = of.find((each) => each.show.capture === show.capture) ?? of[0];
      if (found) setView({ ...found, show: { ...found.show, ...show } });
    },
    leaveView() {},
    verifyAgain() {},
    allowSpeedWidget: () => new Promise((done) => setTimeout(done, 1200)),
    async stopSpeedWidget() {},
    signOut() {},
  }), []);

  const data: RemoteData = {
    access: 'ok', connected: true,
    agent: { online: true, lastSeen: Date.now(), host: 'studio.local', version: 1, capture: stopped ? 'none' : 'running', plans, plansKept: true },
    status: live, hello: frames.hello, dashStatus: frames.status, panels: frames.panels, catalog, history, historyLoaded: true, widget, speedWidget: null, commands,
    viewer: { view }, clockOffset: 0,
  };
  const shown = (scenes[scene] ?? scenes.running)(data);
  // A scene's own commands (its toasts) come before any sent while looking at it.
  return { data: { ...shown, commands: [...commands, ...shown.commands.filter((each) => !commands.includes(each))] }, actions, user: { name: 'Fixture', email: 'you@example.com' } };
}
