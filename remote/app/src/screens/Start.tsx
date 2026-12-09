import { useEffect, useState } from 'react';
import type { CommandArgs, DissonantChoice } from '@towercollect/protocol';
import { useRemote } from '../remote';
import { ConfirmButton, Panel, Stepper, Switch } from '../ui';

const kindKey = 'towercollect.dissonant';
const tabs: Array<{ id: DissonantChoice; label: string; boost?: string }> = [
  { id: 'keep', label: 'As last time' },
  { id: 'attack', label: 'Attack', boost: 'damage' },
  { id: 'defense', label: 'Defense', boost: 'health' },
  { id: 'utility', label: 'Utility', boost: 'coins' },
  { id: 'weapons', label: 'Ultimate Weapons', boost: 'UW damage' },
];

export function Start() {
  const { data, actions } = useRemote();
  const { agent, status, catalog } = data;
  const online = !!agent?.online && data.connected;
  const running = online && (agent?.capture === 'running' || agent?.capture === 'starting');
  const [tier, setTier] = useState(catalog?.tier ?? status?.tier ?? 1);
  const [touched, setTouched] = useState(false);
  useEffect(() => { if (!touched && (catalog?.tier ?? status?.tier) != null) setTier((catalog?.tier ?? status?.tier)!); }, [catalog?.tier, status?.tier, touched]);
  const [autoRestart, setAutoRestart] = useState(status?.autoRestart ?? true);
  const [monitorOn, setMonitorOn] = useState(false);
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  // The kind of run, and the tab a Dissonant run goes without: as they were last chosen here.
  const [dissonant, setDissonant] = useState<DissonantChoice | null>(() => (localStorage.getItem(kindKey) as DissonantChoice | null) || null);
  const choose = (kind: DissonantChoice | null) => {
    setDissonant(kind);
    if (kind) localStorage.setItem(kindKey, kind); else localStorage.removeItem(kindKey);
  };
  const args: CommandArgs = { tier, on: autoRestart, speed, ...(dissonant ? { dissonant } : {}) };
  const what = dissonant ? 'a Dissonant run' : 'a battle';
  const without = dissonant && dissonant !== 'keep' ? `, with ${tabs.find((each) => each.id === dissonant)!.label} disabled` : dissonant ? ', with the tab the game last had disabled' : '';

  const reason = !data.connected ? 'No connection to the database.'
    : !online ? 'The Mac agent is offline: start it on the Mac (pnpm agent) to start runs from here.'
    : agent?.capture === 'stopping' ? 'The capture is stopping: wait for it to end.'
    : status?.tournament && running ? 'A tournament battle is in hand: it is not ended from here.'
    : null;

  return (
    <div className="screen">
      <Panel title="Start a run">
        <div className="tier-pick">
          <label>Tier</label>
          <Stepper label="tier" value={tier} min={1} max={99} step={1} onChange={(value) => { setTier(value); setTouched(true); }} />
          <div className="tier-quick">
            {[-5, +5].map((by) => (
              <button key={by} type="button" className="chip" onClick={() => { setTier(Math.min(99, Math.max(1, tier + by))); setTouched(true); }}>{by > 0 ? '+' : ''}{by}</button>
            ))}
            {catalog?.tier != null && catalog.tier !== tier && (
              <button type="button" className="chip" onClick={() => { setTier(catalog.tier!); setTouched(true); }}>last: {catalog.tier}</button>
            )}
          </div>
        </div>
        <div className="setting kind">
          <div><label>Kind of run</label><small>{dissonant ? 'one upgrade tab is disabled, for a boost' : 'the main menu\'s BATTLE'}</small></div>
          <div className="segments" role="group" aria-label="kind of run">
            <button type="button" className={!dissonant ? 'on' : ''} aria-pressed={!dissonant} onClick={() => choose(null)}>Normal</button>
            <button type="button" className={dissonant ? 'on' : ''} aria-pressed={!!dissonant} onClick={() => choose(dissonant ?? 'keep')}>Dissonant</button>
          </div>
        </div>
        {dissonant && (
          <div className="disable" role="group" aria-label="tab to disable">
            {tabs.map((each) => (
              <button key={each.id} type="button" className={'chip' + (dissonant === each.id ? ' on' : '')} aria-pressed={dissonant === each.id} onClick={() => choose(each.id)}>
                {each.label}{each.boost && <small>{each.boost}</small>}
              </button>
            ))}
          </div>
        )}
        <div className="setting">
          <div><label>Auto-restart</label><small>{dissonant ? 'start the same kind again each time a battle ends' : 'retry the tier each time a battle ends'}</small></div>
          <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
        </div>
        <div className="setting">
          <div><label>Game speed</label><small>what the tool sets the game to</small></div>
          <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={(value) => 'x' + value.toFixed(1)} />
        </div>
        {reason && <p className="reason">{reason}</p>}
        {!reason && running && <p className="summary">The battle in hand is ended (paused, then Surrender), and {what} is started on <b>Tier {tier}</b>{without} from the main menu at x{speed.toFixed(1)}{autoRestart ? ', retried each time it ends' : ''}.</p>}
        {!reason && !running && <p className="summary">The Mac opens the game if it is closed, starts a capture, picks <b>Tier {tier}</b> on the main menu and starts {what}{without}, at x{speed.toFixed(1)}{autoRestart ? ', retried each time it ends' : ''}.</p>}
        <div className="start-button">
          {running ? (
            <ConfirmButton
              label={`End battle, start ${dissonant ? "Dissonant " : ""}Tier ${tier}`} tone="warn" disabled={!!reason}
              question={`End the battle in hand and start ${what} on Tier ${tier}?`} confirm={`Start Tier ${tier}`}
              onConfirm={() => actions.send('startRun', args)}
            />
          ) : (
            <button type="button" className="button solid big" disabled={!!reason} onClick={() => actions.send('startRun', args)}>Start {dissonant ? 'Dissonant ' : ''}on Tier {tier}</button>
          )}
        </div>
      </Panel>

      {!running && (
        <Panel title="Monitor the battle in hand">
          <p className="note">Takes over the battle the game is already in, without ending or restarting it, and keeps the game's speed. From there it is a full capture: it records every wave, collects the ad gem and floating gems, taps Demon Mode after Second Wind when the cards in use have both, and buys upgrades by the upgrade preset.</p>
          <div className="setting">
            <div><label>Carry on after this battle</label><small>when it ends, start the next (RETRY)</small></div>
            <Switch label="carry on after this battle" on={monitorOn} onChange={setMonitorOn} />
          </div>
          <button type="button" className="button big" disabled={!!reason} onClick={() => actions.send('startMonitor', { on: monitorOn })}>Start monitoring</button>
        </Panel>
      )}
    </div>
  );
}
