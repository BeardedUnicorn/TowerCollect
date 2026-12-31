// The pieces the screens share.

import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { speedShown, speedStep } from './speed';
import { createPortal } from 'react-dom';
import { chrome } from './theme';
import type { Tone } from './standing';
import { onAndroidApp } from './native';

export type Hue = Tone | 'gems' | 'coins' | 'cells' | 'info';

/// A card with a title, and beside the title a few words about it.
export function Panel({ title, aside, children, className }: { title: string; aside?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={'card' + (className ? ' ' + className : '')}>
      <header><h3>{title}</h3>{aside && <span className="aside">{aside}</span>}</header>
      {children}
    </section>
  );
}

/// A screen of the Mac's: its name, a line on what it shows, and what can be done there at the right, over what
/// is in it. `read` is the width of what is read line by line, `data` of what is laid side by side. (Until
/// 2026-12-21 each screen had a head and a width of its own, and some had no head.)
export function Page({ title, context, actions, width = 'data', className, children }: {
  title: string; context?: ReactNode; actions?: ReactNode; width?: 'read' | 'data'; className?: string; children: ReactNode;
}) {
  return (
    <div className={`page ${width}${className ? ' ' + className : ''}`}>
      <header className="page-head">
        <div><h2>{title}</h2>{context && <p className="note">{context}</p>}</div>
        {actions && <div className="page-actions">{actions}</div>}
      </header>
      {children}
    </div>
  );
}

/// The game's speed of the run in hand, by the stops the game has (speed.ts): halves, and then its top.
export function SpeedStepper({ value, top, onChange }: { value: number; top?: number | null; onChange: (value: number) => void }) {
  const less = speedStep(value, top, false), more = speedStep(value, top, true);
  return (
    <div className="stepper" role="group" aria-label="game speed">
      <button type="button" onClick={() => onChange(less)} disabled={less === value} aria-label="less game speed">−</button>
      <output>{speedShown(value, top)}</output>
      <button type="button" onClick={() => onChange(more)} disabled={more === value} aria-label="more game speed">+</button>
    </div>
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

/// One of a few, side by side.
export function Segmented<T extends string>({ value, options, onChange, label }: {
  value: T; options: Array<{ id: T; label: string }>; onChange: (id: T) => void; label: string;
}) {
  return (
    <div className="segments" role="group" aria-label={label}>
      {options.map((each) => (
        <button key={each.id} type="button" className={value === each.id ? 'on' : ''} aria-pressed={value === each.id} onClick={() => onChange(each.id)}>{each.label}</button>
      ))}
    </div>
  );
}

/// A setting: what it is on the left (and a few words on it), its control on the right.
export function Setting({ label, hint, children }: { label: string; hint?: ReactNode; children?: ReactNode }) {
  return (
    <div className="setting">
      <div><b>{label}</b>{hint && <small>{hint}</small>}</div>
      {children}
    </div>
  );
}

/// A whole number typed in, taken as it is typed where it is one that may be, and put right as the field is left.
/// Left empty it is none, where there may be none.
export function NumberField({ value, label, onChange, min = 0, max, none, late, disabled }: {
  value: number | null; label: string; onChange: (value: number | null) => void; min?: number; max?: number;
  /// What an empty field stands for; without it a field left empty goes back to what it was.
  none?: string;
  /// Taken only as the field is left: what each figure typed on the way to it would do is not wanted.
  late?: boolean;
  disabled?: boolean;
}) {
  const shown = value === null ? '' : String(value);
  const [typed, setTyped] = useState(shown);
  useEffect(() => setTyped(shown), [shown]);
  const numberOf = (words: string) => { const said = words.replace(/[,\s]/g, ''); return said === '' ? null : Number(said); };
  const typing = (words: string) => {
    setTyped(words);
    const number = numberOf(words);
    if (!late && number !== null && number !== value && Number.isInteger(number) && number >= min && number <= (max ?? number)) onChange(number);
  };
  const take = () => {
    const number = numberOf(typed);
    if (number === null ? none === undefined : !Number.isInteger(number)) return setTyped(shown);
    const next = number === null ? null : Math.min(max ?? number, Math.max(min, number));
    setTyped(next === null ? '' : String(next));
    if (next !== value) onChange(next);
    // A place is the row's own, which the move does not change: the field says it again. (Left saying the number
    // typed, "1" in the third row, it moved whatever stood in that row to the top when it was next left; until
    // 2026-12-27.)
    if (late) setTyped(shown);
  };
  return <input className="number-field" inputMode="numeric" disabled={disabled} aria-label={label} placeholder={none} value={typed} onChange={(event) => typing(event.target.value)} onBlur={take} onKeyDown={(event) => { if (event.key === 'Enter') take(); else if (event.key === 'Escape') setTyped(shown); }} />;
}

/// Something kept closed until it is wanted: its name and what it stands at, and a tap opens it.
/// What is in it is not drawn while it is closed. With `cards` it is a card of its own, and what
/// is in it are cards under that one.
export function Fold({ label, value, hint, startOpen = false, held, cards, children }: {
  label: string; value?: ReactNode; hint?: ReactNode; startOpen?: boolean; cards?: boolean; children: ReactNode;
  /// Held open or closed from outside, where one of several is open at a time.
  held?: { open: boolean; onOpen: (open: boolean) => void };
}) {
  const [itself, setItself] = useState(startOpen);
  const open = held ? held.open : itself, setOpen = held ? held.onOpen : setItself;
  return (
    <div className={'fold' + (cards ? ' cards' : '') + (open ? ' open' : '')}>
      <button type="button" className={'setting' + (cards ? ' card' : '')} aria-expanded={open} onClick={() => setOpen(!open)}>
        <div><b>{label}</b>{hint && <small>{hint}</small>}</div>
        <span className="value">{value != null && <span>{value}</span>}<Chevron down /></span>
      </button>
      {open && <div className="fold-body">{children}</div>}
    </div>
  );
}

/// A figure under its name.
export function Stat({ label, value, sub, tone, big }: { label: string; value: ReactNode; sub?: ReactNode; tone?: Hue; big?: boolean }) {
  return (
    <div className={'stat' + (big ? ' big' : '') + (tone ? ' ' + tone : '')}>
      <span className="label">{label}</span>
      <b>{value}</b>
      {sub && <small>{sub}</small>}
    </div>
  );
}

export function Pill({ tone, dot, pulse, children }: { tone?: Hue; dot?: boolean; pulse?: boolean; children: ReactNode }) {
  return <span className={'pill' + (tone ? ' ' + tone : '') + (pulse ? ' pulse' : '')}>{dot && <i className="dot" />}{children}</span>;
}

/// Why something cannot be done, or what is about to happen: said once on a screen.
export function Notice({ tone = 'warn', children }: { tone?: Hue; children: ReactNode }) {
  return <p className={'notice ' + tone} role="status"><i className="dot" /><span>{children}</span></p>;
}

/// A place with nothing in it yet. `compact` is a line inside a card.
export function EmptyState({ title, children, compact, asking }: { title?: string; children?: ReactNode; compact?: boolean; asking?: boolean }) {
  return (
    <div className={'empty' + (compact ? ' compact' : '') + (asking ? ' asking' : '')}>
      {title && <b>{title}</b>}
      {children && <p>{children}</p>}
    </div>
  );
}

export function Skeleton({ height }: { height?: number }) {
  return <div className="skeleton" style={height ? { height } : undefined} />;
}

/// The tower's hexagon with a figure in it: the tier.
export function HexBadge({ label, value, large }: { label: string; value: ReactNode; large?: boolean }) {
  return (
    <div className={'hex' + (large ? ' large' : '')}>
      <svg viewBox="0 0 72 80" preserveAspectRatio="none" aria-hidden="true"><polygon points="36,2 70,21 70,59 36,78 2,59 2,21" vectorEffect="non-scaling-stroke" /></svg>
      <span className="label">{label}</span>
      <b>{value}</b>
    </div>
  );
}

/// The app's mark: the tower's hexagon with a rising line through it (public/icon.svg, without its ground).
export function Mark({ className }: { className?: string }) {
  return (
    <svg className={'mark' + (className ? ' ' + className : '')} viewBox="80 60 352 392" aria-hidden="true" fill="none" strokeLinejoin="round" strokeLinecap="round">
      <polygon points="256,96 394.6,176 394.6,336 256,416 117.4,336 117.4,176" stroke={chrome.text} strokeWidth="22" />
      <polyline points="150,318 214,272 262,292 352,196" stroke={chrome.live} strokeWidth="24" />
      <circle cx="352" cy="196" r="20" fill={chrome.live} />
    </svg>
  );
}

/// Google's logo, in its own colours, for its own button (SignIn.tsx).
export function GoogleLogo() {
  return (
    <svg viewBox="0 0 48 48" aria-hidden="true">
      <path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z" />
      <path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z" />
      <path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z" />
      <path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z" />
    </svg>
  );
}

export function Chevron({ down, back }: { down?: boolean; back?: boolean }) {
  return <svg viewBox="0 0 24 24" aria-hidden="true"><path d={down ? 'M6 9l6 6 6-6' : back ? 'M15 6l-6 6 6 6' : 'M9 6l6 6-6 6'} /></svg>;
}

export function PauseIcon() {
  return <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /></svg>;
}

export function PlayIcon() {
  return <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5v14l11-7z" /></svg>;
}

/// The history entry of the last thing closed being taken away, which the browser does in its own time.
let tidying: Promise<void> | null = null;

/// Each sheet's own name in the history: sheets can be open over sheets.
let sheets = 0;

/// The sheets whose entries are in the history up to where it now is, the lowest first.
function sheetsIn(state: unknown): number[] {
  const ids = (state as { sheets?: unknown } | null)?.sheets;
  return Array.isArray(ids) ? ids.filter((id): id is number => typeof id === 'number') : [];
}

/// On the phone the app is handed Back only while it listens for it (Tauri's own rule: with no
/// listener, and no page to go back to that it has counted, the system takes Back and leaves the
/// app; an entry put in the history for a sheet is not one it counts). So one listener is kept
/// while anything is open over the screen: it goes back in the page's history, which closes the
/// sheet on top. With nothing open there is none, and Back leaves the app as it should.
let listeningForBack = 0;
let backListener: Promise<{ unregister: () => Promise<void> } | null> | null = null;
function listenForBack(): () => void {
  if (!onAndroidApp) return () => {};
  listeningForBack += 1;
  if (listeningForBack === 1) {
    backListener = import('@tauri-apps/api/app').then(({ onBackButtonPress }) => onBackButtonPress(() => window.history.back())).catch(() => null);
  }
  return () => {
    listeningForBack -= 1;
    if (listeningForBack > 0 || !backListener) return;
    const listener = backListener;
    backListener = null;
    void listener.then((each) => each?.unregister());
  };
}

/// While something is open over the screen: Escape closes it, and so does the phone's Back
/// (a history entry is put under it for Back to take). Each entry names every sheet open up to
/// its own, so that going back past one closes that one, and no other.
export function useDismiss(open: boolean, close: () => void) {
  useEffect(() => {
    if (!open) return;
    const id = ++sheets;
    let gone = false, under = false;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') close(); };
    const onBack = (event: PopStateEvent) => { if (!sheetsIn(event.state).includes(id)) close(); };
    const put = () => {
      if (gone) return;
      under = true;
      window.history.pushState({ sheets: [...sheetsIn(window.history.state), id] }, '');
      window.addEventListener('popstate', onBack);
    };
    window.addEventListener('keydown', onKey);
    const stopBack = listenForBack();
    // Opened by a button of one just closed: that one's going back is not the phone's Back.
    if (tidying) void tidying.then(put); else put();
    return () => {
      gone = true;
      stopBack();
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('popstate', onBack);
      // Closed by a button: the entry put under it is taken away again, while it is the one on top.
      if (!under || sheetsIn(window.history.state).at(-1) !== id) return;
      tidying = new Promise((done) => window.addEventListener('popstate', () => { tidying = null; done(); }, { once: true }));
      window.history.back();
    };
    // `close` is made anew on every render; the sheet's being open is what this follows.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
}

/// What comes up from the bottom of the screen, over it. The keyboard goes with it: the focus is
/// put inside (on what is marked `data-autofocus`, else its first button), Tab stays inside, and
/// the focus goes back where it was when it closes.
export function Sheet({ open, onClose, label, children, className }: { open: boolean; onClose: () => void; label: string; children: ReactNode; className?: string }) {
  useDismiss(open, onClose);
  const box = useRef<HTMLDivElement>(null);
  // It is drawn at the top of the app, not inside the button that opened it: within Start's bar, which has a layer of
  // its own, the question "Start Tier 7" stood behind the presets beside the bar (2026-12-21).
  const over = useMemo(() => (open ? document.querySelector('.mac-app, .app') ?? document.body : null), [open]);
  useEffect(() => {
    if (!open) return;
    const before = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const inside = () => [...(box.current?.querySelectorAll<HTMLElement>('button:not(:disabled), input, select, [tabindex="0"]') ?? [])];
    (box.current?.querySelector<HTMLElement>('[data-autofocus]') ?? inside()[0])?.focus();
    const onKey = (event: KeyboardEvent) => {
      // (A sheet opened over this one has the keyboard, not this one.)
      if (event.key !== 'Tab' || [...document.querySelectorAll('.sheet')].at(-1) !== box.current) return;
      const all = inside();
      if (all.length === 0) return;
      const at = all.indexOf(document.activeElement as HTMLElement);
      const next = event.shiftKey ? (at <= 0 ? all.length - 1 : at - 1) : (at < 0 || at === all.length - 1 ? 0 : at + 1);
      event.preventDefault();
      all[next].focus();
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      if (before && document.contains(before)) before.focus();
    };
  }, [open]);
  if (!over) return null;
  return createPortal(
    <div className="sheet-back" onClick={onClose}>
      <div ref={box} className={'sheet' + (className ? ' ' + className : '')} role="dialog" aria-modal="true" aria-label={label} onClick={(event) => event.stopPropagation()}>{children}</div>
    </div>,
    over,
  );
}

/// A button whose first press asks and whose second, on the sheet, does. The sheet says what is
/// asked in a title (`title`, else the button's own words) and what comes of it under that; the
/// focus is on Cancel, so a key pressed without looking does nothing.
export function ConfirmButton({ label, question, confirm, onConfirm, tone, disabled, className, title, busy, named }: {
  label: ReactNode; question: string; confirm: string; onConfirm: () => void; tone?: 'bad' | 'warn'; disabled?: boolean; className?: string; title?: string;
  /// What was asked has yet to be answered: the button waits.
  busy?: boolean;
  /// The name of a button that is a sign alone, small, as those of a row are.
  named?: string;
}) {
  const [asking, setAsking] = useState(false);
  // What was asked can no longer be done (the button has gone grey meanwhile): the sheet goes too.
  useEffect(() => { if (disabled || busy) setAsking(false); }, [disabled, busy]);
  const name = title ?? (typeof label === 'string' ? label : confirm);
  return (
    <>
      <button type="button" aria-label={named} title={named} className={(named ? 'icon-button' : 'button ' + (tone ?? '')) + (className ? ' ' + className : '') + (busy ? ' busy' : '')} disabled={disabled || busy} aria-busy={busy || undefined} onClick={() => setAsking(true)}>{label}</button>
      <Sheet open={asking} onClose={() => setAsking(false)} label={name}>
        <h3>{name}</h3>
        <p>{question}</p>
        <div className="sheet-buttons">
          <button type="button" className="button" data-autofocus onClick={() => setAsking(false)}>Cancel</button>
          <button type="button" className={'button solid ' + (tone ?? '')} onClick={() => { setAsking(false); onConfirm(); }}>{confirm}</button>
        </div>
      </Sheet>
    </>
  );
}

/// A small sign beside a word, drawn with one stroke: what a button does, at a glance.
const iconPaths: Record<string, string> = {
  stop: 'M7 7h10v10H7z',
  flag: 'M6 21V4m0 1h11l-2 4 2 4H6',
  filter: 'M4 6h16M7 12h10M10 18h4',
  copy: 'M9 9h10v10H9zM5 15V5h10',
  check: 'M5 12.5l4.5 4.5L19 7.5',
  external: 'M14 5h5v5M19 5l-8 8M11 7H6v11h11v-5',
  log: 'M5 6h14M5 12h14M5 18h9',
  wrap: 'M4 6h16M4 12h13a3 3 0 0 1 0 6h-4m2.5-2.5L13 18l2.5 2.5M4 18h4',
  phone: 'M8 3h8a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM11 18h2',
  back: 'M9 6l-6 6 6 6M3 12h12a6 6 0 0 1 6 6',
  alert: 'M12 4l9 16H3zM12 10v4M12 17.2v.3',
  close: 'M6.5 6.5l11 11M17.5 6.5l-11 11',
  up: 'M6 15l6-6 6 6',
  down: 'M6 9l6 6 6-6',
  plus: 'M12 5v14M5 12h14',
  grip: 'M5 9h14M5 15h14',
};
export type IconName = keyof typeof iconPaths;
export function Icon({ name }: { name: IconName }) {
  return <svg className="icon" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d={iconPaths[name]} /></svg>;
}

/// What each of the last waves added, as a line.
export function Sparkline({ values, colour = chrome.info }: { values: number[]; colour?: string }) {
  const points = values ?? [];
  if (points.length < 2) return <svg className="spark" viewBox="0 0 60 16" />;
  const top = Math.max(...points), bottom = Math.min(...points);
  const range = top - bottom || 1;
  const path = points.map((value, index) => `${index === 0 ? 'M' : 'L'}${((index / (points.length - 1)) * 60).toFixed(1)} ${(14 - ((value - bottom) / range) * 12).toFixed(1)}`).join(' ');
  return <svg className="spark" viewBox="0 0 60 16" preserveAspectRatio="none"><path d={path} fill="none" stroke={colour} strokeWidth="1.5" /></svg>;
}
