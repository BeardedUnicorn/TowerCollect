import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import { SignIn } from './SignIn';
import { signInTrouble } from './signInWords';

afterEach(cleanup);
const byEmail = () => ({ signIn: vi.fn(async () => {}), create: vi.fn(async () => {}), reset: vi.fn(async () => {}) });
const type = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });

test('an email and a password sign in', async () => {
  const ways = byEmail();
  render(<SignIn onGoogle={async () => {}} byEmail={ways} />);
  const button = screen.getByRole('button', { name: 'Sign in' }) as HTMLButtonElement;
  expect(button.disabled).toBe(true);
  type('Email', ' me@example.com ');
  type('Password', 'secret-1');
  await act(async () => { fireEvent.click(button); });
  expect(ways.signIn).toHaveBeenCalledWith('me@example.com', 'secret-1');
});

test('an account is made, and a password forgotten is sent for', async () => {
  const ways = byEmail();
  render(<SignIn onGoogle={async () => {}} byEmail={ways} />);
  type('Email', 'me@example.com');
  await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Forgot password?' })); });
  expect(ways.reset).toHaveBeenCalledWith('me@example.com');
  expect(screen.getByText(/a link to set a new password is on its way/)).toBeTruthy();
  type('Password', 'secret-1');
  await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Create an account' })); });
  expect(ways.create).toHaveBeenCalledWith('me@example.com', 'secret-1');
});

test('what went wrong is said in words, and a change of mind is not', async () => {
  const ways = byEmail();
  ways.signIn.mockRejectedValueOnce(Object.assign(new Error('Firebase: Error (auth/invalid-credential).'), { code: 'auth/invalid-credential' }));
  render(<SignIn onGoogle={async () => { throw new Error('cancelled'); }} byEmail={ways} />);
  type('Email', 'me@example.com');
  type('Password', 'wrong-1');
  await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Sign in' })); });
  expect(screen.getByRole('status').textContent).toBe('That email and password do not match an account.');
  await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Sign in with Google' })); });
  expect(screen.queryByRole('status')).toBeNull();
  expect(signInTrouble(new Error('something else'))).toBe('something else');
});
