import { useEffect, useState } from 'react';
import type { CommandArgs, DissonantChoice, StartWhen } from '@towercollect/protocol';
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

/// What the one Start button asks for: a battle or a Dissonant run on a tier, or the battle the game
/// is already in, recorded as it stands.
type Kind = 'battle' | 'dissonant' | 'inHand';
const kindsKey = 'towercollect.startKind';

export function Start({ onStarted }: { onStarted?: () => void }) {
  const { data, actions } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  // A battle is in hand when a capture has one; with no capture the game may be in one too, which
  // the capture finds as it starts. Either way: the battle asked for comes after it, or ends it.
  const inHand = now.attached && !!status && status.state !== 'starting';
  const [tier, setTier] = useState(catalog?.tier ?? status?.tier ?? 1);
  const [touched, setTouched] = useState(false);
  useEffect(() => { if (!touched && (catalog?.tier ?? status?.tier) != null) setTier((catalog?.tier ?? status?.tier)!); }, [catalog?.tier, status?.tier, touched]);
  const pick = (value: number) => { setTier(Math.min(99, Math.max(1, value))); setTouched(true); };
  const [autoRestart, setAutoRestart] = useState(status?.autoRestart ?? true);
  const [speed, setSpeed] = useState(status?.gameSpeed ?? 5);
  const [when, setWhen] = useState<StartWhen>('next');
  const [kind, setKindState] = useState<Kind>(() => (localStorage.getItem(kindsKey) as Kind | null) ?? (localStorage.getItem(kindKey) ? 'dissonant' : 'battle'));
  const setKind = (next: Kind) => { setKindState(next); localStorage.setItem(kindsKey, next); };
  // The tab a Dissonant run goes without: as it was last chosen here.
  const [dissonant, setDissonant] = useState<DissonantChoice>(() => (localStorage.getItem(kindKey) as DissonantChoice | null) || 'keep');
  const chooseTab = (tab: DissonantChoice) => { setDissonant(tab); localStorage.setItem(kindKey, tab); };
  // What the presets below leave out of the run, and the upgrade preset chosen there when it is not
  // left to the cards: as they stand when the run is asked for. (A start the run in hand takes leaves
  // nothing out: the tool goes on, with its switches as they stand.)
  const byPresets = (): CommandArgs => {
    const without = now.attached ? [] : readWithout();
    const preset = readUpgradePreset();
    return { ...(without.length > 0 ? { without } : {}), ...(preset !== 'auto' ? { upgrades: preset } : {}) };
  };
  const what = kind === 'dissonant' ? 'a Dissonant run' : 'a battle';
  const label = kind === 'inHand' ? 'Record the battle in hand' : `Start ${kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${tier}`;
  const ending = inHand && kind !== 'inHand' && when === 'now';
  // Once a run is asked for, the Live screen is where it is watched.
  const start = () => {
    actions.send('start', kind === 'inHand'
      ? { kind, on: autoRestart, ...byPresets() }
      : { kind, tier, when, on: autoRestart, speed, ...(kind === 'dissonant' ? { dissonant } : {}), ...byPresets() });
    onStarted?.();
  };

  const reason = unreachable(now)
    ?? (now.phase === 'stopping' ? 'The capture is stopping. Wait for it to end.'
      // A tool that is attached and waiting for a battle can be told to start one; only a
      // capture the agent is still launching has to be waited for.
      : now.phase === 'starting' && !now.attached ? 'A capture is starting. Wait for it to reach the game.'
      : ending && now.status?.tournament ? 'A tournament battle is in hand: it is not ended from here. Ask for the battle after it.'
      : kind === 'inHand' && now.attached ? 'The battle in hand is already being recorded.'
      : null);

  return (
    <div className="screen">
      <section className="card">
        <Segmented
          label="what to start" value={kind}
          options={[{ id: 'battle', label: 'Battle' }, { id: 'dissonant', label: 'Dissonant' }, { id: 'inHand', label: 'Battle in hand' }]}
          onChange={setKind}
        />
        {kind !== 'inHand' && (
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
        )}
        {kind === 'inHand' && <p className="note">Takes over the battle the game is already in, without ending or restarting it, and keeps the game's speed. From there it is a full capture.</p>}
        {kind === 'dissonant' && (
          <div>
            <p className="label lead">One upgrade tab is disabled, for a boost. The tab to go without:</p>
            <div className="options" role="group" aria-label="tab to disable">
              {tabs.map((each) => (
                <button key={each.id} type="button" className={(dissonant === each.id ? 'on' : '') + (each.boost ? '' : ' whole')} aria-pressed={dissonant === each.id} onClick={() => chooseTab(each.id)}>
                  {each.label}{each.boost && <small>boosts {each.boost}</small>}
                </button>
              ))}
            </div>
          </div>
        )}
        {kind !== 'inHand' && (
          <Setting label="With a battle in hand" hint={when === 'next' ? `It is recorded, and ${what} starts when it ends` : 'It is ended first, as if the tower had fallen'}>
            <Segmented label="with a battle in hand" value={when} options={[{ id: 'next', label: 'After it ends' }, { id: 'now', label: 'End it now' }]} onChange={setWhen} />
          </Setting>
        )}

        {reason && <Notice>{reason}</Notice>}
        {ending ? (
          <ConfirmButton
            label={label} tone="warn" className="solid wide" disabled={!!reason}
            question={`End the battle in hand and start ${what} on Tier ${tier}?`} confirm={label}
            onConfirm={start}
          />
        ) : (
          <button type="button" className="button go wide" disabled={!!reason} onClick={start}>{label}</button>
        )}

        <Fold label={kind === 'inHand' ? 'Restarts' : 'Speed and restarts'} value={kind === 'inHand' ? (autoRestart ? 'auto-restart' : 'one battle') : `${speedText(speed)} · ${autoRestart ? 'auto-restart' : 'one battle'}`}>
          <div className="rows">
            <Setting label="Auto-restart" hint={kind === 'dissonant' ? 'Start the same kind again each time a battle ends' : 'Retry the tier each time a battle ends'}>
              <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
            </Setting>
            {kind !== 'inHand' && (
              <Setting label="Game speed" hint="Set when the run starts">
                <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
              </Setting>
            )}
          </div>
        </Fold>
      </section>

      <Presets />
    </div>
  );
}
