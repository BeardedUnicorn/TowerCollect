# How the game is read

The readers and their checks, what is read each wave, how long things take, and what happens when a reading is incomplete. Part of [TowerCollect](../README.md); the other pages are listed there.

## How it reads

`--reader` chooses:

- `match` compares each glyph with stored pictures of the game's characters
  (`glyph-templates.json`). It takes a few hundredths of a second and, when it reads a panel
  completely, has not been wrong on the screenshots it was tested on. The pictures only fit the
  window size they were cut at.
- `vote` asks the system text recogniser up to five ways and votes. About a second and a half.
- `auto` matches first and falls back to the vote. The default (it was `vote`): the recogniser
  answers one request at a time, and a vote of every WAVE INFO screenshot held up the driver's
  own reads (see "How long things take").

Each tab has its own set of drawings: the Wave Info values, the title, and the STATS counts.
They are kept apart because they are different drawings: the title is white and larger, and STATS
is a lighter typeface at another size. Read against the Wave Info templates, none of the 1,115
shipped STATS drawings comes out sure (nor any Wave Info drawing against the STATS or title
templates), so one shared set would share nothing and only add look-alikes to weigh.
Within a set every row reads from the same drawings. The game sets text at fractions of a pixel,
so a character lands a pixel higher or lower from one row to the next; the matcher compares
drawings lined up on their own ink and slid a pixel either way, so what is known from one row is
read in all of them. It also goes by a glyph's place: a suffix letter can only end a value, after
its two decimals, so a digit is never weighed against a letter that looks like it (8 and B).

Under `auto` the matcher learns: a drawing it was unsure of becomes a template once the vote has
given it the same character at two sightings. A sighting is a cell of the panel, at a wave, in a
run: a second cell of the same reading counts (each cell is voted on by itself), and so does a
later wave or a later run; another look at the same cell in the same wave does not. The same
character a pixel apart is the same drawing, by the limit the matcher itself reads it at (looser
for digits and the title than for suffix letters). Learned drawings go to
`glyph-templates.learned.json` beside the templates (not in git), each with the tier and waves it
was learned at. `--no-learning` turns this off.

Drawings named once and still waiting are kept in the same file, under `pending`, so the next
run can confirm them. One not seen again for two days decays: it is dropped when a run starts,
and while a run goes on, and the log says how many went. A drawing stops waiting as
soon as the templates read it (because one like it was learned), so the count on the dashboard
is only what the matcher still cannot read. The closing summary lists which characters those are.

When a complete vote reads a drawing as one character and the matcher, closely, reads another,
nothing is learned from it: the log says so and the dashboard counts it ("disputed by a vote").
If the drawing the matcher went by was a learned one and votes contradict it at two different
waves, it is retired: taken out of use and moved to the learned file's `retired` list. A drawing
from `glyph-templates.json` is only reported.

A bad drawing can also be taken out by hand. `GlyphAccuracyTests` (see "Code and tests") reads every
screenshot again with each drawing's own template held out and names the drawings it takes for
another character; delete such an entry from `glyph-templates.learned.json` while no capture is
running (a running one writes the file again from what it holds). The learned drawings read the
Wave Info values, the title and the STATS tab only: the upgrade panel, its info pop-ups and the
cash are read by the recogniser alone, so a Cyrillic letter or a baht sign in their figures is the
recogniser's, not a drawing's.

A learned file that cannot be read, or has entries that are not drawings, is never written over:
it is kept beside the new one as `glyph-templates.learned.json.kept-<time>`.

`glyph-templates.json` need not be there. Without it, `auto` starts from whatever has been learned
(nothing, the first time), reads by vote, and learns every drawing as it goes: delete the file and
`glyph-templates.learned.json` to start afresh. Until a set has a drawing of each of the ten digits
the matcher holds every glyph to the strict limit, so it does not take a digit it has not met for
one it has.

If you resize the game window, or the matcher reads nothing, either let it learn the new size that
way or rebuild the templates from a folder of screenshots whose readings are known:

```bash
./capture --reader vote --reread out/<run>            # writes reread.jsonl beside the screenshots
./capture --build-templates out/<run>
./capture --build-stats-templates out/<run>           # the STATS tab's typeface, from stats.csv
```

Those two write a set afresh from one folder. To add what every finished run shows instead,
without taking anything out:

```bash
./capture --gather-templates out
```

It cuts the glyphs out of every run folder's screenshots, names each from that folder's readings
(only complete ones, whose screenshot is still there), and adds a drawing to `glyph-templates.json`
when the runs gave it one character, it was seen in two values or more (once is enough for the
title and for STATS), and the matcher cannot already read it. A drawing the runs gave two
characters, or that the templates closely read as another character, is listed and left out. The
learned file's drawings are written into `glyph-templates.json` as well; the learned file itself is
not changed. Set `TOWER_TEMPLATES=<a copy>` to try it on a copy first.

## More of STATS

The STATS tab is one long list of sections. Total Enemies is the one each wave's count is read
from, by glyph, and checked (its rows add up). Whatever other rows share its frame are read as well
and written with the wave as `statsMore` in `readings.jsonl`, keyed `Section/Row`, as the text the
tab wrote (`"1 [4.2%]"`). Where each wave's film stops for Total Enemies, those are the rows of
"Killed With Effect Active" above it (Orbs, Death Wave, Black Hole, the bots and the rest), and now
and then Coins Earned below it. Their figures have no rule to be
held to: they are what was read, unchecked. Every section's rows are in `stats-sections.jsonl`.

### Names

The names of headings and rows come from the text recogniser, which now and then writes "Urbs"
for "Orbs", "Loins / Kill" for "Coins / Kill" or "otal tnemie!" for "Total Enemies". So that one
stat is not kept under several keys, every name is folded onto a catalog of the list as the game
writes it (`statsCatalog` in `StatsNames.swift`: 16 sections and 144 rows in the list's own
order, the names all 145 sweeps of the runs to 2026-12-03 agreed on). This is done where the
names are written, in `statsMore` and in each line of `stats-sections.jsonl`:

- A name is matched exactly, then without regard to case, then to the nearest catalog name by
  edit distance (O, U and 0 count as one letter, as do I, l and 1). It must be within three
  tenths of the real name's length, and no other name may be nearly as close, so a misreading
  midway between two real rows goes to neither.
- A row is matched within its section, because several names repeat (`Orbs`, `Death Wave`,
  `Golden Tower`, `Black Hole`, `Flame Bot`, `Recovery Packages`). A heading too garbled to match
  is known by its rows, when at least three are one section's and no other section has as many.
  A row that is none of its section's but is a row of exactly one other section is moved there.
- A row whose heading is off the screenshot (`?/Orbs`) is given its section only when the
  evidence names one: the section just above the first heading on the screenshot has such a row,
  or the figure carries a share (`[17.8%]`, which only Killed With Effect Active writes), or only
  one section has a row of that name. So the wave's `?/Orbs` is written as
  `Killed With Effect Active/Orbs`. Evidence that points two ways leaves the `?`.
- When a misread name folds onto a name the same reading has, the figure under the real name is
  kept and the other dropped. If the two figures differ both are kept, the misread one under its
  name as read, and its key is listed in `statsMoreFlagged` (`sectionsFlagged` in a sweep's line).
- What was read is kept: `statsMoreRaw` (`sectionsRaw` in a sweep's line) maps each key that was
  changed to the key it became, and is absent when nothing was. A name that matches nothing
  stays as read. A row the game adds is such a name until it is added to the catalog.
- Figures are never changed, and a misread name often has a misread figure beside it.

A capture closes with a count (`STATS names folded onto the game's own: 12. Left as read: 1
unmatched, 0 with no section.`) when there is anything to count.

`./capture --fold-names out/<run>` does the same to a finished run: it writes
`readings.folded.jsonl` and `stats-sections.folded.jsonl` beside the originals, which are left as
they are, and prints every name it changed and every name it left. Given a folder of runs
(`--fold-names out`) it does each. With `--dry-run` it prints and writes nothing.
`--mend` does that and puts the figures right as well: see "Mending a finished run".

Every row of the list is read as Total Enemies is: glyph by glyph against the STATS drawings,
when every glyph is known and the result is a form the list writes (a count, `1.12K`, `0.00`,
`$28.40K`, `20m 43s`, `10 [11.8%]`). What the drawings do not cover falls to the text
recogniser, which drops lone digits and reads a zero as "O".

The matcher learns the list's drawings by itself. With no rule to prove a figure right, the
proof is agreement: a figure is taught only when the recogniser was asked about it twice (on two
screenshots of a sweep, which overlap, or as the whole screenshot and the cell alone) and gave
the same text both times, that text is one of the forms above, the glyphs cut are as many as
its characters, and no glyph the matcher already knows says otherwise. A drawing taught is used
once it has been named the same at a second sighting, as everywhere else. Only a sweep made
with the game paused teaches. The drawings join the one STATS set; Total Enemies is still held
to its total, and a learned drawing that complete readings contradict twice is retired.

### Running totals

A total of the battle (Damage Dealt, Coins Earned, an enemy's count) only rises, and the game writes it with
two decimals and a letter. The recogniser reads some letters as a digit: `s` and `S` as 5, `Q`, `q` and `O` as 0, `B`
as 8, so `62.89S` comes back as `62.895`, a number under a hundred. Since 2026-12-22 every total of a sweep and of
ROUND STATS is held to the last one settled in its battle, and takes the one letter with which it neither
falls nor rises more than a hundredfold. With none, or more than one, the row is left unread (`sectionsMisread`),
and the next figure may fit either. One letter written for another (`S` for `s`) is found the same
way. Rows that are no totals are left out: the shares, the records, what is per hour, the times.

### Utility, every wave

The Utility section's six rows (Recovery Packages, the three Free … Upgrade rows, Enemy Attack
Levels Skipped, Enemy Health Levels Skipped) are read with every wave: what happens across one
skipped wave or one boss wave cannot be seen every 75 waves. Each wave's film of STATS stops a
moment with Utility's heading at the top of the list's view, Counts under it, and that frame is
read for them. (Of Counts, the five life saves' rows are read there: Second Wind and Demon Mode, and
since 2026-12-26 Death Defy, Hits Absorbed By Energy Shield and Nuke.) The counts are those of the wave's first seconds (`utilityCapturedAt` says when),
where `stats` is the count as the wave ended.

- **Reading.** The six labels are found by the text recogniser and held to the six names (a
  label's place among the others counts too: Health Regenerated has a "Recovery Packages" of its
  own). Each count is spelled glyph by glyph from the STATS drawings. A count the drawings do not
  settle is taken from the recogniser only when two of its readings agree (the whole screenshot,
  the row's cell, the cell shown another way); otherwise it is left out. Abbreviated counts
  ("1.09K") are kept as written.
- **Checks.** A count never falls within a battle: one below the last accepted is left out of the
  row and named in `utilitySuspect` ("Free Attack Upgrade: 53 after 59"). If a count stays below
  for three readings running, the earlier, higher one was the misread, and the lower is taken
  from then on (the row says so). The two skip counts are the same counters the Wave Info modal
  shows as `attackSkips` and `healthSkips`: where they differ for a wave, the row has
  `utilitySkipsDiffer` (`{"attack": 1}` is Utility one ahead), and a difference that stands for
  five waves is said in the log. Nothing is hidden or put right.
- With `--save-all` each frame is kept as `<time>-utility.png`; an incomplete one always is. How
  long each part of the capture took is in `timings.json`; `TOWER_TIMING=1` adds it to the closing
  lines (`TOWER_TIMING=2`: each one as it ends, on stderr).

### The survival rows, every wave

Above Utility in the list stand Damage Taken (Tower, Wall), Bonus Health Gained (From Death Wave),
Health Regenerated (Lifesteal, Tower Health Regen, Wall Health Regen, Recovery Packages) and Damage
Blocked (eight layers): what the tower took, and what kept it up, as running totals for the battle.
TheTowerSDK's survival model fits its hits to totals, and a wave's worth pins it far better than
ten. Each wave's film stops a moment with Damage Taken's heading at the top of the list's view: the
four sections are 21.2 rows with their headings, inside the 25.6 the view shows.

- **Reading.** The rows are found by their names within their section (Recovery Packages, Flame
  Bot and Chrono Field are rows of other sections too; rows above the first heading in view are the
  section before it), a row whose label was missed is placed from the others, and each figure is
  settled as Utility's are: spelled from the STATS drawings, or two of the recogniser's readings
  agreeing, or a lone ring for "0". A form these rows write is a count, a total ("48.60B") or
  Bonus Health's "0.00". A total never falls within a battle: one below the last is left out and
  named in `survivalSuspect`, as Utility's are.
- With `--save-all` each frame is kept as `<time>-survival.png`; an incomplete one always is.

### The whole list, every wave

Each wave's film reads every section of the list, and writes one line to `stats-sections.jsonl`.
Every row on the list is read whether the catalog has its name or not, so one the game adds is
picked up. The frames are read on a lane of their own, and the line is written once they have
been: its `seconds` is the film's time, and `paused` is false but for the set-up's, made with the
game paused. A film whose frames do not cover the list is dropped (`statsSweep` with `dropped`),
and the next wave's is made as usual.

A film is some thirty whole pictures of the window, about 300 MB, until its frames are read. With three
films still waiting (a recogniser that has slowed) the next is made for its stops alone (since
2026-12-23): Total Enemies, Utility and the survival sections are read as ever, so the wave's row lacks
nothing, but the wave has no line in `stats-sections.jsonl`, and its `statsSweep` says
`"dropped": "the reader is behind"`. A picture's memory goes back to the system as soon as the picture is let go.

Where the list stands is known from one look. The catalog has the list's sections and rows in
order, a row is one row's height and a heading 1.8 (measured on the kept screenshots), so the rows
and headings a look reads say which part of the list is in view, how far any other row is, and
whether an end is in view. The film knows from it how far the list is to be dragged, and where to
stop for the survival sections, Utility and Total Enemies. After the film the list is flung back
to its top by six quick swipes up, with no hold before the lift, so it coasts on after each and
its top stops it.

The window's stream sends sixty frames a second, so the list is dragged from its top to its end at
an even speed without a stop but at those three stops, and a frame is kept every so often (a
little over half the list's view apart, so every row is on two frames), each read for the list's
part of the window as it comes. The film is taken only when every two frames in a row have labels
in common and the last shows the list's end. `TOWER_SWEEP=speed,spacing` (default `3.2,0.55`:
window heights a second, and how far apart the frames are as a part of the view) films it
otherwise; `TOWER_SWEEP=pages` reads `--stats-survey`'s pass page by page.

`./capture --stats-survey` makes one such pass on its own, keeps each screenshot as
`survey-NN.png`, and prints the sections and rows it found, with how each figure was read.
`./capture --learn-survey out/<run>` reads those kept screenshots again and learns from them,
without the game.

## The cash and the coins

The battle screen writes the run's cash at its top left (`$ 1.17M`), and the coins under it
(`10.26B`). Both stand above the Tier / Wave modal, so they are in sight on nearly every screenshot
the tool takes, modal open (dimmed) or not. A frame at home, once a second, goes to a lane of its
own, which reads the two lines from their part of the picture (about 30 ms, against 170 to 260 for the whole
window), only when that part has changed since its last read; the words of any look the tool makes
for itself are taken too. A reading of the cash counts when it is near the last that did (within
three times either way); one further off counts when the next reading agrees with it within a fifth
(after a buy the cash falls and then rises at every reading). The coins only rise, and slowly: a
rise of a tenth counts at once, anything else on three readings running within a hundredth of each
other. Coins read at under a tenth of the last that counted need twenty readings running (since
2026-12-25): the figure is drawn over for a few seconds at a time and read clipped, the same each
second (`74` for 74.06B), while coins spent from the game's menus stay fallen. A K read small (`$ 646.60k`) is a K; the coin drawn before the coins, read into the figure
(`17.22B` for 7.22B), is left out, as is "Interest: $5.00K" written under the cash, whether read as
one word or two (its "$" stands about 0.15 across, the cash's at the left edge, under 0.09). An "interest" figure that floats up over the cash (`+$5.00K`) is not the
cash, and stray marks read around a figure (`•$ 5.09M`, `>$ Z.32M`) are left out.

Every reading is a line of `cash.csv`; each wave's row has the figures at its last reading and the
coins gained since the row before (`cash`). The dashboard shows them on the THIS WAVE panel as
they change, with `--upgrades` or without, and a replay shows each wave's. The upgrades go by them
(see "Buying upgrades").

```bash
./capture --cash-read out/<run>/peek-<time>.png    # what a kept picture's top left reads as
```

### The coin multiplier and All Coins Bonuses

Left of the Tier / Wave tile the battle screen writes the account's coin multiplier, after a coin
("x194.25"). It did not move through a whole battle of 2026-12-05, from wave 1 to 1564, through a
coin perk taken and raised, so when the tool drives the game it is read at each battle's set-up, where the game
is paused with the modal closed, and goes on every row of the battle as `coinMultiplier`. After
that it is read once a wave at home, with the tower strip, and on every other look at the bare
battle screen: a different figure read twice running is a `coinMultiplierChanged` event (`from`, `to`, `wave`).
The recogniser now and then joins it to the health regeneration left of it ("3.49K/s (C) x194.11"):
since 2026-12-15 it is placed, and clicked, by its own part of such a word.
When the set-up's look does not give it, one more is taken (since 2026-12-16): the whole window again, and
then the panel beside the tile by itself, with nothing over the battle screen. When that does not give it
either, the capture says so, keeps the picture as `coin-multiplier-not-read-<time>.png`, and goes without
All Coins Bonuses for that battle.

At the same set-up, once a battle, a click on the multiplier opens the game's All Coins Bonuses
pop-up: a row for each thing that multiplies coins ("Disable ads x1.50", "Starter pack x2.00", a
row the account lacks written "Inactive") and the total. It is read, kept as
`coin-bonuses-<time>.png`, recorded as a `coinBonuses` event (`multiplier`, `rows` with each
`label` and `value` as written, `total`, `file`) and closed by its X. If the click opens anything
else, or the pop-up will not close, the event says so (`opened` or `closed` false), the picture is
kept, and it is not tried again that run. TheTowerSDK models the same rows
(`computeTotalCoinBonus`).

```bash
./capture --coin-bonuses-read out/<run>/coin-bonuses-<time>.png   # the multiplier and the pop-up's rows a kept picture shows
```

## How long things take

Every run writes `timings.json`: each part of the capture by name, how often, and how long. These
were measured on the runs of 2026-12-04 and 2026-12-05 and on saved screenshots:

| | Before 2026-12-05 | Live runs of 2026-12-05, T7, still staying on STATS |
|---|---|---|
| A sweep of STATS | 18 to 22 s, all of it paused | paused 6.3 to 7.7 s (7.1 on average); about 11 s in all, the rest with the game running |
| A visit to the upgrade panel | 15 to 50 s paused | 4.6 s paused on average (2 s for a level or two); visits come whenever the cash buys something |
| Setting the speed | about a dozen recognised looks, 0.4 s after each click | 0.77 s: most of it the clicks themselves (x5.0 to x0.0 is nine, each held and let go over a frame or more) |
| Closing / opening the modal | 2 to 4 recognised looks each | 0.27 s / 0.39 s, by place |
| The look at WAVE INFO each wave | 0.38 to 0.42 s | 0.27 s |
| The health look each wave | 0.71 to 0.76 s | 0.50 s |
| Reading WAVE INFO (`--reader`) | 1.3 s by vote | 0.02 s by the matcher |
| The driver's wait for the recogniser | 220 to 290 ms behind a lane's read | 14 to 18 ms on average |
| Reading the cash | only on the upgrade panel | every look, about 70 ms with its wait, off the driver |
| A tap | pressed 0.08 s | 0.04 s |

Since the battle screen became home (the run of 2026-12-05 21:23, nine minutes at x5, T7):

| | Staying on STATS | At home on the battle screen |
|---|---|---|
| STATS read | Total Enemies twice a second (247 ms each), Utility on a third of waves (3.2 s a visit), the whole list every ten waves | the whole list every wave, filmed with the game running: 2.7 s; the wave's cycle 5.7 s of an 8 s wave |
| Rows with Utility and the survival sections | about one in three | every one |
| An upgrade visit | 9.3 s, 5.1 s paused | 4.7 s, 4.2 s paused; a card found in 0.57 s (0.94 s) |
| The upgrade panel at the set-up | 20.7 s, a fifth of the window at a time | 7.5 s, each tab filmed |
| The perk list | 14.3 s, paused | 5.1 s, not paused |
| An info pop-up | 1.4 s | 0.54 s |
| Waves gone by unseen | — | none |

How it is done:

- **One request at a time, the driver's first.** The system recogniser answers one request at a
  time in a process, however many threads ask: two reads of the whole window together took twice
  as long as one, and a read of a small strip made while a lane read the whole window waited 220
  to 290 ms for it. Requests now take turns (`RecognitionGate`): the driver's (a look it acts on),
  then the cash's, then the lanes'. `timings.json` has how long each waited
  (`recogniser: waited, driver`, …).
- **Waiting on the screen, not the clock.** The game draws about sixty frames a second and the
  window's stream hands each one over (taken at sixty a second now, thirty before). After a click
  the tool watches the frames for what the click was for: the battle screen behind the modal (its
  health bar by glyph), the modal's title, the speed in its strip, a panel's heading that has
  changed, a list that has stopped moving. Each quick move has a deadline, after which it goes the
  careful way, by recognised looks, as before.
- **Reading only what is needed.** Several parts of a picture are read as one request over the
  part that holds them all; the cash's part is not read again while it has not changed. The
  upgrade panel is read from its own part of the window.
- **A setting learned right.** The speed's step was learned from the first click the set-up made,
  which from x0.0 goes to x1.0: a step of 1.0 where it is 0.5, and every burst of clicks sent half
  what it should. It is learned from a click between two speeds of x1.0 or more now.
- **Off the driver's thread.** Pictures kept by the driver (a gem look, the perks, the heat) are
  written on a thread of their own, and the drawings learned are saved without holding the lock
  the driver's every look at the title waits on.

`./capture --scroll-probe` (with the modal open on STATS) turns the scroll wheel over the list and
says whether the game moved it: a list moved by the wheel would not coast on as a dragged one does.
On 2026-12-05 the game did not take it (an iPad app's Unity lists on a Mac do not, unless the game's
Touch Alternatives "Scroll Drag" is on), so the lists are dragged.

## The tower's stats

Each in-run upgrade card writes its stat's value above its price ("Damage 759.65K", "Critical
Factor x37.60", "Attack Range 69.50m", "Health Regen 3.49K/sec", "Damage / Meter x1.1215 / m"):
the stat as the game composes it from the workshop, the labs, the cards, the modules, the relics,
the perks and the battle's levels. TheTowerSDK builds the same figures from those parts. When
the tool drives the game, every look at the panel the tool makes anyway (each visit's, a gem taken) takes in
the cards it shows, and the battle's stats are written as a `towerStats` line in `events.jsonl`:
those shown since the last line, at the end of each visit to the upgrade panel (inside its pause),
when a rewrite of the game's export is taken in, when a battle ends and when the run stops. Each
stat has its value as written and as a number with its unit (`%`, `x`, `m`, `/sec`, `x/m`, `s`, or
none: a card writes metres and seconds where the Wave Info panel writes suffixes). The recogniser's
lookalikes are put right first (the baht sign for B, Cyrillic б for 6 and З for 3, Z for 2, a comma
for the point); a value still no figure a card writes ("69. .50m", split at its point) is not
taken, and the next look reads it again.

A card shows no level. `level` is one the screen gave with the value, and `levelBy` says how:
`max` (the card shows Max), `price` (its price at x1, which the levels gained this battle make; not
where a neighbouring level writes the same price), or `info` (the info pop-up opened from that card,
in the same pause). `counted` is the tool's own count of the stat's levels under `--upgrades`, where
it is not that level and the battle's levels are known: the export's level with the levels bought
and seen since, which lags the free levels. (It was once written as the level, and a value was
recorded beside a level minutes old, or the workshop's.)

Once a battle, at its set-up, where the game is paused already, the three tabs are read through
from top to bottom so that the stats no visit reaches are on record too: a `towerStats` line with
`why` "set-up", the `count` of stats read and the `seconds` it took (about 15 to 20, the game
paused). `--no-tower-stats-pass` leaves it out. The cards are named by the in-run upgrade table
(`in-run-upgrades.json`), which `./capture` writes.

The panel beside the Tier / Wave tile writes the tower's damage after a sword and its health
regeneration after a heart ("7.63M", "920/s"), the Damage and Health Regen cards' figures. They are
read from the picture each wave's look at the health bar takes, and from any look made with the
modal closed, and go on the wave's row as `towerStrip`.

```bash
./capture --upgrades-read out/<run>/peek-<time>.png   # each card's value, as a visit reads the panel
./capture --coin-bonuses-read out/<run>/peek-<time>.png   # the damage, regeneration and coin multiplier beside the tile
```

## The health trace

One look a wave says where the tower's health stood as the wave began; it cannot show what
happens in between: regeneration through the cooldown between waves, a Vampire's drain, a Ray's
shot, a recovery package's heal, what a rise in max health does to the current. TheTowerSDK's
survival model assumes each of those.

At home on the battle screen (see "What the tool does to the game") the bar is read on every
frame, and every change goes to `health.csv`: the trace is always on, but for the four or five
seconds of each wave the modal is open for its film. `--no-health-trace` writes the bar once a
wave instead.

## The Energy Shield

Since 2026-12-26 the bar beside the shield at the top left of the battle screen, under the gems, is read on the frames in which
Demon Mode or Nuke is watched for (`EnergyShield.swift`). It is upright and fills from its foot, in blue while the shield charges, and it
turns pale once a charge is ready: a bar that looks full may still be blue. A card preset without the Energy Shield has neither shield nor
bar. It goes by colour alone, and only a bar pale from end to end is a charge ready. What it is for is in
[driving.md](driving.md), "With an Energy Shield charge ready".

## Round stats

When a battle ends on its GAME STATS box, the tool (unless `--no-stats`) taps MORE STATS, which opens
ROUND STATS: the game's account of the whole battle, in the same kind of list as the STATS tab.
The list is dragged to its top and read to its end, each screen kept as a picture, the panel
closed by its X, and everything written as one `roundStats` line of `events.jsonl`. The battle is
over, so nothing is paused or missed for it; with `--auto-restart`, RETRY is clicked afterwards as
before. The panel is a pop-up the tool knows, so one left open is closed before RETRY is looked
for. If MORE STATS opens something else, or the panel will not close, the tool says so and does
not try again that run.

Labels repeat between sections ("Death Wave" stands under eight headings), so a row whose heading
has scrolled off its screen keeps the heading it had on the screen before: the screens overlap. A
figure under the panel's copy button is taken from the next screen, where the row stands higher.
The text recogniser drops short numbers in this list ("0", "3", "11"): such a figure is spelled
from its glyphs by the drawings the STATS list is read with, and failing that a lone "0" or "1" is
told from its pixels (a ring, a narrow stroke). A figure nothing could read is written as "".

This ran against the game on 2026-12-03 and 2026-12-04, at the end of a Tier 12 and a Tier 11
battle: 13 screens each, closed by the X. Read again from the pictures they kept, each list is 145
rows in 16 sections with every figure read. `--round-stats-read <picture>` prints the rows a kept picture shows, and
`--round-stats-read <run folder>` the whole list from a run's `round-stats-*.png`.

## Screens

Each look that is not one of the modal's two tabs is given a name: the battle screen, a known
pop-up over it (All Coins Bonuses, read at a battle's set-up and otherwise closed; Perks, Round Stats, a tournament's Tournament Heat: closed by its
X; an upgrade's info, read and closed by a tap outside it), the main menu, or unknown. The main menu on two looks running ends the run at
once; a screen with no name is kept as `unknown-<time>.png` (once for each) and nothing is clicked
on it. A minute of nothing known still ends the run, as before.

## When readings are incomplete

- **Every reading incomplete on some tier or account:** an enemy-specific lab or battle condition
  can make cells differ that the checks expect to match. `--no-cross-checks` turns those off;
  `--no-sequence-checks` is for a battle condition where a skip counter can fall.
- **`stale` is `yes` in the CSV:** the panel's wave is behind the wave in the battle's header, so
  the panel is not updating while open. Use `--reopen` (see `--where`). (Not in a tournament: the
  bar there is the heat's, kept as `heatBarWave`, and no row is called stale by it. Every row of the
  tournaments of 2026-12-05 was, by a bar nine behind the title.) A bar more than 20 waves from the panel is
  misread and is dropped, since 2026-12-22: of 75,428 rows all but 38 were within three, and those 41 off or more.
- **Every reading incomplete after a perk:** the Boss health perk changes the Boss's share of Basic's health, and its
  figure is read from the list of perks. Since 2026-12-22 a list read without that row does not take the figure
  away (a perk never leaves a battle), and the share is held to what the written figures can stand for, not to 1%.
  The figure itself can move in a battle: a level of the Improve Trade-off Perks lab that finishes raises the perks the
  battle holds at once. Since 2026-12-25, when two waves running read complete but for the Boss's health, the list of
  perks is read again (the film of it, as after a perk; not again within a hundred waves unless the figure has changed).
  Since 2027-01-01 a battle whose list has not given the figure yet is held to the one the run's battles last had: it is
  your labs' figure, not the battle's. So the waves before a new perk's list is read are complete, and so is a battle's
  last row, which is often written once the next battle has begun.
- **The matcher passes everything to the vote:** the window size has changed. Rebuild the templates.
- **A panel with no skip counters.** A Dissonant run without Utility (game build 1326, 2026-12-17)
  showed no Enemy Attack Level Skip or Enemy Health Level Skip row in WAVE INFO's footer. Since
  2026-12-17 such a panel reads complete without them, by the matcher or by the vote, when its
  pixels show neither counter nor either label (one counter without the other is still a misread). The
  row has `skipCountersShown: false` and no counters, and the dashboard says "not shown". Its STATS
  list's Utility section counts the same two (`Enemy Attack Levels Skipped`, 0 in that run), and
  `pnpm sdk-check` and `pnpm sdk-fixtures` take them from there.
- **A second look at WAVE INFO.** An incomplete reading has the wave's WAVE INFO looked at again,
  twice at most, between two waves. If the wave turns during that look, the wave that ended is not
  filmed and its row has no STATS count. Since 2026-12-17 no second look is asked for once three
  waves running have had no complete reading, until one does or a new battle begins; the log says when
  it stops.
- **STATS incomplete for a stretch:** look at the kept `-stats.png` files and `stats.csv`; the type
  rows did not add up to the total.
- **Utility missing or `utilityComplete` false for a stretch:** look at the kept `-utility.png`
  files and the `suspect` column of `utility.csv`. "not in view" means the film's stop did not put
  the section in view (a row the game has added above it moves it); a film dropped now and then
  leaves its wave without one.
- **`✗ text recognition is failing`:** (what was asked, and how the Mac stood, is in `recogniserTrouble`: see
  [files.md](files.md)) the system's text recogniser stopped answering, and it does
  not come back for as long as the process lives. Seen on 2026-11-30, 2026-12-01 and 2026-12-02.
  On the last two, a Debug build of the tool (a `--ocr-file` or a probe, run from another
  checkout) had been started beside the run. The recogniser's model is compiled into a
  cache named after the process (`~/Library/Caches/<name>/com.apple.e5rt.e5bundlecache`), and a
  different binary of the same name compiles it again (a minute or two, measured). When it is
  done, a recogniser already running from the old one fails for good. This was reproduced:
  a release `--reread` failed 77 seconds after a Debug `--ocr-file` started; two copies of one
  build do not do it. So a capture now goes by the name `towercollect-live`, with a cache
  of its own: the one-off modes keep the program's name and cannot reach it (also reproduced: the
  live capture read on through the same rebuild). Its first start compiles that cache, about a
  minute of "Getting ready", and later starts take seconds. If the recogniser fails all the same:
  - Wave Info is still read (the matcher needs no recogniser).
  - STATS is read by glyph from where its rows were the last time the recogniser read them
    (the driver keeps the list where it was). The log says "STATS is read by glyph from where its
    rows last were", and `readings.jsonl` has `"statsReader": "layout"`. The other sections on
    the screenshot (`statsMore`) are not read.
  - Gem looks, upgrade visits and sweeps wait: they need the recogniser to find what they look for.
  - After a minute, a run that `./capture` started ends itself and is started again (see "Start").
    A run started by hand says so once and carries on as above.
  The kept `-stats.png` of any wave that went unread can be read again with `--reread`.
