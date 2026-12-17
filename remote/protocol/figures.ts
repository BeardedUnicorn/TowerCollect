// How a figure is written, for the screens and for an alert's words alike.

/// A figure as the game writes its own: two decimals and the game's letters (544.82M, 19.60B, 3.51q).
export function figure(value: number): string {
  const sign = value < 0 ? '-' : '';
  let rest = Math.abs(value);
  if (rest < 1000 && Number.isInteger(rest)) return String(value);
  const letters = ['', 'K', 'M', 'B', 'T', 'q', 'Q', 's', 'S', 'O', 'N', 'D'];
  let step = 0;
  while (rest >= 1000 && step < letters.length - 1) {
    rest /= 1000;
    step += 1;
  }
  // 999.996K would be written "1000.00K": it is the next letter's 1.00.
  if (Number(rest.toFixed(2)) >= 1000 && step < letters.length - 1) {
    rest /= 1000;
    step += 1;
  }
  return sign + rest.toFixed(2) + letters[step];
}
