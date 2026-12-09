// The tool writes its text for the terminal dashboard too, where keys step through things: a
// phone has no keys, so the hints that name them are taken out here before the text is drawn.

import type { DashSpan } from '@towercollect/protocol';

/// "( ,  . another enemy)", "( ,  . )": the keys in brackets after what they step through.
const bracketed = /\s*\(\s*,\s+\.[^)]*\)/g;
/// A piece that begins with a key: ",  .  pick a battle", "Enter opens it", "[ ]  the battle
/// before and after", "{ }  the run before", "] the battle after", "r  the battle in hand".
const key = /^(,\s+\.|Enter\b|\[\s*\]|\{\s*\}|[[\]{}]\s|[ru]\s+\S)/;

/// The text without its key hints. Text with none comes back as it was.
export function plain(text: string): string {
  const pieces = text.replace(bracketed, '').split(' · ');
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

/// The Battle Report's line under the enemies' totals, without the coins when the screen has
/// them as its own figures above ("coins 544.82M (446.51M/h) · cells 240 (197/h) · …").
export function keptReport(report: string | undefined, coinsShown: boolean): string {
  const pieces = (report ?? '').split(' · ');
  return (coinsShown ? pieces.filter((piece) => !/^coins\b/.test(piece.trim())) : pieces).join(' · ');
}
