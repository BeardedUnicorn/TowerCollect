// What the account has under way and what is worth doing next: the lab slots, the next moves, and what
// a Dissonant run of a tab would give. Read from the game's export on the Mac with TheTowerSDK (`account.ts` at the
// root, by way of the agent); nothing is worked out here but how long is left.

import { doneAt, forGood, noLabLeft, slowDays, worthWords, type Account, type AccountBuy, type AccountDissonant, type AccountLab, type AccountNextLab, type AccountPlannedLab, type AccountUnlock } from '@towercollect/protocol/account';
import type { DissonantChoice, TournamentStanding } from '@towercollect/protocol';
import { tournamentsFor } from '@towercollect/protocol/stakes';
import type { ReactNode } from 'react';
import { count, duration, figure } from './blocks/format';
import { Fold } from './ui';
import { lapsedWords } from './upcoming';

/// How long is left of something, in its two largest parts: "2d 5h", "3h 12m".
export function left(ms: number): string {
  const hours = Math.floor(ms / 3_600_000);
  return hours >= 24 ? `${Math.floor(hours / 24)}d ${hours % 24}h` : duration(ms);
}

const timeUp = (lab: AccountLab, now: number) => lab.endsAt != null && lab.endsAt <= now;

/// What the fold says closed: a slot that needs something done, or when the next lab is done.
export function labsStand(labs: AccountLab[], now: number): string {
  const idle = labs.filter((lab) => !lab.name).length;
  if (idle > 0) return `${idle} idle`;
  if (labs.some((lab) => timeUp(lab, now))) return 'one is due';
  const next = Math.min(...labs.map((lab) => doneAt(lab, now) ?? Infinity));
  return Number.isFinite(next) ? `next in ${left(next - now)}` : `${labs.length} at work`;
}

const month = (at: number) => new Date(at).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });

/// What is worth most in a slot once it is free: what it costs, and how soon it has made up for it. The
/// day has the research in it, with the speed-ups bought again as they end.
function Then({ lab, plan, account }: { lab: AccountLab; plan: AccountPlannedLab | undefined; account: Account }) {
  if (plan) {
    const paidBy = plan.paybackDays == null ? null : plan.endsAt + plan.paybackDays * 24 * 3_600_000;
    return (
      <small className="then">
        {lab.name ? 'then' : 'worth most here:'} <em>{plan.name} {plan.level}</em> · {figure(plan.coins)} coins · {worthWords(plan)}{paidBy != null && ` (around ${month(paidBy)})`}
      </small>
    );
  }
  const none = noLabLeft(account, lab);
  return none && <small className="then">{none}</small>;
}

/// Each slot: what it is at work on, how long is left, and what follows.
export function LabSlots({ account, now }: { account: Account; now: number }) {
  const labs = account.labs ?? [];
  // (Said once for the card: until 2026-12-21 it stood on every line, and was read on none.)
  const notes = [
    labs.some((lab) => account.labPlan?.some((each) => each.slot === lab.slot)) && `A lab level ${forGood}.`,
    labs.some((lab) => lapsedWords(lab, now)) && 'Times are with each speed-up bought again as it ends, as far as your cells keep them up.',
  ].filter(Boolean);
  return (
      <section className="card labs" aria-label="the lab slots">
        <ul>
          {labs.map((lab) => (
            <li key={lab.slot} className={lab.name ? undefined : 'idle'}>
              <span className="slot" aria-label={`slot ${lab.slot}`}>{lab.slot}</span>
              <div>
                <b>{lab.name ? `${lab.name} ${lab.level ?? ''}` : 'Nothing in it'}</b>
                <small>{!lab.name ? `slot ${lab.slot} stands idle` : [
                  lab.boost && lab.boostEndsAt != null && lab.boostEndsAt > now ? `x${lab.boost} for ${left(lab.boostEndsAt - now)}` : 'no speed-up',
                  lapsedWords(lab, now),
                ].filter(Boolean).join(' · ')}</small>
                <Then lab={lab} plan={account.labPlan?.find((each) => each.slot === lab.slot)} account={account} />
              </div>
              {lab.name && <span>{lab.endsAt == null ? '–' : timeUp(lab, now) ? 'due' : left(doneAt(lab, now)! - now)}</span>}
            </li>
          ))}
        </ul>
        {notes.length > 0 && <p className="note">{notes.join(' ')}</p>}
      </section>
  );
}

/// The lab slots, folded. Nothing where the export has not been read.
export function Labs({ account, now }: { account: Account | null | undefined; now: number }) {
  const labs = account?.labs ?? [];
  if (!account || labs.length === 0) return null;
  return <Fold cards label="Labs" value={labs.some((lab) => !lab.name) ? <em className="warn">{labsStand(labs, now)}</em> : labsStand(labs, now)}><LabSlots account={account} now={now} /></Fold>;
}

/// A Dissonant run is a move when the coins make up for the farm given up in fewer days than this.
const soonDays = 3;

const cost = (move: { coins: number; covered?: boolean }) => `${figure(move.coins)} coins${move.covered == null ? '' : move.covered ? ', in hand' : ', not in hand yet'}`;

/// How soon something has paid for itself, short enough for a column: "under a day", "16 days", "22 to 44 days".
export function paysBack(days: number | null | undefined, most?: number): string {
  if (days == null) return 'not worked out';
  const whole = Math.round(days), last = Math.round(most ?? 0);
  if (last > whole && whole > 0) return `${count(whole)} to ${count(last)} days`;
  return days < 1 ? 'under a day' : `${count(whole)} ${whole === 1 ? 'day' : 'days'}`;
}

/// The slot that has an earlier level of a lab in it: the next cannot be begun until that is done.
const slotOf = (account: Account, name: string) => account.labs?.find((each) => each.name === name);

/// Asks for something to be saved for, and which goal there is: with neither (an older agent) no button is drawn.
export interface Saving { goal: string | null; save: (name: string, coins: number) => void }

function SaveFor({ name, move, saving }: { name: string; move: { coins: number; covered?: boolean }; saving?: Saving }) {
  if (!saving || move.covered !== false) return null;
  return saving.goal === name ? <small className="saving">Saving for this</small> : <button type="button" className="button small" onClick={() => saving.save(name, move.coins)}>Save for this</button>;
}

/// One move: what it is and what it costs, how soon it is paid back, and what it adds.
function Move({ name, move, payback, saving, children }: { name: string; move: { coins: number; gain: number; covered?: boolean }; payback: string; saving?: Saving; children?: ReactNode }) {
  return (
    <li className="move">
      <div><b>{name}</b><small>{cost(move)}</small>{children}<SaveFor name={name} move={move} saving={saving} /></div>
      <span className="pays"><small>pays back in </small>{payback}</span>
      <span className="coins">+{figure(move.gain)}<small> a day</small></span>
    </li>
  );
}

function NextLab({ lab, account, saving }: { lab: AccountNextLab; account: Account; saving?: Saving }) {
  const before = slotOf(account, lab.name);
  return (
    <Move name={`${lab.name} ${lab.level}`} move={lab} payback={paysBack(lab.paybackDays)} saving={saving}>
      <small>{left(lab.hours * 3_600_000)} in a slot without a speed-up</small>{before && <small>not yet: level {before.level} is in slot {before.slot}</small>}
    </Move>
  );
}

function NextBuy({ buy, account, now, saving }: { buy: AccountBuy; account: Account; now: number; saving?: Saving }) {
  const lab = buy.afterLab ? slotOf(account, buy.afterLab) : undefined, done = lab && doneAt(lab, now);
  return (
    <Move name={buy.name} move={buy} payback={paysBack(buy.paybackDays, buy.paybackDaysAtMost)} saving={saving}>
      {buy.afterLab && <small>after {buy.afterLab}, in a slot now and paid for{done != null && done > now ? `: done in ${left(done - now)}` : ''}</small>}{(buy.first ?? []).length > 0 && <small>First: {buy.first!.join('; ')}</small>}
    </Move>
  );
}

/// What the coins, the cells and a run are best spent on next, as TheTowerSDK reckons it: the labs, what
/// else coins buy, the speed-ups the cells keep up, and a Dissonant run that soon pays. Nothing where
/// none of it is known.
function movesOf(account: Account | null | undefined) {
  const labs = (account?.nextLabs ?? []).slice(0, 5), buys = (account?.nextBuys ?? []).slice(0, 3);
  const soon = labs.filter((lab) => (lab.paybackDays ?? 0) <= slowDays), slow = labs.filter((lab) => (lab.paybackDays ?? 0) > slowDays);
  // For coins, on the tier farmed: the only one said in days. The first wave that pays soon enough.
  const run = (account?.dissonant ?? []).flatMap((each) => {
    const row = each.rows?.find((one) => one.days != null && one.days < soonDays);
    return row ? [{ ...each, row }] : [];
  })[0];
  const boosts = account?.boosts;
  if (!account || (labs.length === 0 && buys.length === 0 && !boosts && !run)) return null;
  return { labs, buys, soon, slow, run, boosts };
}

const slotsWords = (slots: Array<{ slot: number; boost: number }>) => slots.map((each) => `x${each.boost} in slot ${each.slot}`).join(', ');

/// What the export has in hand, the coins and cells first. (Until 2026-12-21 those two alone were said.)
function inHandWords(has: NonNullable<Account['balances']>): string {
  const rest = (['stones', 'gems', 'medals', 'bits', 'keys'] as const).filter((each) => has[each] != null).map((each) => `${count(has[each]!)} ${each}`);
  return [`${figure(has.coins)} coins`, `${figure(has.cells)} cells`, ...rest].join(', ');
}

/// What the paybacks were reckoned with, and how far apart the runs behind it are.
function incomeWords(account: Account): string {
  const { coinsPerDay, coinsPerDayBand: band, hoursPerDay, hoursOverDays: days } = account;
  const hours = hoursPerDay == null ? '' : days == null ? `, as earned in the last day's ${hoursPerDay} hours of battle`
    : `, by your middle run and ${hoursPerDay} hours of battle a day${days > 1 ? ` (over the last ${days} days)` : ''}`;
  const apart = band ? ` A lean run (one in four) makes under ${figure(band[0])} a day, and a good one (one in four) over ${figure(band[1])}: a payback is that much longer or shorter.` : '';
  return `TheTowerSDK's estimates, at ${figure(coinsPerDay!)} coins a day${hours}.${apart}`;
}

/// Whether there is anything to say of the next moves.
export const hasMoves = (account: Account | null | undefined) => movesOf(account) !== null;

/// The next moves, open. `children` come under them, in the same card.
export function Moves({ account, now = Date.now(), saving, children }: { account: Account; now?: number; saving?: Saving; children?: ReactNode }) {
  const moves = movesOf(account);
  if (!moves) return null;
  const { labs, buys, soon, slow, run, boosts } = moves;
  // (One the coins in hand pay for, and that adds more than any lab, is the first thing to know.)
  const buysFirst = buys.some((buy) => buy.covered && labs.every((lab) => buy.gain > lab.gain));
  const lab = (each: AccountNextLab) => <NextLab key={`${each.name} ${each.level}`} lab={each} account={account} saving={saving} />;
  const forCoins = buys.length > 0 && <><h4>For coins alone</h4><ul>{buys.map((buy) => <NextBuy key={buy.name} buy={buy} account={account} now={now} saving={saving} />)}</ul></>;
  return (
      <section className="card labs moves" aria-label="what is worth doing next">
        {account.sdkBehind && <p className="note behind">The game is newer than TheTowerSDK was checked against. Check a price in the game before you buy.</p>}
        {account.balances && <p className="note">In hand: {inHandWords(account.balances)}.</p>}
        {(labs.length > 0 || buys.length > 0) && <p className="move-heads" aria-hidden="true"><span>Pays back in</span><span>Adds a day</span></p>}
        {buysFirst && forCoins}
        {soon.length > 0 && <><h4>Labs</h4><ul>{soon.map(lab)}</ul></>}
        {slow.length > 0 && <><h4>Slow to pay back</h4><ul>{slow.map(lab)}</ul></>}
        {!buysFirst && forCoins}
        {labs.length > 0 && <p className="note">A lab level {forGood}. Its payback is counted from the day it is done.</p>}
        {run && (
          <>
            <h4>A Dissonant run</h4>
            <p className="note">Without {run.tab === 'utility' ? 'Utility' : run.tab} on Tier {run.tier}, one that reaches wave {count(run.row.wave)} adds {Math.round(run.row.gain * 100)}% {boostOf[run.tab]} for good, and makes up for the farm given up in {run.row.days! < 1 ? 'under a day' : `${run.row.days} days`}. Your best reached wave {count(run.wave)}.</p>
          </>
        )}
        {boosts && (
          <>
            <h4>Lab speed-ups</h4>
            <p className="note">Your cells keep up {slotsWords(boosts.slots)}.{boosts.earnedLow != null && boosts.earnedLow < boosts.cellsADay && ` After a lean run${boosts.leanSlots && boosts.leanSlots.length > 0 ? `, only ${slotsWords(boosts.leanSlots)}` : ' they run short, and a lab takes longer than is said here'}.`}</p>
          </>
        )}
        {(account.coinsPerDay != null || boosts || labs.length > 0 || (account.unranked ?? []).length > 0) && (
          <Fold label="How this is worked out">
            {labs.length > 0 && <p className="note">Labs stand in the order of the coins a day they add for each hour of a slot.</p>}
            {account.coinsPerDay != null && <p className="note">{incomeWords(account)}</p>}
            {boosts && <p className="note">The speed-ups take {figure(boosts.cellsADay)} cells a day of the {figure(boosts.earned)} your middle run makes, by the wiki's prices: check one on the Labs screen.{boosts.earnedLow != null && boosts.earnedLow < boosts.cellsADay && ` A lean run (one in four) makes under ${figure(boosts.earnedLow)} a day.`}</p>}
            {(account.unranked ?? []).length > 0 && (
              <>
                <h4>Not ranked</h4>
                <p className="note">What has no worth in coins worked out. Not listed above is not the same as not worth it.</p>
                <ul className="unranked">{account.unranked!.map((each) => <li key={each.name}><div><b>{each.name}</b><small>{each.why}</small></div></li>)}</ul>
              </>
            )}
          </Fold>
        )}
        {children}
      </section>
  );
}

/// The next weapon and what the Workshop opens next: what each costs, and what is short of it where what is in
/// hand is known (on the Mac). None of it is advice: nobody has worked out what any of them would add.
export function Unlocks({ account, standing, saving }: { account: Account; standing?: TournamentStanding | null; saving?: Saving }) {
  const unlocks = account.unlocks ?? [];
  // (It gives the stones in hand away, so it is worked out here from what the Mac alone has.)
  const away = (each: AccountUnlock) => {
    const has = each.kind === 'weapon' ? account.balances?.stones : undefined;
    return has == null || has >= each.price ? null : tournamentsFor(each.price - has, standing, account.leagues);
  };
  const inHand = (each: AccountUnlock) => account.balances?.[each.currency];
  const shown = (each: AccountUnlock, value: number) => (each.currency === 'stones' ? count(value) : figure(value));
  const state = (each: AccountUnlock) => {
    const has = inHand(each);
    if (each.covered == null) return '';
    return each.covered ? ', in hand' : has != null ? `, ${shown(each, each.price - has)} short` : ', not in hand yet';
  };
  if (unlocks.length === 0) return null;
  return (
    <>
      <ul>
        {unlocks.map((each) => (
          <li key={each.name}>
            <div>
              <b>{each.name}</b>
              <small>{shown(each, each.price)} {each.currency}{state(each)}</small>
              {away(each) && <small>about {count(away(each)!.tournaments)} more tournaments, at what your last {away(each)!.of === 1 ? 'one' : count(away(each)!.of)} paid ({count(away(each)!.each)} stones each)</small>}
              {each.kind === 'weapon' && <small>which weapon is for good: it cannot be changed or refunded</small>}
              {each.currency === 'coins' && <SaveFor name={each.name} move={{ coins: each.price, covered: each.covered }} saving={saving} />}
            </div>
            {inHand(each) != null && <span>{each.covered ? 'in hand' : `${Math.floor((100 * inHand(each)!) / each.price)}%`}</span>}
          </li>
        ))}
      </ul>
      {unlocks.some((each) => each.kind === 'workshop') && <p className="note">What a Workshop unlock would add is not worked out: TheTowerSDK has no figure for it.</p>}
      <WeaponLevels account={account} />
    </>
  );
}

/// What the stones buy besides the next weapon: the next level of each stat of the weapons there are. (Until
/// 2026-12-21 only the next weapon was said, which was 1,571 stones off, with levels to be had from 5.)
function WeaponLevels({ account }: { account: Account }) {
  const weapons = account.weapons ?? [];
  if (weapons.length === 0) return null;
  return (
    <Fold label="Weapon levels" hint={`Stones for the next level of each stat of your ${count(weapons.length)} weapons`}>
      <ul>
        {weapons.map((weapon) => (
          <li key={weapon.name}><div><b>{weapon.name}</b><small>{weapon.stats.map((stat) => `${stat.name} to level ${stat.level}: ${count(stat.stones)}`).join(' · ')}</small></div></li>
        ))}
      </ul>
      <p className="note">A level {forGood}, and a Cooldown level changes which weapons go off together. Which level adds most is not worked out.</p>
    </Fold>
  );
}

/// The tiers' milestones nearest to be had: what each pays, and how far the best wave is from it. None of it says
/// that a run would get there: nobody has worked that out.
export function Milestones({ account }: { account: Account }) {
  const milestones = account.milestones ?? [];
  if (milestones.length === 0) return null;
  return (
    <>
      <ul>
        {milestones.map((each) => (
          <li key={`${each.tier} ${each.wave}`}>
            <div>
              <b>Tier {each.tier}, wave {count(each.wave)}</b>
              <small>{each.reward}</small>
              <small>{each.reached ? 'reached: claim it in the game' : each.best > 0 ? `your best is ${count(each.best)}, ${count(each.wave - each.best)} short` : 'no wave reached on this tier yet'}</small>
            </div>
            <span>{each.reached ? 'to claim' : `${Math.floor((100 * each.best) / each.wave)}%`}</span>
          </li>
        ))}
      </ul>
      <p className="note">Those that pay stones come first. Whether a run would get that far is not worked out.</p>
    </>
  );
}

/// The next moves, the unlocks and the milestones, folded, for a screen with the run in hand on it.
export function NextMoves({ account, standing, saving }: { account: Account | null | undefined; standing?: TournamentStanding | null; saving?: Saving }) {
  const moves = movesOf(account);
  if (!account || !moves) return null;
  // (Of the labs, one that can be begun before one whose last level is still in a slot.)
  const first = moves.soon.find((lab) => !slotOf(account, lab.name)) ?? moves.soon[0] ?? moves.slow[0];
  return (
    <Fold cards label="Next moves" hint={first ? `${first.name} ${first.level}` : moves.buys[0]?.name}>
      <Moves account={account} saving={saving}>{(account.unlocks ?? []).length > 0 && <><h4>To unlock</h4><Unlocks account={account} standing={standing} saving={saving} /></>}{(account.milestones ?? []).length > 0 && <><h4>Milestones</h4><Milestones account={account} /></>}</Moves>
    </Fold>
  );
}

/// What each tab's boost is of.
const boostOf: Record<AccountDissonant['tab'], string> = { attack: 'damage', defense: 'health', utility: 'coins', weapons: 'UW damage' };

/// What a Dissonant run without `tab` has given on `tier`, and what one that gets further would.
export function DissonantWorth({ account, tier, tab }: { account: Account | null | undefined; tier: number; tab: DissonantChoice }) {
  if (tab === 'keep' || !account?.dissonant) return null;
  const of = boostOf[tab];
  const has = account.dissonant.find((each) => each.tier === tier && each.tab === tab);
  if (!has) return <p className="note under">No Dissonant run has been made on Tier {tier} yet: its boost to {of} goes by the wave it reaches, and stays.</p>;
  const rows = (has.rows ?? []).slice(0, 3);
  return (
    <div className="dissonant-worth" aria-label="what the run is worth">
      <p className="note under">
        {has.wave === 0 ? `None made without this tab on Tier ${tier} yet.`
          : `Best so far: wave ${count(has.wave)}, for x${has.boost.toFixed(2)} ${of}. ${rows.length > 0 ? 'A run that ends before it adds nothing.' : 'Nothing more is gained past wave 5,000.'}`}
      </p>
      {rows.length > 0 && (
        <ul>
          {rows.map((row) => (
            <li key={row.wave}>
              <span>Wave {count(row.wave)}</span>
              <b>+{Math.round(row.gain * 100)}% {of}</b>
              {row.days != null && <small>{row.days < 1 ? 'made up for within a day' : `made up for in ${row.days} days`}</small>}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
