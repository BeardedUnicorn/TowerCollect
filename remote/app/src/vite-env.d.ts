/// <reference types="vite/client" />
declare const __GOOGLE_WEB_CLIENT_ID__: string;
declare const __ANDROID_FIREBASE__: { apiKey: string; appId: string; projectId: string; senderId: string } | null;
declare const __APP_BUILD__: { version: string; commit: string; at: number };

/// A sample made of real runs, or null (vite.config.ts, VITE_FIXTURE_REAL).
declare module 'virtual:real-fixture' {
  const real: {
    madeAt: number; frames: string;
    history: import('@towercollect/protocol').RunSummary[]; catalog: import('@towercollect/protocol').Catalog | null;
    widget: import('@towercollect/protocol').WidgetSummary | null; status: import('@towercollect/protocol').RemoteStatus | null;
  } | null;
  export default real;
}
