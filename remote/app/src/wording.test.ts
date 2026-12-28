// What the two apps say themselves goes by the table in docs/development.md, "How a message is worded" (since
// 2026-12-28; what the agent and the capture say is held in their own tests). One name for a thing: the capture is
// not "the tool", and the current battle is not "the battle in hand". Held in the sources, by every string and every
// piece of text between tags; comments and the names of tests may say either.

import { expect, test } from 'vitest';
import ts from 'typescript';

const sources = import.meta.glob(['./**/*.ts', './**/*.tsx', '!./**/*.test.ts', '!./**/*.test.tsx'], { query: '?raw', import: 'default', eager: true }) as Record<string, string>;

/// The words not to be shown, and what is said for each.
const banned: Array<[RegExp, string]> = [
  [/\bthe (capture )?tool\b|\bstop tool\b|\bnotes? from the tool\b/i, 'the capture'],
  [/\bbattle (is )?in hand\b/i, 'the current battle'],
  [/\breader failing\b|\brecogniser\b/i, 'text recognition'],
  [/\bfilm every wave\b/i, 'Every wave'],
  [/\bsetup screen\b|\b(open|see) setup\b/i, 'Permissions'],
];

/// Every string and every text between tags of a source, with the line each stands on.
function shown(name: string, text: string): Array<{ line: number; said: string }> {
  const file = ts.createSourceFile(name, text, ts.ScriptTarget.Latest, true, name.endsWith('x') ? ts.ScriptKind.TSX : ts.ScriptKind.TS);
  const found: Array<{ line: number; said: string }> = [];
  const walk = (node: ts.Node) => {
    if (ts.isStringLiteralLike(node) || ts.isJsxText(node) || ts.isTemplateHead(node) || ts.isTemplateMiddleOrTemplateTail(node)) {
      found.push({ line: file.getLineAndCharacterOfPosition(node.getStart()).line + 1, said: node.text.replace(/\s+/g, ' ') });
    }
    ts.forEachChild(node, walk);
  };
  walk(file);
  return found;
}

test('nothing the apps show calls a thing by a name the table keeps out', () => {
  expect(Object.keys(sources).length).toBeGreaterThan(40);
  const wrong = Object.entries(sources).flatMap(([name, text]) => shown(name, text).flatMap(({ line, said }) =>
    banned.filter(([word]) => word.test(said)).map(([, better]) => `${name}:${line} "${said.trim()}" (say: ${better})`)));
  expect(wrong).toEqual([]);
});

test('a text that breaks the table is found, in a string and between tags, and a comment is let be', () => {
  const text = "// the tool\nconst a = 'Stop the tool?';\nconst b = <p>The battle in hand goes on</p>;\nconst c = `End the battle in hand and start ${a}`;";
  const said = shown('a.tsx', text).filter((each) => banned.some(([word]) => word.test(each.said)));
  expect(said.map((each) => each.line)).toEqual([2, 3, 4]);
});
