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
  /// Why the Mac is offline, where its agent's record says: 'quit' when it was stopped or its phone link turned off,
  /// 'lost' when its line dropped (the Mac slept, its battery ran out, the network went). Null while it is not, and
  /// where an older agent left no word.
  gone: 'quit' | 'lost' | null;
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
  // (The line of an agent that quits drops after it, and leaves 'lost' beside `quit`: so `quit` is asked first.)
  const gone = link !== 'offline' ? null : agent?.quit ? 'quit' : agent?.away === 'lost' ? 'lost' : null;
  const attached = online && (agent?.capture === 'running' || agent?.capture === 'stopping');
  const running = attached && !!data.status && data.status.state !== 'stopped';
  const status = running ? data.status : null;
  const phase: Phase = !online ? 'none'
    : status ? (status.state === 'paused' ? 'paused' : status.state === 'stopping' ? 'stopping' : status.state === 'starting' ? 'starting' : 'running')
    : agent?.capture === 'starting' || attached ? 'starting'
    : 'none';
  return { link, gone, online, attached, running, phase, driving: running && !!status?.driving, status };
}

/// What of the run in hand its controls offer, as it stands: one rule for the phone's Live and
/// the Mac's controls, which had each their own and had come apart (the phone offered to end a
/// tournament's battle, which the tool refuses; the Mac offered auto-restart on a run that only
/// watches). A control not offered is greyed, not hidden.
export interface Offered {
  /// The game's speed, auto-restart and how much is filmed: the tool's to set when it drives the game.
  speed: boolean;
  autoRestart: boolean;
  /// Why auto-restart cannot be changed, where that needs saying.
  autoRestartWhy: string | null;
  collection: boolean;
  /// Ending the battle: when the tool drives the game and has a battle in hand (not while it waits for
  /// one, or stops: the tool refuses both), and never a tournament's (it takes a
  /// ticket to play another: ending it is the player's to do, in the game).
  endBattle: boolean;
  /// Why the battle cannot be ended, where that needs saying.
  endBattleWhy: string | null;
}

/// Said beside an auto-restart that is off for the queue (the player's choice of 2026-12-23: its battles are played,
/// and the tool stops after the last). The agent turns it off, and refuses to turn it on (agent/src/queue.ts).
export const restartQueued = 'Off while battles are queued';

/// `queued` is whether any battle is in the queue.
export function offered(now: Situation, queued = false): Offered {
  const { driving, phase } = now, tournament = !!now.status?.tournament;
  return {
    speed: driving, autoRestart: driving && !queued, autoRestartWhy: driving && queued ? restartQueued : null, collection: driving,
    endBattle: driving && !tournament && (phase === 'running' || phase === 'paused'),
    endBattleWhy: driving && tournament ? 'A tournament battle is not ended from here: another takes a ticket' : null,
  };
}

/// What End battle asks before it is sent, for the phone and the Mac alike: what the tool then does
/// (the player's choice of 2026-12-16: home and stop, auto-restart or not).
export const endBattleQuestion = 'The round is over as if the tower had fallen. The game goes to its main menu and the capture stops, even with auto-restart on. A battle you asked for after this one is still started.';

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
  if (status.recogniserFailing) return { tone: 'bad', text: 'Text recognition failing · ' + where };
  return { tone: 'good', text: where };
}

/// What is wrong with the capture, in a sentence that says what comes next; null when nothing is. For both apps.
export function captureTrouble(quiet: number, failing: boolean): { tone: 'warn' | 'bad'; text: string } | null {
  if (failing) return { tone: 'bad', text: 'Text recognition is failing. The capture reads by glyph meanwhile, and starts itself again if it does not come back.' };
  if (quiet >= 2) return { tone: 'bad', text: 'The capture has stalled: no new wave is being read from the game. Look at the game on the Mac: a menu or a box may be in the way.' };
  if (quiet === 1) return { tone: 'warn', text: 'No new wave has been read for a while.' };
  return null;
}

/// Why nothing can be asked of the Mac just now, and what to do about it; null when it can.
/// (Until 2026-12-28 a Mac that slept was said to have no agent running, and the player sent to open TowerCollect on it.)
export function trouble(now: Situation): { title: string; body: string } | null {
  if (now.link === 'disconnected') return { title: 'No connection', body: 'The database can\'t be reached. Check the phone\'s connection.' };
  if (now.link === 'offline' && now.gone === 'quit') return { title: 'Mac offline', body: 'TowerCollect was quit on the Mac, or its phone link was turned off. Open it there to go on.' };
  if (now.link === 'offline' && now.gone === 'lost') return { title: 'Mac offline', body: 'The Mac went to sleep, ran out of battery or lost its network. If only the network went, a capture that was running goes on.' };
  if (now.link === 'offline') return { title: 'Mac offline', body: 'The agent on the Mac is not running. Open TowerCollect on the Mac: it starts the agent.' };
  return null;
}

/// The same in one sentence, for a screen whose header already names the trouble.
export function unreachable(now: Situation): string | null {
  return trouble(now)?.body ?? null;
}
