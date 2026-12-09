/// A figure in few characters, as the dashboard's charts write their scales: 1.2K, 3.4M.
export function abbreviated(value: number): string {
  const size = Math.abs(value);
  const units: Array<[number, string]> = [[1e15, 'q'], [1e12, 'T'], [1e9, 'B'], [1e6, 'M'], [1e3, 'K']];
  for (const [unit, letter] of units) {
    if (size >= unit) return trim(value / unit) + letter;
  }
  return trim(value);
}

function trim(value: number): string {
  const size = Math.abs(value);
  const text = size >= 100 ? value.toFixed(0) : size >= 10 ? value.toFixed(1) : value.toFixed(2);
  return text.includes('.') ? text.replace(/\.?0+$/, '') : text;
}

/// A figure as the game writes its own: two decimals and the game's letters (544.82M, 19.60B, 3.51q).
export function figure(value: number): string {
  const size = Math.abs(value);
  if (size < 1000) return Number.isInteger(value) ? String(value) : value.toFixed(2);
  const letters = ['K', 'M', 'B', 'T', 'q', 'Q', 's', 'S', 'O', 'N', 'D'];
  const step = Math.min(letters.length, Math.floor(Math.log10(size) / 3));
  return (value / 10 ** (step * 3)).toFixed(2) + letters[step - 1];
}
