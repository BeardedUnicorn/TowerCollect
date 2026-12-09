// The pieces of a dashboard view (Swift's `DashBlock`), drawn one under another. The terminal
// dashboard draws the same pieces in characters (dashboard/internal/ui/blocks.go).

import type { DashBlock } from '@towercollect/protocol';
import { Bars } from './Bars';
import { Chart } from './Chart';
import { Sections } from './Sections';
import { Spans } from './Spans';
import { Strip } from './Strip';
import { Table } from './Table';

export interface Picking { picked: number; onPick: (row: number) => void }

export function Block({ block, picking }: { block: DashBlock; picking?: Picking }) {
  switch (block.k) {
    case 'text':
      return <p className="block-text"><Spans spans={block.spans} /></p>;
    case 'chart':
      return <Chart block={block} />;
    case 'table':
      return block.table ? (
        <div>
          {block.title && <p className="block-title">{block.title}</p>}
          <Table table={block.table} onPick={picking?.onPick} picked={picking?.picked} />
        </div>
      ) : null;
    case 'bars':
      return <Bars block={block} />;
    case 'strip':
      return <Strip block={block} />;
    case 'sections':
      return <Sections block={block} />;
    case 'row':
      // Side by side where there is room; one under the other on a phone held upright.
      return (
        <div className="block-row">
          {(block.children ?? []).map((child, index) => <div key={index}><Block block={child} picking={picking} /></div>)}
        </div>
      );
    default:
      return null;
  }
}

export function BlockRenderer({ blocks, picking }: { blocks: DashBlock[]; picking?: Picking }) {
  return <div className="blocks">{(blocks ?? []).map((block, index) => <Block key={index} block={block} picking={picking} />)}</div>;
}
