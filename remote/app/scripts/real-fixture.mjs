// Makes a sample for the fixture build out of real runs: the frames the tool's viewer sends for
// the newest run in a runs folder (every view of it), and the history the agent reads from that
// folder. `VITE_FIXTURE=1 VITE_FIXTURE_REAL=<the file written> pnpm build` then shows them in
// place of the made-up battle (vite.config.ts), on a phone or an emulator with no sign-in.
//
// It asks an agent that is run apart from the one in use, with its own support folder:
//
//   TOWER_REMOTE_SUPPORT=<dir> TOWER_REMOTE_SOCKET=<dir>/tc.sock TOWER_REMOTE_EMULATOR=1 \
//   TOWER_REMOTE_NO_BUILD=1 TOWER_REMOTE_NO_BROWSER=1 TOWER_REMOTE_ALLOW_SLEEP=1 \
//   TOWER_REMOTE_OUT=<the runs folder> TOWER_REMOTE_TOOL=<the built towercollect> pnpm --filter @towercollect/agent start
//   node scripts/real-fixture.mjs <dir> <file to write>
//
// That agent starts a viewer of the past runs for it (which taps nothing) and leaves when this is
// done. Nothing is asked of a capture, and the agent in use is not spoken to.

import { readFileSync, writeFileSync, existsSync } from 'node:fs';

const [support, outFile] = process.argv.slice(2);
if (!support || !outFile) { console.error('usage: node real-fixture.mjs <agent support dir> <file to write>'); process.exit(2); }

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const placeFile = `${support}/ui.json`;
for (let tries = 0; tries < 60 && !existsSync(placeFile); tries += 1) await sleep(500);
const place = JSON.parse(readFileSync(placeFile, 'utf8'));

const socket = new WebSocket(`ws://127.0.0.1:${place.port}`);
const send = (message) => socket.send(JSON.stringify(message));
const tree = {};
const paths = { 1: 'status', 2: 'catalog', 3: 'history', 4: 'widget' };
const frames = { hello: null, status: null, panels: null, log: null };
const views = new Map();
let seq = 0;
let waiting = null;

socket.onmessage = (event) => {
  const message = JSON.parse(event.data);
  if (message.op === 'welcome') {
    for (const [id, path] of Object.entries(paths)) send({ op: 'watch', id: Number(id), path });
    send({ op: 'viewer', message: { type: 'ready', v: 3 } });
  } else if (message.op === 'refused') {
    console.error('refused:', message.why); process.exit(1);
  } else if (message.op === 'value') {
    tree[paths[message.id]] = message.value;
  } else if (message.op === 'frame') {
    const frame = message.frame;
    if (frame.type === 'view') {
      if (waiting && frame.show?.seq === waiting.seq) { views.set(waiting.key, frame); waiting.done(); waiting = null; }
    } else if (frame.type === 'log') {
      frames.log = frames.log ? { ...frames.log, lines: [...frames.log.lines, ...(frame.lines ?? [])].slice(-200) } : frame;
    } else if (frame.type in frames) frames[frame.type] = frame;
  }
};
await new Promise((done, failed) => { socket.onopen = done; socket.onerror = () => failed(new Error('the agent is not reached')); });
send({ op: 'hello', token: place.token, v: place.v ?? 1 });

// The viewer's hello, status and panels, and the history, come in their own time.
for (let tries = 0; tries < 120 && !(frames.hello && frames.status && frames.panels && tree.history); tries += 1) await sleep(500);
if (!frames.hello || !frames.status || !frames.panels) { console.error('the viewer sent no hello, status or panels'); process.exit(1); }

const ask = (show, key) => new Promise((done) => {
  seq += 1;
  const mine = seq;
  waiting = { seq: mine, key, done };
  send({ op: 'viewer', message: { type: 'show', show: { ...show, seq: mine } } });
  setTimeout(() => { if (waiting?.seq === mine) { waiting = null; done(); } }, 4000);
});
for (const group of frames.hello.groups ?? []) {
  for (const view of group.views ?? []) {
    for (let capture = 0; capture < Math.max(1, view.inner); capture += 1) {
      await ask({ view: view.id, capture, infoType: 0, trendSection: 0, detail: -1, pick: 0 }, `${view.id}/${capture}`);
    }
  }
}

const history = Object.values(tree.history ?? {}).sort((a, b) => b.started - a.started);
const lines = [frames.hello, frames.status, frames.panels, ...views.values(), ...(frames.log ? [frames.log] : [])].map((frame) => JSON.stringify(frame));
writeFileSync(outFile, JSON.stringify({ madeAt: Date.now(), frames: lines.join('\n'), history, catalog: tree.catalog ?? null, widget: tree.widget ?? null, status: tree.status ?? null }));
console.log(`${views.size} views of ${frames.hello.folder}, ${history.length} runs: ${outFile}`);
socket.close();
process.exit(0);
