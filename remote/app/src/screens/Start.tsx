import { useEffect, useState } from 'react';
import { useRemote } from '../remote';
import { ConfirmButton, Panel, Stepper, Switch } from '../ui';

export function Start() {
  const { data, actions } = useRemote();
  const { agent, status, catalog } = data;
  const online = !!agent?.online && data.connected;
  const running = online && (agent?.capture === 'running' || agent?.capture === 'starting');
  const [tier, setTier] = useState(catalog?.tier ?? status?.tier ?? 1);
  const [touched, setTouched] = useState(false);
  useEffect(() => { if (!touched && (catalog?.tier ?? status?.tier) != null) setTier((catalog?.tier ?? status?.tier)!); }, [catalog?.tier, status?.tier, touched]);
  const [autoRestart, setAutoRestart] = useState(status?.autoRestart ?? true);
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);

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
        <div className="setting">
          <div><label>Auto-restart</label><small>retry the tier each time a battle ends</small></div>
          <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
        </div>
        <div className="setting">
          <div><label>Game speed</label><small>what the tool sets the game to</small></div>
          <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={(value) => 'x' + value.toFixed(1)} />
        </div>
        {reason && <p className="reason">{reason}</p>}
        {!reason && running && <p className="summary">The battle in hand is ended (paused, then Surrender), and a new one is started on <b>Tier {tier}</b> from the main menu at x{speed.toFixed(1)}{autoRestart ? ', retried each time it ends' : ''}.</p>}
        {!reason && !running && <p className="summary">The Mac opens the game if it is closed, starts a capture, picks <b>Tier {tier}</b> on the main menu and taps BATTLE, at x{speed.toFixed(1)}{autoRestart ? ', retried each time it ends' : ''}.</p>}
        <div className="start-button">
          {running ? (
            <ConfirmButton
              label={`End this battle and start Tier ${tier}`} tone="warn" disabled={!!reason}
              question={`End the battle in hand and start a new one on Tier ${tier}?`} confirm={`Start Tier ${tier}`}
              onConfirm={() => actions.send('startRun', { tier, on: autoRestart, speed })}
            />
          ) : (
            <button type="button" className="button solid big" disabled={!!reason} onClick={() => actions.send('startRun', { tier, on: autoRestart, speed })}>Start on Tier {tier}</button>
          )}
        </div>
      </Panel>
    </div>
  );
}
