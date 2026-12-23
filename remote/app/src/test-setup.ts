import { afterEach } from 'vitest';
import { clockSetting } from './mac/clock';

// The Mac app's clock follows the system's 12 or 24 hours: the tests read it on 24.
clockSetting.twelve = false;

// jsdom has no ResizeObserver (Recharts sizes itself by one) and no canvas.
class Observer {
  observe() {}
  unobserve() {}
  disconnect() {}
}
globalThis.ResizeObserver ??= Observer as unknown as typeof ResizeObserver;
HTMLCanvasElement.prototype.getContext = (() => null) as typeof HTMLCanvasElement.prototype.getContext;
// What a window keeps between openings (the Mac app's screen and dock) is not kept between tests.
afterEach(() => { window.localStorage.clear(); window.sessionStorage.clear(); });
