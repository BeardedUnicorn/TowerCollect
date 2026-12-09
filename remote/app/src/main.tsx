import { lazy, StrictMode, Suspense } from 'react';
import { createRoot } from 'react-dom/client';
import './fonts.css';
import './styles.css';

// VITE_FIXTURE=1: no Firebase, the screens fed from a kept stream of the dashboard's frames.
const Root = import.meta.env.VITE_FIXTURE === '1' ? lazy(() => import('./Fixture')) : lazy(() => import('./SignedIn'));

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <Suspense fallback={<div className="app"><div className="gate" /></div>}><Root /></Suspense>
  </StrictMode>,
);
