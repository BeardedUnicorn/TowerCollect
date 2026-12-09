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
