// Bars that stand far above the others are cut short, with a gap to say so and their figure over them: one Tier 1 run
// at a hundred times the farm's rate left every other bar a line along the foot (until 2026-12-21).

import { abbreviated } from '../blocks/format';
import { capOf } from '../runFilter';

/// Each with the height it is drawn at, and whether that is short of what it is.
export function cutBars<T>(rows: T[], of: (row: T) => number): Array<T & { drawn: number; cut: boolean }> {
  const cap = capOf(rows.map(of));
  return rows.map((row) => ({ ...row, drawn: cap == null ? of(row) : Math.min(of(row), cap), cut: cap != null && of(row) > cap }));
}

interface Drawn { x?: number; y?: number; width?: number; height?: number; fill?: string; fillOpacity?: number; payload?: Record<string, unknown>; of?: string }

/// A bar of recharts, cut where what it is of (`of`, "perHour" unless said) is more than it is drawn to (`drawn`, or the
/// same name with "Drawn" after it).
export function CutBar({ x = 0, y = 0, width = 0, height = 0, fill, fillOpacity, payload = {}, of = 'perHour' }: Drawn) {
  if (!(width > 0) || !(height > 0)) return null;
  const whole = Number(payload[of]), cut = whole > Number(payload[of + 'Drawn'] ?? payload.drawn) * 1.001;
  const round = Math.min(3, width / 2, height);
  if (!cut) return <path d={`M${x} ${y + height}V${y + round}Q${x} ${y} ${x + round} ${y}H${x + width - round}Q${x + width} ${y} ${x + width} ${y + round}V${y + height}Z`} fill={fill} fillOpacity={fillOpacity} />;
  return (
    <g fill={fill} fillOpacity={fillOpacity}>
      <rect x={x} y={y + 9} width={width} height={Math.max(0, height - 9)} />
      <rect x={x} y={y + 1} width={width} height={5} rx={2} />
      <text x={x + width / 2} y={y - 3} textAnchor="middle" fontSize={12} fontWeight={600} fillOpacity={1}>{abbreviated(whole)}</text>
    </g>
  );
}
