import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { expect, test } from 'vitest';
import { count, duration, figure, gained, gameTime, hours } from './format';
import { keptFacts, keptReport, plain, plainSpans } from './plain';
import { isMarker, rowName } from './Table';

test('the keys the terminal steps by are taken out of the text', () => {
  expect(plain('WAVE INFO values for Basic by wave ( ,  . another enemy), each line over its own range')).toBe('WAVE INFO values for Basic by wave, each line over its own range');
  expect(plain('Fast: not enough readings yet, or its values have not moved ( ,  . another enemy)')).toBe('Fast: not enough readings yet, or its values have not moved');
  expect(plain('section 1 of 3 ( ,  . ): ')).toBe('section 1 of 3: ');
  expect(plain('   ,  .  pick a battle · Enter opens it · [ ]  the battle before and after · r  the battle in hand')).toBe('');
  expect(plain('   ,  .  pick a run · Enter opens it · { }  the run before and after · r  back')).toBe('');
  expect(plain('battle 1 of 2, as it ended · ] the battle after · r the battle in hand')).toBe('battle 1 of 2, as it ended');
  expect(plain('paused · u carries on')).toBe('paused');
});

test('text with no keys in it is left as it was', () => {
  for (const text of [
    'preset Farm · the card preset in use is Farm · cash $2.49M at wave 161',
    '1 visit · 34 levels for $30.11M · the game paused 29s for them · waiting for: Damage, 132 more for $154.64M',
    'ad gem: 1 claimed, +5 gems, in 1 looks · floating gem: 0 tapped, +0 gems, 0 looks found none',
    'rate 15→16', 'atk ? · hp ?', ' the run so far: 3.15 per rate unit over 319 waves', 'this view needs the STATS tab: run without --no-stats', '',
  ]) expect(plain(text)).toBe(text);
});

test('a span that was only keys is dropped', () => {
  const spans = plainSpans([{ t: 'battle 2 of 2 is shown (the battle in hand)', c: 'muted' }, { t: '   ,  .  pick a battle · Enter opens it', c: 'muted' }]);
  expect(spans).toEqual([{ t: 'battle 2 of 2 is shown (the battle in hand)', c: 'muted' }]);
});

test('no key hint is left anywhere in the kept stream of frames', () => {
  const frames = readFileSync(resolve(process.cwd(), '../../dashboard/testdata/play320.ndjson'), 'utf8');
  const texts = [...frames.matchAll(/"(?:t|title|note|text)":\s*"((?:[^"\\]|\\.)*)"/g)].map(([, text]) => JSON.parse(`"${text}"`) as string);
  expect(texts.length).toBeGreaterThan(100);
  // The stream does carry hints: this fails if the tool stops writing them the way `plain` reads them.
  expect(texts.some((text) => text !== plain(text))).toBe(true);
  for (const text of texts) expect(plain(text)).not.toMatch(/\(\s*,\s+\.|Enter opens|\[ \]|\{ \}|·\s*r\s{1,2}\S/);
});

test('the header facts the Live screen already has as figures are not said again', () => {
  expect(keptFacts(['x5.0', '8.0 s/wave', '450 waves/h', '446.5M coins/h', 'battle 2', '0:42:44'])).toEqual(['8.0 s/wave']);
  expect(keptFacts(['x10', '1125 waves/h', 'reading 3 behind', '12:05'])).toEqual(['reading 3 behind']);
  expect(keptFacts(undefined)).toEqual([]);
  expect(keptReport('coins 544.82M (446.51M/h) · cells 240 (197/h) · game time 4h 55m 33s', true)).toBe('cells 240 (197/h) · game time 4h 55m 33s');
  expect(keptReport('coins 544.82M (446.51M/h) · cells 240 (197/h)', false)).toBe('coins 544.82M (446.51M/h) · cells 240 (197/h)');
  expect(keptReport(undefined, true)).toBe('');
});

test('figures and times are written one way', () => {
  expect(count(1383)).toBe('1,383');
  expect(count(449.6)).toBe('450');
  expect(gained(5)).toBe('+5');
  expect(gained(0)).toBe('0');
  expect(figure(446.51e6)).toBe('446.51M');
  expect(duration(2 * 3600_000 + 5 * 60_000)).toBe('2h 05m');
  expect(duration(41 * 60_000)).toBe('41m 00s');
  expect(hours(30 * 3600_000)).toBe('30h 00m');
  expect(gameTime('41m 0s')).toBe('41m 00s');
  expect(gameTime('18h 2m')).toBe('18h 02m');
  expect(gameTime('3h 58m')).toBe('3h 58m');
  expect(gameTime('1m 44s')).toBe('1m 44s');
});

test('a row to open is named by its own battle or run, not by where it is in the table', () => {
  const col = (title: string) => ({ title, w: 6, right: false });
  const table = { cols: [col(''), col('battle'), col('tier')], keep: 'head' as const, rows: [{ cells: [{ t: '▸' }, { t: '2 ◂' }, { t: '1' }] }, { cells: [{ t: '' }, { t: '1' }, { t: '1' }] }] };
  expect(isMarker(table)).toBe(true);
  expect(rowName(table, 0, 'battle')).toBe('2');
  expect(rowName(table, 1, 'battle')).toBe('1');
  expect(rowName(table, 0, 'run')).toBeNull();
  expect(isMarker({ ...table, cols: [col('wave'), col('battle'), col('tier')] })).toBe(false);
});
