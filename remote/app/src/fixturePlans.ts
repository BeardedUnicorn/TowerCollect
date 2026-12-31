// The setups, the queue, the goal and the alerts of the fixture build, changed by the commands as the agent
// changes them (agent.ts, queue.ts): for looking at the screens with no agent.

import type { CommandArgs, CommandType } from '@towercollect/protocol';
import { goalStanding, type PlansSaid } from '@towercollect/protocol/plans';
import type { Account } from '@towercollect/protocol/account';

export const somePlans: PlansSaid = {
  setups: [
    { id: 'night', name: 'Night farm', start: { kind: 'battle', tier: 7, cards: 'Farming', workshop: 'Farm', upgrades: 'auto', speed: 5, on: true, collect: 'auto', without: [] } },
    { id: 'push', name: 'Milestone push', start: { kind: 'battle', tier: 9, cards: 'Tournament', upgrades: 'Farming', speed: 5, on: false, collect: 'full', without: [] } },
    { id: 'boost', name: 'Attack boost', start: { kind: 'dissonant', tier: 7, dissonant: 'attack', endWave: 5000, upgrades: 'auto', speed: 5, on: true, collect: 'auto', without: [] } },
    { id: 'cup', name: 'Free ticket', start: { kind: 'tournament', cards: 'Tournament', upgrades: 'auto', speed: 5, on: true } },
  ],
  queue: {
    entries: [
      { id: 'q1', start: { kind: 'battle', tier: 9, cards: 'Tournament', speed: 5 } },
      { id: 'q2', start: { kind: 'tournament', cards: 'Tournament' } },
      { id: 'q3', start: { kind: 'dissonant', tier: 7, dissonant: 'utility', endWave: 5000, speed: 5 } },
    ],
    next: 'q1', waiting: null,
  },
  goal: { name: 'Gold Bot - Cooldown 4', reached: false, from: Date.now() + 4.4 * 86_400_000, to: Date.now() + 9.9 * 86_400_000, coins: 160e9, part: 0.62 },
  alerts: null,
};

export function playPlans(plans: PlansSaid, type: CommandType, args: CommandArgs = {}, running = true, account: Account | null = null): PlansSaid {
  const setups = plans.setups ?? [], queue = plans.queue ?? { entries: [], next: null, waiting: null };
  const entries = queue.entries;
  const queued = (now: typeof entries, waiting = queue.waiting ?? null): PlansSaid => ({ ...plans, queue: now.length === 0 ? null : { entries: now, waiting, next: waiting === null ? now[0].id : null } });
  switch (type) {
    case 'saveSetup': return args.setup ? { ...plans, setups: setups.some((each) => each.id === args.setup!.id) ? setups.map((each) => (each.id === args.setup!.id ? args.setup! : each)) : [...setups, args.setup] } : plans;
    case 'removeSetup': return { ...plans, setups: setups.filter((each) => each.id !== args.id) };
    case 'queueAdd': {
      if (!args.setup) return plans;
      const all = [...entries];
      all.splice(args.to ?? all.length, 0, { id: args.setup.id, start: args.setup.start });
      return queued(all, entries.length === 0 && !running ? 'no capture is running' : queue.waiting ?? null);
    }
    case 'queueEdit': return queued(entries.map((each) => (each.id === args.setup?.id ? { id: each.id, start: args.setup.start } : each)));
    case 'queueRemove': return queued(entries.filter((each) => each.id !== args.id));
    case 'queueMove': {
      const moved = entries.find((each) => each.id === args.id), rest = entries.filter((each) => each.id !== args.id);
      if (moved) rest.splice(args.to ?? 0, 0, moved);
      return queued(rest);
    }
    case 'queueGo': return queued(entries, null);
    case 'setGoal': return { ...plans, goal: args.goal ? goalStanding({ ...args.goal, setAt: Date.now() }, account) : null };
    case 'setAlerts': return { ...plans, alerts: args.alerts ?? null };
    default: return plans;
  }
}
