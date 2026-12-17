import { useRef, useState } from 'react';
import { chrome } from '../theme';
import { CartesianGrid, Line, LineChart, ReferenceArea, ReferenceLine, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import type { DashBlock } from '@towercollect/protocol';
import { EmptyState } from '../ui';
import { colour } from '../theme';
import { abbreviated, count } from './format';
import { plain } from './plain';

/// Cutting the graphs by wave to a range of waves: the range in use (null for every wave), and
/// what is told when a range is dragged on a graph, or let go (null). The Mac app's dashboard
/// gives it; with none a graph is as it always was.
export interface Slicing {
  range: { from: number; to: number } | null;
  onSlice: (range: { from: number; to: number } | null) => void;
}

/// A line chart of the block's series: by wave, or by what `x` names.
///
/// With `slicing`, a graph by wave is drawn over the range's waves alone, and a drag across it
/// makes a range of the waves dragged over (a double-click lets it go). The points in hand are cut
/// to the range here, so the cut is seen at once; the tool then sends the range's own points, as
/// many as the whole battle had, and those are already inside it.
export function Chart({ block, slicing }: { block: DashBlock; slicing?: Slicing }) {
  const series = block.series ?? [];
  const noun = block.x || 'wave';
  const cut = slicing && !block.x ? slicing : undefined;
  const range = cut?.range ?? null;
  // A drag in hand: the wave it began at, and the one the pointer is over. The chart calls its
  // handlers a frame after the pointer's events, so a quick drag's press, move and release can all
  // be heard before this is drawn again: what they go by is kept beside what is drawn.
  const [drag, setDragDrawn] = useState<{ a: number; b: number } | null>(null);
  const dragNow = useRef<{ a: number; b: number } | null>(null);
  const setDrag = (next: { a: number; b: number } | null) => { dragNow.current = next; setDragDrawn(next); };
  // The series need not share their x's: one row to an x, a column to a series.
  const rows = new Map<number, Record<string, number>>();
  series.forEach((each, index) => {
    for (const [x, value] of each.pts ?? []) {
      if (!Number.isFinite(x) || !Number.isFinite(value)) continue;
      let row = rows.get(x);
      if (!row) rows.set(x, (row = { x }));
      row['s' + index] = value;
    }
  });
  const every = [...rows.values()].sort((a, b) => a.x - b.x);
  const inRange = range ? every.filter((row) => row.x >= range.from && row.x <= range.to) : every;
  // (A range with none of the graph's waves in it is another battle's: the graph is drawn whole.)
  const data = inRange.length > 0 ? inRange : every;
  const cutTo = range && inRange.length > 0 ? range : null;
  const percent = block.y === 'percent';
  const hidden = block.y === 'hidden';
  const from = cutTo ? Math.max(cutTo.from, block.from ?? cutTo.from) : block.from ?? data[0]?.x ?? 0;
  const to = cutTo ? Math.min(cutTo.to, block.to ?? cutTo.to) : block.to ?? data[data.length - 1]?.x ?? 1;
  // The wave under the pointer, as the chart says it (the nearest point's).
  const waveAt = (state: { activeLabel?: string | number } | null | undefined) => {
    const wave = Number(state?.activeLabel);
    return state?.activeLabel != null && Number.isFinite(wave) ? wave : null;
  };
  const dragged = drag ? [Math.min(drag.a, drag.b), Math.max(drag.a, drag.b)] : null;
  const dots = data.length <= 2;
  // Shares that all lie low are drawn to a round figure over the greatest, so their changes can be
  // seen: four lines under 15% on an axis to 100% are four flat lines at its foot.
  const most = Math.max(0, ...series.flatMap((each) => (each.pts ?? []).map(([, value]) => value).filter((value) => Number.isFinite(value))));
  const top = [5, 10, 20, 25, 40, 50, 75].find((round) => round >= most * 1.15) ?? 100;
  // Each series' newest value, beside its name: what the line has come to, without the pointer.
  const latest = (points: number[][] | undefined) => [...(points ?? [])].reverse().find(([x, value]) => Number.isFinite(x) && Number.isFinite(value))?.[1];
  const said = (value: number) => (percent ? `${Number.isInteger(value) ? value : value.toFixed(1)}%` : abbreviated(value));
  // A name that says the value itself ("Fast 14%", "elites 3%"), or its first and last ("Speed
  // 1.60→1.73", a line drawn over its own range), is not followed by it again.
  const saysIt = (name: string, value: number) => name.includes('→')
    || (name.match(/\d+(\.\d+)?/g) ?? []).some((written) => Number(written) === Number(value.toFixed((written.split('.')[1] ?? '').length)));

  return (
    <figure className={'card chart' + (cut ? ' sliceable' : '')}>
      {block.title && <figcaption className="block-title">{plain(block.title)}</figcaption>}
      <ul className="legend">
        {series.map((each, index) => (
          <li key={index}><i style={{ background: colour(each.c) }} />{each.name}{latest(each.pts) != null && !saysIt(each.name, latest(each.pts)!) && <b>{said(latest(each.pts)!)}</b>}</li>
        ))}
      </ul>
      {data.length === 0 ? (
        <EmptyState compact>Not enough readings yet.</EmptyState>
      ) : (
        <div
          className={'plot' + (drag ? ' dragging' : '')}
          title={cut ? (range ? 'Drag across for a narrower range of waves; double-click for every wave' : 'Drag across to see only those waves, in every graph of the battle') : undefined}
          onDoubleClick={cut && range ? () => cut.onSlice(null) : undefined}
        >
          <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 320, height: 240 }}>
            <LineChart
              data={data} margin={{ top: 6, right: 10, bottom: 0, left: 0 }}
              {...(cut ? {
                onMouseDown: (state: { activeLabel?: string | number }) => { const wave = waveAt(state); if (wave != null) setDrag({ a: wave, b: wave }); },
                onMouseMove: (state: { activeLabel?: string | number }) => { const wave = waveAt(state), drag = dragNow.current; if (drag && wave != null && wave !== drag.b) setDrag({ a: drag.a, b: wave }); },
                onMouseUp: (state: { activeLabel?: string | number }) => {
                  const drag = dragNow.current;
                  if (!drag) return;
                  setDrag(null);
                  // (Where the pointer is let go is the range's other end, whether or not a move was heard on the way.)
                  const end = waveAt(state) ?? drag.b;
                  const from = Math.round(Math.min(drag.a, end)), to = Math.round(Math.max(drag.a, end));
                  // (A press and release on one wave is a click, and no range.)
                  if (to > from) cut.onSlice({ from, to });
                },
                onMouseLeave: () => setDrag(null),
              } : {})}
            >
              <CartesianGrid stroke={chrome.line} vertical={false} />
              <XAxis
                dataKey="x" type="number" domain={[from, Math.max(to, from + 1)]} allowDecimals={false} tickCount={5}
                tick={{ fill: chrome.text2, fontSize: 12 }} stroke={chrome.rule2} tickLine={false} tickFormatter={(value: number) => count(value)}
              />
              <YAxis
                hide={hidden} width={hidden ? 0 : 44} domain={percent ? [0, top] : block.zero ? [0, 'auto'] : ['auto', 'auto']}
                tickFormatter={(value: number) => (percent ? `${Math.round(value)}%` : abbreviated(value))}
                tick={{ fill: chrome.text2, fontSize: 12 }} stroke={chrome.rule} tickLine={false} axisLine={false}
              />
              {block.zero && !percent && <ReferenceLine y={0} stroke={chrome.rule2} />}
              {dragged && dragged[1] > dragged[0] && <ReferenceArea x1={dragged[0]} x2={dragged[1]} fill={chrome.info} fillOpacity={0.16} stroke={chrome.info} strokeOpacity={0.5} ifOverflow="hidden" />}
              <Tooltip
                isAnimationActive={false} cursor={{ stroke: chrome.text3, strokeDasharray: '3 3' }}
                contentStyle={{ background: chrome.surface3, border: `1px solid ${chrome.rule2}`, borderRadius: 12, fontSize: 12 }}
                labelStyle={{ color: chrome.text2 }} labelFormatter={(x) => `${noun} ${count(Number(x))}`}
                formatter={(value, key) => {
                  const each = series[Number(String(key).slice(1))];
                  // (A line drawn over its own range has no axis: its height is of that range, no figure of the
                  // game's. Its name says what it goes from and to.)
                  if (hidden) return [each?.name ?? '', null as unknown as string];
                  const figure = typeof value === 'number' ? (percent ? `${value.toFixed(1)}%` : abbreviated(value)) : String(value);
                  return [figure, each?.name ?? ''];
                }}
              />
              {series.map((each, index) => (
                <Line
                  key={index} dataKey={'s' + index} type="linear" stroke={colour(each.c)} strokeWidth={2} connectNulls
                  dot={dots ? { r: 3, fill: colour(each.c) } : false} activeDot={{ r: 3 }} isAnimationActive={false}
                />
              ))}
            </LineChart>
          </ResponsiveContainer>
        </div>
      )}
      {data.length > 0 && <p className="axis-note">{noun}</p>}
    </figure>
  );
}
