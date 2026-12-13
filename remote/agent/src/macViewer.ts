// The Mac app as the tool's terminal viewer: the dashboard drawn in a window, in full.
//
//   towercollect ──remote socket──► agent ──WebSocket (macLink.ts)──► the Mac app
//
// The tool that has the agent's line sends the frames of a viewer of its own ({"type":"terminal",
// "frame":…}, RemoteLink.swift): the dashboard's hello, status, panels, views, detail and the run's
// log, as the terminal dashboard is sent them. They go to the Mac app as they are. What the app
// asks (ready, show, the steps to other battles and runs) goes back to the tool as that viewer's.
// It is the agent's screen of before (the Go dashboard in the agent's terminal) in a window: its
// view, battle and run are its own, apart from the phone's.
//
// Unlike that screen it shows a viewer of past runs too: with no capture running, the Mac app
// opens on the newest run, as `towercollect --browse` does.

import { macViewerSteps, type DashShow, type FromMac, type ToTool } from '@towercollect/protocol';
import type { AttachedTool } from './toolSocket.ts';

/// The first version of the remote protocol whose tools have a terminal viewer.
export const terminalViewerSince = 2;

type ViewerAsk = Extract<FromMac, { op: 'viewer' }>['message'];

export class MacViewer {
  private tool: AttachedTool | null = null;
  /// The dashboard version the Mac app said in its "ready", and the view it shows; null while no app is there.
  private readyV: number | null = null;
  private show: DashShow | null = null;

  /// `send` gives a frame to the Mac app; `changed` is told when what is shown, or whether an app is
  /// there to show it to, changes.
  constructor(private send: (frame: object) => void, private changed: () => void) {}

  /// The tool shown, if any.
  get showing(): AttachedTool | null { return this.tool; }
  /// Whether a Mac app is there and has asked for the dashboard.
  get watched(): boolean { return this.readyV !== null; }

  /// The tool that has the agent's line now, or null when none has.
  shown(tool: AttachedTool | null) {
    const next = tool !== null && tool.hello.v >= terminalViewerSince ? tool : null;
    if (next === this.tool) return;
    this.tool = next;
    this.changed();
    if (next && this.readyV !== null) {
      this.toTool({ type: 'ready', v: this.readyV });
      if (this.show) this.toTool({ type: 'show', show: this.show });
    }
  }

  /// A frame `from` sent for its terminal viewer.
  frame(frame: object, from: AttachedTool) {
    if (from !== this.tool || this.readyV === null) return;
    this.send(frame);
  }

  /// What the Mac app asked of the tool. Only the dashboard's own requests: nothing here taps the game.
  ask(message: ViewerAsk) {
    switch (message.type) {
      case 'ready': {
        const first = this.readyV === null;
        this.readyV = typeof message.v === 'number' ? message.v : 0;
        this.toTool({ type: 'ready', v: this.readyV });
        if (first) this.changed();
        break;
      }
      case 'show':
        if (!message.show) return;
        this.show = message.show;
        this.toTool({ type: 'show', show: message.show });
        break;
      case 'cmd':
        if (!message.name || !macViewerSteps.includes(message.name)) return;
        if (message.name === 'openRun' && typeof message.args?.name !== 'string') return;
        this.toTool({
          type: 'cmd', name: message.name, ...(message.show ? { show: message.show } : {}),
          ...(message.name === 'openRun' ? { args: { name: message.args!.name } } : {}),
        });
        break;
    }
  }

  /// No Mac app is there any more: the tool draws for this viewer no more.
  gone() {
    if (this.readyV === null) return;
    this.readyV = null;
    this.show = null;
    // (A viewer of version 0 is sent no frames.)
    this.toTool({ type: 'ready', v: 0 });
    this.changed();
  }

  private toTool(message: ToTool) {
    this.tool?.send({ ...message, viewer: 'terminal' });
  }
}
