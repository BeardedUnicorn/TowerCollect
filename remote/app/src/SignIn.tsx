import { useState } from 'react';
import { Mark, Notice } from './ui';

/// The first screen: who the app is, and the one way in. `onSignIn` does the signing in.
export function SignIn({ onSignIn }: { onSignIn: () => Promise<unknown> }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const signIn = async () => {
    setBusy(true);
    setError(null);
    try {
      await onSignIn();
    } catch (failure) {
      const message = failure instanceof Error ? failure.message : String(failure);
      if (!/cancel/i.test(message) && !/popup-closed/.test(message)) setError(message);
    } finally {
      setBusy(false);
    }
  };
  return (
    <div className="app">
      <div className="gate">
        <Mark />
        <h1>TowerCollect<br /><span>Remote</span></h1>
        <p>Watch and steer the capture on your Mac.</p>
        <button type="button" className="button solid wide" disabled={busy} onClick={signIn}>{busy ? 'Signing in…' : 'Sign in with Google'}</button>
        {error && <Notice tone="bad">{error}</Notice>}
      </div>
    </div>
  );
}
