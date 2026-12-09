import { useState } from 'react';
import { App } from './App';
import { signInWithGoogle } from './firebase';
import { useFirebaseRemote, useUser } from './firebaseRemote';

function SignIn() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const signIn = async () => {
    setBusy(true);
    setError(null);
    try {
      await signInWithGoogle();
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
        <div className="mark" aria-hidden="true"><i /><i /><i /></div>
        <h1>TowerCollect<br /><span>Remote</span></h1>
        <p>Watch and steer the capture on your Mac.</p>
        <button type="button" className="button solid big" disabled={busy} onClick={signIn}>{busy ? 'Signing in…' : 'Sign in with Google'}</button>
        {error && <p className="reason">{error}</p>}
      </div>
    </div>
  );
}

function WithUser({ user }: { user: NonNullable<ReturnType<typeof useUser>> }) {
  const remote = useFirebaseRemote(user);
  return <App remote={remote} />;
}

export default function SignedIn() {
  const user = useUser();
  if (user === undefined) return <div className="app"><div className="gate"><div className="mark" aria-hidden="true"><i /><i /><i /></div></div></div>;
  return user ? <WithUser user={user} /> : <SignIn />;
}
