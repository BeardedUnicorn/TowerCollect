// The game's speed as the steppers offer it.
//
// The control in the game goes x0.0, x1.0, and on by halves; with the "Increase Max Game Speed" perk its last click
// is no half: the perk adds x1.00 and a part more by the Standard Perks Bonus lab, so the ladder ends x6.0, x6.1
// (2026-12-27; x6.25 at the lab's last level). Until then the steppers went by halves to x10: x6.1 could not be
// asked for, and from x6.1 one press gave x5.5 or x6.5.

import { speedText } from './blocks/format';

/// The fastest the game goes by halves, with the speed perk (Home.swift, `SpeedPerk`).
export const fastestByHalves = 6;
/// The fastest a battle goes as it begins, before it has any perk.
export const fastestAtStart = 5;
/// What the top is asked for as while its figure is not known: more than the game has, so that it gives its most.
export const topAsked = 6.5;

const onTheHalves = (speed: number) => Math.abs(speed * 2 - Math.round(speed * 2)) < 0.01;

/// The speeds a run's stepper stops at, the slowest first: the halves up to the fastest the battle in hand goes
/// (`top`, as the tool says it once the game has said), and that top where it is no half. With the top not known:
/// the halves, and then the top, asked for as more than there is.
export function speedStops(top: number | null | undefined): number[] {
  const known = top != null && top >= 0.5;
  const most = known ? top : fastestByHalves;
  const stops: number[] = [];
  for (let halves = 1; halves / 2 <= most + 1e-9; halves += 1) stops.push(halves / 2);
  if (!known) stops.push(topAsked);
  else if (!onTheHalves(most)) stops.push(most);
  return stops;
}

/// The stop after a speed, or before it; the speed itself where there is none.
export function speedStep(value: number, top: number | null | undefined, up: boolean): number {
  const stops = speedStops(top);
  return (up ? stops.find((stop) => stop > value + 0.01) : [...stops].reverse().find((stop) => stop < value - 0.01)) ?? value;
}

/// A speed as a stepper writes it: "top" for the one asked for as more than there is.
export function speedShown(value: number, top: number | null | undefined): string {
  return !(top != null && top >= 0.5) && value >= topAsked - 0.01 ? 'top' : speedText(value);
}
