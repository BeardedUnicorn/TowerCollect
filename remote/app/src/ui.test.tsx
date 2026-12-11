// Sheets over sheets: the phone's Back, and a sheet's own buttons, close the one on top alone.

import { useState } from 'react';
import { act } from 'react';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, test } from 'vitest';
import { Sheet } from './ui';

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
