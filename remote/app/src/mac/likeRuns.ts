// Like battles beside each other by the wave: which battles are alike, what each earned an hour and how
// its health stood at each wave, what was other in the tower from one to the next, and the battles before
// such a change beside those after it. (Performance.tsx draws it.)

import type { BattleSummary, RunSummary } from '@towercollect/protocol';
import { buildChanges, buildOf, inUse, type Build, type BuildAt, type BuildChange } from '@towercollect/protocol/builds';
import { longestStretch, shortestStretch, stepsOf, type Causes } from '@towercollect/protocol/causes';
import { count } from '../blocks/format';
import { killed, kindOfBattle, leagues, median, reached, tabOf, type Kind, type Tab } from './runs';

/// One battle recorded, with its run and the build it was played with (null where no copy of the export was kept).
export interface Played { id: string; run: RunSummary; battle: BattleSummary; kind: Kind; build: Build | null }

/// Every battle there is, the oldest first.
export function battlesPlayed(history: RunSummary[], builds: BuildAt[]): Played[] {
  return history.flatMap((run) => run.battles.map((battle): Played => ({ id: `${run.id}#${battle.id}`, run, battle, kind: kindOfBattle(battle), build: buildOf(run, battle, builds) })))
    .sort((a, b) => a.battle.began - b.battle.began);
}

// MARK: - Which battles are alike

/// What the battles drawn have in common. Null is any: of a tournament's leagues, of the tabs a Dissonant
/// run goes without, of the tiers, of the cards.
export interface Filter { kind: Kind['kind']; tier: number | null; league: string | null; tab: Tab | null; cards: string | null }

export const isFilter = (value: unknown): value is Filter => {
  const each = value as Partial<Filter> | null;
  const textOrNull = (part: unknown) => part === null || typeof part === 'string';
  return typeof each === 'object' && each !== null && ['battle', 'dissonant', 'tournament'].includes(each.kind as string)
    && (each.tier === null || typeof each.tier === 'number') && textOrNull(each.league) && textOrNull(each.cards) && (each.tab === null || tabOf(each.tab) !== null);
};

/// The battles like one battle: its kind, its tier (or its league), the tab it goes without and its cards.
export function like(played: Played): Filter {
  const { kind, battle } = played;
  return {
    kind: kind.kind, tier: kind.kind === 'tournament' ? null : battle.tier, league: kind.kind === 'tournament' ? kind.league ?? null : null,
    tab: kind.kind === 'dissonant' ? kind.tab ?? null : null, cards: battle.cardPreset ?? null,
  };
}

export interface Choices { tiers: number[]; leagues: string[]; tabs: Tab[]; cards: string[] }

const tabOrder: Tab[] = ['attack', 'defense', 'utility', 'weapons'];

/// What there is to choose of each, among the battles recorded: each by what is chosen before it (the
/// kind, then the tier or league, then the tab, then the cards).
export function choicesOf(all: Played[], filter: Filter): Choices {
  const kind = all.filter((each) => each.kind.kind === filter.kind);
  const distinct = <T>(values: Array<T | null | undefined>) => [...new Set(values.filter((value): value is T => value != null))];
  const tournament = filter.kind === 'tournament';
  const on = kind.filter((each) => (tournament ? filter.league == null || each.kind.league === filter.league : filter.tier == null || each.battle.tier === filter.tier));
  const without = on.filter((each) => filter.kind !== 'dissonant' || filter.tab == null || each.kind.tab === filter.tab);
  const rank = (league: string) => leagues.findIndex((each) => each.toLowerCase() === league.toLowerCase());
  return {
    tiers: tournament ? [] : distinct(kind.map((each) => each.battle.tier)).sort((a, b) => a - b),
    leagues: tournament ? distinct(kind.map((each) => each.kind.league)).sort((a, b) => rank(a) - rank(b)) : [],
    tabs: filter.kind === 'dissonant' ? tabOrder.filter((tab) => on.some((each) => each.kind.tab === tab)) : [],
    cards: distinct(without.map((each) => each.battle.cardPreset)).sort((a, b) => a.localeCompare(b)),
  };
}

/// A filter with what no battle recorded has let go: a tier chosen among the farm's is not one of the
/// Dissonant runs'.
export function settled(all: Played[], filter: Filter): Filter {
  let next = { ...filter };
  const keep = <T>(value: T | null, among: T[]) => (value != null && among.includes(value) ? value : null);
  next = { ...next, tier: keep(next.tier, choicesOf(all, next).tiers), league: keep(next.league, choicesOf(all, next).leagues) };
  next = { ...next, tab: keep(next.tab, choicesOf(all, next).tabs) };
  return { ...next, cards: keep(next.cards, choicesOf(all, next).cards) };
}

export function alike(all: Played[], filter: Filter): Played[] {
  return all.filter((each) => each.kind.kind === filter.kind
    && (filter.kind === 'tournament' ? filter.league == null || each.kind.league === filter.league : filter.tier == null || each.battle.tier === filter.tier)
    && (filter.kind !== 'dissonant' || filter.tab == null || each.kind.tab === filter.tab)
    && (filter.cards == null || each.battle.cardPreset === filter.cards));
}

// MARK: - By the wave

/// A battle's line: each wave it has a figure at, and null where there is a stretch with none.
export type Points = Array<[wave: number, value: number | null]>;
export type Measure = 'coins' | 'cells' | 'total' | 'current' | 'margin';
/// An hour's earnings in the stretch of waves that ends at the wave, or over all of the battle until it.
export type PerHour = 'there' | 'soFar';
/// The current health: the least it was in the stretch, or as last read in it.
export type Current = 'lowest' | 'last';

/// (The stretches are those a difference between two of them is explained by: protocol's causes.ts.)
const shortest = shortestStretch, longest = longestStretch;

function earned(battle: BattleSummary, what: 'coins' | 'cells', how: PerHour): Points {
  const course = (battle.course ?? []).map(([wave, coins, seconds, cells]) => ({ wave, seconds, value: what === 'coins' ? coins : cells }));
  if (how === 'soFar') return course.filter((point) => point.value != null && point.seconds >= 60).map((point) => [point.wave, point.value! / (point.seconds / 3600)]);
  const points: Points = [];
  // (The game's figures are of the battle from its start, so the first stretch begins at nothing.)
  let from = { wave: 0, seconds: 0, value: 0 };
  for (const { wave, seconds, value } of course) {
    if (value == null || wave - from.wave < shortest || seconds <= from.seconds) continue;
    points.push([wave, wave - from.wave > longest || value < from.value ? null : (value - from.value) / ((seconds - from.seconds) / 3600)]);
    from = { wave, seconds, value };
  }
  return points;
}

export function pointsOf(battle: BattleSummary, measure: Measure, { perHour = 'there', current = 'lowest' }: { perHour?: PerHour; current?: Current } = {}): Points {
  if (measure === 'coins' || measure === 'cells') return earned(battle, measure, perHour);
  const points: Points = [];
  for (const [wave, total, last, lowest] of battle.health ?? []) {
    // (Recorded by no one for a while: the line stops, and goes on where the bar was read again.)
    if (points.length > 0 && wave - points[points.length - 1][0] > longest) points.push([points[points.length - 1][0] + 1, null]);
    points.push([wave, measure === 'total' ? total : measure === 'margin' ? (total > 0 ? lowest / total : null) : current === 'lowest' ? lowest : last]);
  }
  return points;
}

/// The same line off what the agent read of the battle as it was pinned: a battle in hand has gone on since the
/// history was read, and the health the bar showed once a battle had ended is the next one's.
export function pointsFrom(causes: Causes, measure: Measure, { perHour = 'there', current = 'lowest' }: { perHour?: PerHour; current?: Current } = {}): Points {
  if ((measure === 'coins' || measure === 'cells') && perHour === 'soFar') return causes.points.flatMap((point): Points => { const value = point[measure]; return value != null && point.seconds >= 60 ? [[point.wave, value / (point.seconds / 3600)]] : []; });
  const points: Points = [];
  let last = 0;
  for (const { from, to, value } of stepsOf(causes, measure, current)) {
    if (points.length > 0 && from !== last) points.push([last + 1, null]);
    points.push([to, value]);
    last = to;
  }
  return points;
}

/// Whether a line has anything to draw: two figures at least.
export const drawn = (points: Points) => points.filter(([, value]) => value != null).length >= 2;

/// A line's figure at a wave, between the points on either side of it: null before its first, past its
/// last, and in a stretch with none.
export function valueAt(points: Points, wave: number): number | null {
  if (points.length === 0 || wave < points[0][0] || wave > points[points.length - 1][0]) return null;
  const after = points.findIndex(([at]) => at >= wave);
  const [toWave, to] = points[after];
  if (toWave === wave || after === 0) return to;
  const [fromWave, from] = points[after - 1];
  return from == null || to == null ? null : from + ((to - from) * (wave - fromWave)) / (toWave - fromWave);
}

/// The wave the battles are set side by side at until one is chosen: the furthest (by fifties) that three in four
/// of those drawn got to. (Until 2026-12-21 half of them: the graph opened on a wave the other half had no dot at.)
export function usualWave(battles: Played[]): number {
  const waves = battles.filter((each) => drawn(pointsOf(each.battle, 'coins')) || drawn(pointsOf(each.battle, 'total'))).map((each) => reached(each.battle)).sort((a, b) => a - b);
  return Math.max(50, Math.floor((waves[Math.floor(waves.length / 4)] ?? 50) / 50) * 50);
}

// MARK: - What was other in the tower

/// What was other in one battle than in the like one before it.
export interface ChangedAt { id: string; at: number; changes: BuildChange[] }

/// The changes from each of the battles to the next, the oldest first. A battle whose build is not known
/// is passed over: what changed in it shows in the next that is.
export function changesAmong(battles: Played[]): ChangedAt[] {
  const found: ChangedAt[] = [];
  let before: Build | null = null;
  for (const { id, battle, build } of battles) {
    if (!build) continue;
    const changes = before ? buildChanges(before, build) : [];
    if (changes.length > 0) found.push({ id, at: battle.began, changes });
    before = build;
  }
  return found;
}

const spaced = (name: string) => name.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase();

/// What a relic adds, in the unit of its stat: "+5% coin bonus", "+1m bot range".
function relicAdds(stat: string, benefit: number): string {
  const size = Number((stat === 'BotRange' || stat === 'WallRebuild' ? benefit : benefit * 100).toFixed(2));
  return `${size > 0 ? '+' : ''}${size}${stat === 'BotRange' ? 'm' : stat === 'WallRebuild' ? 's' : '%'} ${spaced(stat)}`;
}

/// A change in a few words: "Cells card 6 → 7", "Workshop Health 3,300 → 3,409", "Silver Badge relic, +5% coin bonus".
export function changeSaid({ kind, what, from, to }: BuildChange): string {
  const step = `${count(from)} → ${count(to)}`;
  switch (kind) {
    case 'card': return from === 0 ? `${what} card in, level ${to}` : to === 0 ? `${what} card out` : `${what} card ${step}`;
    case 'workshop': {
      const [tab, ...stat] = what.split('/');
      return `${tab === 'Enhancement' ? 'Enhancement' : 'Workshop'} ${stat.join('/')} ${step}`;
    }
    case 'relic': {
      const [stat, ...name] = what.split('/');
      return to === 0 ? `${name.join('/')} relic gone` : `${name.join('/')} relic, ${relicAdds(stat, to - from)}`;
    }
    case 'module': return from === 0 ? `${what} module in, level ${to}` : to === 0 ? `${what} module out` : `${what} module ${step}`;
    case 'bot': case 'guardian': {
      const at = what.lastIndexOf('/');
      const its = what.slice(0, at), stat = what.slice(at + 1);
      const named = kind === 'guardian' ? `${its} chip` : its;
      return stat === inUse ? `${named} ${to === 0 ? 'out' : 'in'}` : `${named} ${stat} ${step}`;
    }
    // (A measure and not a level: `count` would round it.)
    case 'setting': return `${what} ${from} → ${to}`;
    case 'weapon': if (what.endsWith(' unlocked')) return what; break;
    case 'lab': break;
  }
  return `${what}${kind === 'lab' ? ' lab' : ''} ${step}`;
}

export interface BuildSaid { cards: number; cardLevels: number; workshop: number; relics: number; coinRelics: number }

/// A build in a few figures: the cards in use and their levels together, the Workshop's levels, the
/// relics and what they add to coins.
export function buildSaid(build: Build): BuildSaid {
  const said: BuildSaid = { cards: 0, cardLevels: 0, workshop: 0, relics: 0, coinRelics: 0 };
  for (const [key, level] of Object.entries(build)) {
    if (key.startsWith('card/')) { said.cards += 1; said.cardLevels += level; }
    // (The enhancements are levels of another kind, with prices of their own.)
    else if (key.startsWith('workshop/') && !key.startsWith('workshop/Enhancement/')) said.workshop += level;
    else if (key.startsWith('relic/')) { said.relics += 1; if (key.startsWith('relic/CoinBonus/')) said.coinRelics += level; }
  }
  return said;
}

// MARK: - Before a change and after it

/// How many battles on each side of a change are set beside each other, and how many a figure needs: as
/// All time sets its days (protocol's changes.ts).
export const besideMost = 5, besideLeast = 3;

export interface Side { battles: number; coins: number | null; cells: number | null; total: number | null; reached: number | null }
export interface BeforeAfter {
  before: Side; after: Side;
  /// What else was other between the first of these battles and the last, but for what changed with the one picked.
  also: BuildChange[];
}

/// The battles nearest a change on each side that got to a wave: the middle one's figures there. `from` is the
/// first battle with the change. A figure fewer than three of them have is none.
export function beforeAndAfter(battles: Played[], from: string, wave: number, perHour: PerHour = 'there'): BeforeAfter | null {
  const at = battles.findIndex((each) => each.id === from);
  if (at < 0) return null;
  const there = (each: Played) => valueAt(pointsOf(each.battle, 'coins', { perHour }), wave) != null || valueAt(pointsOf(each.battle, 'total'), wave) != null;
  const before = battles.slice(0, at).filter(there).slice(-besideMost), after = battles.slice(at).filter(there).slice(0, besideMost);
  const side = (some: Played[]): Side => {
    const middle = (of: (each: Played) => number | null) => {
      const values = some.map(of).filter((value): value is number => value != null);
      return values.length < besideLeast ? null : median(values);
    };
    const value = (measure: Measure) => middle((each) => valueAt(pointsOf(each.battle, measure, { perHour }), wave));
    // (The wave reached is of those an enemy ended: a battle the player stopped got as far as it was let.)
    return { battles: some.length, coins: value('coins'), cells: value('cells'), total: value('total'), reached: middle((each) => (killed(each.battle) ? reached(each.battle) : null)) };
  };
  const known = [...before, ...after].filter((each) => each.build);
  const picked = new Set(changesAmong(battles).find((each) => each.id === from)?.changes.map((each) => each.key));
  const also = known.length < 2 ? [] : buildChanges(known[0].build!, known[known.length - 1].build!).filter((each) => !picked.has(each.key));
  return { before: side(before), after: side(after), also };
}
