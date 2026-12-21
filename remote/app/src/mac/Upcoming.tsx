// What comes next, in one place: a list by the clock of what is due in the week, the lab slots and what follows
// in each, the next moves, and what opens next. Until 2026-12-17 the labs and the next moves stood folded
// in the dashboard's side column, under the run in hand, and nothing said what follows a lab.

import { Fragment, useEffect, useState } from 'react';
import { hasMoves, LabSlots, left, Moves, Unlocks } from '../account';
import { useRemote } from '../remote';
import { startOn } from '../screens/Start';
import { situation } from '../standing';
import { EmptyState, Notice } from '../ui';
import { comingUp, dayAhead, type BattleEnding } from '../upcoming';
import { timeOf, whenOf } from './clock';
import { kindWords, tabOf, usualEnd, type Kind } from './runs';

/// An export older than this is said to be: the game writes one every five minutes while it is open.
const oldMs = 60 * 60_000;

export function Upcoming({ onStart, onSetup }: { onStart: () => void; onSetup?: () => void }) {
  const { data } = useRemote();
  const [now, setNow] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(timer); }, []);
  const account = data.catalog?.account, standing = data.catalog?.tournament;
  // The battle in hand, where others like it say when it ends. (Paused, it ends when it is let go on.)
  const { status, phase } = situation(data);
  const kind: Kind = status?.tournament ? { kind: 'tournament' } : status?.dissonant ? { kind: 'dissonant', tab: tabOf(status.dissonant) } : { kind: 'battle' };
  const end = status && phase === 'running' ? usualEnd(data.history, { tier: status.tier, kind, cardPreset: status.cardPreset, wave: status.wave }) : null;
  const battle: BattleEnding | null = end ? { ...end, words: kindWords(kind, status!.tier ?? null, 'plain') } : null;
  const coming = comingUp({ account, battle, standing, now });
  // The tournament to enter next: the one open, or the first to open.
  const toEnter = coming.find((each) => each.kind === 'tournament' && each.detail !== 'you have entered it');
  return (
    <div className="mac-upcoming">
      {!account ? (
        <Notice tone="info">
          The labs and next moves come from the game's export, and none has been read yet. The game writes one every few minutes while it is open on this Mac with External Tools Export on.
          {onSetup && <> <button type="button" className="button small" onClick={onSetup}>See Setup</button></>}
        </Notice>
      ) : now - account.exportedAt > oldMs && (
        <Notice tone="warn">The labs and next moves are as of {whenOf(account.exportedAt, now)}: the game has written no export since.</Notice>
      )}
      <div className="mac-upcoming-columns">
        <div>
          <div><h3 className="mac-section">Coming up</h3><section className="card mac-coming" aria-label="coming up">
            {coming.length === 0 ? <EmptyState compact>Nothing is due in the next seven days.</EmptyState> : (
              <ol>
                {coming.map((each, index) => {
                  const dayOf = (one: typeof each) => (one.due ? 'Do now' : dayAhead(one.at, now)), day = dayOf(each);
                  return (
                    <Fragment key={`${each.kind} ${each.title} ${each.due ? '' : each.at}`}>
                      {(index === 0 || dayOf(coming[index - 1]) !== day) && <li className="day"><h4>{day}</h4></li>}
                      <li className={`coming-${each.kind}`}>
                        {each.due ? <i aria-hidden="true">now</i> : <time dateTime={new Date(each.at).toISOString()}>{each.about && <small>about</small>}{timeOf(each.at)}</time>}
                        <div><b>{each.title}</b>{each.detail && <small>{each.detail}</small>}
                          {each === toEnter && <button type="button" className="button small" onClick={() => { startOn('tournament'); onStart(); }}>Open it in Start</button>}
                        </div>
                        {!each.due && <span>in {left(each.at - now)}</span>}
                      </li>
                    </Fragment>
                  );
                })}
              </ol>
            )}
          </section></div>
          {account && (account.labs ?? []).length > 0 && <div><h3 className="mac-section">Labs</h3><LabSlots account={account} now={now} /></div>}
        </div>
        {account && (hasMoves(account) || (account.unlocks ?? []).length > 0) && (
          <div>
            {hasMoves(account) && <div><h3 className="mac-section">Next moves</h3><Moves account={account} now={now} /></div>}
            {(account.unlocks ?? []).length > 0 && <div><h3 className="mac-section">To unlock</h3><section className="card labs" aria-label="what opens next"><Unlocks account={account} standing={standing} /></section></div>}
          </div>
        )}
      </div>
    </div>
  );
}
