import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { render, screen } from '@testing-library/react';
import { expect, test } from 'vitest';
import type { DashBlock, DashCard } from '@towercollect/protocol';
import { Block } from './BlockRenderer';
import { CardTile, cardArt, initials } from './Cards';

const damage: DashCard = { id: 'dmg', name: 'Damage', rarity: 'common', level: 7, max: 7, value: 'x4', effect: 'Increases tower damage by x4', mastery: 'Damage+' };
const wind: DashCard = { id: 'no-such-art', name: 'Second Wind', rarity: 'epic', level: 2, max: 7, value: '15 sec', effect: 'Revive the tower with half health' };

test('a tile has the name, the value, the effect and seven pips with the level lit', () => {
  const { container } = render(<CardTile card={wind} />);
  expect(screen.getByText('Second Wind')).toBeTruthy();
  expect(screen.getByText('15 sec')).toBeTruthy();
  expect(screen.getByText('Revive the tower with half health')).toBeTruthy();
  expect(container.querySelectorAll('.card-pips i')).toHaveLength(7);
  expect(container.querySelectorAll('.card-pips i.on')).toHaveLength(2);
  expect(container.querySelector('.card-tile')?.className).toContain('rarity-epic');
  expect(container.querySelector('.card-tile')?.getAttribute('aria-label')).toBe('Second Wind, level 2 of 7');
});

test('a card with no picture shows its initials, and a mastery is marked', () => {
  const { container } = render(<CardTile card={wind} />);
  expect(container.querySelector('.card-initials')?.textContent).toBe('SW');
  expect(container.querySelector('.card-mastery')).toBeNull();
  const mastered = render(<CardTile card={{ ...damage, id: 'none' }} />).container;
  expect(mastered.querySelector('.card-initials')?.textContent).toBe('DA');
  expect(mastered.querySelector('.card-mastery')?.textContent).toBe('✦ Damage+');
  expect(initials('Recovery Package Chance')).toBe('RP');
});

test('the cards block draws a tile to each card, and says so when there are none', () => {
  const block: DashBlock = { k: 'cards', cards: [damage, wind] };
  const { container } = render(<Block block={block} />);
  expect(container.querySelectorAll('.card-tile')).toHaveLength(2);
  render(<Block block={{ k: 'cards', cards: [] }} />);
  expect(screen.getByText('No card equipped.')).toBeTruthy();
});

test('every card the catalog has a picture of, but Area of Effect (not yet seen in the game)', () => {
  const catalog = JSON.parse(readFileSync(resolve(process.cwd(), '../../Tests/Fixtures/cards/card-catalog.json'), 'utf8')) as { cards: { id?: string }[] };
  const missing = catalog.cards.map((card) => card.id).filter((id): id is string => !!id && !cardArt(id));
  expect(missing).toEqual(['aoe']);
});
