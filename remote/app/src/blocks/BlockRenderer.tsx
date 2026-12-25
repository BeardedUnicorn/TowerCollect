// The pieces of a dashboard view (Swift's `DashBlock`), drawn one under another.

import type { DashBlock } from '@towercollect/protocol';
import { Bars } from './Bars';
import { Cards } from './Cards';
import { Chart, type Slicing } from './Chart';
import { Sections } from './Sections';
import { Spans } from './Spans';
import { Strip } from './Strip';
import { Table } from './Table';
import { plain, plainSpans } from './plain';

export interface Picking { picked: number; onPick: (row: number) => void }

/// `slicing` is for the Mac app's dashboard, whose graphs by wave can be cut to a range of waves
/// (Chart.tsx); the phone gives none. `open` is the Mac app's too: what a phone keeps folded for
/// want of room (the sections of the STATS list) is open there from the start.
export function Block({ block, picking, slicing, open }: { block: DashBlock; picking?: Picking; slicing?: Slicing; open?: boolean }) {
  switch (block.k) {
    case 'text': {
      // A line that was only key hints for the terminal is not drawn at all.
      const spans = plainSpans(block.spans);
      return spans.some((span) => span.t.trim() !== '') ? <p className="block-text"><Spans spans={spans} /></p> : null;
    }
    case 'chart':
      return <Chart block={block} slicing={slicing} />;
    case 'table':
      return block.table ? (
        <div className="card block-table">
          {block.title && <p className="block-title">{plain(block.title)}</p>}
          <Table table={block.table} onPick={picking?.onPick} picked={picking?.picked} />
        </div>
      ) : null;
    case 'bars':
      return <Bars block={block} />;
    case 'strip':
      return <Strip block={block} />;
    case 'sections':
      return <Sections block={block} open={open} />;
    case 'cards':
      return <Cards block={block} />;
    case 'row':
      // Side by side where there is room; one under the other on a phone held upright.
      return (
        <div className="block-row">
          {(block.children ?? []).map((child, index) => <div key={index}><Block block={child} picking={picking} slicing={slicing} open={open} /></div>)}
        </div>
      );
    default:
      return null;
  }
}

export function BlockRenderer({ blocks, picking, slicing, open }: { blocks: DashBlock[]; picking?: Picking; slicing?: Slicing; open?: boolean }) {
  return <div className="blocks">{(blocks ?? []).map((block, index) => <Block key={index} block={block} picking={picking} slicing={slicing} open={open} />)}</div>;
}

/// Whether any of the blocks is a graph by wave, which a range of waves cuts.
export function hasGraphByWave(blocks: DashBlock[] | undefined): boolean {
  return (blocks ?? []).some((block) => (block.k === 'chart' && !block.x) || hasGraphByWave(block.children));
}
