import { Component, type ErrorInfo, type ReactNode } from 'react';

/// What is shown when the page itself fails as it is drawn (a frame of a shape nobody thought of, a
/// part that could not be loaded): what went wrong, and a way to start again, in place of a window
/// with nothing in it.
export class Failed extends Component<{ children: ReactNode }, { problem: Error | null }> {
  state: { problem: Error | null } = { problem: null };
  static getDerivedStateFromError(problem: unknown) { return { problem: problem instanceof Error ? problem : new Error(String(problem)) }; }
  componentDidCatch(problem: Error, info: ErrorInfo) { console.error('the page failed as it was drawn', problem, info.componentStack); }
  render() {
    const { problem } = this.state;
    if (!problem) return this.props.children;
    return (
      <div className="app"><div className="gate" role="alert">
        <h2>Something went wrong here</h2>
        <p className="note">The page could not be drawn. The capture and the agent are not touched by this: they go on.</p>
        <p className="note"><code>{problem.message || String(problem)}</code></p>
        <button type="button" className="button solid" onClick={() => window.location.reload()}>Reload</button>
      </div></div>
    );
  }
}
