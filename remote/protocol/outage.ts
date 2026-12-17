// A recognition outage, as a person is told of it: once when it begins and once when it is over,
// however many times the tool is started again inside it. One rule for the phones' alerts (the
// agent's) and the Mac app's own: until 2026-12-16 the Mac app had none, and said each start.

/// A recognition outage in hand: when it began, and when it last showed (the recogniser failing,
/// or the tool started again for it).
export interface Outage { since: number; lastBad: number }

/// How long the tool must have read since an outage last showed before it is said to be over.
export const outageOverMs = 2 * 60_000;

/// What a person is told of a recognition outage: that it has begun ('out'), once, however many
/// times the tool is started again inside it (`./capture` waits it out, and each start is a
/// `relaunched`); and that the tool reads again ('back'), once it has gone `outageOverMs` without
/// the outage showing. `what` is what was just seen: the recogniser 'failing', the tool
/// 'relaunched' for it, or a status from a capture that is 'reading'.
export function outageNews(outage: Outage | null, what: 'failing' | 'relaunched' | 'reading', now: number): { outage: Outage | null; say: 'out' | 'back' | null } {
  if (what === 'reading') {
    if (outage === null || now - outage.lastBad < outageOverMs) return { outage, say: null };
    return { outage: null, say: 'back' };
  }
  return outage === null ? { outage: { since: now, lastBad: now }, say: 'out' } : { outage: { ...outage, lastBad: now }, say: null };
}
