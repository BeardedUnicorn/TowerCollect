// What the agent keeps for the runs to come (protocol/plans.ts), as the screens read it: the database keeps no
// empty list, and an agent older than 2026-12-21 says nothing of any of it.

import type { AgentState } from '@towercollect/protocol';
import { everyAlert, type AlertChoices, type GoalStanding, type QueueEntry, type SetupStart, type StartSetup } from '@towercollect/protocol/plans';
import { list } from './remote';

export interface Plans {
  /// Whether the agent keeps any of this: an older one does not, and is not asked to.
  known: boolean;
  setups: StartSetup[];
  queue: { entries: QueueEntry[]; next: string | null; waiting: string | null };
  goal: GoalStanding | null;
  alerts: AlertChoices;
}

/// A start as it was kept. What it is started without is always said: the database keeps no empty list, so one
/// saved with every switch on comes back with none, and that is "nothing left out", as it is in the queue since
/// 2026-12-23. (Until 2026-12-27 a setup picked on Start then left this device's switches as they stood: with Buy
/// upgrades off from an earlier try, a setup saved with all of them on was started --no-upgrades.)
const startOf = (start: SetupStart): SetupStart => ({ ...start, without: list(start.without) });

export function plansOf(agent: AgentState | null): Plans {
  const said = agent?.plans;
  const alerts = said?.alerts;
  return {
    known: said != null || (agent?.plansKept ?? false),
    setups: list(said?.setups).map((each) => ({ ...each, start: startOf(each.start) })),
    queue: { entries: list(said?.queue?.entries).map((each) => ({ ...each, start: startOf(each.start) })), next: said?.queue?.next ?? null, waiting: said?.queue?.waiting ?? null },
    goal: said?.goal ?? null,
    alerts: alerts ? { off: list(alerts.off), quiet: alerts.quiet ?? null, urgentToo: alerts.urgentToo === true } : everyAlert,
  };
}

/// An id for a setup or an entry of the queue made here.
export const planId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);

/// Whether what Start stands at is what a setup says: each thing the setup names, and no more.
export function standsAt(setup: SetupStart, now: SetupStart): boolean {
  const plain = (value: unknown) => JSON.stringify(Array.isArray(value) ? [...value].sort() : value ?? null);
  // (An end wave is said only where there is one: a setup that names none is not what stands here with one set.)
  if ((setup.endWave ?? null) !== (now.endWave ?? null)) return false;
  return (Object.keys(setup) as Array<keyof SetupStart>).every((key) => plain(setup[key]) === plain(now[key]));
}
