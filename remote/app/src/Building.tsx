// A capture asked for that waits for the tool to be built on the Mac: a build can take minutes, and
// until 2026-12-17 the screens said only that a capture was starting.

import { useEffect, useState } from 'react';
import { duration } from './blocks/format';
import { stillWaiting, useRemote } from './remote';

/// For how long it has been built so far, and the button that calls the start off.
export function Building({ since, small }: { since: number; small?: boolean }) {
  const { data, actions } = useRemote();
  const [now, setNow] = useState(Date.now());
  useEffect(() => { const timer = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(timer); }, []);
  const asked = data.commands.some((command) => command.type === 'stopTool' && stillWaiting(command));
  return (
    <>
      <p className="note">Building the capture tool first, {duration(now - since)} so far. The capture starts when it is done.</p>
      <button type="button" className={'button' + (small ? ' small' : '') + (asked ? ' busy' : '')} disabled={asked} onClick={() => actions.send('stopTool')}>Don't start it</button>
    </>
  );
}
