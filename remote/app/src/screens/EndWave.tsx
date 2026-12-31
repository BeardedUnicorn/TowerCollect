import type { ReactNode } from 'react';
import { dissonantTopWave, highestEndWave, lowestEndWave, type DissonantChoice } from '@towercollect/protocol';
import type { Account } from '@towercollect/protocol/account';
import { count } from '../blocks/format';
import { NumberField, Setting, Switch } from '../ui';

/// The wave a Dissonant run is ended at (since 2026-12-30): on Start for the run to come, and beside what the run in
/// hand does. Its boost goes by the best wave reached and stops growing at wave 5,000, so a run past the wave wanted
/// only takes the farm's hours; until then ending one took somebody there to press End battle.
export function EndWave({ wave, onChange, account, tier, tab, at, late, disabled, hint }: {
  wave: number | null;
  onChange: (wave: number | null) => void;
  account: Account | null | undefined;
  tier: number | null | undefined;
  tab: DissonantChoice;
  /// The wave the run in hand is at: none of the waves offered is one it has passed.
  at?: number | null;
  /// Taken as the field is left, where each change is sent to the capture.
  late?: boolean;
  disabled?: boolean;
  /// In place of what the switch says by itself.
  hint?: ReactNode;
}) {
  const has = tab === 'keep' ? undefined : account?.dissonant?.find((each) => each.tier === tier && each.tab === tab);
  const best = has?.wave ?? 0, past = Math.max(best, at ?? 0);
  // The waves the worth of the run is said for, and the one its boost stops growing at.
  const offered = [...new Set([...(has?.rows ?? []).slice(0, 3).map((row) => row.wave), dissonantTopWave])].filter((each) => each > past).sort((a, b) => a - b);
  const first = (at ?? 0) < dissonantTopWave ? dissonantTopWave : Math.min(highestEndWave, Math.ceil(((at ?? 0) + 100) / 100) * 100);
  const note = wave === null ? null
    : best > 0 && wave <= best ? `The best so far is wave ${count(best)}: a run ended by then adds nothing.`
    : wave > dissonantTopWave ? `Nothing more is gained past wave ${count(dissonantTopWave)}.` : null;
  return (
    <div className="end-wave">
      <Setting label="End at a wave" hint={hint ?? (wave === null ? 'Off: the run goes on until the tower falls' : 'The run is ended there, as if the tower had fallen')}>
        <Switch label="end at a wave" on={wave !== null} disabled={disabled} onChange={(on) => onChange(on ? first : null)} />
      </Setting>
      {wave !== null && (
        <div className="end-wave-pick" role="group" aria-label="wave to end at">
          <NumberField label="end wave" value={wave} min={lowestEndWave} max={highestEndWave} late={late} disabled={disabled} onChange={(next) => { if (next !== null) onChange(next); }} />
          {offered.map((each) => (
            <button key={each} type="button" className={'chip' + (each === wave ? ' on' : '')} aria-pressed={each === wave} aria-label={`Wave ${count(each)}`} disabled={disabled} onClick={() => { if (each !== wave) onChange(each); }}>{count(each)}</button>
          ))}
        </div>
      )}
      {note && <p className="note under">{note}</p>}
    </div>
  );
}
