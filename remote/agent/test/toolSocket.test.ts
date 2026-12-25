import { connect, type Socket } from 'node:net';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { SocketHello } from '@towercollect/protocol';
import { someoneListens } from '../src/rules.ts';
import { ToolSocket } from '../src/toolSocket.ts';

const pause = (ms: number) => new Promise((done) => setTimeout(done, ms));

async function listening() {
  const path = `${mkdtempSync(`${tmpdir()}/tc-tool-`)}/remote.sock`;
  const said: string[] = [];
  const socket = new ToolSocket({
    attached: (tool, again) => said.push(`attached ${tool.mode} ${tool.hello.pid}${again ? ' again' : ''}`),
    message: (message) => said.push(`message ${message.type}`),
    gone: (tool, by) => said.push(`gone ${tool.mode} ${tool.hello.pid}${by ? ` for ${by.pid}` : ''}`),
    refused: (hello, by) => said.push(`refused ${hello.mode} ${hello.pid} for ${by.hello.pid}`),
    trouble: (what) => said.push(`trouble ${what}`),
  });
  await socket.listen(path);
  return { path, said, socket };
}

/// A tool as RemoteLink.swift is one: it says hello, and tries again when it is let go.
function tool(path: string, mode: SocketHello['mode'], pid: number, every = 20) {
  let stopped = false;
  let connections = 0;
  let socket: Socket;
  const start = () => {
    if (stopped) return;
    connections += 1;
    socket = connect(path, () => socket.write(JSON.stringify({ type: 'remoteHello', v: 1, pid, mode, folder: 'out/x' }) + '\n'));
    socket.on('error', () => {});
    socket.on('close', () => setTimeout(start, every));
    socket.resume();
  };
  start();
  return { stop() { stopped = true; socket.destroy(); }, say(message: object) { socket.write(JSON.stringify(message) + '\n'); }, get connections() { return connections; } };
}

test('a viewer that will not go away does not take the socket from a capture', async () => {
  const { path, said, socket } = await listening();
  const viewer = tool(path, 'browse', 1);
  await pause(60);
  const capture = tool(path, 'capture', 2);
  await pause(400);
  // Each came once; the viewer, still trying, is refused and that is said once.
  assert.deepEqual(said, ['attached browse 1', 'gone browse 1 for 2', 'attached capture 2', 'refused browse 1 for 2']);
  assert.equal(capture.connections, 1);
  assert.ok(viewer.connections > 4, 'the viewer went on trying');
  // When the capture is over the viewer may have it.
  capture.stop();
  await pause(100);
  assert.deepEqual(said.slice(4), ['gone capture 2', 'attached browse 1']);
  viewer.stop();
  socket.close();
});

test('of two captures the first keeps the socket', async () => {
  const { path, said, socket } = await listening();
  const first = tool(path, 'capture', 1);
  await pause(60);
  const second = tool(path, 'capture', 2);
  await pause(300);
  assert.deepEqual(said, ['attached capture 1', 'refused capture 2 for 1']);
  assert.equal(first.connections, 1);
  first.stop();
  second.stop();
  socket.close();
});

test('another agent looking whether there is one does not disturb the capture', async () => {
  const { path, said, socket } = await listening();
  const capture = tool(path, 'capture', 1);
  await pause(60);
  assert.equal(await someoneListens(path, (at) => connect(at)), true);
  await pause(60);
  assert.deepEqual(said, ['attached capture 1']);
  assert.equal(capture.connections, 1);
  capture.say({ type: 'remoteStatus', status: {} });
  await pause(30);
  assert.deepEqual(said, ['attached capture 1', 'message remoteStatus']);
  capture.stop();
  socket.close();
});

test('the same tool come back is the same tool', async () => {
  const { path, said, socket } = await listening();
  const one = tool(path, 'capture', 7);
  await pause(60);
  one.stop();
  await pause(30);
  const back = tool(path, 'capture', 7);
  await pause(60);
  assert.deepEqual(said, ['attached capture 7', 'gone capture 7', 'attached capture 7 again']);
  back.stop();
  socket.close();
});

test('a line that is not JSON is said and passed over; one before the hello is not heard', async () => {
  const { path, said, socket } = await listening();
  const client = connect(path);
  client.write('{"type":"remoteStatus"}\nnot json\n{"type":"remoteHello","v":1,"pid":3,"mode":"capture","folder":""}\n{"type":"catalog"}\n');
  await pause(60);
  assert.deepEqual(said, ['trouble A line from the capture could not be read: not json', 'attached capture 3', 'message catalog']);
  client.destroy();
  socket.close();
});

test('a second agent started at the same moment does not take the socket from the first', async () => {
  const { path, said, socket } = await listening();
  const capture = tool(path, 'capture', 1);
  await pause(60);
  const second = new ToolSocket({ attached() {}, message() {}, gone() {}, refused() {}, trouble() {} });
  await assert.rejects(second.listen(path), /Another agent is already running/);
  // The first still has its file, and its tool.
  assert.equal(await someoneListens(path, (at) => connect(at)), true);
  await pause(60);
  assert.deepEqual(said, ['attached capture 1']);
  assert.equal(capture.connections, 1);
  capture.stop();
  second.close();
  socket.close();
});
