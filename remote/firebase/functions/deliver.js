// What becomes of a note an agent left in its account's outbox (OutboxNote in
// remote/protocol/protocol.ts): it goes to every phone of the account that has signed up, and is
// taken away. One that cannot be sent, or that reached no phone, is left there: the agent finds it
// a minute later, says so in its log, and takes it back.

/// The faults that say a token is no good: the phone has let it go, or it was never one.
const tokenGone = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

/// An alert is not to come long after what it tells of.
const oldestMs = 5 * 60_000;

/// `io` is what it works with: `devices(uid)` the account's phones, `send(message)` FCM's own,
/// `forget(uid, device)` a token let go of, `takeAway(uid, id)` the note, and `warn`.
export async function deliver(uid, id, note, io, now = Date.now()) {
  if (!note || typeof note.widget !== 'string') return io.takeAway(uid, id);
  if (typeof note.at !== 'number' || now - note.at > oldestMs) return io.takeAway(uid, id);
  const phones = Object.entries((await io.devices(uid)) ?? {}).filter(([, phone]) => typeof phone?.token === 'string' && phone.token !== '');
  if (phones.length > 0) {
    // Data alone, never a notification: the phone's own service feeds its widgets, and posts the
    // alert itself when there is a title.
    const data = { widget: note.widget, ...(note.title ? { title: note.title, body: note.body ?? '' } : {}) };
    const sent = await io.send({ tokens: phones.map(([, phone]) => phone.token), data, android: { priority: note.priority === 'high' ? 'high' : 'normal' } });
    for (const [at, response] of sent.responses.entries()) {
      if (!response.error) continue;
      // A token that is no good is forgotten; any other fault may be the message's own.
      if (tokenGone.has(response.error.code)) await io.forget(uid, phones[at][0]);
      else io.warn(`a phone was not sent a message: ${response.error.code}`);
    }
    // It reached no phone: it is left for the agent, which says the messages are not getting through.
    if (sent.responses.length > 0 && sent.responses.every((response) => response.error)) return;
  }
  await io.takeAway(uid, id);
}
