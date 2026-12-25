import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { expect, test } from 'vitest';
import { count, duration, figure, gained, gameTime, hours } from './format';
import { keptFacts, keptReport, modeWords, namedFacts, news, plain, plainSpans, skipWords } from './plain';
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
  const frames = readFileSync(resolve(process.cwd(), '../protocol/fixtures/play320.ndjson'), 'utf8');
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

test('news is what happened in the game and what went wrong, not what the tool says is its routine', () => {
  const told = (kind: string, text: string, routine?: boolean) => news([{ kind, text, routine } as never]).length === 1;
  for (const text of ['◆ +6 gems from the ad gems (703 now)', '✦ perk 3 taken: the next comes at wave 60', '💨 Second Wind fired (1st this battle)']) expect(told('game', text)).toBe(true);
  expect(told('warning', 'No new wave for a while: checked the screen')).toBe(true);
  expect(told('problem', 'Text recognition is failing')).toBe(true);
  // Which lines are routine is the tool's to say (`LogLine.routine`, since 2026-12-24): nothing is told from the words here.
  expect(told('game', 'STATS swept: 144 rows in 2 s', true)).toBe(false);
  expect(told('game', 'STATS swept: 144 rows in 2 s')).toBe(true);
  expect(told('warning', 'The film of STATS did not cover the list', true)).toBe(false);
  for (const kind of ['change', 'note']) expect(told(kind, 'rate 15→16')).toBe(false);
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

test('a figure that would be written as a thousand of one letter is the next letter\'s one', () => {
  expect(figure(999)).toBe('999');
  expect(figure(999.5)).toBe('999.50');
  expect(figure(999.996)).toBe('1.00K');
  expect(figure(1000)).toBe('1.00K');
  expect(figure(999_990)).toBe('999.99K');
  expect(figure(999_999)).toBe('1.00M');
  expect(figure(1e6)).toBe('1.00M');
  expect(figure(999_995_000)).toBe('1.00B');
  expect(figure(-999_999)).toBe('-1.00M');
  expect(figure(12.5e18)).toBe('12.50Q');
  // Past the last letter there is none to carry to.
  expect(figure(2e36)).toBe('2000.00D');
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

test('what the tool says with no key hint in it is shown as it was written', () => {
  expect(plain('The run has had one battle (Auto-restart starts the next when one ends)')).toBe('The run has had one battle (Auto-restart starts the next when one ends)');
});

test('the game\'s own coins an hour is read from the report line, where it is there', async () => {
  const { gameCoinsPerHour } = await import('./plain');
  expect(gameCoinsPerHour('coins 148 (67/h) · cells 270 (122/h) · game time 8h 50m 56s · at wave 1184')).toBe('67');
  expect(gameCoinsPerHour('coins 544.82M (446.51M/h) · cells 240 (197/h)')).toBe('446.51M');
  expect(gameCoinsPerHour('cells 240 (197/h) · game time 4h 55m 33s')).toBeNull();
  expect(gameCoinsPerHour(undefined)).toBeNull();
});

test('a figure as the game writes it is read back as a number', async () => {
  const { figureRead } = await import('./format');
  expect(figureRead('67')).toBe(67);
  expect(figureRead('3.22B')).toBe(3.22e9);
  expect(figureRead('1,208')).toBe(1208);
  expect(figureRead('446.51M')).toBeCloseTo(446.51e6);
  expect(figureRead('–')).toBeNull();
});

test('the tool\'s short lines are said in words, and what is not read yet as that', () => {
  expect(modeWords('one reading per wave, the battle screen watched on every frame, read by the glyph matcher, with the vote for anything it cannot read')).toBe('Reading every wave');
  expect(modeWords('capturing every 5s, read by the glyph matcher')).toBe('Looking every 5 seconds');
  expect([skipWords('atk ? · hp ?'), skipWords('skips not shown'), skipWords('atk 3% · hp 1%')]).toEqual(['not read yet', 'not shown', 'attack 3% · health 1%']);
});

test('the header\'s facts are figures under their names, and what is no figure is said as it is', () => {
  const { named, said } = namedFacts(['x5.0', '8.0 s/wave', '1125 waves/h', '446.5M coins/h', 'battle 2', '0:42:44', 'reading 3 behind']);
  expect(named.map((each) => `${each.name}: ${each.value}`)).toEqual(['Speed: x5.0', 'A wave takes: 8.0 s', 'Waves / hour: 1,125', 'Capturing for: 0:42:44']);
  expect(said).toEqual(['reading 3 behind']);
  expect(namedFacts(undefined)).toEqual({ named: [], said: [] });
});
