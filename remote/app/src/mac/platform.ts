// Whether this page is the Mac app: the Tauri window on a Mac (the phone's is Android). Apart from
// MacRoot.tsx, so the phone's bundle does not take in the Mac app to ask.

export function isMacApp(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window && /Macintosh|Mac OS X/.test(navigator.userAgent);
}
