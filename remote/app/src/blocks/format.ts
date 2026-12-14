import { whenOf } from '../mac/clock';
// How figures and times are written, in one place: every screen and (by the same rules, in
// WidgetStore.kt) the home-screen widgets.

/// A figure in few characters, as the dashboard's charts write their scales: 1.2K, 3.4M.
export function abbreviated(value: number): string {
  const size = Math.abs(value);
  const units: Array<[number, string]> = [[1e15, 'q'], [1e12, 'T'], [1e9, 'B'], [1e6, 'M'], [1e3, 'K'], [1, '']];
  for (let index = 0; index < units.length; index += 1) {
    const [unit, letter] = units[index];
    if (size < unit && unit !== 1) continue;
    // A figure that rounds to 1000 of its letter is the next letter's: 999,960 is 1M, not 1000K.
    const written = trim(value / unit);
    if (index > 0 && Math.abs(Number(written)) >= 1000) return trim(value / units[index - 1][0]) + units[index - 1][1];
    return written + letter;
  }
  return trim(value);
}

function trim(value: number): string {
  const size = Math.abs(value);
  const text = size >= 100 ? value.toFixed(0) : size >= 10 ? value.toFixed(1) : value.toFixed(2);
  return text.includes('.') ? text.replace(/\.?0+$/, '') : text;
}

/// A figure as the game writes its own: two decimals and the game's letters (544.82M, 19.60B, 3.51q).
export function figure(value: number): string {
  const sign = value < 0 ? '-' : '';
  let rest = Math.abs(value);
  if (rest < 1000 && Number.isInteger(rest)) return String(value);
  const letters = ['', 'K', 'M', 'B', 'T', 'q', 'Q', 's', 'S', 'O', 'N', 'D'];
  let step = 0;
  while (rest >= 1000 && step < letters.length - 1) {
    rest /= 1000;
    step += 1;
  }
  // 999.996K would be written "1000.00K": it is the next letter's 1.00.
  if (Number(rest.toFixed(2)) >= 1000 && step < letters.length - 1) {
    rest /= 1000;
    step += 1;
  }
  return sign + rest.toFixed(2) + letters[step];
}

/// A whole number with its thousands marked: a wave, a count of battles.
export function count(value: number): string {
  return Math.round(value).toLocaleString('en-US');
}

/// A figure as the game writes it ("3.22B", "1,208"), as a number; null where it is none.
export function figureRead(text: string | null | undefined): number | null {
  const found = /^([\d.,]+)\s*([KMBTqQsSOND]?)$/.exec((text ?? '').trim());
  if (!found) return null;
  const value = Number(found[1].replace(/,/g, ''));
  return Number.isFinite(value) ? value * 1000 ** ' KMBTqQsSOND'.indexOf(found[2] || ' ') : null;
}

/// What was gained: "+5", and a plain "0" for nothing.
export function gained(value: number): string {
  return value > 0 ? '+' + count(value) : '0';
}

/// A game speed: "x5.0".
export function speedText(value: number): string {
  return 'x' + value.toFixed(1);
}

export function ago(at: number | null | undefined, now = Date.now()): string {
  if (!at) return '';
  const seconds = Math.max(0, Math.round((now - at) / 1000));
  if (seconds < 10) return 'just now';
  if (seconds < 60) return `${seconds}s ago`;
  if (seconds < 3600) return `${Math.floor(seconds / 60)}m ago`;
  if (seconds < 86_400) return `${Math.floor(seconds / 3600)}h ${Math.floor((seconds % 3600) / 60)}m ago`;
  return `${Math.floor(seconds / 86_400)}d ago`;
}

/// A length of time to the second: "2h 05m", "41m 00s".
export function duration(ms: number): string {
  const seconds = Math.max(0, Math.round(ms / 1000));
  const hours = Math.floor(seconds / 3600), minutes = Math.floor((seconds % 3600) / 60);
  return hours > 0 ? `${hours}h ${String(minutes).padStart(2, '0')}m` : `${minutes}m ${String(seconds % 60).padStart(2, '0')}s`;
}

/// A length of time to the minute: "43m", "30h 00m".
export function hours(ms: number): string {
  const minutes = Math.round(ms / 60_000);
  return minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h ${String(minutes % 60).padStart(2, '0')}m`;
}

/// A time the tool wrote ("41m 0s", "18h 2m") as the app writes its own ("41m 00s", "18h 02m").
export function gameTime(text: string): string {
  return text.replace(/(\d+[hm]) (\d)([ms])$/, '$1 0$2$3');
}

/// When a run began, as both apps say it: "Today 6:13 PM", "Yesterday 7:29 PM", "Fri 10:34 PM".
export function when(at: number, now = Date.now()): string {
  return whenOf(at, now);
}
