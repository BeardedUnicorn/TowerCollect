// The Mac app's setup screen: each thing a capture needs from this Mac, whether it is there, and
// a way to it. The checks are the app's own (mac_setup.rs), made again every two seconds while the
// screen shows, so a switch turned on in System Settings shows here at once.

import { useState, type ReactNode } from 'react';
import { Chevron, ConfirmButton, Icon } from '../ui';
import { logClock } from './clock';
import { ageWords, stepStates, type SetupActions, type SetupState, type StepId, type StepState } from './permissions';

const marks: Record<StepState, string> = { ok: '✓', needed: '!', warn: '?', off: '–' };
const stateWords: Record<StepState, string> = { ok: 'Ready', needed: 'Needed', warn: 'Check', off: 'Not in use' };

/// A step. One that is ready is a single row: its name, what was found, and that it is ready;
/// its name opens the rest (why it is needed). One that needs something is open, with the ways to it.
function Step({ n, id, state, title, why, result, children }: { n: number; id: StepId; state: StepState; title: string; why: string; result?: ReactNode; children?: ReactNode }) {
  const [open, setOpen] = useState(false);
  const ready = state === 'ok';
  const folded = ready && !open;
  return (
    <li className={'setup-step ' + state + (folded ? ' folded' : '')} data-step={id}>
      <span className="setup-mark" aria-hidden="true">{ready ? <Icon name="check" /> : n}</span>
      <div className="setup-text">
        <div className="setup-row">
          <h3>{ready ? <button type="button" aria-expanded={open} onClick={() => setOpen(!open)}>{title}</button> : title}</h3>
          {ready && result && <span className="setup-result">{result}</span>}
          <em className={'setup-state ' + state}>{state === 'needed' ? marks.needed + ' ' : ''}{stateWords[state]}</em>
          {ready && <Chevron down />}
        </div>
        {!folded && <p className="note">{why}</p>}
        {!folded && children}
      </div>
    </li>
  );
}

function Buttons({ children }: { children: ReactNode }) {
  return <div className="setup-buttons">{children}</div>;
}

export function Setup({ state, failed, checkedAt, actions, onCheck, onDone }: {
  state: SetupState | null; failed: string | null; checkedAt: number | null; actions: SetupActions; onCheck: () => void; onDone?: () => void;
}) {
  const [said, setSaid] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const act = (work: () => Promise<unknown>, after?: string) => async () => {
    setBusy(true);
    try {
      await work();
      if (after) setSaid(after);
    } catch (problem) {
      setSaid(String(problem));
    } finally {
      setBusy(false);
      onCheck();
    }
  };
  if (!state) {
    return (
      <div className="mac-setup">
        <header className="setup-head"><h2>Set up TowerCollect on this Mac</h2><p className="note">{failed ?? 'Checking…'}</p></header>
      </div>
    );
  }
  const steps = stepStates(state);
  // Every step listed is counted: the capture's own is listed only while one runs.
  const counted: StepId[] = ['screen', 'accessibility', 'data', 'agent', ...(steps.capture === 'off' ? [] : ['capture' as const]), 'game', 'tools'];
  const ready = counted.filter((id) => steps[id] === 'ok').length;
  const allReady = counted.every((id) => steps[id] !== 'needed') && steps.capture !== 'needed';
  const settings = (pane: 'screen' | 'accessibility' | 'disk', label = 'Open System Settings') => (
    <button type="button" className="button" disabled={busy} onClick={act(() => actions.open(pane))}>{label}</button>
  );
  const listed = <>Find <b>TowerCollect</b> in the list and turn it on; if it is not there, add it with <b>+</b> (it is in the folder you opened it from).</>;
  return (
    <div className="mac-setup">
      <header className="setup-head">
        <div>
          <h2>Set up TowerCollect on this Mac</h2>
          <p className="note">TowerCollect watches The Tower and taps in it for you. macOS asks you to allow that, once. Each step below is checked again as you go.</p>
        </div>
        <div className={'setup-count' + (allReady ? ' done' : '')}>
          <b>{ready} of {counted.length}</b>
          <span>{allReady ? 'ready' : 'steps ready'}</span>
        </div>
      </header>
      {said && <p className="setup-said" role="status">{said}</p>}
      <ol className="setup-steps">
        <Step n={1} id="screen" state={steps.screen} title="Screen Recording" result="Allowed."
          why="To read the game, TowerCollect films its window: the waves, the enemies, the stats.">
          {steps.screen !== 'ok' && (
            <>
              <p className="setup-how">Turn TowerCollect on under <b>Privacy &amp; Security → Screen Recording</b>. {listed} macOS then asks to quit and reopen TowerCollect: let it, or use <b>Reopen TowerCollect</b> here.</p>
              <Buttons>
                <button type="button" className="button solid" disabled={busy} onClick={act(() => actions.ask('screen'))}>Ask macOS</button>
                {settings('screen')}
                <button type="button" className="button" disabled={busy} onClick={act(() => actions.relaunch())}>Reopen TowerCollect</button>
              </Buttons>
            </>
          )}
        </Step>
        <Step n={2} id="accessibility" state={steps.accessibility} title="Accessibility" result="Allowed."
          why="To play for you, TowerCollect taps in the game in the background: it pauses it, opens its stats, buys upgrades and starts battles.">
          {steps.accessibility !== 'ok' && (
            <>
              <p className="setup-how">Turn TowerCollect on under <b>Privacy &amp; Security → Accessibility</b>. {listed}</p>
              <Buttons>
                <button type="button" className="button solid" disabled={busy} onClick={act(() => actions.ask('accessibility'))}>Ask macOS</button>
                {settings('accessibility')}
              </Buttons>
            </>
          )}
        </Step>
        <Step n={3} id="data" state={steps.data} title="The game's data" result={`Read. The game last wrote it ${ageWords(state.exportAgeSeconds)}.`}
          why="Every five minutes The Tower writes an export of your account (the card preset in use, the workshop's levels, the game's version). It is kept in the game's own folder, so macOS treats it as another app's data.">
          {state.gameData === 'refused' && (
            <>
              <p className="setup-how">macOS is refusing it. Turn TowerCollect on under <b>Privacy &amp; Security → Full Disk Access</b> (or <b>App Data</b>, if your Mac lists it). {listed}</p>
              <Buttons>
                {settings('disk', 'Open Full Disk Access')}
                <button type="button" className="button" disabled={busy} onClick={act(() => actions.ask('data'))}>Try reading it again</button>
              </Buttons>
            </>
          )}
          {state.gameData === 'missing' && (
            <p className="setup-how">No export yet. {state.gameRunning ? 'The Tower is open: it writes one within five minutes.' : 'Open The Tower and leave it running: it writes one within five minutes.'}</p>
          )}
        </Step>
        <Step n={4} id="agent" state={steps.agent} title="The agent runs as part of TowerCollect" result={`Started here${state.agentPid ? ` (process ${state.agentPid})` : ''}.`}
          why="The agent starts the captures. A capture gets the permissions above only when the agent was started by this TowerCollect, the one that is open now.">
          {state.agent === 'elsewhere' && (
            <>
              <p className="setup-how">
                The agent running now was started {state.agentBy === 'node' || !state.agentBy ? 'outside this TowerCollect (by a TowerCollect that has since quit, or by a terminal)' : `by ${state.agentBy}`}, so its captures have none of the permissions above, whatever System Settings shows.
                Restart it here. A capture that is running goes on until it ends.
              </p>
              <Buttons>
                <ConfirmButton label="Restart the agent here" className="solid" question="Stop the agent that is running and start one as part of TowerCollect? A capture that is running goes on until it ends; the next one starts with these permissions." confirm="Restart the agent" onConfirm={act(() => actions.restartAgent(), 'The agent was started again, as part of TowerCollect.')} />
              </Buttons>
            </>
          )}
          {state.agent === 'none' && <p className="setup-how">No agent is running yet. TowerCollect starts one by itself in a moment.</p>}
          {state.agent === 'unknown' && <p className="setup-how">macOS did not say who the agent belongs to.</p>}
        </Step>
        {steps.capture !== 'off' && (
          <Step n={5} id="capture" state={steps.capture} title="The capture running now" result="Started with these permissions."
            why="A capture keeps the permissions it started with.">
            {state.capture !== 'here' && <p className="setup-how">It was started without these permissions. Stop it, and start it again from <b>Start</b> once the steps above are ready.</p>}
          </Step>
        )}
        <Step n={steps.capture !== 'off' ? 6 : 5} id="game" state={steps.game} title="The Tower is installed" result={state.gameRunning ? 'Installed, and open now.' : 'Installed.'}
          why="TowerCollect opens the game when you start a battle from here or from your phone.">
          {!state.gameInstalled && <p className="setup-how">The Tower was not found. Install it from the App Store, and open it once.</p>}
        </Step>
        <Step n={steps.capture !== 'off' ? 7 : 6} id="tools" state={steps.tools} title="TowerCollect's folder and tools" result="The folder, Node.js and Swift are found."
          why="The agent and the capture run from the TowerCollect folder, with Node.js and Swift.">
          <dl className="setup-tools">
            <div><dt>Folder</dt><dd className={state.repoOk ? 'ok' : 'bad'}>{state.repo}{state.repoOk ? '' : ' (not found: run pnpm install there, or name the folder in mac-app.json)'}</dd></div>
            <div><dt>Node.js</dt><dd className={state.node ? 'ok' : 'bad'}>{state.node ? 'found' : 'not found: brew install node'}</dd></div>
            <div><dt>Swift</dt><dd className={state.swift ? 'ok' : 'bad'}>{state.swift ? 'found' : 'not found: install Xcode, or xcode-select --install'}</dd></div>
          </dl>
        </Step>
      </ol>
      <footer className="setup-foot">
        <div>
          <h3>Turned on, but still shown as needed?</h3>
          <p className="note">An entry left in System Settings by an older copy of TowerCollect can show as on and count for nothing. Clear TowerCollect's entries, then turn each on again: macOS lists the copy that is open now.</p>
        </div>
        <Buttons>
          <ConfirmButton label="Clear TowerCollect's entries" question="Remove TowerCollect from Screen Recording, Accessibility and Full Disk Access, so it can be turned on again? Nothing else is changed." confirm="Clear them" onConfirm={act(() => actions.reset(), 'TowerCollect’s entries were cleared. Turn each permission on again: use Ask macOS, or Open System Settings.')} />
          <button type="button" className="button" disabled={busy} onClick={onCheck}>Check again</button>
          {allReady && onDone && <button type="button" className="button solid" onClick={onDone}>Done</button>}
        </Buttons>
        {checkedAt && <small className="setup-checked">Checked {logClock(checkedAt)} · {state.bundleId}</small>}
      </footer>
    </div>
  );
}
