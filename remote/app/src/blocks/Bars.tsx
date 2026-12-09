import { Bar, BarChart, ResponsiveContainer, XAxis, YAxis } from 'recharts';
import type { DashBar, DashBlock } from '@towercollect/protocol';
import { chrome, colour } from '../theme';
import { plain } from './plain';

interface ShapeProps { x?: number; y?: number; width?: number; height?: number; payload?: DashBar; background?: { x?: number; width?: number } }

/// One bar, with a mark where its baseline is (the mix view: what was seen against the panel).
function Marked({ x = 0, y = 0, width = 0, height = 0, payload, background }: ShapeProps) {
  const left = background?.x ?? x;
  const full = background?.width ?? width;
  const at = left + (full * Math.min(100, Math.max(0, payload?.base ?? 0))) / 100;
  const middle = y + height / 2;
  return (
    <g>
      <rect x={left} y={y + 2} width={full} height={Math.max(0, height - 4)} fill={chrome.rule2} opacity={0.35} rx={3} />
      <rect x={x} y={y + 2} width={Math.max(0, width)} height={Math.max(0, height - 4)} fill={colour(payload?.c)} rx={3} />
      <path d={`M${at} ${middle - 7} L${at + 5} ${middle} L${at} ${middle + 7} L${at - 5} ${middle} Z`} fill={chrome.text} stroke={chrome.canvas} strokeWidth={1} />
    </g>
  );
}

/// A bar to an entry, in percent, with a mark at its baseline.
export function Bars({ block }: { block: DashBlock }) {
  const bars = block.bars ?? [];
  return (
    <figure className="card chart">
      {block.title && <figcaption className="block-title">{plain(block.title)}</figcaption>}
      <div className="bars">
        <div className="bars-plot" style={{ height: bars.length * 30 + 8 }}>
          <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 220, height: 200 }}>
            <BarChart data={bars} layout="vertical" margin={{ top: 4, right: 6, bottom: 4, left: 0 }} barCategoryGap={4}>
              <XAxis type="number" domain={[0, 100]} hide />
              <YAxis
                type="category" dataKey="name" width={78} tickLine={false} axisLine={false} interval={0}
                tick={(props: { x?: number | string; y?: number | string; payload?: { value?: unknown }; index?: number }) => (
                  <text x={2} y={Number(props.y ?? 0)} dy={4} fill={colour(bars[props.index ?? 0]?.c)} fontSize={12}>{String(props.payload?.value ?? '')}</text>
                )}
              />
              <Bar dataKey="cur" isAnimationActive={false} background={{ fill: 'transparent' }} shape={(props: unknown) => <Marked {...(props as ShapeProps)} />} />
            </BarChart>
          </ResponsiveContainer>
        </div>
        <ul className="bars-figures">
          {bars.map((bar, index) => (
            <li key={index}><b>{bar.cur.toFixed(1)}</b><span>/{bar.base.toFixed(1)}</span></li>
          ))}
        </ul>
      </div>
      {block.note && <p className="note">{plain(block.note)}</p>}
    </figure>
  );
}
