// What the account has under way and what is worth doing next: the lab slots, and what a Dissonant run
// of a tab would give. Read from the game's export on the Mac with TheTowerSDK (`account.ts` at the
// root, by way of the agent); nothing is worked out here but how long is left.

import type { Account, AccountDissonant, AccountLab } from '@towercollect/protocol/account';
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

/// The lab slots, and the levels worth most next. Nothing where the export has not been read.
export function Labs({ account, now }: { account: Account | null | undefined; now: number }) {
  const labs = account?.labs ?? [];
  if (!account || labs.length === 0) return null;
  const next = (account.nextLabs ?? []).slice(0, 5);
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
        {next.length > 0 && (
          <>
            <h4>Worth most next</h4>
            <ul>
              {next.map((lab) => (
                <li key={`${lab.name} ${lab.level}`}>
                  <div><b>{lab.name} {lab.level}</b><small>{figure(lab.coins)} coins · {left(lab.hours * 3_600_000)} without a speed-up</small></div>
                  <span className="coins">+{figure(lab.gain)} a day</span>
                </li>
              ))}
            </ul>
            <p className="note">TheTowerSDK's estimate, by coins a day for each hour of a slot. Research cannot be undone.</p>
          </>
        )}
      </section>
    </Fold>
  );
}

/// What each tab's boost is of.
const boosts: Record<AccountDissonant['tab'], string> = { attack: 'damage', defense: 'health', utility: 'coins', weapons: 'UW damage' };

/// What a Dissonant run without `tab` has given on `tier`, and what one that gets further would.
export function DissonantWorth({ account, tier, tab }: { account: Account | null | undefined; tier: number; tab: DissonantChoice }) {
  if (tab === 'keep' || !account?.dissonant) return null;
  const of = boosts[tab];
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
