import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { useRemote, type SentCommand } from './remote';
import { controlOf, describe, foremost, phaseWord, replyText, toastsToShow, unsentAfterMs, type Toast } from './toastRules';
import { Icon } from './ui';

/// How long a toast takes to leave (its animation in styles.css).
const leaveMs = 180;
/// How far a toast is swiped, of its width, before letting go dismisses it.
const swipeOff = 0.3;
/// How long the toasts stay once nothing points at them any more.
const graceMs = 3_000;

/// What became of the last few commands: still working, done, or failed (with Try again).
export function Toasts({ only, stacked }: {
  /// Every one of them at once (the Mac's window has the room). On a phone the foremost is shown, and a press has the rest.
  stacked?: boolean;
  /// Which commands are said here at all: where a control says for itself that it is waiting (the
  /// Mac app), only what it cannot say (a failure, an answer in words).
  only?: (command: SentCommand) => boolean;
}) {
  const { data, actions } = useRemote();
  const [hidden, setHidden] = useState<Set<string>>(new Set());
  const [held, setHeld] = useState<{ since: number; until: number } | null>(null);
  const [leaving, setLeaving] = useState<Toast[]>([]);
  const [, look] = useState(0);
  const [all, setAll] = useState(false);
  // The database's clock: the commands' times are its own (the phone's may be a little off it).
  const offset = data.clockOffset;
  const clock = () => Date.now() + offset;
  const now = clock();
  const [since] = useState(now);
  const toasts = toastsToShow(data.commands, now, { hidden, only, since, held: held ?? undefined });

  // A toast that goes is drawn a moment longer, leaving. A newer command from the same control
  // takes its place without leaving (the toasts are keyed by control).
  const before = useRef<Toast[]>([]);
  const controls = toasts.map((toast) => controlOf(toast.command)).join('|');
  useEffect(() => {
    const kept = new Set(controls.split('|'));
    const gone = before.current.filter((toast) => !kept.has(controlOf(toast.command)));
    if (gone.length === 0) return;
    setLeaving((was) => [...was.filter((each) => !gone.some((toast) => controlOf(toast.command) === controlOf(each.command))), ...gone]);
    // (Not cleared with the effect: another toast going meanwhile must not keep this one.)
    setTimeout(() => setLeaving((was) => was.filter((each) => !gone.includes(each))), leaveMs);
  }, [controls]);
  // After the one above: what was shown, as it was last drawn, for the next comparison.
  useEffect(() => { before.current = toasts; });

  // Each goes when its time is up, though nothing else on the screen changes: one timer, to the
  // next moment anything changes (a toast leaving, a command not yet sent being called waiting).
  const next = Math.min(
    ...toasts.map((toast) => toast.expiresAt),
    ...toasts.filter((toast) => toast.command.state === 'pending').map((toast) => toast.command.createdAt + unsentAfterMs).filter((at) => at > now),
  );
  useEffect(() => {
    if (!Number.isFinite(next)) return;
    const timer = setTimeout(() => look((times) => times + 1), Math.max(next - clock(), 0) + 20);
    return () => clearTimeout(timer);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [next]);

  // Pointed at, touched or focused, nothing leaves; let go, everything shown stays a moment more.
  const hold = () => setHeld((was) => (was && was.until === Infinity ? was : { since: was && was.until > clock() ? was.since : clock(), until: Infinity }));
  const release = () => setHeld((was) => (was ? { since: was.since, until: clock() + graceMs } : was));

  // On the phone the screen's foot makes room for the toasts, so none covers the last row.
  const list = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    const element = list.current;
    const app = element?.closest<HTMLElement>('.app');
    if (!element || !app || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(() => app.style.setProperty('--toasts-height', `${element.offsetHeight}px`));
    observer.observe(element);
    return () => { observer.disconnect(); app.style.removeProperty('--toasts-height'); };
  }, []);

  const dismiss = (id: string) => setHidden((was) => new Set(was).add(id));
  const drawn = [...toasts, ...leaving.filter((each) => !toasts.some((toast) => controlOf(toast.command) === controlOf(each.command)))]
    .sort((a, b) => a.command.createdAt - b.command.createdAt);
  // Three of them took half of a phone's screen: one is shown there, and how many more there are.
  const more = stacked ? 0 : toasts.length - 1;
  useEffect(() => { if (more < 1) setAll(false); }, [more]);
  const first = foremost(toasts);
  const listed = stacked || all || !first ? drawn : drawn.filter((each) => each === first || controlOf(each.command) === controlOf(first.command));

  // Said aloud: what is going on politely, a failure at once.
  const said = (each: Toast) => [describe(each.command), phaseWord(each, now), replyText(each.command.message)].filter(Boolean).join('. ');
  const status = toasts.filter((toast) => toast.phase !== 'failed').map(said).join(' ');
  const alert = toasts.filter((toast) => toast.phase === 'failed').map(said).join(' ');

  return (
    <section
      ref={list} className="toasts" aria-label="Notifications"
      onPointerEnter={(event) => { if (event.pointerType === 'mouse') hold(); }}
      onPointerLeave={(event) => { if (event.pointerType === 'mouse') release(); }}
      onPointerDown={(event) => { if (event.pointerType !== 'mouse') hold(); }}
      onPointerUp={(event) => { if (event.pointerType !== 'mouse') release(); }}
      onPointerCancel={(event) => { if (event.pointerType !== 'mouse') release(); }}
      onFocus={hold}
      onBlur={(event) => { if (!event.currentTarget.contains(event.relatedTarget as Node | null)) release(); }}
    >
      <p className="sr-only" role="status">{status}</p>
      <p className="sr-only" role="alert">{alert}</p>
      {drawn.length > 0 && (
        <ol>
          {listed.map((toast) => {
            const gone = !toasts.includes(toast);
            return (
              <ToastItem
                key={controlOf(toast.command)} toast={toast} word={phaseWord(toast, now)} gone={gone}
                onRetry={() => actions.send(toast.command.type, toast.command.args)}
                onDismiss={() => dismiss(toast.command.id)}
              />
            );
          })}
        </ol>
      )}
      {more > 0 && <button type="button" className="toasts-more" aria-expanded={all} onClick={() => setAll(!all)}>{all ? 'Show one' : `${more} more`}</button>}
    </section>
  );
}

/// One toast. It follows a finger sideways, and goes if let go far enough out.
function ToastItem({ toast, word, gone, onRetry, onDismiss }: { toast: Toast; word: string; gone: boolean; onRetry: () => void; onDismiss: () => void }) {
  const drag = useRef<{ from: number; moved: number } | null>(null);
  const title = describe(toast.command);
  const reply = replyText(toast.command.message);
  const place = (element: HTMLElement, x: number, fade: number) => {
    element.style.transform = x ? `translateX(${x}px)` : '';
    element.style.opacity = fade < 1 ? String(fade) : '';
  };
  const letGo = (element: HTMLElement) => {
    const moved = drag.current?.moved ?? 0;
    drag.current = null;
    element.classList.remove('dragged');
    const width = element.offsetWidth;
    if (width > 0 && Math.abs(moved) > width * swipeOff) {
      place(element, Math.sign(moved) * width * 1.1, 0);
      onDismiss();
    } else place(element, 0, 1);
  };
  return (
    <li
      className={toast.phase + (gone ? ' leaving' : '')} aria-hidden={gone || undefined}
      onPointerDown={(event) => {
        if (gone || event.pointerType === 'mouse' || (event.target as HTMLElement).closest('button')) return;
        drag.current = { from: event.clientX, moved: 0 };
      }}
      onPointerMove={(event) => {
        const now = drag.current;
        if (!now) return;
        now.moved = event.clientX - now.from;
        const element = event.currentTarget;
        if (Math.abs(now.moved) < 6) return;
        if (!element.hasPointerCapture(event.pointerId)) {
          // (Kept by the toast while the finger is off it; a pointer already gone cannot be.)
          try { element.setPointerCapture(event.pointerId); } catch { /* followed while it is over the toast */ }
        }
        element.classList.add('dragged');
        place(element, now.moved, 1 - Math.min(Math.abs(now.moved) / (element.offsetWidth || 1), 1) * 0.6);
      }}
      onPointerUp={(event) => { if (drag.current) letGo(event.currentTarget); }}
      onPointerCancel={(event) => { drag.current = { from: 0, moved: 0 }; letGo(event.currentTarget); }}
    >
      <span className="sign" aria-hidden="true">
        {toast.phase === 'working' ? <i className="spin" /> : <Icon name={toast.phase === 'done' ? 'check' : 'alert'} />}
      </span>
      <div className="words">
        <span className="title"><b>{title}</b><em>{word}</em></span>
        {reply && <p>{reply}</p>}
        {toast.retry && !gone && (
          <button type="button" className="retry" aria-label={`Try ${title} again`} onClick={onRetry}>Try again</button>
        )}
      </div>
      {!gone && (
        <button type="button" className="close" aria-label={`Dismiss ${title}`} onClick={onDismiss}><Icon name="close" /></button>
      )}
    </li>
  );
}
