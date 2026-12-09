// What the page asks of the phone it is on, apart from signing in (firebase.ts).

import { invoke, isTauri } from '@tauri-apps/api/core';

/// Inside the Android app, not a browser.
export const onAndroidApp = isTauri() && /Android/i.test(navigator.userAgent);

/// The phone sends this to the window when a widget is tapped with the app already open: the
/// page then asks which screen was wanted.
export const openedEvent = 'towercollect-opened';

/// The screen a home-screen widget opened the app on ("history"), once: null when the app was
/// opened any other way, and in a browser.
export async function openedOn(): Promise<string | null> {
  if (!onAndroidApp) return null;
  try {
    const { tab } = await invoke<{ tab: string | null }>('plugin:google-signin|opened_on');
    return tab ?? null;
  } catch {
    // An older build of the app's own side: it opens where it was.
    return null;
  }
}
