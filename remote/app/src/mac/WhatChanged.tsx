// What was raised in the account, by the day, under the graph of what an hour earns: the labs done, the
// cards, the weapons' stats, the Workshop, the Dissonant runs and the coin bonus. Worked out on this Mac from the
// copies of the game's export every run keeps (`changes.ts` at the root).

import { useMemo, useState } from 'react';
import type { RunSummary } from '@towercollect/protocol';
import { besideOf, farmBattles, type AccountChange, type ChangesAt } from '@towercollect/protocol/changes';
import type { Day } from '@towercollect/protocol/days';
import { count, figure } from '../blocks/format';
import { dayOf } from './clock';
import { differenceOf } from './runs';

/// How many days are listed until all are asked for.
const listed = 7;

/// A change in a few words: "Golden Tower Duration 18 → 19", "Workshop Defense +300".
export function changeWords(change: AccountChange): string {
  switch (change.kind) {
    case 'workshop': return `Workshop ${change.what} +${count(change.to)}`;
    case 'bonus': return `${change.what} x${change.from} → x${change.to}`;
    case 'dissonant': return `${change.what}: wave ${count(change.from)} → ${count(change.to)}`;
    case 'weapon': if (change.what.endsWith(' unlocked')) return change.what; break;
    case 'card': return change.from === 0 ? `${change.what} card, new` : `${change.what} card ${change.from} → ${change.to}`;
    case 'lab': break;
  }
  return `${change.what} ${change.from} → ${change.to}`;
}

/// One day's changes taken together: a level raised twice in it is one change, from the first to the last.
export function ofTheDay(changes: ChangesAt[], day: Pick<Day, 'start' | 'end'>): AccountChange[] {
  const together = new Map<string, AccountChange>();
  for (const { at, changes: some } of changes) {
    if (at < day.start || at >= day.end) continue;
    for (const change of some) {
      const key = `${change.kind}/${change.what}`, before = together.get(key);
      together.set(key, !before ? change : change.kind === 'workshop' ? { ...before, to: before.to + change.to } : { ...before, to: change.to });
    }
  }
  return [...together.values()];
}

export function WhatChanged({ changes, days, history, now }: { changes: ChangesAt[]; days: Day[]; history: RunSummary[]; now: number }) {
  const [all, setAll] = useState(false);
  const battles = useMemo(() => farmBattles(history), [history]);
  const rows = useMemo(() => [...days].reverse().map((day) => ({ day, some: ofTheDay(changes, day), beside: besideOf(battles, day.start, day.end) })).filter((each) => each.some.length > 0), [changes, days, battles]);
  if (rows.length === 0) return null;
  return (
    <section className="mac-changed" aria-label="what was raised in the account">
      <h3 className="mac-section">What changed<small>by the day a battle first showed it · beside it, what the farm earned an hour in the battles before that day and after it</small></h3>
      <ul>
        {(all ? rows : rows.slice(0, listed)).map(({ day, some, beside }) => {
          const difference = beside ? differenceOf(beside.after, beside.before, true) : null;
          return (
            <li key={day.start}>
              <b>{dayOf(day.start, now)}</b>
              <p>{some.map((change) => <span key={`${change.kind}/${change.what}`} className={change.kind === 'workshop' || change.kind === 'card' ? 'minor' : undefined}>{changeWords(change)}</span>)}</p>
              {beside && difference && <small title={`The middle one of the Tier ${beside.tier} battles nearest the day, on each side`}>{figure(beside.before)}/h before, {figure(beside.after)}/h after <i className={'beside ' + difference.tone}>{difference.text}</i></small>}
            </li>
          );
        })}
      </ul>
      {rows.length > listed && !all && <button type="button" className="button" onClick={() => setAll(true)}>Show all {rows.length} days</button>}
      <p className="note">Before and after, not cause: two battles alike can earn two or three times each other by their perks, and days close together share their battles.</p>
    </section>
  );
}
