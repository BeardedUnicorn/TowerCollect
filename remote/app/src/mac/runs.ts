// What the history says of a run in a figure or two, and of the runs on a tier taken together:
// for the comparisons the window draws (the dashboard's "vs usual", the history's chart and its
// differences, Start's "what to expect"). Coins an hour are of real time, as the dashboard's are.

import type { RunSummary } from '@towercollect/protocol';

const hourMs = 3_600_000;
/// A run shorter than this says nothing of what a tier earns an hour.
export const shortRunMs = 10 * 60_000;

/// The tier a run was on: its last battle's (a run is started on one tier), or null with no battle.
export function tierOf(run: RunSummary): number | null {
  const last = run.battles[run.battles.length - 1];
  return last ? last.tier : null;
}

export function coinsOf(run: RunSummary): number | null {
  const known = run.battles.filter((battle) => battle.coinsValue != null);
  return known.length === 0 ? null : known.reduce((sum, battle) => sum + (battle.coinsValue ?? 0), 0);
}

export function cellsOf(run: RunSummary): number {
  return run.battles.reduce((sum, battle) => sum + (battle.cellsValue ?? (Number.isFinite(Number(battle.cells)) ? Number(battle.cells) : 0)), 0);
}

export function gemsOf(run: RunSummary): number {
  return run.battles.reduce((sum, battle) => sum + (battle.gems ?? 0), 0);
}

export function bestWaveOf(run: RunSummary): number {
  return run.battles.reduce((most, battle) => Math.max(most, battle.lastWave), 0);
}

export function lengthOf(run: RunSummary): number {
  return Math.max(0, run.lastAt - run.started);
}

/// Coins an hour of real time over the whole run, or null where it has no coins or is too short.
export function perHourOf(run: RunSummary): number | null {
  const coins = coinsOf(run);
  const length = lengthOf(run);
  return coins == null || length < shortRunMs ? null : coins / (length / hourMs);
}

export interface Usual { runs: number; perHour: number | null; coins: number | null; cells: number | null; gems: number | null; length: number | null; bestWave: number; lastAt: number }

const mean = (values: number[]) => (values.length === 0 ? null : values.reduce((sum, value) => sum + value, 0) / values.length);

/// What the finished runs on a tier come to, taken together; null where there is none. `except`
/// is a run left out (the one being compared with the rest).
export function usualOn(history: RunSummary[], tier: number | null, except?: string): Usual | null {
  if (tier == null) return null;
  const runs = history.filter((run) => !run.live && run.id !== except && tierOf(run) === tier && !run.battles.some((battle) => battle.tournament));
  if (runs.length === 0) return null;
  const numbers = <T,>(of: (run: RunSummary) => T | null) => runs.map(of).filter((value): value is T => value != null) as number[];
  return {
    runs: runs.length,
    perHour: mean(numbers(perHourOf)), coins: mean(numbers(coinsOf)), cells: mean(runs.map(cellsOf)), gems: mean(runs.map(gemsOf)), length: mean(runs.map(lengthOf)),
    bestWave: runs.reduce((most, run) => Math.max(most, bestWaveOf(run)), 0),
    lastAt: runs.reduce((latest, run) => Math.max(latest, run.started), 0),
  };
}

export interface Difference { text: string; tone: 'good' | 'warn' | 'idle'; percent: number }

/// A figure beside what is usual: "▲ 8%", "▼ 12%", or "≈" within two in the hundred. Null where
/// there is nothing to compare with.
export function differenceOf(value: number | null | undefined, usual: number | null | undefined): Difference | null {
  if (value == null || usual == null || !Number.isFinite(value) || !(usual > 0)) return null;
  // A figure out of all proportion to the usual is not the same kind of thing (a capture that took
  // over a battle part-way counts only what it has seen earned): nothing is said of it.
  if (value < usual / 10 || value > usual * 10) return null;
  const percent = Math.round(((value - usual) / usual) * 100);
  if (Math.abs(percent) <= 2) return { text: '≈', tone: 'idle', percent };
  const shown = `${Math.abs(percent)}%`;
  return percent > 0 ? { text: `▲ ${shown}`, tone: 'good', percent } : { text: `▼ ${shown}`, tone: 'warn', percent };
}

/// The tiers the history has runs on, the lowest first.
export function tiersIn(history: RunSummary[]): number[] {
  return [...new Set(history.map(tierOf).filter((tier): tier is number => tier != null))].sort((a, b) => a - b);
}
