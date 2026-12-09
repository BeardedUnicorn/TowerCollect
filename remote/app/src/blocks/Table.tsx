import { colour, type DashTable } from '@towercollect/protocol';
import { Spans } from './Spans';

/// A table. `onPick` makes its rows tappable (a view whose rows are picked from); `picked` is
/// the row in hand.
export function Table({ table, onPick, picked }: { table: DashTable; onPick?: (row: number) => void; picked?: number }) {
  const cols = table.cols ?? [];
  const rows = table.rows ?? [];
  if (rows.length === 0) return <p className="empty">{table.empty ?? 'nothing yet'}</p>;
  const mark = picked ?? table.focus;
  return (
    <div className="table-scroll">
      <table className="table">
        <thead>
          <tr>
            {cols.map((col, index) => (
              <th key={index} style={{ textAlign: col.right ? 'right' : 'left', color: col.c ? colour(col.c) : undefined, minWidth: `${Math.min(col.w, 18)}ch` }}>{col.title}</th>
            ))}
            {table.tailTitle !== undefined && <th>{table.tailTitle}</th>}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, index) => (
            <tr key={index} className={(onPick ? 'pickable ' : '') + (mark === index ? 'picked' : '')} onClick={onPick ? () => onPick(index) : undefined}>
              {cols.map((col, at) => (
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
