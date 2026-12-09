import { useRemote } from '../remote';
import { Panel, ago } from '../ui';

export function Presets() {
  const { data, actions } = useRemote();
  const { agent, status, catalog } = data;
  const online = !!agent?.online && data.connected;
  const running = online && agent?.capture === 'running';
  const cards = catalog?.cardPresets ?? [];
  const upgrades = catalog?.upgradePresets ?? [];
  const cardNow = status?.cardPreset ?? catalog?.cardPreset ?? null;
  const cardNext = running && status?.cardPresetNext && status.cardPresetNext !== cardNow ? status.cardPresetNext : null;
  const upgradeNow = status?.upgradePreset ?? null;
  const pending = (type: string, name: string) => data.commands.some((command) => command.type === type && command.args?.name === name && command.state !== 'done' && command.state !== 'failed');

  return (
    <div className="screen">
      <Panel title="Card preset" aside={catalog ? 'as of ' + ago(catalog.updatedAt) : undefined}>
        <p className="note">The game's own presets. The game changes them only between battles: one chosen during a battle is taken at the main menu before the next battle the tool starts.</p>
        {cards.length === 0 ? <p className="empty">The game's export has not been read yet.</p> : (
          <ul className="choices">
            {cards.map((name) => (
              <li key={name}>
                <button type="button" className={name === cardNow ? 'chosen' : name === cardNext ? 'waiting' : ''} disabled={!running || name === cardNow || name === cardNext || status?.tournament} onClick={() => actions.send('setCardPreset', { name })}>
                  <span>{name}</span>
                  <em className={name === cardNext ? 'next' : ''}>{name === cardNow ? 'in use' : name === cardNext ? 'next battle' : pending('setCardPreset', name) ? 'asking…' : ''}</em>
                </button>
              </li>
            ))}
          </ul>
        )}
        {!running && <p className="reason">A capture has to be running to change cards in the game.</p>}
        {running && status?.tournament && <p className="reason">A tournament battle is in hand: its cards are yours to change.</p>}
      </Panel>

      <Panel title="Upgrade preset">
        <p className="note">What the tool buys in a battle (upgrade-presets.json). "auto" follows the card preset.</p>
        <ul className="choices">
          {['auto', ...upgrades].map((name) => (
            <li key={name}>
              <button type="button" className={name === upgradeNow ? 'chosen' : ''} disabled={!running} onClick={() => actions.send('setUpgradePreset', { name })}>
                <span>{name}</span>
                <em>{name === upgradeNow ? 'in use' : pending('setUpgradePreset', name) ? 'switching…' : name === 'auto' ? 'by the card preset' : ''}</em>
              </button>
            </li>
          ))}
        </ul>
        {!running && <p className="reason">A capture has to be running to change what it buys.</p>}
      </Panel>
    </div>
  );
}
