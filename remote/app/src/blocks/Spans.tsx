import type { DashSpan } from '@towercollect/protocol';
import { colour } from '../theme';

/// Pieces of text, each in the colour it names.
export function Spans({ spans }: { spans?: DashSpan[] }) {
  return (
    <>
      {(spans ?? []).map((each, index) => (
        <span key={index} style={{ color: colour(each.c), fontWeight: each.b ? 700 : undefined }}>{each.t}</span>
      ))}
    </>
  );
}
