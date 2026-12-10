import assert from 'node:assert/strict';
import { test } from 'node:test';
import { deliver } from '../deliver.js';

const now = 1_000_000_000;
function an(devices, answer = () => ({})) {
  const did = { sent: [], forgotten: [], taken: [], warned: [] };
  const io = {
    devices: async () => devices,
    send: async (message) => { did.sent.push(message); return { responses: message.tokens.map(answer) }; },
    forget: async (uid, device) => { did.forgotten.push(`${uid}/${device}`); },
    takeAway: async (uid, id) => { did.taken.push(`${uid}/${id}`); },
    warn: (text) => { did.warned.push(text); },
  };
  return { did, io };
}
const note = (more = {}) => ({ at: now - 500, priority: 'high', widget: '{"run":null}', title: 'A battle ended', body: 'at wave 95', ...more });
const two = { a: { token: 'A', online: true }, b: { token: 'B' }, c: { online: true }, d: null };

test('an alert goes to every phone of the account that has signed up, and the note is taken away', async () => {
  const { did, io } = an(two);
  await deliver('u', 'n', note(), io, now);
  assert.deepEqual(did.sent, [{ tokens: ['A', 'B'], data: { widget: '{"run":null}', title: 'A battle ended', body: 'at wave 95' }, android: { priority: 'high' } }]);
  assert.deepEqual(did.taken, ['u/n']);
});

test('the widgets\' figures go without a title, and never wake the phone', async () => {
  const { did, io } = an(two);
  await deliver('u', 'n', note({ title: undefined, body: undefined, priority: 'normal' }), io, now);
  assert.deepEqual(did.sent[0].data, { widget: '{"run":null}' });
  assert.equal(did.sent[0].android.priority, 'normal');
});

test('only a token the phone has let go of is forgotten', async () => {
  const codes = { A: 'messaging/registration-token-not-registered', B: 'messaging/invalid-argument' };
  const { did, io } = an(two, (token) => ({ error: { code: codes[token] } }));
  await deliver('u', 'n', note(), io, now);
  assert.deepEqual(did.forgotten, ['u/a']);
  assert.deepEqual(did.warned, ['a phone was not sent a message: messaging/invalid-argument']);
  assert.deepEqual(did.taken, ['u/n']);
});

test('an old alert, a note that is none, and an account with no phone send nothing', async () => {
  for (const [each, devices] of [[note({ at: now - 301_000 }), two], [note({ at: undefined }), two], [note({ widget: 5 }), two], [null, two], [note(), null], [note(), { c: { online: true } }]]) {
    const { did, io } = an(devices);
    await deliver('u', 'n', each, io, now);
    assert.equal(did.sent.length, 0);
    assert.deepEqual(did.taken, ['u/n']);
  }
});

test('a note that cannot be sent is left for the agent to find', async () => {
  const { did, io } = an(two);
  io.send = async () => { throw new Error('FCM is away'); };
  await assert.rejects(deliver('u', 'n', note(), io, now));
  assert.deepEqual(did.taken, []);
});
