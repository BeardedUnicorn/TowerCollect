// The Mac gone quiet with a capture running: its lid was closed, its battery ran out, or the network
// went. Nothing on the Mac can say so (it is the Mac that is gone), so it is said from here. The
// database writes `away: 'lost'` on the agent by itself when its line drops (agent.ts `onAway`).
//
// In the night of 2026-12-15 the lid was closed at 02:08 and the farm stood until 10:08, with nothing
// to tell anybody of it.

import { deliver } from './deliver.js';

/// How long the line may be down before it is news: a network that blinks is back by then.
export const quietMs = 2 * 60_000;

const sameBattle = (told, status) => told && told.folder === (status?.folder ?? null) && told.battle === (status?.battle ?? null);

/// `io` is deliver's, and `read(uid, what)` a branch of the account's, `told(uid)` what was last told
/// of it, `tell(uid, told)` that kept, and `wait(ms)`.
export async function macGone(uid, away, io, now = Date.now) {
  if (away !== 'lost') return 'back';
  await io.wait(quietMs);
  const agent = await io.read(uid, 'agent');
  // It is back, or it was stopped: an agent that is told to stop says `quit` before its line drops.
  if (!agent || agent.online || agent.away !== 'lost') return 'back';
  if (agent.quit) return 'stopped';
  if (agent.capture !== 'running') return 'no capture';
  const status = await io.read(uid, 'status');
  // A Mac asleep wakes for some seconds every quarter of an hour, and its line drops each time: it is
  // told again only once the run has gone on some way.
  const told = await io.told(uid);
  if (sameBattle(told, status) && (status?.wave ?? 0) - (told.wave ?? 0) < 20) return 'told';
  const where = status?.tier != null && status?.wave != null ? `The run was at Tier ${status.tier}, wave ${status.wave}. ` : '';
  const widget = await io.read(uid, 'widget');
  await io.tell(uid, { at: now(), folder: status?.folder ?? null, battle: status?.battle ?? null, wave: status?.wave ?? null });
  await deliver(uid, '', {
    at: now(), priority: 'high', widget: JSON.stringify(widget ?? { run: null }),
    title: 'TowerCollect: the Mac has gone quiet',
    body: `${where}Its lid may be closed, its battery out or its network down. Asleep, the farm stands still.`,
  }, { ...io, takeAway: async () => {} }, now());
  return 'said';
}
