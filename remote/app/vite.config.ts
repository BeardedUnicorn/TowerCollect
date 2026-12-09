import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { loadEnv } from 'vite';
import { defineConfig } from 'vitest/config';

/// The Firebase project's web OAuth client id: Google sign-in on Android has its token made out
/// to it. From the environment, or from the google-services.json the Android project has.
function googleWebClientId(env: Record<string, string>): string {
  if (env.VITE_GOOGLE_WEB_CLIENT_ID) return env.VITE_GOOGLE_WEB_CLIENT_ID;
  try {
    const path = fileURLToPath(new URL('./src-tauri/gen/android/app/google-services.json', import.meta.url));
    const services = JSON.parse(readFileSync(path, 'utf8'));
    for (const client of services.client ?? []) {
      for (const oauth of client.oauth_client ?? []) if (oauth.client_type === 3) return oauth.client_id;
    }
  } catch {
    // No file: sign-in on Android says what is missing.
  }
  return '';
}

/// The Firebase project's Android app (its key, id, project and sender), for the phone's push
/// token: from google-services.json. Empty without the file, and the app then asks for no token.
function androidFirebase(): { apiKey: string; appId: string; projectId: string; senderId: string } | null {
  try {
    const path = fileURLToPath(new URL('./src-tauri/gen/android/app/google-services.json', import.meta.url));
    const services = JSON.parse(readFileSync(path, 'utf8'));
    const client = (services.client ?? [])[0];
    const apiKey = client?.api_key?.[0]?.current_key;
    const appId = client?.client_info?.mobilesdk_app_id;
    if (!apiKey || !appId) return null;
    return { apiKey, appId, projectId: services.project_info.project_id, senderId: services.project_info.project_number };
  } catch {
    return null;
  }
}

const host = process.env.TAURI_DEV_HOST;

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), 'VITE_');
  return {
    plugins: [react()],
    clearScreen: false,
    define: { __GOOGLE_WEB_CLIENT_ID__: JSON.stringify(googleWebClientId(env)), __ANDROID_FIREBASE__: JSON.stringify(androidFirebase()) },
    server: {
      port: 5173,
      strictPort: true,
      host: host || false,
      hmr: host ? { protocol: 'ws', host, port: 5174 } : undefined,
      // The fixture (dashboard/testdata) is outside this package.
      fs: { allow: ['../..'] },
      watch: { ignored: ['**/src-tauri/**'] },
    },
    build: { target: 'es2022', chunkSizeWarningLimit: 1500 },
    test: { environment: 'jsdom', setupFiles: ['./src/test-setup.ts'] },
  };
});
