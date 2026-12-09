import { App } from './App';
import { useFixtureRemote } from './fixtureRemote';

export default function Fixture() {
  return <App remote={useFixtureRemote()} />;
}
