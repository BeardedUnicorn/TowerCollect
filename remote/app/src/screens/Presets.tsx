import { useEffect, useState } from 'react';
import { collectRows, keepChoice, keepUpgradePreset, keptEvent, readUpgradePreset, readWithout } from '../collect';
import { stillWaiting, useRemote, type RemoteData } from '../remote';
import { situation } from '../standing';
import { EmptyState, Fold, Panel, Setting, Switch } from '../ui';

/// The card preset and the Workshop preset chosen for a battle.
export interface Wanted { cards?: string; workshop?: string }

/// What the battle Start describes is played with: the cards, the Workshop, the upgrades it buys, and what else
/// the tool does in it. A row to each, saying how it stands; a tap opens it to change it. It is part of Start.
///
/// A choice here is of that battle alone: nothing is sent, and the battle in hand goes on as it is (since
/// 2026-12-23). What the battle in hand buys and does is changed with the run's own controls (`RunDoes`).
/// One is open at a time, and each says what it stands at while closed.
export function Presets({ chosen, onChoose, inHand, mayStand }: {
  /// What the battle is to have: chosen here or by a setup, else what is in use.
  chosen: Wanted; onChoose: (key: keyof Wanted, name: string | undefined) => void;
  /// A battle is being recorded: the one described here comes after it.
  inHand: boolean;
  /// Which may be left as they stand, none named: the cards behind a battle with cards of its own (a Dissonant
  /// run's, a tournament's), and either for a battle of the queue being changed.
  mayStand: (keyof Wanted)[];
}) {
  const [open, setOpen] = useState<string | null>(null);
  const held = (name: string) => ({ open: open === name, onOpen: (on: boolean) => setOpen(on ? name : null) });
  const { data, actions } = useRemote();
  const { catalog } = data;
  const now = situation(data);
  const inUse = presetsInUse(data);
  const pending = (type: string) => data.commands.some((command) => command.type === type && stillWaiting(command));

  // Kept here, for the next battle described on this device.
  const [without, setWithout] = useState(readWithout);
  const [upgrade, setUpgrade] = useState(readUpgradePreset);
  // (A setup picked on Start sets both.)
  useEffect(() => {
    const again = () => { setUpgrade(readUpgradePreset()); setWithout(readWithout()); };
    window.addEventListener(keptEvent, again);
    return () => window.removeEventListener(keptEvent, again);
  }, []);
  const upgrades = catalog?.upgradePresets ?? [];
  const gone = upgrade !== 'auto' && upgrades.length > 0 && !upgrades.includes(upgrade);
  const off = collectRows.filter((row) => without.includes(row.id));

  // With no battle in hand the preset can be set in the game by itself, before anything is started.
  const reachable = now.online && !inHand && now.phase !== 'stopping' && (now.phase !== 'starting' || now.attached) && (!now.attached || now.driving);
  const chooser = (key: 'cards' | 'workshop', label: string, names: string[], type: 'setCardPreset' | 'setWorkshopPreset', note: string) => {
    const name = chosen[key], other = name !== undefined && name !== inUse[key];
    const setting = pending(type);
    return (
      <Fold held={held(key)} label={label} value={name ?? (key === 'cards' ? 'as they stand' : 'as it stands')} hint={other && (inHand ? 'Set before the battle starts' : 'Set first, as the run is started')}>
        <p className="note">{note}</p>
        {names.length === 0 ? <EmptyState compact>The game's export has not been read yet.</EmptyState> : (
          <ul className={'choices ' + key}>
            {mayStand.includes(key) && (
              <li><button type="button" className={name === undefined ? 'chosen' : ''} aria-pressed={name === undefined} onClick={() => onChoose(key, undefined)}><i /><span>{key === 'cards' ? 'As they stand' : 'As it stands'}</span><em>{key === 'cards' ? 'as the capture leaves them' : 'no switch is made'}</em></button></li>
            )}
            {names.map((each) => (
              <li key={each}>
                <button type="button" className={each === name ? 'chosen' : ''} aria-pressed={each === name} onClick={() => onChoose(key, each)}>
                  <i /><span>{each}</span><em>{each === inUse[key] ? 'in use now' : ''}</em>
                </button>
              </li>
            ))}
          </ul>
        )}
        {other && !inHand && (
          <button type="button" className={'button' + (setting ? ' busy' : '')} disabled={!reachable || setting} onClick={() => actions.send(type, { name })}>{setting ? 'Setting…' : 'Set in the game now'}</button>
        )}
      </Fold>
    );
  };
  const workshops = catalog?.workshopPresets ?? [];

  return (
    <Panel title="Presets" aside={inHand ? 'for the battle you queue' : 'for the next run'}>
      <div className="rows">
        {chooser('cards', 'Cards', catalog?.cardPresets ?? [], 'setCardPreset', inHand
          ? 'The battle being recorded keeps its cards. These are set at the main menu before the one you queue.'
          : 'Set at the game\'s main menu as the run is started, with no battle in progress.')}
        {workshops.length > 0 && chooser('workshop', 'Workshop', workshops, 'setWorkshopPreset', (inHand
          ? 'The battle being recorded keeps its Workshop. This one is set at the main menu before the one you queue.'
          : 'Set on the game\'s Workshop page as the run is started, with no battle in progress.') + ' The game may ask coins for a switch.')}

        <Fold held={held('upgrades')} label="Upgrades" value={without.includes('upgrades') ? 'buying is off' : upgrade}>
          <p className="note">What the capture buys in the battle. "auto" follows the card preset.{catalog?.dissonantPresets ? ' A Dissonant run has its own for the tab it goes without, whatever is chosen here.' : ''}</p>
          <ul className="choices upgrades">
            {['auto', ...upgrades, ...(gone ? [upgrade] : [])].map((name) => (
              <li key={name}>
                <button type="button" className={name === upgrade ? 'chosen' : ''} aria-pressed={name === upgrade} onClick={() => keepUpgradePreset(name)}>
                  <i /><span>{name}</span>
                  <em>{gone && name === upgrade ? 'not on the Mac' : name === 'auto' ? 'by the card preset' : name === now.status?.upgradePreset ? 'in use now' : ''}</em>
                </button>
              </li>
            ))}
          </ul>
        </Fold>

        <Fold held={held('does')} label="What the capture does" value={off.length === 0 ? 'all on' : off.map((row) => row.name).join(', ') + ' off'}>
          <div className="rows">
            {collectRows.map((row) => (
              <Setting key={row.id} label={row.label} hint={row.hint}>
                <Switch label={row.label.toLowerCase()} on={!without.includes(row.id)} onChange={(on) => { keepChoice(row.id, on); }} />
              </Setting>
            ))}
          </div>
        </Fold>
      </div>
    </Panel>
  );
}

/// The card preset and the Workshop preset the game is on. (With no capture the status is the last run's: the
/// catalog has what the game is on now.)
export function presetsInUse(data: RemoteData): Wanted {
  const { status, catalog } = data, running = situation(data).running;
  return {
    cards: (running ? status?.cardPreset ?? catalog?.cardPreset : catalog?.cardPreset ?? status?.cardPreset) ?? undefined,
    workshop: (running ? status?.workshopPreset ?? catalog?.workshopPreset : catalog?.workshopPreset ?? status?.workshopPreset) ?? undefined,
  };
}
