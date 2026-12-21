import { useState, type FormEvent } from 'react';
import { signInTrouble } from './signInWords';
import { GoogleLogo, Mark, Notice } from './ui';

export interface EmailSignIn {
  signIn(email: string, password: string): Promise<unknown>;
  create(email: string, password: string): Promise<unknown>;
  reset(email: string): Promise<unknown>;
}

/// The first screen: who the app is, and the ways in. The account is the one the agent on the Mac
/// is signed in with.
export function SignIn({ onGoogle, byEmail }: { onGoogle: () => Promise<unknown>; byEmail: EmailSignIn }) {
  // What is being done, if anything: every button waits for it, and Google's shows its own.
  const [doingWhat, setDoingWhat] = useState<'google' | 'email' | null>(null);
  const busy = doingWhat !== null;
  const [said, setSaid] = useState<{ tone: 'bad' | 'good'; text: string } | null>(null);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const doing = async (what: 'google' | 'email', work: () => Promise<unknown>, done?: string) => {
    setDoingWhat(what);
    setSaid(null);
    try {
      await work();
      if (done) setSaid({ tone: 'good', text: done });
    } catch (problem) {
      const text = signInTrouble(problem);
      if (text) setSaid({ tone: 'bad', text });
    } finally {
      setDoingWhat(null);
    }
  };
  const submit = (event: FormEvent) => { event.preventDefault(); void doing('email', () => byEmail.signIn(email.trim(), password)); };
  return (
    <div className="app">
      <div className="gate">
        <Mark />
        <h1>TowerCollect<br /><span>Remote</span></h1>
        <p>Watch and steer the capture on your Mac. Sign in with the account the Mac is signed in with.</p>
        <button type="button" className={'google' + (doingWhat === 'google' ? ' pressed' : '')} disabled={busy} aria-busy={doingWhat === 'google'} onClick={() => void doing('google', onGoogle)}>
          <GoogleLogo /><span>Sign in with Google</span>
        </button>
        <p className="or">or</p>
        <form className="sign-in" onSubmit={submit}>
          <label><span className="label">Email</span><input type="email" autoComplete="username" required value={email} onChange={(event) => setEmail(event.target.value)} /></label>
          <label><span className="label">Password</span><input type="password" autoComplete="current-password" minLength={6} required value={password} onChange={(event) => setPassword(event.target.value)} /></label>
          <button type="submit" className="button wide" disabled={busy || email.trim() === '' || password === ''}>Sign in</button>
          <div className="pair">
            {/* Never switched off for an empty field: a button that does nothing says nothing. They say what they need. */}
            <button type="button" className="link-quiet" disabled={busy} onClick={() => (email.trim() === '' || password.length < 6
              ? setSaid({ tone: 'bad', text: 'To create an account, type an email and a password of six characters or more above, then press this again.' })
              : void doing('email', () => byEmail.create(email.trim(), password)))}>Create an account</button>
            <button type="button" className="link-quiet" disabled={busy} onClick={() => (email.trim() === ''
              ? setSaid({ tone: 'bad', text: 'Type your email above, then press this again: a link to set a new password is sent to it.' })
              : void doing('email', () => byEmail.reset(email.trim()), `If ${email.trim()} has an account, a link to set a new password is on its way.`))}>Forgot password?</button>
          </div>
        </form>
        {said && <Notice tone={said.tone}>{said.text}</Notice>}
      </div>
    </div>
  );
}
