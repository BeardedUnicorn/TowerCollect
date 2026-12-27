// What `account.ts` (at the root) makes of the game's export: held on an export made up here, with
// TheTowerSDK's own readers and formulas under it.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { LAB_RESEARCH_SLUG_TO_INDEX } from '@beardedunicorn/thetowersdk';
import { labDurationDaysToReachLevel } from '@beardedunicorn/thetowersdk/mechanics';
import { planSpendingFromSave } from '@beardedunicorn/thetowersdk/save';
import { accountOf, buyOf, milestonesOf, nextLabsOf, planOf, topTierOf, unrankedOf } from '../../../account.ts';

const at = Date.parse('2026-12-17T17:00:00.000Z'), hour = 3_600_000;
const levels = (given: Record<number, number>) => Array.from({ length: 260 }, (_, index) => given[index] ?? 0);
const waves = (given: Record<number, number>) => Array.from({ length: 25 }, (_, tier) => given[tier] ?? 0);

/// Three slots had, the third with nothing in it, and a fourth row the account does not have.
const root = (): Record<string, unknown> => ({
  exportedAt: new Date(at).toISOString(),
  labsUnlocked: 2, labResearchInt: [60, 22, 0, 0, 0], labActiveBool: [true, true, false, false, false], labLevel: [0, 0, 0, 0, 0],
  labSpeedUpSpeed: [2, 1, 1, 1, 1], labSpeedUpRemainingSeconds: [3600, 0, 0, 0, 0],
  researchLevel: levels({ 60: 17, 22: 68 }), researchPercentComplete: levels({}),
  researchCompleteDate: Array.from({ length: 260 }, (_, index) => new Date(at + (index === 60 ? 10 : 4) * hour).toISOString()),
  dissonanceDamageBoost: waves({ 7: 5000 }), dissonanceHealthBoost: waves({}), dissonanceCoinBoost: waves({ 7: 2423 }), dissonanceUltDamageBoost: waves({}),
});

test('the lab slots the account has are said, with their speed-ups counted, and one with nothing in it', () => {
  const account = accountOf(root())!;
  assert.equal(account.exportedAt, at);
  assert.deepEqual(account.labs, [
    // Ten hours at the slot's own pace, and x2 for the first of them: nine.
    { slot: 1, name: 'Golden Tower Bonus', level: 18, endsAt: at + 9 * hour, boost: 2, boostEndsAt: at + hour },
    { slot: 2, name: 'Coins / Kill Bonus', level: 69, endsAt: at + 4 * hour },
    { slot: 3 },
  ]);
});

test('an export that says nothing of the slots does not have them idle', () => {
  const { labResearchInt: _int, labActiveBool: _active, labLevel: _level, labSpeedUpSpeed: _speed, labSpeedUpRemainingSeconds: _left, ...rest } = root();
  assert.equal(accountOf(rest)!.labs, undefined);
  assert.equal(accountOf({ ...root(), exportedAt: undefined }), null);
});

test('a Dissonant run is worth what it gets past the best wave, and nothing at wave 5,000', () => {
  const dissonant = accountOf(root())!.dissonant!;
  const of = (tab: string) => dissonant.find((each) => each.tier === 7 && each.tab === tab)!;
  // 1 + (3 - 1) x (2423 / 5000)^1.75: the game's formula for coins, and half a hundredth by the echo at level 0 of none other.
  assert.ok(Math.abs(of('utility').boost - 1.563) < 0.001, String(of('utility').boost));
  assert.deepEqual(of('utility').rows!.map((row) => row.wave), [2500, 3000, 3500, 4000, 4500, 5000]);
  assert.ok(of('utility').rows!.every((row, index, all) => row.gain > (all[index - 1]?.gain ?? 0)));
  assert.equal(of('attack').boost, 5);
  assert.equal(of('attack').rows, undefined);
  assert.equal(of('defense').wave, 0);
  // Only tiers a Dissonant run was made on.
  assert.deepEqual([...new Set(dissonant.map((each) => each.tier))], [7]);
});

test('the milestones nearest to be had are said: those to claim, those that pay stones, then the rest', () => {
  const best = waves({ 1: 5000, 2: 5000, 3: 5000, 4: 5000, 5: 5000, 6: 5000, 7: 5000, 8: 5000, 9: 1823, 10: 5000, 11: 858, 12: 747, 13: 317 });
  // How many of a tier's 23 are claimed, from the first: up to the best wave, and all of Tiers 1 to 8 and 10.
  const upTo: Record<number, number> = { 9: 20, 11: 17, 12: 16, 13: 14 };
  const claimedOf = (count: (tier: number) => number) => ({ ...root(), highestWaveThisTier: best, milestonesRewardClaimed: Array.from({ length: 25 * 23 }, (_, index) => index >= 23 && index % 23 < count(Math.floor(index / 23))) });
  const near = milestonesOf(claimedOf((tier) => upTo[tier] ?? 23), 13);
  assert.deepEqual(near, [
    { tier: 12, wave: 750, best: 747, reward: '15 Stones' },
    { tier: 11, wave: 1000, best: 858, reward: '10 Stones' },
    { tier: 13, wave: 400, best: 317, reward: '20 Stones' },
    { tier: 9, wave: 2000, best: 1823, reward: '85 Gems' },
  ]);
  // One reached and not claimed comes before all of them, and a tier past the highest unlocked is not said.
  const first = milestonesOf(claimedOf((tier) => (tier === 9 ? 19 : upTo[tier] ?? 23)), 12);
  assert.deepEqual([first[0].tier, first[0].wave, first[0].reached], [9, 1500, true]);
  assert.ok(first.every((each) => each.tier <= 12));
  // A next one that pays no stones, with stones after it: both are looked at.
  const both = milestonesOf(claimedOf((tier) => (tier === 11 ? 18 : upTo[tier] ?? 23)), 11);
  assert.deepEqual(both.filter((each) => each.tier === 11).map((each) => [each.wave, each.reward]), [[1500, '15 Stones'], [1250, '80 Gems']]);
  assert.ok(milestonesOf(claimedOf(() => 0), 13).length <= 5);
});

test('an export that says nothing of the milestones, or has another number of them, has none said', () => {
  assert.deepEqual(milestonesOf(root(), 12), []);
  assert.deepEqual(milestonesOf({ ...root(), milestonesRewardClaimed: Array.from({ length: 25 * 24 }, () => false) }, 12), []);
  assert.deepEqual(milestonesOf({ ...root(), milestonesRewardClaimed: Array.from({ length: 25 * 23 }, () => false) }, undefined), []);
});

test('a buy is priced without a lab that is in a slot and paid for, and a milestone claimed is not asked for', () => {
  const each = {
    candidate: 'Coin Bonus enhancement 0 → 1', totalCoins: 59.34e9, gainPerDay: { low: 1.3e9, likely: 2.6e9, high: 2.6e9 },
    gates: [{ name: 'Workshop Enhancements lab', coins: 4.34e9, slotHours: 72 }, { name: 'more than 50B spent on other Utility enhancements', coins: 50e9 }],
  };
  const warnings = ['the Coin Bonus enhancement also needs the Tier 12 wave 60 milestone claimed, which costs no coins and is not checked here'];
  const lab = [{ slot: 4, name: 'Workshop Enhancements', level: 1 }];
  const none = buyOf(each, warnings, root(), [], 57e9);
  assert.equal(none.coins, 59.34e9);
  assert.equal(none.covered, false);
  assert.deepEqual(none.first?.slice(0, 2), ['Workshop Enhancements lab', 'more than 50B spent on other Utility enhancements']);
  assert.match(none.first![2], /^the Tier 12 wave 60 milestone claimed/);
  assert.equal(none.afterLab, undefined);
  const paid = buyOf(each, [], root(), lab, 57e9);
  assert.equal(paid.coins, 55e9);
  assert.equal(paid.covered, true);
  assert.equal(paid.afterLab, 'Workshop Enhancements');
  assert.deepEqual(paid.first, ['more than 50B spent on other Utility enhancements']);
  assert.deepEqual([paid.paybackDays, paid.paybackDaysAtMost], [21.2, 42.3]);
  // Tier 12's sixth milestone is wave 60; the fifth is not it.
  const claimed = (slot: number) => ({ ...root(), milestonesRewardClaimed: Array.from({ length: 25 * 23 }, (_, index) => index === 12 * 23 + slot) });
  assert.equal(buyOf(each, warnings, claimed(5), lab).first!.length, 1);
  assert.equal(buyOf(each, warnings, claimed(4), lab).first!.length, 2);
});

test('the next enhancement is priced from the level the account owns, not from none', () => {
  // On 2026-12-21 the app offered level 1 for 5B coins to an account at level 4: TheTowerSDK 4.6.0 took every account for one with none.
  const run = { battleDate: new Date(at - 12 * hour).toISOString(), gameTime: 72_000, realTime: 18_000, isTournament: false, tier: 7, wave: 3000, killedBy: 8, coinsEarned: 40e9, cellsEarned: 2400 };
  const offered = (level: number) => accountOf({
    ...root(), coins: 100e9, battleHistory: [run], researchLevel: levels({ 60: 17, 22: 68, [LAB_RESEARCH_SLUG_TO_INDEX.workshop_enhancements]: 1 }), enhancementUtilityLevel: [10, level, 0, 0, 0, 0], totalCoinsSpentUtilityEnhancements: 106_677_874_064,
  })!.nextBuys?.find((each) => each.name.startsWith('Coin Bonus enhancement'));
  assert.deepEqual([offered(4)?.name, offered(4)?.coins, offered(4)?.covered], ['Coin Bonus enhancement 4 → 5', 54.5e9, true]);
  assert.equal(offered(0)?.name, 'Coin Bonus enhancement 0 → 1');
});

test('a lab worth researching next is said to take the hours it takes at the lab speed there is, counted once', () => {
  // (The planner ranks nothing for an account with no farm run to reckon income from: one is enough.)
  const run = { battleDate: new Date(at - 12 * hour).toISOString(), gameTime: 72_000, realTime: 18_000, isTournament: false, tier: 7, wave: 3000, killedBy: 8, coinsEarned: 40e9, cellsEarned: 2400 };
  const save = { ...root(), coins: 100e9, researchLevel: levels({ 60: 17, 22: 68, [LAB_RESEARCH_SLUG_TO_INDEX.labs_speed]: 57 }), battleHistory: [run] };
  const queue = planSpendingFromSave({ save, includeSurvival: false })!.labQueue.filter((each) => each.lab === 'Coins / Kill Bonus');
  assert.equal(queue.length, 1);
  const [next] = nextLabsOf(queue.map((each) => ({ ...each, gainPerDay: { low: 1e9, likely: 1e9, high: 1e9 } })), 100e9);
  assert.deepEqual([next.name, next.level, next.covered], ['Coins / Kill Bonus', 70, true]);
  assert.equal(next.hours, Math.round(labDurationDaysToReachLevel('Coins / Kill Bonus', 70, { labSpeedLabLevel: 57 })! * 24));
  // One that adds nothing is not said to be worth it.
  assert.deepEqual(nextLabsOf(queue.map((each) => ({ ...each, gainPerDay: { low: 0, likely: 0, high: 0 } }))), []);
});

test('the slots are planned with the speed-ups bought again, and Labs Speed goes where no lab that pays back is left', () => {
  const speedAt = LAB_RESEARCH_SLUG_TO_INDEX.labs_speed;
  const save = { ...root(), coins: 100e9, researchLevel: levels({ 60: 17, 22: 68, [speedAt]: 57 }) };
  const lab = (name: string, toLevel: number, paybackDays: number) => ({
    candidate: `${name} ${toLevel}`, kind: 'lab', coins: 1e9, totalCoins: 1e9, slotHours: 100, totalSlotHours: 100, gainPerDay: { low: 1e9, likely: 1e9, high: 1e9 },
    permanent: true, confidence: null, model: '', lab: name, toLevel, paybackDays, gainPerSlotHour: 1, gainPerCoin: 1, overlaps: [],
  }) as Parameters<typeof planOf>[1]['labQueue'][number];
  const labQueue = [lab('Gold Bot - Duration', 1, 80), lab('Golden Tower Bonus', 18 + 1, 6)];
  const { plan, keptUp } = planOf(save, { labQueue, boostPolicy: { policy: [{ slot: 0, multiplier: 2 }] } });
  // Ten hours at the slot's own pace: five at x2, where with the one there is let end after an hour it is nine.
  assert.equal(keptUp.get(1), at + 5 * hour);
  assert.equal(plan.find((each) => each.slot === 1)?.name, 'Golden Tower Bonus');
  assert.equal(plan.find((each) => each.slot === 1)?.startsAt, at + 5 * hour);
  // The slow one is in no slot. The empty slot has Labs Speed, with what it does: 1 + 0.02 x 58 over 1 + 0.02 x 57.
  const speed = plan.find((each) => each.slot === 3)!;
  assert.deepEqual([speed.name, speed.level, speed.faster, speed.paybackDays], ['Labs Speed', 58, 0.0093, undefined]);
  assert.ok(!plan.some((each) => each.name.startsWith('Gold Bot')));
  // With no speed-ups known to be kept up, no time is said to be of them.
  assert.equal(planOf(save, { labQueue, boostPolicy: null }).keptUp.size, 0);
});

test('the hours a day are counted over the days the runs go back, and not over a week they do not cover', () => {
  // Four runs of six hours, one a day: six hours a day, where a week's seven days would have it at three and a half.
  const battleHistory = [0, 1, 2, 3].map((day) => ({ battleDate: new Date(at - (day * 24 + 1) * hour).toISOString(), gameTime: 72_000, realTime: 21_600, isTournament: false, tier: 7, wave: 3000, killedBy: 8, coinsEarned: 40e9, cellsEarned: 2400 }));
  const account = accountOf({ ...root(), battleHistory })!;
  assert.ok(account.hoursPerDay! > 5.5 && account.hoursPerDay! < 8.5, String(account.hoursPerDay));
  assert.ok(account.hoursOverDays! < 4.5, String(account.hoursOverDays));
  const [low, high] = account.coinsPerDayBand!;
  assert.ok(low <= account.coinsPerDay! && account.coinsPerDay! <= high);
});

test('what was not ranked leaves out what cannot be bought, and what is said elsewhere', () => {
  const of = (candidate: string, reason: string) => ({ candidate, reason });
  assert.deepEqual(unrankedOf([
    of('Golden Tower Duration', 'already at its last level'), of('Dissonant run', 'no wave given'), of('Module slot levels', 'no model'),
    of('Standard Perks Bonus', 'its prerequisite is not met: perks are off, or neither is marked as taken'),
  ]), [
    { name: 'Module slot levels', why: 'no model' },
    { name: 'Standard Perks Bonus', why: 'it goes by the perks a run takes, which this reckoning leaves out' },
  ]);
});

test('the highest tier unlocked is as far as each tier\'s best wave opens the next, and never less than one played', () => {
  const tier = (of: number, highestWave: number, roundsStarted = 1) => ({ tier: of, highestWave, roundsStarted });
  // 100 waves open the next tier, and 300 from Tier 16 (TheTowerSDK's rows; the wiki's "Tiers").
  assert.equal(topTierOf([tier(1, 4000), tier(2, 100), tier(3, 99)]), 3);
  assert.equal(topTierOf([...Array.from({ length: 14 }, (_, at) => tier(at + 1, 500)), tier(15, 299)]), 15);
  assert.equal(topTierOf([...Array.from({ length: 14 }, (_, at) => tier(at + 1, 500)), tier(15, 300)]), 16);
  // A tier a battle was begun on is open, whatever the export has of the one before it.
  assert.equal(topTierOf([tier(1, 50), tier(4, 12)]), 4);
  // A row with no battle begun opens nothing by itself, and an export with no records says nothing.
  assert.equal(topTierOf([tier(1, 50), tier(4, 0, 0)]), 1);
  assert.equal(topTierOf([]), null);
});
