import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { macLinkVersion, type FromMac, type ToMac } from '@towercollect/protocol';
import { MacConnection } from './link';

/// The agent's end of the line: what it was sent, and what it says.
class FakeSocket {
  static OPEN = 1;
  static last: FakeSocket;
  readyState = 1;
  sent: FromMac[] = [];
  onopen: (() => void) | null = null;
  onmessage: ((event: { data: string }) => void) | null = null;
  onclose: (() => void) | null = null;
  onerror: (() => void) | null = null;
  constructor() { FakeSocket.last = this; }
  send(text: string) { this.sent.push(JSON.parse(text) as FromMac); }
  close() {}
  say(message: ToMac) { this.onmessage?.({ data: JSON.stringify(message) }); }
}

describe('what the Mac app asks the agent of one battle', () => {
  beforeEach(() => { vi.useFakeTimers(); vi.stubGlobal('WebSocket', FakeSocket); });
  afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals(); });
  const linked = async () => {
    const connection = new MacConnection(async () => ({ port: 1, token: 't', pid: 1, v: macLinkVersion }));
    connection.start();
    await vi.advanceTimersByTimeAsync(0);
    FakeSocket.last.onopen?.();
    FakeSocket.last.say({ op: 'welcome', v: macLinkVersion, now: 0 });
    return { connection, socket: FakeSocket.last };
  };

  it('is answered with its causes, or with why there are none, each question its own', async () => {
    const { connection, socket } = await linked();
    const first = connection.causes('a', 1), second = connection.causes('b', 2);
    const asked = socket.sent.filter((each) => each.op === 'ask');
    expect(asked).toMatchObject([{ what: 'causes', run: 'a', battle: 1 }, { what: 'causes', run: 'b', battle: 2 }]);
    socket.say({ op: 'answer', rid: asked[1].rid, why: 'that battle is not among the runs the agent knows' });
    socket.say({ op: 'answer', rid: asked[0].rid, value: { run: 'a' } });
    expect(await first).toEqual({ causes: { run: 'a' } });
    expect(await second).toEqual({ why: 'that battle is not among the runs the agent knows' });
    connection.close();
  });

  it('is not waited for without end: an older agent lets it go by, and one may go away', async () => {
    const { connection, socket } = await linked();
    const never = connection.causes('a', 1);
    await vi.advanceTimersByTimeAsync(45_000);
    expect(await never).toMatchObject({ why: expect.stringContaining('has not answered') });
    const cut = connection.causes('a', 1);
    socket.onclose?.();
    expect(await cut).toEqual({ why: 'The agent went away before it answered.' });
    expect(await connection.causes('a', 1)).toMatchObject({ why: expect.stringContaining('not reached') });
    connection.close();
  });
});
