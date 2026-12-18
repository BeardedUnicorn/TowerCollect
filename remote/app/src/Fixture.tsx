import { lazy, useEffect, useState } from 'react';
import { App, type Tab } from './App';
import { SignIn } from './SignIn';
import { useFixtureRemote } from './fixtureRemote';
import { readHash } from './fixtureScenes';

const MacFixture = lazy(() => import('./mac/MacFixture'));

function Scene({ scene, tab }: { scene: string; tab: Tab }) {
  return <App remote={useFixtureRemote(scene)} initialTab={tab} />;
}

/// The app on its kept sample, in the scene and on the tab the address names (fixtureScenes.ts).
export default function Fixture() {
  const [hash, setHash] = useState(window.location.hash);
  useEffect(() => {
    const changed = () => setHash(window.location.hash);
    window.addEventListener('hashchange', changed);
    return () => window.removeEventListener('hashchange', changed);
  }, []);
  const { scene, tab } = readHash(hash);
  // The Mac app's window (#scene=mac, mac-off, mac-failed, mac-setup; &tab=dashboard, start, history, upcoming, agent, setup;
  // &state=paused, stalled, starting…: mac/MacFixture.tsx's `macStates`).
  if (scene.startsWith('mac')) {
    const state = new URLSearchParams(hash.replace(/^#/, '')).get('state') ?? 'running';
    return <MacFixture key={scene + tab + state} scene={scene} state={state as never} tab={(['dashboard', 'start', 'history', 'upcoming', 'performance', 'agent', 'setup'].includes(tab) ? tab : 'dashboard') as never} />;
  }
  if (scene === 'signin') {
    const soon = () => new Promise((done) => setTimeout(done, 1200));
    return <SignIn onGoogle={soon} byEmail={{ signIn: soon, create: soon, reset: soon }} />;
  }
  // A change of scene starts it afresh: its commands and its timers are the last scene's.
  return <Scene key={scene + tab} scene={scene} tab={tab} />;
}
