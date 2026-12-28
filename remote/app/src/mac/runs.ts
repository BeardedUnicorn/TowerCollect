// What the history says of a run in a figure or two, and of the runs on a tier taken together:
// for the comparisons the window draws (the dashboard's "vs usual", the history's chart and its
// differences, Start's "what to expect"). Coins an hour are of real time, as the dashboard's are.

import type { BattleSummary, RemoteStatus, RunSummary, TournamentStanding } from '@towercollect/protocol';
import { gameLength } from '@towercollect/protocol/days';
import { count, figure } from '../blocks/format';
import { endedByHand, killed } from '../ends';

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

// (A length as the game writes it, "2h 15m 53s", in milliseconds: the days' arithmetic has it too.)
export { gameLength };

/// How long the run's battles went on, each by the game's own clock where it was read (Battle
/// Report: Real Time). A capture that takes a battle over part-way has that battle's coins from
/// its first wave, so they are set against the whole battle, not the time the capture was there.
export function battleTimeOf(run: RunSummary): number {
  return run.battles.reduce((sum, battle) => sum + (gameLength(battle.realTime) ?? Math.max(0, battle.lastAt - battle.began)), 0);
}

/// Whether a run is long enough to say what its tier earns.
const longEnough = (run: RunSummary) => (battleTimeOf(run) || lengthOf(run)) >= shortRunMs;

/// Coins an hour of real time over the run's battles, or null where it has no coins or is too short.
export function perHourOf(run: RunSummary): number | null {
  const coins = coinsOf(run);
  const length = battleTimeOf(run) || lengthOf(run);
  return coins == null || !longEnough(run) ? null : coins / (length / hourMs);
}

/// The run being captured, as the capture says it stands now: the history is written every few
/// minutes, and between times its row would say a wave and figures the header has moved on from.
export function asItStands(run: RunSummary, status: RemoteStatus | null | undefined, now = Date.now()): RunSummary {
  const last = run.battles[run.battles.length - 1];
  if (!run.live || !status || !last || status.wave == null || status.tier !== last.tier || status.wave < last.lastWave) return run;
  const battle = {
    ...last, lastWave: status.wave, lastAt: Math.max(last.lastAt, now),
    ...(status.coinsEarned != null ? { coinsValue: status.coinsEarned, coins: status.coinsEarnedText ?? last.coins } : {}),
    ...(status.cellsEarned != null ? { cellsValue: status.cellsEarned, cells: String(status.cellsEarned) } : {}),
    // (The game's own clock is as old as the history's reading of it: the time since is added.)
    ...(gameLength(last.realTime) != null ? { realTime: undefined } : {}),
  };
  const sinceRead = gameLength(last.realTime) != null ? gameLength(last.realTime)! + Math.max(0, now - last.lastAt) : null;
  return { ...run, lastAt: Math.max(run.lastAt, now), battles: [...run.battles.slice(0, -1), sinceRead != null ? { ...battle, began: now - sinceRead } : battle] };
}

// MARK: - The kind of a run

/// The upgrade tab a Dissonant run goes without, as the app's Start names them.
export type Tab = 'attack' | 'defense' | 'utility' | 'weapons';
const tabNames: Record<Tab, string> = { attack: 'Attack', defense: 'Defense', utility: 'Utility', weapons: 'Ultimate Weapons' };

/// A tab from any of the ways it is said: the tool's ("Utility", "Ultimate Weapons"), Start's
/// ('utility', 'weapons'). Null for none said ("on", 'keep': a Dissonant run, its tab not known).
export function tabOf(said: string | null | undefined): Tab | null {
  const word = (said ?? '').trim().toLowerCase();
  if (word.startsWith('ultimate') || word === 'weapons') return 'weapons';
  return word === 'attack' || word === 'defense' || word === 'utility' ? word : null;
}
export const tabName = (tab: Tab) => tabNames[tab];

/// What a run is: a usual battle, a Dissonant run (and the tab it goes without, where known), or a
/// tournament (and its league). The figures of one kind are never set beside another's.
export interface Kind { kind: 'battle' | 'dissonant' | 'tournament'; tab?: Tab | null; league?: string | null }

export function kindOfBattle(battle: Pick<BattleSummary, 'tournament' | 'league' | 'dissonant'> | undefined): Kind {
  if (battle?.tournament) return { kind: 'tournament', league: battle.league ?? null };
  if (battle?.dissonant) return { kind: 'dissonant', tab: tabOf(battle.dissonant) };
  return { kind: 'battle' };
}

/// A run's kind: its last battle's (a run is started as one kind).
export const kindOf = (run: RunSummary): Kind => kindOfBattle(run.battles[run.battles.length - 1]);

/// Whether a kind is the one asked for. A Dissonant run asked for with no tab is any of them.
function sameKind(kind: Kind, asked: Kind): boolean {
  if (kind.kind !== asked.kind) return false;
  return asked.kind !== 'dissonant' || asked.tab == null || kind.tab === asked.tab;
}

/// Whether a run is of the kind asked for.
function isOf(run: RunSummary, asked: Kind): boolean {
  return sameKind(kindOf(run), asked);
}

/// A kind and its tier in a few words: "Tier 6"; "Dissonant Tier 6 without Utility" in full,
/// "Dissonant Tier 6" plainly, "Dissonant T6" where there is little room.
export function kindWords(kind: Kind, tier: number | null, how: 'full' | 'plain' | 'short' = 'full'): string {
  if (kind.kind === 'tournament') return kind.league ? `${kind.league} League` : 'Tournament';
  if (kind.kind !== 'dissonant') return tier != null ? `Tier ${tier}` : '';
  const on = tier != null ? (how === 'short' ? `T${tier}` : `Tier ${tier}`) : '';
  return ['Dissonant', on, how === 'full' && kind.tab ? `without ${tabName(kind.tab)}` : ''].filter(Boolean).join(' ');
}

/// How many of the newest a "usual" figure is of. Until 2026-12-17 it was the mean of every one ever
/// recorded: the Tier 7 farm had gone from some 2B coins an hour to 7B in a week, and at wave 2,700 the
/// usual was still 2.36B, where the last five battles' middle one was 4.09B. Every ordinary run stood well over it.
export const usualOf = 7;

/// The middle one of some figures (between the two in the middle, where they are even), or null with
/// none. The middle and not the mean: two like runs can differ two- or threefold by their perks.
export function median(values: number[]): number | null {
  if (values.length === 0) return null;
  const sorted = [...values].sort((a, b) => a - b), middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

/// `runs` is how many the figures are the middle of: none (and no figure) where every run was too
/// short to say. The best wave is of every run there is.
export interface Usual { runs: number; perHour: number | null; coins: number | null; cells: number | null; gems: number | null; length: number | null; bestWave: number; bestAt: number | null; lastAt: number }

/// What a run of one kind on a tier usually comes to: the middle one of the newest finished runs
/// (`usualOf`) with ten minutes of battle or more. Null where there is no run at all. `kind` is a
/// usual battle unless said. `except` is a run left out (the one being compared with the rest), and
/// `before` has only runs begun before that moment make the figures, so that a run of last week is
/// set beside those that went before it and not beside this week's.
export function usualOn(history: RunSummary[], tier: number | null, { kind = { kind: 'battle' }, except, before }: { kind?: Kind; except?: string; before?: number } = {}): Usual | null {
  if (tier == null || kind.kind === 'tournament') return null;
  // By the battle, not by the run's last one: a run is one sitting, and since the queue (2026-12-21) a sitting may
  // go from one tier or kind to another. (Until 2026-12-27 the whole run was its last battle's: a queue of Tier 1 to
  // wave 6,000 and then Tier 9 gave Tier 9 a best wave of 6,000, and its coins an hour were of both.)
  const ofIt = (battle: BattleSummary) => battle.tier === tier && !battle.tournament && sameKind(kindOfBattle(battle), kind);
  const runs = history.filter((run) => !run.live && run.id !== except && run.battles.some(ofIt));
  if (runs.length === 0) return null;
  let bestWave = 0, bestAt: number | null = null;
  for (const run of runs) for (const battle of run.battles.filter(ofIt)) if (battle.lastWave > bestWave) [bestWave, bestAt] = [battle.lastWave, run.started];
  // What is usual is of whole runs, and only of those that were on this tier and of this kind throughout.
  const long = runs.filter((run) => run.battles.every(ofIt) && longEnough(run) && (before == null || run.started < before));
  // A run cut short by hand is no usual one, unless there is no other: on 2026-12-19 two of Tier 7 were ended at waves 283
  // and 809, where it falls past 4,000, and counted here until 2026-12-21.
  const whole = long.filter((run) => !run.battles.every(endedByHand));
  const newest = (whole.length > 0 ? whole : long).sort((a, b) => b.started - a.started).slice(0, usualOf);
  const middle = (of: (run: RunSummary) => number | null) => median(newest.map(of).filter((value): value is number => value != null));
  return {
    runs: newest.length,
    perHour: middle(perHourOf), coins: middle(coinsOf), cells: middle(cellsOf), gems: middle(gemsOf), length: middle(lengthOf),
    bestWave, bestAt,
    lastAt: runs.reduce((latest, run) => Math.max(latest, run.started), 0),
  };
}

// MARK: - A battle beside others at the same wave

/// Coins an hour a battle had earned by `wave`: the game's own Coins Earned over its own Real Time
/// there, from the battle's course, between the two passes around the wave. Null where the course
/// does not reach the wave, or begins after it (a capture that took the battle over later).
export function perHourAt(battle: Pick<BattleSummary, 'course'>, wave: number): number | null {
  const course = battle.course ?? [];
  if (course.length === 0 || wave < course[0][0] || wave > course[course.length - 1][0]) return null;
  const after = course.findIndex(([at]) => at >= wave);
  const [toWave, toCoins, toSeconds] = course[after];
  const [fromWave, fromCoins, fromSeconds] = course[Math.max(0, after - 1)];
  const part = toWave === fromWave ? 1 : (wave - fromWave) / (toWave - fromWave);
  const seconds = fromSeconds + (toSeconds - fromSeconds) * part;
  return seconds > 0 ? (fromCoins + (toCoins - fromCoins) * part) / (seconds / 3600) : null;
}

/// The seconds a battle had run by `wave`, off its course as `perHourAt` reads it.
function secondsAt(battle: Pick<BattleSummary, 'course'>, wave: number): number | null {
  const course = battle.course ?? [];
  if (course.length === 0 || wave < course[0][0] || wave > course[course.length - 1][0]) return null;
  const after = course.findIndex(([at]) => at >= wave);
  const [toWave, , toSeconds] = course[after];
  const [fromWave, , fromSeconds] = course[Math.max(0, after - 1)];
  return fromSeconds + (toSeconds - fromSeconds) * (toWave === fromWave ? 1 : (wave - fromWave) / (toWave - fromWave));
}

// (Whether a battle fell to an enemy is ends.ts's to say.)
export { killed };

/// How many battles there must be to go by before a battle's end is guessed at.
export const endsByLeast = 3;

/// How much longer a battle like this one goes on from `wave`, and the wave it ends at: the middle ones of the
/// newest (`usualOf`) of its tier, kind and cards that were at the wave and fell to an enemy after it. By
/// the wave and not by the time run, so a battle taken over part-way or paused a while is told all the
/// same. Null with under three to go by: past the wave most of them fell at, nothing is guessed.
export function usualEnd(history: RunSummary[], { tier, kind, cardPreset, wave }: {
  tier: number | null | undefined; kind: Kind; cardPreset: string | null | undefined; wave: number | null | undefined;
}): { battles: number; leftMs: number; wave: number } | null {
  if (tier == null || wave == null || !cardPreset || kind.kind === 'tournament') return null;
  const ended = history.flatMap((run) => (run.live ? run.battles.slice(0, -1) : run.battles))
    .filter((battle) => battle.tier === tier && battle.cardPreset === cardPreset && sameKind(kindOfBattle(battle), kind) && killed(battle))
    .sort((a, b) => b.began - a.began)
    .flatMap((battle) => {
      const whole = gameLength(battle.realTime), by = secondsAt(battle, wave);
      return whole != null && by != null ? [{ leftMs: Math.max(0, whole - by * 1000), wave: battle.endedAt! }] : [];
    })
    .slice(0, usualOf);
  return ended.length < endsByLeast ? null : { battles: ended.length, leftMs: median(ended.map((each) => each.leftMs))!, wave: Math.round(median(ended.map((each) => each.wave))!) };
}

export interface UsualAt { battles: number; perHour: number }

/// What the battles of one tier, kind and card preset had come to, in coins an hour, by `wave`:
/// the middle one of the newest (`usualOf`) that reached it. The battle in hand (the last of the run
/// being captured) is left out; the earlier battles of its run count. Null where none has been at
/// the wave, or the cards in use are not known.
export function usualAt(history: RunSummary[], { tier, kind, cardPreset, wave }: {
  tier: number | null | undefined; kind: Kind; cardPreset: string | null | undefined; wave: number | null | undefined;
}): UsualAt | null {
  if (tier == null || wave == null || !cardPreset) return null;
  const rates = history.flatMap((run) => (run.live ? run.battles.slice(0, -1) : run.battles))
    .filter((battle) => battle.tier === tier && battle.cardPreset === cardPreset && sameKind(kindOfBattle(battle), kind))
    .sort((a, b) => b.began - a.began)
    .map((battle) => perHourAt(battle, wave))
    .filter((rate): rate is number => rate != null)
    .slice(0, usualOf);
  return rates.length === 0 ? null : { battles: rates.length, perHour: median(rates)! };
}

export interface Difference { text: string; tone: 'good' | 'warn' | 'idle'; percent: number }

/// A figure beside what is usual: "▲ 8%", "▼ 12%", or "≈" within two in the hundred. Null where
/// there is nothing to compare with.
/// (`alike` is for two figures known to be of the same thing, however far apart: the game's own
/// figure for a battle beside the game's own for others at the same wave.)
export function differenceOf(value: number | null | undefined, usual: number | null | undefined, alike = false): Difference | null {
  if (value == null || usual == null || !Number.isFinite(value) || !(usual > 0)) return null;
  // A figure out of all proportion to the usual is not the same kind of thing (a capture that took
  // over a battle part-way counts only what it has seen earned): nothing is said of it.
  if (!alike && (value < usual / 10 || value > usual * 10)) return null;
  const percent = Math.round(((value - usual) / usual) * 100);
  if (Math.abs(percent) <= 2) return { text: '≈', tone: 'idle', percent };
  const shown = `${Math.abs(percent)}%`;
  return percent > 0 ? { text: `▲ ${shown}`, tone: 'good', percent } : { text: `▼ ${shown}`, tone: 'warn', percent };
}

/// What a tier's battles come to, from those recorded here. `battles` is how many the middle ones are of: the newest
/// (`usualOf`) that fell to an enemy. `fell` is what each of those fell to, the commonest first. `byHand` is how many
/// the player ended since the first of them, which say nothing of how far the tower gets.
export interface TierFigures {
  tier: number; battles: number; wave: number; perHour: number | null; cellsPerHour: number | null; lastAt: number;
  fell: Array<{ by: string; times: number; wave: number }>; byHand: number;
}

/// The farm's tiers side by side, the lowest first. Of usual battles alone, ten minutes long or more. From what was
/// recorded and not from TheTowerSDK's ranking of tiers: on 2026-12-21 that put Tier 15 first at 21.7B coins an hour, where
/// a battle there had made 0.26B.
export function tierFigures(history: RunSummary[]): TierFigures[] {
  const battles = history.flatMap((run) => (run.live ? run.battles.slice(0, -1) : run.battles)).filter((battle) => kindOfBattle(battle).kind === 'battle');
  const lengthOf = (battle: BattleSummary) => gameLength(battle.realTime) ?? Math.max(0, battle.lastAt - battle.began);
  return [...new Set(battles.map((battle) => battle.tier))].sort((a, b) => a - b).flatMap((tier): TierFigures[] => {
    const here = battles.filter((battle) => battle.tier === tier);
    const newest = here.filter((battle) => killed(battle) && lengthOf(battle) >= shortRunMs).sort((a, b) => b.began - a.began).slice(0, usualOf);
    if (newest.length === 0) return [];
    const hourly = (of: (battle: BattleSummary) => number | null | undefined) => median(newest.flatMap((battle) => { const value = of(battle); return value == null ? [] : [value / (lengthOf(battle) / hourMs)]; }));
    const by = new Map<string, number[]>();
    for (const battle of newest) by.set(battle.endedBy!, [...(by.get(battle.endedBy!) ?? []), battle.endedAt!]);
    const since = newest[newest.length - 1].began;
    return [{
      tier, battles: newest.length, wave: Math.round(median(newest.map((battle) => battle.endedAt!))!),
      perHour: hourly((battle) => battle.coinsValue), cellsPerHour: hourly((battle) => battle.cellsValue),
      lastAt: newest[0].lastAt,
      fell: [...by].map(([name, waves]) => ({ by: name, times: waves.length, wave: Math.round(median(waves)!) })).sort((a, b) => b.times - a.times || b.wave - a.wave),
      byHand: here.filter((battle) => endedByHand(battle) && battle.began >= since).length,
    }];
  });
}

/// The tier that made most an hour, of those with battles enough to go by, and one with too few that made more.
/// Null with fewer than two tiers: there is nothing to choose between.
export function bestTier(tiers: TierFigures[], of: 'perHour' | 'cellsPerHour'): { best: TierFigures | null; hint: TierFigures | null } | null {
  const known = tiers.filter((each) => each[of] != null);
  if (known.length < 2) return null;
  const most = (some: TierFigures[]) => some.reduce<TierFigures | null>((top, each) => (top == null || each[of]! > top[of]! ? each : top), null);
  const best = most(known.filter((each) => each.battles >= endsByLeast)), hint = most(known.filter((each) => each.battles < endsByLeast));
  return { best, hint: hint && (best == null || hint[of]! > best[of]!) ? hint : null };
}

/// The tiers the history has runs on, the lowest first.
export function tiersIn(history: RunSummary[]): number[] {
  return [...new Set(history.map(tierOf).filter((tier): tier is number => tier != null))].sort((a, b) => a - b);
}

// MARK: - Tournaments

/// The leagues, the lowest first (the game's LeagueID order: the tool's `tournamentLeagues`).
export const leagues = ['Copper', 'Silver', 'Gold', 'Platinum', 'Champion', 'Legend', 'Mythic'];
const leagueRank = (league: string | null | undefined) => (league ? leagues.findIndex((each) => each.toLowerCase() === league.toLowerCase()) : -1);

export interface TournamentBest {
  /// The highest league reached.
  league: string | null;
  /// The best (lowest) rank in the league now played in, or in the highest with a rank known.
  rank: { rank: number; league: string | null } | null;
  /// The highest wave reached in a tournament, and the league it was in.
  wave: { wave: number; league: string | null } | null;
  /// How many tournaments are known of, and when the last recorded one was played.
  entered: number;
  lastAt: number | null;
}

/// The wave a battle got to: where it ended, or the last wave read.
export const reached = (battle: BattleSummary) => Math.max(battle.endedAt ?? 0, battle.lastWave);

/// The best of the tournaments known: those the game's export lists (`standing.results`) and those
/// recorded here. One in both (the same league and wave) is counted once. Null where none is known.
export function tournamentBest(history: RunSummary[], standing?: TournamentStanding | null): TournamentBest | null {
  const recorded = history.flatMap((run) => run.battles).filter((battle) => battle.tournament);
  const entries: Array<{ league: string | null; wave: number; rank: number | null }> = (standing?.results ?? []).map((result) => ({ league: result.league ?? null, wave: result.wave, rank: result.rank > 0 ? result.rank : null }));
  for (const battle of recorded) {
    const wave = reached(battle), league = battle.league ?? null;
    const same = entries.find((entry) => entry.wave === wave && (entry.league == null || league == null || leagueRank(entry.league) === leagueRank(league)));
    if (same) { same.rank ??= battle.rank ?? null; same.league ??= league; }
    else entries.push({ league, wave, rank: battle.rank ?? null });
  }
  const named = [standing?.highestLeague, standing?.league, ...entries.map((entry) => entry.league)].filter((league): league is string => leagueRank(league) >= 0);
  if (entries.length === 0 && named.length === 0) return null;
  const league = named.reduce<string | null>((best, each) => (leagueRank(each) > leagueRank(best) ? each : best), null);
  // Ranks are of a league: the best is looked for in the one played in now, then down from the highest.
  const ranked = entries.filter((entry): entry is { league: string | null; wave: number; rank: number } => entry.rank != null);
  const inOrder = [standing?.league ?? null, ...[...leagues].reverse(), null];
  const where = inOrder.find((each) => ranked.some((entry) => leagueRank(entry.league) === leagueRank(each)));
  const rank = where === undefined ? null : ranked.filter((entry) => leagueRank(entry.league) === leagueRank(where)).reduce((best, entry) => (entry.rank < best.rank ? entry : best));
  const wave = entries.length === 0 ? null : entries.reduce((best, entry) => (entry.wave > best.wave ? entry : best));
  return {
    league,
    rank: rank ? { rank: rank.rank, league: rank.league } : null,
    wave: wave && wave.wave > 0 ? { wave: wave.wave, league: wave.league } : null,
    entered: entries.length,
    lastAt: recorded.length === 0 ? null : recorded.reduce((latest, battle) => Math.max(latest, battle.began), 0),
  };
}

/// What a run has come to, in a line: its tier, its best wave and its coins.
export function runFacts(run: RunSummary): string {
  const tier = tierOf(run), coins = coinsOf(run), best = bestWaveOf(run);
  return [
    kindWords(kindOf(run), tier) || null,
    best > 0 ? `${run.battles.length > 1 ? 'best wave' : 'wave'} ${count(best)}` : null,
    coins != null ? `${figure(coins)} coins` : null,
  ].filter(Boolean).join(' · ');
}
