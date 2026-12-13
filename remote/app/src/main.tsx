import { lazy, StrictMode, Suspense } from 'react';
import { createRoot } from 'react-dom/client';
import './fonts.css';
import './styles.css';

import { isMacApp } from './mac/platform';

// VITE_FIXTURE=1: no Firebase, the screens fed from a kept stream of the dashboard's frames.
// The Mac app (or VITE_LOCAL=1 in a browser): the agent on this Mac, and no Firebase.
const Root = import.meta.env.VITE_FIXTURE === '1' ? lazy(() => import('./Fixture'))
  : isMacApp() || import.meta.env.VITE_LOCAL === '1' ? lazy(() => import('./mac/MacRoot'))
  : lazy(() => import('./SignedIn'));

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <Suspense fallback={<div className="app"><div className="gate" /></div>}><Root /></Suspense>
  </StrictMode>,
);
