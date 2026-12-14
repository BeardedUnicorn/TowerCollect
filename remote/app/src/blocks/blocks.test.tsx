// Every frame of the kept stream the Swift and Go tests share is read, and every view's blocks
// are drawn. A shape that changes in Swift and not here fails here.

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import type { DashBlock } from '@towercollect/protocol';
import { readFixture } from '../fixtureFrames';
import { BlockRenderer } from './BlockRenderer';
import { abbreviated } from './format';

// (Run from remote/app: pnpm test.)
const path = resolve(process.cwd(), '../../dashboard/testdata/play320.ndjson');
const text = readFileSync(path, 'utf8');
const kinds = new Set(['text', 'chart', 'table', 'bars', 'strip', 'sections', 'cards', 'row']);

function everyBlock(blocks: DashBlock[]): DashBlock[] {
  return blocks.flatMap((block) => [block, ...everyBlock(block.children ?? [])]);
}

afterEach(cleanup);

describe('the kept stream of frames', () => {
  it('is JSON, a frame to a line', () => {
    const lines = text.split('\n').filter((line) => line.trim());
    expect(lines.length).toBeGreaterThan(10);
    for (const line of lines) expect(() => JSON.parse(line)).not.toThrow();
  });

  const frames = readFixture(text);

  it('says hello with every view it then sends', () => {
    const ids = frames.hello.groups.flatMap((group) => group.views.map((view) => view.id));
    expect(ids.length).toBe(21);
    for (const id of ids) expect(frames.views.some((view) => view.show.view === id)).toBe(true);
  });

  it('has only kinds of block the app draws', () => {
    for (const view of frames.views) for (const block of everyBlock(view.blocks)) expect(kinds.has(block.k)).toBe(true);
  });

  for (const view of frames.views) {
    it(`draws view ${view.show.view}, graph ${view.show.capture}`, () => {
      const { container } = render(<BlockRenderer blocks={view.blocks} picking={{ picked: 0, onPick: () => {} }} />);
      expect(container.querySelector('.blocks')).not.toBeNull();
      const drawn = everyBlock(view.blocks);
      for (const block of drawn.filter((each) => each.k === 'chart')) {
        for (const series of block.series ?? []) expect(container.textContent).toContain(series.name);
      }
      for (const block of drawn.filter((each) => each.k === 'sections')) {
        for (const section of block.sections ?? []) expect(container.textContent).toContain(section.name);
      }
      for (const block of drawn.filter((each) => each.k === 'table')) {
        expect(container.querySelectorAll('tbody tr').length + container.querySelectorAll('.empty').length).toBeGreaterThan(0);
      }
    });
  }
});

describe('abbreviated', () => {
  it('writes a figure in few characters', () => {
    expect(abbreviated(950)).toBe('950');
    expect(abbreviated(1200)).toBe('1.2K');
    expect(abbreviated(3_400_000)).toBe('3.4M');
    // What rounds to a thousand of its letter is the next letter's.
    expect(abbreviated(999_960)).toBe('1M');
    expect(abbreviated(999.6)).toBe('1K');
    expect(abbreviated(-999_960)).toBe('-1M');
    expect(abbreviated(0.5)).toBe('0.5');
  });
});

it('draws coins gold and gems violet in a table, whatever the tool coloured them for a terminal', async () => {
  const { hueOf } = await import('./Table');
  expect(hueOf(' coins ')).toBe('coins');
  expect(hueOf('coins an hour')).toBe('coins');
  expect(hueOf('coins/h')).toBe('coins');
  expect(hueOf('gems')).toBe('gems');
  expect(hueOf('cells')).toBeUndefined();
  expect(hueOf('Coins/Coins Earned')).toBeUndefined();
});
