// The Cloud Functions. One sends what an agent leaves for its account's phones: an agent signed in as
// an account cannot send push messages itself; this has the project's own right to. The other tells
// the phones that the Mac has gone quiet, which no agent can (gone.js).

import { initializeApp } from 'firebase-admin/app';
import { getDatabase } from 'firebase-admin/database';
import { getMessaging } from 'firebase-admin/messaging';
import { logger } from 'firebase-functions';
import { onValueCreated, onValueWritten } from 'firebase-functions/v2/database';
import { deliver } from './deliver.js';
import { macGone, quietMs } from './gone.js';

initializeApp();

const io = {
  devices: async (uid) => (await getDatabase().ref(`users/${uid}/devices`).get()).val(),
  // (The emulator has no push messages: what would be sent is said.)
  send: async (message) => {
    if (process.env.FUNCTIONS_EMULATOR !== 'true') return getMessaging().sendEachForMulticast(message);
    logger.info(`would send to ${message.tokens.length}: ${message.data.title ?? 'the widgets\' figures'}`);
    return { responses: message.tokens.map(() => ({})) };
  },
  forget: (uid, device) => getDatabase().ref(`users/${uid}/devices/${device}/token`).remove(),
  takeAway: (uid, id) => getDatabase().ref(`users/${uid}/outbox/${id}`).remove(),
  warn: (text) => logger.warn(text),
};

// (The region is the database's own. Two instances at most: no mistake can run up a bill.)
export const sendtophones = onValueCreated(
  { ref: '/users/{uid}/outbox/{id}', region: 'us-central1', maxInstances: 2, memory: '256MiB', timeoutSeconds: 30 },
  (event) => deliver(event.params.uid, event.params.id, event.data.val(), io),
);

// What was last told is kept beside the accounts, not in them: an agent that is back writes the whole
// of its own branch, and the rules let no account read or write it.
const ofTheMac = {
  ...io,
  read: async (uid, what) => (await getDatabase().ref(`users/${uid}/${what}`).get()).val(),
  told: async (uid) => (await getDatabase().ref(`goneTold/${uid}`).get()).val(),
  tell: (uid, told) => getDatabase().ref(`goneTold/${uid}`).set(told),
  wait: (ms) => new Promise((done) => { setTimeout(done, ms); }),
};

// (It waits two minutes, and one small instance is paid for while it does, each time the line drops.)
export const macgone = onValueWritten(
  { ref: '/users/{uid}/agent/away', region: 'us-central1', maxInstances: 2, memory: '256MiB', timeoutSeconds: quietMs / 1000 + 60 },
  async (event) => { logger.info(`the Mac's line: ${await macGone(event.params.uid, event.data.after.val(), ofTheMac)}`); },
);
