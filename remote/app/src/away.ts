// What happened while nobody was looking (since 2026-12-21): the battles that came to their end, what they earned,
// and what went wrong. Worked out on the device, from the history and the events it is told anyway.

import { useCallback, useEffect, useMemo, useState } from 'react';
import type { BattleSummary, RemoteEvent, RunSummary } from '@towercollect/protocol';
import { count, hours } from './blocks/format';
import { readKept, writeKept } from './mac/kept';
import { reached } from './mac/runs';

/// Gone for less than this, there is nothing to be told.
export const awayLeast = 2 * 3_600_000;

export interface Stretch { from: number; to: number }
export interface AwayReport extends Stretch {
  battles: number; coins: number; cells: number; gems: number;
  best: { wave: number; tier: number; tournament: boolean } | null;
  /// What went wrong, a sentence each.
  trouble: string[];
}

const times = (many: number) => (many === 1 ? 'once' : many === 2 ? 'twice' : `${count(many)} times`);

/// The report of a stretch, or null where nothing came of it. A battle counts, whole, where it ended in the
/// stretch: what one in hand has earned so far is on the screen already.
export function awayReport({ from, to }: Stretch, history: RunSummary[], events: RemoteEvent[]): AwayReport | null {
  const ended: BattleSummary[] = history.flatMap((run) => run.battles.filter((battle, at) => !(run.live && at === run.battles.length - 1 && battle.endedAt == null)))
    .filter((battle) => battle.lastAt > from && battle.lastAt <= to);
  const sum = (of: (battle: BattleSummary) => number | null | undefined) => ended.reduce((all, battle) => all + (of(battle) ?? 0), 0);
  const furthest = ended.length === 0 ? null : ended.reduce((best, battle) => (reached(battle) > reached(best) ? battle : best));
  const within = events.filter((event) => event.at > from && event.at <= to);
  const of = (kind: string) => within.filter((event) => event.kind === kind);
  const recognition = of('relaunched').filter((event) => event.reason === 'recognition').length, others = of('relaunched').length - recognition;
  const slept = of('slept').reduce((all, event) => all + (event.seconds ?? 0), 0);
  const trouble = [
    ...(others > 0 ? [`The capture stopped and was started again ${times(others)}.`] : []),
    ...(recognition > 0 ? [`Text recognition went out: the capture was started again ${times(recognition)} for it.`] : []),
    ...(slept > 0 ? [`The Mac slept for ${hours(slept * 1000)}.`] : []),
    ...(of('batteryLow').length > 0 ? ['The Mac\'s battery was low.'] : []),
    ...(of('tournamentHeld').length > 0 ? ['A tournament waited for the Mac to be plugged in.'] : []),
    ...of('presetNotSet').slice(-3).map((event) => `${event.title}${event.title.endsWith('.') ? '' : '.'}`),
  ];
  if (ended.length === 0 && trouble.length === 0) return null;
  return {
    from, to, trouble, battles: ended.length, coins: sum((battle) => battle.coinsValue), cells: sum((battle) => battle.cellsValue), gems: sum((battle) => battle.gems),
    best: furthest && reached(furthest) > 0 ? { wave: reached(furthest), tier: furthest.tier, tournament: !!furthest.tournament } : null,
  };
}

const isStretch = (value: unknown): value is Stretch | null => value === null || (typeof value === 'object' && typeof (value as Stretch).from === 'number' && typeof (value as Stretch).to === 'number');

/// The stretch somebody was away for, on coming back to it: the app opened or shown again, or the first touch of a
/// window that was left open. It stays until it is dismissed, and goes back to the first of two not looked at.
export function useAway(history: RunSummary[], events: RemoteEvent[], given?: Stretch): { report: AwayReport | null; dismiss: () => void } {
  const [stretch, setStretch] = useState<Stretch | null>(() => given ?? readKept<Stretch | null>('away', null, isStretch));
  useEffect(() => {
    let kept = 0;
    const seen = () => {
      if (document.visibilityState === 'hidden') return;
      const now = Date.now(), last = readKept<number | null>('seen', null, (value) => value === null || typeof value === 'number');
      if (last != null && now - last >= awayLeast) {
        setStretch((before) => { const next = { from: before?.from ?? last, to: now }; writeKept('away', next); return next; });
      } else if (now - kept < 30_000) return;
      kept = now;
      writeKept('seen', now);
    };
    seen();
    const on = ['pointerdown', 'pointermove', 'keydown', 'focus'] as const;
    for (const each of on) window.addEventListener(each, seen, { passive: true });
    document.addEventListener('visibilitychange', seen);
    return () => { for (const each of on) window.removeEventListener(each, seen); document.removeEventListener('visibilitychange', seen); };
  }, []);
  const report = useMemo(() => (stretch ? awayReport(stretch, history, events) : null), [stretch, history, events]);
  const dismiss = useCallback(() => { setStretch(null); writeKept('away', null); }, []);
  return { report, dismiss };
}
