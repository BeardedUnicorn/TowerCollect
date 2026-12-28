// The upgrade presets for the Mac app's editor (since 2026-12-21). The file is the player's own and is kept by
// nobody else, so it is written with care: only a file the tool itself has read through, only over the one the
// change was made from, with a copy of that one kept, and in one step.

import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import type { PresetStat, PresetsRead, PresetsSaved, PresetTried } from '@towercollect/protocol/presets';

export interface PresetsParts {
  /// What the tool is started by: macOS's own way to run a program at background priority, as it may run beside a
  /// capture. Another is given only by the tests, on a machine that has none (GitHub's Linux).
  gently?: readonly [string, ...string[]];
  repo: string;
  /// The capture tool as built, or null.
  tool: () => string | null;
  capturing: () => boolean;
  /// A run's folders under `out`, by its id; null for one the agent does not know.
  folders: (run: string) => string[] | null;
  /// Where the runs are.
  out: string;
  /// Told when the file has been written.
  saved?: (backup: string | null) => void;
}

/// Far more than any presets file: the longest there is has 66 KB.
const mostText = 900_000;

const stampOf = (text: string) => createHash('sha256').update(text).digest('hex').slice(0, 24);

/// What the tool said of a file it would not read, and where in it: "preset Farm, buy entry 2: no upgrade is
/// called ...".
export function refusalOf(said: string): { why: string; preset?: string; entry?: number } {
  const why = (said.trim().split('\n').pop() ?? '').replace(/^--[a-z-]+: /, '');
  const entry = /^preset (.+), buy entry (\d+):? (.+)$/s.exec(why);
  if (entry) return { why: entry[3], preset: entry[1], entry: Number(entry[2]) };
  const preset = /^preset (.+?): (.+)$/s.exec(why);
  if (preset) return { why: preset[2], preset: preset[1] };
  return { why };
}

export class Presets {
  private saving = false;
  constructor(private parts: PresetsParts) {}

  private get file() {
    const file = `${this.parts.repo}/upgrade-presets.json`;
    // (One that is a link to a file kept elsewhere stays a link.)
    return existsSync(file) ? realpathSync(file) : file;
  }

  read(): PresetsRead {
    const missing = !existsSync(this.file);
    const text = readFileSync(missing ? `${this.parts.repo}/upgrade-presets.example.json` : this.file, 'utf8');
    return { text, stamp: missing ? 'none' : stampOf(text), ...(missing ? { missing: true as const } : {}), stats: this.stats(), ...this.perks(), capturing: this.parts.capturing() };
  }

  private stats(): PresetStat[] {
    try {
      const { upgrades } = JSON.parse(readFileSync(`${this.parts.repo}/in-run-upgrades.json`, 'utf8')) as { upgrades: Array<{ name: string; stat?: string; tab: string; maxLevel: number }> };
      return upgrades.map(({ name, stat, tab, maxLevel }) => ({ name, tab, max: maxLevel, ...(stat && stat !== name ? { stat } : {}) }));
    } catch {
      throw new Error('The table of upgrades is not there yet: a capture writes it as it starts');
    }
  }

  /// The perks a preset may name, and how many of them the labs let be banned and ranked. Neither is needed to edit
  /// a preset, so what cannot be read is left out.
  private perks(): Pick<PresetsRead, 'perks' | 'perkSlots'> {
    let perks: string[];
    try {
      perks = (JSON.parse(readFileSync(`${this.parts.repo}/perks.json`, 'utf8')) as { perks: Array<{ name: string }> }).perks.map((each) => each.name);
    } catch {
      return {};
    }
    const perkSlots = this.perkSlots();
    return { perks, ...(perkSlots ? { perkSlots } : {}) };
  }

  /// By the lab levels in the newest export kept with a run: a run's folder and an export's name both begin with
  /// when they were made. (Only the last few runs are looked through: some are kept without exports.)
  private perkSlots(): PresetsRead['perkSlots'] {
    const newest = (folder: string, name: RegExp) => { try { return readdirSync(folder).filter((each) => name.test(each)).sort().reverse(); } catch { return []; } };
    for (const run of newest(this.parts.out, /^\d{4}-\d\d-\d\dT/).slice(0, 10)) {
      const folder = `${this.parts.out}/${run}/exports`;
      // ("b2-2026-…-rewrite.json": the battle's number, then the time.)
      const [last] = newest(folder, /\.json$/).sort((a, b) => b.replace(/^b\d+-/, '').localeCompare(a.replace(/^b\d+-/, '')));
      if (!last) continue;
      try {
        const labs = (JSON.parse(readFileSync(`${folder}/${last}`, 'utf8')) as { ResearchLevel?: number[] }).ResearchLevel;
        // (The labs' places in the game's list, as in PerkLoadout.swift: Ban Perks, Auto Pick Ranking.)
        const ban = labs?.[87], rank = labs?.[153];
        if (typeof ban === 'number' && typeof rank === 'number') return { ban, rank };
      } catch { /* an export cut short: an older run's does */ }
    }
    return undefined;
  }

  /// Runs the tool on presets that are not (yet) the player's: from a file of their own, in a folder of its own.
  /// Nothing it is asked for here taps the game.
  private async asked(text: string, args: (file: string) => string[], ms: number): Promise<{ ok: boolean; out: string; said: string }> {
    const tool = this.parts.tool();
    if (!tool) throw new Error('The capture is not built yet, and it is what checks the presets');
    const [program, ...before] = this.parts.gently ?? ['/usr/sbin/taskpolicy', '-b'];
    const folder = mkdtempSync(path.join(tmpdir(), 'tc-presets-'));
    try {
      const file = path.join(folder, 'presets.json');
      writeFileSync(file, text, { mode: 0o600 });
      return await new Promise((done) => {
        execFile(program, [...before, tool, ...args(file)], { cwd: this.parts.repo, timeout: ms, maxBuffer: 8 << 20 }, (error, stdout, stderr) => {
          done({ ok: !error, out: String(stdout), said: String(stderr).trim() || (error?.message.split('\n')[0] ?? '') });
        });
      });
    } finally {
      rmSync(folder, { recursive: true, force: true });
    }
  }

  /// Why the tool would not read these presets, or null when it would.
  private async refusal(text: string): Promise<ReturnType<typeof refusalOf> | null> {
    const { ok, out, said } = await this.asked(text, (file) => ['--upgrades-plan', '--upgrade-presets', file], 30_000);
    // The presets are read before all else. What it may stop at after that (no export of the game's to be found, a
    // card preset in use that no preset answers to) is nothing against them.
    if (ok || out.startsWith('export: ') || /the game's export \(tool_export\.json\)/.test(said)) return null;
    return refusalOf(said);
  }

  async save(text: string, stamp: string): Promise<PresetsSaved> {
    if (this.saving) return { ok: false, why: 'Not saved: another save is under way' };
    this.saving = true;
    try {
      if (text.length > mostText) return { ok: false, why: 'Not saved: that is too long to be upgrade presets' };
      const file = this.file;
      // Looked at before the check, to say so at once, and again after it, just before the file is written over.
      const changed = () => (existsSync(file) ? stampOf(readFileSync(file, 'utf8')) : 'none') !== stamp;
      const moved: PresetsSaved = { ok: false, changed: true, why: 'Not saved: the presets were changed outside the app since they were opened' };
      if (changed()) return moved;
      const refused = await this.refusal(text);
      if (refused) return { ok: false, ...refused };
      if (changed()) return moved;
      let backup: string | null = null;
      if (existsSync(file)) {
        const at = new Date(), two = (value: number) => String(value).padStart(2, '0');
        const name = `upgrade-presets-${at.getFullYear()}-${two(at.getMonth() + 1)}-${two(at.getDate())}T${two(at.getHours())}-${two(at.getMinutes())}-${two(at.getSeconds())}`;
        const folder = `${this.parts.out}/presets-backup`;
        mkdirSync(folder, { recursive: true });
        // (Never over another copy: two saves in one second keep both.)
        let kept = `${folder}/${name}.json`;
        for (let more = 2; existsSync(kept); more += 1) kept = `${folder}/${name}-${more}.json`;
        copyFileSync(file, kept);
        backup = path.relative(this.parts.repo, kept);
      }
      writeFileSync(`${file}.new`, text);
      renameSync(`${file}.new`, file);
      this.parts.saved?.(backup);
      return { ok: true, stamp: stampOf(text), backup };
    } finally {
      this.saving = false;
    }
  }

  /// What a preset would have bought in a run that was kept: the tool plays its exports again.
  async try(text: string, preset: string, run: string): Promise<PresetTried> {
    if (this.parts.capturing()) throw new Error('A capture is running: a past battle can be played again once it has ended');
    const folders = this.parts.folders(run);
    if (!folders) throw new Error('That run is not among those the agent knows');
    if (preset.startsWith('-')) throw new Error('A preset whose name begins with a dash cannot be tried');
    let why = 'Nothing of that run is kept on the Mac';
    // A run in several folders is gone on with in the last: the game's own count of what the battle earned is whole there.
    for (const folder of [...folders].reverse()) {
      const { ok, out, said } = await this.asked(text, (file) => ['--upgrades-replay', path.join(this.parts.out, path.basename(folder)), preset, '--upgrade-presets', file], 60_000);
      if (ok) return { text: out };
      const refused = refusalOf(said);
      why = /has no export of a battle/.test(refused.why) ? 'This run was kept without the game\'s exports, which a battle is played again from' : [refused.preset && `Preset ${refused.preset}${refused.entry ? `, entry ${refused.entry}` : ''}`, refused.why].filter(Boolean).join(': ');
    }
    throw new Error(why);
  }
}
