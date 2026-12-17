import assert from 'node:assert/strict';
import { test } from 'node:test';
import { macGone, quietMs } from '../gone.js';

const now = 1_000_000_000;
const lost = { online: false, away: 'lost', capture: 'running' };
const at = (wave, more = {}) => ({ folder: '/out/a', battle: 1, tier: 7, wave, ...more });

/// An account's branches, and what is done about them. `later` is what the agent's branch is once
/// the wait is over.
function an({ agent = lost, later = agent, status = at(895), told = null } = {}) {
  const did = { sent: [], waited: 0, told };
  let here = agent;
  const io = {
    devices: async () => ({ a: { token: 'A' } }),
    send: async (message) => { did.sent.push(message.data); return { responses: [{}] }; },
    forget: async () => {}, warn: () => {},
    takeAway: async () => { throw new Error('there is no note to take away'); },
    read: async (_uid, what) => ({ agent: here, status, widget: { run: null } })[what],
    told: async () => did.told,
    tell: async (_uid, what) => { did.told = what; },
    wait: async (ms) => { did.waited += ms; here = later; },
  };
  return { did, io };
}
const gone = (io, away = 'lost') => macGone('u', away, io, () => now);

test('a Mac gone quiet with a capture running is told, with where the run was', async () => {
  const { did, io } = an();
  assert.equal(await gone(io), 'said');
  assert.equal(did.waited, quietMs);
  assert.equal(did.sent.length, 1);
  assert.equal(did.sent[0].title, 'TowerCollect: the Mac has gone quiet');
  assert.match(did.sent[0].body, /^The run was at Tier 7, wave 895\. /);
});

test('a line that is back within two minutes is no news, nor one that comes back', async () => {
  const { did, io } = an({ later: { online: true, capture: 'running' } });
  assert.equal(await gone(io), 'back');
  assert.equal(await gone(io, null), 'back');
  assert.deepEqual(did.sent, []);
});

test('an agent that was stopped, and one with no capture running, are not told of', async () => {
  const stopped = an({ agent: { ...lost, quit: true } });
  assert.equal(await gone(stopped.io), 'stopped');
  const idle = an({ agent: { ...lost, capture: 'none' } });
  assert.equal(await gone(idle.io), 'no capture');
  assert.deepEqual([...stopped.did.sent, ...idle.did.sent], []);
});

test('a Mac that wakes for a moment and sleeps again is told of once, until the run has gone on', async () => {
  const first = an();
  await gone(first.io);
  const again = an({ status: at(899), told: first.did.told });
  assert.equal(await gone(again.io), 'told');
  const later = an({ status: at(1400), told: first.did.told });
  assert.equal(await gone(later.io), 'said');
  const another = an({ status: at(20, { battle: 2 }), told: first.did.told });
  assert.equal(await gone(another.io), 'said');
});

test('a run that has not said where it is is told of without it', async () => {
  const { did, io } = an({ status: null });
  assert.equal(await gone(io), 'said');
  assert.match(did.sent[0].body, /^Its lid may be closed/);
});
