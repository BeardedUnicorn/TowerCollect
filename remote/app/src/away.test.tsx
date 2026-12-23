// What is said on coming back, and when nothing is.

import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import type { RemoteEvent, RunSummary } from '@towercollect/protocol';
import { AwayCard } from './AwayCard';
import { awayLeast, awayReport, useAway } from './away';
import { writeKept } from './mac/kept';

const hour = 3_600_000, base = 1_800_000_000_000;
const battle = (id: number, lastAt: number, more: object = {}) => ({ id, tier: 7, firstWave: 1, lastWave: 2000 + id, rows: 9, skipped: 0, began: lastAt - 4 * hour, lastAt, gems: 5, upgradeLevels: 0, upgradeCost: 0, coinsValue: 1e9, cellsValue: 500, endedAt: 2000 + id, ...more });
const run = (battles: object[], live = false) => ({ id: 'r', folders: ['r'], started: base, lastAt: base, battles, restarts: 0, live }) as unknown as RunSummary;
const event = (at: number, kind: string, more: object = {}): RemoteEvent => ({ at, kind, title: kind, ...more });

afterEach(() => { cleanup(); window.localStorage.clear(); vi.useRealTimers(); });

test('the battles that ended while away are counted, and neither one before nor the one in hand', () => {
  const history = [run([battle(1, base - hour), battle(2, base + hour), battle(3, base + 5 * hour), battle(4, base + 6 * hour, { endedAt: null })], true)];
  expect(awayReport({ from: base, to: base + 8 * hour }, history, [])).toMatchObject({ battles: 2, coins: 2e9, cells: 1000, gems: 10, best: { wave: 2003, tier: 7 }, trouble: [] });
});

test('what went wrong is said in a sentence each, and a stretch with nothing in it is not told of', () => {
  const events = [event(base + 1, 'relaunched', { reason: 'crash' }), event(base + 2, 'relaunched', { reason: 'recognition' }), event(base + 3, 'relaunched', { reason: 'recognition' }), event(base + 4, 'slept', { seconds: 600 }), event(base - 4, 'batteryLow')];
  expect(awayReport({ from: base, to: base + hour }, [], events)?.trouble).toEqual([
    'The capture stopped and was started again once.', 'Text recognition went out: the capture was started again twice for it.', 'The Mac slept for 10m.',
  ]);
  expect(awayReport({ from: base, to: base + hour }, [], [event(base + 1, 'battleStarted')])).toBeNull();
  // A battle started without the preset it was asked for with is said as the tool said it (2026-12-23).
  expect(awayReport({ from: base, to: base + hour }, [], [event(base + 1, 'presetNotSet', { title: 'The card preset Push was not set, and the one in use stays' })])?.trouble).toEqual([
    'The card preset Push was not set, and the one in use stays.',
  ]);
});

function Probe({ history }: { history: RunSummary[] }) {
  const { report, dismiss } = useAway(history, []);
  return report ? <AwayCard report={report} onHistory={() => {}} onDismiss={dismiss} /> : null;
}

test('it is told after two hours, once, and not again when dismissed', () => {
  vi.useFakeTimers({ now: base + 8 * hour });
  const history = [run([battle(1, base + 7 * hour)])];
  // The first opening there is has nothing before it to be away since.
  const first = render(<Probe history={history} />);
  expect(screen.queryByText('While you were away')).toBeNull();
  first.unmount();
  writeKept('seen', base + 8 * hour - awayLeast);
  const second = render(<Probe history={history} />);
  expect(screen.getByText('While you were away')).toBeTruthy();
  expect(screen.getByText('Nothing went wrong.')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Got it' }));
  expect(screen.queryByText('While you were away')).toBeNull();
  second.unmount();
  render(<Probe history={history} />);
  expect(screen.queryByText('While you were away')).toBeNull();
});

test('a window left open tells it at the first touch after two hours', () => {
  vi.useFakeTimers({ now: base });
  const history = [run([battle(1, base + hour)])];
  render(<Probe history={history} />);
  vi.setSystemTime(base + 3 * hour);
  act(() => { window.dispatchEvent(new Event('pointermove')); });
  expect(screen.getByText('While you were away')).toBeTruthy();
});
