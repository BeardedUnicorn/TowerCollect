import { describe, expect, it } from 'vitest';
// @ts-expect-error A script of node's, with no types of its own.
import { withVersion } from '../scripts/tauri.mjs';

const config = JSON.stringify({ version: '0.2.7', bundle: { android: { versionCode: 2511 } } });

describe('the version a build is given', () => {
  it('goes to every command that makes an app, right after its name', () => {
    expect(withVersion(['build', '--bundles', 'app'], '0.2.7', 2511)).toEqual(['build', '--config', config, '--bundles', 'app']);
    expect(withVersion(['android', 'build', '--debug', '--apk'], '0.2.7', 2511)).toEqual(['android', 'build', '--config', config, '--debug', '--apk']);
    expect(withVersion(['android', 'dev', '--', '--locked'], '0.2.7', 2511)).toEqual(['android', 'dev', '--config', config, '--', '--locked']);
  });

  it('leaves alone what Gradle asks in the middle of a build, and what makes nothing', () => {
    for (const args of [['android', 'android-studio-script', '--release'], ['android', 'init'], ['icon', 'a.svg'], ['--help'], []]) {
      expect(withVersion(args, '0.2.7', 2511)).toEqual(args);
    }
  });

  it('says no Android code where the commits could not be counted', () => {
    expect(withVersion(['build'], '0.0.0', null)).toEqual(['build', '--config', '{"version":"0.0.0"}']);
  });
});
