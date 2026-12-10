import { useEffect, useState } from 'react';
import type { CommandArgs, DissonantChoice } from '@towercollect/protocol';
import { speedText } from '../blocks/format';
import { readUpgradePreset, readWithout } from '../collect';
import { useRemote } from '../remote';
import { situation, unreachable } from '../standing';
import { ConfirmButton, Fold, HexBadge, Notice, Segmented, Setting, Stepper, Switch } from '../ui';
import { Presets } from './Presets';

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
  // What the presets below leave out of the run, and the upgrade preset chosen there when it is not
  // left to the cards: as they stand when the run is asked for. (A run that takes the place of the
  // one in hand leaves nothing out: the tool goes on, with its switches as they stand.)
  const byPresets = (): CommandArgs => {
    const without = replaces ? [] : readWithout();
    const preset = readUpgradePreset();
    return { ...(without.length > 0 ? { without } : {}), ...(preset !== 'auto' ? { upgrades: preset } : {}) };
  };
  const what = dissonant ? 'a Dissonant run' : 'a battle';
  const label = `Start ${dissonant ? 'Dissonant ' : ''}Tier ${tier}`;
  // Once a run is asked for, the Live screen is where it is watched.
  const start = () => { actions.send('startRun', { tier, on: autoRestart, speed, ...(dissonant ? { dissonant } : {}), ...byPresets() }); onStarted?.(); };
  const monitor = () => { actions.send('startMonitor', { on: monitorOn, ...byPresets() }); onStarted?.(); };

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
          {catalog?.tier != null && catalog.tier !== tier && (
            <button type="button" className="chip" onClick={() => pick(catalog.tier!)}>Last: {catalog.tier}</button>
          )}
        </div>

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

        {reason && <Notice>{reason}</Notice>}
        {replaces ? (
          <ConfirmButton
            label={label} tone="warn" className="solid wide" disabled={!!reason}
            question={`End the battle in hand and start ${what} on Tier ${tier}?`} confirm={label}
            onConfirm={start}
          />
        ) : (
          <button type="button" className="button go wide" disabled={!!reason} onClick={start}>{label}</button>
        )}

        <Fold label="Speed and restarts" value={`${speedText(speed)} · ${autoRestart ? 'auto-restart' : 'one battle'}`}>
          <div className="rows">
            <Setting label="Auto-restart" hint={dissonant ? 'Start the same kind again each time a battle ends' : 'Retry the tier each time a battle ends'}>
              <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
            </Setting>
            <Setting label="Game speed" hint="Set when the run starts">
              <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
            </Setting>
          </div>
        </Fold>
      </section>

      <Presets />

      {now.phase === 'none' && (
        <section className="card">
          <Fold label="Monitor the battle in hand">
            <p className="note">Takes over the battle the game is already in, without ending or restarting it, and keeps the game's speed. From there it is a full capture.</p>
            <Setting label="Carry on after this battle" hint="When it ends, start the next (RETRY)">
              <Switch label="carry on after this battle" on={monitorOn} onChange={setMonitorOn} />
            </Setting>
            <button type="button" className="button wide" disabled={!!reason} onClick={monitor}>Start monitoring</button>
          </Fold>
        </section>
      )}
    </div>
  );
}
