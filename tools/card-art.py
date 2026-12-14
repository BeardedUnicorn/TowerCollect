#!/usr/bin/env python3
"""Draws the card pictures the Cards and Perks view shows (remote/app/src/cards/art/<id>.svg).

Each is the art panel of a card as the game's Cards screen has it, drawn again as an SVG: a navy
panel whose edges glow in the card's colour, and a white line drawing of what the card does. The
name and level are the tile's own, so they are not drawn here. A card is named by its template's
id in TheTowerSDK ("dmg" is Damage), as cards.json gives it.

    python3 tools/card-art.py
"""
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'remote', 'app', 'src', 'cards', 'art')

NAVY = '#1c1f57'
CYAN, MAGENTA, GOLD, GREEN, ORANGE, LIME = '#36c4e8', '#d6307c', '#d8a42c', '#3cbe68', '#d9862a', '#b5cf3a'
FONT = "font-family=\"'Arial Black','Helvetica Neue',Arial,sans-serif\" font-weight=\"900\""


def point(cx, cy, r, degrees):
    a = math.radians(degrees)
    return cx + r * math.cos(a), cy - r * math.sin(a)


def f(n):
    return f'{n:.1f}'.rstrip('0').rstrip('.')


def band(cx, cy, inner, outer, start, end):
    """A filled piece of a ring, from `start` to `end` degrees (counter-clockwise, 0 to the right)."""
    x1, y1 = point(cx, cy, outer, start)
    x2, y2 = point(cx, cy, outer, end)
    x3, y3 = point(cx, cy, inner, end)
    x4, y4 = point(cx, cy, inner, start)
    large = 1 if abs(end - start) > 180 else 0
    return (f'<path fill="#fff" stroke="none" d="M{f(x1)} {f(y1)} A{outer} {outer} 0 {large} 0 {f(x2)} {f(y2)} '
            f'L{f(x3)} {f(y3)} A{inner} {inner} 0 {large} 1 {f(x4)} {f(y4)} Z"/>')


def arc(cx, cy, r, start, end):
    """An open arc from `start` to `end` degrees, counter-clockwise."""
    x1, y1 = point(cx, cy, r, start)
    x2, y2 = point(cx, cy, r, end)
    large = 1 if (end - start) % 360 > 180 else 0
    return f'<path d="M{f(x1)} {f(y1)} A{r} {r} 0 {large} 0 {f(x2)} {f(y2)}"/>'


def spiral(cx, cy, turns, grow, start=2.0):
    points = []
    steps = int(turns * 48)
    for step in range(steps + 1):
        t = step / 48 * 2 * math.pi
        r = start + grow * t
        points.append(f'{f(cx + r * math.cos(t))},{f(cy + r * math.sin(t))}')
    return f'<polyline points="{" ".join(points)}"/>'


def dollar(x, y, size):
    return f'<text x="{x}" y="{y}" font-size="{size}" text-anchor="middle" fill="#fff" stroke="none" {FONT}>$</text>'


def head(x, y, degrees, size=10):
    """An arrow's head at (x, y), pointing `degrees` (counter-clockwise, 0 to the right)."""
    a, b = point(x, y, size, degrees + 150), point(x, y, size, degrees - 150)
    return f'<polyline points="{f(a[0])},{f(a[1])} {f(x)},{f(y)} {f(b[0])},{f(b[1])}"/>'


def burst(cx, cy, outer, inner, spikes, turn=90):
    corners = (point(cx, cy, outer if i % 2 == 0 else inner, turn + i * 180 / spikes) for i in range(spikes * 2))
    return '<polygon fill="#fff" stroke="none" points="' + ' '.join(f'{f(x)},{f(y)}' for x, y in corners) + '"/>'


def polygon(cx, cy, r, sides, turn=0, **attrs):
    corners = ' '.join(f'{f(x)},{f(y)}' for x, y in (point(cx, cy, r, turn + i * 360 / sides) for i in range(sides)))
    extra = ''.join(f' {k.replace("_", "-")}="{v}"' for k, v in attrs.items())
    return f'<polygon points="{corners}"{extra}/>'


def mirrored(shape):
    return shape + f'<g transform="translate(128 0) scale(-1 1)">{shape}</g>'


SHIELD = 'M64 22 L98 34 V60 C98 82 84 96 64 106 C44 96 30 82 30 60 V34 Z'


HEART = 'M64 100 C22 72 20 30 46 30 C56 30 62 38 64 44 C66 38 72 30 82 30 C108 30 106 72 64 100 Z'

CARDS = {
    # Damage: a sword, its point to the top right.
    'dmg': (CYAN, '<g transform="rotate(45 64 64)">'
                  '<path d="M64 12 L71 23 V78 H57 V23 Z"/><path d="M64 26 V72" stroke-width="2.5"/>'
                  '<path d="M46 81 H82"/><path d="M64 84 V100"/><circle cx="64" cy="106" r="5"/></g>'),
    # Attack Speed: a gauge, its needle near the top.
    'as': (MAGENTA, band(58, 88, 26, 40, 140, 180) + band(58, 88, 26, 40, 95, 135) + band(58, 88, 26, 40, 50, 90)
           + band(58, 88, 26, 40, 5, 45)
           + '<path d="M58 88 L92 58" stroke-width="11"/><circle cx="58" cy="88" r="11" fill="#fff" stroke="none"/>'),
    # Health: a heart with a heartbeat through it.
    'hp': (GOLD, f'<path d="{HEART}"/><polyline points="24,66 48,66 54,55 61,79 69,46 75,66 104,66" stroke-width="4"/>'),
    # Health Regen: a heart, and a plus in a ring at its foot.
    'regen': (GREEN, f'<path transform="translate(54 56) scale(0.82) translate(-64 -64)" d="{HEART}"/>'
                     f'<circle cx="86" cy="86" r="16" fill="{NAVY}"/><path d="M86 77 V95 M77 86 H95" stroke-width="4.5"/>'),
    # Range: a ring and an arc around a centre, and a line out of it.
    'range': (CYAN, '<circle cx="64" cy="64" r="38"/>' + arc(64, 64, 24, 40, 320)
              + '<circle cx="64" cy="64" r="8"/><path d="M70 58 L91 37"/>'),
    # Cash: three dollar signs falling.
    'cash': (MAGENTA, dollar(34, 66, 30) + dollar(64, 50, 30) + dollar(94, 74, 30)
             + '<path d="M34 74 V82 M34 90 V94 M64 58 V68 M64 76 V82 M94 82 V90 M94 98 V102" stroke-width="4"/>'),
    # Coins: the coin's C in a ring.
    'coins': (GOLD, '<circle cx="64" cy="64" r="36" stroke-width="6"/>' + arc(64, 64, 16, 45, 315).replace('<path ', '<path stroke-width="9" ')),
    # Slow Aura: a snail.
    'sa': (GREEN, spiral(54, 74, 2.3, 1.75, 2.5)
           + '<path d="M28 98 H86 C96 98 98 90 96 82 V56"/><path d="M90 58 L86 40 M98 58 L102 40"/>'
           + '<circle cx="86" cy="37" r="3.5"/><circle cx="102" cy="37" r="3.5"/>'),
    # Critical Chance: a burst over a target, and an arrow up.
    'crit-chance': (MAGENTA, '<polygon fill="#fff" stroke="none" points="'
                    + ' '.join(f'{f(x)},{f(y)}' for x, y in (point(64, 46, 26 if i % 2 == 0 else 12, 90 + i * 360 / 14) for i in range(14)))
                    + '"/><circle cx="54" cy="84" r="15"/><circle cx="54" cy="84" r="5" fill="#fff"/>'
                    + '<path d="M86 102 V86 M78 92 L86 84 L94 92" stroke-width="4.5"/>'),
    # Enemy Balance: one, and money for it.
    'eb': (CYAN, '<rect x="28" y="28" width="28" height="28"/><path d="M96 30 L40 100"/>' + dollar(90, 106, 38)),
    # Berserker: two axes, crossed.
    'zerk': (ORANGE, ''.join(
        f'<g transform="rotate({angle} 64 64){flip}"><path d="M64 28 V106" stroke-width="6"/>'
        '<path d="M64 32 L46 24 C38 36 38 50 46 62 L64 54 Z"/><path d="M64 28 L70 26 V34"/></g>'
        for angle, flip in ((-38, ''), (38, ' translate(128 0) scale(-1 1)')))),
    # Cells: a triangle of triangles.
    'cells': (GOLD, '<polygon points="64,20 106,98 22,98" stroke-width="6"/>'
              '<polygon points="64,44 75,64 53,64"/><polygon points="50,70 61,90 39,90"/><polygon points="78,70 89,90 67,90"/>'),
    # Free Upgrades: an arrow up in a ring.
    'freeups': (GOLD, '<circle cx="64" cy="64" r="38"/><path d="M64 30 L84 52 H73 V72 H55 V52 H44 Z"/>'
                '<path d="M56 82 H72 M58 92 H70"/>'),
    # Extra Defense: a shield, and a plus at its foot.
    'def': (CYAN, f'<path transform="translate(56 58) scale(0.8) translate(-64 -64)" d="{SHIELD}"/>'
                  f'<path transform="translate(56 58) scale(0.6) translate(-64 -64)" d="{SHIELD}" stroke-width="5"/>'
                  f'<circle cx="86" cy="86" r="16" fill="{NAVY}"/><path d="M86 77 V95 M77 86 H95" stroke-width="4.5"/>'),
    # Fortress: a tower on a shield.
    'fort': (CYAN, f'<path d="{SHIELD}" fill="#fff"/><path fill="{NAVY}" stroke="none" '
                   'd="M48 40 H56 V46 H60 V40 H68 V46 H72 V40 H80 V56 H75 V82 H53 V56 H48 Z"/>'
                   '<rect x="61" y="60" width="6" height="10" rx="3" fill="#fff" stroke="none"/>'),
    # Extra Orb: an orb in its ring.
    'x-orb': (CYAN, '<circle cx="64" cy="64" r="38" stroke-width="6"/><circle cx="64" cy="64" r="28" fill="#fff"/>'),
    # Plasma Cannon: a shot coming down from the top right.
    'pc': (MAGENTA, '<path fill="#fff" stroke="none" d="M58 72 C58 48 78 28 106 24 C98 32 100 38 92 44 C100 46 90 54 86 58 C90 62 78 72 58 72 Z"/>'
                    '<path d="M70 58 L38 90" stroke-width="7"/><polygon fill="#fff" stroke="none" points="26,102 32,72 56,96"/>'),
    # Critical Coin: a burst behind a coin.
    'crit-coin': (GOLD, burst(82, 44, 26, 11, 7) + f'<circle cx="54" cy="80" r="21" fill="{NAVY}"/>'
                  + arc(54, 80, 9, 45, 315).replace('<path ', '<path stroke-width="6" ')),
    # Wave Skip: a wave jumped over.
    'ws': (CYAN, arc(64, 72, 32, 350, 190).replace('<path ', '<path stroke-width="6" stroke-dasharray="10 9" ')
           + '<rect x="46" y="58" width="22" height="22" rx="3" transform="rotate(-15 57 69)"/>' + head(95.5, 82, -80, 11)),
    # Intro Sprint: a stopwatch running ahead.
    'is': (GOLD, '<circle cx="62" cy="62" r="23"/><path d="M58 33 H66 M62 33 V39"/>' + arc(62, 62, 14, 20, 160).replace('<path ', '<path stroke-width="3.5" ')
           + '<path d="M62 62 L74 50"/><path d="M26 96 H96" stroke-width="6"/>' + head(100, 96, 0, 12)),
    # Land Mine Stun: a mine, a bolt across it.
    'lms': (GOLD, '<circle cx="64" cy="64" r="26"/>'
            + ''.join(f'<path d="M{f(point(64, 64, 26, a)[0])} {f(point(64, 64, 26, a)[1])} L{f(point(64, 64, 38, a)[0])} {f(point(64, 64, 38, a)[1])}"/>'
                      f'<circle cx="{f(point(64, 64, 40, a)[0])}" cy="{f(point(64, 64, 40, a)[1])}" r="3.5" fill="#fff"/>' for a in range(0, 360, 45))
            + '<circle cx="64" cy="64" r="17" fill="#fff"/>'
            + f'<path fill="{NAVY}" stroke="none" d="M68 50 L55 67 H63 L59 79 L73 61 H65 Z"/>'),
    # Recovery Package Chance: a plus, packages coming round, and their chance.
    'rpc': (GOLD, '<polygon points="56,42 72,42 72,56 86,56 86,72 72,72 72,86 56,86 56,72 42,72 42,56 56,56"/>'
            + arc(64, 64, 40, 62, 168) + head(*point(64, 64, 40, 62), -28, 9)
            + arc(64, 64, 40, 242, 348) + head(*point(64, 64, 40, 242), 152, 9)
            + f'<text x="99" y="54" font-size="18" text-anchor="middle" fill="#fff" stroke="none" {FONT}>%</text>'
            + f'<text x="29" y="88" font-size="18" text-anchor="middle" fill="#fff" stroke="none" {FONT}>%</text>'),
    # Death Ray: a beam, and the burst where it lands.
    'dr': (MAGENTA, '<path d="M64 16 V56" stroke-width="7"/>' + burst(64, 72, 32, 9, 8, 90)
           + f'<circle cx="64" cy="72" r="8" fill="{NAVY}"/><circle cx="64" cy="72" r="5" fill="#fff" stroke="none"/>'),
    # Energy Net: a net with weights at its corners.
    'en': (GREEN, '<defs><clipPath id="net"><polygon points="' + ' '.join(f'{f(x)},{f(y)}' for x, y in (point(64, 64, 38, 22.5 + i * 45) for i in range(8))) + '"/></clipPath></defs>'
           + '<g clip-path="url(#net)" stroke-width="3">' + ''.join(f'<path d="M{x} 20 V108 M20 {x} H108"/>' for x in range(34, 100, 10)) + '</g>'
           + polygon(64, 64, 38, 8, 22.5, stroke_width=3.5)
           + ''.join(f'<circle cx="{f(x)}" cy="{f(y)}" r="4.5" fill="{NAVY}"/>' for x, y in (point(64, 64, 38, 22.5 + i * 45) for i in range(8)))),
    # Super Tower: the tower, ringed thrice.
    'st': (CYAN, polygon(64, 64, 40, 6) + polygon(64, 64, 29, 6) + polygon(64, 64, 18, 6)),
    # Second Wind: a tower with wings.
    'sw': (ORANGE, polygon(64, 86, 15, 6, 90) + mirrored(
        '<path fill="#fff" stroke="none" d="M74 74 C76 56 86 40 102 24 C104 36 102 46 98 54 L106 50 C102 60 96 66 88 70 L96 70 C90 76 82 78 74 74 Z"/>')),
    # Demon Mode: a tower with a demon's wings.
    'dm': (MAGENTA, polygon(64, 88, 14, 6, 90) + mirrored(
        '<path fill="#fff" stroke="none" d="M70 76 C76 62 88 48 108 34 C105 46 107 60 101 72 C97 67 92 67 90 72 C86 67 81 69 80 75 C76 73 72 75 70 80 Z"/>')),
    # Energy Shield: a shield, split, with its charge.
    'es': (CYAN, f'<path d="{SHIELD}" fill="#fff"/><path d="M64 22 V106" stroke="{NAVY}" stroke-width="4"/>'
           f'<circle cx="64" cy="64" r="17" fill="{NAVY}" stroke="none"/><circle cx="64" cy="64" r="11" stroke="#fff" stroke-width="3.5"/>'
           '<path fill="#fff" stroke="none" d="M67 55 L58 66 H64 L61 74 L70 63 H64 Z"/>'),
    # Wave Accelerator: a stopwatch, going fast.
    'wa': (ORANGE, '<circle cx="72" cy="68" r="24"/><path d="M66 38 H78 M72 38 V44 M90 46 L95 41"/><path d="M72 68 L72 54 M72 68 L82 74" stroke-width="4"/>'
           '<path d="M22 60 H40 M18 70 H38 M26 80 H42"/>'),
    # Ultimate Crit: the all-seeing eye, and a burst.
    'uwc': (MAGENTA, burst(88, 38, 22, 10, 6) + f'<polygon points="58,30 96,98 20,98" fill="{NAVY}"/>'
            '<circle cx="58" cy="78" r="12"/><circle cx="58" cy="78" r="5" fill="#fff"/>'),
    # Nuke: a bomb falling, and what it leaves.
    'nuke': (LIME, '<ellipse cx="64" cy="60" rx="11" ry="19"/><path d="M64 41 V34" stroke-width="4"/><polygon points="53,22 64,34 75,22" stroke-width="4"/>'
             + ''.join(f'<circle cx="{x}" cy="{y}" r="9" stroke-width="4"/><rect x="{x - 2.5}" y="{y - 2.5}" width="5" height="5" stroke-width="2.5"/>'
                       for x, y in ((40, 92), (64, 102), (90, 88)))),
}


def svg(colour, icon):
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">'
            f'<defs><radialGradient id="glow" cx="50%" cy="50%" r="72%"><stop offset="0.46" stop-color="{NAVY}"/>'
            f'<stop offset="1" stop-color="{colour}"/></radialGradient></defs>'
            f'<rect width="128" height="128" rx="10" fill="{NAVY}"/><rect width="128" height="128" rx="10" fill="url(#glow)"/>'
            f'<g fill="none" stroke="#fff" stroke-width="5" stroke-linecap="round" stroke-linejoin="round">{icon}</g></svg>\n')


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for card, (colour, icon) in CARDS.items():
        with open(os.path.join(OUT, f'{card}.svg'), 'w') as file:
            file.write(svg(colour, icon))
    print(f'wrote {len(CARDS)} card pictures to {os.path.normpath(OUT)}')
