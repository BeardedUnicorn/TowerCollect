// "While you were away": what away.ts works out, once, at the top of the first screen of either app.

import type { AwayReport } from './away';
import { count, figure, gained, hours } from './blocks/format';

export function AwayCard({ report, onHistory, onDismiss }: { report: AwayReport; onHistory: () => void; onDismiss: () => void }) {
  const { battles, best } = report;
  return (
    <section className="card away-card" aria-label="while you were away">
      <header><h3>While you were away</h3><span>{hours(report.to - report.from)}</span></header>
      {battles > 0 && (
        <dl>
          <div><dt>{battles === 1 ? 'Battle ended' : 'Battles ended'}</dt><dd>{count(battles)}</dd></div>
          <div className="coins"><dt>Coins</dt><dd>{figure(report.coins)}</dd></div>
          <div className="cells"><dt>Cells</dt><dd>{figure(report.cells)}</dd></div>
          <div className="gems"><dt>Gems</dt><dd>{gained(report.gems)}</dd></div>
          {best && <div><dt>Best wave</dt><dd>{count(best.wave)}<small>{best.tournament ? 'tournament' : `Tier ${best.tier}`}</small></dd></div>}
        </dl>
      )}
      {report.trouble.length > 0 ? <ul>{report.trouble.map((each) => <li key={each}>{each}</li>)}</ul> : <p className="note">Nothing went wrong.</p>}
      <div className="away-buttons">
        <button type="button" className="button" onClick={() => { onDismiss(); onHistory(); }}>Open History</button>
        <button type="button" className="button solid" onClick={onDismiss}>Got it</button>
      </div>
    </section>
  );
}
