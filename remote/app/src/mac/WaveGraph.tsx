// A graph of many battles' lines by the wave, and one of a dot to a battle: what Performance is drawn
// with. They are drawn here and not with the chart library: a hundred lines and more in five graphs are
// lit together as the pointer moves, so what does not change (every line) is drawn once and kept, and only
// the one lit is drawn again.

import { memo, useEffect, useId, useMemo, useRef, useState, type PointerEvent, type ReactNode } from 'react';
import { count } from '../blocks/format';
import { chrome } from '../theme';
import { EmptyState } from '../ui';
import { valueAt, type Points } from './likeRuns';

/// `end` is what stands at the line's last point: which battle it is.
export interface Line { id: string; points: Points; colour: string; newest?: boolean; end?: string }
/// The battle lit, and the wave the pointer is at (null where it is lit from the list or a dot).
export interface Lit { id: string; wave: number | null }
export interface Waves { from: number; to: number }
/// A wave marked on the pinned battle's line: a perk taken there that moves this graph.
export interface Mark { wave: number; name: string }

const left = 52, right = 12, top = 8, bottom = 22;
/// The pinned battle's line, among the greys of the others.
export const pinnedColour = '#ffa65c';

/// The width a graph has, as the window is made wider and narrower.
function useWidth(first = 560) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(first);
  useEffect(() => {
    const element = box.current;
    if (!element) return;
    const look = () => { if (element.clientWidth > 0) setWidth(element.clientWidth); };
    look();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(look);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  return { box, width };
}

/// Round figures from nought (or from `low`) to `high`, four or five of them.
export function ticksOf(low: number, high: number, about = 4): number[] {
  if (!(high > low)) return [low];
  const rough = (high - low) / about, size = 10 ** Math.floor(Math.log10(rough));
  const step = [1, 2, 2.5, 5, 10].map((each) => each * size).find((each) => each >= rough) ?? 10 * size;
  const ticks: number[] = [];
  for (let at = Math.ceil(low / step); at * step <= high * (1 + 1e-9); at += 1) ticks.push(at * step);
  return ticks;
}

export interface Scale { at: (value: number) => number; ticks: number[] }

/// A figure's height on the graph. On a scale of tens (`log`) a nought stands at the foot: the tower's
/// health goes to it in a battle's last waves, and has no place on such a scale of its own.
export function scaleOf(values: number[], log: boolean, height: number): Scale {
  const most = Math.max(0, ...values);
  const y = (part: number) => top + (height - top - bottom) * (1 - Math.min(1, Math.max(0, part)));
  if (!log || most <= 0) {
    const high = most > 0 ? most * 1.06 : 1;
    return { at: (value) => y(value / high), ticks: ticksOf(0, high) };
  }
  const least = Math.max(most / 1e7, Math.min(...values.filter((value) => value > 0)));
  const from = Math.floor(Math.log10(least)), to = Math.max(from + 1, Math.log10(most * 1.15));
  const every = Math.max(1, Math.ceil((to - from) / 5));
  const ticks: number[] = [];
  for (let power = from; power <= to; power += every) ticks.push(10 ** power);
  return { at: (value) => (value > 0 ? y((Math.log10(value) - from) / (to - from)) : y(0)), ticks };
}

function pathOf(points: Points, x: (wave: number) => number, y: (value: number) => number): string {
  let path = '', down = false;
  for (const [wave, value] of points) {
    if (value == null) { down = false; continue; }
    path += `${down ? 'L' : 'M'}${x(wave).toFixed(1)} ${y(value).toFixed(1)}`;
    down = true;
  }
  return path;
}

/// Every line, drawn once for as long as the lines and the size are the same.
const AllLines = memo(function AllLines({ lines, x, y }: { lines: Line[]; x: (wave: number) => number; y: (value: number) => number }) {
  return <>{lines.map((line) => <path key={line.id} d={pathOf(line.points, x, y)} fill="none" stroke={line.colour} strokeWidth={line.newest ? 2.5 : 1.25} strokeLinejoin="round" strokeLinecap="round" />)}</>;
});

/// The battles' lines by the wave. The line nearest the pointer is lit here and in every graph beside it; a
/// click pins its battle, and a drag across cuts them all to the waves dragged over. With a battle pinned it is
/// the one lit wherever the pointer is, with its perks marked and the waves set against each other shaded.
export function WaveGraph({ title, note, aside, lines, waves, log = false, said, lit, pinned = null, marks = [], bands = [], onLit, onPick, onRange, tip, empty, plainLit = false }: {
  title: string; note?: ReactNode; aside?: ReactNode; lines: Line[]; waves: Waves; log?: boolean;
  /// The lit line keeps its colour and the others are not dimmed: of two there is nothing to pick out.
  plainLit?: boolean;
  /// How a figure is written.
  said: (value: number) => string;
  lit: Lit | null; pinned?: string | null; marks?: Mark[]; bands?: Waves[]; onLit: (lit: Lit | null) => void; onPick: (id: string) => void;
  onRange: (range: Waves) => void;
  /// What is said of the battle the pointer is at.
  tip: (id: string, wave: number) => ReactNode;
  empty: ReactNode;
}) {
  const { box, width } = useWidth();
  const height = 210, clip = useId();
  const [here, setHere] = useState<{ x: number; y: number } | null>(null);
  const drag = useRef<{ from: number; moved: boolean } | null>(null);
  const [dragged, setDragged] = useState<[number, number] | null>(null);
  const shown = useMemo(() => lines.filter((line) => line.points.some(([, value]) => value != null)), [lines]);
  const { x, y } = useMemo(() => {
    const values = shown.flatMap((line) => line.points.filter(([wave, value]) => value != null && wave >= waves.from && wave <= waves.to).map(([, value]) => value!));
    const across = (wave: number) => left + ((width - left - right) * (wave - waves.from)) / Math.max(1, waves.to - waves.from);
    return { x: across, y: scaleOf(values, log, height) };
  }, [shown, waves.from, waves.to, width, log]);
  const waveAt = (px: number) => Math.round(Math.min(waves.to, Math.max(waves.from, waves.from + ((px - left) / (width - left - right)) * (waves.to - waves.from))));

  const place = (event: PointerEvent<SVGSVGElement>) => {
    const bounds = event.currentTarget.getBoundingClientRect();
    return { x: event.clientX - bounds.left, y: event.clientY - bounds.top };
  };
  const nearest = (at: { x: number; y: number }, among = shown): Lit | null => {
    const wave = waveAt(at.x);
    let found: { id: string; away: number } | null = null;
    for (const line of among) {
      const value = valueAt(line.points, wave);
      if (value == null) continue;
      const away = Math.abs(y.at(value) - at.y);
      if (!found || away <= found.away) found = { id: line.id, away };
    }
    return found && { id: found.id, wave };
  };
  const moved = (event: PointerEvent<SVGSVGElement>) => {
    const at = place(event);
    if (drag.current && Math.abs(at.x - drag.current.from) > 5) drag.current.moved = true;
    if (drag.current?.moved) { setDragged([drag.current.from, at.x]); setHere(null); return; }
    setHere(at);
    const own = pinned == null ? [] : shown.filter((each) => each.id === pinned);
    const next = own.length > 0 ? nearest(at, own) ?? { id: own[0].id, wave: waveAt(at.x) } : nearest(at);
    if (next?.id !== lit?.id || next?.wave !== lit?.wave) onLit(next);
  };
  const released = (event: PointerEvent<SVGSVGElement>) => {
    const was = drag.current, at = place(event);
    drag.current = null;
    setDragged(null);
    if (!was) return;
    if (was.moved) {
      const [from, to] = [waveAt(Math.min(was.from, at.x)), waveAt(Math.max(was.from, at.x))];
      if (to > from) onRange({ from, to });
    } else {
      const found = nearest(at);
      if (found) onPick(found.id);
    }
  };
  const line = shown.find((each) => each.id === (lit?.id ?? pinned));
  const marked = line && line.id === pinned ? marks.filter((mark) => mark.wave >= waves.from && mark.wave <= waves.to) : [];
  const value = line && lit?.wave != null ? valueAt(line.points, lit.wave) : null;
  // Which battle the newest and the pinned line are, at the last point of each that is in sight.
  const ends = useMemo(() => {
    const placed: Array<{ id: string; name: string; colour: string; x: number; y: number; near: boolean }> = [];
    for (const each of shown) {
      if (!each.end) continue;
      const last = each.points.filter(([wave, value]) => value != null && wave >= waves.from && wave <= waves.to).at(-1);
      if (!last) continue;
      // (Where it has no room after the line, over its end.)
      const px = x(last[0]), wide = each.end.length * 7.5 + 6, near = px + wide > width - right;
      const at = { id: each.id, name: each.end, colour: each.id === pinned ? pinnedColour : each.colour, x: near ? Math.min(px + wide / 2, width - right - 2) : px + 6, near, y: Math.max(top + 10, y.at(last[1]!) + (near ? -7 : 4)) };
      const over = placed.find((other) => Math.abs(other.x - at.x) < 60 && Math.abs(other.y - at.y) < 14);
      if (over) at.y = over.y + (over.y + 15 > height - bottom ? -15 : 15);
      placed.push(at);
    }
    return placed;
  }, [shown, waves.from, waves.to, width, x, y, pinned]);
  const clear = () => { setHere(null); setDragged(null); drag.current = null; onLit(null); };

  return (
    <figure className="perf-graph" aria-label={`${title} by wave, ${shown.length} ${shown.length === 1 ? 'battle' : 'battles'}`}>
      <figcaption>
        <h3 className="mac-section">{title}{note && <small>{note}</small>}</h3>
        {aside}
        {value != null && lit?.wave != null && <output>{said(value)}<small>wave {count(lit.wave)}</small></output>}
      </figcaption>
      <div className="perf-plot" ref={box} style={{ height }}>
        {shown.length === 0 ? <EmptyState compact>{empty}</EmptyState> : (
          <svg
            width={width} height={height} role="img" aria-label={title}
            onPointerDown={(event) => { if (event.button === 0) drag.current = { from: place(event).x, moved: false }; }}
            onPointerMove={moved} onPointerUp={released} onPointerLeave={clear}
          >
            <clipPath id={clip}><rect x={left} y={0} width={Math.max(0, width - left - right)} height={height - bottom + 2} /></clipPath>
            {y.ticks.map((tick) => (
              <g key={tick}>
                <line x1={left} x2={width - right} y1={y.at(tick)} y2={y.at(tick)} stroke={chrome.line} />
                <text x={left - 8} y={y.at(tick) + 4} textAnchor="end">{said(tick)}</text>
              </g>
            ))}
            {ticksOf(waves.from, waves.to, Math.max(3, Math.round(width / 130))).map((tick) => <text key={tick} x={x(tick)} y={height - 5} textAnchor="middle">{count(tick)}</text>)}
            <g clipPath={`url(#${clip})`}>
              {bands.map((band, index) => <rect key={index} className="perf-band" x={x(band.from)} y={top} width={Math.max(2, x(band.to) - x(band.from))} height={height - top - bottom} fill={chrome.text} fillOpacity={0.09} />)}
              <g className={'perf-lines' + (line && !plainLit ? ' behind' : '')}><AllLines lines={shown} x={x} y={y.at} /></g>
              {line && !plainLit && (
                <>
                  <path d={pathOf(line.points, x, y.at)} fill="none" stroke={chrome.surface1} strokeWidth={6} strokeLinejoin="round" />
                  <path d={pathOf(line.points, x, y.at)} fill="none" stroke={line.id === pinned ? pinnedColour : chrome.text} strokeWidth={2.5} strokeLinejoin="round" strokeLinecap="round" />
                </>
              )}
              {ends.map((end) => <text key={end.id} className="perf-end" x={end.x} y={end.y} textAnchor={end.near ? 'end' : 'start'} style={{ fill: end.colour }}>{end.name}</text>)}
              {marked.map((mark, index) => {
                const at = valueAt(line!.points, mark.wave);
                return (
                  <g key={`${mark.wave}-${index}`} className="perf-mark" aria-label={`${mark.name}, wave ${count(mark.wave)}`}>
                    <line x1={x(mark.wave)} x2={x(mark.wave)} y1={at == null ? top : y.at(at)} y2={height - bottom} stroke={chrome.coins} strokeOpacity={0.45} />
                    <circle cx={x(mark.wave)} cy={at == null ? top + 5 : y.at(at)} r={4} fill={chrome.surface1} stroke={chrome.coins} strokeWidth={2} />
                  </g>
                );
              })}
              {lit?.wave != null && <line x1={x(lit.wave)} x2={x(lit.wave)} y1={top} y2={height - bottom} stroke={chrome.text3} strokeDasharray="3 3" />}
              {value != null && lit?.wave != null && <circle cx={x(lit.wave)} cy={y.at(value)} r={4.5} fill={chrome.text} stroke={chrome.surface1} strokeWidth={2} />}
              {dragged && <rect x={Math.min(...dragged)} y={top} width={Math.abs(dragged[1] - dragged[0])} height={height - top - bottom} fill={chrome.info} fillOpacity={0.16} stroke={chrome.info} strokeOpacity={0.5} />}
            </g>
          </svg>
        )}
        {here && lit?.wave != null && line && <div className={'perf-tip' + (here.x > width / 2 ? ' leftward' : '')} style={here.x > width / 2 ? { right: width - here.x + 14, top: 8 } : { left: here.x + 14, top: 8 }}>{tip(lit.id, lit.wave)}</div>}
      </div>
    </figure>
  );
}

export interface Dot { id: string; value: number; colour: string; hollow?: boolean; day: string }

/// A dot to a battle, the oldest at the left. The dot nearest the pointer along the graph is lit.
export function DotGraph({ title, note, aside, dots, said, lit, onLit, onPick, tip, empty }: {
  title: string; note?: ReactNode; aside?: ReactNode; dots: Dot[]; said: (value: number) => string;
  lit: Lit | null; onLit: (lit: Lit | null) => void; onPick: (id: string) => void; tip: (id: string) => ReactNode; empty: ReactNode;
}) {
  const { box, width } = useWidth();
  const height = 190;
  const [over, setOver] = useState(false);
  const y = useMemo(() => scaleOf(dots.map((dot) => dot.value), false, height), [dots]);
  const x = (index: number) => left + 10 + ((width - left - right - 20) * (dots.length === 1 ? 0.5 : index / (dots.length - 1)));
  const at = lit ? dots.findIndex((dot) => dot.id === lit.id) : -1;
  const nearest = (event: PointerEvent<SVGSVGElement>) => {
    const px = event.clientX - event.currentTarget.getBoundingClientRect().left;
    const index = dots.length === 1 ? 0 : Math.round(((px - left - 10) / (width - left - right - 20)) * (dots.length - 1));
    return dots[Math.min(dots.length - 1, Math.max(0, index))];
  };
  // A day is named under the first of its battles, where there is room for it.
  const days = useMemo(() => {
    const named: number[] = [];
    let last = -Infinity;
    dots.forEach((dot, index) => {
      if ((index > 0 && dot.day === dots[index - 1].day) || x(index) - last < 64) return;
      named.push(index);
      last = x(index);
    });
    return named;
  }, [dots, width]);
  return (
    <figure className="perf-graph" aria-label={`${title}, ${dots.length} ${dots.length === 1 ? 'battle' : 'battles'}`}>
      <figcaption>
        <h3 className="mac-section">{title}{note && <small>{note}</small>}</h3>
        {aside}
        {at >= 0 && <output>{said(dots[at].value)}</output>}
      </figcaption>
      <div className="perf-plot" ref={box} style={{ height }}>
        {dots.length === 0 ? <EmptyState compact>{empty}</EmptyState> : (
          <svg
            width={width} height={height} role="img" aria-label={title}
            onPointerMove={(event) => { setOver(true); const dot = nearest(event); if (dot.id !== lit?.id || lit?.wave != null) onLit({ id: dot.id, wave: null }); }}
            onPointerLeave={() => { setOver(false); onLit(null); }} onClick={(event) => onPick(nearest(event as unknown as PointerEvent<SVGSVGElement>).id)}
          >
            {y.ticks.map((tick) => (
              <g key={tick}>
                <line x1={left} x2={width - right} y1={y.at(tick)} y2={y.at(tick)} stroke={chrome.line} />
                <text x={left - 8} y={y.at(tick) + 4} textAnchor="end">{said(tick)}</text>
              </g>
            ))}
            {days.map((index) => <text key={index} x={x(index)} y={height - 5} textAnchor="middle">{dots[index].day}</text>)}
            {at >= 0 && <line x1={x(at)} x2={x(at)} y1={top} y2={height - bottom} stroke={chrome.text3} strokeDasharray="3 3" />}
            {dots.map((dot, index) => <circle key={dot.id} cx={x(index)} cy={y.at(dot.value)} r={index === at ? 6 : 4} fill={dot.hollow ? chrome.surface1 : index === at ? chrome.text : dot.colour} stroke={dot.hollow ? (index === at ? chrome.text : dot.colour) : chrome.surface1} strokeWidth={dot.hollow ? 2 : 1.5} />)}
          </svg>
        )}
        {over && at >= 0 && <div className={'perf-tip' + (x(at) > width / 2 ? ' leftward' : '')} style={x(at) > width / 2 ? { right: width - x(at) + 14, top: 8 } : { left: x(at) + 14, top: 8 }}>{tip(dots[at].id)}</div>}
      </div>
    </figure>
  );
}
