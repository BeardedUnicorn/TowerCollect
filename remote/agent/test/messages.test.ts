// The capture tool's own lines to the agent, a line of each kind, as Swift writes them
// (remote/protocol/fixtures/remote-messages.ndjson; ProtocolTests.swift writes the file and holds
// it to what the tool sends). Here they are held to the shapes the agent reads them as: a field
// the tool adds and protocol.ts does not have fails here.

import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { remoteEventFields, remoteProtocolVersion, remoteStatusFields, socketHelloFields } from '@towercollect/protocol';

const lines = readFileSync(new URL('../../protocol/fixtures/remote-messages.ndjson', import.meta.url), 'utf8').split('\n').filter((line) => line.trim() !== '');
const messages = lines.map((line) => JSON.parse(line) as Record<string, unknown>);
const of = (type: string) => messages.filter((message) => message.type === type);
const unknown = (said: object, known: readonly string[]) => Object.keys(said).filter((key) => !known.includes(key));

test('the tool says a line of every kind the agent reads, and no other', () => {
  assert.deepEqual([...new Set(messages.map((message) => message.type))].sort(), ['beat', 'catalog', 'event', 'remoteHello', 'remoteStatus', 'reply']);
});

test('its hello and its status have only the fields the agent knows them by', () => {
  const [hello] = of('remoteHello');
  assert.deepEqual(unknown(hello, socketHelloFields), []);
  assert.equal(hello.v, remoteProtocolVersion);
  assert.equal(hello.mode, 'capture');
  assert.equal(hello.version, '0.2.7');
  assert.equal(hello.commit, 'a5ced3c');
  const status = of('remoteStatus')[0].status as Record<string, unknown>;
  assert.deepEqual(unknown(status, remoteStatusFields), []);
  assert.equal(status.state, 'capturing');
  assert.equal(typeof status.driving, 'boolean');
  assert.equal(typeof status.wave, 'number');
});

test('its events have only the fields the agent knows, and a start again says why', () => {
  const events = of('event').map((message) => message.event as Record<string, unknown>);
  assert.equal(events.length, 5);
  for (const event of events) {
    assert.deepEqual(unknown(event, remoteEventFields), []);
    assert.equal(typeof event.at, 'number');
    assert.equal(typeof event.title, 'string');
  }
  assert.equal(events.find((event) => event.kind === 'relaunched')?.reason, 'recognition');
  assert.equal(events.find((event) => event.kind === 'slept')?.seconds, 3960);
  assert.match(String(events.find((event) => event.kind === 'startCheck')?.title), /^Before the run: the game is on build 1326/);
});

test('a reply says which command it is of, and a heartbeat how old the capture thread is', () => {
  assert.deepEqual(of('reply')[0], { type: 'reply', id: 'c1', state: 'done', message: 'the game is at x5.0' });
  assert.deepEqual(of('beat')[0], { type: 'beat', loopAge: 0.4 });
  const catalog = of('catalog')[0];
  assert.deepEqual(catalog.cardPresets, ['Farm', 'Push']);
  // The Workshop's presets (since 2026-12-17): the catalog's, and the run's in use and waiting.
  assert.deepEqual(catalog.workshopPresets, ['Farm', 'Dissonant']);
  assert.equal(catalog.workshopPreset, 'Farm');
  const status = of('remoteStatus')[0].status as Record<string, unknown>;
  assert.equal(status.workshopPreset, 'Farm');
  assert.equal(status.workshopPresetNext, 'Dissonant');
  const events = of('event').map((message) => message.event as Record<string, unknown>);
  assert.equal(events.find((event) => event.kind === 'workshopPreset')?.title, 'The Workshop preset was changed to Dissonant');
});
