import { useEffect, useState } from 'react';

/// The speed a run's stepper stands at: the game's own, until the player has picked another and not yet set it.
/// What was picked stands when the game's speed changes under it (since 2026-12-28: the speed perk is taken mid-battle,
/// and it put the stepper back while the player was on the way to Set). Once Set is pressed the game's next word is
/// taken again: the top is asked for as more than there is, so what it gives is not what was asked for.
export function useSpeedPicked(game: number | null | undefined): { speed: number; changed: boolean; pick: (speed: number) => void; sent: () => void } {
  const [picked, setPicked] = useState<{ speed: number; sent: boolean } | null>(null);
  useEffect(() => { setPicked((before) => (before && (before.sent || before.speed === game) ? null : before)); }, [game]);
  const speed = picked?.speed ?? game ?? 5;
  return {
    speed, changed: game != null && speed !== game,
    pick: (next) => setPicked(next === game ? null : { speed: next, sent: false }),
    sent: () => setPicked((before) => before && { ...before, sent: true }),
  };
}
