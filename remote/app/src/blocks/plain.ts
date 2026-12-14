// The tool writes its text for the terminal dashboard too, where keys step through things: a
// phone has no keys, so the hints that name them are taken out here before the text is drawn.

import type { DashEvent, DashSpan } from '@towercollect/protocol';

/// "( ,  . another enemy)", "( ,  . )": the keys in brackets after what they step through.
const bracketed = /\s*\(\s*,\s+\.[^)]*\)/g;
/// A piece that begins with a key: ",  .  pick a battle", "Enter opens it", "[ ]  the battle
/// before and after", "{ }  the run before", "] the battle after", "r  the battle in hand".
const key = /^(,\s+\.|Enter\b|\[\s*\]|\{\s*\}|[[\]{}]\s|[ru]\s+\S)/;

/// What the tool says of its own command line and its terminal, as the apps say it: they have a
/// switch or a button for each.
const worded: Array<[RegExp, string]> = [
  [/\(--auto-restart starts/g, '(Auto-restart starts'],
  [/--auto-restart\b/g, 'Auto-restart'],
  [/\blower --speed\b/g, 'lower the game speed'],
  [/--speed\b/g, 'the game speed'],
  [/\bto stop Ctrl-C here, or hold Escape\b/g, 'to stop: Stop tool, or hold Escape'],
];

/// The text without its key hints. Text with none comes back as it was.
export function plain(text: string): string {
  const pieces = worded.reduce((said, [from, to]) => said.replace(from, to), text).replace(bracketed, '').split(' · ');
  const kept = pieces.filter((piece) => !key.test(piece.trim()));
  if (kept.length === pieces.length) return pieces.join(' · ');
  const out = kept.join(' · ').replace(/\s+$/, '');
  return out.trim() === '' ? '' : out;
}

/// The spans without their key hints; a span that was only hints is dropped.
export function plainSpans(spans: DashSpan[] | undefined): DashSpan[] {
  return (spans ?? []).map((span) => ({ ...span, t: plain(span.t) })).filter((span) => span.t !== '');
}

/// The header's facts the Live screen does not already show in its own figures: the game speed,
/// waves and coins an hour, the battle and the time running are there as tiles and settings.
const shownElsewhere = [/^x\d+(\.\d+)?$/, /\bwaves\/h$/, /\bcoins\/h$/, /^battle \d+$/, /^\d+:\d\d(:\d\d)?$/];

export function keptFacts(facts: string[] | undefined): string[] {
  return (facts ?? []).filter((fact) => !shownElsewhere.some((shown) => shown.test(fact.trim())));
}

/// What the tool does with every wave (its films of STATS, what it buys), and how well it reads.
const routine = /^(STATS swept|STATS incomplete|STATS is being|ROUND STATS read|round stats:|ⓘ|▲)|incomplete read$| \+\d+ of \d+ → |STATS list: retired|film of STATS|filmed sweep|sweep of (the )?STATS|window came forward/;

/// Whether an event is the tool's routine (said of every wave): where every event is listed, these
/// are set back so the news among them is seen.
export function isRoutine(text: string): boolean {
  return routine.test(text);
}

/// The events that are news to somebody looking in on a run: a gem, a perk, Second Wind, the end
/// of a battle, something gone wrong. The rest (every change of the waves, every film) is the
/// record's, and there are so many that these are lost among them.
export function news(events: DashEvent[] | undefined): DashEvent[] {
  return (events ?? []).filter((event) => event.kind !== 'change' && event.kind !== 'note' && !routine.test(event.text));
}

/// The game's own coins an hour (Battle Report: Coins Per Hour), from the line under the enemies'
/// totals ("coins 148 (67/h) · cells 270 (122/h) · …"); null where the line has none. It is over
/// the whole battle, as the history's and the game's own screens are; the tool's figure
/// (RemoteStatus.coinsPerHour) is of what it has seen earned since the capture began, which for a
/// battle taken over part-way is another number under the same name.
export function gameCoinsPerHour(report: string | undefined): string | null {
  return /(?:^|· )coins \S+ \(([^)]+)\/h\)/.exec(report ?? '')?.[1] ?? null;
}

/// The Battle Report's line under the enemies' totals, without the coins when the screen has
/// them as its own figures above ("coins 544.82M (446.51M/h) · cells 240 (197/h) · …").
export function keptReport(report: string | undefined, coinsShown: boolean): string {
  const pieces = (report ?? '').split(' · ');
  return (coinsShown ? pieces.filter((piece) => !/^coins\b/.test(piece.trim())) : pieces).join(' · ');
}
