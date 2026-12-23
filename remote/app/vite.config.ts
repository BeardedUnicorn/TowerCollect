import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { loadEnv, type Plugin } from 'vite';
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

/// The Mac app in a browser (VITE_LOCAL=1): where the agent on this Mac listens, read from its
/// ui.json for the page, which cannot read a file (mac/MacRoot.tsx). The dev server's alone; another
/// site's page cannot read it (no CORS header), and the agent still asks for the token and the origin.
function macLink(): Plugin {
  return {
    name: 'towercollect-mac-link',
    configureServer(server) {
      server.middlewares.use('/__mac-link', (_request, response) => {
        const support = process.env.TOWER_REMOTE_SUPPORT ?? `${homedir()}/Library/Application Support/towercollect`;
        response.setHeader('content-type', 'application/json');
        response.setHeader('cache-control', 'no-store');
        try {
          response.end(readFileSync(`${support}/ui.json`));
        } catch {
          response.end('null');
        }
      });
    },
  };
}

/// A sample made of real runs (scripts/real-fixture.mjs writes the file VITE_FIXTURE_REAL names),
/// for a fixture build to show in place of the made-up battle. Null without it.
function realFixture(file: string | undefined): Plugin {
  const id = 'virtual:real-fixture';
  return {
    name: 'towercollect-real-fixture',
    resolveId: (source) => (source === id ? '\0' + id : null),
    load: (found) => (found === '\0' + id ? `export default ${file ? readFileSync(file, 'utf8') : 'null'};` : null),
  };
}

/// What tools/version.sh says of this checkout: its version, or its commit with --commit.
function versionSaid(...asked: string[]): string {
  try {
    return execFileSync(fileURLToPath(new URL('../../tools/version.sh', import.meta.url)), asked, { encoding: 'utf8' }).trim();
  } catch {
    return '';
  }
}

const host = process.env.TAURI_DEV_HOST;

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), 'VITE_');
  return {
    plugins: [react(), realFixture(env.VITE_FIXTURE_REAL), ...(env.VITE_LOCAL === '1' ? [macLink()] : [])],
    clearScreen: false,
    define: {
      __GOOGLE_WEB_CLIENT_ID__: JSON.stringify(googleWebClientId(env)), __ANDROID_FIREBASE__: JSON.stringify(androidFirebase()),
      // Which build this is: the Mac app says it beside the agent's and the tool's (they are built apart), the phone by its account.
      __APP_BUILD__: JSON.stringify({ version: versionSaid(), commit: versionSaid('--commit'), at: Date.now() }),
    },
    server: {
      port: 5173,
      strictPort: true,
      host: host || false,
      hmr: host ? { protocol: 'ws', host, port: 5174 } : undefined,
      // The fixture (remote/protocol/fixtures) is outside this package.
      fs: { allow: ['../..'] },
      watch: { ignored: ['**/src-tauri/**'] },
    },
    build: { target: 'es2022', chunkSizeWarningLimit: 1500 },
    test: { environment: 'jsdom', setupFiles: ['./src/test-setup.ts'] },
  };
});
