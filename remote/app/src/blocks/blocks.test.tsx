// Every frame of the kept stream the Swift tests and these share is read, and every view's blocks
// are drawn. A shape that changes in Swift and not here fails here.

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import type { DashBlock } from '@towercollect/protocol';
import { readFixture } from '../fixtureFrames';
import { BlockRenderer, hasGraphByWave } from './BlockRenderer';
import { abbreviated } from './format';

// (Run from remote/app: pnpm test.)
const path = resolve(process.cwd(), '../protocol/fixtures/play320.ndjson');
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

  it('opens the first section of STATS alone, and every one of them where it is told to', () => {
    const sections = frames.views.flatMap((view) => everyBlock(view.blocks)).find((block) => block.k === 'sections');
    expect((sections?.sections ?? []).length).toBeGreaterThan(1);
    const open = (container: HTMLElement) => container.querySelectorAll('.section .fold.open').length;
    // A phone has the room for one; the Mac's window for the list.
    expect(open(render(<BlockRenderer blocks={[sections!]} />).container)).toBe(1);
    cleanup();
    expect(open(render(<BlockRenderer blocks={[sections!]} open />).container)).toBe(sections!.sections!.length);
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

it('a graph by wave can be cut to a range of waves; one by battle, and the phone\'s, cannot', () => {
  const byWave: DashBlock = { k: 'chart', title: 'Enemies added per wave', series: [{ name: 'added', c: 'accent', pts: [[1, 4], [50, 9], [100, 12], [150, 20]] }], from: 1, to: 150 };
  const byBattle: DashBlock = { ...byWave, x: 'battle' };
  expect(hasGraphByWave([byWave])).toBe(true);
  expect(hasGraphByWave([{ k: 'row', children: [{ k: 'text' }, byWave] }])).toBe(true);
  expect(hasGraphByWave([byBattle, { k: 'table' }])).toBe(false);
  expect(hasGraphByWave(undefined)).toBe(false);
  const slicing = { range: { from: 40, to: 120 }, onSlice: () => {} };
  const mac = render(<BlockRenderer blocks={[byWave, byBattle]} slicing={slicing} />);
  const charts = [...mac.container.querySelectorAll('figure.chart')];
  expect(charts.map((chart) => chart.classList.contains('sliceable'))).toEqual([true, false]);
  cleanup();
  // With no range to cut by (the phone), a graph is as it always was.
  const phone = render(<BlockRenderer blocks={[byWave]} />);
  expect(phone.container.querySelector('figure.chart.sliceable')).toBeNull();
});

it('what follows some rows has a column of its own, in the head and in every row', async () => {
  const { Table } = await import('./Table');
  const cols = [{ title: 'wave', w: 6, right: true }, { title: 'secs', w: 6, right: true }];
  const cells = [{ t: '5684' }, { t: '9.7' }];
  const wide = (tail?: Array<{ t: string; c?: string }>) => render(<Table table={{ cols, rows: [{ cells }, { cells, tail }], keep: 'head' }} />).container;
  const marked = wide([{ t: '  \u2717 incomplete', c: 'bad' }]);
  expect([...marked.querySelectorAll('tr')].map((row) => row.children.length)).toEqual([3, 3, 3]);
  expect(marked.querySelector('td.tail:last-child')).not.toBeNull();
  // With none there is no column for it.
  expect([...wide().querySelectorAll('tr')].map((row) => row.children.length)).toEqual([2, 2, 2]);
});
