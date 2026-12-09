import { expect, test } from 'vitest';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { chrome } from './theme';

test('the stylesheet and the charts have one set of chrome colours', () => {
  const css = readFileSync(resolve(process.cwd(), 'src/styles.css'), 'utf8');
  const names: Record<keyof typeof chrome, string> = {
    ink: '--ink', panel: '--panel', panel2: '--panel-2', rule: '--rule', rule2: '--rule-2', text: '--text', muted: '--muted', accent: '--accent', good: '--good',
  };
  for (const [key, name] of Object.entries(names)) expect(css).toContain(`${name}: ${chrome[key as keyof typeof chrome]}`);
});
