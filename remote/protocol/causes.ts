// Why a battle earned more an hour at one wave than at another, or its health stood higher: one battle's
// running totals, the perks it took and its upgrades' levels, as `causes.ts` (at the root) reads them from
// the run's own files, and the difference between two stretches of its waves split among them. The Mac
// app's Performance asks for one battle at a time (macLink.ts); nothing of it goes to the phones.
//
// A figure is a product (enemies an hour × what each was worth × ...), so each cause is a factor, and its
// part of the difference is its share of the ratio's logarithm: difference × ln(factor) / ln(after ÷ before).
// The parts then add up to the difference whatever order they are taken in, and what is left over is
// said as such. (On the battle of 2026-12-20 19:23, from 8B to 17B coins an hour at wave 3,312: the coin
// trade-off's ×1.93 is all of it but one part in a hundred.)

/// What the graphs are of, as Performance names them.
export type CauseMeasure = 'coins' | 'cells' | 'total' | 'current' | 'margin';
/// Which reading of the current health: the least in the stretch, or the last. (The margin is of the least.)
export type CauseCurrent = 'lowest' | 'last';

/// One pass through STATS: the battle's running totals as they stood at the wave.
export interface CausePoint {
  wave: number;
  /// Seconds run, by the game's Real Time; and its Game Time, which its speed multiplies.
  seconds: number;
  game: number | null;
  coins: number | null;
  cells: number | null;
  enemies: number | null;
  /// Vampires, Rays and Scatters: what drops cells.
  elites: number | null;
  /// How many of them the tier's own spawn chances come to by the wave (TheTowerSDK); null where it has none.
  elitesDue: number | null;
  /// Enemies killed while Golden Tower, Spotlight and Death Wave were on.
  under: { goldenTower: number | null; spotlight: number | null; deathWave: number | null };
  /// The coins STATS credits to Golden Tower and to Spotlight. (The same coin is credited to both where both
  /// were on: they are never added up.)
  credited: { goldenTower: number | null; spotlight: number | null };
  /// Damage the tower took, and Recovery Packages picked up.
  taken: number | null;
  packages: number | null;
}

/// What is asked of `causes.ts`: a battle by its run's folders and its time, never by a path.
export interface CausesAsked {
  run: string;
  battle: number;
  folders: string[];
  /// The battle's first row and its last, and what may be read as its own: from the battle before to the next.
  began: number;
  lastAt: number;
  from: number;
  to: number;
  lastWave: number;
  tier: number;
  tournament?: boolean;
  league?: string;
}

export interface CauseHealth { wave: number; total: number; last: number; lowest: number }

/// A perk as it was taken.
export interface CausePerk {
  /// Its number in the game's catalog, and its name with what it is worth here.
  perk: number;
  name: string;
  wave: number;
  /// What this one pick multiplied: 1.93 for the coins, 0.3 for the maximum health.
  on: { coins?: number; total?: number };
  /// The factor is worked out from the battle's own figures, and not the game's rule for the perk.
  about?: true;
  /// The graphs it acts on, whether or not by a factor that is known.
  acts: CauseMeasure[];
}

/// An upgrade whose worth is known at each level: its level and that worth, by the wave.
export interface CauseUpgrade { name: string; at: Array<[wave: number, level: number, worth: number]> }

/// One battle, as the agent answers for it.
export interface Causes {
  run: string;
  battle: number;
  /// When it was read (milliseconds): a battle in hand goes on.
  at: number;
  points: CausePoint[];
  health: CauseHealth[];
  /// Null where no export of the battle said which perks it had: an unknown perk is then in what is left over.
  perks: CausePerk[] | null;
  worth: { coins?: CauseUpgrade; total?: CauseUpgrade; margin?: CauseUpgrade };
  /// Death Wave's bonus to the maximum health, as the Health card's pop-up said it.
  deathWave: Array<[wave: number, times: number]>;
  /// Every in-run level that was other than at the export before: the first of these has them all.
  levels: Array<{ wave: number; set: Record<string, number> }>;
  /// What else happened, in a few words.
  happened: Array<{ wave: number; said: string }>;
}

// MARK: - The stretches

/// A stretch of a battle's course shorter than this is put to the next (three waves' coins say nothing of an
/// hour), and one longer is no figure of "that wave": a battle taken over at wave 2,700 has all it
/// earned till then in its first pass.
export const shortestStretch = 20, longestStretch = 200;

/// One stretch of waves with its figure on a graph.
export interface Step { from: number; to: number; value: number }

/// A stretch from one pass (or none: the battle's start) to a later one.
interface Passed extends Step { a: CausePoint | null; b: CausePoint }

const amountOf = (point: CausePoint | null, what: 'coins' | 'cells' | 'enemies' | 'elites' | 'game' | 'seconds' | 'elitesDue') => (point ? point[what] : 0);

function passed(causes: Causes, what: 'coins' | 'cells'): Passed[] {
  const found: Passed[] = [];
  let a: CausePoint | null = null;
  for (const b of causes.points) {
    const value = b[what];
    if (value == null || b.wave - (a?.wave ?? 0) < shortestStretch || b.seconds <= (a?.seconds ?? 0)) continue;
    const before = amountOf(a, what)!;
    if (b.wave - (a?.wave ?? 0) <= longestStretch && value >= before) found.push({ from: a?.wave ?? 0, to: b.wave, value: (value - before) / ((b.seconds - (a?.seconds ?? 0)) / 3600), a, b });
    a = b;
  }
  return found;
}

const healthAs = (point: CauseHealth, measure: CauseMeasure, current: CauseCurrent) => (measure === 'total' ? point.total : measure === 'margin' ? point.lowest / point.total : current === 'last' ? point.last : point.lowest);

const ofHealth = (measure: CauseMeasure): measure is 'total' | 'current' | 'margin' => measure !== 'coins' && measure !== 'cells';

/// A graph's stretches, the first wave's first.
export function stepsOf(causes: Causes, measure: CauseMeasure, current: CauseCurrent = 'lowest'): Step[] {
  if (!ofHealth(measure)) return passed(causes, measure);
  return causes.health.filter((point) => point.total > 0).map((point, index, all) => ({ from: Math.max(index > 0 ? all[index - 1].wave : 0, point.wave - longestStretch), to: point.wave, value: healthAs(point, measure, current) }));
}

/// The stretch whose point is nearest a wave: a graph has each stretch's figure at its last wave.
export function stepAt(steps: Step[], wave: number): number {
  let found = -1;
  steps.forEach((step, index) => { if (found < 0 || Math.abs(step.to - wave) < Math.abs(steps[found].to - wave)) found = index; });
  return found;
}

// MARK: - The split

export interface Part {
  id: string;
  name: string;
  /// What is said beside the name: the waves it was taken at, the levels.
  said?: string;
  factor: number;
  /// Its part of the difference, in the graph's own figure.
  amount: number;
  about?: boolean;
  /// What no cause here accounts for.
  left?: boolean;
}

export interface Split {
  from: Step;
  to: Step;
  /// Every part, the largest first and what is left over last. Empty where a figure is nought: no ratio is
  /// to be split then.
  parts: Part[];
  /// The difference is no more than one stretch usually differs from the next by, with nothing changed.
  small: boolean;
}

/// A run of stretches taken together: the first and the last of them.
type Span = [first: number, last: number];

/// So near to nothing that it is the arithmetic's own error.
const same = (factor: number) => Math.abs(factor - 1) < 1e-9;
const mean = (values: number[]) => values.reduce((sum, value) => sum + value, 0) / values.length;
const middle = (values: number[]) => Math.exp(mean(values.map(Math.log)));

/// What the picks of one perk came to at a wave, one on top of the other.
const worthOf = (picks: CausePerk[], on: 'coins' | 'total', wave: number) => picks.reduce((times, pick) => (pick.wave <= wave ? times * (pick.on[on] ?? 1) : times), 1);

/// A figure that grows from reading to reading, at a wave between two of them. (The levels are the export's,
/// which the game writes every five minutes, some fifty waves apart: Health rises tens of levels meanwhile.)
function between(at: Array<[number, number]>, wave: number): number | null {
  if (at.length === 0) return null;
  const after = at.findIndex(([each]) => each >= wave);
  if (after === 0) return at[0][1];
  if (after < 0) return at[at.length - 1][1];
  const [[fromWave, from], [toWave, to]] = [at[after - 1], at[after]];
  return from + ((to - from) * (wave - fromWave)) / (toWave - fromWave);
}

const grouped = (value: number) => Math.round(value).toLocaleString('en-US');
/// "taken at wave 3,312", "taken at waves 1,200 and 1,276", "taken twice at wave 729".
function listed(waves: number[]): string {
  const at = [...new Set(waves)].map(grouped), often = waves.length === 2 ? 'twice' : `${waves.length} times`;
  if (at.length === 1) return `taken ${waves.length > 1 ? `${often} ` : ''}at wave ${at[0]}`;
  if (at.length > 3 || at.length < waves.length) return `taken ${often}, waves ${at[0]} to ${at[at.length - 1]}`;
  return `taken at waves ${at.slice(0, -1).join(', ')} and ${at[at.length - 1]}`;
}

interface Factor { id: string; name: string; said?: string; factor: number; about?: boolean }

/// The perks that multiply a figure, each kind of them one factor. `waves` are those each side is taken at.
function perkFactors(causes: Causes, on: 'coins' | 'total', before: number[], after: number[]): Factor[] {
  const kinds = new Map<number, CausePerk[]>();
  for (const pick of causes.perks ?? []) if (pick.on[on] != null && pick.on[on] !== 1) kinds.set(pick.perk, [...(kinds.get(pick.perk) ?? []), pick]);
  const over = (picks: CausePerk[], waves: number[]) => (on === 'coins' ? mean : middle)(waves.map((wave) => worthOf(picks, on, wave)));
  const [least, most] = [Math.min(...before, ...after), Math.max(...before, ...after)];
  return [...kinds].flatMap(([perk, picks]): Factor[] => {
    const factor = over(picks, after) / over(picks, before);
    if (same(factor)) return [];
    const its = picks.filter((pick) => pick.wave >= least && pick.wave <= most);
    return [{ id: `perk/${perk}`, name: picks[0].name, said: listed(its.map((pick) => pick.wave)), factor, ...(picks.some((pick) => pick.about) ? { about: true } : {}) }];
  });
}

function levelFactor(upgrade: CauseUpgrade | undefined, before: number[], after: number[]): Factor[] {
  if (!upgrade || upgrade.at.length === 0) return [];
  const [levels, worths] = [upgrade.at.map(([wave, level]): [number, number] => [wave, level]), upgrade.at.map(([wave, , worth]): [number, number] => [wave, worth])];
  const factor = middle(after.map((wave) => between(worths, wave)!)) / middle(before.map((wave) => between(worths, wave)!));
  if (!Number.isFinite(factor) || same(factor)) return [];
  const level = (waves: number[]) => grouped(between(levels, waves[waves.length - 1])!);
  return [{ id: `level/${upgrade.name}`, name: `${upgrade.name} upgrade`, said: `level ${level(before)} to ${level(after)}`, factor }];
}

/// What more or fewer enemies killed under a weapon came to in coins: the part of the coins credited to it, on
/// both sides together, times how its part of the enemies changed. It is near and not exact, since what else was on
/// at the time goes with it. (Over 1,349 pairs of stretches a tenth more under Golden Tower went with 9% more
/// coins an enemy, and under Spotlight with 2%; the part credited to each is some 0.6 and 0.2.)
function weaponFactor(name: string, weapon: 'goldenTower' | 'spotlight', was: [CausePoint | null, CausePoint], is: [CausePoint | null, CausePoint]): Factor[] {
  const gained = ([a, b]: [CausePoint | null, CausePoint]) => {
    const [killed, enemies, credited, coins] = [[a ? a.under[weapon] : 0, b.under[weapon]], [amountOf(a, 'enemies'), b.enemies], [a ? a.credited[weapon] : 0, b.credited[weapon]], [amountOf(a, 'coins'), b.coins]].map(([from, to]) => (from == null || to == null || to <= from ? null : to - from));
    return killed && enemies && credited && coins ? { part: killed / enemies, credited, coins } : null;
  };
  const [from, to] = [gained(was), gained(is)];
  if (!from || !to) return [];
  const share = Math.min(1, (from.credited / from.coins + to.credited / to.coins) / 2);
  const percent = (part: number) => `${(part * 100).toFixed(1)}%`;
  return [{ id: `under/${name}`, name: `Enemies killed under ${name}`, said: `${percent(from.part)} to ${percent(to.part)}`, factor: (to.part / from.part) ** share, about: true }];
}

const wavesOf = (steps: Step[], [first, last]: Span) => {
  const waves: number[] = [];
  for (let wave = steps[first].from + 1; wave <= steps[last].to; wave += 1) waves.push(wave);
  return waves;
};

/// The causes known of an hour's coins or cells on each side, and what each comes to.
function earnedFactors(causes: Causes, measure: 'coins' | 'cells', steps: Passed[], before: Span, after: Span): { factors: Factor[]; left: { name: string; said?: string } } {
  const over = ([first, last]: Span) => {
    const a = steps[first].a, b = steps[last].b;
    const of = (what: Parameters<typeof amountOf>[1]) => { const from = amountOf(a, what), to = amountOf(b, what); return from == null || to == null || to <= from ? null : to - from; };
    return { waves: b.wave - (a?.wave ?? 0), seconds: of('seconds'), game: of('game'), enemies: of('enemies'), elites: of('elites'), due: of('elitesDue') };
  };
  const was = over(before), is = over(after), factors: Factor[] = [];
  const put = (id: string, name: string, of: (side: typeof was) => number | null, said?: (value: number) => string) => {
    const [from, to] = [of(was), of(is)];
    if (from == null || to == null || !(from > 0) || !(to > 0)) return false;
    factors.push({ id, name, factor: to / from, ...(said ? { said: `${said(from)} to ${said(to)}` } : {}) });
    return true;
  };
  const per = (a: number | null, b: number | null) => (a != null && b ? a / b : null);
  const tidy = (value: number) => String(Number(value.toFixed(value < 10 ? 2 : 0)));
  // The game's own speed is apart from how fast its waves came by: a skipped wave takes no time at all.
  if (put('speed', 'Game speed', (side) => per(side.game, side.seconds), (value) => `×${tidy(value)}`)) put('waves', 'Waves gone by an hour', (side) => per(side.waves, side.game));
  else put('waves', 'Waves gone by an hour', (side) => per(side.waves, side.seconds));
  if (measure === 'coins') {
    put('enemies', 'Enemies killed a wave', (side) => per(side.enemies, side.waves), tidy);
    const ends = ([first, last]: Span): [CausePoint | null, CausePoint] => [steps[first].a, steps[last].b];
    factors.push(...perkFactors(causes, 'coins', wavesOf(steps, before), wavesOf(steps, after)), ...levelFactor(causes.worth.coins, wavesOf(steps, before), wavesOf(steps, after)),
      ...weaponFactor('Golden Tower', 'goldenTower', ends(before), ends(after)), ...weaponFactor('Spotlight', 'spotlight', ends(before), ends(after)));
    return { factors, left: { name: 'The rest', said: 'which enemies came and what else was on as they died, and luck' } };
  }
  const spawned = put('elitesDue', 'Chance of an elite', (side) => per(side.due, side.waves), (value) => `${tidy(value)} a wave`);
  if (spawned) put('elites', 'Elites killed beside that chance', (side) => per(side.elites, side.due));
  else put('elites', 'Elites killed a wave', (side) => per(side.elites, side.waves), tidy);
  return { factors, left: { name: 'Cells from each elite', said: 'Death Wave, Wave Skip, and luck' } };
}

function healthFactors(causes: Causes, measure: 'total' | 'current' | 'margin', before: CauseHealth[], after: CauseHealth[], current: CauseCurrent): { factors: Factor[]; left: { name: string; said?: string } } {
  const waves = [before, after].map((side) => side.map((point) => point.wave)) as [number[], number[]];
  const ratio = (of: (point: CauseHealth) => number) => middle(after.map(of)) / middle(before.map(of));
  const total: Factor[] = [];
  if (measure !== 'margin') {
    total.push(...perkFactors(causes, 'total', ...waves), ...levelFactor(causes.worth.total, ...waves));
    const [was, is] = waves.map((side) => side.map((wave) => between(causes.deathWave, wave)));
    if (was.every((each) => each != null) && is.every((each) => each != null)) {
      const [from, to] = [middle(was as number[]), middle(is as number[])];
      if (!same(to / from)) total.push({ id: 'deathWave', name: 'Death Wave\'s health bonus', said: `×${from.toFixed(2)} to ×${to.toFixed(2)}`, factor: to / from });
    }
  }
  if (measure === 'total') return { factors: total, left: { name: 'The rest' } };
  const recovery = levelFactor(causes.worth.margin, ...waves);
  const left = { name: 'How full it was kept', said: 'packages picked up against damage taken' };
  if (measure === 'margin') return { factors: recovery, left };
  const known = total.reduce((times, each) => times * each.factor, 1), whole = ratio((point) => point.total);
  return { factors: [...total, { id: 'maximum', name: 'Maximum health, by other causes', factor: whole / known }, ...recovery], left: { ...left, said: `${left.said}, ${current === 'lowest' ? 'at its lowest' : 'as last read'}` } };
}

/// A graph's figure over a run of its stretches: an hour's earnings over all of them, or the health's middle.
function over(steps: Step[], [first, last]: Span, measure: CauseMeasure): Step {
  const some = steps.slice(first, last + 1), waves = { from: some[0].from, to: some[some.length - 1].to };
  if (ofHealth(measure)) return { ...waves, value: some.some((each) => !(each.value > 0)) ? (some.length === 1 ? some[0].value : 0) : middle(some.map((each) => each.value)) };
  const [a, b] = [(some[0] as Passed).a, (some[some.length - 1] as Passed).b];
  return { ...waves, value: (amountOf(b, measure as 'coins')! - amountOf(a, measure as 'coins')!) / ((b.seconds - (a?.seconds ?? 0)) / 3600) };
}

function split(causes: Causes, measure: CauseMeasure, current: CauseCurrent, steps: Step[], before: Span, after: Span, usual: number | null): Split {
  const from = over(steps, before, measure), to = over(steps, after, measure);
  if (!(from.value > 0) || !(to.value > 0)) return { from, to, parts: [], small: false };
  const health = causes.health.filter((point) => point.total > 0);
  const { factors, left } = ofHealth(measure)
    ? healthFactors(causes, measure, health.slice(before[0], before[1] + 1), health.slice(after[0], after[1] + 1), current)
    : earnedFactors(causes, measure, steps as Passed[], before, after);
  const ratio = to.value / from.value, difference = to.value - from.value;
  // (With the two alike the parts still pull one against the other: the limit of the same share.)
  const share = Math.abs(ratio - 1) < 1e-9 ? from.value : difference / Math.log(ratio);
  const rest = ratio / factors.reduce((times, each) => times * each.factor, 1);
  const parts = factors.map((each): Part => ({ ...each, amount: share * Math.log(each.factor) })).sort((a, b) => Math.abs(b.amount) - Math.abs(a.amount));
  parts.push({ id: 'rest', ...left, factor: rest, amount: share * Math.log(rest), left: true });
  return { from, to, parts, small: usual != null && Math.abs(Math.log(ratio)) <= usual };
}

/// How far apart, as a logarithm, one stretch and the next usually are with what is known taken out: three
/// in four are nearer. Null where there are too few to say.
function usualOf(causes: Causes, measure: CauseMeasure, current: CauseCurrent, steps: Step[]): number | null {
  const apart: number[] = [];
  for (let at = 1; at < steps.length; at += 1) {
    if (steps[at].from !== steps[at - 1].to) continue;
    const parts = split(causes, measure, current, steps, [at - 1, at - 1], [at, at], null).parts;
    if (parts.length > 0) apart.push(Math.abs(Math.log(parts[parts.length - 1].factor)));
  }
  if (apart.length < 8) return null;
  return apart.sort((a, b) => a - b)[Math.floor(apart.length * 0.75)];
}

/// Why a figure is other at one wave than at an earlier one: the stretches of the graph's points nearest them, and
/// the difference split. Null where one point is nearest both, or the battle has no such figure.
export function whyBetween(causes: Causes, measure: CauseMeasure, waves: { from: number; to: number }, current: CauseCurrent = 'lowest'): Split | null {
  const steps = stepsOf(causes, measure, current);
  const [a, b] = [stepAt(steps, waves.from), stepAt(steps, waves.to)];
  if (a < 0 || b <= a) return null;
  return split(causes, measure, current, steps, [a, a], [b, b], usualOf(causes, measure, current, steps));
}

/// How many stretches on each side of a jump are taken together: one alone is a fifth off as often as not.
const beside = 3;

/// The largest lasting jumps of a battle on a graph, the largest first: three stretches set against the three
/// before them, where they are further apart than stretches usually are. The stretch between them, in which
/// the change came, is left out where that says more: a perk taken at its middle is half in it. No two jumps
/// are of the same waves, nor two near each other of the same cause.
export function jumpsOf(causes: Causes, measure: CauseMeasure, current: CauseCurrent = 'lowest', most = 4): Split[] {
  const steps = stepsOf(causes, measure, current), usual = usualOf(causes, measure, current, steps);
  const found: Array<{ at: number; split: Split }> = [];
  for (const apart of [0, 1]) {
    for (let at = beside; at + apart + beside <= steps.length; at += 1) {
      const some = steps.slice(at - beside, at + apart + beside);
      if (some.some((each, index) => index > 0 && each.from !== some[index - 1].to)) continue;
      const each = split(causes, measure, current, steps, [at - beside, at - 1], [at + apart, at + apart + beside - 1], usual);
      if (each.parts.length === 0 || each.small || Math.abs(Math.log(each.to.value / each.from.value)) < Math.log(1.15)) continue;
      found.push({ at: at + apart / 2, split: each });
    }
  }
  const size = ({ from, to }: Split) => Math.abs(to.value - from.value);
  const cause = ({ parts, from, to }: Split) => parts.reduce((most, part) => (part.amount * Math.sign(to.value - from.value) > most.amount * Math.sign(to.value - from.value) ? part : most)).id;
  const taken: typeof found = [];
  for (const each of found.sort((a, b) => size(b.split) - size(a.split))) {
    if (taken.length === most) break;
    if (taken.every((other) => { const away = Math.abs(other.at - each.at); return away >= 2 * beside || (away >= beside && cause(other.split) !== cause(each.split)); })) taken.push(each);
  }
  return taken.map((each) => each.split);
}

// MARK: - What else happened

export interface Between {
  /// The perks taken that have no part in the split.
  perks: CausePerk[];
  /// The in-run levels that are other, the most raised first.
  levels: Array<{ name: string; from: number; to: number }>;
  happened: Causes['happened'];
  /// The part of the enemies killed while a weapon was on, at each end, where the split has none for it.
  under: Array<{ name: string; from: number; to: number }>;
  /// Damage taken and packages picked up, an hour, at each end.
  hourly: Array<{ name: string; from: number; to: number }>;
}

/// What happened from the first of two stretches to the last, beside the parts of the split.
export function besideThem(causes: Causes, { from, to, parts }: Split): Between {
  const inside = (wave: number) => wave > from.from && wave <= to.to;
  const has = new Set(parts.map((each) => each.id));
  const levelsAt = (wave: number) => {
    let all: Record<string, number> = {};
    causes.levels.forEach((each, index) => { if (index === 0 || each.wave <= wave) all = { ...all, ...each.set }; });
    return all;
  };
  const was = levelsAt(from.to), is = levelsAt(to.to);
  const shares = (step: Step) => {
    const at = (wave: number) => causes.points.find((point) => point.wave === wave) ?? null;
    const [a, b] = [at(step.from), at(step.to)];
    return (weapon: keyof CausePoint['under']) => {
      const [then, now] = [a ? a.under[weapon] : step.from === 0 ? 0 : null, b?.under[weapon]], enemies = b?.enemies != null && (a ? a.enemies : 0) != null ? b.enemies - (a?.enemies ?? 0) : 0;
      return then == null || now == null || enemies <= 0 ? null : (now - then) / enemies;
    };
  };
  const [first, last] = [shares(from), shares(to)];
  // (The health's stretches end between two passes: the pass nearest is taken.)
  const nearest = (wave: number) => causes.points.reduce<CausePoint | null>((found, point) => (!found || Math.abs(point.wave - wave) < Math.abs(found.wave - wave) ? point : found), null);
  const hourly = (step: Step, what: 'taken' | 'packages') => {
    const [a, b] = [nearest(step.from), nearest(step.to)], [then, now] = [a?.[what], b?.[what]];
    return a && b && then != null && now != null && b.seconds > a.seconds && now >= then ? (now - then) / ((b.seconds - a.seconds) / 3600) : null;
  };
  const weapons: Array<[keyof CausePoint['under'], string]> = [['goldenTower', 'Golden Tower'], ['spotlight', 'Spotlight'], ['deathWave', 'Death Wave']];
  return {
    perks: (causes.perks ?? []).filter((pick) => inside(pick.wave) && !has.has(`perk/${pick.perk}`)),
    levels: Object.keys(is).filter((name) => was[name] !== is[name] && was[name] != null && !has.has(`level/${name}`)).map((name) => ({ name, from: was[name], to: is[name] })).sort((a, b) => Math.abs(b.to - b.from) - Math.abs(a.to - a.from)),
    happened: causes.happened.filter((each) => inside(each.wave)),
    under: weapons.flatMap(([weapon, name]) => { const [a, b] = [first(weapon), last(weapon)]; return a == null || b == null || a + b === 0 || has.has(`under/${name}`) ? [] : [{ name, from: a, to: b }]; }),
    hourly: ([['taken', 'Damage taken'], ['packages', 'Recovery Packages']] as const).flatMap(([what, name]) => { const [a, b] = [hourly(from, what), hourly(to, what)]; return a == null || b == null ? [] : [{ name, from: a, to: b }]; }),
  };
}

/// The perks to be marked on a battle's line in a graph.
export const perksOn = (causes: Causes, measure: CauseMeasure) => (causes.perks ?? []).filter((pick) => pick.acts.includes(measure));
