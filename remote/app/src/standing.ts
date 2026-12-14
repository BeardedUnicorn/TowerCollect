// How the Mac and the capture stand: worked out once, for the header and every screen, so no
// two of them can disagree about whether a run is going.

import type { RemoteStatus } from '@towercollect/protocol';
import { ago, count } from './blocks/format';
import { runWords } from './labels';
import type { RemoteData } from './remote';

/// 'none': no capture. 'starting': one is on its way, or attached and yet to say anything.
export type Phase = 'none' | 'starting' | 'running' | 'paused' | 'stopping';

export interface Situation {
  link: 'disconnected' | 'offline' | 'online';
  /// The database is reached and the agent on the Mac is up.
  online: boolean;
  /// The tool is on the agent's socket: commands reach it.
  attached: boolean;
  /// There is a run to show and steer.
  running: boolean;
  phase: Phase;
  /// The tool drives the game (not a replay, a browse, or a capture that only watches).
  driving: boolean;
  /// The run's status, only while it is running.
  status: RemoteStatus | null;
}

export function situation(data: RemoteData): Situation {
  const { agent } = data;
  const link = !data.connected ? 'disconnected' : !agent?.online ? 'offline' : 'online';
  const online = link === 'online';
  const attached = online && (agent?.capture === 'running' || agent?.capture === 'stopping');
  const running = attached && !!data.status && data.status.state !== 'stopped';
  const status = running ? data.status : null;
  const phase: Phase = !online ? 'none'
    : status ? (status.state === 'paused' ? 'paused' : status.state === 'stopping' ? 'stopping' : status.state === 'starting' ? 'starting' : 'running')
    : agent?.capture === 'starting' || attached ? 'starting'
    : 'none';
  return { link, online, attached, running, phase, driving: running && !!status?.driving, status };
}

export type Tone = 'good' | 'warn' | 'bad' | 'idle';

/// The standing in a few words, as the header says it on every screen but Live.
export function standing(data: RemoteData, now = Date.now()): { tone: Tone; text: string } {
  const now_ = situation(data);
  if (now_.link === 'disconnected') return { tone: 'bad', text: 'No connection' };
  if (now_.link === 'offline') return { tone: 'bad', text: 'Mac offline' + (data.agent?.lastSeen ? ' · seen ' + ago(data.agent.lastSeen, now) : '') };
  const status = now_.status;
  if (!status) return { tone: 'idle', text: now_.phase === 'starting' ? 'Starting a capture' : 'No capture running' };
  const where = status.tier != null ? `Tier ${status.tier}` + (status.wave != null ? ` · Wave ${count(status.wave)}` : '') : runWords[status.state];
  if (status.state === 'paused') return { tone: 'warn', text: 'Paused · ' + where };
  if (status.recogniserFailing) return { tone: 'bad', text: 'Reader failing · ' + where };
  return { tone: 'good', text: where };
}

/// Why nothing can be asked of the Mac just now, and what to do about it; null when it can.
export function trouble(now: Situation): { title: string; body: string } | null {
  if (now.link === 'disconnected') return { title: 'No connection', body: 'The database can\'t be reached. Check the phone\'s connection.' };
  if (now.link === 'offline') return { title: 'Mac offline', body: 'The agent on the Mac is not running. Open TowerCollect on the Mac: it starts the agent.' };
  return null;
}

/// The same in one sentence, for a screen whose header already names the trouble.
export function unreachable(now: Situation): string | null {
  return trouble(now)?.body ?? null;
}
