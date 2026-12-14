import { useEffect, useRef } from 'react';
import type { DashTable } from '@towercollect/protocol';
import { EmptyState } from '../ui';
import { colour } from '../theme';
import { Spans } from './Spans';

/// Whether a table's first column is only the terminal's mark of the row in hand.
export function isMarker(table: DashTable): boolean {
  return table.cols?.[0]?.title === '' && (table.rows ?? []).every((row) => ['', '▸'].includes((row.cells?.[0]?.t ?? '').trim()));
}

/// What the picked row is called in its own table: its cell under "battle" or "run" ("2", "12-08 23:00").
export function rowName(table: DashTable | undefined, row: number, noun: string): string | null {
  const at = (table?.cols ?? []).findIndex((col) => col.title.trim().toLowerCase() === noun);
  const text = at < 0 ? '' : (table?.rows?.[row]?.cells?.[at]?.t ?? '').replace(/[◂▸]/g, '').trim();
  return text === '' ? null : text;
}

/// A table. `onPick` makes its rows tappable (a view whose rows are picked from); `picked` is
/// the row in hand.
export function Table({ table, onPick, picked, hints }: {
  table: DashTable; onPick?: (row: number) => void; picked?: number;
  /// What a column's terse title means, said on hover: by the title as the tool writes it.
  hints?: Record<string, string>;
}) {
  const rows = table.rows ?? [];
  // The row picked is kept in sight, as the terminal keeps the row its keys are on.
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!onPick || picked == null) return;
    const row = box.current?.querySelector<HTMLElement>('tr.picked');
    if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: 'nearest' });
    // (Only a change of the row picked moves the table.)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [picked, rows.length]);
  // The terminal marks the row its keys are on with an arrow in a column of its own. Here the
  // row that was tapped is lit instead, so that column is left out.
  const marked = !!onPick && isMarker(table);
  const cols = (table.cols ?? []).map((col, at) => ({ col, at })).slice(marked ? 1 : 0);
  if (rows.length === 0) return <EmptyState compact>{table.empty ?? 'Nothing yet.'}</EmptyState>;
  const mark = picked ?? table.focus;
  return (
    <div className="table-scroll" ref={box}>
      <table className="table">
        <thead>
          <tr>
            {cols.map(({ col, at: index }) => (
              <th key={index} style={{ textAlign: col.right ? 'right' : 'left', color: col.c ? colour(col.c) : undefined, minWidth: `${Math.min(col.w, 18)}ch` }} title={hints?.[col.title.trim().toLowerCase()]}>{col.title}</th>
            ))}
            {table.tailTitle !== undefined && <th>{table.tailTitle}</th>}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, index) => (
            <tr key={index} className={(onPick ? 'pickable ' : '') + (mark === index ? 'picked' : '')} onClick={onPick ? () => onPick(index) : undefined}>
              {cols.map(({ col, at }) => (
                <td key={at} style={{ textAlign: col.right ? 'right' : 'left' }}><Spans spans={row.cells?.[at] ? [row.cells[at]] : []} /></td>
              ))}
              {(table.tailTitle !== undefined || row.tail) && <td className="tail"><Spans spans={row.tail} /></td>}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
