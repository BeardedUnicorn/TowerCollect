import type { DashSpan } from '@towercollect/protocol';
import { chrome, colour } from '../theme';

/// Pieces of text, each in the colour it names. `hue` is what the text counts, where that has a
/// colour of its own (coins, gems): a piece the tool coloured is drawn in it, a muted one left muted.
export function Spans({ spans, hue }: { spans?: DashSpan[]; hue?: 'coins' | 'gems' }) {
  return (
    <>
      {(spans ?? []).map((each, index) => (
        <span key={index} style={{ color: hue && each.c && each.c !== 'muted' ? chrome[hue] : colour(each.c), fontWeight: each.b ? 700 : undefined }}>{each.t}</span>
      ))}
    </>
  );
}
