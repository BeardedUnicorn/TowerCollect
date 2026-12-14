// What went wrong in signing in, in words. (The Mac's sign-in window has the same: remote/agent/src/login.html.)

const words: Record<string, string> = {
  'auth/invalid-credential': 'That email and password do not match an account.',
  'auth/wrong-password': 'That email and password do not match an account.',
  'auth/user-not-found': 'That email and password do not match an account.',
  'auth/invalid-email': 'That is not an email address.',
  'auth/missing-password': 'Type your password.',
  'auth/email-already-in-use': 'That email already has an account. Sign in with it, or with Google.',
  'auth/weak-password': 'The password needs at least six characters.',
  'auth/too-many-requests': 'Too many tries. Wait a little and try again.',
  'auth/network-request-failed': "Firebase could not be reached. Check the phone's connection.",
  'auth/operation-not-allowed': 'This way of signing in is not turned on in the Firebase project.',
};

/// Null for what is no trouble: somebody changed their mind.
export function signInTrouble(problem: unknown): string | null {
  const code = (problem as { code?: string } | null)?.code ?? '';
  const message = problem instanceof Error ? problem.message : String(problem);
  if (/cancel/i.test(message) || /popup-closed|cancelled-popup/.test(code + message)) return null;
  // Android's own words for a phone with no Google account on it.
  if (/no credentials? available/i.test(message)) return 'This phone has no Google account to sign in with. Add one in the phone\'s Settings, or sign in with an email and password below.';
  return words[code] ?? message;
}
