// The cards equipped (Swift's `DashCard`), a tile to each: its picture, its name in its rarity's
// colour, its level as pips out of seven, its value, and what it does. The terminal dashboard has
// a line to each card instead (dashboard/internal/ui/blocks.go).

import type { DashBlock, DashCard } from '@towercollect/protocol';
import { EmptyState } from '../ui';

/// Each card's picture, by its template's id (src/cards/art/dmg.svg is Damage's).
const art: Record<string, string> = Object.fromEntries(
  Object.entries(import.meta.glob<string>('../cards/art/*.svg', { eager: true, query: '?url', import: 'default' }))
    .map(([path, url]) => [path.replace(/^.*\/(.+)\.svg$/, '$1'), url]),
);

export function cardArt(id: string): string | undefined {
  return art[id];
}

/// What a card without a picture shows: the first letters of its name ("Second Wind" is SW).
export function initials(name: string): string {
  const words = name.split(/\s+/).filter(Boolean);
  return (words.length > 1 ? words.slice(0, 2).map((word) => word[0]) : [name.slice(0, 2)]).join('').toUpperCase();
}

function rarityOf(card: DashCard): string {
  return ['common', 'rare', 'epic'].includes(card.rarity) ? card.rarity : 'common';
}

export function CardTile({ card }: { card: DashCard }) {
  const picture = cardArt(card.id);
  const top = Math.max(card.max, card.level);
  return (
    <figure className={`card-tile rarity-${rarityOf(card)}`} aria-label={`${card.name}, level ${card.level} of ${top}`}>
      <div className="card-art" aria-hidden="true">
        {picture ? <img src={picture} alt="" draggable={false} /> : <span className="card-initials">{initials(card.name)}</span>}
        {card.mastery && <span className="card-mastery-mark" title={`Mastery: ${card.mastery}`}>✦</span>}
      </div>
      <figcaption>
        <div className="card-head">
          <b className="card-name">{card.name}</b>
          {card.value && <span className="card-value">{card.value}</span>}
        </div>
        <span className="card-pips" aria-hidden="true">
          {Array.from({ length: top }, (_, index) => <i key={index} className={index < card.level ? 'on' : ''} />)}
        </span>
        {card.effect && <p className="card-effect" title={card.effect}>{card.effect}</p>}
        {card.mastery && <p className="card-mastery">✦ {card.mastery}</p>}
      </figcaption>
    </figure>
  );
}

export function Cards({ block }: { block: DashBlock }) {
  const cards = block.cards ?? [];
  if (cards.length === 0) return <EmptyState compact>No card equipped.</EmptyState>;
  return <div className="card-tiles">{cards.map((card) => <CardTile key={card.id} card={card} />)}</div>;
}
