import { useEffect, useState } from 'react';
import { battleOf, longestName, mostSetups, playedWith, type SetupStart, type StartSetup } from '@towercollect/protocol/plans';
import { planId, standsAt } from '../plans';
import type { RemoteActions } from '../remote';
import { ConfirmButton, Sheet } from '../ui';

/// The saved setups over Start (since 2026-12-21): one press fills the screen in as it was saved, and nothing is
/// started until the button below is. The one picked says what it is, and is saved again, renamed or taken away here.
export function Setups({ setups, now, picked, onPick, actions, online }: {
  setups: StartSetup[];
  /// What the screen stands at.
  now: SetupStart;
  picked: string | null; onPick: (setup: StartSetup | null) => void;
  actions: RemoteActions; online: boolean;
}) {
  const [naming, setNaming] = useState<StartSetup | null>(null);
  const [name, setName] = useState('');
  useEffect(() => { if (naming) setName(naming.name); }, [naming]);
  const chosen = setups.find((each) => each.id === picked) ?? null;
  const changed = chosen !== null && !standsAt(chosen.start, now);
  const save = (setup: StartSetup) => actions.send('saveSetup', { setup });
  const keep = () => {
    if (!naming || name.trim() === '') return;
    const setup = { ...naming, name: name.trim().slice(0, longestName) };
    save(setup);
    onPick(setup);
    setNaming(null);
  };
  return (
    <section className="setups" aria-label="saved setups">
      <div className="setups-row">
        {setups.map((each) => (
          <button key={each.id} type="button" className={'chip' + (each.id === picked ? ' on' : '')} aria-pressed={each.id === picked} title={[battleOf(each.start), ...playedWith(each.start)].join(' · ')} onClick={() => onPick(each.id === picked && !changed ? null : each)}>{each.name}</button>
        ))}
        <button type="button" className="chip add" disabled={!online || setups.length >= mostSetups} title={setups.length >= mostSetups ? `${mostSetups} are kept at the most` : undefined} onClick={() => setNaming({ id: planId(), name: '', start: now })}>+ Save as a setup</button>
      </div>
      {chosen && (
        <div className="setups-picked">
          <p className="note">{changed ? `Changed since it was saved as ${chosen.name}.` : [battleOf(chosen.start), ...playedWith(chosen.start)].join(' · ')}</p>
          {changed && <button type="button" className="button small" disabled={!online} onClick={() => save({ ...chosen, start: now })}>Save changes</button>}
          <button type="button" className="button small quiet" disabled={!online} onClick={() => setNaming(chosen)}>Rename</button>
          <ConfirmButton label="Delete" title={`Delete ${chosen.name}`} className="small quiet" disabled={!online} question="The setup is taken away on every device. Nothing it started is touched." confirm="Delete" tone="bad" onConfirm={() => { actions.send('removeSetup', { id: chosen.id }); onPick(null); }} />
        </div>
      )}
      <Sheet open={naming !== null} onClose={() => setNaming(null)} label="Save as a setup">
        <h3>{naming && setups.some((each) => each.id === naming.id) ? 'Rename the setup' : 'Save as a setup'}</h3>
        {naming && <p>{[battleOf(naming.start), ...playedWith(naming.start), naming.start.on ? 'auto-restart' : 'one battle'].join(' · ')}</p>}
        <form onSubmit={(event) => { event.preventDefault(); keep(); }}>
          <label className="field"><span>Name</span><input data-autofocus value={name} maxLength={longestName} placeholder="Night farm" onChange={(event) => setName(event.target.value)} /></label>
          <div className="sheet-buttons">
            <button type="button" className="button" onClick={() => setNaming(null)}>Cancel</button>
            <button type="submit" className="button solid go" disabled={name.trim() === ''}>Save</button>
          </div>
        </form>
      </Sheet>
    </section>
  );
}
