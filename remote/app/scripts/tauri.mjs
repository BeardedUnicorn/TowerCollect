// `pnpm tauri …`: Tauri's own command, told which version it builds. The version is worked out from
// git by tools/version.sh and handed over as a piece of config, so no file here holds it (since
// 2026-12-23) and the commands in docs/remote.md are as they were.

import { execFileSync, spawnSync } from 'node:child_process';
import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

/// What makes or runs an app, and so takes --config. Everything else goes as it is: Gradle calls
/// `tauri android android-studio-script` in the middle of a build, and gets its config from that build.
const building = [['build'], ['dev'], ['bundle'], ['android', 'build'], ['android', 'dev'], ['android', 'run']];

/// The arguments with the version put in, right after the command: ahead of a --config of the
/// player's own, which then has the last word, and of a `--` and what follows it.
export function withVersion(args, version, code) {
  const command = building.find((words) => words.every((word, at) => args[at] === word));
  if (!command) return args;
  const config = { version, ...(code ? { bundle: { android: { versionCode: code } } } : {}) };
  return [...args.slice(0, command.length), '--config', JSON.stringify(config), ...args.slice(command.length)];
}

const said = (...asked) => execFileSync(fileURLToPath(new URL('../../../tools/version.sh', import.meta.url)), asked, { encoding: 'utf8' }).trim();

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = withVersion(process.argv.slice(2), said(), Number(said('--code')) || null);
  if (args.length > process.argv.length - 2) console.log(`TowerCollect ${said()} (${said('--commit') || 'no commit known'})`);
  // (pnpm puts this package's node_modules/.bin on the PATH.)
  const { status, error } = spawnSync('tauri', args, { stdio: 'inherit' });
  if (error) console.error(`tauri could not be started (run it as pnpm tauri): ${error.message}`);
  process.exit(status ?? 1);
}
