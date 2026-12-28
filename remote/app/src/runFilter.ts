// Which runs History lists, and in what order (since 2026-12-21, on the Mac and on the phone alike): by when they were,
// what they were, their tier and the cards they were played with. Until then the Mac had the tier alone and the phone
// nothing, and the best run of a month was found by reading down the list.

import type { RunSummary } from '@towercollect/protocol';
import { bestWaveOf, cellsOf, coinsOf, kindOf, lengthOf, perHourOf, tierOf, tiersIn, type Kind } from './mac/runs';

export type Since = 'any' | 'today' | 'week' | 'month' | 'between';
export type SortBy = 'newest' | 'coins' | 'perHour' | 'cells' | 'wave' | 'length';
export interface RunFilter {
  since: Since;
  /// The first and the last day of 'between', as a date field writes them ("2026-12-05"); null is no end on that side.
  from: string | null; to: string | null;
  kind: Kind['kind'] | null; tier: number | null; cards: string | null; sort: SortBy;
}

export const everyRun: RunFilter = { since: 'any', from: null, to: null, kind: null, tier: null, cards: null, sort: 'newest' };

export const sinceNames: Record<Since, string> = { any: 'Any time', today: 'Today', week: 'Last 7 days', month: 'Last 30 days', between: 'Between two days' };
export const sortNames: Record<SortBy, string> = { newest: 'Newest first', coins: 'Most coins', perHour: 'Most coins / hour', cells: 'Most cells', wave: 'Highest wave', length: 'Longest' };
export const kindFilterNames: Record<Kind['kind'], string> = { battle: 'Tier runs', dissonant: 'Dissonant', tournament: 'Tournaments' };

export const isRunFilter = (value: unknown): value is RunFilter => {
  const each = value as Partial<RunFilter> | null;
  const textOrNull = (part: unknown) => part === null || typeof part === 'string';
  return typeof each === 'object' && each !== null && String(each.since) in sinceNames && String(each.sort) in sortNames
    && textOrNull(each.from) && textOrNull(each.to) && textOrNull(each.cards) && (each.tier === null || typeof each.tier === 'number') && (each.kind === null || String(each.kind) in kindFilterNames);
};

/// A day as a date field writes it, at its first moment here; null for none.
function dayStart(text: string | null): number | null {
  const found = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text ?? '');
  return found ? new Date(Number(found[1]), Number(found[2]) - 1, Number(found[3])).getTime() : null;
}

/// The stretch of time a filter keeps to.
function stretch(filter: RunFilter, now: number): [number, number] {
  const midnight = (back: number) => { const date = new Date(now); date.setHours(0, 0, 0, 0); date.setDate(date.getDate() - back); return date.getTime(); };
  if (filter.since === 'today') return [midnight(0), Infinity];
  if (filter.since === 'week') return [midnight(6), Infinity];
  if (filter.since === 'month') return [midnight(29), Infinity];
  if (filter.since !== 'between') return [-Infinity, Infinity];
  const last = dayStart(filter.to), after = last == null ? null : new Date(last);
  after?.setDate(after.getDate() + 1);
  return [dayStart(filter.from) ?? -Infinity, after?.getTime() ?? Infinity];
}

/// The cards a run was played with: its battles', each once.
const cardsOf = (run: RunSummary) => [...new Set(run.battles.flatMap((battle) => (battle.cardPreset ? [battle.cardPreset] : [])))];

/// What there is to choose of each, among all the runs.
export function filterChoices(history: RunSummary[]): { kinds: Array<Kind['kind']>; tiers: number[]; cards: string[] } {
  return {
    kinds: (['battle', 'dissonant', 'tournament'] as const).filter((kind) => history.some((run) => run.battles.length > 0 && kindOf(run).kind === kind)),
    tiers: tiersIn(history),
    cards: [...new Set(history.flatMap(cardsOf))].sort((a, b) => a.localeCompare(b)),
  };
}

/// A filter as it can be chosen now: a tier, a kind or a card preset that no run has any more is let go of, for the
/// list of them has no such choice to show, or to take back. (The Mac let go of a tier alone, and the phone of nothing,
/// until 2026-12-27: a filter kept from before went on hiding runs behind a choice that was not there.) With no run
/// read yet nothing is known to be gone.
export function filterAsOffered(filter: RunFilter, history: RunSummary[]): RunFilter {
  if (history.length === 0) return filter;
  const { kinds, tiers, cards } = filterChoices(history);
  const kind = filter.kind != null && !kinds.includes(filter.kind) ? null : filter.kind;
  const tier = filter.tier != null && !tiers.includes(filter.tier) ? null : filter.tier;
  const named = filter.cards != null && !cards.includes(filter.cards) ? null : filter.cards;
  return kind === filter.kind && tier === filter.tier && named === filter.cards ? filter : { ...filter, kind, tier, cards: named };
}

/// The runs kept to, in the order asked for. A run is of a stretch of days when any of it was in them. The most of
/// something stands first, and a run it is not known of last; of two alike the newer.
export function filterRuns(history: RunSummary[], filter: RunFilter, now = Date.now()): RunSummary[] {
  const [from, to] = stretch(filter, now);
  const kept = history.filter((run) => run.lastAt >= from && run.started < to
    && (filter.kind == null || (run.battles.length > 0 && kindOf(run).kind === filter.kind))
    && (filter.tier == null || tierOf(run) === filter.tier)
    && (filter.cards == null || cardsOf(run).includes(filter.cards)));
  const by: Record<SortBy, (run: RunSummary) => number | null> = { newest: (run) => run.started, coins: coinsOf, perHour: perHourOf, cells: cellsOf, wave: bestWaveOf, length: lengthOf };
  const of = by[filter.sort];
  return kept.sort((a, b) => (of(b) ?? -1) - (of(a) ?? -1) || b.started - a.started);
}

/// Whether anything is kept out. (The order keeps nothing out.)
export const filtering = (filter: RunFilter) => filter.since !== 'any' || filter.kind != null || filter.tier != null || filter.cards != null;

/// What is listed, in a few words: "Last 7 days · Tier 7 · Farming cards".
export function filterWords(filter: RunFilter): string {
  return [
    filter.since === 'any' ? null : filter.since === 'between' ? [filter.from ? `from ${filter.from}` : null, filter.to ? `to ${filter.to}` : null].filter(Boolean).join(' ') || null : sinceNames[filter.since],
    filter.kind && kindFilterNames[filter.kind], filter.tier != null ? `Tier ${filter.tier}` : null, filter.cards ? `${filter.cards} cards` : null,
    filter.sort === 'newest' ? null : sortNames[filter.sort].toLowerCase(),
  ].filter(Boolean).join(' · ');
}

/// Where the bars of a chart are cut, or null where none is: a few that stand over three times above all the others
/// leave those nothing but a line along the foot (a Tier 1 run at 446M coins an hour among some at 4M). One in four
/// at the most is cut, and the rest are drawn to a quarter over the highest of them.
export function capOf(values: number[]): number | null {
  const sorted = values.filter((value) => value > 0).sort((a, b) => a - b);
  for (let index = sorted.length - 1; index >= 1 && sorted.length - index <= Math.max(1, Math.floor(sorted.length / 4)); index -= 1) {
    if (sorted[index] > 3 * sorted[index - 1]) return sorted[index - 1] * 1.25;
  }
  return null;
}
