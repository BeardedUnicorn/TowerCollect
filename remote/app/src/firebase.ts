// The Firebase project, and signing in to it with Google.

import { initializeApp } from 'firebase/app';
import {
  connectAuthEmulator, getAuth, GoogleAuthProvider, signInWithCredential, signInWithPopup, signOut as firebaseSignOut,
} from 'firebase/auth';
import { connectDatabaseEmulator, getDatabase } from 'firebase/database';
import { invoke, isTauri } from '@tauri-apps/api/core';

const env = import.meta.env;
export const useEmulator = env.VITE_USE_EMULATOR === '1';
const emulatorHost = env.VITE_EMULATOR_HOST || '127.0.0.1';

const app = initializeApp({
  apiKey: env.VITE_FIREBASE_API_KEY || 'emulator',
  authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
  // The emulator keeps a database to a namespace: the project's own name for it.
  databaseURL: useEmulator ? `http://${emulatorHost}:9000?ns=towercollect-remote-default-rtdb` : env.VITE_FIREBASE_DATABASE_URL,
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

/// Inside the Android app: Google refuses its sign-in pages to a WebView.
const onAndroidApp = isTauri() && /Android/i.test(navigator.userAgent);

/// Signs in with Google: the phone's account picker in the Android app, a pop-up in a browser.
export async function signInWithGoogle(): Promise<void> {
  if (onAndroidApp && !useEmulator) {
    if (!__GOOGLE_WEB_CLIENT_ID__) throw new Error('The app was built without the Google web client id (VITE_GOOGLE_WEB_CLIENT_ID).');
    const { idToken } = await invoke<{ idToken: string }>('plugin:google-signin|sign_in', { clientId: __GOOGLE_WEB_CLIENT_ID__ });
    await signInWithCredential(auth, GoogleAuthProvider.credential(idToken));
    return;
  }
  await signInWithPopup(auth, new GoogleAuthProvider());
}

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
