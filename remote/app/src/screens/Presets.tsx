import { useState } from 'react';
import { ago } from '../blocks/format';
import { collectRows, doing, keepChoice, keepUpgradePreset, readUpgradePreset, readWithout } from '../collect';
import { stillWaiting, useRemote } from '../remote';
import { situation, unreachable } from '../standing';
import { ConfirmButton, EmptyState, Notice, Panel, Setting, Switch } from '../ui';

export function Presets() {
  const { data, actions, user } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  const running = now.running;
  const cards = catalog?.cardPresets ?? [];
  const upgrades = catalog?.upgradePresets ?? [];
  // With no capture the status is the last run's: the catalog has what the game is on now.
  const cardNow = (running ? status?.cardPreset ?? catalog?.cardPreset : catalog?.cardPreset ?? status?.cardPreset) ?? null;
  const cardNext = running && status?.cardPresetNext && status.cardPresetNext !== cardNow ? status.cardPresetNext : null;
  const pending = (type: string, name: string) => data.commands.some((command) => command.type === type && command.args?.name === name && stillWaiting(command));
  // Why nothing can be asked of the Mac just now: said once, for the whole screen.
  const reason = unreachable(now);

  // What the run does in the game. With a capture running the tool says what it does, and a
  // switch tells it; with none, the switches are what the next run is started without.
  const [without, setWithout] = useState(readWithout);
  const says = now.status && now.status.gems !== undefined ? now.status : null;
  const collectNote = !now.status ? 'for the next run'
    : !now.driving ? 'Watching only'
    : !says ? 'The tool on the Mac is too old'
    : undefined;
  const switching = (what: string) => data.commands.some((command) => command.type === 'setCollect' && command.args?.what === what && stillWaiting(command));

  // The upgrade preset may be chosen at any time: it is kept for the next run started here, and
  // told to the Mac when there is a run (or one on its way) for it to change.
  const [upgrade, setUpgrade] = useState(readUpgradePreset);
  const upgradeNow = running ? status?.upgradePreset ?? null : null;
  const gone = upgrade !== 'auto' && upgrades.length > 0 && !upgrades.includes(upgrade);
  const chooseUpgrade = (name: string) => {
    keepUpgradePreset(name);
    setUpgrade(name);
    if (now.status ? now.driving : now.attached || now.phase === 'starting') actions.send('setUpgradePreset', { name });
  };
  const upgradeTag = (name: string) => {
    if (name === upgradeNow) return 'in use';
    if (pending('setUpgradePreset', name)) return 'switching…';
    if (gone && name === upgrade) return 'not on the Mac';
    if (name === upgrade && (!running || name !== 'auto')) return 'next run';
    return name === 'auto' ? 'by the card preset' : '';
  };
  const buyingOff = says ? says.buying === false : without.includes('upgrades');

  return (
    <div className="screen">
      {reason && <Notice>{reason}</Notice>}

      <Panel title="Card preset" aside={catalog ? 'as of ' + ago(catalog.updatedAt) : undefined}>
        <p className="note">{running
          ? 'The game\'s own presets. The game changes them only between battles: one chosen during a battle is taken at the main menu when the battle ends.'
          : 'The game\'s own presets. With no capture running, the Mac switches them at the game\'s main menu: the game has to be open, with no battle in progress.'}</p>
        {cards.length === 0 ? <EmptyState compact>The game's export has not been read yet.</EmptyState> : (
          <ul className="choices">
            {cards.map((name) => (
              <li key={name}>
                <button type="button" className={name === cardNow ? 'chosen' : name === cardNext ? 'waiting' : ''} aria-pressed={name === cardNow} disabled={!now.online || name === cardNow || name === cardNext || (running && status?.tournament)} onClick={() => actions.send('setCardPreset', { name })}>
                  <i />
                  <span>{name}</span>
                  <em className={name === cardNext ? 'next' : ''}>{name === cardNow ? 'in use' : name === cardNext ? 'next battle' : pending('setCardPreset', name) ? 'asking…' : ''}</em>
                </button>
              </li>
            ))}
          </ul>
        )}
        {running && status?.tournament && <Notice tone="info">A tournament battle is in hand: its cards are yours to change.</Notice>}
      </Panel>

      <Panel title="What the tool does" aside={collectNote}>
        <div className="rows">
          {collectRows.map((row) => {
            const on = says ? doing(says, row.id) === true : now.status ? false : !without.includes(row.id);
            return (
              <Setting key={row.id} label={row.label} hint={switching(row.id) ? 'switching…' : row.hint}>
                <Switch
                  label={row.label.toLowerCase()} on={on} disabled={!!now.status && (!says || !now.driving)}
                  onChange={(next) => {
                    setWithout(keepChoice(row.id, next));
                    if (now.status) actions.send('setCollect', { what: row.id, on: next });
                  }}
                />
              </Setting>
            );
          })}
        </div>
      </Panel>

      <Panel title="Upgrade preset" aside={buyingOff ? 'buying is off' : undefined}>
        <p className="note">What the tool buys in a battle (upgrade-presets.json). "auto" follows the card preset.{!running ? ' What is chosen is used by the next run started here.' : ''}</p>
        <ul className="choices">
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
      </Panel>

      <Panel title="Account">
        <Setting label={user?.email ?? 'Signed in'} hint="The Mac is to be signed in with the same one">
          <ConfirmButton
            label="Sign out" question="Sign out on this phone? It is sent no more alerts, and its widgets are emptied." confirm="Sign out"
            onConfirm={actions.signOut}
          />
        </Setting>
      </Panel>
    </div>
  );
}
