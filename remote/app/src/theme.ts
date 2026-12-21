// The app's colours, for what is drawn in JavaScript (the charts, the mark, text the tool
// colours by name). styles.css has the same values as its :root variables, and theme.test.ts
// holds the two together.
//
// Colour means something here: the chrome is neutral (near-black, off-white), and a hue is kept
// for a state (live, paused, failing), for coins, cells and gems, and for the kinds of enemy.

/// A CSS variable's name, and its value.
export const tokens = {
  '--canvas': '#0b0b0d',
  '--surface-1': '#141417',
  '--surface-2': '#1c1c21',
  '--surface-3': '#26262d',
  '--text': '#f2efe6',
  '--text-2': '#a3a2ab',
  '--text-3': '#8a8994',
  '--live': '#3ddc84',
  '--paused': '#ffb224',
  '--bad': '#ff5a6a',
  '--coins': '#ffcf5a',
  '--gems': '#c58bff',
  '--cells': '#4cc9f0',
  '--info': '#8fb4ff',
  '--rule': '#33333b',
  '--rule-2': '#55555f',
} as const;

export const chrome = {
  canvas: tokens['--canvas'],
  surface1: tokens['--surface-1'],
  surface2: tokens['--surface-2'],
  surface3: tokens['--surface-3'],
  text: tokens['--text'],
  text2: tokens['--text-2'],
  text3: tokens['--text-3'],
  live: tokens['--live'],
  paused: tokens['--paused'],
  bad: tokens['--bad'],
  coins: tokens['--coins'],
  gems: tokens['--gems'],
  /// Cells had the info blue until 2026-12-21: a bar of cells and "look here" were one colour.
  cells: tokens['--cells'],
  info: tokens['--info'],
  rule: tokens['--rule'],
  rule2: tokens['--rule-2'],
  /// A hairline (styles.css's --line): a chart's grid, quieter than its axis.
  line: 'rgba(255, 255, 255, 0.09)',
  /// A bar that is not the one picked: grey, and still 3 to 1 against the pane it stands on.
  bar: '#73737f',
} as const;

/// The names the tool colours its text and its series by (the terminal dashboard's palette,
/// protocol.ts `palette`), as this app draws them.
export const named: Record<string, string> = {
  basic: '#ff6b6b',
  fast: '#ffd75f',
  tank: '#ff9233',
  ranged: '#5fd7d7',
  boss: '#e08ae0',
  protector: '#8fdc8f',
  elite: '#b79bff',
  fleet: '#d9b48a',
  text: chrome.text,
  muted: chrome.text2,
  rule: chrome.rule2,
  accent: chrome.info,
  good: chrome.live,
  warn: chrome.paused,
  bad: chrome.bad,
  ink: chrome.canvas,
  panel: chrome.surface2,
};

export function colour(name?: string | null): string {
  return (name && named[name]) || chrome.text;
}

/// The colour of a kind of enemy by the name the game gives it.
export function enemyColour(name: string): string {
  return named[name.toLowerCase()] ?? named.boss;
}
