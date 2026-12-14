// The database's rules (remote/firebase/database.rules.json), held to what they are for: each
// account to its own data, and only an account that is let in. They need the database's emulator
// (firebase emulators:start --only auth,database, in remote/firebase); without it they are passed over.

import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { deleteApp, initializeApp, type FirebaseApp } from 'firebase/app';
import { outboxLimits } from '@towercollect/protocol';
import { connectDatabaseEmulator, get, getDatabase, goOffline, push, ref, remove, serverTimestamp, set, update, type Database } from 'firebase/database';

const at = 'http://127.0.0.1:9000';
const space = 'rules-test';
const there = await fetch(`${at}/.settings/rules.json?ns=${space}`, { headers: { Authorization: 'Bearer owner' } }).then((answer) => answer.ok, () => false);
const needed = { skip: there ? false : 'the database emulator is not running' };

const admin = (path: string, value: unknown) => fetch(`${at}/${path}.json?ns=${space}`, { method: 'PUT', headers: { Authorization: 'Bearer owner' }, body: JSON.stringify(value) });
const apps: FirebaseApp[] = [];
/// The database as an account has it.
function as(uid: string | null, email?: string, verified = true): Database {
  const app = initializeApp({ projectId: 'towercollect-remote', apiKey: 'x', databaseURL: `${at}?ns=${space}` }, `rules${apps.length}`);
  apps.push(app);
  const db = getDatabase(app);
  connectDatabaseEmulator(db, '127.0.0.1', 9000, uid === null ? {} : { mockUserToken: { sub: uid, user_id: uid, email, email_verified: verified } as never });
  return db;
}
const may = async (doing: PromiseLike<unknown>) => { await doing; };
const mayNot = (doing: PromiseLike<unknown>) => assert.rejects(Promise.resolve(doing), /permission.denied/i);
const command = (more: object = {}) => ({ type: 'pause', state: 'pending', createdAt: serverTimestamp(), askedAt: Date.now(), device: 'd', ...more });

before(async () => {
  if (!there) return;
  const rules = readFileSync(new URL('../../firebase/database.rules.json', import.meta.url), 'utf8');
  const put = await fetch(`${at}/.settings/rules.json?ns=${space}`, { method: 'PUT', headers: { Authorization: 'Bearer owner' }, body: rules });
  assert.equal(put.status, 200, await put.text());
  await admin('', { owner: 'boss', invites: { 'friend,of,mine@example,com': true }, users: { boss: { agent: { online: true } }, friend: { agent: { online: true } } } });
});
after(async () => { for (const app of apps) { goOffline(getDatabase(app)); await deleteApp(app); } });

const boss = () => as('boss', 'boss@example.com');
const friend = () => as('friend', 'Friend.Of.Mine@Example.com');

test('an account reads and writes its own data, and nobody else\'s', needed, async () => {
  for (const [db, mine, theirs] of [[boss(), 'boss', 'friend'], [friend(), 'friend', 'boss']] as const) {
    await may(get(ref(db, `users/${mine}/agent`)));
    await may(set(ref(db, `users/${mine}/status`), { state: 'capturing' }));
    await mayNot(get(ref(db, `users/${theirs}/agent`)));
    await mayNot(set(ref(db, `users/${theirs}/status`), { state: 'x' }));
    await mayNot(push(ref(db, `users/${theirs}/commands`), command()));
    await mayNot(get(ref(db, 'users')));
  }
});

test('somebody not let in has nothing, not even a place of their own', needed, async () => {
  for (const db of [as(null), as('stranger', 'stranger@example.com'), as('friend', 'friend.of.mine@example.com', false), as('noemail')]) {
    const uid = 'friend';
    await mayNot(get(ref(db, `users/${uid}/agent`)));
    await mayNot(set(ref(db, 'users/stranger/status'), { state: 'x' }));
    await mayNot(set(ref(db, 'users/noemail/status'), { state: 'x' }));
  }
});

test('only the owner lets people in and shuts them out', needed, async () => {
  const guest = as('guest', 'guest@example.com');
  await mayNot(get(ref(guest, 'users/guest/agent')));
  await mayNot(set(ref(friend(), 'invites/guest@example,com'), true));
  await mayNot(set(ref(guest, 'invites/guest@example,com'), true));
  await mayNot(get(ref(friend(), 'invites')));
  await mayNot(set(ref(friend(), 'owner'), 'friend'));
  await mayNot(set(ref(boss(), 'owner'), 'guest'));
  await mayNot(set(ref(boss(), 'invites/guest@example,com'), 'yes'));
  await may(set(ref(boss(), 'invites/guest@example,com'), true));
  await may(get(ref(boss(), 'invites')));
  await may(set(ref(guest, 'users/guest/status'), { state: 'x' }));
  await may(remove(ref(boss(), 'invites/guest@example,com')));
  await mayNot(set(ref(guest, 'users/guest/status'), { state: 'y' }));
});

test('a command is sent once: as it is tapped, and never again', needed, async () => {
  const db = boss();
  const id = push(ref(db, 'users/boss/commands')).key;
  const mine = ref(db, `users/boss/commands/${id}`);
  await mayNot(set(mine, command({ state: 'done' })));
  await mayNot(set(mine, command({ createdAt: Date.now() - 1000 })));
  await mayNot(set(mine, { type: 'pause', state: 'pending' }));
  // A command says when it was tapped, or it is not taken.
  await mayNot(set(mine, { type: 'pause', state: 'pending', createdAt: serverTimestamp(), device: 'd' }));
  await mayNot(set(mine, command({ askedAt: 'now' })));
  await may(set(mine, command({ askedAt: Date.now() })));
  // The agent says how it goes.
  await may(update(mine, { state: 'accepted', updatedAt: serverTimestamp() }));
  await may(update(mine, { state: 'done', message: 'ok', updatedAt: serverTimestamp() }));
  // It is not to be done again, nor made another.
  await mayNot(update(mine, { state: 'pending' }));
  await mayNot(update(mine, { type: 'endBattle' }));
  await mayNot(update(mine, { createdAt: serverTimestamp() }));
  await may(remove(mine));
});

test('a note for the alerts is of its own shape and no longer than it need be', needed, async () => {
  const db = boss();
  const note = (more: object = {}) => ({ at: serverTimestamp(), priority: 'high', title: 'A battle ended', body: 'at wave 95', widget: '{}', ...more });
  await may(push(ref(db, 'users/boss/outbox'), note()));
  await may(push(ref(db, 'users/boss/outbox'), { at: serverTimestamp(), priority: 'normal', widget: '{}' }));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ at: 5 })));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ priority: 'urgent' })));
  // The longest of each goes; one character more does not.
  await may(push(ref(db, 'users/boss/outbox'), note({ title: 'x'.repeat(outboxLimits.title), body: 'x'.repeat(outboxLimits.body), widget: 'x'.repeat(outboxLimits.widget) })));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ title: 'x'.repeat(outboxLimits.title + 1) })));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ body: 'x'.repeat(outboxLimits.body + 1) })));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ widget: 'x'.repeat(outboxLimits.widget + 1) })));
  await mayNot(push(ref(db, 'users/boss/outbox'), note({ tokens: ['another'] })));
});

test('a note at its longest still fits in a push message, and the rules say the lengths the agent keeps to', () => {
  const rules = JSON.parse(readFileSync(new URL('../../firebase/database.rules.json', import.meta.url), 'utf8'));
  const outbox = rules.rules.users.$uid.outbox.$id;
  for (const field of ['title', 'body', 'widget'] as const) {
    assert.match(outbox[field]['.validate'], new RegExp(`length <= ${outboxLimits[field]}\\b`), field);
  }
  // FCM takes 4096 bytes of data at most, keys and values together (deliver.js sends these three).
  const longest = { widget: 'x'.repeat(outboxLimits.widget), title: 'x'.repeat(outboxLimits.title), body: 'x'.repeat(outboxLimits.body) };
  const bytes = Object.entries(longest).reduce((sum, [key, value]) => sum + Buffer.byteLength(key) + Buffer.byteLength(value), 0);
  assert.ok(bytes <= 4096, `${bytes} bytes`);
});

test('the phone asks for its last commands by when they were made, and the database has them so', () => {
  const rules = JSON.parse(readFileSync(new URL('../../firebase/database.rules.json', import.meta.url), 'utf8'));
  assert.deepEqual(rules.rules.users.$uid.commands['.indexOn'], ['createdAt']);
});

test('nothing is kept that the app and the agent do not know of', needed, async () => {
  const db = boss();
  await mayNot(set(ref(db, 'users/boss/photos'), { a: 1 }));
  for (const part of ['agent', 'status', 'dash', 'events', 'history', 'catalog', 'devices', 'widget', 'views']) await may(set(ref(db, `users/boss/${part}`), { a: 1 }));
});
