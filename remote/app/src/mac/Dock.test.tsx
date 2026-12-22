// The logs' rows and the drawer they are in: a message is one row, whatever its length, and the drawer is as wide as it is left.

import { act, cleanup, fireEvent, render, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { agentLines, LogLines, logParts, Logs, logsWidth, LogTools, runLines } from './Dock';
import { logAll } from './keys';
import type { MacData } from './macRemote';

afterEach(() => { cleanup(); window.localStorage.clear(); });

const said = [
  { id: 1, kind: 'note', text: 'Getting ready…' },
  { id: 2, kind: 'note', text: '' },
  { id: 3, kind: 'note', text: '  collect    auto: every wave while this tier has under 3 battles recorded in full' },
  { id: 4, kind: 'wave', text: '16:59:42  T6 W 5684 │ chances as before' },
  { id: 5, kind: 'vote', text: '          · W5684 the vote read 12,760' },
];
const data = { log: said, agentLog: [{ at: 0, area: 'agent', text: 'the agent is up' }] } as unknown as MacData;
const drawer = () => <Logs data={data} logFilter={logAll} onLogFilter={() => {}} onClose={() => {}} news={{}} reveal={0} revealed={{ current: 0 }} />;

describe('the rows of a log', () => {
  it('a line is its time and what it says, and one with no time has none made up for it', () => {
    expect(logParts('16:59:42  T6 W 5684 │ B  5')).toEqual({ time: '16:59:42', text: 'T6 W 5684 │ B  5' });
    expect(logParts('Getting ready…')).toEqual({ text: 'Getting ready…' });
    // The ten spaces that stand for a time go; the two before a step of the setting up do not.
    expect(logParts('          · noted for training')).toEqual({ text: '· noted for training' });
    expect(logParts('  ✓ modal open')).toEqual({ text: '  ✓ modal open' });
    // A line within a line would be a second row of one message.
    expect(logParts('17:00:00  one\n  two')).toEqual({ time: '17:00:00', text: 'one two' });
  });

  it('every message has a row of its own with the times in a column, and an empty line has none', () => {
    const { container } = render(<LogLines lines={runLines(said)} wrap={false} label="Run log" empty="" />);
    const rows = [...container.querySelectorAll('.mac-log-rows > p')];
    expect(rows.map((row) => row.firstElementChild?.textContent?.trim())).toEqual(['', '', '16:59:42', '']);
    expect(rows[1].className).toContain('step');
    expect(agentLines(data.agentLog)[0].time).toMatch(/^\d\d:\d\d:\d\d$/);
  });

  it('the copy is the lines as they were written, whichever way they are drawn', () => {
    const writeText = vi.fn(() => Promise.resolve());
    Object.assign(navigator, { clipboard: { writeText } });
    const { getByRole } = render(<LogTools find="" onFind={() => {}} lines={runLines(said)} wrap={false} onWrap={() => {}} />);
    fireEvent.click(getByRole('button', { name: 'Copy' }));
    expect(writeText).toHaveBeenCalledWith(said.filter((line) => line.text !== '').map((line) => line.text).join('\n'));
  });

  it('reading on sideways does not stop it from following, and scrolling back does', () => {
    const { container, queryByRole } = render(<LogLines lines={runLines(said)} wrap={false} label="Run log" empty="" />);
    const log = container.querySelector<HTMLElement>('.mac-log')!;
    Object.defineProperties(log, { scrollHeight: { value: 1000 }, clientHeight: { value: 200 }, scrollWidth: { value: 2000 }, clientWidth: { value: 500 } });
    log.scrollTop = 800;
    log.scrollLeft = 300;
    fireEvent.scroll(log);
    expect(queryByRole('button', { name: /Jump to latest/ })).toBeNull();
    log.scrollTop = 100;
    fireEvent.scroll(log);
    expect(queryByRole('button', { name: /Jump to latest/ })).not.toBeNull();
  });

  it('the arrows are the log\'s while its rows go on past its edge, and the dashboard\'s otherwise', () => {
    const { container } = render(<LogLines lines={runLines(said)} wrap={false} label="Run log" empty="" />);
    const log = container.querySelector<HTMLElement>('.mac-log')!, heard = vi.fn();
    window.addEventListener('keydown', heard);
    fireEvent.keyDown(log, { key: 'ArrowRight' });
    expect(heard).toHaveBeenCalledTimes(1);
    Object.defineProperties(log, { scrollWidth: { value: 2000 }, clientWidth: { value: 500 } });
    fireEvent.keyDown(log, { key: 'ArrowRight' });
    expect(heard).toHaveBeenCalledTimes(1);
    fireEvent.keyDown(log, { key: 'l' });
    expect(heard).toHaveBeenCalledTimes(2);
    window.removeEventListener('keydown', heard);
  });

  it('messages are one row each until Wrap is pressed, and that is kept', () => {
    const first = render(drawer());
    expect(first.container.querySelector('.mac-log.wrap')).toBeNull();
    fireEvent.click(within(first.container).getByRole('button', { name: 'Wrap' }));
    expect(first.container.querySelector('.mac-log.wrap')).not.toBeNull();
    first.unmount();
    const again = render(drawer());
    expect(again.container.querySelector('.mac-log.wrap')).not.toBeNull();
    expect(within(again.container).getByRole('button', { name: 'Wrap' }).getAttribute('aria-pressed')).toBe('true');
  });
});

describe('the width of the logs', () => {
  it('is never under its least nor over the window, and the whole of it follows the window', () => {
    expect(logsWidth(620, false, 1300)).toBe(620);
    expect(logsWidth(1200, false, 900)).toBe(900);
    expect(logsWidth(100, false, 900)).toBe(420);
    expect(logsWidth(620, true, 1300)).toBe(1300);
  });

  it('is dragged by the left edge, and is the same when the logs are opened again', () => {
    const first = render(drawer());
    const wide = () => first.container.querySelector<HTMLElement>('.mac-logs')!.style.width;
    expect(wide()).toBe('620px');
    const edge = within(first.container).getByRole('separator', { name: "the logs' width" });
    act(() => {
      edge.dispatchEvent(new MouseEvent('pointerdown', { bubbles: true, clientX: 500, button: 0 }));
      window.dispatchEvent(new MouseEvent('pointermove', { clientX: 400 }));
      window.dispatchEvent(new MouseEvent('pointerup', { clientX: 400 }));
    });
    expect(wide()).toBe('720px');
    first.unmount();
    expect(render(drawer()).container.querySelector<HTMLElement>('.mac-logs')!.style.width).toBe('720px');
  });

  it('is the whole window by a double click, and what it was by another', () => {
    const { container } = render(drawer());
    const box = container.querySelector<HTMLElement>('.mac-logs')!, edge = within(container).getByRole('separator', { name: "the logs' width" });
    fireEvent.doubleClick(edge);
    expect(box.style.width).toBe(`${window.innerWidth}px`);
    fireEvent.doubleClick(edge);
    expect(box.style.width).toBe('620px');
    fireEvent.keyDown(edge, { key: 'ArrowLeft' });
    expect(box.style.width).toBe('660px');
  });
});
