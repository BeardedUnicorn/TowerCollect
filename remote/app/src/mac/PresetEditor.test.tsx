// The upgrade presets' editor: what a change writes, and what it leaves alone.

import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { act, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { PresetsSaved } from '@towercollect/protocol/presets';
import { PresetEditor, type PresetsDesk, type PresetsDraft } from './PresetEditor';
import { copyPreset, entriesOf, fileOf, moveEntry, nameTaken, perksOf, presetIn, setEntry, setPerks, statNamed, textOf, withGoal, wrongWith, type PresetFile } from './presetEdit';

afterEach(cleanup);

const text = `${JSON.stringify({
  _about: 'mine',
  Farm: { notes: 'why it is so', everyWaves: 12, cardPresets: ['DATA'], somethingNew: { a: 1 }, buy: [{ stat: 'Health', gain: 50, why: 'cheap rows' }, { stat: 'Damage', to: 'max' }, { stat: 'Cash Bonus', to: 100, fromWave: 20 }] },
  Push: { buy: [{ stat: 'Health', to: 'max' }] },
}, null, 2)}\n`;
const file = fileOf(text) as PresetFile;
const stats = [{ name: 'Damage', tab: 'attack', max: 6000 }, { name: 'Health', tab: 'defense', max: 6000 }, { name: 'Cash Bonus', tab: 'utility', max: 149 }];

describe('the file', () => {
  it('is written back as it was read, notes and unknown fields and all', () => {
    expect(textOf(file)).toBe(text);
    expect(textOf(moveEntry(moveEntry(file, 'Farm', 0, 2), 'Farm', 2, 0))).toBe(text);
  });

  it('has only the field changed that was changed', () => {
    const [health] = entriesOf(presetIn(file, 'Farm'));
    expect(textOf(setEntry(file, 'Farm', 0, withGoal(health, 'gain', 75)))).toBe(text.replace('"gain": 50', '"gain": 75'));
    // (The goal stands where the old one stood.)
    expect(Object.keys(withGoal(health, 'max', 1))).toEqual(['stat', 'to', 'why']);
  });

  // A file written by hand may name an upgrade as the SDK does, or without the spaces: the tool takes both.
  it('knows an upgrade by either name the tool takes it by, whatever its case, spaces and slashes', () => {
    const named = [...stats, { name: 'Defense %', stat: 'Defense Percent', tab: 'defense', max: 6000 }, { name: 'Damage / Meter', tab: 'attack', max: 200 }];
    expect(statNamed(named, 'Defense Percent')?.name).toBe('Defense %');
    expect(statNamed(named, 'defense %')?.name).toBe('Defense %');
    expect(statNamed(named, 'damage/meter')?.name).toBe('Damage / Meter');
    expect(statNamed(named, 'Thorns')).toBeUndefined();
    expect(wrongWith({ stat: 'Defense Percent', to: 100 }, named)).toBeNull();
    expect(wrongWith({ stat: 'Defense Percent', to: 7000 }, named)).toBe('Defense % goes no higher than 6000.');
  });

  it('copies a preset without what only one may answer to', () => {
    const copied = copyPreset(file, 'Farm', 'Night');
    expect(Object.keys(copied.root)).toEqual(['_about', 'Farm', 'Night', 'Push']);
    expect(presetIn(copied, 'Night').cardPresets).toBeUndefined();
    expect(nameTaken(file, ' data ')).toMatch(/already/);
    expect(nameTaken(file, 'Night')).toBeNull();
  });
});

describe('a card swapped in the battle', () => {
  it('is shown with the wave it is made from, and kept as it is in the file', async () => {
    const late = text.replace('"Farm": {', '"Farm": {\n    "lateSwap": { "out": "Cash", "in": "Land Mine Stun", "wave": 3000 },');
    const desk = { ...aDesk(), read: vi.fn(async () => ({ text: late, stamp: 'before', stats, perks: [], capturing: false })) };
    render(<Editor desk={desk} />);
    const kept = await screen.findByRole('list', { name: 'kept as it is in the file' });
    expect(kept.textContent).toContain('From wave 3,000Cash out, Land Mine Stun in');
  });
});

describe('a preset\'s perks', () => {
  it('are written without touching the rest, and go with the last of them', () => {
    const ranked = setPerks(file, 'Farm', 'rank', ['Orbs +1']);
    expect(presetIn(ranked, 'Farm')).toEqual({ ...presetIn(file, 'Farm'), perks: { rank: ['Orbs +1'] } });
    expect(textOf(setPerks(ranked, 'Farm', 'rank', []))).toBe(text);
    // (Two presets may be played with the same: a copy keeps them.)
    expect(perksOf(presetIn(copyPreset(ranked, 'Farm', 'Night'), 'Night'), 'rank')).toEqual(['Orbs +1']);
  });

  it('are added, moved and taken out, each perk once, with what is past today\'s slots marked', async () => {
    const desk = { ...aDesk(), read: vi.fn(async () => ({ text, stamp: 'before', stats, perks: ['Orbs +1', 'x1.15 Damage', 'x1.20 Max Health'], perkSlots: { ban: 1, rank: 1 }, capturing: false })) };
    render(<Editor desk={desk} />);
    const add = (list: string, perk: string) => fireEvent.change(screen.getByRole('combobox', { name: `add to: ${list}` }), { target: { value: perk } });
    await screen.findByText(/bans and ranking stay as they are/);
    add('Never offered', 'x1.15 Damage');
    expect(within(screen.getByRole('combobox', { name: 'add to: Auto Pick, in this order' })).queryByRole('option', { name: 'x1.15 Damage' })).toBeNull();
    add('Auto Pick, in this order', 'Orbs +1');
    add('Auto Pick, in this order', 'x1.20 Max Health');
    fireEvent.keyDown(screen.getByRole('button', { name: /^move x1\.20 Max Health/ }), { key: 'ArrowUp' });
    const ranked = () => within(screen.getByRole('list', { name: 'Auto Pick, in this order' })).getAllByRole('listitem');
    expect(ranked().map((row) => row.querySelector('.perk-name')!.textContent)).toEqual(['x1.20 Max Health', 'Orbs +1']);
    expect(ranked().map((row) => row.classList.contains('past'))).toEqual([false, true]);
    fireEvent.click(screen.getByRole('button', { name: 'take out x1.15 Damage' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await screen.findByText(/^Saved\./);
    expect(JSON.parse(desk.save.mock.calls[0][0]).Farm.perks).toEqual({ rank: ['x1.20 Max Health', 'Orbs +1'] });
  });
});

function Editor({ desk, capturing = false }: { desk: PresetsDesk; capturing?: boolean }) {
  const draft = useState<PresetsDraft | null>(null);
  return <PresetEditor desk={desk} draft={draft} cards={['Farm', 'Push', 'DATA', 'Rush']} history={[]} capturing={capturing} onBack={() => {}} />;
}
const aDesk = (answer: PresetsSaved = { ok: true, stamp: 'after', backup: 'out/presets-backup/x.json' }) => ({
  read: vi.fn(async () => ({ text, stamp: 'before', stats, capturing: false })),
  save: vi.fn(async (_text: string, _stamp: string): Promise<PresetsSaved> => answer),
  try: vi.fn(async () => ({ why: 'no' })),
});
const rows = () => within(screen.getByRole('list', { name: 'what is bought, in order' })).getAllByRole('listitem');
const order = () => rows().map((row) => (within(row).getByRole('combobox', { name: /^upgrade/ }) as HTMLSelectElement).value);

describe('the editor', () => {
  it('says a row\'s own place again after a move by number, so that leaving the field again moves nothing', async () => {
    render(<Editor desk={aDesk()} />);
    await screen.findByRole('button', { name: /^move Health/ });
    const before = order();
    const place = screen.getByRole('textbox', { name: `place of ${before[2]}` }) as HTMLInputElement;
    fireEvent.change(place, { target: { value: '1' } });
    fireEvent.blur(place);
    const moved = [before[2], before[0], before[1]];
    expect(order()).toEqual(moved);
    // The third row's field is the third row's: it says 3, and left again it moves nothing.
    const third = screen.getByRole('textbox', { name: `place of ${moved[2]}` }) as HTMLInputElement;
    expect(third.value).toBe('3');
    fireEvent.blur(third);
    expect(order()).toEqual(moved);
  });

  it('keeps what was changed while a save was being checked, as changes not saved yet', async () => {
    let answer: (said: PresetsSaved) => void = () => {};
    const desk = { ...aDesk(), save: vi.fn((_text: string, _stamp: string) => new Promise<PresetsSaved>((resolve) => { answer = resolve; })) };
    render(<Editor desk={desk} />);
    fireEvent.keyDown(await screen.findByRole('button', { name: /^move Health/ }), { key: 'ArrowDown' });
    const saved = order();
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    // Changed again while the tool reads the file through.
    fireEvent.keyDown(screen.getByRole('button', { name: /^move Health/ }), { key: 'ArrowDown' });
    const later = order();
    expect(later).not.toEqual(saved);
    await act(async () => { answer({ ok: true, stamp: 'after', backup: 'out/presets-backup/x.json' }); });
    expect(order()).toEqual(later);
    // And it is still to be saved: the file has the order of the first press.
    expect((screen.getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(false);
  });

  it('moves an entry by its handle\'s arrow keys and by a new number, and saves over the file it read', async () => {
    const desk = aDesk();
    render(<Editor desk={desk} />);
    fireEvent.keyDown(await screen.findByRole('button', { name: /^move Health/ }), { key: 'ArrowDown' });
    expect(order()).toEqual(['Damage', 'Health', 'Cash Bonus']);
    const place = screen.getByRole('textbox', { name: 'place of Cash Bonus' });
    fireEvent.change(place, { target: { value: '1' } });
    expect(order()[2]).toBe('Cash Bonus');
    fireEvent.blur(place);
    expect(order()).toEqual(['Cash Bonus', 'Damage', 'Health']);
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await screen.findByText(/^Saved\./);
    const [written, stamp] = desk.save.mock.calls[0];
    expect(stamp).toBe('before');
    expect(JSON.parse(written).Farm).toMatchObject({ notes: 'why it is so', somethingNew: { a: 1 }, buy: [{ stat: 'Cash Bonus', to: 100, fromWave: 20 }, { stat: 'Damage' }, { why: 'cheap rows' }] });
    expect(screen.getByRole('button', { name: 'Save' })).toHaveProperty('disabled', true);
  });

  it('marks the entry the tool would not take, and keeps the changes', async () => {
    const desk = aDesk({ ok: false, why: 'no such thing', preset: 'Farm', entry: 2 });
    render(<Editor desk={desk} />);
    fireEvent.change(await screen.findByRole('textbox', { name: 'level 1' }), { target: { value: '80' } });
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(rows()[1].className).toContain('wrong'));
    expect(rows()[1].textContent).toContain('No such thing.');
    expect(screen.getByRole('textbox', { name: 'level 1' })).toHaveProperty('value', '80');
  });

  it('says so where the file was changed outside the app, and reads it again only when asked', async () => {
    const desk = aDesk({ ok: false, changed: true, why: 'changed' });
    render(<Editor desk={desk} />);
    fireEvent.click(await screen.findByRole('button', { name: 'take Damage out, 2' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const again = await screen.findByRole('button', { name: 'Read it again' });
    expect([desk.read.mock.calls.length, order()]).toEqual([1, ['Health', 'Cash Bonus']]);
    fireEvent.click(again);
    await waitFor(() => expect(order()).toEqual(['Health', 'Damage', 'Cash Bonus']));
  });

  it('takes no level beyond an upgrade\'s highest', async () => {
    render(<Editor desk={aDesk()} />);
    const level = await screen.findByRole('textbox', { name: 'level 3' });
    fireEvent.change(level, { target: { value: '900' } });
    fireEvent.blur(level);
    expect(level).toHaveProperty('value', '149');
    // Another upgrade with a lower highest takes the level down with it.
    const first = screen.getByRole('textbox', { name: 'level 1' });
    fireEvent.change(first, { target: { value: '3000' } });
    fireEvent.change(screen.getByRole('combobox', { name: 'upgrade 1' }), { target: { value: 'Cash Bonus' } });
    expect(first).toHaveProperty('value', '149');
  });

  it('says which preset a tournament is bought for by, and writes the change to that preset alone', async () => {
    const desk = aDesk();
    render(<Editor desk={desk} />);
    const tournaments = await screen.findByRole('switch', { name: 'bought by in a tournament' });
    expect(tournaments.getAttribute('aria-checked')).toBe('false');
    fireEvent.click(tournaments);
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await screen.findByText(/^Saved\./);
    const written = JSON.parse(desk.save.mock.calls[0][0]);
    expect(written.Farm.tournament).toBe(true);
    expect('tournament' in written.Push).toBe(false);
    // Turned off again, the key is gone, not false.
    fireEvent.click(screen.getByRole('switch', { name: 'bought by in a tournament' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(desk.save.mock.calls.length).toBe(2));
    expect('tournament' in JSON.parse(desk.save.mock.calls[1][0]).Farm).toBe(false);
  });

  it('tells a player with a capture running that its next battle takes the presets up', async () => {
    render(<Editor desk={aDesk()} capturing />);
    fireEvent.click(await screen.findByRole('button', { name: 'Rush' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    // (Until 2026-12-27 it went on with those it was started with, and said so.)
    expect(await screen.findByText(/takes these up at its next battle: the current battle is bought for as it was/)).toBeTruthy();
    expect(screen.getByText(/played again once it has ended/)).toBeTruthy();
  });
});
