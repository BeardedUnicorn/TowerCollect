import { ago } from '../blocks/format';
import { useRemote } from '../remote';
import { situation, unreachable } from '../standing';
import { EmptyState, Notice, Panel } from '../ui';

export function Presets() {
  const { data, actions } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  const running = now.running;
  const cards = catalog?.cardPresets ?? [];
  const upgrades = catalog?.upgradePresets ?? [];
  const cardNow = status?.cardPreset ?? catalog?.cardPreset ?? null;
  const cardNext = running && status?.cardPresetNext && status.cardPresetNext !== cardNow ? status.cardPresetNext : null;
  const upgradeNow = status?.upgradePreset ?? null;
  const pending = (type: string, name: string) => data.commands.some((command) => command.type === type && command.args?.name === name && command.state !== 'done' && command.state !== 'failed');
  // Why nothing here can be changed just now: said once, for both lists.
  const reason = unreachable(now) ?? (!running ? 'Presets are changed while a capture is running.' : null);

  return (
    <div className="screen">
      {reason && <Notice>{reason}</Notice>}

      <Panel title="Card preset" aside={catalog ? 'as of ' + ago(catalog.updatedAt) : undefined}>
        <p className="note">The game's own presets. The game changes them only between battles: one chosen during a battle is taken at the main menu before the next battle the tool starts.</p>
        {cards.length === 0 ? <EmptyState compact>The game's export has not been read yet.</EmptyState> : (
          <ul className="choices">
            {cards.map((name) => (
              <li key={name}>
                <button type="button" className={name === cardNow ? 'chosen' : name === cardNext ? 'waiting' : ''} aria-pressed={name === cardNow} disabled={!running || name === cardNow || name === cardNext || status?.tournament} onClick={() => actions.send('setCardPreset', { name })}>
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

      <Panel title="Upgrade preset">
        <p className="note">What the tool buys in a battle (upgrade-presets.json). "auto" follows the card preset.</p>
        <ul className="choices">
          {['auto', ...upgrades].map((name) => (
            <li key={name}>
              <button type="button" className={name === upgradeNow ? 'chosen' : ''} aria-pressed={name === upgradeNow} disabled={!running} onClick={() => actions.send('setUpgradePreset', { name })}>
                <i />
                <span>{name}</span>
                <em>{name === upgradeNow ? 'in use' : pending('setUpgradePreset', name) ? 'switching…' : name === 'auto' ? 'by the card preset' : ''}</em>
              </button>
            </li>
          ))}
        </ul>
      </Panel>
    </div>
  );
}
