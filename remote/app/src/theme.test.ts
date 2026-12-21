import { expect, test } from 'vitest';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { palette } from '@towercollect/protocol';
import { chrome, colour, named, tokens } from './theme';

const css = readFileSync(resolve(process.cwd(), 'src/styles.css'), 'utf8');

test('the stylesheet and the charts have one set of colours', () => {
  for (const [name, value] of Object.entries(tokens)) expect(css).toContain(`${name}: ${value}`);
});

test('every colour the tool can name is drawn', () => {
  // The terminal's palette is the list of names; a frame of the kept stream may use any of them.
  for (const name of Object.keys(palette)) expect(named[name], name).toMatch(/^#[0-9a-f]{6}$/);
  const frames = readFileSync(resolve(process.cwd(), '../protocol/fixtures/play320.ndjson'), 'utf8');
  for (const [, name] of frames.matchAll(/"c":\s*"([^"]+)"/g)) expect(named[name], name).toBeDefined();
  expect(colour('nothing of the kind')).toBe(chrome.text);
});

function luminance(hex: string): number {
  const [r, g, b] = [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16) / 255).map((part) => (part <= 0.03928 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function contrast(a: string, b: string): number {
  const [light, dark] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (light + 0.05) / (dark + 0.05);
}

test('text can be read on every surface it is put on', () => {
  const surfaces = [chrome.canvas, chrome.surface1, chrome.surface2, chrome.surface3];
  const inks = [chrome.text, chrome.text2, chrome.live, chrome.paused, chrome.bad, chrome.coins, chrome.gems, chrome.cells, chrome.info, ...Object.values(named).filter((value) => !surfaces.includes(value as typeof surfaces[number]) && value !== chrome.rule2)];
  for (const surface of surfaces) for (const ink of inks) expect(contrast(ink, surface), `${ink} on ${surface}`).toBeGreaterThanOrEqual(4.5);
  // The quietest text is kept off the raised surfaces.
  for (const surface of [chrome.canvas, chrome.surface1, chrome.surface2]) expect(contrast(chrome.text3, surface), `${chrome.text3} on ${surface}`).toBeGreaterThanOrEqual(4.5);
  // What is drawn and not written (a chart's bar) is told from its pane at 3 to 1.
  for (const surface of [chrome.canvas, chrome.surface1]) expect(contrast(chrome.bar, surface), `${chrome.bar} on ${surface}`).toBeGreaterThanOrEqual(3);
  // What a solid button is written in.
  expect(contrast(chrome.canvas, chrome.text)).toBeGreaterThanOrEqual(7);
});
