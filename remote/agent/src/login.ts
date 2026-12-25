// pnpm agent --login: a window in the browser to sign in with, Google or an email and password.
//
// The agent serves the one page itself (login.html), to this Mac alone, for as long as it takes:
// the page signs in to Firebase and hands the sign-in back. A code the agent made up is in the
// page's address, and has to come back with it: no other page may hand it one.

import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer, type IncomingMessage, type ServerResponse } from 'node:http';
import { createRequire } from 'node:module';
import type { AddressInfo } from 'node:net';
import { slimmed, type SavedUser } from './session.ts';

/// The Firebase project's web app, as the phone's app has it. None of it is a secret.
export interface WebConfig {
  apiKey: string;
  authDomain?: string;
  databaseURL: string;
  projectId: string;
  appId?: string;
}

/// Why the agent did not take a sign-in: 409 is an account that has not been let in.
export interface Refusal { status: 409 | 500; text: string }

export interface LoginOptions {
  /// Takes the sign-in handed over, or says why not: the page stays, for another try.
  accept?: (user: SavedUser) => Promise<Refusal | null>;
  /// The address of the sign-in emulator, when that is what is signed in to.
  emulator?: string;
  withinMs?: number;
  open?: (address: string) => void;
  /// Told where the page is, for somebody whose browser did not open.
  opened?: (address: string) => void;
  /// Aborted when the sign-in is no longer wanted (the phone link turned off meanwhile): the page goes.
  signal?: AbortSignal;
}

const version = (createRequire(import.meta.url)('firebase/package.json') as { version: string }).version;

/// The page's faces: the phone app's own, and Roboto, which Google has its button in. One that is
/// not installed is done without.
const faces: Record<string, string> = {
  '/oxanium.woff2': '@fontsource-variable/oxanium/files/oxanium-latin-wght-normal.woff2',
  '/geist.woff2': '@fontsource-variable/geist/files/geist-latin-wght-normal.woff2',
  '/geist-mono.woff2': '@fontsource-variable/geist-mono/files/geist-mono-latin-wght-normal.woff2',
  '/roboto.woff2': '@fontsource/roboto/files/roboto-latin-500-normal.woff2',
};

function face(path: string): Buffer | null {
  try {
    return faces[path] ? readFileSync(createRequire(import.meta.url).resolve(faces[path])) : null;
  } catch {
    return null;
  }
}

function page(config: WebConfig, code: string, nonce: string, forMs: number, emulator?: string): string {
  // (A "<" in the settings could end the script they are in.)
  const settings = JSON.stringify({ firebase: config, emulator: emulator ?? null, code, forMs }).replace(/</g, '\\u003c');
  return readFileSync(new URL('./login.html', import.meta.url), 'utf8')
    .replaceAll('{{nonce}}', nonce).replaceAll('{{version}}', version).replace('{{config}}', () => settings);
}

function policy(config: WebConfig, nonce: string, emulator?: string): string {
  const ours = config.authDomain ? ` https://${config.authDomain}` : '';
  const test = emulator ? ` ${emulator}` : '';
  return [
    "default-src 'none'", "base-uri 'none'", "form-action 'none'", "frame-ancestors 'none'",
    `script-src 'nonce-${nonce}' https://www.gstatic.com https://apis.google.com${test}`,
    `style-src 'nonce-${nonce}'`,
    `connect-src 'self' https://identitytoolkit.googleapis.com https://securetoken.googleapis.com https://www.gstatic.com${test}`,
    `frame-src https://apis.google.com${ours}${test}`,
    'img-src data:',
    "font-src 'self'",
  ].join('; ');
}

function body(request: IncomingMessage, most: number): Promise<string> {
  return new Promise((done, fail) => {
    let text = '';
    request.setEncoding('utf8');
    request.on('data', (chunk: string) => {
      text += chunk;
      if (text.length > most) { fail(new Error('too long')); request.destroy(); }
    });
    request.on('end', () => done(text));
    request.on('error', fail);
  });
}

/// Opens the page and waits for somebody to sign in on it. Rejects when nobody has in time.
export function askToSignIn(config: WebConfig, options: LoginOptions = {}): Promise<SavedUser> {
  const { emulator, withinMs = 5 * 60_000, accept = async () => null, open = (address) => { spawn('open', [address], { stdio: 'ignore' }).on('error', () => {}); } } = options;
  const code = randomBytes(24).toString('base64url');
  const until = Date.now() + withinMs;
  return new Promise((done, fail) => {
    let origin = '';
    const answer = (response: ServerResponse, status: number, text: string | Buffer, more: Record<string, string> = {}) => {
      response.writeHead(status, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer', 'X-Content-Type-Options': 'nosniff', ...more });
      response.end(text);
    };
    const serve = async (request: IncomingMessage, response: ServerResponse) => {
      // Only this Mac's own browser, at the address it was given (not a name somebody else has
      // pointed at this Mac).
      if (`http://${request.headers.host}` !== origin) return answer(response, 403, 'no');
      const url = new URL(request.url ?? '/', origin);
      if (request.method === 'GET' && url.pathname === '/' && url.searchParams.get('code') === code) {
        const nonce = randomBytes(16).toString('base64');
        return answer(response, 200, page(config, code, nonce, Math.max(0, until - Date.now()), emulator), { 'Content-Type': 'text/html; charset=utf-8', 'Content-Security-Policy': policy(config, nonce, emulator) });
      }
      const font = request.method === 'GET' ? face(url.pathname) : null;
      if (font) return answer(response, 200, font, { 'Content-Type': 'font/woff2' });
      if (request.method === 'POST' && url.pathname === '/done') {
        if (request.headers.origin !== origin) return answer(response, 403, 'no');
        let said: { code?: unknown; user?: unknown };
        try {
          said = (JSON.parse(await body(request, 64_000)) ?? {}) as typeof said;
        } catch {
          return answer(response, 400, 'That was not a sign-in.');
        }
        if (said.code !== code) return answer(response, 403, 'This page is an old one. Ask to sign in again, and use the window that opens then.');
        const user = slimmed(said.user);
        if (!user) return answer(response, 400, 'That was not a sign-in.');
        // It is signed in when the agent is, and not before: that is what the page says.
        const refusal = await accept(user);
        if (refusal) return answer(response, refusal.status, refusal.text);
        answer(response, 200, 'ok');
        return finish(() => done(user));
      }
      answer(response, 404, 'There is nothing here.');
    };
    const server = createServer((request, response) => {
      serve(request, response).catch(() => { if (!response.headersSent) answer(response, 500, 'Something went wrong.'); });
    });
    const timer = setTimeout(() => finish(() => fail(new Error(`Nobody signed in within ${Math.round(withinMs / 60_000)} minutes`))), withinMs);
    const finish = (then: () => void) => {
      clearTimeout(timer);
      server.close();
      server.closeIdleConnections();
      then();
    };
    server.on('error', (problem) => finish(() => fail(problem)));
    // (A sign-in after this would turn the link on, the moment after it was turned off.)
    const abort = () => finish(() => fail(new Error('The sign-in was no longer wanted')));
    if (options.signal?.aborted) return abort();
    options.signal?.addEventListener('abort', abort, { once: true });
    server.listen(0, '127.0.0.1', () => {
      // (By this name, which Firebase can be told to allow: an address of numbers it would have to be told of besides.)
      origin = `http://localhost:${(server.address() as AddressInfo).port}`;
      const address = `${origin}/?code=${code}`;
      options.opened?.(address);
      open(address);
    });
  });
}
