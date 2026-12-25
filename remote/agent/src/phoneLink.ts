// The phone link: the agent signed in to the Firebase project, the database spoken to, the phones'
// commands taken and their alerts sent. It is a switch now (the Mac app's, or --login at the
// start): the agent runs without it, for the Mac app and the captures on this Mac alone.
//
// Turned on, the sign-in kept on this Mac is taken up again; with none (or when asked), a window of
// the browser asks for one (login.ts). An account not let in, a sign-in no longer good, or another
// Mac already at work for the account turns it off again, saying why; the agent goes on. Whether it
// was on is kept (agent.json), so the agent starts as it was left.

import { accountRoot, branch, type PhoneLinkState } from '@towercollect/protocol';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { deleteApp, initializeApp, type FirebaseApp } from 'firebase/app';
import { connectAuthEmulator, initializeAuth, onIdTokenChanged, type Auth, type User } from 'firebase/auth';
import { connectDatabaseEmulator, get, getDatabase, ref, type Database } from 'firebase/database';
import type { PhoneLinkSwitch } from './agent.ts';
import type { Log } from './log.ts';
import { askToSignIn, type WebConfig } from './login.ts';
import { afterColon, sentence } from './rules.ts';
import { persistence, type Keep } from './session.ts';
import { databaseStore, type Store } from './store.ts';

export const signInEmulator = 'http://127.0.0.1:9099';

const words = (problem: unknown) => (problem instanceof Error ? problem.message : String(problem));
const refused = (problem: unknown) => /permission.denied/i.test(words(problem));

export interface SignedIn { app: FirebaseApp; auth: Auth; user: User; db: Database }

export const named = (user: User) => user.email ?? user.uid;

/// The Firebase project's web app: from remote.json beside the agent's other files, or from the
/// phone app's own settings (remote/app/.env).
export function webConfig(support: string, repo: string, env: Record<string, string | undefined>, emulator: boolean): WebConfig | null {
  if (emulator) return { apiKey: 'emulator', projectId: 'towercollect-remote', databaseURL: 'http://127.0.0.1:9000?ns=towercollect-remote-default-rtdb' };
  const file = `${support}/remote.json`;
  let said: Partial<WebConfig> = {};
  try {
    said = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
  } catch {
    // A file that cannot be read says nothing.
  }
  const app = `${repo}/remote/app/.env`;
  const lines = new Map((existsSync(app) ? readFileSync(app, 'utf8') : '').split('\n').flatMap((line) => {
    const found = /^\s*(VITE_FIREBASE_\w+)\s*=\s*"?([^"]*?)"?\s*$/.exec(line);
    return found && found[2] !== '' ? [[found[1], found[2]] as const] : [];
  }));
  const apiKey = said.apiKey ?? lines.get('VITE_FIREBASE_API_KEY');
  const projectId = said.projectId ?? lines.get('VITE_FIREBASE_PROJECT_ID');
  const databaseURL = env.TOWER_REMOTE_DATABASE_URL ?? said.databaseURL ?? lines.get('VITE_FIREBASE_DATABASE_URL');
  if (!apiKey || !projectId || !databaseURL) return null;
  return { apiKey, projectId, databaseURL, authDomain: said.authDomain ?? lines.get('VITE_FIREBASE_AUTH_DOMAIN'), appId: said.appId ?? lines.get('VITE_FIREBASE_APP_ID') };
}

/// The sign-in kept on this Mac, taken up again, or null when there is none that is any good.
export async function restored(config: WebConfig, keep: Keep, emulator: boolean): Promise<SignedIn | null> {
  const app = initializeApp(config, `agent-${Date.now()}-${Math.random().toString(36).slice(2)}`);
  try {
    const auth = initializeAuth(app, { persistence: persistence(keep) });
    if (emulator) connectAuthEmulator(auth, signInEmulator, { disableWarnings: true });
    await auth.authStateReady();
    const user = auth.currentUser;
    if (!user) {
      await deleteApp(app);
      return null;
    }
    // (A database address Firebase cannot use throws here: the app is let go, and the caller told.)
    const db = getDatabase(app);
    if (emulator) connectDatabaseEmulator(db, '127.0.0.1', 9000);
    return { app, auth, user, db };
  } catch (problem) {
    await deleteApp(app).catch(() => {});
    throw problem;
  }
}

/// Why the account may not be used here, or null when it may. (A database not reached yet is no refusal.)
export async function notLetIn({ user, db }: SignedIn): Promise<string | null> {
  try {
    await get(ref(db, `${accountRoot(user.uid)}/${branch.agent}`));
    return null;
  } catch (problem) {
    if (!refused(problem)) return null;
    return `${named(user)} has not been let in to this TowerCollect` + (user.emailVerified ? '' : ' (its email address has not been shown to be its own either)')
      + '. Its owner lets an account in from the agent on their own Mac.';
  }
}

/// How the owner lets that account in: for the log and the terminal, which whoever types it reads. (The apps are
/// told that the owner can, and not the command: since 2026-12-24.)
export const inviteHint = (user: SignedIn['user']) => `Detail: the owner runs pnpm agent --invite ${user.email ?? 'your email'}`;

export interface LoginParts {
  log: Log;
  keep: Keep;
  emulator: boolean;
  /// No window is opened (its address is only said).
  noBrowser?: boolean;
  /// Where the window's address is said, when it does not open by itself.
  opened?: (address: string) => void;
  /// Aborted when the sign-in is no longer wanted.
  signal?: AbortSignal;
}

/// Signs in, in a window of the browser. The window is told how it went, and stays for another try
/// when the account has not been let in. Gives the account, or why there is none.
export async function login(config: WebConfig, parts: LoginParts): Promise<SignedIn | string> {
  const { log, keep, emulator } = parts;
  log.say('sign-in', 'Opening a window in the browser to sign in: it waits five minutes');
  let account: SignedIn | null = null;
  try {
    await askToSignIn(config, {
      emulator: emulator ? signInEmulator : undefined,
      ...(parts.noBrowser ? { open: () => {} } : {}),
      ...(parts.opened ? { opened: parts.opened } : {}),
      ...(parts.signal ? { signal: parts.signal } : {}),
      async accept(user) {
        // The sign-in kept before, put back when this one is not let in: a refused account signed
        // out wiped what was kept, and the next start found nobody signed in.
        const before = await keep.read().catch(() => null);
        const putBack = async () => {
          if (before === null) return;
          try {
            await keep.write(before);
          } catch (problem) {
            log.warn('sign-in', `The sign-in kept before could not be put back: ${words(problem)}`);
          }
        };
        try {
          await keep.write(JSON.stringify(user));
        } catch (problem) {
          log.warn('sign-in', sentence(words(problem)));
          return { status: 500, text: 'Signed in, but the Mac could not keep the sign-in. The agent\'s log says why.' };
        }
        const tried = await restored(config, keep, emulator);
        if (!tried) {
          await putBack();
          return { status: 500, text: 'The sign-in did not hold. Try again.' };
        }
        const why = await notLetIn(tried);
        if (why === null) {
          account = tried;
          return null;
        }
        log.warn('sign-in', why);
        log.say('sign-in', inviteHint(tried.user));
        await tried.auth.signOut();
        await deleteApp(tried.app);
        await putBack();
        return { status: 409, text: why };
      },
    });
  } catch (problem) {
    return `Not signed in: ${afterColon(words(problem))}`;
  }
  return account ?? 'Not signed in';
}

/// What the phone link does with the agent: give it the database, and take it away.
export interface LinkedAgent {
  useCloud(store: Store): Promise<void>;
  dropCloud(): Promise<void>;
  phoneLinkChanged(): void;
}

export interface PhoneLinkParts extends LoginParts {
  support: string;
  repo: string;
  env: Record<string, string | undefined>;
}

export class PhoneLink implements PhoneLinkSwitch {
  private current: { account: SignedIn; stop: () => void } | null = null;
  private standing: PhoneLinkState = { status: 'off' };
  private busy: Promise<string | null> = Promise.resolve(null);
  /// A sign-in window waiting: turning the link off takes it away (it was waited for, five minutes).
  private signingIn: AbortController | null = null;
  /// The agent it links; given once it is made.
  agent: LinkedAgent | null = null;

  constructor(private parts: PhoneLinkParts) {}

  private get file() { return `${this.parts.support}/agent.json`; }

  state(): PhoneLinkState { return this.standing; }

  /// Whether it was on when the agent was last left. With nothing kept: on when a sign-in is kept
  /// (as the agent always was, before it could run without one).
  async wasOn(): Promise<boolean> {
    try {
      const kept = JSON.parse(readFileSync(this.file, 'utf8')) as { phoneLink?: unknown };
      if (typeof kept.phoneLink === 'boolean') return kept.phoneLink;
    } catch {
      // Nothing kept.
    }
    return (await this.parts.keep.read()) !== null;
  }

  /// The link was turned on by `--login`: it is kept on, as the Mac app's switch keeps it.
  keepOn() { this.keepAsked(true); }

  private keepAsked(on: boolean) {
    try {
      writeFileSync(this.file, JSON.stringify({ phoneLink: on }) + '\n', { mode: 0o600 });
    } catch (problem) {
      this.parts.log.warn('agent', `Whether the phone link is on could not be kept: ${words(problem)}`);
    }
  }

  private say(state: PhoneLinkState) {
    this.standing = state;
    this.agent?.phoneLinkChanged();
  }

  /// The Mac app's switch: turned on, a sign-in is asked for in the browser when none is kept.
  set(on: boolean): Promise<string | null> {
    this.keepAsked(on);
    return on ? this.on({ askIfNone: true }) : this.off();
  }

  /// Turns it on. `login` asks for a sign-in even with one kept; `askIfNone` asks only with none
  /// kept (the agent's own start asks nobody: no window opens by itself). Gives why not, or null.
  on(how: { login?: boolean; askIfNone?: boolean } = {}): Promise<string | null> {
    const next = this.busy.then(() => this.turnOn(how));
    this.busy = next.catch(() => null);
    return next;
  }

  private async turnOn(how: { login?: boolean; askIfNone?: boolean }): Promise<string | null> {
    // (Whatever goes wrong is said: a throw left it "connecting" for good.)
    try {
      return await this.tryTurningOn(how);
    } catch (problem) {
      return this.failed(words(problem));
    } finally {
      this.signingIn = null;
    }
  }

  private async tryTurningOn({ login: freshly = false, askIfNone = false }: { login?: boolean; askIfNone?: boolean }): Promise<string | null> {
    if (this.current && !freshly) return null;
    if (this.current) await this.turnOff();
    const { log, keep, emulator, support, repo, env } = this.parts;
    this.say({ status: 'connecting' });
    const config = webConfig(support, repo, env, emulator);
    if (!config) return this.failed('The Firebase project\'s settings are not on the Mac: the phone link has yet to be set up', `Detail: copy remote/app/.env.example to remote/app/.env and fill it in, or put the settings in ${support}/remote.json`);
    if (emulator) log.say('agent', 'Using the Firebase emulators on the Mac: nothing goes to the cloud');
    let account: SignedIn | string | null = freshly ? null : await restored(config, keep, emulator);
    if (!account) {
      const kept = (await keep.read()) !== null;
      if (!freshly && !askIfNone) {
        return this.failed(kept ? 'The sign-in kept on the Mac is no longer good: turn the phone link on in the Mac app to sign in again'
          : 'Nobody is signed in on the Mac: turn the phone link on in the Mac app to sign in');
      }
      this.signingIn = new AbortController();
      account = await login(config, { ...this.parts, signal: this.signingIn.signal });
    }
    if (typeof account === 'string') return this.failed(account);
    const why = await notLetIn(account);
    if (why) {
      await deleteApp(account.app);
      return this.failed(why, inviteHint(account.user));
    }
    const signedIn = account;
    const store = databaseStore(signedIn.db, accountRoot(signedIn.user.uid), log, () => {
      if (this.current?.account === signedIn) void this.off(`${named(signedIn.user)} is no longer let in to this TowerCollect`);
    });
    const stop = onIdTokenChanged(signedIn.auth, (user) => {
      if (user || this.current?.account !== signedIn) return;
      void this.off('The sign-in is no longer good (signed out elsewhere, or its password changed): sign in again');
    });
    this.current = { account: signedIn, stop };
    log.event('sign-in', `Signed in as ${named(signedIn.user)}: the phone link is on`);
    this.say({ status: 'on', account: named(signedIn.user) });
    await this.agent?.useCloud(store);
    return null;
  }

  /// `detail` is for the log alone: what whoever set the agent up types, or where its files go.
  private failed(why: string, detail?: string): string {
    this.parts.log.warn('sign-in', `The phone link is off: ${afterColon(why)}`);
    if (detail) this.parts.log.say('sign-in', detail);
    this.say({ status: 'failed', why });
    return why;
  }

  /// Turns it off: `why` it was turned off by itself (then it shows as failed, with why).
  off(why?: string): Promise<string | null> {
    // A sign-in still waited for is not waited for any more.
    this.signingIn?.abort();
    const next = this.busy.then(async () => {
      await this.turnOff();
      if (why) this.failed(why);
      else {
        this.parts.log.event('sign-in', 'The phone link is off: the phones are told nothing, and their commands are not taken');
        this.say({ status: 'off' });
      }
      return null;
    });
    this.busy = next.catch(() => null);
    return next;
  }

  private async turnOff() {
    const current = this.current;
    this.current = null;
    await this.agent?.dropCloud();
    if (!current) return;
    current.stop();
    await deleteApp(current.account.app).catch(() => {});
  }

  /// The agent is leaving: the database is told this Mac has gone. Whether it was on is kept as it was.
  async close() {
    await Promise.race([this.turnOff(), new Promise((done) => setTimeout(done, 2000))]);
  }
}
