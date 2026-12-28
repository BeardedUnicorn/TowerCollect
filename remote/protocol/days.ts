// The runs by the day: what was earned on each day, and how much of it a capture was recording.
// One arithmetic for the agent's totals (today, yesterday, seven days: the Totals card and the
// phone's widget) and the Mac app's All time view, so the two say the same.
//
// What a battle earned is set on the days it was earned on, not on the day it ended: a battle
// that runs eight hours past midnight left one day empty and the next doubled. A battle's course
// (`BattleSummary.course`: the coins, and since 2026-12-14 the cells, the game's Battle Report
// gave at every fiftieth wave, with the seconds the battle had run by the game's own clock) says
// how much it had earned by when. It is laid on the wall clock from the battle's start, and what
// was earned between two moments is read off it. A battle with no course is taken to have earned
// evenly from its start to its end. Gems are few and whole, and are not split: a battle's are the
// day's it was last seen in.
//
// Days are this machine's own (midnight to midnight by its clock), a day at a time by the
// calendar: one on which the clocks change is 23 or 25 hours long.

import type { BattleSummary, RunSummary } from './protocol.ts';

/// Midnight, by this machine's clock, of the day `at` is in.
export function localMidnight(at: number): number {
  const day = new Date(at);
  day.setHours(0, 0, 0, 0);
  return day.getTime();
}

/// The midnight after the one given (the next day's start, whatever the day's length).
export function nextMidnight(dayStart: number): number {
  const day = new Date(dayStart);
  return new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1).getTime();
}

/// A length as the game writes it ("2h 15m 53s", "41m 0s", "1d 2h"), in milliseconds; null where it is none.
export function gameLength(text: string | null | undefined): number | null {
  const found = /^(?:(\d+)d\s*)?(?:(\d+)h\s*)?(?:(\d+)m\s*)?(?:(\d+)s)?$/.exec((text ?? '').trim());
  if (!found || found[0] === '') return null;
  const [days, hours, minutes, seconds] = found.slice(1).map((part) => Number(part ?? 0));
  return (((days * 24 + hours) * 60 + minutes) * 60 + seconds) * 1000;
}

/// When a run's folder was started, by its name ("2026-12-13T20-04-37", this machine's time);
/// null for a name that is not a time.
export function folderTime(name: string): number | null {
  const found = /^(\d{4})-(\d{2})-(\d{2})T(\d{2})-(\d{2})-(\d{2})/.exec(name);
  if (!found) return null;
  const [year, month, day, hour, minute, second] = found.slice(1).map(Number);
  const at = new Date(year, month - 1, day, hour, minute, second).getTime();
  return Number.isFinite(at) ? at : null;
}

/// An amount as it grew: moments in order, each with what had been earned by it.
type Growth = Array<[at: number, amount: number]>;

/// What had been earned by `at`: nothing before the first moment, all of it after the last, and
/// between two moments in proportion to the time.
function by(growth: Growth, at: number): number {
  if (growth.length === 0 || at <= growth[0][0]) return 0;
  const last = growth[growth.length - 1];
  if (at >= last[0]) return last[1];
  const after = growth.findIndex(([moment]) => moment > at);
  const [fromAt, from] = growth[after - 1], [toAt, to] = growth[after];
  return toAt === fromAt ? to : from + (to - from) * ((at - fromAt) / (toAt - fromAt));
}

const amount = (value: unknown) => (typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 0);

/// How a battle stands where the history is behind it: the battle in hand goes on until `end`,
/// and has earned what the capture's status says where that is more.
export interface Standing { end?: number; coins?: number | null; cells?: number | null }

/// A battle as it earned: when it began and ended on the wall clock, its coins and cells as they
/// grew, and the gems it gained in all. `cellsSpread` says the cells were set evenly over the
/// battle, for want of a course that has them.
export interface Earned {
  began: number;
  end: number;
  coins: Growth;
  cells: Growth;
  gems: number;
  cellsSpread: boolean;
}

/// The longest a battle is taken to have run by the game's word: a length beyond it was misread.
const longestBattleMs = 7 * 24 * 3_600_000;

export function earnedBy(battle: BattleSummary, standing: Standing = {}): Earned {
  const end = Math.max(battle.lastAt, standing.end ?? 0);
  const coins = Math.max(amount(battle.coinsValue), amount(standing.coins));
  const cells = Math.max(amount(battle.cellsValue), amount(standing.cells));
  // The battle's start on the wall clock: its end less how long the game says it ran (Battle
  // Report: Real Time), which is from its first wave though a capture took it over later. Where
  // the game's clock was not read, it is when the capture first saw it.
  const ran = gameLength(battle.realTime);
  const began = ran != null && ran > 0 && ran <= longestBattleMs ? Math.min(battle.began, end - ran) : Math.min(battle.began, end);
  const course = (battle.course ?? []).filter((point) => point.length >= 3 && point.slice(0, 3).every((figure) => Number.isFinite(figure)));
  // Each point of the course at its moment: so many seconds of the game's clock from the start.
  // (Not past the end: the clock stands while the game is paused, and a moment cannot be later
  // than the battle was seen to be.)
  //
  // It stands while the Mac sleeps too: over a sleep of 17,793 seconds on 2026-12-22 (05:51 to 10:48) the game's
  // Real Time went from 17,033.27 to 17,033.67. A point after such a stretch is that much later by the wall clock.
  // The stretches with nothing recorded (`gaps`) are of two kinds, the Mac asleep and the tool stopped, and through
  // the second the game went on: which is which is told by the clock itself, for a battle is as much longer on the
  // wall than by the game as its clock stood. (Counted straight on until 2026-12-27: a battle from 22:00 with the
  // Mac asleep from 23:00 to 07:00 had the coins of its last hours laid on the hours after 23:00, and on two days.)
  const stood: Array<[number, number]> = [];
  if (ran != null && ran > 0 && ran <= longestBattleMs) {
    let slack = end - began - ran;
    for (const [from, to] of [...(battle.gaps ?? [])].filter(([from, to]) => to > from && from >= began && to <= end).sort((a, b) => a[0] - b[0])) {
      // (A minute's leave: the clock is read some seconds before the end, and each gap is counted from the last row.)
      if (to - from > slack + 60_000) continue;
      stood.push([from, to]);
      slack -= to - from;
    }
  }
  const moment = (seconds: number) => {
    let at = began + seconds * 1000;
    for (const [from, to] of stood) if (at >= from) at += to - from;
    return Math.min(end, Math.max(began, at));
  };
  const grown = (figure: (point: ReadonlyArray<number | undefined>) => number | undefined, final: number): Growth | null => {
    const points = course.map((point) => [moment(point[2]), figure(point)] as const)
      .filter((point): point is readonly [number, number] => typeof point[1] === 'number' && Number.isFinite(point[1]));
    if (points.length === 0) return null;
    const growth: Growth = [[began, 0]];
    for (const [at, value] of points) {
      const before = growth[growth.length - 1];
      // (An amount only grows, and time only goes on: a point that says otherwise is passed over.)
      if (at >= before[0] && value >= before[1]) growth.push([at, value]);
    }
    const before = growth[growth.length - 1];
    if (final > before[1] || end > before[0]) growth.push([Math.max(end, before[0]), Math.max(final, before[1])]);
    return level(growth);
  };
  // Nothing is earned while the clock stands: across each such stretch the amount is level, at what it had come to
  // by the game's own time. (Left as a straight line from the point before the sleep to the one after, the sleep's
  // hours had a share of what the waking hours earned.)
  const level = (growth: Growth): Growth => {
    if (stood.length === 0 || growth.length === 0) return growth;
    const stoodBefore = (at: number) => stood.reduce((sum, [from, to]) => sum + (at >= to ? to - from : 0), 0);
    const pressed: Growth = growth.map(([at, value]) => [at - stoodBefore(at), value]);
    const knots = stood.flatMap(([from, to]): Growth => {
      const value = by(pressed, from - stoodBefore(from));
      return [[from, value], [to, value]];
    });
    return [...growth, ...knots].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  };
  const evenly = (final: number): Growth => (final > 0 ? level([[began, 0], [end, final]]) : []);
  const cellsGrown = cells > 0 ? grown((point) => point[3], cells) : null;
  return {
    began, end,
    coins: grown((point) => point[1], coins) ?? evenly(coins),
    cells: cellsGrown ?? evenly(cells),
    gems: amount(battle.gems),
    cellsSpread: cells > 0 && cellsGrown === null,
  };
}

/// What a battle earned between two moments (`to` not included). Its gems are whole, and the
/// stretch's when the battle's end is in it.
export function earnedBetween(earned: Earned, from: number, to: number): { coins: number; cells: number; gems: number } {
  const part = (growth: Growth) => Math.max(0, by(growth, to) - by(growth, from));
  return { coins: part(earned.coins), cells: part(earned.cells), gems: earned.end >= from && earned.end < to ? earned.gems : 0 };
}

/// The stretches of a battle a capture was recording: from when it first saw the battle to when it
/// last did, less the stretches with nothing recorded (`gaps`: the Mac asleep, the tool stopped).
export function recordedStretches(battle: BattleSummary, end = battle.lastAt): Array<[number, number]> {
  const last = Math.max(battle.lastAt, end);
  const gaps = [...(battle.gaps ?? [])].filter(([from, to]) => to > from).sort((a, b) => a[0] - b[0]);
  const stretches: Array<[number, number]> = [];
  let at = battle.began;
  for (const [from, to] of gaps) {
    if (from > at) stretches.push([at, Math.min(from, last)]);
    at = Math.max(at, to);
  }
  if (last > at) stretches.push([at, last]);
  return stretches.filter(([from, to]) => to > from);
}

/// One day of the runs.
export interface Day {
  /// The day's first moment and the next day's.
  start: number;
  end: number;
  /// What was earned in it.
  coins: number;
  cells: number;
  gems: number;
  /// How long a capture was recording in it, and when: each stretch its start and its end.
  recordedMs: number;
  stretches: Array<[number, number]>;
  /// The run each stretch is of, by its id, in the stretches' order.
  stretchRuns: string[];
  /// How long battles were going on in it, by when each began and ended: what the coins of the
  /// day are set against for a rate (a battle goes on while the tool is stopped).
  battleMs: number;
  /// When a recording was started again in it: a run's folders after its first.
  restarts: number[];
  /// The battles seen to end in it.
  ended: number;
}

/// What `daysOf` is told of the battle in hand: the run that is live, and how it stands now.
export interface Live { coinsEarned?: number | null; cellsEarned?: number | null }

/// Each battle of the runs as it earned, with the battle in hand going on until `now`.
function everyBattle(runs: RunSummary[], live: Live | null, now: number): Array<{ battle: BattleSummary; earned: Earned; going: boolean; run: string }> {
  return runs.flatMap((run) => {
    const battles = run.battles ?? [];
    return battles.map((battle, index) => {
      const going = live !== null && run.live && index === battles.length - 1 && battle.endedAt == null;
      return { battle, going, run: run.id, earned: earnedBy(battle, going ? { end: now, coins: live.coinsEarned, cells: live.cellsEarned } : {}) };
    });
  });
}

/// The runs by the day, from the day the first battle began to today, every day between there
/// whether or not anything was recorded in it. `live` is how the battle in hand stands (null with
/// no capture running): it goes on until `now`. `cellsSpread` counts the battles whose cells
/// were set evenly over them, for want of a course that has them.
export function daysOf(runs: RunSummary[], live: Live | null, now: number): { days: Day[]; cellsSpread: number; battles: number } {
  const battles = everyBattle(runs, live, now);
  if (battles.length === 0) return { days: [], cellsSpread: 0, battles: 0 };
  const first = battles.reduce((least, { earned, battle }) => Math.min(least, earned.began, battle.began), Infinity);
  const days: Day[] = [];
  for (let start = localMidnight(Math.min(first, now)); start <= now; start = nextMidnight(start)) {
    days.push({ start, end: nextMidnight(start), coins: 0, cells: 0, gems: 0, recordedMs: 0, stretches: [], stretchRuns: [], battleMs: 0, restarts: [], ended: 0 });
  }
  // The days a stretch of time touches, by their place in the list.
  const touching = (from: number, to: number): Day[] => days.filter((day) => day.end > from && day.start < to);
  const dayAt = (at: number) => days.find((day) => at >= day.start && at < day.end);
  // (Each stretch with its run, until the day's are put in order.)
  const of = new Map<Day, Array<{ stretch: [number, number]; run: string }>>();
  for (const { battle, earned, going, run } of battles) {
    for (const day of touching(earned.began, earned.end + 1)) {
      const part = earnedBetween(earned, day.start, day.end);
      day.coins += part.coins;
      day.cells += part.cells;
      day.gems += part.gems;
      day.battleMs += Math.max(0, Math.min(earned.end, day.end) - Math.max(earned.began, day.start));
    }
    for (const [from, to] of recordedStretches(battle, going ? now : battle.lastAt)) {
      for (const day of touching(from, to)) {
        const stretch: [number, number] = [Math.max(from, day.start), Math.min(to, day.end)];
        day.recordedMs += stretch[1] - stretch[0];
        of.set(day, [...(of.get(day) ?? []), { stretch, run }]);
      }
    }
    if (battle.endedAt != null) {
      const day = dayAt(battle.lastAt);
      if (day) day.ended += 1;
    }
  }
  for (const run of runs) {
    for (const name of (run.folders ?? []).slice(1)) {
      const at = folderTime(name);
      const day = at === null ? undefined : dayAt(at);
      if (day && at !== null) day.restarts.push(at);
    }
  }
  for (const day of days) {
    const inOrder = (of.get(day) ?? []).sort((a, b) => a.stretch[0] - b.stretch[0]);
    day.stretches = inOrder.map((each) => each.stretch);
    day.stretchRuns = inOrder.map((each) => each.run);
    day.restarts.sort((a, b) => a - b);
  }
  return { days, cellsSpread: battles.filter(({ earned }) => earned.cellsSpread).length, battles: battles.length };
}

/// What the runs earned between two moments (`to` not included), the battle in hand going on until `now`.
export function earnedIn(runs: RunSummary[], live: Live | null, now: number, from: number, to: number): { coins: number; cells: number; gems: number } {
  const total = { coins: 0, cells: 0, gems: 0 };
  for (const { earned } of everyBattle(runs, live, now)) {
    if (earned.end < from || earned.began >= to) continue;
    const part = earnedBetween(earned, from, to);
    total.coins += part.coins;
    total.cells += part.cells;
    total.gems += part.gems;
  }
  return total;
}
