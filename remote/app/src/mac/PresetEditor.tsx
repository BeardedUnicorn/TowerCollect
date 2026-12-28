// The upgrade presets, changed in the app (since 2026-12-21; until then the file was edited by hand). What is
// bought and in which order is the player's own judgment: the editor shows it as the list it is, has the tool
// check it, and can play it on a battle that was kept, before a real one is bought for by it.

import { useCallback, useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import type { RunSummary } from '@towercollect/protocol';
import { triedOf, type PresetStat, type PresetsRead, type PresetsSaved, type PresetTried, type Tried } from '@towercollect/protocol/presets';
import { count, figure } from '../blocks/format';
import { Chevron, ConfirmButton, EmptyState, Fold, Icon, Notice, Page, Panel, Setting, Sheet, Skeleton, Switch } from '../ui';
import { whenOf } from './clock';
import { addEntry, changedPresets, copyPreset, entriesOf, fileOf, goalOf, levelOf, listOf, moveEntry, nameTaken, perksOf, presetIn, presetNamesIn, removeEntry, removePreset, setEntry, setField, setPerks, statNamed, statsOf, textOf, withField, withGoal, wrongWith, type Fields, type Goal, type Json, type PerkList, type PresetFile } from './presetEdit';

/// What the editor asks of the agent.
export interface PresetsDesk {
  read(): Promise<PresetsRead | { why: string }>;
  save(text: string, stamp: string): Promise<PresetsSaved>;
  try(text: string, preset: string, run: string): Promise<PresetTried | { why: string }>;
}

/// The presets as they stand in the editor. The window's own, so another screen and back loses no change.
export interface PresetsDraft {
  read: PresetsRead; before: PresetFile; now: PresetFile; name: string;
  said?: Extract<PresetsSaved, { ok: false }>; saved?: { backup: string | null };
}

const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);
const sentence = (text: string) => capital(text).replace(/\.?$/, '.');
const tabNames: Record<string, string> = { attack: 'Attack', defense: 'Defense', utility: 'Utility', weapons: 'Ultimate Weapons' };

function Pick({ value, label, onChange, children, wrong }: { value: string; label: string; onChange: (value: string) => void; children: ReactNode; wrong?: boolean }) {
  return <span className={'select' + (wrong ? ' wrong' : '')}><select aria-label={label} value={value} onChange={(event) => onChange(event.target.value)}>{children}</select><Chevron down /></span>;
}

/// A whole number typed in, taken as it is typed where it is one that may be, and put right as the field is left.
/// Left empty it is none, where there may be none.
function NumberField({ value, label, onChange, min = 0, max, none, late }: {
  value: number | null; label: string; onChange: (value: number | null) => void; min?: number; max?: number;
  /// What an empty field stands for; without it a field left empty goes back to what it was.
  none?: string;
  /// Taken only as the field is left: what each figure typed on the way to it would do is not wanted.
  late?: boolean;
}) {
  const shown = value === null ? '' : String(value);
  const [typed, setTyped] = useState(shown);
  useEffect(() => setTyped(shown), [shown]);
  const numberOf = (words: string) => { const said = words.replace(/[,\s]/g, ''); return said === '' ? null : Number(said); };
  const typing = (words: string) => {
    setTyped(words);
    const number = numberOf(words);
    if (!late && number !== null && number !== value && Number.isInteger(number) && number >= min && number <= (max ?? number)) onChange(number);
  };
  const take = () => {
    const number = numberOf(typed);
    if (number === null ? none === undefined : !Number.isInteger(number)) return setTyped(shown);
    const next = number === null ? null : Math.min(max ?? number, Math.max(min, number));
    setTyped(next === null ? '' : String(next));
    if (next !== value) onChange(next);
    // A place is the row's own, which the move does not change: the field says it again. (Left saying the number
    // typed, "1" in the third row, it moved whatever stood in that row to the top when it was next left; until
    // 2026-12-27.)
    if (late) setTyped(shown);
  };
  return <input className="number-field" inputMode="numeric" aria-label={label} placeholder={none} value={typed} onChange={(event) => typing(event.target.value)} onBlur={take} onKeyDown={(event) => { if (event.key === 'Enter') take(); else if (event.key === 'Escape') setTyped(shown); }} />;
}

/// Text taken as it is left, for what may be "1.00M" as well as a number.
function WordField({ value, label, onChange, none }: { value: string; label: string; none?: string; onChange: (value: string) => void }) {
  const [typed, setTyped] = useState(value);
  useEffect(() => setTyped(value), [value]);
  const take = () => { if (typed.trim() !== value) onChange(typed.trim()); };
  return <input className="number-field" aria-label={label} placeholder={none} value={typed} onChange={(event) => setTyped(event.target.value)} onBlur={take} onKeyDown={(event) => { if (event.key === 'Enter') take(); }} />;
}

/// A list whose rows are dragged by a handle, or moved by the arrow keys on it.
function useRowDrag(count: number, onMove: (from: number, to: number) => void) {
  const list = useRef<HTMLOListElement>(null);
  const [drag, setDrag] = useState<{ from: number; to: number } | null>(null);
  const last = count - 1;
  const handles = () => list.current?.querySelectorAll<HTMLElement>('.handle');
  // The place under the pointer, by the rows as they lie; near the window's edge the page goes on under it.
  const over = (y: number) => {
    const rows = [...(list.current?.children ?? [])];
    const at = rows.findIndex((row) => y < row.getBoundingClientRect().bottom);
    return at < 0 ? last : at;
  };
  const pointer = useRef(0);
  const dragging = drag !== null;
  useEffect(() => {
    if (!dragging) return;
    const page = list.current?.closest<HTMLElement>('.page');
    const timer = setInterval(() => {
      if (!page) return;
      const { top, bottom } = page.getBoundingClientRect(), y = pointer.current;
      const by = y < top + 70 ? -14 : y > bottom - 50 ? 14 : 0;
      if (by === 0) return;
      page.scrollBy(0, by);
      setDrag((each) => each && { ...each, to: over(y) });
    }, 16);
    return () => clearInterval(timer);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dragging, last]);
  const begin = (event: PointerEvent<HTMLButtonElement>, at: number) => {
    if (event.button !== 0) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    pointer.current = event.clientY;
    setDrag({ from: at, to: at });
  };
  const moved = (event: PointerEvent) => {
    if (!drag) return;
    pointer.current = event.clientY;
    const to = over(event.clientY);
    if (to !== drag.to) setDrag({ ...drag, to });
  };
  const end = () => {
    if (drag && drag.to !== drag.from) onMove(drag.from, drag.to);
    setDrag(null);
  };
  const keyed = (event: KeyboardEvent, at: number) => {
    const to = event.key === 'ArrowUp' ? at - 1 : event.key === 'ArrowDown' ? at + 1 : null;
    if (to === null || to < 0 || to > last) return;
    event.preventDefault();
    onMove(at, to);
    requestAnimationFrame(() => handles()?.[to]?.focus());
  };
  return {
    list,
    /// What a row looks like while one is dragged: the one held, and between which rows it would come down.
    rowClass: (at: number) => (drag?.from === at ? 'dragged' : '') + (drag && drag.to === at && drag.from !== at ? (drag.to < drag.from ? ' before' : ' after') : ''),
    handle: (at: number) => ({
      type: 'button' as const, className: 'handle', title: 'Drag it to its place, or use ↑ and ↓',
      onPointerDown: (event: PointerEvent<HTMLButtonElement>) => begin(event, at), onPointerMove: moved, onPointerUp: end, onPointerCancel: () => setDrag(null),
      onKeyDown: (event: KeyboardEvent) => keyed(event, at),
    }),
  };
}

/// The buying list. An entry is dragged by its handle, moved by the arrow keys on it, or given another number.
function BuyList({ entries, stats, wrongAt, onMove, onEntry, onAdd, onRemove }: {
  entries: Fields[]; stats: PresetStat[]; wrongAt: { entry: number; why: string } | null;
  onMove: (from: number, to: number) => void; onEntry: (at: number, entry: Fields) => void; onAdd: (at: number, entry: Fields) => void; onRemove: (at: number) => void;
}) {
  const { list, rowClass, handle } = useRowDrag(entries.length, onMove);
  return (
    <ol className="buy-list" ref={list} aria-label="what is bought, in order">
      {entries.map((entry, at) => {
        const stat = statNamed(stats, entry.stat), goal = goalOf(entry), level = levelOf(entry);
        const name = stat?.name ?? String(entry.stat ?? '');
        const wrong = wrongAt?.entry === at + 1 ? sentence(wrongAt.why) : wrongWith(entry, stats);
        return (
          <li key={at} className={rowClass(at) + (wrong ? ' wrong' : '')}>
            <button {...handle(at)} aria-label={`move ${name}, ${at + 1} of ${entries.length}`}><Icon name="grip" /></button>
            <NumberField late label={`place of ${name}`} value={at + 1} min={1} max={entries.length} onChange={(to) => { if (to !== null && to - 1 !== at) onMove(at, to - 1); }} />
            <Pick label={`upgrade ${at + 1}`} value={stat?.name ?? name} wrong={!stat} onChange={(next) => {
              const other = statNamed(stats, next);
              // (A level beyond the other's highest would be refused.)
              onEntry(at, { ...(level !== null && other && level > other.max ? withGoal(entry, goal, other.max) : entry), stat: next });
            }}>
              {!stat && <option value={name}>{name || 'choose…'}</option>}
              {['attack', 'defense', 'utility'].map((tab) => <optgroup key={tab} label={tabNames[tab]}>{stats.filter((each) => each.tab === tab).map((each) => <option key={each.name}>{each.name}</option>)}</optgroup>)}
            </Pick>
            <Pick label={`how far ${at + 1}`} value={goal} onChange={(next) => onEntry(at, withGoal(entry, next as Goal, level ?? (next === 'gain' ? 50 : stat?.max ?? 1)))}>
              <option value="gain">levels gained</option><option value="to">to level</option><option value="max">to the highest</option>
            </Pick>
            {goal === 'max' ? <span className="highest">{stat ? count(stat.max) : ''}</span>
              : <NumberField label={`level ${at + 1}`} value={level} min={goal === 'gain' ? 1 : 0} max={stat?.max} onChange={(next) => { if (next !== null) onEntry(at, withGoal(entry, goal, next)); }} />}
            <NumberField label={`from wave ${at + 1}`} none="any" value={typeof entry.fromWave === 'number' ? entry.fromWave : null} onChange={(next) => onEntry(at, withField(entry, 'fromWave', next ?? undefined))} />
            <span className="why" title={typeof entry.why === 'string' ? entry.why : undefined}>{wrong ? <em>{wrong}</em> : typeof entry.why === 'string' ? entry.why : ''}</span>
            <button type="button" className="icon-button" aria-label={`add one after ${at + 1}`} title="Add one after this" onClick={() => onAdd(at + 1, { stat: name, gain: 50 })}><Icon name="plus" /></button>
            <button type="button" className="icon-button" aria-label={`take ${name} out, ${at + 1}`} title="Take out" onClick={() => onRemove(at)}><Icon name="close" /></button>
          </li>
        );
      })}
    </ol>
  );
}

/// The preset's own settings, beside its list.
function Settings({ name, preset, cards, onField }: { name: string; preset: Fields; cards: string[]; onField: (key: string, value: Json | undefined) => void }) {
  const others = listOf(preset.cardPresets);
  const known = [...new Set([...cards, ...others])].filter((each) => each.trim().toLowerCase() !== name.trim().toLowerCase());
  const whole = (key: string) => (typeof preset[key] === 'number' ? preset[key] : null);
  const swap = preset.afterDemonMode as Fields | undefined, late = preset.lateSwap as Fields | undefined, set = preset.cards as Fields | undefined;
  const without = typeof preset.dissonant === 'string' ? preset.dissonant.trim().toLowerCase() : null;
  return (
    <Panel title="Settings">
      <div className="rows">
        {without ? <Setting label="For" hint={`Dissonant runs without ${tabNames[without] ?? without}, whatever the cards`} /> : (
          <div className="also-for">
            <Setting label="Bought for" hint={`The card preset ${name}, and any other picked here`} />
            {known.length > 0 && <div className="also-chips" role="group" aria-label="other card presets it is bought for">
              {known.map((each) => {
                const on = others.includes(each);
                return <button key={each} type="button" className={'chip' + (on ? ' on' : '')} aria-pressed={on} onClick={() => { const next = on ? others.filter((one) => one !== each) : [...others, each]; onField('cardPresets', next.length > 0 ? next : undefined); }}>{each}</button>;
              })}
            </div>}
          </div>
        )}
        {/* A tournament's own preset ("tournament": true; the tool's since 2026-12-24). Until 2026-12-27 the editor showed
            nothing of it: which preset a tournament was bought for by could be seen, and changed, in the file alone. */}
        {!without && <Setting label="For tournaments" hint="Every tournament is bought for by this preset, whatever cards are in use. One preset only">
          <Switch label="bought by in a tournament" on={preset.tournament === true} onChange={(on) => onField('tournament', on ? true : undefined)} />
        </Setting>}
        <Setting label="Free upgrades counted on" hint="Levels expected free within this many waves are not bought"><NumberField label="waves of free upgrades counted on" value={whole('freeHorizonWaves') ?? 0} onChange={(next) => onField('freeHorizonWaves', next ?? 0)} /></Setting>
        <Setting label="Buy every" hint="Waves between two visits; empty: only when the game writes its export"><NumberField label="waves between visits" none="export" min={1} value={whole('everyWaves')} onChange={(next) => onField('everyWaves', next ?? undefined)} /></Setting>
        <Setting label="Cash never spent" hint="A number, or as the game writes it: 1.00M"><WordField label="cash never spent" value={String(preset.keepCash ?? 0)} onChange={(next) => onField('keepCash', next === '' ? 0 : /^\d+(\.\d+)?$/.test(next) ? Number(next) : next)} /></Setting>
        <Setting label="Take turns" hint="Minutes of the battle's cash to each stat; empty: strictly in order"><WordField none="off" label="minutes of cash to a turn" value={preset.bracketMinutes === undefined ? '' : String(preset.bracketMinutes)} onChange={(next) => { const minutes = Number(next); if (next === '') onField('bracketMinutes', undefined); else if (minutes > 0) onField('bracketMinutes', minutes); }} /></Setting>
      </div>
      {(swap || late || set) && (
        <ul className="kept-as-is" aria-label="kept as it is in the file">
          {set && <li><b>Cards</b>{listOf(set.equip).length} for {String(set.preset ?? '')}: {listOf(set.equip).join(', ')}</li>}
          {swap && <li><b>After Demon Mode</b>{String(swap.out ?? '')} out, {String(swap.in ?? '')} in</li>}
          {late && <li><b>From wave {typeof late.wave === 'number' ? late.wave.toLocaleString('en-US') : '?'}</b>{String(late.out ?? '')} out, {String(late.in ?? '')} in</li>}
          <li className="note">Changed in the file only: the editor keeps them as they are.</li>
        </ul>
      )}
      {typeof preset.notes === 'string' && preset.notes && <Fold label="Notes"><p className="note preset-notes">{preset.notes}</p></Fold>}
    </Panel>
  );
}

/// One of a preset's two lists of perks, the most wanted first. The rows past what the labs allow today stand under a
/// line: the tool takes them up once a lab gives more.
function PerkRows({ label, names, perks, taken, slots, past, onNames }: {
  label: string; names: string[]; perks: string[];
  /// Those in either list: a perk stands in one of them, once.
  taken: string[]; slots?: number; past: string; onNames: (names: string[]) => void;
}) {
  const { list, rowClass, handle } = useRowDrag(names.length, (from, to) => {
    const rest = names.filter((_, place) => place !== from);
    onNames([...rest.slice(0, to), names[from], ...rest.slice(to)]);
  });
  const same = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();
  const free = perks.filter((each) => !taken.some((one) => same(one, each)));
  return (
    <div className="perk-set">
      <h4>{label}{slots !== undefined && <small>{slots} today</small>}</h4>
      {names.length > 0 && (
        <ol className="buy-list perk-list" ref={list} aria-label={label}>
          {names.map((name, at) => (
            <li key={name} className={rowClass(at) + (slots !== undefined && at >= slots ? ' past' : '')} title={slots !== undefined && at >= slots ? past : undefined}>
              <button {...handle(at)} aria-label={`move ${name}, ${at + 1} of ${names.length}`}><Icon name="grip" /></button>
              <span className="place">{at + 1}</span>
              <span className="perk-name">{name}</span>
              <button type="button" className="icon-button" aria-label={`take out ${name}`} title="Take out" onClick={() => onNames(names.filter((_, place) => place !== at))}><Icon name="close" /></button>
            </li>
          ))}
        </ol>
      )}
      {free.length > 0 && <Pick label={`add to: ${label}`} value="" onChange={(next) => { if (next) onNames([...names, next]); }}><option value="">Add a perk…</option>{free.map((each) => <option key={each}>{each}</option>)}</Pick>}
    </div>
  );
}

/// The perks its battles are played with, set in the game before one starts.
function Perks({ preset, perks, slots, onPerks }: { preset: Fields; perks: string[]; slots?: PresetsRead['perkSlots']; onPerks: (list: PerkList, names: string[]) => void }) {
  const ban = perksOf(preset, 'ban'), rank = perksOf(preset, 'rank'), taken = [...ban, ...rank];
  const why = (preset.perks as Fields | undefined)?.why;
  return (
    <Panel title="Perks">
      <p className="note">{taken.length > 0 ? 'Set in the game at the main menu, before a battle starts.' : 'None named: the game\'s bans and ranking stay as they are.'}</p>
      <PerkRows label="Never offered" names={ban} perks={perks} taken={taken} slots={slots?.ban} past="Banned once the Ban Perks lab gives another slot" onNames={(names) => onPerks('ban', names)} />
      <PerkRows label="Auto Pick, in this order" names={rank} perks={perks} taken={taken} slots={slots?.rank} past="Ranked once the Auto Pick Ranking lab gives another slot" onNames={(names) => onPerks('rank', names)} />
      {typeof why === 'string' && why && <Fold label="Why"><p className="note preset-notes">{why}</p></Fold>}
    </Panel>
  );
}

/// The preset as it stands here, played on a battle that was kept.
function TryIt({ stats, runs, capturing, onTry }: { stats: string[]; runs: RunSummary[]; capturing: boolean; onTry: (run: string) => Promise<PresetTried | { why: string }> }) {
  const [run, setRun] = useState('');
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState<{ tried: Tried; stats: string[] } | { why: string } | null>(null);
  const [wave, setWave] = useState<number | null>(null);
  // (Another preset is another question.)
  const picked = runs.some((each) => each.id === run) ? run : runs[0]?.id ?? '';
  const go = async () => {
    setBusy(true);
    const answer = await onTry(picked);
    setBusy(false);
    if ('why' in answer) return setSaid(answer);
    const tried = triedOf(answer.text, stats.length);
    setWave(null);
    setSaid(tried ? { tried, stats } : { why: 'the capture answered in a form this app does not read' });
  };
  const shown = said && 'tried' in said ? said : null;
  const row = shown && (shown.tried.rows.find((each) => each.wave === wave) ?? shown.tried.rows[shown.tried.rows.length - 1]);
  return (
    <Panel title="Try on a past battle" className="preset-try">
      <p className="note">Buys by this list with the cash and the free upgrades a battle of yours had. The game is not touched.</p>
      {runs.length === 0 ? <EmptyState compact>No battle has been kept yet.</EmptyState> : (
        <div className="try-row">
          <Pick label="the past battle" value={picked} onChange={setRun}>{runs.map((each) => { const battle = each.battles[each.battles.length - 1]; return <option key={each.id} value={each.id}>{`${whenOf(each.started)} · Tier ${battle.tier} · wave ${count(battle.lastWave)}`}</option>; })}</Pick>
          <button type="button" className={'button' + (busy ? ' busy' : '')} disabled={busy || capturing || stats.length === 0} onClick={() => void go()}>{busy ? 'Playing it again…' : 'Try it'}</button>
        </div>
      )}
      {capturing && <Notice tone="info">A capture is running: a past battle is played again once it has ended.</Notice>}
      {said && 'why' in said && <Notice>{sentence(said.why)}</Notice>}
      {shown && row && (
        <div aria-live="polite">
          <div className="try-row">
            <span className="label">At wave</span>
            <Pick label="at wave" value={String(row.wave)} onChange={(next) => setWave(Number(next))}>{shown.tried.rows.map((each) => <option key={each.wave} value={each.wave}>{count(each.wave)}</option>)}</Pick>
            <span className="note">{row.spent} spent{shown.tried.visits !== null ? ` · ${count(shown.tried.visits)} visits in all` : ''}</span>
          </div>
          <table className="table few">
            <thead><tr><th scope="col">Levels gained</th><th scope="col">This list</th><th scope="col">As it was</th><th scope="col">Change</th></tr></thead>
            <tbody>
              {shown.stats.map((stat, at) => { const was = row.was?.[at], by = was === undefined ? null : row.gained[at] - was; return <tr key={stat}><th scope="row">{stat}</th><td>{count(row.gained[at])}</td><td>{was === undefined ? '–' : count(was)}</td><td className={by ? (by > 0 ? 'more' : 'less') : ''}>{by === null ? '–' : by > 0 ? `+${count(by)}` : by < 0 ? `−${count(-by)}` : 'same'}</td></tr>; })}
              {row.buffer && <tr><th scope="row" title="Max Recovery × Health, over the workshop's own">Health with recovery</th><td>{row.buffer.replace('x', '×')}</td><td>{row.wasBuffer.replace('x', '×') || '–'}</td><td /></tr>}
            </tbody>
          </table>
          <p className="note">The cash is the battle's own, whatever is bought, and free levels are shared evenly over each tab: a comparison, not a forecast.</p>
        </div>
      )}
    </Panel>
  );
}

export function PresetEditor({ desk, draft: [draft, setDraft], cards, history, capturing, onBack }: {
  desk: PresetsDesk; draft: [PresetsDraft | null, (next: PresetsDraft | null) => void]; cards: string[]; history: RunSummary[]; onBack: () => void;
  /// A capture is running now (the file may have been read before one was).
  capturing: boolean;
}) {
  const [failed, setFailed] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [copying, setCopying] = useState<string | null>(null);
  const open = useCallback(async (name?: string) => {
    setFailed(null);
    const read = await desk.read();
    if ('why' in read) return setFailed(read.why);
    const file = fileOf(read.text);
    if ('why' in file) return setFailed(`upgrade-presets.json cannot be read: ${file.why}. Put it right in a text editor, and open this again`);
    const names = presetNamesIn(file);
    setDraft({ read, before: file, now: file, name: name && names.includes(name) ? name : names[0] ?? '' });
  }, [desk, setDraft]);
  // The draft as it stands now, for what is asked of the tool and answered later (`save`).
  const latest = useRef(draft);
  // Read as the editor is opened, but never over changes that are not saved.
  const dirty = draft ? textOf(draft.now) !== textOf(draft.before) : false;
  const first = useRef(true);
  useEffect(() => {
    if (!first.current) return;
    first.current = false;
    if (!dirty) void open(draft?.name);
  }, [dirty, draft, open]);
  // The presets for the battles kept, the newest first.
  const runs = useMemo(() => history.filter((run) => !run.live && run.battles.length > 0).slice(0, 40), [history]);

  // What a save was refused for is brought into view: the entry marked, or the head of the page where it is said.
  const said = draft?.said;
  useEffect(() => {
    if (said) (document.querySelector('.buy-list li.wrong') ?? document.querySelector('.mac-presets .notice'))?.scrollIntoView?.({ block: 'center' });
  }, [said]);

  const back = <button type="button" className="button quiet" onClick={onBack}>Back to Start</button>;
  if (!draft) {
    return (
      <Page title="Upgrade presets" context="What the capture buys in a battle, and in which order" actions={back} className="mac-presets">
        {failed ? <EmptyState title="The presets could not be read"><p>{sentence(failed)}</p><button type="button" className="button" onClick={() => void open()}>Try again</button></EmptyState> : <><Skeleton height={48} /><Skeleton height={320} /></>}
      </Page>
    );
  }
  latest.current = draft;
  const { now, name, read } = draft;
  const names = presetNamesIn(now), preset = presetIn(now, name), entries = entriesOf(preset);
  const edit = (next: PresetFile, as = name) => setDraft({ ...draft, now: next, name: as, said: undefined, saved: undefined });
  const changed = changedPresets(draft.before, now);
  const wrong = names.reduce((sum, each) => sum + entriesOf(presetIn(now, each)).filter((entry) => wrongWith(entry, read.stats)).length, 0);
  const save = async () => {
    setBusy(true);
    const text = textOf(now);
    const answer = await desk.save(text, read.stamp);
    setBusy(false);
    // What was changed while the tool read the file through (some seconds) stands, as changes not saved yet. (Until
    // 2026-12-27 the draft as it was at the press took its place, and they were gone under "Saved".)
    const since = latest.current ?? draft;
    if (answer.ok) setDraft({ ...since, read: { ...since.read, text, stamp: answer.stamp, missing: undefined }, before: now, said: undefined, saved: { backup: answer.backup } });
    // The preset it is in is shown, with the entry marked.
    else setDraft({ ...since, said: answer, saved: undefined, name: answer.preset && names.includes(answer.preset) ? answer.preset : since.name });
  };
  const copy = copying === null ? null : nameTaken(now, copying);
  return (
    <Page
      title="Upgrade presets" className="mac-presets"
      context={dirty ? `Not saved${said ? '' : ' yet'}: ${changed.join(', ')}` : draft.saved ? 'Saved' : read.missing ? 'The example: save it as your own once it is changed' : 'What the capture buys in a battle, and in which order'}
      actions={<>
        {back}
        {dirty && <ConfirmButton className="quiet" label="Discard" title="Discard the changes?" question={`What was changed in ${changed.join(', ')} since the last save is lost.`} confirm="Discard them" tone="warn" onConfirm={() => void open(name)} disabled={busy} />}
        <button type="button" className={'button solid' + (busy ? ' busy' : '')} disabled={!dirty || busy || wrong > 0} onClick={() => void save()}>{busy ? 'Checking…' : 'Save'}</button>
      </>}
    >
      {said && (
        <Notice>
          {said.changed ? <><b>Not saved.</b> The file was changed outside the app since it was opened here. Read it again to go on from it: the changes made here are lost with that. <button type="button" className="link-quiet" onClick={() => void open(name)}>Read it again</button></>
            : <><b>Not saved.</b> {said.preset ? `${said.preset}${said.entry ? `, number ${said.entry}` : ''}: ` : ''}{said.preset ? said.why : capital(said.why)}</>}
        </Notice>
      )}
      {failed && <Notice>{sentence(failed)}</Notice>}
      {draft.saved && <Notice tone="good">Saved. {draft.saved.backup ? `The file as it was is kept as ${draft.saved.backup}. ` : ''}{capturing ? 'The capture that is running takes these up at its next battle: the current battle is bought for as it was.' : 'The next run buys by these.'}</Notice>}
      {wrong > 0 && <Notice>{wrong === 1 ? 'One entry' : `${wrong} entries`} cannot be saved as {wrong === 1 ? 'it stands: it is' : 'they stand: they are'} marked in {names.filter((each) => entriesOf(presetIn(now, each)).some((entry) => wrongWith(entry, read.stats))).join(', ')}.</Notice>}
      <div className="preset-names" role="tablist" aria-label="presets">
        {names.map((each) => <button key={each} type="button" role="tab" aria-selected={each === name} className={'chip' + (each === name ? ' on' : '')} onClick={() => setDraft({ ...draft, name: each })}>{each}{changed.includes(each) && <i className="edited" role="img" aria-label="changed" />}</button>)}
        <button type="button" className="chip add" disabled={!name} onClick={() => setCopying('')}>+ Copy of {name}</button>
      </div>
      {name && (
        <div className="preset-panes">
          <Panel title={name} aside={`${count(entries.length)} ${entries.length === 1 ? 'entry' : 'entries'}, bought from the top`} className="preset-list">
            {entries.length > 0 ? (
              <>
                <div className="buy-head" aria-hidden="true"><span /><span>No.</span><span>Upgrade</span><span>How far</span><span>Level</span><span>From wave</span><span>Why</span></div>
                <BuyList
                  entries={entries} stats={read.stats} wrongAt={said?.preset === name && said.entry ? { entry: said.entry, why: said.why } : null}
                  onMove={(from, to) => edit(moveEntry(now, name, from, to))} onEntry={(at, entry) => edit(setEntry(now, name, at, entry))}
                  onAdd={(at, entry) => edit(addEntry(now, name, at, entry))} onRemove={(at) => edit(removeEntry(now, name, at))}
                />
              </>
            ) : <EmptyState compact>Nothing is bought by this preset.</EmptyState>}
            <button type="button" className="button add-entry" onClick={() => edit(addEntry(now, name, entries.length, { stat: read.stats.find((each) => each.name === 'Health')?.name ?? read.stats[0].name, to: 'max' }))}>Add an upgrade</button>
          </Panel>
          <div className="preset-side">
            <Settings name={name} preset={preset} cards={cards} onField={(key, value) => edit(setField(now, name, key, value))} />
            {(read.perks || preset.perks) && <Perks preset={preset} perks={read.perks ?? []} slots={read.perkSlots} onPerks={(list, names) => edit(setPerks(now, name, list, names))} />}
            <TryIt key={name} stats={statsOf(preset, read.stats)} runs={runs} capturing={capturing} onTry={(run) => desk.try(textOf(now), name, run)} />
            {names.length > 1 && <ConfirmButton className="quiet" label={`Remove ${name}`} title={`Remove ${name}?`} question="The preset and its list go once you save. Runs with its cards then buy nothing, and a saved setup that names it goes by the cards." confirm="Remove it" tone="bad" onConfirm={() => edit(removePreset(now, name), names.find((each) => each !== name))} />}
          </div>
        </div>
      )}
      <Sheet open={copying !== null} onClose={() => setCopying(null)} label={`copy ${name}`}>
        <h3>Copy {name}</h3>
        <p>The copy has the same list and settings, and is bought for the card preset it is named after.</p>
        <form onSubmit={(event) => { event.preventDefault(); if (copying === null || copy) return; edit(copyPreset(now, name, copying.trim()), copying.trim()); setCopying(null); }}>
          <label className="field"><span>Name</span><input data-autofocus value={copying ?? ''} maxLength={40} onChange={(event) => setCopying(event.target.value)} /></label>
          <p className="note">{copying ? copy ?? ' ' : ' '}</p>
          <div className="sheet-buttons">
            <button type="button" className="button" onClick={() => setCopying(null)}>Cancel</button>
            <button type="submit" className="button solid" disabled={copy !== null}>Copy</button>
          </div>
        </form>
      </Sheet>
    </Page>
  );
}
