// The Firebase project, and signing in to it with Google.

import { initializeApp } from 'firebase/app';
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth, GoogleAuthProvider, sendEmailVerification, sendPasswordResetEmail,
  signInWithCredential, signInWithEmailAndPassword, signInWithPopup, signOut as firebaseSignOut, type User,
} from 'firebase/auth';
import { connectDatabaseEmulator, getDatabase } from 'firebase/database';
import { invoke } from '@tauri-apps/api/core';
import { onAndroidApp } from './native';
import type { SpeedWidget } from './remote';

const env = import.meta.env;
export const useEmulator = env.VITE_USE_EMULATOR === '1';
const emulatorHost = env.VITE_EMULATOR_HOST || '127.0.0.1';

// The emulator keeps a database to a namespace: the project's own name for it.
const databaseURL: string = useEmulator ? `http://${emulatorHost}:9000?ns=towercollect-remote-default-rtdb` : env.VITE_FIREBASE_DATABASE_URL;

const app = initializeApp({
  apiKey: env.VITE_FIREBASE_API_KEY || 'emulator',
  authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
  databaseURL,
  projectId: env.VITE_FIREBASE_PROJECT_ID || 'towercollect-remote',
  appId: env.VITE_FIREBASE_APP_ID,
  messagingSenderId: env.VITE_FIREBASE_MESSAGING_SENDER_ID,
});

export const auth = getAuth(app);
export const database = getDatabase(app);

if (useEmulator) {
  connectAuthEmulator(auth, `http://${emulatorHost}:9099`, { disableWarnings: true });
  connectDatabaseEmulator(database, emulatorHost, 9000);
}

/// A Google account of the emulator's, which takes anybody's word for who they are.
const emulatorToken = JSON.stringify({ sub: 'emulator', email: 'emulator@example.com', email_verified: true });

/// Signs in with Google: the phone's account picker in the Android app (Google refuses its
/// sign-in pages to a WebView), a pop-up in a browser.
export async function signInWithGoogle(): Promise<void> {
  if (onAndroidApp && !useEmulator) {
    if (!__GOOGLE_WEB_CLIENT_ID__) throw new Error('The app was built without the Google web client id (VITE_GOOGLE_WEB_CLIENT_ID).');
    const { idToken } = await invoke<{ idToken: string }>('plugin:google-signin|sign_in', { clientId: __GOOGLE_WEB_CLIENT_ID__ });
    await signInWithCredential(auth, GoogleAuthProvider.credential(idToken));
    return;
  }
  if (onAndroidApp) await signInWithCredential(auth, GoogleAuthProvider.credential(emulatorToken));
  else await signInWithPopup(auth, new GoogleAuthProvider());
}

/// Signing in with an email address and a password: the same account signs in on the Mac
/// (pnpm agent --login). A new one has to show the address is its own before it is let in.
export const emailSignIn = {
  async signIn(email: string, password: string) { await signInWithEmailAndPassword(auth, email, password); },
  async create(email: string, password: string) { await sendEmailVerification((await createUserWithEmailAndPassword(auth, email, password)).user); },
  async reset(email: string) { await sendPasswordResetEmail(auth, email); },
};

export function signOut(): Promise<void> {
  return firebaseSignOut(auth);
}

/// The phone's push token, for the Mac agent's notifications, or null where there is none to
/// have (a browser, a build without google-services.json, a phone that gives none).
export async function pushToken(): Promise<string | null> {
  if (!onAndroidApp || !__ANDROID_FIREBASE__) return null;
  try {
    const { token } = await invoke<{ token: string }>('plugin:google-signin|push_token', { ...__ANDROID_FIREBASE__ });
    return token || null;
  } catch {
    return null;
  }
}

/// On the phone: the figures for the home-screen widgets, handed over as soon as they are heard.
export async function updateWidgets(summary: unknown): Promise<void> {
  if (!onAndroidApp) return;
  try {
    await invoke('plugin:google-signin|update_widgets', { summary: JSON.stringify(summary) });
  } catch {
    // An older build of the app without widgets: nothing to tell.
  }
}

/// On the phone: tells the speed widget which account it is of, and gives how it stands. Null
/// where there is none to tell. `clock` is how far the database's clock is ahead of the phone's.
export async function speedWidget(user: User, device: string, clock: number): Promise<SpeedWidget | null> {
  const firebase = useEmulator ? { apiKey: 'emulator', appId: '1:1:android:1', projectId: 'towercollect-remote', senderId: '1' } : __ANDROID_FIREBASE__;
  if (!onAndroidApp || !firebase) return null;
  const google = user.providerData.some((each) => each.providerId === GoogleAuthProvider.PROVIDER_ID);
  try {
    return await invoke<SpeedWidget>('plugin:google-signin|widget_account', { account: { uid: user.uid, device, database: databaseURL, google, clock: Math.round(clock), firebase, ...(useEmulator ? { emulator: emulatorHost } : {}) } });
  } catch {
    return null;
  }
}

/// Lets the speed widget send a speed with the app closed: the phone's own side signs in with
/// Google, as the page's sign-in is the page's alone.
export async function allowSpeedWidget(): Promise<SpeedWidget> {
  if (!useEmulator && !__GOOGLE_WEB_CLIENT_ID__) throw new Error('The app was built without the Google web client id (VITE_GOOGLE_WEB_CLIENT_ID).');
  return invoke<SpeedWidget>('plugin:google-signin|allow_widget', { clientId: __GOOGLE_WEB_CLIENT_ID__, ...(useEmulator ? { token: emulatorToken } : {}) });
}

/// The speed widget is to send nothing any more, until it is let again.
export async function stopSpeedWidget(): Promise<SpeedWidget> {
  return invoke<SpeedWidget>('plugin:google-signin|stop_widget');
}

/// The account has signed out of this phone: the speed widget has too.
export async function leaveSpeedWidget(): Promise<void> {
  if (onAndroidApp) await invoke('plugin:google-signin|leave_widget').catch(() => {});
}
