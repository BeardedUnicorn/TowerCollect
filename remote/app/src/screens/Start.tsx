import { useEffect, useRef, useState, type ReactNode } from 'react';
import { maxTicketGems, type RemoteStatus, type RunSummary, nextTournamentOpening, tournamentOpenSince, type CommandArgs, type DissonantChoice, type StartWhen, type TournamentStanding } from '@towercollect/protocol';
import type { AccountLeague } from '@towercollect/protocol/account';
import { leagueOf, movesIn, outcomeOf } from '@towercollect/protocol/stakes';
import { count, duration, figure, speedText } from '../blocks/format';
import { battleOf, mostQueued, type SetupStart, type StartSetup } from '@towercollect/protocol/plans';
import { keepUpgradePreset, keepWithout, keptEvent, readUpgradePreset, readWithout } from '../collect';
import { DissonantWorth } from '../account';
import { planId, plansOf } from '../plans';
import { stillWaiting, useRemote } from '../remote';
import { situation, unreachable } from '../standing';
import { ConfirmButton, Fold, HexBadge, Listed, Notice, Pill, Segmented, Setting, Stepper, Switch } from '../ui';
import { Presets, type Wanted } from './Presets';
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
const kinds: Array<{ id: Kind; label: string; hint: string }> = [
  { id: 'battle', label: 'Battle', hint: 'A usual battle on a tier' },
  { id: 'dissonant', label: 'Dissonant', hint: 'One upgrade tab disabled, for a boost' },
  { id: 'tournament', label: 'Tournament', hint: 'Entered with a ticket, then back to the farm' },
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
function keptNumber(key: string, least: number, most: number): number | null {
  const kept = localStorage.getItem(key);
  const said = Number(kept);
  return kept != null && kept !== '' && Number.isFinite(said) && said >= least && said <= most ? said : null;
}
function keptSwitch(key: string): boolean | null {
  const kept = localStorage.getItem(key);
  return kept === '1' ? true : kept === '0' ? false : null;
}

/// A run's own auto-restart, kept for the next start from here: it may be turned off on the dashboard,
/// with this screen closed. Only a run's that is running (`situation`): the agent keeps the last one's
/// status after it has ended, and that wrote over what had been chosen here since. (Its game speed is
/// kept only while this screen is open: it stands at x1 while Demon Mode is waited for, and is then not
/// what anyone chose.)
export function useRestartKept(running: RemoteStatus | null) {
  const on = running?.autoRestart;
  useEffect(() => { if (on != null) localStorage.setItem(restartKey, on ? '1' : '0'); }, [on]);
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
  /// Where there is room (the Mac's window): the kinds are side by side, and what the button starts is said
  /// above it in full.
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
  const plans = plansOf(data.agent);
  const played = tiersPlayed(data.history);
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
  const [autoRestart, setAutoRestartState] = useState(() => now.status?.autoRestart ?? keptSwitch(restartKey) ?? true);
  const setAutoRestart = (on: boolean) => { setAutoRestartState(on); localStorage.setItem(restartKey, on ? '1' : '0'); };
  const [speed, setSpeedState] = useState(() => now.status?.gameSpeed ?? keptNumber(speedKey, 0.5, 10) ?? 5);
  const setSpeed = (value: number) => { setSpeedState(value); localStorage.setItem(speedKey, String(value)); };
  // A capture's own are remembered too.
  useRestartKept(now.status);
  const runsSpeed = now.status?.gameSpeed;
  useEffect(() => { if (runsSpeed != null) localStorage.setItem(speedKey, String(runsSpeed)); }, [runsSpeed]);
  const [when, setWhen] = useState<StartWhen>('next');
  // Every wave filmed, or left to the tool (auto: lean once the tier is well recorded).
  const [everyWave, setEveryWave] = useState(() => localStorage.getItem('towercollect.everyWave') === '1');
  const chooseEveryWave = (on: boolean) => { setEveryWave(on); localStorage.setItem('towercollect.everyWave', on ? '1' : '0'); };
  // A tournament's ticket: the free one, or one bought for at most this many gems (kept here).
  const [ticketGems, setTicketGemsState] = useState(() => Math.min(maxTicketGems, Math.max(0, Number(localStorage.getItem(ticketKey) ?? 0) || 0)));
  const setTicketGems = (gems: number) => { setTicketGemsState(gems); localStorage.setItem(ticketKey, String(gems)); };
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
  // What the presets below leave out of the run, and the upgrade preset chosen there when it is not
  // left to the cards: as they stand when the run is asked for. (A start the run in hand takes leaves
  // nothing out: the tool goes on, with its switches as they stand.)
  // The presets a setup asks for, where they are not the ones in use: set in the game first, as the run is started.
  const [wanted, setWanted] = useState<Wanted>({});
  const [picked, setPicked] = useState<string | null>(null);
  const running = now.running ? status : null;
  const cardsNow = running ? running.cardPresetNext ?? running.cardPreset ?? catalog?.cardPreset : catalog?.cardPreset ?? status?.cardPreset;
  const workshopNow = running ? running.workshopPresetNext ?? running.workshopPreset ?? catalog?.workshopPreset : catalog?.workshopPreset ?? status?.workshopPreset;
  const firstSet = { ...(wanted.cards && wanted.cards !== cardsNow ? { cards: wanted.cards } : {}), ...(wanted.workshop && wanted.workshop !== workshopNow ? { workshop: wanted.workshop } : {}) };
  const byPresets = (): CommandArgs => {
    const without = now.attached ? [] : readWithout();
    const preset = readUpgradePreset();
    return { ...(without.length > 0 ? { without } : {}), ...(preset !== 'auto' ? { upgrades: preset } : {}) };
  };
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
  const question = closed ? `No tournament is open now: the next opens in ${duration(nextTournamentOpening(clock) - clock)}. ${ending ? 'End the battle in hand and ask for one anyway?' : mayEnd ? 'If the game is in a battle, end it and ask for one anyway?' : 'Ask for one anyway?'}`
    : ending ? (kind === 'tournament' ? 'End the battle in hand and enter the tournament?' : `End the battle in hand and start ${what} on Tier ${tier}?`)
    : mayEnd ? (kind === 'tournament' ? `If the game is in a battle, end it and enter the tournament${ticketGems > 0 ? `, with the free ticket or one bought for up to ${ticketGems} gems` : ''}?` : `If the game is in a battle, end it and start ${what} on Tier ${tier}?`)
    : kind === 'tournament' && ticketGems > 0 ? `Enter the tournament with the free ticket, or, if it is used, buy one for up to ${ticketGems} gems?` : null;
  // Once a run is asked for, the Live screen is where it is watched.
  const collect = everyWave ? { collect: 'full' as const } : {};
  const start = () => {
    actions.send('start', kind === 'tournament'
      ? { kind, when, on: autoRestart, speed, ...(ticketGems > 0 ? { ticketGems } : {}), ...collect, ...byPresets(), ...firstSet }
      : { kind, tier, when, on: autoRestart, speed, ...(kind === 'dissonant' ? { dissonant } : {}), ...collect, ...byPresets(), ...firstSet });
    onStarted?.();
  };
  // The battle the game is in, taken over as it stands.
  const record = () => {
    actions.send('start', { kind: 'inHand', on: autoRestart, ...collect, ...byPresets() });
    onStarted?.();
  };

  const reason = unreachable(now)
    ?? (now.phase === 'stopping' ? 'The capture is stopping. Wait for it to end.'
      // A tool that is attached and waiting for a battle can be told to start one; only a
      // capture the agent is still launching has to be waited for.
      : now.phase === 'starting' && !now.attached ? 'A capture is starting. Wait for it to reach the game.'
      // A capture that only watches (--no-stats) refuses a start: it does not drive the game.
      : now.attached && now.status && !now.driving ? 'The capture is only watching the game: it starts no battle. Stop it first.'
      : ending && now.status?.tournament ? 'A tournament battle is in hand: it is not ended from here. Ask for the battle after it.'
      : kind === 'tournament' && now.status?.tournament ? 'A tournament battle is in hand already.'
      : kind === 'tournament' && catalog?.tournamentEntry !== true ? 'The tool on the Mac has not said that it can enter a tournament. Start the agent again: it builds the tool as it starts. A tournament started in the game is recorded meanwhile, with its league, heat and rank.'
      : null);

  // What the button starts, and with what, in one line.
  const chosen = readUpgradePreset();
  // A Dissonant run is bought for by the preset for its kind, whichever was chosen for usual battles
  // (one for a Dissonant run, chosen by name, is taken as chosen), and has its own cards set first.
  const forKinds = kind === 'dissonant' ? catalog?.dissonantPresets ?? null : null;
  const own = forKinds && dissonant !== 'keep' ? forKinds[dissonant] : undefined;
  const ownChosen = forKinds && Object.values(forKinds).some((each) => each.upgrades === chosen);
  const upgrades = own && !ownChosen ? own.upgrades : chosen;
  // "As last time": which tab that is, the game's own box says as the run is started.
  const byKind = forKinds !== null && dissonant === 'keep' && !ownChosen;
  const cardsIn = own?.cards?.in ?? firstSet.cards ?? cardsNow;
  const summary = [
    kind === 'tournament' ? 'The tournament' : `${kind === 'dissonant' ? 'Dissonant ' : ''}Tier ${tier}`,
    byKind ? 'cards for the tab' : cardsIn ? `${cardsIn} cards` : null,
    !now.attached && readWithout().includes('upgrades') ? 'no upgrades bought' : byKind ? 'upgrades for the tab' : upgrades === 'auto' ? 'upgrades by the cards' : `${upgrades} upgrades`,
    firstSet.workshop ? `${firstSet.workshop} Workshop` : null,
    speedText(speed),
    autoRestart ? 'auto-restart' : 'one battle',
    everyWave ? 'every wave filmed' : null,
  ].filter(Boolean);

  // All the screen stands at, as a setup keeps it and the queue takes it. (A Dissonant run's own cards are the
  // tool's to set: none are named for it.)
  const stands: SetupStart = {
    kind, ...(kind !== 'tournament' ? { tier } : ticketGems > 0 ? { ticketGems } : {}), ...(kind === 'dissonant' ? { dissonant } : {}),
    ...(cardsNow && !own?.cards && !byKind ? { cards: firstSet.cards ?? cardsNow } : {}), ...(workshopNow ? { workshop: firstSet.workshop ?? workshopNow } : {}),
    upgrades: chosen, speed, on: autoRestart, collect: everyWave ? 'full' : 'auto', without: readWithout(),
  };
  const take = (setup: StartSetup | null) => {
    setPicked(setup?.id ?? null);
    if (!setup) return setWanted({});
    const { start: said } = setup;
    setKind(said.kind);
    if (said.tier != null) pick(said.tier);
    if (said.dissonant) chooseTab(said.dissonant);
    if (said.kind === 'tournament') setTicketGems(said.ticketGems ?? 0);
    if (said.speed != null) setSpeed(said.speed);
    if (said.on != null) setAutoRestart(said.on);
    chooseEveryWave(said.collect === 'full');
    keepUpgradePreset(said.upgrades ?? 'auto');
    if (said.without) keepWithout(said.without);
    setWanted({ cards: said.cards, workshop: said.workshop });
  };
  const queue = plans.queue;
  const queueBusy = data.commands.some((command) => (command.type === 'queueAdd' || command.type === 'queueGo' || command.type === 'queueMove' || command.type === 'queueRemove') && stillWaiting(command));

  return (
    <div className="screen">
      {plans.known && <Setups setups={plans.setups} now={stands} picked={picked} onPick={take} actions={actions} online={now.online} />}
      <div className="start-main">
      <section className="card">
        {roomy && <h3>What to start</h3>}
        {roomy ? <Segmented label="what to start" value={kind} options={kinds} onChange={setKind} /> : <Listed label="what to start" value={kind} options={kinds} onChange={setKind} />}
        {kind === 'tournament' && (
          <>
            <TournamentCard standing={catalog?.tournament} leagues={catalog?.account?.leagues} now={clock} />
            {expect?.(tier, 'tournament')}
            <Setting label="Ticket" hint={ticketGems > 0 ? `The free one, or one bought for up to ${ticketGems} gems` : 'The free ticket only'}>
              <Stepper label="most gems for a ticket" value={ticketGems} min={0} max={maxTicketGems} step={10} onChange={setTicketGems} format={(gems) => gems === 0 ? 'free' : `${gems} gems`} />
            </Setting>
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
            {forKinds && (
              <p className="note under">{own
                ? <>Upgrades: {upgrades}.{own.cards && <> Cards: {own.cards.in} is set first to {own.cards.equip.join(', ')} (as many as there are slots).</>}</>
                : byKind ? 'Upgrades and cards: the ones kept for the tab the game has disabled.'
                : 'No upgrade preset is kept for this tab: the cards are left, and upgrades are bought as in a usual battle.'}</p>
            )}
          </div>
        )}
        <div className="stacked">
          <p className="label lead">With a battle in hand: {when === 'next' ? `it is recorded, and ${what} starts when it ends` : 'it is ended first, as if the tower had fallen'}</p>
          <Segmented label="with a battle in hand" value={when} options={[{ id: 'next', label: 'After it ends' }, { id: 'now', label: 'End it now' }]} onChange={setWhen} />
          {earning != null && <p className="note under">The battle in hand is earning {figure(earning)} an hour. A farm earns most in its last waves, and the next one begins from the first.</p>}
        </div>
        <div className="rows">
          <Setting label="Auto-restart" hint={kind === 'dissonant' ? 'One Dissonant run, then usual battles on the tier' : 'Retry the tier each time a battle ends'}>
            <Switch label="auto-restart" on={autoRestart} onChange={setAutoRestart} />
          </Setting>
          <Setting label="Every wave" hint={everyWave ? 'Every wave is filmed, as for a tier not yet recorded' : 'Left to the tool: lean once the tier is well recorded, a film every 50 waves'}>
            <Switch label="every wave" on={everyWave} onChange={chooseEveryWave} />
          </Setting>
          <Setting label="Game speed" hint="Set when the run starts">
            <Stepper label="game speed" value={speed} min={0.5} max={10} step={0.5} onChange={setSpeed} format={speedText} />
          </Setting>
        </div>
      </section>

      {/* In sight at the foot of the screen, however far it is scrolled: the button, and what it starts. */}
      <div className="start-foot">
        {reason && <Notice>{reason}</Notice>}
        {data.agent?.power?.onBattery && (
          <p className="note">The Mac is on battery{data.agent.power.charge != null ? ` at ${data.agent.power.charge}%` : ''}. With its lid closed it sleeps, and the farm stands still.</p>
        )}
        <p className="start-summary" aria-label="what the button starts">{summary.map((part) => <span key={part}>{part}</span>)}</p>
        <div className="start-buttons">
          {plans.known && (
            <button type="button" className="button" disabled={!now.online || queueBusy || queue.entries.length >= mostQueued} title={`${battleOf(stands)} is played after the battles before it${kind === 'tournament' ? ', by the free ticket only' : ''}`} onClick={() => actions.send('queueAdd', { setup: { id: planId(), name: '', start: stands } })}>Add to queue</button>
          )}
          {question ? (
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
        <Queue queue={queue} actions={actions} online={now.online} busy={queueBusy || now.phase === 'stopping' || (now.phase === 'starting' && !now.attached)} />
        <Presets wanted={firstSet} onWanted={setWanted} />
        <section className="card record">
          <div className="setting">
            <div><b>Record current battle</b><small>{now.attached ? 'The battle in hand is being recorded already.' : 'Takes over the battle the game is in, at the speed it has. None is started or ended.'}</small></div>
            {!now.attached && <button type="button" className="button" disabled={!!unreachable(now) || now.phase === 'stopping' || now.phase === 'starting'} onClick={record}>Record it</button>}
          </div>
        </section>
      </div>
    </div>
  );
}
