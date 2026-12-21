import { battleOf, playedWith, queueWords } from '@towercollect/protocol/plans';
import type { Plans } from '../plans';
import type { RemoteActions } from '../remote';
import { Chevron, Icon, Notice, Panel } from '../ui';

/// The battles to come, in their order (since 2026-12-21): moved, taken out, and gone on with after the queue
/// has stood still.
export function Queue({ queue, actions, online, busy }: {
  queue: Plans['queue']; actions: RemoteActions; online: boolean;
  /// A capture is starting or stopping, or the last thing asked of the queue has yet to be answered.
  busy: boolean;
}) {
  const { entries, next, waiting } = queue;
  if (entries.length === 0) return null;
  const last = entries.length - 1;
  return (
    <Panel title="Queue" aside={entries.length === 1 ? '1 battle' : `${entries.length} battles`} className="queue">
      {waiting && (
        <div className="queue-waits">
          <Notice>The queue waits: {waiting}.</Notice>
          <button type="button" className="button go" disabled={!online || busy} onClick={() => actions.send('queueGo')}>{waiting === 'no capture is running' ? 'Start the queue' : 'Continue'}</button>
        </div>
      )}
      <ol>
        {entries.map((entry, at) => {
          const name = battleOf(entry.start);
          const move = (to: number) => actions.send('queueMove', { id: entry.id, to });
          return (
            <li key={entry.id}>
              <b>{at + 1}</b>
              <div><span>{name}{entry.id === next && !waiting && <em>next battle</em>}</span><small>{playedWith(entry.start).join(' · ') || 'as the run stands'}</small></div>
              <button type="button" className="icon-button" aria-label={`${name} earlier`} title="Earlier" disabled={!online || busy || at === 0} onClick={() => move(at - 1)}><Icon name="up" /></button>
              <button type="button" className="icon-button" aria-label={`${name} later`} title="Later" disabled={!online || busy || at === last} onClick={() => move(at + 1)}><Icon name="down" /></button>
              <button type="button" className="icon-button" aria-label={`take ${name} out`} title="Take out" disabled={!online || busy} onClick={() => actions.send('queueRemove', { id: entry.id })}><Icon name="close" /></button>
            </li>
          );
        })}
      </ol>
      <p className="note">Each starts when the battle before it ends: none is ended early. After the last, auto-restart decides.</p>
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
