import { lazy, StrictMode, Suspense } from 'react';
import { createRoot } from 'react-dom/client';
import './fonts.css';
import './styles.css';

import { Failed } from './Failed';
import { isMacApp } from './mac/platform';

// VITE_FIXTURE=1: no Firebase, the screens fed from a kept stream of the dashboard's frames.
// The Mac app (or VITE_LOCAL=1 in a browser): the agent on this Mac, and no Firebase.
const Root = import.meta.env.VITE_FIXTURE === '1' ? lazy(() => import('./Fixture'))
  : isMacApp() || import.meta.env.VITE_LOCAL === '1' ? lazy(() => import('./mac/MacRoot'))
  : lazy(() => import('./SignedIn'));

// The phone's own font size reaches the page as a zoom of its text alone: the boxes stay as they
// were. How much is measured, and the page told (styles.css, `data-text`), so the few places laid
// out side by side for ordinary text are stacked when it is at its largest.
function tellTextSize() {
  const probe = document.createElement('span');
  probe.style.cssText = 'position:absolute;visibility:hidden;font:100px/1 sans-serif;padding:0;border:0';
  probe.textContent = 'M';
  document.body.append(probe);
  const scale = probe.getBoundingClientRect().height / 100;
  probe.remove();
  if (scale >= 1.6) document.documentElement.dataset.text = 'largest';
  else delete document.documentElement.dataset.text;
}
if (!isMacApp()) {
  tellTextSize();
  document.addEventListener('visibilitychange', () => { if (!document.hidden) tellTextSize(); });
}

const root = document.getElementById('root');
if (root) {
  createRoot(root).render(
    <StrictMode>
      <Failed><Suspense fallback={<div className="app"><div className="gate" /></div>}><Root /></Suspense></Failed>
    </StrictMode>,
  );
}
