// Every sample scene is drawn on every screen: a state a screen cannot draw fails here, not on
// the phone. The fonts the stylesheet names are checked to be in the packages it takes them from.

import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { cleanup, render } from '@testing-library/react';
import { afterEach, expect, test } from 'vitest';
import { App, type Tab } from './App';
import Fixture from './Fixture';
import { useFixtureRemote } from './fixtureRemote';
import { readHash, scenes } from './fixtureScenes';

afterEach(cleanup);

function Scene({ scene, tab }: { scene: string; tab: Tab }) {
  return <App remote={useFixtureRemote(scene)} initialTab={tab} />;
}

const tabs: Tab[] = ['live', 'start', 'presets', 'history', 'graphs'];
for (const scene of Object.keys(scenes)) {
  test(`the ${scene} scene draws on every screen`, () => {
    for (const tab of tabs) {
      const { container, unmount } = render(<Scene scene={scene} tab={tab} />);
      expect(container.querySelector('.app')).not.toBeNull();
      expect(container.textContent).not.toMatch(/undefined|NaN|\[object/);
      unmount();
    }
  });
}

test('the address chooses the scene and the tab', () => {
  expect(readHash('#scene=paused&tab=presets')).toEqual({ scene: 'paused', tab: 'presets' });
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
