// What the run does in the game besides reading it, each switched off and on from Start:
// what --no-gems, --no-demon and --no-upgrades say when the tool is started by hand. A choice is
// kept on the phone, and the next run started from it is started without what is switched off.
// So is the upgrade preset it is to buy by.

import { collects, type Collect, type RemoteStatus } from '@towercollect/protocol';

export const collectRows: Array<{ id: Collect; label: string; hint: string; name: string }> = [
  { id: 'gems', label: 'Collect gems', hint: 'The ad gem and floating gems', name: 'Gems' },
  { id: 'demon', label: 'Demon Mode', hint: 'Tapped after Second Wind, when the cards in use have both', name: 'Demon Mode' },
  { id: 'upgrades', label: 'Buy upgrades', hint: 'By the upgrade preset', name: 'Upgrade buying' },
];

const key = 'towercollect.without';

/// Said to the window when a choice kept here changes, for a screen that words what the next run
/// is started with (Start's line above its button) and did not make the choice itself.
export const keptEvent = 'towercollect:kept';
const said = () => { if (typeof window !== 'undefined') window.dispatchEvent(new Event(keptEvent)); };

/// What the next run is started without, as last chosen here.
export function readWithout(): Collect[] {
  try {
    const kept: unknown = JSON.parse(localStorage.getItem(key) ?? '[]');
    return Array.isArray(kept) ? collects.filter((each) => kept.includes(each)) : [];
  } catch {
    return [];
  }
}

/// Keeps all of them at once: a setup picked says each.
export function keepWithout(without: Collect[]) {
  if (without.length > 0) localStorage.setItem(key, JSON.stringify(without)); else localStorage.removeItem(key);
  said();
}

/// Keeps a choice, and gives back what is now left out.
export function keepChoice(what: Collect, on: boolean): Collect[] {
  const without = collects.filter((each) => (each === what ? !on : readWithout().includes(each)));
  keepWithout(without);
  return without;
}

const presetKey = 'towercollect.upgradePreset';

/// The upgrade preset the next run buys by, as last chosen here: "auto" is the card preset's own.
export function readUpgradePreset(): string {
  return localStorage.getItem(presetKey) || 'auto';
}

export function keepUpgradePreset(name: string) {
  if (name === 'auto') localStorage.removeItem(presetKey); else localStorage.setItem(presetKey, name);
  said();
}

/// Whether the run in hand does it, as the tool says; undefined from a tool too old to say.
export function doing(status: RemoteStatus, what: Collect): boolean | undefined {
  return what === 'gems' ? status.gems : what === 'demon' ? status.demon : status.buying;
}
