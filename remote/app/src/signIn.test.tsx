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

test("Google's button is Google's own, and says it is at work without changing its words", async () => {
  let done = () => {};
  render(<SignIn onGoogle={() => new Promise<void>((finish) => { done = finish; })} byEmail={byEmail()} />);
  const button = screen.getByRole('button', { name: 'Sign in with Google' }) as HTMLButtonElement;
  // Its logo has its four colours.
  expect([...button.querySelectorAll('path')].map((path) => path.getAttribute('fill'))).toEqual(['#EA4335', '#4285F4', '#FBBC05', '#34A853']);
  expect(button.className).toBe('google');
  await act(async () => { fireEvent.click(button); });
  expect([button.className, button.disabled, button.getAttribute('aria-busy')]).toEqual(['google pressed', true, 'true']);
  expect(button.textContent).toBe('Sign in with Google');
  await act(async () => { done(); });
  expect([button.className, button.disabled]).toEqual(['google', false]);
});

test('signing in by email does not set the Google button to work', async () => {
  const ways = byEmail();
  ways.signIn.mockImplementationOnce(() => new Promise(() => {}));
  render(<SignIn onGoogle={async () => {}} byEmail={ways} />);
  type('Email', 'me@example.com');
  type('Password', 'secret-1');
  await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Sign in' })); });
  const google = screen.getByRole('button', { name: 'Sign in with Google' }) as HTMLButtonElement;
  expect([google.className, google.disabled]).toEqual(['google', true]);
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

test('Create an account and Forgot password can always be pressed, and say what they need', async () => {
  const ways = byEmail();
  render(<SignIn onGoogle={async () => {}} byEmail={ways} />);
  const create = screen.getByRole('button', { name: 'Create an account' }) as HTMLButtonElement;
  const forgot = screen.getByRole('button', { name: 'Forgot password?' }) as HTMLButtonElement;
  expect([create.disabled, forgot.disabled]).toEqual([false, false]);
  await act(async () => { fireEvent.click(forgot); });
  expect(screen.getByText(/Type your email above/)).toBeTruthy();
  expect(ways.reset).not.toHaveBeenCalled();
  await act(async () => { fireEvent.click(create); });
  expect(screen.getByText(/type an email and a password of six characters or more/)).toBeTruthy();
  expect(ways.create).not.toHaveBeenCalled();
  type('Email', 'me@example.com');
  await act(async () => { fireEvent.click(forgot); });
  expect(ways.reset).toHaveBeenCalledWith('me@example.com');
  type('Password', 'secret-1');
  await act(async () => { fireEvent.click(create); });
  expect(ways.create).toHaveBeenCalledWith('me@example.com', 'secret-1');
});

test('a phone with no Google account is told so, not "No credentials available"', () => {
  expect(signInTrouble(new Error('No credentials available'))).toMatch(/no Google account/);
});
