// The Mac app's one clock: how a time of day and a day are written wherever the window writes
// them itself (the runs along the top, the history, the setup). The time follows the system's
// own 12 or 24 hours. The logs are apart: their lines are the tool's, written to the second on
// 24 hours, and the agent's log is written to match them (`logClock`).

/// The tests' own say on 12 or 24 hours, so that what they read does not turn on the machine's.
export const clockSetting: { twelve: boolean | null } = { twelve: null };

function systemTwelve(): boolean {
  if (clockSetting.twelve !== null) return clockSetting.twelve;
  try {
    return new Intl.DateTimeFormat(undefined, { hour: 'numeric' }).resolvedOptions().hour12 === true;
  } catch {
    return false;
  }
}

const two = (value: number) => String(value).padStart(2, '0');
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const dayMs = 86_400_000;

/// A time of day: "15:15", or "3:15 PM" where the system keeps 12 hours.
export function timeOf(at: number, twelve = systemTwelve()): string {
  const date = new Date(at);
  if (!twelve) return `${two(date.getHours())}:${two(date.getMinutes())}`;
  const hour = date.getHours() % 12 === 0 ? 12 : date.getHours() % 12;
  return `${hour}:${two(date.getMinutes())} ${date.getHours() < 12 ? 'AM' : 'PM'}`;
}

/// The days between two times' own midnights: 0 today, 1 yesterday.
export function daysBefore(at: number, now = Date.now()): number {
  const midnight = (time: number) => { const date = new Date(time); date.setHours(0, 0, 0, 0); return date.getTime(); };
  return Math.round((midnight(now) - midnight(at)) / dayMs);
}

/// A day as it is said looking back from now: "Today", "Yesterday", "Sat" within the week, then
/// "Dec 5", and "Dec 5, 2025" in another year.
export function dayOf(at: number, now = Date.now()): string {
  const days = daysBefore(at, now);
  const date = new Date(at);
  if (days === 0) return 'Today';
  if (days === 1) return 'Yesterday';
  if (days > 1 && days < 7) return weekdays[date.getDay()];
  const day = `${months[date.getMonth()]} ${date.getDate()}`;
  return date.getFullYear() === new Date(now).getFullYear() ? day : `${day}, ${date.getFullYear()}`;
}

/// A day by its date, whenever it was: "Dec 5", and "Dec 5, 2025" in another year. (For an axis
/// of days, where "Today" and "Sat" among the dates would not be in step.)
export function dateOf(at: number, now = Date.now()): string {
  const date = new Date(at);
  const day = `${months[date.getMonth()]} ${date.getDate()}`;
  return date.getFullYear() === new Date(now).getFullYear() ? day : `${day}, ${date.getFullYear()}`;
}

/// A day and its time: "Today 15:15", "Sat 03:15", "Dec 5 15:15".
export function whenOf(at: number, now = Date.now(), twelve = systemTwelve()): string {
  return `${dayOf(at, now)} ${timeOf(at, twelve)}`;
}

/// A log line's time, to the second on 24 hours, as the tool writes its own.
export function logClock(at: number): string {
  return new Date(at).toTimeString().slice(0, 8);
}
