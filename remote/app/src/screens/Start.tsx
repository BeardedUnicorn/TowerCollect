import { useEffect, useState } from 'react';
import type { CommandArgs, DissonantChoice } from '@towercollect/protocol';
import { speedText } from '../blocks/format';
import { collectRows, readUpgradePreset, readWithout } from '../collect';
import { useRemote } from '../remote';
import { situation, unreachable } from '../standing';
import { ConfirmButton, HexBadge, Notice, Panel, Segmented, Setting, Stepper, Switch } from '../ui';

const kindKey = 'towercollect.dissonant';
const tabs: Array<{ id: DissonantChoice; label: string; boost?: string }> = [
  { id: 'attack', label: 'Attack', boost: 'damage' },
  { id: 'defense', label: 'Defense', boost: 'health' },
  { id: 'utility', label: 'Utility', boost: 'coins' },
  { id: 'weapons', label: 'Ultimate Weapons', boost: 'UW damage' },
  { id: 'keep', label: 'As last time' },
];

export function Start({ onStarted }: { onStarted?: () => void }) {
  const { data, actions } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  // A capture is attached: starting a run ends the battle it has in hand first.
  const replaces = now.attached;
  const [tier, setTier] = useState(catalog?.tier ?? status?.tier ?? 1);
  const [touched, setTouched] = useState(false);
  useEffect(() => { if (!touched && (catalog?.tier ?? status?.tier) != null) setTier((catalog?.tier ?? status?.tier)!); }, [catalog?.tier, status?.tier, touched]);
  const pick = (value: number) => { setTier(Math.min(99, Math.max(1, value))); setTouched(true); };
  const [autoRestart, setAutoRestart] = useState(status?.autoRestart ?? true);
  const [monitorOn, setMonitorOn] = useState(false);
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  // The kind of run, and the tab a Dissonant run goes without: as they were last chosen here.
  const [dissonant, setDissonant] = useState<DissonantChoice | null>(() => (localStorage.getItem(kindKey) as DissonantChoice | null) || null);
  const choose = (kind: DissonantChoice | null) => {
    setDissonant(kind);
    if (kind) localStorage.setItem(kindKey, kind); else localStorage.removeItem(kindKey);
  };
  // What Presets has switched off: the run is started without it. (Not one that takes the place
  // of the run in hand: the tool goes on, with its switches as they stand.)
  const without = replaces ? [] : readWithout();
  const leftOut = without.length > 0 ? { without } : {};
  // And the upgrade preset chosen there, when it is not left to the card preset.
  const preset = readUpgradePreset();
  const buysBy = preset !== 'auto' ? { upgrades: preset } : {};
  const args: CommandArgs = { tier, on: autoRestart, speed, ...(dissonant ? { dissonant } : {}), ...leftOut, ...buysBy };
  const what = dissonant ? 'a Dissonant run' : 'a battle';
  const label = `Start ${dissonant ? 'Dissonant ' : ''}Tier ${tier}`;
  // Once a run is asked for, the Live screen is where it is watched.
  const start = () => { actions.send('startRun', args); onStarted?.(); };

  const reason = unreachable(now)
    ?? (now.phase === 'stopping' ? 'The capture is stopping. Wait for it to end.'
      // A tool that is attached and waiting for a battle can be told to start one; only a
      // capture the agent is still launching has to be waited for.
      : now.phase === 'starting' && !now.attached ? 'A capture is starting. Wait for it to reach the game.'
      : now.status?.tournament ? 'A tournament battle is in hand: it is not ended from here.'
      : null);

  return (
    <div className="screen">
      <section className="card">
        <div className="tier-pick" role="group" aria-label="tier">
          <div>
            <button type="button" className="round" onClick={() => pick(tier - 1)} disabled={tier <= 1} aria-label="less tier">−</button>
            <HexBadge large label="Tier" value={<output>{tier}</output>} />
            <button type="button" className="round" onClick={() => pick(tier + 1)} disabled={tier >= 99} aria-label="more tier">+</button>
          </div>
          <div className="tier-quick">
            {[-5, +5].map((by) => (
              <button key={by} type="button" className="chip" onClick={() => pick(tier + by)}>{by > 0 ? '+' : '−'}{Math.abs(by)}</button>
            ))}
            {catalog?.tier != null && catalog.tier !== tier && (
              <button type="button" className="chip" onClick={() => pick(catalog.tier!)}>Last: {catalog.tier}</button>
            )}
          </div>
        </div>
      </section>

      <Segmented
        label="kind of run" value={dissonant ? 'dissonant' : 'normal'}
        options={[{ id: 'normal', label: 'Normal' }, { id: 'dissonant', label: 'Dissonant' }]}
        onChange={(kind) => choose(kind === 'normal' ? null : dissonant ?? 'keep')}
      />
      {dissonant && (
        <div>
          <p className="label lead">One upgrade tab is disabled, for a boost. The tab to go without:</p>
          <div className="options" role="group" aria-label="tab to disable">
            {tabs.map((each) => (
              <button key={each.id} type="button" className={(dissonant === each.id ? 'on' : '') + (each.boost ? '' : ' whole')} aria-pressed={dissonant === each.id} onClick={() => choose(each.id)}>
                {each.label}{each.boost && <small>boosts {each.boost}</small>}
              </button>
            ))}
          </div>
        </div>
      )}

      <section className="card">
        <div className="rows">
          <Setting label="Auto-restart" hint={dissonant ? 'Start the same kind again each time a battle ends' : 'Retry the tier each time a battle ends'}>
            <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
          </Setting>
          <Setting label="Game speed" hint="Set when the run starts">
            <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
          </Setting>
        </div>
      </section>

      {reason
        ? <Notice>{reason}</Notice>
        : <p className="note lead">{replaces ? 'Ends the battle in hand first (pause, then Surrender), then starts from the main menu.' : 'The Mac opens the game if it is closed and starts from the main menu.'}{without.length > 0 && ` Switched off on Presets: ${collectRows.filter((row) => without.includes(row.id)).map((row) => row.name.toLowerCase()).join(', ')}.`}{preset !== 'auto' && !without.includes('upgrades') && ` Buys by the preset ${preset}.`}</p>}
      {replaces ? (
        <ConfirmButton
          label={label} tone="warn" className="solid wide" disabled={!!reason}
          question={`End the battle in hand and start ${what} on Tier ${tier}?`} confirm={label}
          onConfirm={start}
        />
      ) : (
        <button type="button" className="button go wide" disabled={!!reason} onClick={start}>{label}</button>
      )}

      {now.phase === 'none' && (
        <Panel title="Monitor the battle in hand">
          <p className="note">Takes over the battle the game is already in, without ending or restarting it, and keeps the game's speed.</p>
          <details className="more">
            <summary>What monitoring does</summary>
            <p>From there it is a full capture: it records every wave, collects the ad gem and floating gems, taps Demon Mode after Second Wind when the cards in use have both, and buys upgrades by the upgrade preset.</p>
          </details>
          <Setting label="Carry on after this battle" hint="When it ends, start the next (RETRY)">
            <Switch label="carry on after this battle" on={monitorOn} onChange={setMonitorOn} />
          </Setting>
          <button type="button" className="button wide" disabled={!!reason} onClick={() => { actions.send('startMonitor', { on: monitorOn, ...leftOut, ...buysBy }); onStarted?.(); }}>Start monitoring</button>
        </Panel>
      )}
    </div>
  );
}
