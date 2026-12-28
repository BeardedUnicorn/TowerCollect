// The Mac app's data, from a line to the agent that a test stands in for.
import { act, renderHook } from '@testing-library/react';
import { expect, test } from 'vitest';
import { branch, type AgentLogLine } from '@towercollect/protocol';
import type { LinkState, MacConnection } from './link';
import { useMacRemote } from './macRemote';

/// The agent's end: what the app watches, and what it is then told.
function aLine() {
  const watched = new Map<string, (value: unknown) => void>(), added = new Map<string, (key: string, value: unknown) => void>();
  let state: (link: LinkState) => void = () => {}, log: (lines: AgentLogLine[]) => void = () => {};
  const connection = {
    state: { up: true } as LinkState,
    onState: (take: (link: LinkState) => void) => { state = take; return () => {}; },
    watch: (path: string, take: (value: unknown) => void) => { watched.set(path, take); return () => {}; },
    added: (path: string, take: (key: string, value: unknown) => void) => { added.set(path, take); return () => {}; },
    onFrame: () => () => {},
    onAgentLog: (take: (lines: AgentLogLine[]) => void) => { log = take; return () => {}; },
    viewer() {},
  } as unknown as MacConnection;
  return { connection, tell: (path: string, value: unknown) => watched.get(path)?.(value), add: (path: string, key: string, value: unknown) => added.get(path)?.(key, value), link: (link: LinkState) => state(link), log: (lines: AgentLogLine[]) => log(lines) };
}

// From 2026-12-25 to 2026-12-27 the catalog was read through a list of its fields that had not the presets' perks.
test('the catalog the agent tells has the perks each upgrade preset names', () => {
  const line = aLine();
  const { result } = renderHook(() => useMacRemote(line.connection));
  act(() => line.tell(branch.catalog, { upgradePresets: ['Farm'], upgradePresetPerks: [{ preset: 'Farm', ban: ['A'], rank: ['B'] }], updatedAt: 1 }));
  expect(result.current.remote.data.catalog?.upgradePresetPerks).toEqual([{ preset: 'Farm', ban: ['A'], rank: ['B'] }]);
});

test('a line lost and found leaves the log and the events once each', () => {
  const line = aLine();
  const { result } = renderHook(() => useMacRemote(line.connection));
  const lines: AgentLogLine[] = [{ at: 1, area: 'agent', text: 'The agent is up' }, { at: 2, area: 'run', text: 'Capturing' }];
  act(() => { line.link({ up: true }); line.log(lines); line.add(branch.events, 'e1', { at: 1, kind: 'battleEnded', title: 'x' }); });
  // What is said after that is added.
  act(() => line.log([{ at: 3, area: 'run', text: 'A new wave' }]));
  expect(result.current.mac.agentLog.map((each) => each.at)).toEqual([1, 2, 3]);
  // The line drops and comes up again: the agent tells all of its log and each event it keeps, as at first.
  act(() => { line.link({ up: false, why: 'the agent on this Mac is not reached' }); line.link({ up: true }); });
  act(() => { line.log([...lines, { at: 3, area: 'run', text: 'A new wave' }]); line.add(branch.events, 'e1', { at: 1, kind: 'battleEnded', title: 'x' }); line.add(branch.events, 'e2', { at: 4, kind: 'battleStarted', title: 'y' }); });
  expect(result.current.mac.agentLog.map((each) => each.at)).toEqual([1, 2, 3]);
  expect(result.current.mac.events.map((each) => each.at)).toEqual([1, 4]);
});
