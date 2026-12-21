// Which alerts are given, and the hours none is (since 2026-12-21). One choice for the Mac and every phone: the agent
// keeps it, and sends or holds back by it. An alert held back still brings the widgets up to date.

import { useEffect, useState } from 'react';
import { alertRows, type AlertChoices } from '@towercollect/protocol/plans';
import { Setting, Switch } from './ui';

const two = (value: number) => String(value).padStart(2, '0');
const clockText = (minutes: number) => `${two(Math.floor(minutes / 60))}:${two(minutes % 60)}`;
const clockRead = (text: string): number | null => { const found = /^(\d{1,2}):(\d{2})/.exec(text); return found ? Number(found[1]) * 60 + Number(found[2]) : null; };

/// The hours a night's quiet starts out as.
const night = { from: 23 * 60, to: 7 * 60 };

export function AlertSettings({ choices, onChange, online, phone = false }: {
  choices: AlertChoices; onChange: (choices: AlertChoices) => void;
  /// Whether the agent is there to be told.
  online: boolean;
  phone?: boolean;
}) {
  // What was asked for stands until the agent says it, or has had time to.
  const [asked, setAsked] = useState<AlertChoices | null>(null);
  const told = JSON.stringify(choices);
  useEffect(() => { setAsked(null); }, [told]);
  useEffect(() => {
    if (!asked) return;
    const timer = setTimeout(() => setAsked(null), 8000);
    return () => clearTimeout(timer);
  }, [asked]);
  const now = asked ?? choices;
  const set = (part: Partial<AlertChoices>) => { const next = { ...now, ...part }; setAsked(next); onChange(next); };
  const quiet = now.quiet;
  const hour = (which: 'from' | 'to', label: string) => (
    <label className="quiet-hour"><span>{label}</span><input type="time" value={clockText(quiet![which])} disabled={!online} onChange={(event) => { const at = clockRead(event.target.value); if (at != null) set({ quiet: { ...quiet!, [which]: at } }); }} /></label>
  );
  return (
    <div className="alert-settings">
      <div className="rows">
        {alertRows.map((row) => (
          <Setting key={row.id} label={row.label} hint={row.hint}>
            <Switch label={row.label} on={!now.off.includes(row.id)} disabled={!online} onChange={(on) => set({ off: on ? now.off.filter((each) => each !== row.id) : [...now.off, row.id] })} />
          </Setting>
        ))}
        {phone && <Setting label="The Mac has gone quiet" hint="Sent by the database when the Mac is not heard from, so it is always on" />}
      </div>
      <div className="rows">
        <Setting label="Quiet hours" hint="By the Mac's clock. What happens in them is not told afterwards">
          <Switch label="quiet hours" on={quiet != null} disabled={!online} onChange={(on) => set({ quiet: on ? night : null })} />
        </Setting>
        {quiet && <div className="quiet-hours">{hour('from', 'From')}{hour('to', 'To')}</div>}
        {quiet && (
          <Setting label="Let urgent alerts through" hint="A capture stopped or stuck, and the battery">
            <Switch label="let urgent alerts through" on={!now.urgentToo} disabled={!online} onChange={(on) => set({ urgentToo: !on })} />
          </Setting>
        )}
      </div>
    </div>
  );
}
