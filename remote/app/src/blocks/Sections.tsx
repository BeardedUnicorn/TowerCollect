import type { DashBlock } from '@towercollect/protocol';
import { EmptyState, Fold } from '../ui';
import { count } from './format';

/// The whole STATS list: a card to a section, the first of them (the Battle Report) open. (The
/// terminal turns its pages; here the rest are opened one by one.) With `open` every one starts
/// open: the Mac's window has the room for the list at once, and sixteen folded cards beside the
/// one open were a page of headings with a hole in it (since 2026-12-25).
export function Sections({ block, open }: { block: DashBlock; open?: boolean }) {
  const sections = block.sections ?? [];
  if (sections.length === 0) return <EmptyState compact>No STATS list read yet.</EmptyState>;
  return (
    <div>
      {(block.wave !== undefined || block.pass !== undefined) && (
        <p className="block-title">
          {block.wave !== undefined && <>As of wave {count(block.wave)}</>}
          {block.pass !== undefined && <> · pass {block.pass}</>}
        </p>
      )}
      <div className="sections">
        {sections.map((section, index) => (
          <section key={section.name} className="card section">
            <Fold label={section.name} startOpen={open || index === 0}>
              <dl className="rows">
                {(section.rows ?? []).map((row, at) => (
                  <div key={at} className={row.odd ? 'odd' : ''}><dt>{row.label}</dt><dd>{row.value}</dd></div>
                ))}
              </dl>
            </Fold>
          </section>
        ))}
      </div>
    </div>
  );
}
