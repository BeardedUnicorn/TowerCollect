// The size of the window's text: ⌘+ and ⌘− make everything larger and smaller, ⌘0 puts it back,
// and the size is kept between openings. A window that starts maximized on a large display is
// read from further off than a phone. In the Mac app the whole page is scaled by the webview;
// in a browser the keys are the browser's own, and are left to it.

import { useEffect, useState } from 'react';
import { readKept, writeKept } from './kept';
import { isMacApp } from './platform';

export const textSizes = [0.8, 0.9, 1, 1.1, 1.25, 1.4, 1.6];
const key = 'textSize';
const fits = (value: unknown) => typeof value === 'number' && textSizes.includes(value);

/// The size after a step larger (1) or smaller (-1), or the first size again (0).
export function steppedSize(now: number, by: 1 | -1 | 0): number {
  if (by === 0) return 1;
  const at = textSizes.indexOf(now);
  return textSizes[Math.min(textSizes.length - 1, Math.max(0, (at < 0 ? textSizes.indexOf(1) : at) + by))];
}

/// What a key press asks of the size, or null when it is not one of its keys.
export function sizeKey(event: { key: string; metaKey: boolean; ctrlKey: boolean; altKey: boolean }): 1 | -1 | 0 | null {
  if (!event.metaKey || event.ctrlKey || event.altKey) return null;
  if (event.key === '=' || event.key === '+') return 1;
  if (event.key === '-' || event.key === '_') return -1;
  if (event.key === '0') return 0;
  return null;
}

/// Said to the window by the menu bar's items (View: Larger Text, Smaller Text, Actual Size): in the
/// Mac app the menu takes ⌘+, ⌘− and ⌘0 before the page hears them.
export const textSizeEvent = 'towercollect:textsize';

const changedEvent = 'towercollect:textsized';

/// The size the text is at, for the settings to say.
export function useTextSizeNow(): number {
  const [size, setSize] = useState(() => readKept<number>(key, 1, fits));
  useEffect(() => {
    const changed = () => setSize(readKept<number>(key, 1, fits));
    window.addEventListener(changedEvent, changed);
    return () => window.removeEventListener(changedEvent, changed);
  }, []);
  return size;
}

function apply(size: number) {
  void import('@tauri-apps/api/webview').then(({ getCurrentWebview }) => getCurrentWebview().setZoom(size)).catch(() => {});
}

export function useTextSize(inTheApp = isMacApp()) {
  useEffect(() => {
    if (!inTheApp) return;
    let size = readKept<number>(key, 1, fits);
    if (size !== 1) apply(size);
    // (A key the menu bar has too is heard once: by the menu, or here.)
    let last = 0;
    const step = (by: 1 | -1 | 0) => {
      if (Date.now() - last < 150) return;
      last = Date.now();
      const next = steppedSize(size, by);
      if (next === size) return;
      size = next;
      apply(size);
      writeKept(key, size);
      window.dispatchEvent(new Event(changedEvent));
    };
    const pressed = (event: KeyboardEvent) => {
      const by = sizeKey(event);
      if (by === null) return;
      event.preventDefault();
      step(by);
    };
    const asked = (event: Event) => {
      const by = (event as CustomEvent<unknown>).detail;
      if (by === 1 || by === -1 || by === 0) step(by);
    };
    window.addEventListener('keydown', pressed);
    window.addEventListener(textSizeEvent, asked);
    return () => { window.removeEventListener('keydown', pressed); window.removeEventListener(textSizeEvent, asked); };
  }, [inTheApp]);
}
