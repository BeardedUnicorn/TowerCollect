// A kept stream of the dashboard's frames (remote/protocol/fixtures/play320.ndjson), read apart.

import type { DashHello, DashLog, DashPanels, DashStatus, DashViewFrame } from '@towercollect/protocol';

export interface FixtureFrames { hello: DashHello; status: DashStatus; panels: DashPanels; views: DashViewFrame[]; log?: DashLog }

export function readFixture(text: string): FixtureFrames {
  const out: Partial<FixtureFrames> & { views: DashViewFrame[] } = { views: [] };
  for (const line of text.split('\n')) {
    if (!line.trim()) continue;
    const frame = JSON.parse(line);
    if (frame.type === 'hello') out.hello = frame;
    else if (frame.type === 'status') out.status = frame;
    else if (frame.type === 'panels') out.panels = frame;
    else if (frame.type === 'view') out.views.push(frame);
    else if (frame.type === 'log') out.log = frame;
  }
  if (!out.hello || !out.status || !out.panels) throw new Error('the fixture has no hello, status or panels frame');
  return out as FixtureFrames;
}
