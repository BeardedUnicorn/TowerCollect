// The app's own chrome colours, for what is drawn in JavaScript (the charts). styles.css has the
// same values as its :root variables, and theme.test.ts holds the two together.

export const chrome = {
  ink: '#0b1220',
  panel: '#141c29',
  panel2: '#1b2330',
  rule: '#2c3644',
  rule2: '#4e5866',
  text: '#d7dce2',
  muted: '#8a93a0',
  accent: '#5fafff',
  good: '#5fd787',
} as const;
