import type { RemoteStatus } from '@towercollect/protocol';
import { battleOf, playedWith, queueBehindStart, queueWords, type QueueEntry } from '@towercollect/protocol/plans';
import { count } from '../blocks/format';
import type { Plans } from '../plans';
import { useRemote, waitingFor, type RemoteActions } from '../remote';
import { situation } from '../standing';
import { Chevron, ConfirmButton, Icon, Notice, Panel, PlayIcon } from '../ui';

/// Why the queue waits, as a sentence: the agent writes it so (since 2026-12-24), but for the one this goes by to word its button.
const said = (why: string) => why[0].toUpperCase() + why.slice(1);

/// The battles to come, in their order (since 2026-12-21): changed, moved, taken out, and gone on with after the
/// queue has stood still. With a battle in hand it stands over them, also when none is queued.
export function Queue({ queue, actions, online, busy, attached, inHand = null, editing = null, onEdit }: {
  queue: Plans['queue']; actions: RemoteActions; online: boolean;
  /// A capture is starting or stopping, or the last thing asked of the queue has yet to be answered.
  busy: boolean;
  /// A capture has the game: Continue hands it the next battle. With none, the button starts one, and says so
  /// (since 2026-12-24; until then it went by the words of why the queue waits, and after "the capture ended"
  /// said Continue for what builds the capture and opens the game).
  attached: boolean;
  /// The run whose battle they come after.
  inHand?: RemoteStatus | null;
  /// The one that is being changed on Start, and how one is taken there.
  editing?: string | null; onEdit: (entry: QueueEntry) => void;
}) {
  const { entries, next, waiting } = queue;
  if (entries.length === 0 && !inHand) return null;
  const last = entries.length - 1;
  // What comes after the last of them: nothing, as auto-restart is off while battles are queued (since 2026-12-23).
  // (From a tournament the tool goes back to the farm it broke into, for a battle. One that is entered first of all broke into none.)
  const after = entries.length === 0 ? `Nothing is queued: when it ends, ${inHand?.autoRestart ? 'auto-restart goes on with usual battles on its tier.' : 'the capture stops. Auto-restart is off.'}`
    : entries[last].start.kind === 'tournament' && (inHand || last > 0) ? 'After the tournament the farm has one more battle, and the capture stops: auto-restart is off while battles are queued.'
    : 'After the last, the capture stops: auto-restart is off while battles are queued.';
  return (
    <Panel title="Queue" aside={entries.length === 0 ? 'empty' : entries.length === 1 ? '1 battle' : `${entries.length} battles`} className="queue">
      {waiting && (
        <div className="queue-waits">
          <Notice>The queue is waiting. {said(waiting)}.</Notice>
          <button type="button" className="button go" disabled={!online || busy} onClick={() => actions.send('queueGo')}>{attached ? 'Continue' : 'Start the queue'}</button>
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
              {/* (Asked first since 2026-12-28: it stands beside Later, and what was queued with a battle is gone with it.) */}
              <ConfirmButton
                label={<Icon name="close" />} named={`take ${name} out`} title={`Take ${name} out?`} className="out" tone="bad" disabled={!online || busy}
                question="It is not played, and what it was to be played with is not kept." confirm="Take it out" onConfirm={() => actions.send('queueRemove', { id: entry.id, name })}
              />
            </li>
          );
        })}
      </ol>
      <p className="note">{entries.length > 0 && 'Each starts when the battle before it ends: none is ended early. Press one to change it. '}{after}</p>
    </Panel>
  );
}

/// What starts a run where it is said that none is on (Live, and the Mac's dashboard): the queue first, where one waits
/// (since 2026-12-28; until then only "Start a run", with the queue's own button far down Start), and Start.
export function StartAgain({ queue, onStart, className }: { queue: Plans['queue']; onStart: () => void; className?: string }) {
  const { data, actions } = useRemote();
  const waits = queue.waiting != null && queue.entries.length > 0, busy = waitingFor(data.commands, 'queueGo');
  return (
    <>
      {waits && (
        <button type="button" className={'button go' + (className ? ' ' + className : '') + (busy ? ' busy' : '')} disabled={!situation(data).online || busy} aria-busy={busy || undefined} onClick={() => actions.send('queueGo')}>
          <PlayIcon />{busy ? 'Starting the queue…' : 'Start the queue'}
        </button>
      )}
      <button type="button" className={'button' + (waits ? '' : ' solid') + (className ? ' ' + className : '')} onClick={onStart}>{!waits && <PlayIcon />}Start a run</button>
    </>
  );
}

/// The queue in a line, wherever the run is watched: "Next: Tier 9 · 2 more", or that it waits. A press opens Start.
/// `status` is the run in hand's, for a battle asked for from Start that comes before the queue's first.
/// `on` is whether a capture is known to be under way: only then is the first of them next, with a green dot. With the
/// Mac out of reach, or nothing running, they are queued and no more is said (since 2026-12-28).
export function NextUp({ queue, status, on, onOpen }: { queue: Plans['queue']; status?: { startNext?: boolean | null } | null; on: boolean; onOpen: () => void }) {
  const next = queueWords(queue, queueBehindStart(queue, status));
  if (!next) return null;
  const words = on || queue.waiting ? next : next.replace(/^Next:/, 'Queued:');
  return (
    <button type="button" className={'next-up' + (queue.waiting ? ' waits' : on ? '' : ' off')} onClick={onOpen} title={queue.waiting ? `The queue is waiting. ${said(queue.waiting)}. Open Start to go on with it` : 'The queue of battles, on Start'}>
      <i className="dot" /><span>{queue.waiting ? `Queue waits · ${words}` : words}</span><Chevron />
    </button>
  );
}
