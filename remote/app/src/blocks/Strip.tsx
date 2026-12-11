import { useEffect, useRef, useState } from 'react';
import type { DashBlock, DashStripRow } from '@towercollect/protocol';
import { chrome } from '../theme';
import { EmptyState } from '../ui';
import { count } from './format';

const names = ['by glyph', 'by vote', 'incomplete', 'no reading', 'skipped'];
const colours = [chrome.live, chrome.paused, chrome.bad, chrome.text3, chrome.rule2];
/// Which state a cell of several waves shows: the worst of them (a wave the game skipped is none).
const rank = (state: number) => (state === 4 ? -1 : state);
const clamp = (state: number) => Math.min(4, Math.max(0, state | 0));

function Row({ row, per, cells }: { row: DashStripRow; per: number; cells: number }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const element = canvas.current;
    const context = element?.getContext?.('2d');
    if (!element || !context) return;
    const scale = window.devicePixelRatio || 1;
    const width = element.clientWidth || 300;
    const height = 22;
    element.width = Math.round(width * scale);
    element.height = Math.round(height * scale);
    context.scale(scale, scale);
    context.clearRect(0, 0, width, height);
    const cell = width / Math.max(1, cells);
    for (let from = 0, index = 0; from < row.states.length; from += per, index++) {
      let worst = row.states[from];
      for (const state of row.states.slice(from, from + per)) if (rank(state) > rank(worst)) worst = state;
      worst = clamp(worst);
      context.fillStyle = colours[worst];
      context.globalAlpha = worst === 3 || worst === 4 ? 0.45 : 1;
      context.fillRect(index * cell, 0, Math.max(1, cell - (cell > 3 ? 1 : 0)), height);
    }
    context.globalAlpha = 1;
  }, [row, per, cells]);

  const counts = [0, 0, 0, 0, 0];
  for (const state of row.states) counts[clamp(state)]++;
  return (
    <div className="strip-row">
      <span className="strip-label">{row.label}</span>
      <canvas ref={canvas} className="strip-cells" />
      <ul className="legend strip-legend">
        {counts.map((count, state) => (state === 4 && count === 0 ? null : (
          <li key={state} style={{ opacity: count === 0 ? 0.4 : 1 }}><i style={{ background: colours[state] }} />{count} {names[state]}</li>
        )))}
      </ul>
    </div>
  );
}

/// A cell to a wave, by how it was read. On a narrow screen a cell is several waves and shows
/// the worst of them.
export function Strip({ block }: { block: DashBlock }) {
  const rows = block.strip ?? [];
  // Measured once the figure is there (the first drawing may have none), and again whenever its
  // width changes, by whatever cause: the phone turned, a fold opened, the fonts come in.
  const [holder, setHolder] = useState<HTMLElement | null>(null);
  const [width, setWidth] = useState(320);
  useEffect(() => {
    if (!holder) return;
    const measure = () => setWidth(holder.clientWidth || 320);
    measure();
    if (typeof ResizeObserver === 'undefined') {
      window.addEventListener('resize', measure);
      return () => window.removeEventListener('resize', measure);
    }
    const watcher = new ResizeObserver(measure);
    watcher.observe(holder);
    return () => watcher.disconnect();
  }, [holder]);
  const span = Math.max(0, ...rows.map((row) => row.states?.length ?? 0));
  if (span === 0) return <EmptyState compact>Not enough readings yet.</EmptyState>;
  // No cell narrower than two pixels.
  const room = Math.max(10, Math.floor(width / 2));
  const per = Math.max(1, Math.ceil(span / room));
  const cells = Math.ceil(span / per);
  return (
    <figure className="card chart" ref={setHolder}>
      <figcaption className="block-title">
        {block.title}: a cell is {per > 1 ? `${per} waves and shows the worst of them` : 'one wave'}
      </figcaption>
      {rows.map((row, index) => <Row key={index} row={{ ...row, states: row.states ?? [] }} per={per} cells={cells} />)}
      <p className="strip-span"><span>wave {count(block.from ?? 0)}</span><span>wave {count(block.to ?? 0)}</span></p>
    </figure>
  );
}
