// The upgrade presets as the Mac app edits them (since 2026-12-21): the player's own file, upgrade-presets.json,
// read and written by the agent, and checked by the tool, which is the one that has to read it. The phone is sent
// none of it.

/// An upgrade the tool can buy in a battle, as the Workshop names it (in-run-upgrades.json). `stat` is the other
/// name the tool takes it by, where it has one (the SDK's: "Defense Percent" for "Defense %"; since 2026-12-27).
export interface PresetStat { name: string; tab: string; max: number; stat?: string }

export interface PresetsRead {
  /// The file as it stands, or the example's where the player has none yet (`missing`).
  text: string;
  /// Tells this text from any other: a save says which one it was made from.
  stamp: string;
  missing?: true;
  stats: PresetStat[];
  /// The game's perks by name (perks.json), for a preset's bans and ranking. None where the table is not there yet.
  perks?: string[];
  /// How many of them the labs let be banned and ranked, by the newest export kept with a run.
  perkSlots?: { ban: number; rank: number };
  /// A capture is running: it takes the presets up at its next battle (since 2026-12-27; until then it went on with
  /// those it was started with), and no past battle is played again beside it.
  capturing: boolean;
}

export type PresetsSaved =
  /// `backup`: where the file as it was is kept, from the TowerCollect folder.
  | { ok: true; stamp: string; backup: string | null }
  /// Nothing was written. `entry` is the place in the preset's list of what the tool would not take, from 1;
  /// `changed`: the file is no longer the one the save was made from.
  | { ok: false; why: string; preset?: string; entry?: number; changed?: true };

/// What a preset would have bought in a kept battle, as the tool prints it.
export interface PresetTried { text: string }

/// A preset beside a battle that was played, at one wave: the levels gained, in the order of the stats asked for.
export interface TriedRow { wave: number; gained: number[]; spent: string; buffer: string; was: number[] | null; wasBuffer: string }
export interface Tried { about: string; visits: number | null; rows: TriedRow[] }

/// Reads `--upgrades-replay`'s two tables. Its columns are the preset's stats, each once, in the list's order:
/// `stats` says how many. Null where the text is not that.
export function triedOf(text: string, stats: number): Tried | null {
  const lines = text.replace(/\u001b\[[0-9;]*m/g, '').split('\n');
  const table = (title: string) => {
    const at = lines.findIndex((line) => line.startsWith(title));
    if (at < 0) return [];
    const rows: string[][] = [];
    // (The line after the title is the heading.)
    for (const line of lines.slice(at + 2)) {
      const cells = line.trim().split(/\s+/);
      if (!/^\d+$/.test(cells[0])) break;
      rows.push(cells);
    }
    return rows;
  };
  const levels = (cells: string[]) => cells.slice(1, 1 + stats).map(Number);
  const played = table('the run as it was');
  const rows = table('the preset, replayed').map((cells, at): TriedRow => {
    const was = played[at];
    return { wave: Number(cells[0]), gained: levels(cells), spent: cells[1 + stats] ?? '', buffer: cells[2 + stats] ?? '', was: was ? levels(was) : null, wasBuffer: was?.[1 + stats] ?? '' };
  });
  if (rows.length === 0 || rows.some((row) => row.gained.length !== stats || row.gained.some(Number.isNaN))) return null;
  const visits = /; (\d+) buying visits/.exec(text);
  return { about: lines.find((line) => line.startsWith('run: '))?.replace(/^run: [^,]*, /, '') ?? '', visits: visits ? Number(visits[1]) : null, rows };
}
