import { collectRows, doing } from '../collect';
import { stillWaiting, useRemote } from '../remote';
import { situation } from '../standing';
import { Fold, Setting, Switch } from '../ui';

/// What the run in hand buys by and does in the game, changed while it runs: beside the game's speed, on the Mac's
/// dashboard and the phone's Live. It is of the battle in hand at once, and Start's own choices are left as they
/// are. (Until 2026-12-23 these were Start's Presets, where a battle to come could not be described without them.)
export function RunDoes() {
  const { data, actions } = useRemote();
  const now = situation(data);
  const { status } = now;
  if (!status) return null;
  const says = status.gems !== undefined;
  // Why they cannot be changed just now.
  const fixed = !now.driving ? 'Watching only' : !says ? 'The tool on the Mac is too old' : null;
  const waiting = (type: string, is: (args: { name?: string; what?: string }) => boolean) => data.commands.some((command) => command.type === type && is(command.args ?? {}) && stillWaiting(command));
  const off = collectRows.filter((row) => doing(status, row.id) !== true);
  const names = data.catalog?.upgradePresets ?? [];
  // Why this preset, in the tool's own words (since 2026-12-25; a tool before that says none, and nothing of perks).
  const why = status.upgradePresetWhy;
  const inUse = status.upgradePreset ?? null;
  // The perks the preset in use is played with, and how the tool's setting of them went: one of another preset
  // (the battle before was of another kind) says nothing of this one.
  const perks = inUse ? data.catalog?.upgradePresetPerks?.find((each) => each.preset === inUse) : undefined;
  const ban = perks?.ban ?? [], rank = perks?.rank ?? [];
  const set = status.perksSet && status.perksSet.preset === inUse ? status.perksSet : null;
  const counts = [ban.length > 0 ? `${ban.length} banned` : null, rank.length > 0 ? `${rank.length} ranked` : null].filter(Boolean).join(', ');
  return (
    <>
      <Fold label="Upgrades" hint={why ? why[0].toUpperCase() + why.slice(1) : undefined} value={says && status.buying === false ? 'buying is off' : status.upgradePreset ?? 'auto'}>
        <p className="note">What the battle in hand buys, from now on. "auto" follows the card preset.</p>
        <ul className="choices upgrades">
          {['auto', ...names].map((name) => (
            <li key={name}>
              <button type="button" className={name === status.upgradePreset ? 'chosen' : ''} aria-pressed={name === status.upgradePreset} disabled={!now.driving} onClick={() => actions.send('setUpgradePreset', { name })}>
                <i /><span>{name}</span>
                <em>{waiting('setUpgradePreset', (args) => args.name === name) ? 'switching…' : name === status.upgradePreset ? 'in use' : name === 'auto' ? 'by the card preset' : ''}</em>
              </button>
            </li>
          ))}
        </ul>
      </Fold>
      {why !== undefined && inUse && (
        <Fold label="Perks" value={perks ? counts : 'as the game has them'}
          hint={!perks ? `${inUse} names no perks` : set ? (set.done ? 'Set as the preset has them' : `Not all set: ${set.why ?? 'they could not be set'}`) : 'Not set by the tool in this run'}>
          {!perks && <p className="note">An upgrade preset may say which perks are never offered and the order Auto Pick takes them in. This one does not, so the game's are left as they are.</p>}
          {ban.length > 0 && (
            <div className="preset-perks">
              <b>Never offered</b>
              <ul>{ban.map((name) => <li key={name}>{name}</li>)}</ul>
            </div>
          )}
          {rank.length > 0 && (
            <div className="preset-perks">
              <b>Auto Pick takes, in order</b>
              <ol>{rank.map((name) => <li key={name}>{name}</li>)}</ol>
            </div>
          )}
        </Fold>
      )}
      <Fold label="What the tool does" value={fixed ? 'locked' : off.length === 0 ? 'all on' : off.map((row) => row.name).join(', ') + ' off'}>
        {fixed && <p className="note">{fixed}</p>}
        <div className="rows">
          {collectRows.map((row) => (
            <Setting key={row.id} label={row.label} hint={waiting('setCollect', (args) => args.what === row.id) ? 'switching…' : row.hint}>
              <Switch label={row.label.toLowerCase()} on={doing(status, row.id) === true} disabled={!!fixed} onChange={(on) => actions.send('setCollect', { what: row.id, on })} />
            </Setting>
          ))}
        </div>
      </Fold>
    </>
  );
}
