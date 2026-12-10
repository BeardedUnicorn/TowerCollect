// The agent's sign-in, kept from one start to the next: in the Mac's Keychain, so that it is in
// no file. What is kept is what Firebase needs to be signed in again, and no more: the account,
// and the token a fresh one is had with.

import { execFile, spawn } from 'node:child_process';
import { chmodSync, existsSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import type { Persistence } from 'firebase/auth';

export interface Keep {
  read(): Promise<string | null>;
  write(text: string): Promise<void>;
  clear(): Promise<void>;
}

const service = 'TowerCollect agent';
const account = 'sign-in';

/// The Keychain, by macOS's own `security`. The secret goes to it on its standard input: on the
/// command line anybody could read it. It is kept in base64, which it gives back as it was.
export const keychain: Keep = {
  read: () => new Promise((done) => {
    execFile('/usr/bin/security', ['find-generic-password', '-s', service, '-a', account, '-w'], (error, stdout) => {
      done(error ? null : Buffer.from(stdout.trim(), 'base64').toString('utf8'));
    });
  }),
  write: (text) => new Promise((done, fail) => {
    const line = `add-generic-password -U -s "${service}" -a "${account}" -w ${Buffer.from(text).toString('base64')}\n`;
    // (`security -i` reads no more than 4096 characters to a line.)
    if (line.length > 4000) return fail(new Error('the sign-in is too long for the Keychain'));
    const child = spawn('/usr/bin/security', ['-i'], { stdio: ['pipe', 'ignore', 'pipe'] });
    let said = '';
    child.stderr.setEncoding('utf8').on('data', (chunk: string) => { said += chunk; });
    child.once('error', fail);
    child.once('close', (code) => (code === 0 && said.trim() === '' ? done() : fail(new Error(`the Keychain did not take the sign-in: ${said.trim() || `status ${code}`}`))));
    child.stdin.end(line);
  }),
  clear: () => new Promise((done) => {
    execFile('/usr/bin/security', ['delete-generic-password', '-s', service, '-a', account], () => done());
  }),
};

/// A file only its owner may read: for trying the agent out without touching the Keychain.
export function fileKeep(path: string): Keep {
  return {
    async read() { return existsSync(path) ? readFileSync(path, 'utf8') : null; },
    async write(text) { writeFileSync(path, text, { mode: 0o600 }); chmodSync(path, 0o600); },
    async clear() { if (existsSync(path)) unlinkSync(path); },
  };
}

/// A signed-in account as Firebase's own `user.toJSON()` gives it, as far as it is kept.
export interface SavedUser {
  uid: string;
  email?: string;
  emailVerified?: boolean;
  isAnonymous: boolean;
  providerData: unknown[];
  stsTokenManager: { refreshToken: string };
  createdAt?: string;
  lastLoginAt?: string;
  apiKey: string;
  appName: string;
}

/// What of a user is kept, or null for something that is not one.
export function slimmed(value: unknown): SavedUser | null {
  const user = value as Partial<SavedUser> | null;
  const refreshToken = user?.stsTokenManager?.refreshToken;
  if (typeof user?.uid !== 'string' || typeof refreshToken !== 'string' || refreshToken === '') return null;
  return {
    uid: user.uid,
    ...(typeof user.email === 'string' ? { email: user.email } : {}),
    emailVerified: user.emailVerified === true,
    isAnonymous: false,
    providerData: [],
    stsTokenManager: { refreshToken },
    ...(typeof user.createdAt === 'string' ? { createdAt: user.createdAt } : {}),
    ...(typeof user.lastLoginAt === 'string' ? { lastLoginAt: user.lastLoginAt } : {}),
    apiKey: String(user.apiKey ?? ''),
    appName: '[DEFAULT]',
  };
}

/// Firebase's own keeping of a sign-in, done by `keep`. (Firebase in Node keeps none by itself.
/// This is the shape its kinds of persistence have inside, as the one for React Native is made:
/// test/session.test.ts says when a new version has another.)
export function persistence(keep: Keep): Persistence {
  let kept: string | null = null;
  class Saved {
    static type = 'LOCAL' as const;
    type = 'LOCAL' as const;
    _shouldAllowMigration = true;
    async _isAvailable() { return true; }
    async _get(key: string) {
      if (!key.startsWith('firebase:authUser:')) return null;
      kept = await keep.read();
      try {
        return kept === null ? null : slimmed(JSON.parse(kept));
      } catch {
        return null;
      }
    }
    async _set(key: string, value: unknown) {
      const user = key.startsWith('firebase:authUser:') ? slimmed(value) : null;
      if (!user) return;
      // (It is told at every fresh token, an hour apart: what is kept is seldom any different.)
      const text = JSON.stringify(user);
      if (text === kept) return;
      kept = text;
      await keep.write(text);
    }
    async _remove(key: string) {
      if (!key.startsWith('firebase:authUser:')) return;
      kept = null;
      await keep.clear();
    }
    _addListener() {}
    _removeListener() {}
  }
  return Saved as unknown as Persistence;
}
