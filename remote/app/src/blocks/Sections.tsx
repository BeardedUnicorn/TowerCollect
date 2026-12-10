import type { DashBlock } from '@towercollect/protocol';
import { EmptyState, Fold } from '../ui';
import { count } from './format';

/// The whole STATS list: a card to a section, the first of them (the Battle Report) open. (The
/// terminal turns its pages; here the rest are opened one by one.)
export function Sections({ block }: { block: DashBlock }) {
  const sections = block.sections ?? [];
  if (sections.length === 0) return <EmptyState compact>No STATS list read yet.</EmptyState>;
  return (
    <div>
      {(block.wave !== undefined || block.pass !== undefined) && (
        <p className="block-title">
          {block.wave !== undefined && <>as of wave {count(block.wave)}</>}
          {block.pass !== undefined && <> · pass {block.pass}</>}
        </p>
      )}
      <div className="sections">
        {sections.map((section, index) => (
          <section key={section.name} className="card section">
            <Fold label={section.name} startOpen={index === 0}>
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
