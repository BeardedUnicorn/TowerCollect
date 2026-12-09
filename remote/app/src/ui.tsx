// Small pieces the screens share.

import { useEffect, useState, type ReactNode } from 'react';
import { palette } from '@towercollect/protocol';

export function Panel({ title, aside, children }: { title: string; aside?: ReactNode; children: ReactNode }) {
  return (
    <section className="panel">
      <header><h3>{title}</h3>{aside && <span className="aside">{aside}</span>}</header>
      {children}
    </section>
  );
}

export function Stepper({ value, min, max, step, onChange, format, label }: {
  value: number; min: number; max: number; step: number; onChange: (value: number) => void; format?: (value: number) => string; label: string;
}) {
  const to = (next: number) => onChange(Math.min(max, Math.max(min, Math.round(next / step) * step)));
  return (
    <div className="stepper" role="group" aria-label={label}>
      <button type="button" onClick={() => to(value - step)} disabled={value <= min} aria-label={`less ${label}`}>−</button>
      <output>{format ? format(value) : value}</output>
      <button type="button" onClick={() => to(value + step)} disabled={value >= max} aria-label={`more ${label}`}>+</button>
    </div>
  );
}

export function Switch({ on, onChange, label, disabled }: { on: boolean; onChange: (on: boolean) => void; label: string; disabled?: boolean }) {
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={label} disabled={disabled} className={'switch' + (on ? ' on' : '')} onClick={() => onChange(!on)}>
      <i />
    </button>
  );
}

/// The app's mark: the tower's hexagon with a rising line through it (public/icon.svg, without its ground).
export function Mark({ className }: { className?: string }) {
  return (
    <svg className={'mark' + (className ? ' ' + className : '')} viewBox="80 60 352 392" aria-hidden="true" fill="none" strokeLinejoin="round" strokeLinecap="round">
      <polygon points="256,96 394.6,176 394.6,336 256,416 117.4,336 117.4,176" stroke={palette.accent} strokeWidth="22" />
      <polyline points="150,318 214,272 262,292 352,196" stroke={palette.good} strokeWidth="24" />
      <circle cx="352" cy="196" r="20" fill={palette.good} />
    </svg>
  );
}

/// While something is open over the screen: Escape closes it, and so does the phone's Back
/// (a history entry is put under it for Back to take).
export function useDismiss(open: boolean, close: () => void) {
  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') close(); };
    const onBack = () => close();
    window.history.pushState({ sheet: true }, '');
    window.addEventListener('keydown', onKey);
    window.addEventListener('popstate', onBack);
    return () => {
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('popstate', onBack);
      // Closed by a button: the entry put under it is taken away again.
      if (window.history.state?.sheet) window.history.back();
    };
    // `close` is made anew on every render; the sheet's being open is what this follows.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
}

/// A button whose first press asks and whose second, on the sheet, does.
export function ConfirmButton({ label, question, confirm, onConfirm, tone, disabled }: {
  label: string; question: string; confirm: string; onConfirm: () => void; tone?: 'bad' | 'warn'; disabled?: boolean;
}) {
  const [asking, setAsking] = useState(false);
  useDismiss(asking, () => setAsking(false));
  return (
    <>
      <button type="button" className={'button ' + (tone ?? '')} disabled={disabled} onClick={() => setAsking(true)}>{label}</button>
      {asking && (
        <div className="sheet-back" onClick={() => setAsking(false)}>
          <div className="sheet" role="dialog" aria-modal="true" onClick={(event) => event.stopPropagation()}>
            <p>{question}</p>
            <div className="sheet-buttons">
              <button type="button" className="button" onClick={() => setAsking(false)}>Cancel</button>
              <button type="button" className={'button solid ' + (tone ?? '')} onClick={() => { setAsking(false); onConfirm(); }}>{confirm}</button>
            </div>
          </div>
        </div>
      )}
    </>
  );
}

/// What each of the last waves added, as a line.
export function Sparkline({ values, colour = palette.accent }: { values: number[]; colour?: string }) {
  const points = values ?? [];
  if (points.length < 2) return <svg className="spark" viewBox="0 0 60 16" />;
  const top = Math.max(...points), bottom = Math.min(...points);
  const range = top - bottom || 1;
  const path = points.map((value, index) => `${index === 0 ? 'M' : 'L'}${((index / (points.length - 1)) * 60).toFixed(1)} ${(14 - ((value - bottom) / range) * 12).toFixed(1)}`).join(' ');
  return <svg className="spark" viewBox="0 0 60 16" preserveAspectRatio="none"><path d={path} fill="none" stroke={colour} strokeWidth="1.5" /></svg>;
}

export function ago(at: number | null | undefined, now = Date.now()): string {
  if (!at) return '';
  const seconds = Math.max(0, Math.round((now - at) / 1000));
  if (seconds < 60) return `${seconds}s ago`;
  if (seconds < 3600) return `${Math.floor(seconds / 60)}m ago`;
  if (seconds < 86_400) return `${Math.floor(seconds / 3600)}h ${Math.floor((seconds % 3600) / 60)}m ago`;
  return `${Math.floor(seconds / 86_400)}d ago`;
}

export function duration(ms: number): string {
  const seconds = Math.max(0, Math.round(ms / 1000));
  const hours = Math.floor(seconds / 3600), minutes = Math.floor((seconds % 3600) / 60);
  return hours > 0 ? `${hours}h ${String(minutes).padStart(2, '0')}m` : `${minutes}m ${String(seconds % 60).padStart(2, '0')}s`;
}

export function when(at: number): string {
  return new Date(at).toLocaleString(undefined, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' });
}
