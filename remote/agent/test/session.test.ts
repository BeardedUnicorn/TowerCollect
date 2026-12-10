import { mkdtempSync, readFileSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { deleteApp, initializeApp } from 'firebase/app';
import { connectAuthEmulator, createUserWithEmailAndPassword, initializeAuth, inMemoryPersistence } from 'firebase/auth';
import { askToSignIn, type WebConfig } from '../src/login.ts';
import { fileKeep, persistence, slimmed } from '../src/session.ts';

const config: WebConfig = { apiKey: 'emulator', authDomain: 'towercollect-remote.firebaseapp.com', databaseURL: 'http://127.0.0.1:9000', projectId: 'towercollect-remote' };
const user = { uid: 'u1', email: 'me@example.com', emailVerified: true, isAnonymous: false, providerData: [{ big: 'x' }], stsTokenManager: { refreshToken: 'r', accessToken: 'secret', expirationTime: 5 }, apiKey: 'emulator', appName: '[DEFAULT]' };
const emulator = 'http://127.0.0.1:9099';
const there = await fetch(emulator).then(() => true, () => false);
const aFile = () => `${mkdtempSync(`${tmpdir()}/tc-session-`)}/session.json`;

test('what is kept of a sign-in is what signs in again, and no more', () => {
  assert.deepEqual(slimmed(user), { uid: 'u1', email: 'me@example.com', emailVerified: true, isAnonymous: false, providerData: [], stsTokenManager: { refreshToken: 'r' }, apiKey: 'emulator', appName: '[DEFAULT]' });
  for (const other of [null, {}, 'x', { uid: 'u' }, { ...user, stsTokenManager: {} }, { ...user, uid: 5 }]) assert.equal(slimmed(other), null);
});

test('a sign-in kept in a file is its owner\'s alone', async () => {
  const file = aFile();
  const keep = fileKeep(file);
  assert.equal(await keep.read(), null);
  await keep.write('{}');
  assert.equal(statSync(file).mode & 0o777, 0o600);
  await keep.clear();
  assert.equal(await keep.read(), null);
});

test('a sign-in kept is signed in again', { skip: there ? false : 'the sign-in emulator is not running' }, async () => {
  const first = initializeApp(config, 'page');
  const page = initializeAuth(first, { persistence: inMemoryPersistence });
  connectAuthEmulator(page, emulator, { disableWarnings: true });
  const made = await createUserWithEmailAndPassword(page, `kept${Date.now()}@example.com`, 'a-password');
  const file = aFile();
  await fileKeep(file).write(JSON.stringify(slimmed(made.user.toJSON())));
  await deleteApp(first);

  const app = initializeApp(config);
  const auth = initializeAuth(app, { persistence: persistence(fileKeep(file)) });
  connectAuthEmulator(auth, emulator, { disableWarnings: true });
  await auth.authStateReady();
  assert.equal(auth.currentUser?.uid, made.user.uid);
  assert.ok((await auth.currentUser!.getIdToken()).length > 100);
  // No token that opens anything by itself is in the file.
  assert.doesNotMatch(readFileSync(file, 'utf8'), /accessToken/);
  await auth.signOut();
  assert.equal(await fileKeep(file).read(), null);
  await deleteApp(app);
});

// MARK: - The window

async function opened(withinMs?: number) {
  let address = '';
  const asked = askToSignIn(config, { open: (at) => { address = at; }, withinMs });
  asked.catch(() => {});
  while (address === '') await new Promise((done) => setTimeout(done, 5));
  const { origin, searchParams } = new URL(address);
  const code = searchParams.get('code')!;
  const hand = (said: object, headers: Record<string, string> = {}) => fetch(`${origin}/done`, { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: origin, ...headers }, body: JSON.stringify(said) });
  return { address, origin, code, asked, hand };
}

test('the window is this Mac\'s, is given to whom has its code, and hands the sign-in back', async () => {
  const { address, origin, code, asked, hand } = await opened();
  assert.match(origin, /^http:\/\/localhost:\d+$/);
  const page = await fetch(address);
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-security-policy') ?? '', /default-src 'none'/);
  const html = await page.text();
  assert.match(html, /"projectId":"towercollect-remote"/);
  assert.doesNotMatch(html, /\{\{/);
  assert.equal((await hand({ code, user })).status, 200);
  assert.equal((await asked).uid, 'u1');
  await assert.rejects(fetch(address), 'it is gone once it has served');
});

test('a sign-in the agent does not take leaves the window open for another', async () => {
  let address = '';
  let invited = false;
  const asked = askToSignIn(config, { open: (at) => { address = at; }, accept: async (who) => (invited ? null : { status: 409, text: `${who.uid} is not let in` }) });
  while (address === '') await new Promise((done) => setTimeout(done, 5));
  const { origin, searchParams } = new URL(address);
  const hand = () => fetch(`${origin}/done`, { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: origin }, body: JSON.stringify({ code: searchParams.get('code'), user }) });
  const first = await hand();
  assert.deepEqual([first.status, await first.text()], [409, 'u1 is not let in']);
  assert.equal((await fetch(address)).status, 200);
  invited = true;
  assert.equal((await hand()).status, 200);
  assert.equal((await asked).uid, 'u1');
});

test('the window has its own faces, and asks nobody else for them', async () => {
  const { address, origin, code, asked, hand } = await opened();
  for (const face of ['oxanium', 'geist', 'geist-mono', 'roboto']) {
    const answer = await fetch(`${origin}/${face}.woff2`);
    assert.deepEqual([answer.status, answer.headers.get('content-type')], [200, 'font/woff2']);
    assert.equal(Buffer.from(await answer.arrayBuffer()).subarray(0, 4).toString(), 'wOF2');
  }
  const policy = (await fetch(address)).headers.get('content-security-policy') ?? '';
  assert.match(policy, /font-src 'self'/);
  assert.doesNotMatch(policy, /fonts\.g/);
  await hand({ code, user });
  await asked;
});

test('a sign-in from anywhere else is not taken', async () => {
  const { origin, code, asked, hand } = await opened(400);
  assert.equal((await fetch(origin)).status, 404);
  assert.equal((await fetch(`${origin}/?code=guess`)).status, 404);
  assert.equal((await hand({ code: 'guess', user })).status, 403);
  assert.equal((await hand({ code, user }, { Origin: 'https://elsewhere.example' })).status, 403);
  assert.equal((await hand({ code, user: { uid: 'u1' } })).status, 400);
  // And nobody is waited for for ever.
  await assert.rejects(asked, /nobody signed in/);
});
