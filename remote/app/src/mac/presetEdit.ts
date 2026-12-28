// The upgrade presets as the editor changes them (since 2026-12-21). The file is the player's own, with notes and
// reasons of theirs in it: a change touches the one field it is of, and all else is written back as it was read,
// what the editor does not know among it.

import type { PresetStat } from '@towercollect/protocol/presets';

export type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
export type Fields = { [key: string]: Json };

/// The file, read. `root` holds every preset and every note, in their order.
export interface PresetFile { root: Fields; ending: string }

export function fileOf(text: string): PresetFile | { why: string } {
  try {
    const root = JSON.parse(text) as Json;
    if (typeof root !== 'object' || root === null || Array.isArray(root)) return { why: 'it is not an object of presets by name' };
    return { root, ending: text.endsWith('\n') ? '\n' : '' };
  } catch (problem) {
    return { why: problem instanceof Error ? problem.message : String(problem) };
  }
}
export const textOf = ({ root, ending }: PresetFile) => JSON.stringify(root, null, 2) + ending;

const isFields = (value: Json | undefined): value is Fields => typeof value === 'object' && value !== null && !Array.isArray(value);
/// (What begins with _ or $ is a note of the player's, as the tool reads it.)
export const presetNamesIn = ({ root }: PresetFile) => Object.keys(root).filter((name) => !/^[_$]/.test(name) && isFields(root[name]));
export const presetIn = ({ root }: PresetFile, name: string): Fields => (isFields(root[name]) ? root[name] : {});
export const entriesOf = (preset: Fields): Fields[] => (Array.isArray(preset.buy) ? preset.buy.filter(isFields) : []);

/// An object with one field changed, in its place; undefined takes it away.
export function withField(fields: Fields, key: string, value: Json | undefined): Fields {
  const next = { ...fields };
  if (value === undefined) delete next[key];
  else next[key] = value;
  return next;
}
const withPreset = (file: PresetFile, name: string, preset: Fields): PresetFile => ({ ...file, root: { ...file.root, [name]: preset } });

export const setField = (file: PresetFile, name: string, key: string, value: Json | undefined) => withPreset(file, name, withField(presetIn(file, name), key, value));
const setEntries = (file: PresetFile, name: string, change: (entries: Fields[]) => Fields[]) => setField(file, name, 'buy', change(entriesOf(presetIn(file, name))));
export const setEntry = (file: PresetFile, name: string, at: number, entry: Fields) => setEntries(file, name, (entries) => entries.map((each, place) => (place === at ? entry : each)));
export const removeEntry = (file: PresetFile, name: string, at: number) => setEntries(file, name, (entries) => entries.filter((_, place) => place !== at));
export const addEntry = (file: PresetFile, name: string, at: number, entry: Fields) => setEntries(file, name, (entries) => [...entries.slice(0, at), entry, ...entries.slice(at)]);
export const moveEntry = (file: PresetFile, name: string, from: number, to: number) => setEntries(file, name, (entries) => {
  const rest = entries.filter((_, place) => place !== from);
  return [...rest.slice(0, to), entries[from], ...rest.slice(to)];
});

/// A preset copied under another name, after the one it is of. What only one preset may answer to (the other card
/// presets, a kind of Dissonant run and its cards, the tournaments) stays with the first: the tool refuses two that claim the same.
export function copyPreset(file: PresetFile, name: string, as: string): PresetFile {
  const copy: Fields = { ...presetIn(file, name) };
  for (const key of ['cardPresets', 'dissonant', 'tournament', 'cards']) delete copy[key];
  return { ...file, root: Object.fromEntries(Object.entries(file.root).flatMap(([key, value]) => (key === name ? [[key, value], [as, copy]] : [[key, value]]))) };
}
export function removePreset(file: PresetFile, name: string): PresetFile {
  const { [name]: _gone, ...root } = file.root;
  return { ...file, root };
}

/// Why a name cannot be a new preset's, or null.
export function nameTaken(file: PresetFile, name: string): string | null {
  const said = name.trim();
  if (!said) return 'Give it a name.';
  if (/^[_$-]/.test(said)) return 'A name cannot begin with _, $ or a dash.';
  const key = said.toLowerCase();
  return presetNamesIn(file).some((each) => [each, ...listOf(presetIn(file, each).cardPresets)].some((one) => one.trim().toLowerCase() === key)) ? 'A preset already goes by that name.' : null;
}

export const listOf = (value: Json | undefined): string[] => (Array.isArray(value) ? value.filter((each): each is string => typeof each === 'string') : []);

/// The perks a preset is played with (since 2026-12-24): those never offered, and the order Auto Pick takes them in.
export type PerkList = 'ban' | 'rank';
const perksIn = (preset: Fields): Fields => (isFields(preset.perks) ? preset.perks : {});
export const perksOf = (preset: Fields, list: PerkList): string[] => listOf(perksIn(preset)[list]);
/// One of the two lists changed. With both of them empty the field goes: the tool refuses a set that names no perk,
/// and a preset without one leaves the game's perks as they are.
export function setPerks(file: PresetFile, name: string, list: PerkList, names: string[]): PresetFile {
  const preset = presetIn(file, name), next = withField(perksIn(preset), list, names.length > 0 ? names : undefined);
  return setField(file, name, 'perks', next.ban === undefined && next.rank === undefined ? undefined : next);
}

/// How far an entry goes: to the highest, to a level, or by levels gained in the battle.
export type Goal = 'max' | 'to' | 'gain';
export const goalOf = (entry: Fields): Goal => (entry.gain !== undefined ? 'gain' : typeof entry.to === 'number' ? 'to' : 'max');
export const levelOf = (entry: Fields): number | null => (typeof entry.gain === 'number' ? entry.gain : typeof entry.to === 'number' ? entry.to : null);
/// An entry with another goal, written where the old one stood, so the file's own order of fields is kept.
export function withGoal(entry: Fields, goal: Goal, level: number): Fields {
  const [key, value]: [string, Json] = goal === 'gain' ? ['gain', Math.max(1, level)] : ['to', goal === 'max' ? 'max' : level];
  const fields = Object.entries(entry), at = fields.findIndex(([each]) => each === 'to' || each === 'gain');
  const rest = fields.filter(([each]) => each !== 'to' && each !== 'gain');
  const place = at < 0 ? rest.length : at;
  return Object.fromEntries([...rest.slice(0, place), [key, value], ...rest.slice(place)]);
}

/// A name as the tool compares it (`upgradeNameKey` in Upgrades.swift): without its case, its spaces or its slashes.
const nameKey = (name: string) => name.toLowerCase().replace(/[^\p{L}\p{N}%]/gu, '');

/// The upgrade an entry names, by either name the tool takes it by. (By the Workshop's alone, and to the letter but
/// for its case, until 2026-12-27: a file written by hand with "Defense Percent" or "Damage/Meter" ran, and here its
/// entry was marked wrong, which keeps the whole file from being saved.)
export function statNamed(stats: PresetStat[], name: Json | undefined): PresetStat | undefined {
  if (typeof name !== 'string') return undefined;
  const key = nameKey(name);
  return stats.find((each) => nameKey(each.name) === key) ?? stats.find((each) => each.stat !== undefined && nameKey(each.stat) === key);
}

/// What is wrong with an entry, as far as can be told here; the tool has the last word.
export function wrongWith(entry: Fields, stats: PresetStat[]): string | null {
  const stat = statNamed(stats, entry.stat);
  if (!stat) return `No upgrade is called "${String(entry.stat ?? '')}".`;
  const level = levelOf(entry);
  return level !== null && level > stat.max ? `${stat.name} goes no higher than ${stat.max}.` : null;
}

/// The stats a preset names, each once, in its order: the columns of a battle played again.
export function statsOf(preset: Fields, stats: PresetStat[]): string[] {
  return [...new Set(entriesOf(preset).flatMap((entry) => statNamed(stats, entry.stat)?.name ?? []))];
}

/// How many entries and settings differ from the file as it was read, for the save's own words.
export function changedPresets(before: PresetFile, now: PresetFile): string[] {
  const names = new Set([...presetNamesIn(before), ...presetNamesIn(now)]);
  return [...names].filter((name) => JSON.stringify(before.root[name] ?? null) !== JSON.stringify(now.root[name] ?? null));
}
