// The queue of battles (since 2026-12-21). The tool holds one battle to come after the one in hand; the list
// is kept here, and the next entry is handed over once a battle is under way.
//
// What it holds to: no entry ever ends a battle (each is asked for "next"); a tournament is entered by the free
// ticket alone; and after a stop, a failed start or a start of the agent the queue stands still, and says why,
// until Continue is pressed. A capture that is started again by ./capture after a crash is no stop: the tool
// that comes back has forgotten the battle it was given, and is given it again.
//
// Auto-restart is off while anything is queued (the player's choice of 2026-12-23): the battles of the queue are
// played, and the tool stops after the last, or at the end of the battle in hand where the queue stands still. It
// is not put back on after: that is the player's to do, once the queue is empty.

import type { Collect, CommandArgs, RemoteStatus } from '@towercollect/protocol';
import { battleOf, mostQueued, type QueueEntry, type StartQueue } from '@towercollect/protocol/plans';
import { afterColon, sentence, sentences } from './rules.ts';

export interface Said { done: boolean; message: string }

export interface QueueParts {
  /// Asks the capture in hand to do something, and waits for its word.
  ask(name: string, args: CommandArgs): Promise<Said>;
  /// Tells it something no word is waited for.
  tell(name: string, args: CommandArgs): void;
  /// Whether a capture has the line, and what it last said.
  attached(): boolean;
  status(): RemoteStatus | null;
  /// The queue is another than it was: it is kept, and told.
  changed(): void;
  /// It stands still, and why. `news` where nothing else tells the player.
  waits(why: string, news: boolean): void;
  /// How long after a battle is started the next one is handed over: the tool sets the battle up first.
  settleMs?: number;
}

const everyCollect: Collect[] = ['gems', 'demon', 'upgrades'];
/// Why the queue stands still, as the apps show it and as it is kept with the queue: a sentence, since 2026-12-24.
/// But this one, which the phone's Queue goes by to call its button "Start the queue": its words stay as they
/// were until the apps are told that by a field. (One kept from before that day is small too.)
export const nothingRuns = 'no capture is running';
const captureEnded = 'The capture ended', agentStarted = 'The agent was started again';

/// An entry as it is kept: a tournament is entered by the free ticket alone.
function queued({ id, start: { ticketGems: _gems, ...start } }: QueueEntry): QueueEntry { return { id, start }; }

export class BattleQueue {
  private entries: QueueEntry[] = [];
  private next: string | null = null;
  private waiting: string | null = null;
  /// Hand-overs and removals, one after the other.
  private line: Promise<unknown> = Promise.resolve();
  private busy = false;
  /// Counts what makes an answer still on its way of no account: a battle started, the tool gone, a start by hand.
  private turn = 0;
  private notBefore = 0;
  /// A battle asked for by hand comes first: nothing is handed over until it has started.
  private byHand = false;
  /// The tool said it keeps the tournament for the next battle's end (the battery was low).
  private held = false;
  /// The presets taken for the battle to come: put back where the entry that wanted them is taken out.
  private given: { cards?: string; workshop?: string } = {};
  /// The tool was told to turn auto-restart off, and has yet to say that it is.
  private restartTold = false;
  /// The tool has said it is in the game with no battle showing, and waits for one (`toolWaits`).
  private waitsForBattle = false;
  /// The capture in hand has had a battle of the queue handed to it: it is the queue's, and a tool of it that waits
  /// for a battle is given the next. (Not a capture just started for a battle asked for by hand, which may say it
  /// waits a moment before it starts that battle itself: the queue's would be started in its place.)
  private engaged = false;
  /// What waits in the tool for the battle in hand to end is a battle of this queue: it was handed over, or the
  /// capture was started with it. One that waits there and is not (`startNext` in the tool's status, with this
  /// false) was asked for by hand, from Start: it is played first, and the queue's first is handed over once it has
  /// started (since 2026-12-28). `byHand` says as much of a start this agent passed on with the queue filled; this
  /// goes by the tool's own word, so it also holds for a capture started for a battle that found one in hand, and
  /// for a battle queued after the start by hand. Until then the queue's first took such a battle's place: on
  /// 2026-12-28 a capture was started for "Tier 7 next" with a battle in hand, Tier 15 and Tier 7 were queued, and
  /// Start's Tier 7 was never played.
  private gave = false;

  constructor(private parts: QueueParts) {}

  /// The queue as it was kept: it stands still, for the battle in hand is not known to be the one it was.
  restore(kept: StartQueue | null | undefined) {
    this.entries = (kept?.entries ?? []).slice(0, mostQueued);
    this.next = kept?.next ?? null;
    this.waiting = this.entries.length > 0 ? kept?.waiting ?? agentStarted : null;
  }

  said(): StartQueue | null {
    return this.entries.length === 0 ? null : { entries: this.entries, next: this.next, waiting: this.waiting };
  }

  get first(): QueueEntry | null { return this.entries[0] ?? null; }

  /// `to` is its place, from 0: the end when none is said.
  async add(entry: QueueEntry, to?: number): Promise<Said> {
    return this.inLine(async () => {
      if (this.entries.length >= mostQueued) return { done: false, message: `Not added: the queue holds ${mostQueued} battles at the most` };
      if (this.entries.some((each) => each.id === entry.id)) return { done: false, message: 'That battle is in the queue already' };
      if (this.entries.length === 0) this.waiting = this.parts.attached() ? null : nothingRuns;
      const all = [...this.entries];
      all.splice(Math.max(0, Math.min(all.length, to ?? all.length)), 0, queued(entry));
      this.entries = all;
      this.settle();
      return { done: true, message: `${battleOf(entry.start)} is in the queue` };
    });
  }

  /// Puts a battle in place of the one of its id (since 2026-12-23). One the tool has been given is given again.
  async edit(entry: QueueEntry): Promise<Said> {
    return this.inLine(async () => {
      if (!this.entries.some((each) => each.id === entry.id)) return { done: false, message: 'That battle is not in the queue any more' };
      // (Changed here alone, the tool would play the one it has, and then this.)
      if (this.next === entry.id && this.refusedNow(entry)) return { done: false, message: 'Not changed: the capture has this battle already, and a tournament battle is on. Its Workshop preset can be changed when that has ended.' };
      this.entries = this.entries.map((each) => (each.id === entry.id ? queued(entry) : each));
      if (this.next === entry.id) this.next = null;
      this.settle();
      return { done: true, message: `${battleOf(entry.start)} is in the queue` };
    });
  }

  /// Whether the tool would refuse an entry just now. The Workshop is the player's while a tournament's battle is
  /// in hand: one that wants another is asked for after it.
  private refusedNow({ start }: QueueEntry): boolean {
    return !!this.parts.status()?.tournament && !!start.workshop && !this.inUseAlready('workshop', start.workshop);
  }

  /// Another may be first now: it is handed over in place of the one the tool has, or, where the tool would
  /// refuse it, comes after that one.
  private anotherFirst() {
    const first = this.first;
    if (this.next !== null && first && first.id !== this.next && !this.refusedNow(first)) this.next = null;
  }

  /// The entries are other than they were: told, and the first is handed over where the tool has another. Not
  /// waited for: the tool may be minutes in coming to it, and the player's word has been taken.
  private settle() {
    this.anotherFirst();
    this.parts.changed();
    void this.inLine(() => this.handOver(false));
  }

  async move(id: string, to: number): Promise<Said> {
    return this.inLine(async () => {
      const entry = this.entries.find((each) => each.id === id);
      if (!entry) return { done: false, message: 'That battle is not in the queue any more' };
      const rest = this.entries.filter((each) => each.id !== id);
      rest.splice(Math.max(0, Math.min(rest.length, to)), 0, entry);
      this.entries = rest;
      this.anotherFirst();
      this.parts.changed();
      await this.handOver(false);
      return { done: true, message: '' };
    });
  }

  async remove(id: string): Promise<Said> {
    return this.inLine(async () => {
      if (!this.entries.some((each) => each.id === id)) return { done: true, message: '' };
      const rest = this.entries.filter((each) => each.id !== id);
      if (this.next === id && rest.length === 0 && this.parts.attached()) {
        // The tool has it, and nothing comes in its place: it is told that none is asked for. Not behind a
        // tournament's battle, where that would take away the farm the tool goes back to.
        if (this.parts.status()?.tournament) return { done: false, message: 'Not taken out: the capture has this battle already, and a tournament battle is on. Take it out when that has ended.' };
        const turn = this.turn;
        const said = await this.parts.ask('start', { kind: 'inHand', when: 'next' });
        if (!said.done) return said;
        this.gave = false;
        if (turn === this.turn) await this.putBack();
      }
      this.entries = this.entries.filter((each) => each.id !== id);
      if (this.next === id) this.next = null;
      if (this.entries.length === 0) this.waiting = null;
      this.parts.changed();
      await this.handOver(false);
      return { done: true, message: '' };
    });
  }

  /// Continue, with a capture running: the first entry is handed over at once.
  async go(): Promise<Said> {
    return this.inLine(async () => {
      if (this.entries.length === 0) return { done: false, message: 'The queue is empty' };
      this.waiting = null;
      // Continue hands the first entry over now, whatever a tool was given before: asked for again, it is the same
      // battle to come. (An entry given before the agent was started again was still held to be with the tool: nothing
      // was handed over, "The queue goes on" was said, and with auto-restart turned off for the queue the capture
      // stopped at the battle's end with the queue unplayed. Seen in the code on 2026-12-27.)
      this.next = null;
      this.parts.changed();
      await this.handOver(true);
      return this.waiting === null ? { done: true, message: 'The queue goes on' } : { done: false, message: sentence(this.waiting) };
    });
  }

  /// Continue, with none: a capture is being started with the first entry.
  startedWith(entry: QueueEntry) {
    this.engaged = true;
    this.gave = true;
    this.turn += 1;
    this.waiting = null;
    this.next = entry.id;
    this.parts.changed();
  }

  /// That capture could not be started.
  notStarted(why: string) { this.stand(why, false); }

  /// The capture says how it stands: an entry is handed over once a battle is well under way.
  look() {
    this.restartOff();
    if (this.busy || !this.due(false)) return;
    void this.inLine(() => this.handOver(false));
  }

  /// The tool is in the game and no battle is showing: it waits for one. The queue's next battle is that one, and
  /// is handed over now, for the tool starts it from the main menu at once. (Handed over only to a tool that was
  /// recording a battle, until 2026-12-27: a tool started again by ./capture between two battles of the queue, with
  /// auto-restart off for it, waited for a battle, the queue waited for a battle to be recorded, and nothing was
  /// said. Seen in the code.)
  toolWaits() {
    this.waitsForBattle = this.engaged;
    if (this.busy || !this.due(false)) return;
    void this.inLine(() => this.handOver(false));
  }

  /// A battle was started: `by` is what started it, as the tool says ("BATTLE", "RETRY", "Tournament", "Dissonant Run", "seen").
  /// `tier` is the tier the main menu showed as it was started, where the tool says (since 2026-12-24).
  begun(by: string, tier: number | null = null) {
    // One the tool only saw begin was started in the game by the player: the tool still has the one it was given.
    this.waitsForBattle = false;
    if (by === 'seen') return;
    this.turn += 1;
    this.byHand = false;
    this.gave = false;
    this.notBefore = Date.now() + (this.parts.settleMs ?? 15_000);
    const entry = this.entries.find((each) => each.id === this.next);
    if (!entry) return;
    const tournament = entry.start.kind === 'tournament';
    if (tournament !== (by === 'Tournament')) {
      if (tournament && !this.held) this.stand('The tournament was not entered', true);
      this.held = false;
      return;
    }
    // A battle on another tier than the entry's is not the entry: it is kept, and the queue stands still with why.
    // (Until 2026-12-24 any battle the tool started took the entry for played.)
    if (!tournament && tier !== null && entry.start.tier !== undefined && tier !== entry.start.tier) {
      this.stand(`${battleOf(entry.start)} was asked for, and the battle began on Tier ${tier}`, true);
      return;
    }
    this.given = {};
    this.held = false;
    this.entries = this.entries.filter((each) => each !== entry);
    this.next = null;
    // What the battle is played with, now that it is the one in hand and not before.
    const { upgrades, collect, without } = entry.start;
    this.parts.tell('setUpgradePreset', { name: upgrades ?? 'auto' });
    this.parts.tell('setCollection', { name: collect ?? 'auto' });
    // (None left out may be said by leaving `without` out: the database keeps no empty list. Until 2026-12-23 that
    // was "as it stands", and what the battle before had switched off stayed off.)
    for (const what of everyCollect) this.parts.tell('setCollect', { what, on: !(without ?? []).includes(what) });
    this.parts.changed();
  }

  tournamentHeld() { this.held = true; }

  /// A start by hand was taken by the capture in hand: it comes in place of what the queue had given.
  startedByHand(kind: string) {
    if (this.entries.length === 0) return;
    this.turn += 1;
    this.next = null;
    this.given = {};
    this.gave = false;
    if (kind === 'inHand') return this.stand('The current battle was asked for alone', false);
    this.byHand = true;
    this.parts.changed();
  }

  /// The capture has gone. `over`: it is not on its way back.
  gone(over: boolean) {
    this.waitsForBattle = false;
    if (over) { this.engaged = false; this.gave = false; }
    this.turn += 1;
    this.given = {};
    this.byHand = false;
    this.held = false;
    this.restartTold = false;
    if (this.entries.length === 0) return;
    // (Standing already, for another reason: the tool that had an entry is gone all the same.)
    if (over) return this.waiting === null ? this.stand(captureEnded, false) : void (this.next = null);
    if (this.next === null) return;
    this.next = null;
    this.parts.changed();
  }

  private stand(why: string, news: boolean) {
    this.next = null;
    if (this.entries.length === 0) return;
    this.waiting = why;
    this.restartOff();
    this.parts.changed();
    this.parts.waits(why, news);
  }

  /// Turns the run's auto-restart off, where it is on. It goes by what the tool says of itself, so a tool that
  /// ./capture started again with the --auto-restart it was first given is told again. Not before the tool has the
  /// queue's battle, or the queue stands still: a battle that ended in between would end the run with nothing played.
  private restartOff() {
    const status = this.parts.status();
    if (!status?.autoRestart) { this.restartTold = false; return; }
    if (this.restartTold || this.entries.length === 0 || (this.next === null && this.waiting === null) || !status.driving || !this.parts.attached()) return;
    this.restartTold = true;
    this.parts.tell('setAutoRestart', { on: false });
  }

  private inLine<T>(work: () => Promise<T>): Promise<T> {
    const made = this.line.then(async () => {
      this.busy = true;
      try { return await work(); } finally { this.busy = false; }
    });
    this.line = made.catch(() => {});
    return made;
  }

  /// Whether the first entry is to be handed over now. `asked` is Continue: no battle need be on.
  private due(asked: boolean): boolean {
    const entry = this.first, status = this.parts.status();
    if (!entry || this.waiting !== null || this.next !== null || this.byHand || !this.parts.attached()) return false;
    if (this.refusedNow(entry)) return false;
    if (asked) return true;
    // A battle asked for by hand waits in the tool: it is played first (`gave`). Continue, above, is the player's
    // word that the queue's comes now.
    if (status?.startNext === true && !this.gave) return false;
    if (status?.driving !== true) return false;
    return (status.state === 'capturing' && status.wave != null && Date.now() >= this.notBefore) || (this.waitsForBattle && status.state === 'starting');
  }

  private async handOver(asked: boolean) {
    if (!this.due(asked)) return;
    const entry = this.first!, { start } = entry, turn = this.turn;
    for (const [name, key, words] of [['setCardPreset', 'cards', 'card'], ['setWorkshopPreset', 'workshop', 'Workshop']] as const) {
      // (One an entry taken out had asked for is put back to the one in use.)
      const want = start[key] ?? (this.given[key] ? this.inUse(key) : undefined);
      if (!want || (!this.given[key] && this.inUseAlready(key, want))) continue;
      const said = await this.parts.ask(name, { name: want });
      if (turn !== this.turn) return;
      if (!said.done) {
        await this.putBack();
        if (turn === this.turn) this.stand(sentences(`${battleOf(start)} was not asked for: its ${words} preset ${want} could not be set`, said.message), true);
        return;
      }
      if (start[key]) this.given[key] = want; else delete this.given[key];
    }
    const { kind, tier, speed, dissonant, endWave, upgrades } = start;
    // Its upgrade preset with it, "auto" where it names none: the tool sets the battle's perks by it at the main
    // menu, before the battle begins (since 2026-12-27; `begun` tells it again, for what the battle buys by).
    const said = await this.parts.ask('start', {
      kind, when: 'next', ...(kind !== 'tournament' && tier !== undefined ? { tier } : {}), ...(speed !== undefined ? { speed } : {}), ...(kind === 'dissonant' ? { dissonant: dissonant ?? 'keep', ...(endWave ? { endWave } : {}) } : {}),
      ...(kind !== 'tournament' ? { upgrades: upgrades ?? 'auto' } : {}),
    });
    if (turn !== this.turn) return;
    if (!said.done) {
      await this.putBack();
      if (turn === this.turn) this.stand(sentences(`${battleOf(start)} could not be asked for: ${afterColon(said.message)}`), true);
      return;
    }
    this.next = entry.id;
    this.gave = true;
    this.engaged = true;
    this.restartOff();
    this.parts.changed();
  }

  /// Whether a preset is the one in use, with no other asked for the next battle.
  private inUseAlready(key: 'cards' | 'workshop', name: string): boolean {
    const status = this.parts.status();
    // (After a tournament or a Dissonant run the tool goes back to the farm's cards: the ones in use are not what comes.)
    if (key === 'cards' && (status?.tournament || status?.dissonant)) return false;
    const coming = key === 'cards' ? status?.cardPresetNext : status?.workshopPresetNext;
    return status !== null && this.inUse(key) === name && (coming == null || coming === name);
  }

  private inUse(key: 'cards' | 'workshop'): string | undefined {
    const status = this.parts.status();
    return (key === 'cards' ? status?.cardPreset : status?.workshopPreset) ?? undefined;
  }

  /// The presets asked for a battle that does not come are asked back to the ones in use.
  private async putBack() {
    for (const [name, key] of [['setCardPreset', 'cards'], ['setWorkshopPreset', 'workshop']] as const) {
      const now = this.given[key] && this.inUse(key);
      delete this.given[key];
      if (now) await this.parts.ask(name, { name: now });
    }
  }
}
