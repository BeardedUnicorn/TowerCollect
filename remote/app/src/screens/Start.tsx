import { useEffect, useRef, useState, type ReactNode } from 'react';
import { dissonantTopWave, highestEndWave, lowestEndWave, maxTicketGems, type RemoteStatus, type RunSummary, nextTournamentOpening, tournamentOpenSince, type CommandArgs, type DissonantChoice, type StartWhen, type TournamentStanding } from '@towercollect/protocol';
import type { AccountLeague } from '@towercollect/protocol/account';
import { leagueOf, movesIn, outcomeOf } from '@towercollect/protocol/stakes';
import { count, duration, figure, speedText } from '../blocks/format';
import { fastestAtStart } from '../speed';
import { battleOf, endsAt, mostQueued, type QueueEntry, type SetupStart, type StartSetup } from '@towercollect/protocol/plans';
import { collectRows, doing, keepUpgradePreset, keepWithout, keptEvent, readUpgradePreset, readWithout } from '../collect';
import { DissonantWorth } from '../account';
import { planId, plansOf } from '../plans';
import { stillWaiting, useRemote } from '../remote';
import { restartQueued, situation, unreachable } from '../standing';
import { ConfirmButton, Fold, HexBadge, Notice, Pill, Segmented, Setting, Stepper, Switch } from '../ui';
import { EndWave } from './EndWave';
import { Presets, presetsInUse, type Wanted } from './Presets';
import { Queue } from './Queue';
import { Setups } from './Setups';

const kindKey = 'towercollect.dissonant';
const tabs: Array<{ id: DissonantChoice; label: string; boost?: string }> = [
  { id: 'attack', label: 'Attack', boost: 'damage' },
  { id: 'defense', label: 'Defense', boost: 'health' },
  { id: 'utility', label: 'Utility', boost: 'coins' },
  { id: 'weapons', label: 'Ultimate Weapons', boost: 'UW damage' },
  { id: 'keep', label: 'As last time' },
];

/// What the one Start button asks for: a battle or a Dissonant run on a tier, or a tournament. The battle the
/// game is already in, recorded as it stands, is asked for by a button of its own: it starts nothing. (Until
/// 2026-12-21 it was a fourth kind, "In hand".)
type Kind = SetupStart['kind'];
const kinds: Array<{ id: Kind; label: string }> = [
  { id: 'battle', label: 'Battle' },
  { id: 'dissonant', label: 'Dissonant' },
  { id: 'tournament', label: 'Tournament' },
];
const kindsKey = 'towercollect.startKind';
/// Start is opened next on this kind, as if it had been picked there.
export const startOn = (kind: Kind) => localStorage.setItem(kindsKey, kind);
const ticketKey = 'towercollect.ticketGems';
/// The tier, the auto-restart and the game speed a run was last asked for with here: kept, as the
/// kind and the tab are, so the screen is as it was left when the app is opened again. (With no
/// capture there is nothing to read them from: it fell back to Tier 1 with auto-restart on.)
const lastTierKey = 'towercollect.startTier';
const restartKey = 'towercollect.startAutoRestart';
const speedKey = 'towercollect.startSpeed';
/// The wave a Dissonant run is ended at, and whether one is: off until it is first asked for.
const endWaveKey = 'towercollect.startEndWave';
const endsKey = 'towercollect.startEndsAtWave';
function keptNumber(key: string, least: number, most: number): number | null {
  const kept = localStorage.getItem(key);
  const said = Number(kept);
  return kept != null && kept !== '' && Number.isFinite(said) && said >= least && said <= most ? said : null;
}
function keptSwitch(key: string): boolean | null {
  const kept = localStorage.getItem(key);
  return kept === '1' ? true : kept === '0' ? false : null;
}

/// The cards and the Workshop chosen for the battle described here: kept while the app is open, so that a look at
/// the run does not lose them, and no longer: chosen last week, they are not what anyone means today.
const wantedKey = 'towercollect.wanted';
/// What the screen stood at before a battle of the queue was taken up to be changed: kept until the change is saved
/// or let go, so that an app closed meanwhile opens as it was left, and not on the queue's battle (since 2026-12-24).
const beforeEditKey = 'towercollect.beforeEdit';
function keptWanted(): Wanted {
  try { return (JSON.parse(sessionStorage.getItem(wantedKey) ?? '{}') ?? {}) as Wanted; } catch { return {}; }
}

/// A run's own auto-restart, kept for the next start from here: it may be turned off on the dashboard,
/// with this screen closed. Only a run's that is running (`situation`): the agent keeps the last one's
/// status after it has ended, and that wrote over what had been chosen here since. (Its game speed is
/// kept only while this screen is open: it stands at x1 while Demon Mode is waited for, and is then not
/// what anyone chose.) Nor is one turned off for the queue: the player did not choose that either.
export function useRestartKept(running: RemoteStatus | null, queued: boolean) {
  const on = running?.autoRestart;
  // (Not looked at again as the queue empties: it is then still off, for the queue.)
  useEffect(() => { if (on != null && !queued) localStorage.setItem(restartKey, on ? '1' : '0'); }, [on]);
}

/// The tiers played, the highest first: a press each on Start. The last dozen, by when they were last played.
export function tiersPlayed(history: RunSummary[], most = 12): number[] {
  const tiers: number[] = [];
  for (const run of history) {
    for (const battle of run.battles) if (battle.tier != null && !battle.tournament && !tiers.includes(battle.tier) && tiers.length < most) tiers.push(battle.tier);
  }
  return tiers.sort((a, b) => b - a);
}

/// The account's tournaments: the league, whether one is open and for how long, whether a run has
/// been entered in it, what it is played for, and the last results and what each came to. From the game's export, by
/// way of the tool, and the league's rule and prizes by way of `account.ts`.
export function TournamentCard({ standing, leagues, now }: { standing: TournamentStanding | null | undefined; leagues?: AccountLeague[] | null; now: number }) {
  const open = tournamentOpenSince(now);
  const next = nextTournamentOpening(now);
  const league = leagueOf(leagues, standing?.league);
  const results = (standing?.results ?? []).filter((result) => result.wave > 1).slice(-3).reverse();
  return (
    <div className="tournament-card">
      <div className="rows">
        <div className="setting static"><div><b>{standing?.league ? `${standing.league} League` : 'League not known yet'}</b><small>{standing?.highestLeague && standing.highestLeague !== standing.league ? `highest ${standing.highestLeague}` : 'from the game\'s export'}</small></div></div>
        <div className="setting static">
          <div>
            <b>{open !== null ? 'A tournament is open' : 'No tournament open'}</b>
            <small>{open !== null ? `since ${duration(now - open)} ago (Wednesdays and Saturdays, 00:00 UTC)` : `the next opens in ${duration(next - now)}`}</small>
          </div>
          {standing?.joined === true && <Pill tone="good">entered</Pill>}
        </div>
        {league && <div className="setting static"><div><b>What is at stake</b><small>{movesIn(league)}</small></div></div>}
        {results.length > 0 && (
          <div className="setting static">
            <div>
              <b>Last results</b>
              {results.map((result) => {
                // (The rank of one still open can change yet: what it pays is not said.)
                const outcome = Date.parse(result.date) === open ? null : outcomeOf(leagueOf(leagues, result.league), result.rank);
                return (
                  <small key={result.number}>
                    #{result.number}: wave {count(result.wave)}, rank {result.rank}{result.league ? ` in ${result.league}` : ''}{Date.parse(result.date) === open ? ' so far' : ''}
                    {outcome?.stones != null && ` · ${count(outcome.stones)} stones, ${count(outcome.gems ?? 0)} gems`}
                    {outcome?.moved && ` · ${outcome.moved.way} to ${outcome.moved.to}`}
                  </small>
                );
              })}
            </div>
          </div>
        )}
        {league && (
          <Fold label="Prizes" value={`1st ${count(league.prizes[0].stones)} stones`} hint={`What each rank is paid in ${league.name}`}>
            <table className="table few">
              <thead><tr><th>Rank</th><th>Stones</th><th>Gems</th>{league.prizes.some((each) => each.keys) && <th>Keys</th>}</tr></thead>
              <tbody>
                {league.prizes.map((each) => (
                  <tr key={each.from}><td>{each.from === each.to ? each.from : `${each.from}–${each.to}`}</td><td>{count(each.stones)}</td><td>{count(each.gems)}</td>{league.prizes.some((one) => one.keys) && <td>{count(each.keys ?? 0)}</td>}</tr>
                ))}
              </tbody>
            </table>
          </Fold>
        )}
      </div>
    </div>
  );
}

export function Start({ onStarted, roomy = false, expect }: {
  onStarted?: () => void;
  /// Where there is room (the Mac's window): the card has its name over it.
  roomy?: boolean;
  /// What to expect of the tier chosen, where the screen has the history to say it from.
  /// It is of the kind chosen: a battle, a Dissonant run (and the tab it goes without), a tournament.
  expect?: (tier: number, kind: 'battle' | 'dissonant' | 'tournament', tab?: DissonantChoice) => ReactNode;
}) {
  const { data, actions } = useRemote();
  const { status, catalog } = data;
  const now = situation(data);
  // A battle is in hand when a capture has one; with no capture the game may be in one too, which
  // the capture finds as it starts. Either way: the battle asked for comes after it, or ends it.
  const inHand = now.attached && !!status && status.state !== 'starting';
  // The tier last chosen here, else the last one the tool was started on. (One chosen here is not
  // moved by what the tool says later: a viewer of past runs says Tier 1, having been given none.)
  const [tier, setTier] = useState(() => keptNumber(lastTierKey, 1, 99) ?? catalog?.tier ?? status?.tier ?? 1);
  const [touched, setTouched] = useState(() => keptNumber(lastTierKey, 1, 99) != null);
  useEffect(() => { if (!touched && (catalog?.tier ?? status?.tier) != null) setTier((catalog?.tier ?? status?.tier)!); }, [catalog?.tier, status?.tier, touched]);
  const plans = plansOf(data.agent), queue = plans.queue, full = queue.entries.length >= mostQueued;
  // The battle of the queue that is being changed here, by its id; and what the screen stood at before.
  const [editing, setEditing] = useState<string | null>(null);
  const edited = queue.entries.find((entry) => entry.id === editing) ?? null;
  const before = useRef<{ start: SetupStart; wanted: Wanted; picked: string | null } | null>(null);
  const played = tiersPlayed(data.history);
  // A tier that will not come up on the main menu ends the capture with no battle started: said before it is asked
  // for (since 2026-12-24). By the game's export where it says how far the account has got, else by what was recorded.
  const topTier = catalog?.account?.topTier ?? null;
  const recorded = data.history.flatMap((run) => run.battles).reduce((most, battle) => (battle.tournament || battle.tier == null ? most : Math.max(most, battle.tier)), 0);
  const beyond = topTier != null ? (tier > topTier ? `Tier ${tier} is not unlocked by the game's last export: Tier ${topTier} is the highest. If it does not come up, no battle is started.` : null)
    : recorded > 0 && tier > recorded ? `Tier ${tier} has not been recorded here. If it is not unlocked, no battle is started.` : null;
  const pick = (value: number) => {
    const chosen = Math.min(99, Math.max(1, value));
    setTier(chosen);
    setTouched(true);
    localStorage.setItem(lastTierKey, String(chosen));
  };
  // By the keys, with the tier in focus: the arrows a tier down and up, and a number typed is the tier.
  const typed = useRef({ text: '', at: 0 });
  const tierKey = (event: React.KeyboardEvent) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') { event.preventDefault(); pick(tier - 1); }
    else if (event.key === 'ArrowRight' || event.key === 'ArrowUp') { event.preventDefault(); pick(tier + 1); }
    else if (/^\d$/.test(event.key)) {
      const now_ = Date.now();
      typed.current = { text: (now_ - typed.current.at < 1200 ? typed.current.text : '') + event.key, at: now_ };
      const asked = Number(typed.current.text.slice(-2));
      if (asked >= 1) pick(asked);
      event.preventDefault();
    }
  };
  // The presets beside this are kept by their own screen: this one is told when they change.
  const [, keptAgain] = useState(0);
  useEffect(() => {
    const again = () => keptAgain((times) => times + 1);
    window.addEventListener(keptEvent, again);
    return () => window.removeEventListener(keptEvent, again);
  }, []);
  // As the capture has them while one runs, else as they were last set (here, or on the capture).
  // (Auto-restart is off while battles are queued, and what was chosen is kept for after: standing.ts `restartQueued`.)
  const queued = queue.entries.length > 0;
  const [autoRestart, setAutoRestartState] = useState(() => (queued ? null : now.status?.autoRestart) ?? keptSwitch(restartKey) ?? now.status?.autoRestart ?? true);
  const restarts = autoRestart && !queued;
  const setAutoRestart = (on: boolean) => { setAutoRestartState(on); localStorage.setItem(restartKey, on ? '1' : '0'); };
  // The speed is what was chosen here, and no run's: a run stands at x6.0 or the game's top once it has the speed
  // perk, at x1 while Demon Mode is waited for, and at a step less where its waves did not fit. (Until 2026-12-27 the
  // run's was taken, also the last one's after it had ended: on 2026-12-25 the phone started "Tier 7, Game speed x6"
  // so, a speed no battle begins at.) No faster than a battle begins: the tool goes on to the top with the perk.
  const [speed, setSpeedState] = useState(() => keptNumber(speedKey, 0.5, fastestAtStart) ?? fastestAtStart);
  const setSpeed = (value: number) => { const said = Math.min(fastestAtStart, value); setSpeedState(said); localStorage.setItem(speedKey, String(said)); };
  // A capture's own auto-restart is remembered too.
  useRestartKept(now.status, queued);
  const [when, setWhen] = useState<StartWhen>('next');
  // Every wave filmed, or left to the tool (auto: lean once the tier is well recorded).
  const [everyWave, setEveryWave] = useState(() => localStorage.getItem('towercollect.everyWave') === '1');
  const chooseEveryWave = (on: boolean) => { setEveryWave(on); localStorage.setItem('towercollect.everyWave', on ? '1' : '0'); };
  // A tournament's ticket: the free one, or one bought for at most this many gems (kept here).
  const [ticketGems, setTicketGemsState] = useState(() => Math.min(maxTicketGems, Math.max(0, Number(localStorage.getItem(ticketKey) ?? 0) || 0)));
  const setTicketGems = (gems: number) => { setTicketGemsState(gems); localStorage.setItem(ticketKey, String(gems)); };
  // With a battle being recorded, what is described here goes in the queue behind it (since 2026-12-23; until then
  // a start was asked of the tool beside the queue, and its upgrades were bought by in the battle in hand at once).
  // An agent too old to keep a queue is asked for the start all the same.
  const queueing = edited !== null || (plans.known && inHand && when === 'next');
  const [clock, setClock] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setClock(Date.now()), 60_000); return () => clearInterval(timer); }, []);
  const [kind, setKindState] = useState<Kind>(() => {
    const last = localStorage.getItem(kindsKey);
    return kinds.find((each) => each.id === last)?.id ?? (last === null && localStorage.getItem(kindKey) ? 'dissonant' : 'battle');
  });
  const setKind = (next: Kind) => { setKindState(next); localStorage.setItem(kindsKey, next); };
  // The tab a Dissonant run goes without: as it was last chosen here.
  const [dissonant, setDissonant] = useState<DissonantChoice>(() => (localStorage.getItem(kindKey) as DissonantChoice | null) || 'keep');
  const chooseTab = (tab: DissonantChoice) => { setDissonant(tab); localStorage.setItem(kindKey, tab); };
  // The wave it is ended at, or none: as it was last chosen here too, and the wave is kept while it is off.
  const [endWave, setEndWaveState] = useState<number | null>(() => (keptSwitch(endsKey) ? keptNumber(endWaveKey, lowestEndWave, highestEndWave) : null));
  const setEndWave = (wave: number | null) => {
    setEndWaveState(wave);
    localStorage.setItem(endsKey, wave === null ? '0' : '1');
    if (wave !== null) localStorage.setItem(endWaveKey, String(wave));
  };
  // (Turned on again, it stands at the wave it stood at.)
  const chooseEndWave = (wave: number | null) => setEndWave(wave !== null && endWave === null ? keptNumber(endWaveKey, lowestEndWave, highestEndWave) ?? dissonantTopWave : wave);
  const ends = kind === 'dissonant' && endWave !== null ? { endWave } : {};
  // The presets chosen below, or by a setup. Nothing is sent for a choice: it is set in the game before the battle
  // described here, and the battle in hand goes on as it is (since 2026-12-23).
  const [wanted, setWantedState] = useState<Wanted>(keptWanted);
  const setWanted = (next: Wanted) => { setWantedState(next); sessionStorage.setItem(wantedKey, JSON.stringify(next)); };
  const [picked, setPicked] = useState<string | null>(null);
  const running = now.running ? status : null;
  const inUse = presetsInUse(data);
  // A Dissonant run and a tournament have cards of their own, and the tool goes back to the farm's after them:
  // they are not taken for what the next battle is to be played with.
  const special = inHand && (!!running?.tournament || !!running?.dissonant);
  // (Nor is one named for a battle of the queue that named none: a Workshop put in as another thing of it is changed
  // could cost coins.)
  const has: Wanted = edited ? wanted : { cards: wanted.cards ?? (special ? undefined : inUse.cards), workshop: wanted.workshop ?? inUse.workshop };
  const chosen = readUpgradePreset();
  // A Dissonant run is bought for by the preset for its kind, whichever was chosen for usual battles
  // (one for a Dissonant run, chosen by name, is taken as chosen), and has its own cards set first.
  const forKinds = kind === 'dissonant' ? catalog?.dissonantPresets ?? null : null;
  const own = forKinds && dissonant !== 'keep' ? forKinds[dissonant] : undefined;
  const ownChosen = forKinds && Object.values(forKinds).some((each) => each.upgrades === chosen);
  const upgrades = own && !ownChosen ? own.upgrades : chosen;
  // "As last time": which tab that is, the game's own box says as the run is started.
  const byKind = forKinds !== null && dissonant === 'keep' && !ownChosen;
  // (Its own cards are the tool's to set: none are named for it.)
  const named: Wanted = { cards: own?.cards || byKind ? undefined : has.cards, workshop: has.workshop };
  // What has to be set in the game first: what is not what the next battle would have (the tool may hold another
  // preset for it, which a battle of the queue has asked for, and goes back to the farm's cards after a Dissonant run).
  const coming: Wanted = { cards: running?.cardPresetNext ?? inUse.cards, workshop: running?.workshopPresetNext ?? inUse.workshop };
  // With no capture, what is "in use" is the agent's last reading of the game's export, which the game writes every
  // five minutes and the agent reads as often: a preset switched in the game by hand since is not in it. So what the
  // player or a setup named is always set first there, and the tool taps nothing where it is in use already. (Left
  // out as "in use" until 2026-12-27: with the game put on Push by hand, a setup of Farming cards started within
  // minutes was played on Push. A capture says what is in use itself, and is believed.)
  const sure = now.attached;
  const firstSet: Wanted = {
    ...(named.cards && (special || named.cards !== coming.cards || (!sure && wanted.cards !== undefined)) ? { cards: named.cards } : {}),
    ...(named.workshop && (named.workshop !== coming.workshop || (!sure && wanted.workshop !== undefined)) ? { workshop: named.workshop } : {}),
  };
  // (A capture in hand is told of "auto" too: it may be on another preset.)
  const byPresets = (): CommandArgs => {
    const without = readWithout();
    return { ...(without.length > 0 ? { without } : {}), ...(chosen !== 'auto' || now.attached ? { upgrades: chosen } : {}) };
  };
  /// A capture in hand that is to start a battle is switched to what this screen shows by the agent, as it takes the
  /// start (`withSwitches`; since 2026-12-27). Until then each switch that was other was a command of its own, sent
  /// before the start: they stood though the start was refused, and none was sent to a capture with no status yet.
  const switches: CommandArgs = now.attached ? { withSwitches: true } : {};
  const what = kind === 'dissonant' ? 'a Dissonant run' : kind === 'tournament' ? 'the tournament' : 'a battle';
  const label = kind === 'tournament' ? 'Enter the tournament' : `Start ${kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${tier}`;
  const ending = inHand && when === 'now';
  // What the battle in hand is earning: a farm earns most in its last waves (the Tier 7 ones of 2026-12-17
  // 0.9B an hour over their first 400, and 13.7B over their last), so ending one early costs its best hours.
  const earning = ending && !now.status?.tournament && now.status?.coinsPerHour ? now.status.coinsPerHour : null;
  // With no capture nothing says whether the game is in a battle: the capture finds it, and ends it.
  const mayEnd = !now.attached && when === 'now';
  // Asked first: a battle in hand ended, or one there may be, or gems spent on a ticket.
  // (By the game's timetable, as the card above says it: it is not known from the game itself.)
  const closed = kind === 'tournament' && tournamentOpenSince(clock) === null;
  const question = closed ? `No tournament is open now: the next opens in ${duration(nextTournamentOpening(clock) - clock)}. ${ending ? 'End the current battle and ask for one anyway?' : mayEnd ? 'If the game is in a battle, end it and ask for one anyway?' : 'Ask for one anyway?'}`
    : ending ? (kind === 'tournament' ? 'End the current battle and enter the tournament?' : `End the current battle and start ${what} on Tier ${tier}?`)
    : mayEnd ? (kind === 'tournament' ? `If the game is in a battle, end it and enter the tournament${ticketGems > 0 ? `, with the free ticket or one bought for up to ${ticketGems} gems` : ''}?` : `If the game is in a battle, end it and start ${what} on Tier ${tier}?`)
    : kind === 'tournament' && ticketGems > 0 ? `Enter the tournament with the free ticket, or, if it is used, buy one for up to ${ticketGems} gems?` : null;
  // Once a run is asked for, the Live screen is where it is watched.
  const collect = everyWave ? { collect: 'full' as const } : {};
  const start = () => {
    actions.send('start', kind === 'tournament'
      ? { kind, when, on: restarts, speed, ...(ticketGems > 0 ? { ticketGems } : {}), ...collect, ...byPresets(), ...switches, ...firstSet }
      : { kind, tier, when, on: restarts, speed, ...(kind === 'dissonant' ? { dissonant } : {}), ...ends, ...collect, ...byPresets(), ...switches, ...firstSet });
    setWanted({});
    onStarted?.();
  };
  // The battle the game is in, taken over as it stands.
  const record = () => {
    actions.send('start', { kind: 'inHand', on: restarts, ...collect, ...byPresets() });
    onStarted?.();
  };

  const reason = unreachable(now)
    ?? (now.phase === 'stopping' ? 'The capture is stopping. Wait for it to end.'
      // A tool that is attached and waiting for a battle can be told to start one; only a
      // capture the agent is still launching has to be waited for.
      : now.phase === 'starting' && !now.attached ? 'A capture is starting. Wait for it to reach the game.'
      // A capture that only watches (--no-stats) refuses a start: it does not drive the game.
      : now.attached && now.status && !now.driving ? 'The capture is only watching the game: it starts no battle. Stop it first.'
      : ending && now.status?.tournament ? 'The current battle is a tournament\'s: it is not ended from here. Ask for the battle after it.'
      : kind === 'tournament' && now.status?.tournament ? 'The current battle is a tournament\'s already.'
      : kind === 'tournament' && catalog?.tournamentEntry !== true ? 'The capture has not said that it can enter a tournament. Start the agent again: it builds the capture as it starts. A tournament started in the game is recorded meanwhile, with its league, heat and rank.'
      : null);

  // What the button starts, and with what, in one line: what is cut off where there is no room for all of it comes last.
  // (Upgrades bought by the cards are the usual thing, and are not said.)
  const cardsIn = own?.cards?.in ?? named.cards;
  const summary = [
    kind === 'tournament' ? 'The tournament' : `${kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${tier}`,
    ends.endWave !== undefined ? endsAt(ends.endWave) : null,
    byKind ? 'cards for the tab' : cardsIn ? `${cardsIn} cards` : null,
    speedText(speed),
    queueing ? null : restarts ? 'auto-restart' : 'one battle',
    readWithout().includes('upgrades') ? 'no upgrades bought' : byKind ? 'upgrades for the tab' : upgrades === 'auto' ? null : `${upgrades} upgrades`,
    named.workshop && named.workshop !== inUse.workshop ? `${named.workshop} Workshop` : null,
    everyWave ? 'every wave filmed' : null,
  ].filter(Boolean);

  // All the screen stands at, as a setup keeps it and the queue takes it.
  const stands: SetupStart = {
    kind, ...(kind !== 'tournament' ? { tier } : ticketGems > 0 ? { ticketGems } : {}), ...(kind === 'dissonant' ? { dissonant } : {}), ...ends,
    ...(named.cards ? { cards: named.cards } : {}), ...(named.workshop ? { workshop: named.workshop } : {}),
    upgrades: chosen, speed, on: autoRestart, collect: everyWave ? 'full' : 'auto', without: readWithout(),
  };
  const take = (setup: StartSetup | null) => {
    setPicked(setup?.id ?? null);
    if (!setup) return setWanted({});
    const { start: said } = setup;
    setKind(said.kind);
    if (said.tier != null) pick(said.tier);
    if (said.dissonant) chooseTab(said.dissonant);
    // (One kept with no end wave has none: it is not given the one last chosen here.)
    if (said.kind === 'dissonant') setEndWave(said.endWave ?? null);
    if (said.kind === 'tournament') setTicketGems(said.ticketGems ?? 0);
    if (said.speed != null) setSpeed(said.speed);
    if (said.on != null) setAutoRestart(said.on);
    chooseEveryWave(said.collect === 'full');
    keepUpgradePreset(said.upgrades ?? 'auto');
    if (said.without) keepWithout(said.without);
    setWanted({ cards: said.cards, workshop: said.workshop });
  };
  // A battle of the queue changed here: the screen is filled in as it stands, and put back as it was after.
  const edit = (entry: QueueEntry) => {
    before.current ??= { start: stands, wanted, picked };
    localStorage.setItem(beforeEditKey, JSON.stringify(before.current));
    take({ id: entry.id, name: '', start: { ...entry.start, without: entry.start.without ?? [] } });
    setPicked(null);
    setEditing(entry.id);
  };
  const editDone = () => {
    const was = before.current;
    before.current = null;
    localStorage.removeItem(beforeEditKey);
    setEditing(null);
    if (!was) return;
    take({ id: '', name: '', start: was.start });
    setWanted(was.wanted);
    setPicked(was.picked);
  };
  // (Left in the middle of a change, by an app that was closed: the screen is put back as it stood before it.)
  useEffect(() => {
    const kept = localStorage.getItem(beforeEditKey);
    if (kept === null) return;
    try { before.current = JSON.parse(kept) as typeof before.current; } catch { before.current = null; }
    editDone();
  }, []);
  // (Begun meanwhile, or taken out on another device: there is nothing left to change.)
  useEffect(() => { if (editing !== null && !edited) editDone(); }, [editing, !edited]);
  const add = (to?: number) => actions.send('queueAdd', { setup: { id: planId(), name: '', start: stands }, ...(to !== undefined ? { to } : {}) });
  const save = () => {
    if (!edited) return;
    // (The auto-restart is not shown for one of the queue, and is left as it was.)
    const { on: _on, ...said } = stands;
    actions.send('queueEdit', { setup: { id: edited.id, name: '', start: edited.start.on === undefined ? said : { ...said, on: edited.start.on } } });
    editDone();
  };
  const cannotQueue = unreachable(now)
    ?? (now.attached && now.status && !now.driving ? 'The capture is only watching the game: it starts no battle, and none from the queue.'
      : kind === 'tournament' && catalog?.tournamentEntry !== true ? 'The capture has not said that it can enter a tournament. Start the agent again: it builds the capture as it starts.'
      : null);
  const queueBusy = data.commands.some((command) => (command.type === 'queueAdd' || command.type === 'queueEdit' || command.type === 'queueGo' || command.type === 'queueMove' || command.type === 'queueRemove') && stillWaiting(command));

  return (
    <div className="screen">
      {plans.known && <Setups setups={plans.setups} now={stands} picked={picked} onPick={take} actions={actions} online={now.online} />}
      <div className="start-main">
      <section className="card">
        {roomy && <h3>What to start</h3>}
        {/* (Side by side on the phone too since 2026-12-28: three rows of them took a third of its first screen, and what
            becomes of the battle in hand was under the button at the foot.) */}
        <Segmented label="what to start" value={kind} options={kinds} onChange={setKind} />
        {kind === 'tournament' && (
          <>
            <TournamentCard standing={catalog?.tournament} leagues={catalog?.account?.leagues} now={clock} />
            {expect?.(tier, 'tournament')}
            {queueing ? <p className="note under">In the queue a tournament is entered by the free ticket only.</p> : <Setting label="Ticket" hint={ticketGems > 0 ? `The free one, or one bought for up to ${ticketGems} gems` : 'The free ticket only'}>
              <Stepper label="most gems for a ticket" value={ticketGems} min={0} max={maxTicketGems} step={10} onChange={setTicketGems} format={(gems) => gems === 0 ? 'free' : `${gems} gems`} />
            </Setting>}
          </>
        )}
        {(kind === 'battle' || kind === 'dissonant') && (
          <div className="tier-pick" role="group" aria-label="tier" tabIndex={0} onKeyDown={tierKey} title="← → a tier down and up; or type the tier">
            <div>
              <button type="button" className="round" onClick={() => pick(tier - 1)} disabled={tier <= 1} aria-label="less tier">−</button>
              <HexBadge large label="Tier" value={<output>{tier}</output>} />
              <button type="button" className="round" onClick={() => pick(tier + 1)} disabled={tier >= 99} aria-label="more tier">+</button>
            </div>
            {played.length > 1 && (
              <div className="tiers-played" role="group" aria-label="tiers you have played">
                {played.map((each) => <button key={each} type="button" className={'chip' + (each === tier ? ' on' : '')} aria-pressed={each === tier} aria-label={`Tier ${each}`} onClick={() => pick(each)}>{each}</button>)}
              </div>
            )}
          </div>
        )}
        {(kind === 'battle' || kind === 'dissonant') && beyond && <Notice>{beyond}</Notice>}
        {(kind === 'battle' || kind === 'dissonant') && expect?.(tier, kind, kind === 'dissonant' ? dissonant : undefined)}
        {kind === 'dissonant' && (
          <div>
            <p className="label lead">One upgrade tab is disabled, for a boost. The tab to go without:</p>
            <div className="options" role="group" aria-label="tab to disable">
              {tabs.map((each) => (
                <button key={each.id} type="button" className={(dissonant === each.id ? 'on' : '') + (each.boost ? '' : ' whole')} aria-pressed={dissonant === each.id} onClick={() => chooseTab(each.id)}>
                  {each.label}{each.boost && <small>boosts {each.boost}</small>}
                </button>
              ))}
            </div>
            <DissonantWorth account={catalog?.account} tier={tier} tab={dissonant} />
            <EndWave wave={endWave} onChange={chooseEndWave} account={catalog?.account} tier={tier} tab={dissonant} />
            {forKinds && (
              <p className="note under">{own
                ? <>Upgrades: {upgrades}.{own.cards && <> Cards: {own.cards.in} is set first to {own.cards.equip.join(', ')} (as many as there are slots).</>}</>
                : byKind ? 'Upgrades and cards: the ones kept for the tab the game has disabled.'
                : 'No upgrade preset is kept for this tab: the cards are left, and upgrades are bought as in a usual battle.'}</p>
            )}
          </div>
        )}
        {!edited && <div className="stacked">
          {/* With no capture nobody knows whether the game is in a battle: it is said as a case, and what is then done
              with it. With one, what the buttons below do by this choice (since 2026-12-24; until then both read "With
              a battle in hand", and nothing said why the buttons had changed). Said once, under the choice, since
              2026-12-28: it was over it and under it. */}
          <p className="label lead">{inHand ? 'The current battle' : 'If the game is in a battle'}</p>
          <Segmented label="what becomes of the current battle" value={when} options={[{ id: 'next', label: inHand ? 'After it ends' : 'Record it first' }, { id: 'now', label: 'End it now' }]} onChange={setWhen} />
          <p className="note under">{when === 'now' ? `It is ended first, as if the tower had fallen, and ${what} starts at once.`
            : inHand && plans.known ? 'It goes on to its end, and this one waits in the queue.' : `It is recorded, and ${what} starts when it ends.`}</p>
          {earning != null && <p className="note under">The current battle is earning {figure(earning)} an hour. A farm earns most in its last waves, and the next one begins from the first.</p>}
        </div>}
        <div className="rows">
          {!queueing && <Setting label="Auto-restart" hint={queued ? restartQueued : kind === 'dissonant' ? 'One Dissonant run, then usual battles on the tier' : 'Retry the tier each time a battle ends'}>
            <Switch label="auto-restart" on={restarts} disabled={queued} onChange={setAutoRestart} />
          </Setting>}
          <Setting label="Every wave" hint={everyWave ? 'Every wave is filmed, as for a tier not yet recorded' : 'Left to the capture: lean once the tier is well recorded, a film every 50 waves'}>
            <Switch label="every wave" on={everyWave} onChange={chooseEveryWave} />
          </Setting>
          <Setting label="Game speed" hint="Set when the run starts. With the speed perk the capture goes on to the game's fastest">
            <Stepper label="game speed" value={speed} min={0.5} max={fastestAtStart} step={0.5} onChange={setSpeed} format={speedText} />
          </Setting>
        </div>
      </section>

      {/* In sight at the foot of the screen, however far it is scrolled: the button, and what it starts. */}
      <div className="start-foot">
        {(queueing ? cannotQueue : reason) && <Notice>{queueing ? cannotQueue : reason}</Notice>}
        {edited && <p className="note">Changing {battleOf(edited.start)} in the queue. The current battle goes on as it is.</p>}
        {data.agent?.power?.onBattery && (
          <p className="note">The Mac is on battery{data.agent.power.charge != null ? ` at ${data.agent.power.charge}%` : ''}. With its lid closed it sleeps, and the farm stands still.</p>
        )}
        <p className="start-summary" aria-label="what the button starts" title={summary.join(' · ')}>{summary.map((part) => <span key={part}>{part}</span>)}</p>
        <div className="start-buttons">
          {edited ? (
            <>
              <button type="button" className="button" onClick={editDone}>Cancel</button>
              <button type="button" className="button go wide" disabled={!!cannotQueue || queueBusy} onClick={save}>Save changes</button>
            </>
          ) : queueing ? (
            <>
              {queue.entries.length > 0 && <button type="button" className="button" disabled={!!cannotQueue || queueBusy || full} title={`${battleOf(stands)} is played when the current battle ends, before the others in the queue`} onClick={() => add(0)}>Play next</button>}
              <button type="button" className="button go wide" disabled={!!cannotQueue || queueBusy || full} title={full ? `The queue holds ${mostQueued} battles at the most` : `${battleOf(stands)} is played after the battles before it`} onClick={() => add()}>Add to queue</button>
            </>
          ) : plans.known && (
            <button type="button" className="button" disabled={!!cannotQueue || queueBusy || full} title={`${battleOf(stands)} is played after the battles before it${kind === 'tournament' ? ', by the free ticket only' : ''}`} onClick={() => add()}>Add to queue</button>
          )}
          {queueing ? null : question ? (
            <ConfirmButton
              label={label} tone="warn" className="solid wide" disabled={!!reason}
              question={question} confirm={label}
              onConfirm={start}
            />
          ) : (
            <button type="button" className="button go wide" disabled={!!reason} onClick={start}>{label}</button>
          )}
        </div>
      </div>
      </div>

      <div className="start-side">
        {/* What it is played with comes before the button that uses it, where the screen is one column (since
            2026-12-24): the styles put the queue first again where the Mac's window has two. */}
        <Presets chosen={has} onChoose={(key, name) => setWanted({ ...wanted, [key]: name })} inHand={inHand || !!edited} mayStand={edited ? ['cards', 'workshop'] : special ? ['cards'] : []} />
        <Queue queue={queue} actions={actions} online={now.online} attached={now.attached} inHand={plans.known && inHand ? now.status : null} editing={editing} onEdit={edit} busy={queueBusy || now.phase === 'stopping' || (now.phase === 'starting' && !now.attached)} />
        <section className="card record">
          <div className="setting">
            <div><b>Record current battle</b><small>{now.attached ? 'The current battle is being recorded already.' : `Takes over the battle the game is in, at the speed it has. None is started or ended. Auto-restart is ${restarts ? 'on' : 'off'} for it, as set on this screen.`}</small></div>
            {!now.attached && <button type="button" className="button" disabled={!!unreachable(now) || now.phase === 'stopping' || now.phase === 'starting'} onClick={record}>Record it</button>}
          </div>
        </section>
      </div>
    </div>
  );
}
