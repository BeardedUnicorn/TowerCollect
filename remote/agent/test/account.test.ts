// What `account.ts` (at the root) makes of the game's export: held on an export made up here, with
// TheTowerSDK's own readers and formulas under it.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { accountOf } from '../../../account.ts';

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
