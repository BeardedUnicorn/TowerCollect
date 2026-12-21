import { useEffect, useState } from 'react';
import { collectRows, doing, keepChoice, keepUpgradePreset, keptEvent, readUpgradePreset, readWithout } from '../collect';
import { stillWaiting, useRemote } from '../remote';
import { situation } from '../standing';
import { EmptyState, Fold, Notice, Panel, Setting, Switch } from '../ui';

/// The presets to be set first, in place of the ones in use.
export interface Wanted { cards?: string; workshop?: string }

/// What a run goes by: the cards, the upgrades it buys, and what else it does in the game. A row
/// to each, saying how it stands; a tap opens it to change it. It is part of Start.
/// One is open at a time, and each says what it stands at while closed. (On the Mac all four were open until
/// 2026-12-21: a wall of thirty buttons beside the one that starts.)
export function Presets({ wanted, onWanted }: {
  /// The presets a setup picked on Start asks for, set in the game as the run is started.
  wanted?: Wanted; onWanted?: (wanted: Wanted) => void;
} = {}) {
  const [open, setOpen] = useState<string | null>(null);
  const held = (name: string) => ({ open: open === name, onOpen: (on: boolean) => setOpen(on ? name : null) });
  const { data, actions } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  const running = now.running;
  const cards = catalog?.cardPresets ?? [];
  const upgrades = catalog?.upgradePresets ?? [];
  const forDissonant = !!catalog?.dissonantPresets;
  // With no capture the status is the last run's: the catalog has what the game is on now.
  const cardNow = (running ? status?.cardPreset ?? catalog?.cardPreset : catalog?.cardPreset ?? status?.cardPreset) ?? null;
  const cardNext = running && status?.cardPresetNext && status.cardPresetNext !== cardNow ? status.cardPresetNext : null;
  // The Workshop's, the same way (since 2026-12-17).
  const workshops = catalog?.workshopPresets ?? [];
  const workshopNow = (running ? status?.workshopPreset ?? catalog?.workshopPreset : catalog?.workshopPreset ?? status?.workshopPreset) ?? null;
  const workshopNext = running && status?.workshopPresetNext && status.workshopPresetNext !== workshopNow ? status.workshopPresetNext : null;
  const pending = (type: string, name: string) => data.commands.some((command) => command.type === type && command.args?.name === name && stillWaiting(command));

  // What the run does in the game. With a capture running the tool says what it does, and a
  // switch tells it; with none, the switches are what the next run is started without.
  const [without, setWithout] = useState(readWithout);
  const says = now.status && now.status.gems !== undefined ? now.status : null;
  const on = (row: (typeof collectRows)[number]) => (says ? doing(says, row.id) === true : now.status ? false : !without.includes(row.id));
  const off = collectRows.filter((row) => !on(row));
  // Why the switches cannot be changed just now.
  const fixed = !now.status ? null
    : !now.driving ? 'Watching only'
    : !says ? 'The tool on the Mac is too old'
    : null;
  const switching = (what: string) => data.commands.some((command) => command.type === 'setCollect' && command.args?.what === what && stillWaiting(command));

  // The upgrade preset may be chosen at any time: it is kept for the next run started here, and
  // told to the Mac when there is a run (or one on its way) for it to change.
  const [upgrade, setUpgrade] = useState(readUpgradePreset);
  // (A setup picked on Start sets both.)
  useEffect(() => {
    const again = () => { setUpgrade(readUpgradePreset()); setWithout(readWithout()); };
    window.addEventListener(keptEvent, again);
    return () => window.removeEventListener(keptEvent, again);
  }, []);
  const upgradeNow = running ? status?.upgradePreset ?? null : null;
  const gone = upgrade !== 'auto' && upgrades.length > 0 && !upgrades.includes(upgrade);
  const chooseUpgrade = (name: string) => {
    keepUpgradePreset(name);
    setUpgrade(name);
    if (now.status ? now.driving : now.attached || now.phase === 'starting') actions.send('setUpgradePreset', { name });
  };
  const upgradeTag = (name: string) => {
    // (One is marked, the one chosen: "auto" says what it comes to, and that one is not marked as well.)
    if (name === 'auto' && name === upgrade && upgradeNow) return `${upgradeNow} now`;
    if (name === upgradeNow && upgrade !== 'auto') return 'in use';
    if (pending('setUpgradePreset', name)) return 'switching…';
    if (gone && name === upgrade) return 'not on the Mac';
    if (name === upgrade && (!running || name !== 'auto')) return 'next run';
    return name === 'auto' ? 'by the card preset' : '';
  };
  const buyingOff = says ? says.buying === false : without.includes('upgrades');

  return (
    <Panel title="Presets" aside={now.status ? 'for this run' : 'for the next run'}>
      <div className="rows">
        <Fold held={held('cards')} label="Cards" value={(cardNow ?? '–') + (wanted?.cards ? ` → ${wanted.cards}` : cardNext ? ` → ${cardNext}` : '')} hint={wanted?.cards && 'Set first, as the run is started'}>
          <p className="note">{running
            ? 'The game changes cards only between battles: one you choose now is used in the next.'
            : 'The Mac changes cards at the game\'s main menu, so the game has to be open with no battle in progress.'}</p>
          {cards.length === 0 ? <EmptyState compact>The game's export has not been read yet.</EmptyState> : (
            <ul className="choices cards">
              {cards.map((name) => (
                <li key={name}>
                  <button type="button" className={name === cardNow ? 'chosen' : name === cardNext ? 'waiting' : ''} aria-pressed={name === cardNow} disabled={!now.online || name === cardNow || name === cardNext || (running && status?.tournament) || (running && !!status && !now.driving)} onClick={() => { actions.send('setCardPreset', { name }); onWanted?.({ ...wanted, cards: undefined }); }}>
                    <i />
                    <span>{name}</span>
                    <em className={name === cardNext ? 'next' : ''}>{name === cardNow ? 'in use' : name === cardNext ? 'next battle' : pending('setCardPreset', name) ? 'asking…' : ''}</em>
                  </button>
                </li>
              ))}
            </ul>
          )}
          {running && status?.tournament && <Notice tone="info">A tournament battle is in hand: its cards are yours to change.</Notice>}
        </Fold>

        {workshops.length > 0 && (
          <Fold held={held('workshop')} label="Workshop" value={(workshopNow ?? '–') + (wanted?.workshop ? ` → ${wanted.workshop}` : workshopNext ? ` → ${workshopNext}` : '')} hint={wanted?.workshop && 'Set first, as the run is started'}>
            <p className="note">{running
              ? 'The Workshop preset is changed only between battles: one you choose now is taken at the main menu before the next.'
              : 'The Mac changes it on the game\'s Workshop page, so the game has to be open with no battle in progress.'}</p>
            <ul className="choices workshops">
              {workshops.map((name) => (
                <li key={name}>
                  <button type="button" className={name === workshopNow ? 'chosen' : name === workshopNext ? 'waiting' : ''} aria-pressed={name === workshopNow} disabled={!now.online || name === workshopNow || name === workshopNext || (running && status?.tournament) || (running && !!status && !now.driving)} onClick={() => { actions.send('setWorkshopPreset', { name }); onWanted?.({ ...wanted, workshop: undefined }); }}>
                    <i />
                    <span>{name}</span>
                    <em className={name === workshopNext ? 'next' : ''}>{name === workshopNow ? 'in use' : name === workshopNext ? 'next battle' : pending('setWorkshopPreset', name) ? 'asking…' : ''}</em>
                  </button>
                </li>
              ))}
            </ul>
            {running && status?.tournament && <Notice tone="info">A tournament battle is in hand: its Workshop is yours to change.</Notice>}
          </Fold>
        )}

        <Fold held={held('upgrades')} label="Upgrades" value={buyingOff ? 'buying is off' : upgrade === 'auto' ? (upgradeNow ? `auto · ${upgradeNow}` : 'auto') : upgrade}>
          <p className="note">What the tool buys in a battle. "auto" follows the card preset.{forDissonant ? ' A Dissonant run has its own for the tab it goes without, whatever is chosen here.' : ''}</p>
          <ul className="choices upgrades">
            {['auto', ...upgrades, ...(gone ? [upgrade] : [])].map((name) => (
              <li key={name}>
                <button type="button" className={name === upgrade ? 'chosen' : ''} aria-pressed={name === upgrade} onClick={() => chooseUpgrade(name)}>
                  <i />
                  <span>{name}</span>
                  <em>{upgradeTag(name)}</em>
                </button>
              </li>
            ))}
          </ul>
        </Fold>

        <Fold held={held('does')} label="What the tool does" value={fixed ? 'locked' : off.length === 0 ? 'all on' : off.map((row) => row.name).join(', ') + ' off'}>
          {fixed && <p className="note">{fixed}</p>}
          <div className="rows">
            {collectRows.map((row) => (
              <Setting key={row.id} label={row.label} hint={switching(row.id) ? 'switching…' : row.hint}>
                <Switch
                  label={row.label.toLowerCase()} on={on(row)} disabled={!!fixed}
                  onChange={(next) => {
                    setWithout(keepChoice(row.id, next));
                    if (now.status) actions.send('setCollect', { what: row.id, on: next });
                  }}
                />
              </Setting>
            ))}
          </div>
        </Fold>
      </div>
    </Panel>
  );
}
