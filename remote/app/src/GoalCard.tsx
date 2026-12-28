// What the coins are being saved for (since 2026-12-21): its name, how much of it is there, and between which days it
// is likely reached, by a good stretch of days and by a lean one. The agent works the days out on the Mac. A phone is
// told the name and the days alone: how much is there would say what is in hand, which no database is told.

import { useState } from 'react';
import { longestName, type GoalStanding } from '@towercollect/protocol/plans';
import { figure, figureRead } from './blocks/format';
import type { RemoteActions } from './remote';
import { ConfirmButton, Sheet } from './ui';

const dayOf = (at: number) => new Date(at).toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' });

/// The days a goal is likely reached, or why none can be said.
export function goalWhen(goal: GoalStanding): string {
  if (goal.reached) return 'The coins are in hand.';
  if (goal.from == null && goal.to == null) return 'No day can be said until the game\'s export has the coins in hand and a few runs are recorded.';
  if (goal.from == null || goal.to == null) return `Around ${dayOf((goal.from ?? goal.to)!)} at the earliest.`;
  const from = dayOf(goal.from), to = dayOf(goal.to);
  return from === to ? `Likely on ${from}.` : `Likely between ${from} and ${to}.`;
}

export function GoalCard({ goal, actions, online, title }: { goal: GoalStanding | null; actions: RemoteActions; online: boolean; title?: string }) {
  const [open, setOpen] = useState(false);
  const [name, setName] = useState(''), [coins, setCoins] = useState('');
  const asked = figureRead(coins.replace(/\s+/g, '').replace(/[kmbt]$/, (letter) => letter.toUpperCase()));
  const edit = () => { setName(goal?.name ?? ''); setCoins(goal?.coins ? figure(goal.coins) : ''); setOpen(true); };
  const save = () => {
    if (!asked) return;
    // A goal whose figure was left as the field was filled in keeps the coins it has: the field writes them to two
    // decimals, and a goal renamed was saved as that (86,812,345,678 as 86.81B, reached 2.3M early; until 2026-12-27).
    const kept = goal?.coins && coins === figure(goal.coins) ? goal.coins : asked;
    actions.send('setGoal', { goal: { name: name.trim().slice(0, longestName) || `${figure(asked)} coins`, coins: kept } });
    setOpen(false);
  };
  return (
    <section className={'card goal' + (goal?.reached ? ' reached' : '')} aria-label="what you are saving for">
      {title && <h3>{title}</h3>}
      <div className="goal-head">
        <div>
          <b>{goal ? goal.name : 'Nothing to save for yet'}</b>
          <small>{goal ? goalWhen(goal) : 'Name a number of coins, and the day you are likely to have them is worked out.'}</small>
        </div>
        <span className="goal-buttons">
          <button type="button" className="button small" disabled={!online} onClick={edit}>{goal ? 'Change' : 'Set a goal'}</button>
          {goal && <ConfirmButton label="Clear" className="small quiet" disabled={!online} question={`Stop saving for ${goal.name}? Nothing is spent or lost.`} confirm="Clear it" onConfirm={() => actions.send('setGoal', {})} />}
        </span>
      </div>
      {goal?.part != null && goal.coins != null && (
        <div className="goal-bar">
          <span role="progressbar" aria-label="coins there" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.floor(goal.part * 100)}><i style={{ width: `${goal.part * 100}%` }} /></span>
          <small><b>{Math.floor(goal.part * 100)}%</b> of {figure(goal.coins)} coins</small>
        </div>
      )}
      <Sheet open={open} onClose={() => setOpen(false)} label="A goal">
        <h3>{goal ? 'Change the goal' : 'Set a goal'}</h3>
        <p>The coins in hand count towards it. Spending them moves the day back.</p>
        <form onSubmit={(event) => { event.preventDefault(); save(); }}>
          <label className="field"><span>Coins</span><input data-autofocus value={coins} inputMode="text" placeholder="120B" aria-invalid={coins !== '' && !asked} onChange={(event) => setCoins(event.target.value)} /></label>
          {coins !== '' && !asked && <p className="note warn">Write it as the game does: 850M, 120B or 1.5T.</p>}
          <label className="field"><span>What for</span><input value={name} maxLength={longestName} placeholder="Golden Tower Duration 20" onChange={(event) => setName(event.target.value)} /></label>
          <div className="sheet-buttons">
            <button type="button" className="button" onClick={() => setOpen(false)}>Cancel</button>
            <button type="submit" className="button solid go" disabled={!asked}>Save</button>
          </div>
        </form>
      </Sheet>
    </section>
  );
}
