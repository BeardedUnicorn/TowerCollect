// What the window is left at, kept between openings: the screen, the dock's height and tabs.
// In localStorage, which is the Mac app's own; a value that cannot be read is the first one.

import { useCallback, useState } from 'react';

const prefix = 'towercollect.mac.';

export function readKept<T>(key: string, first: T, fits: (value: unknown) => boolean = () => true): T {
  try {
    const text = window.localStorage.getItem(prefix + key);
    if (text == null) return first;
    const value: unknown = JSON.parse(text);
    return fits(value) ? (value as T) : first;
  } catch {
    return first;
  }
}

export function writeKept<T>(key: string, value: T) {
  try {
    window.localStorage.setItem(prefix + key, JSON.stringify(value));
  } catch {
    // Nowhere to keep it: it lasts as long as the window.
  }
}

/// A piece of state that is kept. `fits` refuses what an older build kept in another form.
export function useKept<T>(key: string, first: T, fits?: (value: unknown) => boolean): [T, (value: T) => void] {
  const [value, setValue] = useState<T>(() => readKept(key, first, fits));
  const set = useCallback((next: T) => {
    setValue(next);
    writeKept(key, next);
  }, [key]);
  return [value, set];
}
