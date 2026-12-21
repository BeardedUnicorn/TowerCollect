// Every sample scene is drawn on every screen: a state a screen cannot draw fails here, not on
// the phone. The fonts the stylesheet names are checked to be in the packages it takes them from.

import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { act } from 'react';
import { afterEach, expect, test, vi } from 'vitest';
import { App, type Tab } from './App';
import Fixture from './Fixture';
import { useFixtureRemote } from './fixtureRemote';
import { readHash, scenes } from './fixtureScenes';
import { openedEvent, openedOn } from './native';

// The phone's side of the app: what a widget asked for is whatever the test says it was.
vi.mock('./native', () => ({ onAndroidApp: false, openedEvent: 'towercollect-opened', openedOn: vi.fn(async () => null) }));

afterEach(cleanup);

function Scene({ scene, tab }: { scene: string; tab: Tab }) {
  return <App remote={useFixtureRemote(scene)} initialTab={tab} />;
}

const tabs: Tab[] = ['live', 'start', 'history', 'graphs'];

/// Opens everything that is kept closed, and what is kept closed in that: each once, for of some (Start's
/// presets) one is open at a time, and the last closes as the next opens. What each shows is looked at as it opens.
function unfoldAll(container: HTMLElement) {
  const opened = new Set<string>();
  for (;;) {
    const closed = [...container.querySelectorAll('[aria-expanded="false"]:not(.run-head)')].find((each) => !opened.has(each.textContent ?? ''));
    if (!closed) break;
    opened.add(closed.textContent ?? '');
    fireEvent.click(closed);
    expect(container.textContent).not.toMatch(/undefined|NaN|\[object/);
  }
  // (One run is open at a time.)
  const run = container.querySelector('.run-head');
  if (run) fireEvent.click(run);
}
for (const scene of Object.keys(scenes)) {
  test(`the ${scene} scene draws on every screen`, () => {
    for (const tab of tabs) {
      const { container, unmount } = render(<Scene scene={scene} tab={tab} />);
      expect(container.querySelector('.app')).not.toBeNull();
      expect(container.textContent).not.toMatch(/undefined|NaN|\[object/);
      unfoldAll(container);
      expect(container.textContent).not.toMatch(/undefined|NaN|\[object/);
      unmount();
    }
  });
}

test('the address chooses the scene and the tab', () => {
  expect(readHash('#scene=paused&tab=start')).toEqual({ scene: 'paused', tab: 'start' });
  expect(readHash('')).toEqual({ scene: 'running', tab: 'live' });
  expect(readHash('#scene=nothing&tab=nowhere')).toEqual({ scene: 'running', tab: 'live' });
  window.location.hash = '#scene=signin';
  const { container } = render(<Fixture />);
  expect(container.textContent).toContain('Sign in with Google');
  window.location.hash = '';
});

test('a run that has no capture is not said to be running anywhere', () => {
  const { container } = render(<Scene scene="stopped" tab="live" />);
  expect(container.textContent).toContain('No capture running');
  expect(container.textContent).not.toContain('Pause');
});

test('the fonts the stylesheet names are in their packages', () => {
  const css = readFileSync(resolve(process.cwd(), 'src/fonts.css'), 'utf8');
  const files = [...css.matchAll(/url\('([^']+)'\)/g)].map(([, file]) => file);
  expect(files.length).toBe(3);
  for (const file of files) expect(existsSync(resolve(process.cwd(), 'node_modules', file)), file).toBe(true);
});

test('a widget opens the app on its own screen, at the start and when it is already open', async () => {
  const asked = vi.mocked(openedOn);
  asked.mockResolvedValueOnce('history');
  const { container } = render(<Scene scene="running" tab="live" />);
  await act(async () => {});
  expect(container.querySelector('[aria-current="page"]')?.textContent).toBe('History');
  // Tapped again with the app open: the phone says so, and the page asks which screen.
  asked.mockResolvedValueOnce('live');
  await act(async () => { window.dispatchEvent(new Event(openedEvent)); });
  expect(container.querySelector('[aria-current="page"]')?.textContent).toBe('Live');
  // Something that is no screen of the app is not gone to.
  asked.mockResolvedValueOnce('nowhere');
  await act(async () => { window.dispatchEvent(new Event(openedEvent)); });
  expect(container.querySelector('[aria-current="page"]')?.textContent).toBe('Live');
});

test('the speed widget, yet to be let change the speed, opens the app on that', async () => {
  vi.mocked(openedOn).mockResolvedValueOnce('speed');
  const { container } = render(<Scene scene="speed-widget" tab="history" />);
  await act(async () => {});
  expect(container.querySelector('[aria-current="page"]')?.textContent).toBe('Live');
  const sheet = screen.getByRole('dialog', { name: 'game speed widget' });
  expect(sheet.textContent).toContain('you@example.com');
  fireEvent.click(screen.getByRole('button', { name: 'Not now' }));
  expect(screen.queryByRole('dialog')).toBeNull();
  // It is there to come back to, behind the account's button.
  fireEvent.click(screen.getByRole('button', { name: 'Account' }));
  fireEvent.click(screen.getByRole('button', { name: 'Set up the game speed widget' }));
  // (The account's own sheet goes back over its history entry a moment later, which is no Back of the phone's.)
  await act(async () => { await new Promise((done) => setTimeout(done, 50)); });
  expect(screen.getByRole('dialog', { name: 'game speed widget' })).toBeTruthy();
  // The phone's Back still closes it.
  window.history.back();
  await act(async () => { await new Promise((done) => setTimeout(done, 50)); });
  expect(screen.queryByRole('dialog')).toBeNull();
});

test('starting a run goes to the Live screen, where it is watched', () => {
  const { container } = render(<Scene scene="stopped" tab="start" />);
  fireEvent.click(screen.getByRole('button', { name: /^Start (Dissonant )?Tier \d+$/ }));
  expect(container.querySelector('[aria-current="page"]')?.textContent).toBe('Live');
});
