// The words shown for states the tool and the agent name in their own terms.

import type { RunState } from '@towercollect/protocol';

export const runWords: Record<RunState, string> = {
  starting: 'Starting', capturing: 'Capturing', paused: 'Paused', stopping: 'Stopping', stopped: 'Stopped',
};

/// What a view steps through (`DashViewName.steps`), as a noun for its buttons.
export const stepWords: Record<string, string> = { type: 'enemy', section: 'section' };
