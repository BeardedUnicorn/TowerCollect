import { chrome } from '../theme';
import { CartesianGrid, Line, LineChart, ReferenceLine, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import type { DashBlock } from '@towercollect/protocol';
import { EmptyState } from '../ui';
import { colour } from '../theme';
import { abbreviated, count } from './format';
import { plain } from './plain';

/// A line chart of the block's series: by wave, or by what `x` names.
export function Chart({ block }: { block: DashBlock }) {
  const series = block.series ?? [];
  const noun = block.x || 'wave';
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
  const data = [...rows.values()].sort((a, b) => a.x - b.x);
  const percent = block.y === 'percent';
  const hidden = block.y === 'hidden';
  const from = block.from ?? data[0]?.x ?? 0;
  const to = block.to ?? data[data.length - 1]?.x ?? 1;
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
    <figure className="card chart">
      {block.title && <figcaption className="block-title">{plain(block.title)}</figcaption>}
      <ul className="legend">
        {series.map((each, index) => (
          <li key={index}><i style={{ background: colour(each.c) }} />{each.name}{latest(each.pts) != null && !saysIt(each.name, latest(each.pts)!) && <b>{said(latest(each.pts)!)}</b>}</li>
        ))}
      </ul>
      {data.length === 0 ? (
        <EmptyState compact>Not enough readings yet.</EmptyState>
      ) : (
        <div className="plot">
          <ResponsiveContainer width="100%" height="100%" minWidth={0} initialDimension={{ width: 320, height: 240 }}>
            <LineChart data={data} margin={{ top: 6, right: 10, bottom: 0, left: 0 }}>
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
              <Tooltip
                isAnimationActive={false} cursor={{ stroke: chrome.text3, strokeDasharray: '3 3' }}
                contentStyle={{ background: chrome.surface3, border: `1px solid ${chrome.rule2}`, borderRadius: 12, fontSize: 12 }}
                labelStyle={{ color: chrome.text2 }} labelFormatter={(x) => `${noun} ${count(Number(x))}`}
                formatter={(value, key) => {
                  const each = series[Number(String(key).slice(1))];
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
