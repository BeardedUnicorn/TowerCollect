import { App } from './App';
import { SignIn } from './SignIn';
import { emailSignIn, signInWithGoogle } from './firebase';
import { useFirebaseRemote, useUser } from './firebaseRemote';
import { Mark } from './ui';

function WithUser({ user }: { user: NonNullable<ReturnType<typeof useUser>> }) {
  const remote = useFirebaseRemote(user);
  return <App remote={remote} />;
}

export default function SignedIn() {
  const user = useUser();
  if (user === undefined) return <div className="app"><div className="gate"><Mark className="waiting" /></div></div>;
  return user ? <WithUser user={user} /> : <SignIn onGoogle={signInWithGoogle} byEmail={emailSignIn} />;
}
