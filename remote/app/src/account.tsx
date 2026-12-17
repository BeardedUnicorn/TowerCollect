// What the account has under way and what is worth doing next: the lab slots, the next moves, and what
// a Dissonant run of a tab would give. Read from the game's export on the Mac with TheTowerSDK (`account.ts` at the
// root, by way of the agent); nothing is worked out here but how long is left.

import type { Account, AccountBuy, AccountDissonant, AccountLab, AccountNextLab } from '@towercollect/protocol/account';
import type { DissonantChoice } from '@towercollect/protocol';
import { count, duration, figure } from './blocks/format';
import { Fold } from './ui';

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
  const next = Math.min(...labs.map((lab) => lab.endsAt ?? Infinity));
  return Number.isFinite(next) ? `next in ${left(next - now)}` : `${labs.length} at work`;
}

/// The lab slots. Nothing where the export has not been read.
export function Labs({ account, now }: { account: Account | null | undefined; now: number }) {
  const labs = account?.labs ?? [];
  if (!account || labs.length === 0) return null;
  return (
    <Fold cards label="Labs" value={labsStand(labs, now)}>
      <section className="card labs" aria-label="the lab slots">
        <ul>
          {labs.map((lab) => (
            <li key={lab.slot} className={lab.name ? undefined : 'idle'}>
              <div>
                <b>{lab.name ? `${lab.name} ${lab.level ?? ''}` : 'Nothing in it'}</b>
                <small>{lab.name
                  ? lab.boost && lab.boostEndsAt != null && lab.boostEndsAt > now ? `x${lab.boost} for ${left(lab.boostEndsAt - now)}` : 'no speed-up'
                  : `slot ${lab.slot} stands idle`}</small>
              </div>
              {lab.name && <span>{lab.endsAt == null ? '–' : timeUp(lab, now) ? 'due' : left(lab.endsAt - now)}</span>}
            </li>
          ))}
        </ul>
      </section>
    </Fold>
  );
}

/// A lab that takes longer than this to make up for its coins is listed after the others, and said to
/// be slow: Gold Bot Duration stood first on 2026-12-17 for 86.8B coins and 83 days.
const slowDays = 30;
/// A Dissonant run is a move when the coins make up for the farm given up in fewer days than this.
const soonDays = 3;

/// What something costs, whether the coins in hand pay for it, and how soon it has made up for them.
function price(move: { coins: number; paybackDays?: number; covered?: boolean }): string {
  return [
    `${figure(move.coins)} coins${move.covered == null ? '' : move.covered ? ', in hand' : ', not in hand yet'}`,
    move.paybackDays == null ? null : move.paybackDays < 1 ? 'made up for within a day' : `made up for in ${count(Math.round(move.paybackDays))} ${Math.round(move.paybackDays) === 1 ? 'day' : 'days'}`,
  ].filter(Boolean).join(' · ');
}

function NextLab({ lab }: { lab: AccountNextLab }) {
  return (
    <li>
      <div><b>{lab.name} {lab.level}</b><small>{price(lab)}</small><small>{left(lab.hours * 3_600_000)} in a slot without a speed-up</small></div>
      <span className="coins">+{figure(lab.gain)} a day</span>
    </li>
  );
}

function NextBuy({ buy }: { buy: AccountBuy }) {
  return (
    <li>
      <div><b>{buy.name}</b><small>{price(buy)}</small>{(buy.first ?? []).length > 0 && <small>First: {buy.first!.join('; ')}</small>}</div>
      <span className="coins">+{figure(buy.gain)} a day</span>
    </li>
  );
}

/// What the coins, the cells and a run are best spent on next, as TheTowerSDK reckons it: the labs, what
/// else coins buy, the speed-ups the cells keep up, and a Dissonant run that soon pays. Nothing where
/// none of it is known.
export function NextMoves({ account }: { account: Account | null | undefined }) {
  const labs = (account?.nextLabs ?? []).slice(0, 5), buys = (account?.nextBuys ?? []).slice(0, 3);
  const soon = labs.filter((lab) => (lab.paybackDays ?? 0) <= slowDays), slow = labs.filter((lab) => (lab.paybackDays ?? 0) > slowDays);
  // For coins, on the tier farmed: the only one said in days. The first wave that pays soon enough.
  const run = (account?.dissonant ?? []).flatMap((each) => {
    const row = each.rows?.find((one) => one.days != null && one.days < soonDays);
    return row ? [{ ...each, row }] : [];
  })[0];
  const boosts = account?.boosts;
  if (!account || (labs.length === 0 && buys.length === 0 && !boosts && !run)) return null;
  const first = soon[0] ?? slow[0];
  return (
    <Fold cards label="Next moves" value={first ? `${first.name} ${first.level}` : buys[0]?.name}>
      <section className="card labs" aria-label="what is worth doing next">
        {account.balances && <p className="note">In hand: {figure(account.balances.coins)} coins, {figure(account.balances.cells)} cells.</p>}
        {soon.length > 0 && <><h4>Labs</h4><ul>{soon.map((lab) => <NextLab key={`${lab.name} ${lab.level}`} lab={lab} />)}</ul></>}
        {slow.length > 0 && <><h4>Slow to pay back</h4><ul>{slow.map((lab) => <NextLab key={`${lab.name} ${lab.level}`} lab={lab} />)}</ul></>}
        {labs.length > 0 && <p className="note">By coins a day for each hour of a slot. Research cannot be undone.</p>}
        {buys.length > 0 && <><h4>For coins alone</h4><ul>{buys.map((buy) => <NextBuy key={buy.name} buy={buy} />)}</ul></>}
        {boosts && (
          <>
            <h4>Lab speed-ups</h4>
            <p className="note">Your cells keep up {boosts.slots.map((each) => `x${each.boost} in slot ${each.slot}`).join(', ')}: {figure(boosts.cellsADay)} a day of the {figure(boosts.earned)} you earn, by the wiki's prices. Check one on the Labs screen.</p>
          </>
        )}
        {run && (
          <>
            <h4>A Dissonant run</h4>
            <p className="note">Without {run.tab === 'utility' ? 'Utility' : run.tab} on Tier {run.tier}, one that reaches wave {count(run.row.wave)} adds {Math.round(run.row.gain * 100)}% {boostOf[run.tab]} for good, and makes up for the farm given up in {run.row.days! < 1 ? 'under a day' : `${run.row.days} days`}. The best so far reached wave {count(run.wave)}: how far the next gets is yours to judge.</p>
          </>
        )}
        {account.coinsPerDay != null && <p className="note">TheTowerSDK's estimates, at {figure(account.coinsPerDay)} coins a day{account.hoursPerDay != null ? `, as earned in the last day's ${account.hoursPerDay} hours of battle` : ''}.</p>}
      </section>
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
