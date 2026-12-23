import type { RemoteStatus } from '@towercollect/protocol';
import { battleOf, playedWith, queueWords, type QueueEntry } from '@towercollect/protocol/plans';
import { count } from '../blocks/format';
import type { Plans } from '../plans';
import type { RemoteActions } from '../remote';
import { Chevron, Icon, Notice, Panel } from '../ui';

/// The battles to come, in their order (since 2026-12-21): changed, moved, taken out, and gone on with after the
/// queue has stood still. With a battle in hand it stands over them, also when none is queued.
export function Queue({ queue, actions, online, busy, inHand = null, editing = null, onEdit }: {
  queue: Plans['queue']; actions: RemoteActions; online: boolean;
  /// A capture is starting or stopping, or the last thing asked of the queue has yet to be answered.
  busy: boolean;
  /// The run whose battle they come after.
  inHand?: RemoteStatus | null;
  /// The one that is being changed on Start, and how one is taken there.
  editing?: string | null; onEdit: (entry: QueueEntry) => void;
}) {
  const { entries, next, waiting } = queue;
  if (entries.length === 0 && !inHand) return null;
  const last = entries.length - 1;
  // What comes after the last of them. (A tournament goes back to the farm it broke into.)
  const after = entries[last]?.start.kind === 'tournament' ? 'After the tournament the farm goes on.'
    : !inHand ? 'After the last, auto-restart decides.'
    : inHand.autoRestart ? `${entries.length > 0 ? 'After the last' : 'Nothing is queued: when it ends'}, auto-restart goes on with usual battles on its tier.`
    : `${entries.length > 0 ? 'After the last' : 'Nothing is queued: when it ends'}, the tool stops. Auto-restart is off.`;
  return (
    <Panel title="Queue" aside={entries.length === 0 ? 'empty' : entries.length === 1 ? '1 battle' : `${entries.length} battles`} className="queue">
      {waiting && (
        <div className="queue-waits">
          <Notice>The queue waits: {waiting}.</Notice>
          <button type="button" className="button go" disabled={!online || busy} onClick={() => actions.send('queueGo')}>{waiting === 'no capture is running' ? 'Start the queue' : 'Continue'}</button>
        </div>
      )}
      <ol>
        {inHand && (
          <li className="now">
            <i className="dot" />
            <div><span>{inHand.tournament ? 'Tournament' : `${inHand.dissonant ? 'Dissonant ' : ''}Tier ${inHand.tier ?? '?'}`}<em>being recorded</em></span><small>{[inHand.wave != null ? `wave ${count(inHand.wave)}` : null, inHand.cardPreset ? `${inHand.cardPreset} cards` : null].filter(Boolean).join(' · ')}</small></div>
          </li>
        )}
        {entries.map((entry, at) => {
          const name = battleOf(entry.start);
          const move = (to: number) => actions.send('queueMove', { id: entry.id, to });
          return (
            <li key={entry.id} className={entry.id === editing ? 'editing' : undefined}>
              <b>{at + 1}</b>
              <button type="button" className="entry" aria-label={`change ${name}`} aria-pressed={entry.id === editing} title="Change it" disabled={!online || busy} onClick={() => onEdit(entry)}>
                <span>{name}{entry.id === editing ? <em>being changed</em> : entry.id === next && !waiting && <em>next battle</em>}</span><small>{playedWith(entry.start).join(' · ') || 'as the run stands'}</small>
              </button>
              <button type="button" className="icon-button" aria-label={`${name} earlier`} title="Earlier" disabled={!online || busy || at === 0} onClick={() => move(at - 1)}><Icon name="up" /></button>
              <button type="button" className="icon-button" aria-label={`${name} later`} title="Later" disabled={!online || busy || at === last} onClick={() => move(at + 1)}><Icon name="down" /></button>
              <button type="button" className="icon-button" aria-label={`take ${name} out`} title="Take out" disabled={!online || busy} onClick={() => actions.send('queueRemove', { id: entry.id })}><Icon name="close" /></button>
            </li>
          );
        })}
      </ol>
      <p className="note">{entries.length > 0 && 'Each starts when the battle before it ends: none is ended early. Press one to change it. '}{after}</p>
    </Panel>
  );
}

/// The queue in a line, wherever the run is watched: "Next: Tier 9 · 2 more", or that it waits. A press opens Start.
export function NextUp({ queue, onOpen }: { queue: Plans['queue']; onOpen: () => void }) {
  const words = queueWords(queue);
  if (!words) return null;
  return (
    <button type="button" className={'next-up' + (queue.waiting ? ' waits' : '')} onClick={onOpen} title={queue.waiting ? `The queue waits: ${queue.waiting}. Open Start to go on with it` : 'The queue of battles, on Start'}>
      <i className="dot" /><span>{queue.waiting ? `Queue waits · ${words}` : words}</span><Chevron />
    </button>
  );
}
