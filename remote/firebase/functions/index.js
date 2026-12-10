// The one Cloud Function: it sends what an agent leaves for its account's phones. An agent
// signed in as an account cannot send push messages itself; this has the project's own right to.

import { initializeApp } from 'firebase-admin/app';
import { getDatabase } from 'firebase-admin/database';
import { getMessaging } from 'firebase-admin/messaging';
import { logger } from 'firebase-functions';
import { onValueCreated } from 'firebase-functions/v2/database';
import { deliver } from './deliver.js';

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
