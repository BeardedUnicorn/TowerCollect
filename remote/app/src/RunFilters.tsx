import type { RunSummary } from '@towercollect/protocol';
import { everyRun, filterChoices, kindFilterNames, sinceNames, sortNames, type RunFilter, type Since, type SortBy } from './runFilter';
import type { Kind } from './mac/runs';
import { Chevron } from './ui';

/// One thing to choose, or any of it.
function Choice({ label, value, options, onChange }: { label: string; value: string; options: Array<[string, string]>; onChange: (value: string) => void }) {
  return (
    <label className="filter-choice">
      <span>{label}</span>
      <span className={'select' + (value === options[0][0] ? '' : ' chosen')}>
        <select value={value} aria-label={label} onChange={(event) => onChange(event.target.value)}>{options.map(([id, name]) => <option key={id} value={id}>{name}</option>)}</select>
        <Chevron down />
      </span>
    </label>
  );
}

/// Which runs are listed and in what order: in a row over the Mac's list, and in a sheet on the phone.
export function RunFilters({ history, filter, onChange }: { history: RunSummary[]; filter: RunFilter; onChange: (filter: RunFilter) => void }) {
  const choices = filterChoices(history);
  const set = (part: Partial<RunFilter>) => onChange({ ...filter, ...part });
  return (
    <div className="run-filters" role="group" aria-label="which runs are listed">
      <Choice label="When" value={filter.since} options={Object.entries(sinceNames)} onChange={(since) => set({ since: since as Since })} />
      {choices.kinds.length > 1 && <Choice label="Kind" value={filter.kind ?? ''} options={[['', 'Any kind'], ...choices.kinds.map((kind): [string, string] => [kind, kindFilterNames[kind]])]} onChange={(kind) => set({ kind: (kind || null) as Kind['kind'] | null })} />}
      {choices.tiers.length > 1 && <Choice label="Tier" value={filter.tier == null ? '' : String(filter.tier)} options={[['', 'Any tier'], ...choices.tiers.map((tier): [string, string] => [String(tier), `Tier ${tier}`])]} onChange={(tier) => set({ tier: tier === '' ? null : Number(tier) })} />}
      {choices.cards.length > 1 && <Choice label="Cards" value={filter.cards ?? ''} options={[['', 'Any cards'], ...choices.cards.map((cards): [string, string] => [cards, cards])]} onChange={(cards) => set({ cards: cards || null })} />}
      <Choice label="Order" value={filter.sort} options={Object.entries(sortNames)} onChange={(sort) => set({ sort: sort as SortBy })} />
      {filter.since === 'between' && (
        <div className="filter-days">
          <label><span>From</span><input type="date" value={filter.from ?? ''} max={filter.to ?? undefined} onChange={(event) => set({ from: event.target.value || null })} /></label>
          <label><span>To</span><input type="date" value={filter.to ?? ''} min={filter.from ?? undefined} onChange={(event) => set({ to: event.target.value || null })} /></label>
        </div>
      )}
    </div>
  );
}

export const cleared = (filter: RunFilter): RunFilter => ({ ...everyRun, sort: filter.sort });
