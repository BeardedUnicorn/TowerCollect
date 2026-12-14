// The page failing as it is drawn: said, with a way to start again, in place of an empty window.

import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { Failed } from './Failed';

afterEach(cleanup);

function Broken(): never {
  throw new Error('a frame of a shape nobody thought of');
}

it('says what went wrong when the page fails as it is drawn, and draws the page when it does not', () => {
  const said = vi.spyOn(console, 'error').mockImplementation(() => {});
  render(<Failed><Broken /></Failed>);
  expect(screen.getByRole('alert').textContent).toContain('Something went wrong here');
  expect(screen.getByRole('alert').textContent).toContain('a frame of a shape nobody thought of');
  expect(screen.getByRole('button', { name: 'Reload' })).toBeTruthy();
  said.mockRestore();
  cleanup();
  render(<Failed><p>the page</p></Failed>);
  expect(screen.getByText('the page')).toBeTruthy();
  expect(screen.queryByRole('alert')).toBeNull();
});
