import { collectRows, doing } from '../collect';
import { stillWaiting, useRemote } from '../remote';
import { situation } from '../standing';
import { Fold, Setting, Switch } from '../ui';
import type { DissonantChoice } from '@towercollect/protocol';
import { EndWave } from './EndWave';

/// The tab of the run in hand, by the name the capture gives it (`DissonantTab.name`).
const tabNamed: Record<string, DissonantChoice> = { Attack: 'attack', Defense: 'defense', Utility: 'utility', 'Ultimate Weapons': 'weapons' };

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
  const fixed = !now.driving ? 'Watching only' : !says ? 'The capture on the Mac is too old' : null;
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
  // How many of each the game has room for, where the tool counted them in the PERKS box (since 2026-12-27): a preset
  // may name more than the labs allow yet, and those wait. (Until then "4 banned, 11 ranked" was said, and "Set as
  // the preset has them", of a preset three of whose bans and seven of whose ranks had been set.)
  const fits = (names: string[], slots: number | null | undefined) => (slots != null && slots < names.length ? slots : names.length);
  const banned = fits(ban, set?.banSlots), ranked = fits(rank, set?.rankSlots);
  const count = (fit: number, all: number, word: string) => (all === 0 ? null : fit < all ? `${fit} of ${all} ${word}` : `${all} ${word}`);
  const counts = [count(banned, ban.length, 'banned'), count(ranked, rank.length, 'ranked')].filter(Boolean).join(', ');
  const waits = banned < ban.length || ranked < rank.length;
  const changing = waiting('setEndWave', () => true);
  return (
    <>
      {/* Of a Dissonant run alone: a farm is ended by the tower, and a tournament is the player's. */}
      {status.dissonant && !status.tournament && (
        <EndWave
          wave={status.endWave ?? null} at={status.wave} late tier={status.tier} tab={tabNamed[status.dissonant] ?? 'keep'} account={data.catalog?.account}
          disabled={!now.driving || changing} hint={!now.driving ? fixed : changing ? 'changing…' : undefined} onChange={(endWave) => actions.send('setEndWave', endWave === null ? {} : { endWave })}
        />
      )}
      <Fold label="Upgrades" hint={why ? why[0].toUpperCase() + why.slice(1) : undefined} value={says && status.buying === false ? 'buying is off' : status.upgradePreset ?? 'auto'}>
        <p className="note">What the current battle buys, from now on. "auto" follows the card preset.</p>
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
          hint={!perks ? `${inUse} names no perks` : set ? (set.done ? (waits ? 'Set as far as the labs allow' : 'Set as the preset has them') : `Not all set: ${set.why ?? 'they could not be set'}`) : 'Not set by the capture in this run'}>
          {!perks && <p className="note">An upgrade preset may say which perks are never offered and the order Auto Pick takes them in. This one does not, so the game's are left as they are.</p>}
          {ban.length > 0 && (
            <div className="preset-perks">
              <b>Never offered</b>
              <ul>{ban.map((name, at) => <li key={name} className={at < banned ? undefined : 'waits'}>{name}{at < banned ? null : <em> waits for a level of the Ban Perks lab</em>}</li>)}</ul>
            </div>
          )}
          {rank.length > 0 && (
            <div className="preset-perks">
              <b>Auto Pick takes, in order</b>
              <ol>{rank.map((name, at) => <li key={name} className={at < ranked ? undefined : 'waits'}>{name}{at < ranked ? null : <em> waits for a level of the Auto Pick Ranking lab</em>}</li>)}</ol>
            </div>
          )}
        </Fold>
      )}
      <Fold label="What the capture does" value={fixed ? 'locked' : off.length === 0 ? 'all on' : off.map((row) => row.name).join(', ') + ' off'}>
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
