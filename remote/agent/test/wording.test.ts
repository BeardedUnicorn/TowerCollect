// What the agent says is shown by the Mac app and the phone as it is written (docs/development.md, "How a
// message is worded"; since 2026-12-24). Held here: nothing of the command line or the disk is in a message
// (rule 2), each begins with a capital, and an alert's title has no "TowerCollect:" before it (rule 5). What
// the capture itself writes is held in Swift (`MessageWordingTests`).

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { RemoteStatus } from '@towercollect/protocol';
import { boostNews, labNews, type Account } from '@towercollect/protocol/account';
import { idleBody, idleTitle } from '@towercollect/protocol/idle';
import { battleNotStartedTitle, presetNotSetTitle, tierNotAsAskedTitle, type QueueEntry } from '@towercollect/protocol/plans';
import { sleptTitle } from '@towercollect/protocol/sleep';
import { tournamentNews, type TournamentLook } from '@towercollect/protocol/tournament';
import { endedBadly, stoppedWords } from '../src/agent.ts';
import { BattleQueue, nothingRuns, type Said } from '../src/queue.ts';
import {
  afterColon, argsProblem, cardSwitchSaid, commandWords, goalAsked, launchWords, refusal, senderWords, sentence, sentences, setupAsked, startAsked, statusNews,
} from '../src/rules.ts';
import { status } from './fakes.ts';

/// What rule 2 keeps out: a flag, a key of the terminal, a file's name, the script, a process's id.
const terminal = [/--[a-z]/, /Ctrl-/, /\.json/, /\.\/capture/, /process \d/];

function held(what: string, messages: string[]) {
  assert.ok(messages.length > 0, `${what}: nothing to hold`);
  for (const message of messages) {
    for (const each of terminal) assert.doesNotMatch(message, each, `${what}: ${message}`);
    assert.doesNotMatch(message, /^TowerCollect:/, `${what}: ${message}`);
    assert.match(message, /^[A-Z]/, `${what} begins small: ${message}`);
  }
}

const now = Date.parse('2026-12-19T01:00:00.000Z'), hour = 3_600_000;

test('a refusal of a command is a sentence, with nothing of the command line in it', () => {
  const sent = { type: 'pause' as const, state: 'pending' as const, createdAt: now, askedAt: now };
  const refusals = [
    refusal(null, now), refusal({ ...sent, state: 'done' }, now), refusal({ type: 'pause', state: 'pending' }, now), refusal({ type: 'pause', state: 'pending', createdAt: now }, now),
    refusal({ ...sent, createdAt: now - 75_000, askedAt: now - 75_000 }, now), refusal({ ...sent, args: { tier: 'seven' } as never }, now),
    argsProblem([1]), argsProblem({ ticketGems: 9999 }),
    startAsked('start', { kind: 'nothing' as never }), startAsked('start', { kind: 'battle', tier: 7, without: ['coins'] as never }), startAsked('start', { kind: 'tournament', ticketGems: 9999 }),
    startAsked('start', { kind: 'battle', tier: 0 }), startAsked('start', { kind: 'battle', tier: 7, speed: -1 }), startAsked('start', { kind: 'dissonant', tier: 7, dissonant: 'everything' as never }),
    setupAsked(null), setupAsked({ id: '', start: {} }), setupAsked({ id: 'a', start: { kind: 'inHand' } }), setupAsked({ id: 'a', start: { kind: 'battle', tier: 0 } }),
    goalAsked({ coins: 0 }, now), cardSwitchSaid('not json').message,
  ];
  assert.ok(refusals.every((each) => typeof each === 'string'), JSON.stringify(refusals));
  held('a refusal', refusals as string[]);
});

test('why a capture ended, and what the apps show of the last one, name no status, file or process', () => {
  const ends = [
    endedBadly({ code: null, signal: null, error: 'spawn ENOENT', words: null }), endedBadly({ code: null, signal: 'SIGKILL', words: null }),
    endedBadly({ code: 1, signal: null, words: 'the game closed, and the capture ended with it.' }), endedBadly({ code: 3, signal: null, words: null }),
    endedBadly({ code: 1, signal: null, words: null }, 'The viewer'),
  ];
  assert.equal(endedBadly({ code: 0, signal: null, words: 'Stopped.' }), null);
  held('an end', ends as string[]);
  held('the last stop', (ends as string[]).map(stoppedWords));
  // It is said once that it stopped, and a single sentence has no full stop.
  assert.equal(stoppedWords('The game closed, and the capture ended with it.'), 'The capture stopped: the game closed, and the capture ended with it');
  assert.equal(stoppedWords('The capture could not be started: no space left on device'), 'The capture could not be started: no space left on device');
});

test('an alert has the news for its title, with no "TowerCollect:" before it, and a body that is a sentence', () => {
  const lab = (slot: number, name: string | undefined, level: number, more: object = {}) => ({ slot, ...(name ? { name, level } : {}), ...more });
  const before = { exportedAt: now - hour, labs: [lab(1, 'Damage', 5, { endsAt: now - 60_000 }), lab(2, 'Health', 9, { endsAt: now - 60_000 }), lab(3, 'Coins', 2)] } as Account;
  const after = { exportedAt: now, labs: [lab(1, 'Damage', 6, { endsAt: now + hour, boost: 2, boostEndsAt: now + 0.5 * hour }), lab(2, undefined, 0), lab(3, 'Coins', 2, { endsAt: now + hour, boost: 3, boostEndsAt: now + 2 * hour })] } as Account;
  const labs = labNews(before, after), idleSlot = labNews(null, after), boosts = boostNews(after, [], now).news!, one = boostNews({ ...after, labs: after.labs!.slice(0, 1) }, [], now).news!;
  assert.equal(labs.length, 2);
  const look: TournamentLook = { standing: { league: 'Platinum', joined: false }, exportedAt: now - 60_000, asked: false, playing: false, battle: 'Tier 7, wave 3,079', canEnter: true };
  const open = tournamentNews(look, null, now).news!, closing = tournamentNews({ ...look, battle: null, exportedAt: now + 20.5 * hour }, null, now + 21 * hour).news!;
  const alerts = [...labs, ...idleSlot, boosts, one, open, closing, { title: idleTitle, body: idleBody(now) }];
  held('a title', [...alerts.map((each) => each.title), presetNotSetTitle, battleNotStartedTitle, tierNotAsAskedTitle, sleptTitle]);
  held('a body', alerts.map((each) => each.body));
  assert.deepEqual([boosts.title, one.title], ['Lab speed-ups end soon', 'A lab speed-up ends soon']);
  // One sentence has no full stop after it; two have one each.
  assert.doesNotMatch(idleBody(now), /\.$/);
  assert.match(open.body, /\. .*\.$/);
});

test('a capture that is started is said in the words of the controls, and never by its arguments', () => {
  const starts = [
    launchWords({ kind: 'battle', tier: 1, autoRestart: true, speed: null, when: 'next' }),
    launchWords({ kind: 'dissonant', tier: 7, dissonant: 'utility', endWave: 5000, autoRestart: false, speed: 4.5, when: 'now', upgrades: 'Dissonant', without: ['gems'], collect: 'full' }),
    launchWords({ kind: 'tournament', tier: null, autoRestart: false, speed: null, ticketGems: 50, when: 'next' }),
    launchWords({ kind: 'inHand', tier: null, autoRestart: true, speed: null, without: ['upgrades'], upgrades: 'Farm' }),
  ];
  assert.deepEqual(starts, [
    'Tier 1, Auto-restart on',
    'Dissonant Tier 7, no Utility, ends at wave 5,000, ending the current battle first, Auto-restart off, Game speed x4.5, upgrade preset Dissonant, Gems off, Every wave on',
    'Tournament, a ticket for up to 50 gems, Auto-restart off',
    'the current battle, as it stands, Auto-restart on, Upgrade buying off',
  ]);
  held('a start', starts.map((each) => `Starting a capture: ${each}`));
});

test('a command is said in the words of its button, and whatever was sent with it is no part of them', () => {
  const setup = { id: 'a', name: 'Night farm', start: { kind: 'dissonant', tier: 7, dissonant: 'utility' } };
  const words = [
    commandWords('pause'), commandWords('resume'), commandWords('stopTool'), commandWords('endBattle', { x: 1 }), commandWords('setSpeed', { speed: 4.5 }),
    commandWords('setAutoRestart', { on: true }), commandWords('setUpgradePreset', { name: 'Farm' }), commandWords('setCardPreset', { name: 'Tournament' }), commandWords('setWorkshopPreset', { name: 'Dissonant' }),
    commandWords('setCollect', { what: 'demon', on: false }), commandWords('setCollection', { name: 'full' }), commandWords('startMonitor'), commandWords('startRun', { tier: 7, dissonant: 'keep' }),
    commandWords('setEndWave', { endWave: 5000 }), commandWords('setEndWave'), commandWords('start', { kind: 'dissonant', tier: 7, endWave: 5000 }),
    commandWords('start', { kind: 'battle', tier: 9, when: 'now' }), commandWords('start', { kind: 'tournament', ticketGems: 50 }), commandWords('start', { kind: 'inHand' }),
    commandWords('refreshHistory'), commandWords('setPhoneLink', { on: true }), commandWords('saveSetup', { setup }), commandWords('removeSetup', { id: 'a' }),
    commandWords('queueAdd', { setup, to: 0 }), commandWords('queueEdit', { setup }), commandWords('queueMove', { id: 'a', to: 1 }), commandWords('queueRemove', { id: 'a' }), commandWords('queueGo'),
    commandWords('setGoal', { goal: { name: 'Lab', coins: 5 } }), commandWords('setGoal'), commandWords('setAlerts', { alerts: {} }),
    // What no button sends is still said, and nothing of it is trusted.
    commandWords('--tier', '--speed 9'), commandWords('queueAdd', { setup: { start: { kind: './capture' } } }), commandWords('setSpeed', { speed: '--speed' }),
  ];
  assert.deepEqual(words.slice(0, 5), ['Pause', 'Resume', 'Stop', 'End battle', 'Game speed x4.5']);
  assert.equal(commandWords('start', { kind: 'battle', tier: 9, when: 'now' }), 'Start Tier 9 now');
  assert.equal(commandWords('start', { kind: 'tournament', ticketGems: 50 }), 'Enter the tournament next, a ticket for up to 50 gems');
  assert.equal(commandWords('queueAdd', { setup, to: 0 }), 'Add Dissonant Tier 7, no Utility to the queue, as the next battle');
  held('a command', words.filter((each) => !each.startsWith('Command --tier')));
  assert.equal(commandWords('--tier', '--speed 9'), 'Command --tier');
  held('a command in the log', [`${commandWords('endBattle')}, from ${senderWords('phone', 'd3f2abcdef')}`, `${commandWords('pause')}, from ${senderWords('mac', undefined)}`, `${commandWords('pause')}, from ${senderWords('phone', undefined)}`]);
  assert.equal(`${commandWords('endBattle', { x: 1 })}, from ${senderWords('phone', 'd3f2')}`, 'End battle, from the phone d3f2');
});

test('what a run\'s status is news of is said in sentences', () => {
  const quiet: RemoteStatus = { ...status, state: 'starting', tier: null, wave: null };
  const news = [
    ...statusNews(null, quiet), ...statusNews(quiet, status), ...statusNews(status, { ...status, state: 'paused' }), ...statusNews(status, { ...status, state: 'stopping' }),
    ...statusNews(status, { ...status, recogniserFailing: true }), ...statusNews({ ...status, recogniserFailing: true }, status),
    ...statusNews(status, { ...status, quiet: 1 }), ...statusNews({ ...status, quiet: 1 }, { ...status, quiet: 2 }), ...statusNews({ ...status, quiet: 2 }, status),
  ].map((each) => each.text);
  assert.equal(news.length, 9);
  held('news of a run', news);
});

test('the queue answers, and says why it waits, in sentences', async () => {
  const waits: string[] = [], said: Said[] = [];
  let attached = false, refuse: string | null = null, tournament = false;
  const queue = new BattleQueue({
    ask: async (name) => (name === refuse ? { done: false, message: 'The preset costs more coins than there are.' } : { done: true, message: '' }),
    tell: () => {},
    attached: () => attached,
    status: () => (attached ? { ...status, tournament, workshopPreset: 'Farm' } : null),
    changed: () => {},
    waits: (why) => waits.push(why),
    settleMs: 0,
  });
  const entry = (id: string, more: object = {}): QueueEntry => ({ id, start: { kind: 'battle', tier: 9, ...more } });
  const answer = async (reply: Promise<Said>) => { said.push(await reply); };
  await answer(queue.go());
  await answer(queue.add(entry('a')));
  // (With no capture it waits in the words the phone's Queue goes by: `nothingRuns`.)
  assert.equal(queue.said()?.waiting, nothingRuns);
  await answer(queue.go());
  await answer(queue.add(entry('a')));
  await answer(queue.edit(entry('gone')));
  await answer(queue.move('gone', 0));
  for (let more = 0; more < 25; more += 1) await answer(queue.add(entry(`more${more}`)));
  for (let more = 0; more < 25; more += 1) await queue.remove(`more${more}`);
  // A capture has it, and goes: the queue waits, and Continue says why until it is taken up.
  attached = true;
  await answer(queue.go());
  queue.gone(true);
  attached = false;
  await answer(queue.go());
  // A preset the capture refuses, and a start it refuses.
  attached = true;
  await queue.edit(entry('a', { workshop: 'Dissonant' }));
  refuse = 'setWorkshopPreset';
  await answer(queue.go());
  await queue.edit(entry('a'));
  refuse = 'start';
  await answer(queue.go());
  refuse = null;
  // The capture has a battle of the queue behind a tournament's: it is not changed, nor taken out.
  await answer(queue.go());
  tournament = true;
  await answer(queue.edit(entry('a', { workshop: 'Dissonant' })));
  await answer(queue.remove('a'));
  tournament = false;
  // A tournament that was not entered, a start by hand of the current battle alone, a capture that could not start.
  await queue.remove('a');
  await queue.add({ id: 't', start: { kind: 'tournament' } });
  await queue.go();
  queue.begun('BATTLE');
  queue.startedByHand('inHand');
  queue.notStarted('The capture could not be started: no space left on device');
  const kept = new BattleQueue({ ask: async () => ({ done: true, message: '' }), tell: () => {}, attached: () => false, status: () => null, changed: () => {}, waits: () => {} });
  kept.restore({ entries: [entry('a')] });

  const replies = said.map((each) => each.message).filter((each) => each !== '');
  assert.ok(replies.some((each) => /^Not added: the queue holds/.test(each)) && replies.some((each) => /tournament battle is on/.test(each)), JSON.stringify(replies));
  held('a reply of the queue', replies);
  assert.deepEqual(waits.slice(0, 1), ['The capture ended']);
  assert.ok(waits.some((each) => /^Tier 9 was not asked for: its Workshop preset \w+ could not be set\. The preset costs more coins than there are\.$/.test(each)), JSON.stringify(waits));
  assert.ok(waits.includes('Tier 9 could not be asked for: the preset costs more coins than there are'), JSON.stringify(waits));
  assert.ok(waits.includes('The tournament was not entered') && waits.includes('The current battle was asked for alone'), JSON.stringify(waits));
  held('why the queue waits', [...waits, kept.said()!.waiting!]);
  // As the agent makes a log's line and an alert's body of one.
  assert.equal(`The queue is waiting: ${afterColon(waits[0])}`, 'The queue is waiting: the capture ended');
  assert.equal(sentences(waits[0], 'Press Continue to go on with it'), 'The capture ended. Press Continue to go on with it.');
  assert.equal(sentences(nothingRuns, 'Press Continue to go on with it'), 'No capture is running. Press Continue to go on with it.');
});

test('sentences are joined as they are shown: a capital first, no full stop after one alone', () => {
  assert.equal(sentence('the game is at x4.5'), 'The game is at x4.5');
  assert.equal(sentences('the game is at x4.5'), 'The game is at x4.5');
  assert.equal(sentences('The game closed.'), 'The game closed');
  assert.equal(sentences('Nothing was started: the card preset Farm could not be set', 'the menu did not open'), 'Nothing was started: the card preset Farm could not be set. The menu did not open.');
  assert.equal(sentences('The battle was not ended. Ask again.', null, ''), 'The battle was not ended. Ask again.');
  // After a colon a word that only began a sentence is small again; a name keeps its capital.
  assert.equal(afterColon('The game closed'), 'the game closed');
  assert.equal(afterColon('Tier 9 was not asked for'), 'Tier 9 was not asked for');
  assert.equal(afterColon('BATTLE was not found'), 'BATTLE was not found');
  assert.equal(afterColon('Auto-restart is off'), 'Auto-restart is off');
});
