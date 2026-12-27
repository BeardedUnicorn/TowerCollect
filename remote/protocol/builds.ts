// What each battle was played with: the cards in use, the Workshop's levels, the relics held, the labs,
// the weapons' stats, the modules worn, the bots, the guardian's chips and the Extra Orbs' range, as
// `builds.ts` (at the root) reads them from the copies of the game's export that every run keeps. This Mac's alone: it goes to no database. The Mac app's Performance
// sets like battles beside each other and says what was different between them.

import type { BattleSummary, RunSummary } from './protocol.ts';

export type PartKind = 'card' | 'workshop' | 'relic' | 'lab' | 'weapon' | 'module' | 'bot' | 'guardian' | 'setting';
/// The kinds in the order they are listed.
export const partKinds: PartKind[] = ['card', 'workshop', 'relic', 'lab', 'weapon', 'module', 'bot', 'guardian', 'setting'];

/// What a bot or a chip of the guardian's has beside its stats, at 1: it is in use ("bot/Golden Bot/in use").
export const inUse = 'in use';

/// A build: each thing by its kind and name ("card/Cells", "workshop/Defense/Health", "relic/CoinBonus/Silver
/// Badge"), with its level, or for a relic what it adds. What is not there is at nought: a card that is
/// not in use, a relic not held.
export type Build = Record<string, number>;

/// One battle's build as it is sent: what is other than in the build before it (the first is whole), and
/// what that one had and this one has not. A build is some three hundred figures, and one battle differs
/// from the last in a few.
export interface BuildStep {
  /// The folder under out/ its copy of the export was kept in, and when that copy was made.
  folder: string;
  at: number;
  /// It is the copy made as the battle started, for want of another in the folder: up to five minutes old, and
  /// perhaps of the battle before.
  start?: true;
  set: Build;
  gone?: string[];
}

/// A build in full, with where and when it was read.
export interface BuildAt { folder: string; at: number; start?: true; build: Build }

/// Builds one after another as the steps between them.
export function buildSteps(builds: BuildAt[]): BuildStep[] {
  let before: Build = {};
  return builds.map(({ folder, at, start, build }) => {
    const set: Build = {};
    for (const [key, level] of Object.entries(build)) if (before[key] !== level) set[key] = level;
    const gone = Object.keys(before).filter((key) => !(key in build));
    before = build;
    return { folder, at, ...(start ? { start } : {}), set, ...(gone.length > 0 ? { gone } : {}) };
  });
}

/// The steps as builds in full again.
export function buildsOf(steps: BuildStep[]): BuildAt[] {
  let build: Build = {};
  return steps.map(({ folder, at, start, set, gone }) => {
    build = { ...build, ...set };
    for (const key of gone ?? []) delete build[key];
    return { folder, at, ...(start ? { start } : {}), build };
  });
}

/// How long before its first row a battle's own copy may have been made (its set-up, and up to fifty
/// waves with no row), and how long after its last.
const earlyMs = 15 * 60_000, lateMs = 5 * 60_000;

/// The build a battle of a run was played with: the first copy made in it. By the folder and the time, and
/// not by the battle's number, which the folder's files do not always count alike. A copy made as it started
/// is taken only where none of its folders has another: the battle of 2026-12-13 22:51, recorded in four, had in
/// the first only that, with the cards of the Dissonant run before it. Null where no copy was kept.
export function buildOf(run: RunSummary, battle: BattleSummary, builds: BuildAt[]): Build | null {
  const before = run.battles[run.battles.indexOf(battle) - 1];
  const from = Math.max(battle.began - earlyMs, before ? before.lastAt : 0);
  const its = builds.filter((each) => run.folders.includes(each.folder) && each.at >= from && each.at <= battle.lastAt + lateMs);
  return (its.find((each) => !each.start) ?? its[0])?.build ?? null;
}

/// One thing that is other in one build than in another. Nought is not there: a card put in (from 0) or
/// taken out (to 0), a relic found.
export interface BuildChange { key: string; kind: PartKind; what: string; from: number; to: number }

const partOf = (key: string): { kind: PartKind; what: string } => {
  const at = key.indexOf('/');
  return { kind: key.slice(0, at) as PartKind, what: key.slice(at + 1) };
};

/// What is other in `after` than in `before`, by kind (`partKinds`) and then by name. A bot or a chip put in or
/// taken out is one change, and its stats are not each said to go from or to nought with it.
export function buildChanges(before: Build, after: Build): BuildChange[] {
  const other = (key: string) => (before[key] ?? 0) !== (after[key] ?? 0);
  const itsUse = (key: string) => key.slice(0, key.lastIndexOf('/') + 1) + inUse;
  return [...new Set([...Object.keys(before), ...Object.keys(after)])]
    .filter((key) => other(key) && (!/^(bot|guardian)\//.test(key) || key === itsUse(key) || !other(itsUse(key))))
    .map((key) => ({ key, ...partOf(key), from: before[key] ?? 0, to: after[key] ?? 0 }))
    .sort((a, b) => partKinds.indexOf(a.kind) - partKinds.indexOf(b.kind) || a.what.localeCompare(b.what));
}
