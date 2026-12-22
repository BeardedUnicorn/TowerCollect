// Sheets over sheets: the phone's Back, and a sheet's own buttons, close the one on top alone.

import { useState } from 'react';
import { act } from 'react';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import { ConfirmButton, Sheet } from './ui';

afterEach(cleanup);

const settle = () => act(async () => { await new Promise((done) => setTimeout(done, 50)); });

function Stacked() {
  const [lower, setLower] = useState(false);
  const [upper, setUpper] = useState(false);
  return (
    <>
      <button type="button" onClick={() => setLower(true)}>Open lower</button>
      <Sheet open={lower} onClose={() => setLower(false)} label="lower">
        <button type="button" onClick={() => setUpper(true)}>Open upper</button>
        <Sheet open={upper} onClose={() => setUpper(false)} label="upper">
          <button type="button" onClick={() => setUpper(false)}>Done</button>
        </Sheet>
      </Sheet>
    </>
  );
}

const open = () => screen.queryAllByRole('dialog').map((each) => each.getAttribute('aria-label'));

test('closing the upper of two sheets by its button leaves the lower open', async () => {
  render(<Stacked />);
  fireEvent.click(screen.getByRole('button', { name: 'Open lower' }));
  await settle();
  fireEvent.click(screen.getByRole('button', { name: 'Open upper' }));
  await settle();
  expect(open()).toEqual(['lower', 'upper']);
  fireEvent.click(screen.getByRole('button', { name: 'Done' }));
  await settle();
  expect(open()).toEqual(['lower']);
  // The phone's Back then closes the lower one, and only that.
  window.history.back();
  await settle();
  expect(open()).toEqual([]);
});

test('the phone\'s Back closes the upper of two sheets, then the lower', async () => {
  render(<Stacked />);
  fireEvent.click(screen.getByRole('button', { name: 'Open lower' }));
  await settle();
  fireEvent.click(screen.getByRole('button', { name: 'Open upper' }));
  await settle();
  window.history.back();
  await settle();
  expect(open()).toEqual(['lower']);
  window.history.back();
  await settle();
  expect(open()).toEqual([]);
});

test('a sheet takes the keyboard: the focus goes to Cancel, stays inside, and goes back when it closes', async () => {
  const onConfirm = vi.fn();
  render(<ConfirmButton label="Stop tool" title="Stop TowerCollect?" question="The capture ends." confirm="Stop the tool" tone="bad" onConfirm={onConfirm} />);
  const opener = screen.getByRole('button', { name: 'Stop tool' });
  opener.focus();
  fireEvent.click(opener);
  const dialog = screen.getByRole('dialog', { name: 'Stop TowerCollect?' });
  expect(within(dialog).getByRole('heading').textContent).toBe('Stop TowerCollect?');
  expect(document.activeElement?.textContent).toBe('Cancel');
  // Tab goes to the other button, and round to the first again: never out of the sheet.
  fireEvent.keyDown(window, { key: 'Tab' });
  expect(document.activeElement?.textContent).toBe('Stop the tool');
  fireEvent.keyDown(window, { key: 'Tab' });
  expect(document.activeElement?.textContent).toBe('Cancel');
  fireEvent.keyDown(window, { key: 'Tab', shiftKey: true });
  expect(document.activeElement?.textContent).toBe('Stop the tool');
  fireEvent.keyDown(window, { key: 'Escape' });
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  expect(document.activeElement).toBe(opener);
  expect(onConfirm).not.toHaveBeenCalled();
});

test('a question is drawn at the top of the app, not within the button that asks it, where the page beside it could cover it', () => {
  const view = render(
    <div className="mac-app">
      <div className="start-foot"><ConfirmButton label="Start Tier 7" question="If the game is in a battle, end it?" confirm="Start Tier 7" onConfirm={() => undefined} /></div>
      <div className="start-side">Presets</div>
    </div>,
  );
  fireEvent.click(view.getByRole('button', { name: 'Start Tier 7' }));
  const sheet = view.getByRole('dialog', { name: 'Start Tier 7' });
  expect(sheet.closest('.start-foot')).toBeNull();
  expect(sheet.closest('.sheet-back')?.parentElement).toBe(view.container.querySelector('.mac-app'));
});
