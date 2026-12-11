// The strip fits its cells to the room it has, measured once it is drawn and again as that changes.

import { act } from 'react';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import type { DashBlock } from '@towercollect/protocol';
import { Strip } from './Strip';

afterEach(() => { cleanup(); vi.unstubAllGlobals(); });

test('the strip is measured when its figure is drawn, and again when its width changes', () => {
  let width = 100;
  const spy = vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockImplementation(() => width);
  const watchers: Array<() => void> = [];
  vi.stubGlobal('ResizeObserver', class {
    constructor(private readonly told: () => void) { watchers.push(() => told()); }
    observe() {}
    disconnect() {}
  });
  try {
    const block = (states: number[]): DashBlock => ({ k: 'strip', title: 'Reading', from: 1, to: states.length, strip: [{ label: 'wave', states }] });
    // Nothing to draw yet: no figure to measure.
    const { rerender } = render(<Strip block={block([])} />);
    expect(screen.getByText('Not enough readings yet.')).toBeTruthy();
    // 200 waves in 100 pixels, no cell narrower than two: four waves to a cell.
    rerender(<Strip block={block(Array(200).fill(0))} />);
    expect(screen.getByText(/a cell is 4 waves/)).toBeTruthy();
    // Wider (the phone turned): two waves to a cell.
    width = 200;
    act(() => { for (const told of watchers) told(); });
    expect(screen.getByText(/a cell is 2 waves/)).toBeTruthy();
  } finally {
    spy.mockRestore();
  }
});
