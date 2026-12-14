// The graphs' groups as the phone has them. The tool's are in the order it came to make them, the
// terminal dashboard's; here what a run earned and did comes first, and what is kept for the
// record (each wave's enemies, its chances, how well it was read) is one group at the end.

import type { DashGroupName } from '@towercollect/protocol';

const first = ['Economy', 'Battle', 'Cards and Perks', 'Run'];
const record = ['Enemies', 'Wave Info', 'Capture'];
/// Views the phone has elsewhere: the list of runs is History.
const elsewhere = ['All runs'];

/// The tool's groups by their names. One the app does not know keeps its place between the two.
export function arranged(groups: DashGroupName[]): DashGroupName[] {
  const all = groups.map((group) => ({ ...group, views: (group.views ?? []).filter((view) => !elsewhere.includes(view.long)) }));
  const named = (names: string[]) => names.flatMap((name) => all.filter((group) => group.long === name));
  const known = [...first, ...record];
  return [
    ...named(first),
    ...all.filter((group) => !known.includes(group.long)),
    { long: 'Wave data', short: 'Waves', views: named(record).flatMap((group) => group.views) },
  ].filter((group) => group.views.length > 0);
}
