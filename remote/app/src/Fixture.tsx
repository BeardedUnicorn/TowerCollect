import { lazy, useEffect, useState } from 'react';
import { App, type Tab } from './App';
import { SignIn } from './SignIn';
import { useFixtureRemote } from './fixtureRemote';
import { goalForPhones } from '@towercollect/protocol/plans';
import { readHash } from './fixtureScenes';

const MacFixture = lazy(() => import('./mac/MacFixture'));

function Scene({ scene, tab }: { scene: string; tab: Tab }) {
  const remote = useFixtureRemote(scene), agent = remote.data.agent;
  // (How much of a goal is there would say what is in hand: a phone is not told it.)
  const told = agent?.plans?.goal ? { ...remote, data: { ...remote.data, agent: { ...agent, plans: { ...agent.plans, goal: goalForPhones(agent.plans.goal) } } } } : remote;
  return <App remote={told} initialTab={tab} awayFor={scene === 'back' ? { from: Date.now() - 30 * 3_600_000, to: Date.now() } : undefined} />;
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
  // The Mac app's window (#scene=mac, mac-off, mac-failed, mac-setup; &tab=dashboard, start, history, upcoming, performance, settings (&section=alerts, link, text, permissions, agent);
  // &state=paused, stalled, starting…: mac/MacFixture.tsx's `macStates`).
  if (scene.startsWith('mac')) {
    const state = new URLSearchParams(hash.replace(/^#/, '')).get('state') ?? 'running';
    return <MacFixture editing={/[#&]edit=presets/.test(hash)} key={scene + tab + state} scene={scene} state={state as never} tab={(['dashboard', 'start', 'history', 'upcoming', 'performance', 'settings'].includes(tab) ? tab : tab as string === 'agent' || tab as string === 'setup' ? 'settings' : 'dashboard') as never} section={(tab as string === 'agent' ? 'agent' : tab as string === 'setup' ? 'permissions' : new URLSearchParams(hash.replace(/^#/, '')).get('section') ?? undefined) as never} />;
  }
  if (scene === 'signin') {
    const soon = () => new Promise((done) => setTimeout(done, 1200));
    return <SignIn onGoogle={soon} byEmail={{ signIn: soon, create: soon, reset: soon }} />;
  }
  // A change of scene starts it afresh: its commands and its timers are the last scene's.
  return <Scene key={scene + tab} scene={scene} tab={tab} />;
}
