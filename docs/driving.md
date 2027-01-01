# What the tool does to the game

Everything it taps and why: each wave's cycle, gems, starting battles, upgrades, the Workshop survey, perks, tournaments, Demon Mode. Part of [TowerCollect](../README.md); the other pages are listed there.

## What the tool does to the game

Unless `--no-stats` or a one-off mode is given, the tool pauses the game, screenshots WAVE INFO for
the wave it is paused at, films the STATS list, reads the upgrade panel and the info pop-ups it has
(see below), sets the speed (`--speed`, default 5.0), closes the modal, and from then on stays on
the battle screen (since 2026-12-05; it stayed on STATS with the modal open before):

1. **Home is the battle screen**, watched frame by frame as the window's stream gives them:
   - the tower's health bar, read by its glyphs on every frame; every change goes to `health.csv`;
   - Demon Mode's button, when it is due;
   - the cash and coins once a second;
   - gems, taken as they show;
   - the tower strip and the coin multiplier, once a wave;
   - the Tier / Wave tile, for the wave to turn.
2. **When the wave turns**, the modal is opened by the tile (its title says the wave), and:
   - the whole STATS list is filmed from its top to its end with the game running (see "Lists
     filmed" below). The film stops a moment on the survival sections, on Utility and on Total
     Enemies, and each of those frames goes to that section's reader. Each press of the film
     begins with a short move, the one the game does not follow. A stop where the list still did
     not go as far as it was dragged (told by where the headings stand on the picture, with no
     words read) is put on its place by a short drag of its own before its frame is taken;
   - WAVE INFO is screenshotted;
   - the list is flung back to its top for the next wave's film;
   - the modal is closed.
3. **Between turns, from home**: an upgrade visit when the cash buys something (the game is paused
   for it), the perk list after a perk (filmed, not paused), a perk choice, a second WAVE INFO
   look when the first did not read.

The count Total Enemies shows just after the turn is the count the wave that ended came to (with a
second or two of the next), so it is written as that wave's, as the last look before the turn
was. It is taken twice, a moment apart: the gap a Scatter's splits leave between Total Enemies and
the type rows is believed once two looks show it. Utility, Counts and the survival sections go to
the wave they were read in.

A wave's cycle (open, film, WAVE INFO, fling, close) takes about six seconds (5.97 s on average,
6.66 s at the longest, over 579 cycles of the T7 run of 2026-12-12 at x5). When two of the
last three waves with nothing else to do ended before their cycle did, the game is slowed a step
from home, not paused: at most every three waves, never under x1, and the next battle starts at
`--speed` again. `gameSpeedLowered` in `events.jsonl` says when.

A speed the game does not offer (x6.0 without the perk) is asked for once a battle, and each pause then
goes back to the most it offered (since 2026-12-16), in a tournament, or elsewhere until the list of
perks has the speed perk. With `--no-perk-list` it is asked for each time, as before.

Once the list of perks has "Increase Max Game Speed", the game is set from x5.0 to the fastest it then goes
(from x4.5 or less, if it had been slowed as above), and each pause of the tool's puts it back to that. The perk
adds x1.00 and a part more by the Standard Perks Bonus lab, and the control gives that part as one last click
over x6.0: x6.1 with the lab at x1.14. Since 2026-12-27 the tool goes to x6.0 and then presses "+" for as long
as the figure rises, and tells the apps the top it found (`gameSpeedTop` in the status), which their steppers end
at. The next battle starts at `--speed`. `gameSpeedRaised` in
`events.jsonl` says when. A run asked to go slower than x5.0 (by `--speed`, or from the phone), or
started with `--no-perk-list`, is left at its speed. A run started with `--keep-speed` (start
monitoring, and each time `./capture` starts it again) is raised from any speed it found: that may
be the tool's own, a step the governor took before a relaunch or the x5.0 a set-up left, and a
battle found at x6.0 goes on there. A battle found at the x1 the run before had slowed it to for Demon Mode's
watch goes on at the speed it was slowed from, once the watch is over (since 2026-12-27: the folder carried on
says so, `demonModeSpeed`). A speed asked from the phone since holds it, as `--speed` does.
The speed is the one shown before the first pause, also when the modal or a pop-up was over the
control: a capture stopped in the middle of a film leaves the modal open.

A wave at x6.0 lasts about six and a half seconds, which a cycle only just fits in. Faster than
x5.0 the game is not slowed for it: **some waves are passed over** instead. One is when the cycle
before ran into it, and one after four waves filmed with no second left over; never two running.
The tool stays at home for it, with the health bar, the cash, gems, perks and upgrade visits as
ever, and films the next. What only the film and WAVE INFO give (Second Wind's and Demon Mode's
counts with them) then comes a wave later. At x5.0 or less a wave is passed over only for the list
after a perk, when the waves have left no time to read it.

- Clicks go to the game in the background: the mouse is left alone and the game window can sit
  behind other windows, but not minimised. `--click-probe` checks that this works on your system,
  and says whether any part of a click moves the game's window among the others;
  `--foreground-clicks` uses the real mouse where it does not. If the window does come forward
  during a run, the log says so and names what the script had just done.
- The speed is read only where its control is. The coins multiplier beside the Tier / Wave tile is
  written the same way ("x190.91"), and a click beside it opens the game's All Coins Bonuses
  pop-up. If that pop-up is open, however it came to be, the tool closes it by its X and goes on.
- The game's window is streamed into memory (ScreenCaptureKit), and a look is the stream's newest
  frame, which costs nothing measurable. A PNG is written only for a screenshot that is kept.
- One thread drives the game. Screenshots and frames are read on other threads, one request to the
  system's text recognition at a time, the driver's first; and written in wave order by another.
- If the battle screen does not show (no health bar and no tile) for two seconds, it looks for the
  way back. If the screen shows no modal, tile or speed control for a minute, it keeps that screen
  as `battle-ended.png` and stops with its totals. Whether the battle ended it cannot say, so since
  2026-12-22 the event is `battleLeft`, with the `screen` it saw, and the next run can carry the battle on.

### How much is filmed

Every wave's cycle feeds TheTowerSDK and the coach the battle as the game shows it, and it takes
most of a wave (above). On a tier farmed for days that adds little to what is recorded of it, and
each cycle loads the text recognition whose hangs restart the tool. So how much a battle is filmed
is chosen (`Collection.swift`):

- **full**: every wave, as above.
- **lean**: the battle screen is watched as ever: the health bar on every frame, the cash and coins,
  gems, the perk bar, the tower strip, the end. Everything decided from it is decided as before:
  upgrades bought, gems taken, perks read and chosen, the speed raised to x6.0, the battle's end and
  RETRY. The modal is opened for a whole film every `--sample-every` waves (50); at a battle's first
  waves; when the tile goes lower (a new battle) or jumps more than ten (a misread, or a long time
  away); and every wave while Demon Mode waits for Second Wind, whose count only the film reads (a
  card preset without both cards, as farms have, does not). The film's row stands for the waves let
  by since (`wavesPassedOver`, as for a wave passed over at x6): its count and its cash are as the
  last of them ended, its `waveSeconds` the length of them all. `health.csv` and `cash.csv` still
  have every reading, each with the wave the tile showed, so the battle's economy is there wave by
  wave; `summary.json`'s curve is made from both.
- **auto** (the default): full while this kind of battle (its tier, farm or tournament, on this
  game build) has fewer than `--coverage` (3) battles of 300 rows or more recorded at full cadence
  under `out/`, and always for a tournament; lean after. A new game build starts full again. The
  battles are counted off the driver when the run starts; until they are, it films every wave. A
  battle the capture starts on a tier it picked at the main menu is counted by that tier from its
  start (since 2026-12-28), before its own title has been read.

`--collect full` (or `--every-wave`) and `--collect lean` force one. The phone's Live (under More
controls) and the Mac app's controls have an **Every wave** switch (`setCollection`: on is full, off
is auto again), and Start a switch for the next run. Each battle's choice and each change is a
`collectMode` event (`mode`, `why`, `asked`, `sampleEvery`, and `coverage`, the battles of its kind
counted), run.json says what was asked (`collect`), the dashboard's header says "lean · film every
50" while it is, and the phone's status has `collect` and `collectWhy`.

### Lists filmed

The STATS list, the perk list and the upgrade panel's three lists are read the same way
(`ListFilm.swift`): dragged from one end to the other without a stop while the window's stream
keeps a frame every so often, each frame read for the list's part of the window as it comes, and
the frames put together by what two in a row both show. The frames are kept a little over half a
view apart (each row is on two of them), and a film whose frames do not overlap is not taken.

- **STATS**: 3.2 window heights a second, about 25 frames, three seconds (`TOWER_SWEEP=speed,spacing`
  for other figures; `pages` page by page). Every wave's list goes to `stats-sections.jsonl`.
- **Perks**: from the end the list was left at to the other, with the game running; the length is
  the perks known and three more (the whole catalog's at a battle's first read). It took ten to
  twenty seconds a screen at a time, paused. Since 2026-12-22 a film going up swipes the list to its
  end first (a perk gained since stands on top, and puts the last row out of view), and only the
  rows' text is read, without the icons beside it: an icon was read into the second line of its row.
- **Upgrade panel**: at the set-up each tab is filmed, which reads every card's stat and maps
  where each card stands; a visit then drags straight to a card by the map
  (`TOWER_UPGRADE_FILM=search|map|film`: as before, by the map, or each tab filmed again on a
  visit).

## Gems

`--gems` (on unless `--no-gems` or `--no-stats`) claims the ad gem. Its `CLAIM` button stands at
the window's left edge on the battle screen, which is the tool's home, so it is looked for there:
once a second the button's strip is read (sixty claims a day is the game's limit, counted by the
tool's own claims), and when it shows CLAIM a whole look is made and the button clicked (again
while it stays, for gems stacked by the Vault's upgrade). The gem counter is read before and after:
a claim it bears out is `"confirmed": true` on the `adGems` line in `events.jsonl`. A battle is
counted no more gems for a claim than the game pays (six, or two for the floating gem), whatever
the counter read: it is misread now and then, and quests and guild boxes move it too. The picture the
claim was made from is kept as `peek-<time>.png`. The button is only clicked during a battle: the same tile
on the main menu is left alone. It assumes the No Ads purchase: a click claims at once. Without it a click starts an
advert, which the tool does not know how to sit through.

The floating gem (the block that circles the tower) is looked for at home too. It is found by
its pixels: a square frame with a purple glow and a white gem inside, on the circle it travels
round the tower. A Boss walking in through that circle looked the same to it (a square frame,
with white inside where a beam crossed it): every tap at a "gem" that missed in the runs of
2026-12-04 and 05 was on a Boss wave. A Boss's thick magenta frame glows over 1,400 pixels in a
window 1284 wide, the gem's thin one 370 to 680, so a frame that glows more than 1,100 is a Boss's,
and so is any frame standing inside it. When a tap misses all the same, the pictures it was aimed
from are kept (`gem-miss-<time>-<n>.png`, listed in the `floatingGem` line with where each aimed). It moves, so it is found twice a moment apart and tapped where it will be when
the tap lands, up to three times; the gem counter rising by two is the check (`floatingGem` in
`events.jsonl`). It is looked for from wave 10: at the first chance, since one may be waiting,
and after a tap by the game's rule (thirty minutes and four hundred waves; eleven minutes for a
new battle's first). While one is due it is looked for once a second.

`./capture --find-gem <picture or folder>` says where the detector finds the gem in kept
pictures, and `./capture --battle-watch` takes a picture of the game every two seconds without
clicking. The detector's sizes are fractions of the window, measured at one window size
(1284 pixels wide); it has not been tried at another.

## Starting battles

`--auto-start` (not with `--no-stats`): if the game is at its main menu when the tool starts, it clicks
the BATTLE button, and the battle is paused and set up as one started by hand is. The battle is
the one the menu has selected, unless `--tier 11` names another: the tool then clicks the
Difficulty panel's arrows until the menu shows that tier, and only then BATTLE. If the tier will
not come up (it is not unlocked) the run ends with no battle started. With a battle already
running `--tier` does nothing, and says so. RETRY repeats the tier of the battle that ended.
Since 2026-12-24 the tier is taken for picked on the second look that shows it, a `battleStarted` from the main menu
says the tier the menu showed (`tier`), and the set-up holds the battle's own title to the tier asked for: where they
differ it says so, with a `tierNotAsAsked` event (`asked`, `tier`). The agent's queue keeps an entry whose battle began
on another tier, and stands still with why.

Also since 2026-12-24. A start and auto-restart are taken once more between a battle's end and the start of the
next, so that one asked for as the battle fell is the battle that comes, and not one after it; what taps the game
waits for a battle to tap in. A capture started with the game on another tab, a page or a box over one goes to the
Battle tab first, as every other start does. The kind and the speed of a battle asked for after the current one
wait with its tier, and are the main menu's as it is started; a tournament asked for after it lets it go. Where
the next battle is not started, the run stops and says why (the way to the main menu that failed, or a RETRY the
box did not answer), with a `battleNotStarted` event (`why`, `screen`).

`--auto-restart`: when a battle ends on its GAME STATS box, the tool keeps that screen
(`battle-ended-<time>.png`), clicks RETRY, sets the new battle up and carries on in the same
folder. A new battle's waves start again from 1 in `readings.jsonl`; `events.jsonl` has a
`battleEnded` line (wave, tier, what killed the tower) and a `battleStarted` line between them.
The run then only ends when it is stopped, by End battle (since 2026-12-16), or after `--hours`, which are of the run
and not of each start of the tool `./capture` makes (since 2026-12-27).
A Dissonant run is not made again (since 2026-12-17): its boost goes by the best wave its tab has
reached on the tier, so a second that gets no further gives nothing. A usual battle on its tier comes
after it, by HOME and the main menu, with the card preset there was before it. One ended for a
tournament (`--start-when now`) was not played out, and is made again after the tournament. If a new battle's set-up cannot
be done (the speed control cannot be found, say) the run ends with a message, as at the start.

**A Dissonant run ended at a wave** (since 2026-12-30, `EndWave.swift`). `--end-at-wave 5000` with `--dissonant`, or End at
a wave on Start, ends that run once it reaches the wave, as End battle ends a battle: the boost goes by the best wave
reached and stops growing at wave 5,000, so a run that has what it was made for only takes the farm's hours. Nothing is lost by
it: the runs ended by hand on 2026-12-19 stood in the game's next export at exactly the wave their end boxes said (5,624
and 118). What comes after is as if the tower had fallen: the battle asked for after it, or with auto-restart usual battles
on the tier, or the capture stops at the main menu.
Two readings must say the wave, the Tier / Wave tile's and the modal's own title, since a battle ended on a misread wave
cannot be had back; at the end wave or past it, as Wave Skip passes waves over, so the run may end a wave or two later. From
the end wave on no wave is let by unfilmed until the battle has ended. One that does not end is tried on three waves, and then
goes on, with an `endWaveNotDone` event the apps are told. The wave is changed or taken off while the run is on (`setEndWave`:
[remote.md](remote.md)). It is of that run alone: a farm after it has none, a run cut short for a tournament is made again with
it, and a start after a crash takes it up only where the battle found is on the same tier and no earlier than it was last
seen. No other battle is ended at a wave. As of 2026-12-30 it has been tried on a scripted game, and not yet on the real one.

**What is not a battle's end** (since 2026-12-16). The box that asks how to leave the battle (EXIT BATTLE, END
ROUND), met open, is left for a minute in case the player opened it, then closed, and the battle goes on. A
main menu that says RESUME BATTLE has the battle in hand still: it is waited for ten minutes, and then the
run ends with a `battleLeft` event and no `battleEnded`.

## Buying upgrades

`--upgrades auto` (on unless `--no-upgrades` or `--no-stats`) spends the battle's cash on in-run upgrades, by a preset in
`upgrade-presets.json` beside this file: a player's own, kept out of git.
`upgrade-presets.example.json` shows the form. The Mac app has an editor for it (since 2026-12-21: [remote.md](remote.md), "The upgrade presets' editor"). There is one preset per card preset, by its name,
and `auto` takes the one named like the card preset in use (`--upgrades Farm` names one). A card
preset with no upgrade preset (DATA, say) buys nothing.

**Which preset.** The game's export names its card presets and says which is in use
(`PresetName`, `CurrentPreset`). Under `auto` the upgrade preset is the one of that name, or one
that lists the name under `"cardPresets"` (so one preset can serve several card presets); names
are compared without their case or the spaces around them, and two presets may not answer to the
same card preset. The choice is made when the tool starts, at each new battle, and each time the
export is rewritten; every change is said in the log and recorded (`upgradePreset`), with the
reason. A battle's first choice goes by the export written before it: if that export is more than
six minutes old (the game writes one every five while it runs) the card preset is not known, and
the set-up's buying waits for the next export. `./capture --upgrades-plan` lists every card
preset with the upgrade preset it would be bought by, the preset and the cards of each kind of
Dissonant run, and the export's age.

**A tournament may have its own** (since 2026-12-24). One preset may say `"tournament": true`: under `auto`
every tournament is bought for by it, whatever card preset is in use, from the moment the battle is known to
be one (its tile, or the heat's modal); it answers to card presets as any other preset does besides. So the
card preset a tournament is played with need not be one kept for tournaments alone. With no such preset a
tournament is bought for by its cards, as before.

**A Dissonant run has its own** (since 2026-12-15). A preset that says `"dissonant": "attack"`
(or `defense`, `utility`, `weapons`) is for the runs that go without that tab. It is taken by the
kind of run, whatever the cards in use and whatever `--upgrades` named: a preset named there is for
usual battles. (One that is itself for a Dissonant run is taken as named.) It answers to no card
preset, so a usual battle never has it. What kind a battle is, the tool knows from having started
it; for one it only met, from a tab of the upgrade panel that reads DISABLED, and then from the
first export the game writes in the battle, which has the last word. With the kind known from the
start, the set-up buys at once, however old the export. A kind with no preset of its own is
bought for as a usual battle, and that is said. Whichever preset is in use, nothing is planned on
the tab the run goes without, and none of its cards is looked for.

**The cards of a Dissonant run** (since 2026-12-15, `CardLoadout.swift`). Such a preset may say
which cards the run is played with: `"cards": { "preset": "DISSONANT", "equip": ["Health", ...] }`.
Before the tool starts one, at the main menu, it opens the Cards tab, takes that card preset, reads
the whole INVENTORY list (a card in use has a green tick), takes out the cards that are not wanted
and puts in those that are, and reads the list again. The first of the list that there are slots
for go in; one that is not owned, or would not go in, gives its slot to the next. A card is tapped
only with that preset's button green in the look just taken, only under the INVENTORY heading (BUY
NEW CARD is over it), and once: its tick must be seen to change, and it is not tapped again if it is
not. Cards that are right already are left, so a run of the same kind after another taps none.
The list coasts after a drag and shows only cards that are owned, so a row gone by unread would look
like cards not owned: each stop must share a card with the one before, and the ticks counted must be
the slots taken ("17/17"), or nothing is tapped.
With the tab left as the game has it (`--dissonant` alone), the Dissonant Run box is opened to read
which it is, and closed, first. If the cards cannot all be set, the run is started all the same:
it is said in the log, and in the `cardsSet` event. The next battle the tool starts that is not
Dissonant goes back to the card preset that was in use before (kept in
`~/Library/Application Support/towercollect/cards-before.json`), unless another has been chosen since,
in the app or by hand. (Since 2026-12-23 a tournament with cards of its own is gone back from in the same way.) A run started by hand has its upgrades by its kind, and its cards left alone.
`./capture --dissonant-cards attack` sets the cards of that kind and starts nothing.

**The cards of any other preset** (since 2026-12-24). A preset for usual battles may say its cards in the same
way (`"cards": { "preset": "Push", "equip": [...] }`), so that the deck a list was written for is written down
beside it. They are never set before a battle: `./capture --cards-set Push` puts them into that card preset
from the main menu with no battle in hand, by the same taps under the same rule, then takes again the card
preset that was in use, and starts nothing. Nothing is kept to go back to.

**The perks of a preset** (since 2026-12-24, `PerkLoadout.swift`). A preset for any kind of battle may say which
perks are never offered in it and in what order the game's Auto Pick takes the others:
`"perks": { "ban": ["x1.80 Coins, but Tower Max Health -70%", ...], "rank": ["Perk Wave Requirement -20.00%", ...] }`.
A perk is named as `perks.json` has it, or with your own figures as the game writes them. The game has one list of each for every battle, so the tool sets
them at the main menu, after the cards, before each battle it starts from there: it opens PERKS, takes out the
bans that are not wanted and puts in those that are, and drags the rows of Auto Pick into place. As many are used as
the labs allow (Ban Perks, Auto Pick Ranking), counted on the screen: those further down each list wait for the next
level, and since 2026-12-27 the log, the `perksSet` event (`banSlots`, `rankSlots`) and the apps say how many fitted
("3 of 4 bans fit the Ban Perks lab"). One the game does not list (a weapon's perk without the weapon) gives its place to the next. A list left out is left as the game has it,
and so is everything with a preset that has no `"perks"`. First Perks and the Auto Pick Perks setting are never touched; with Auto Pick off the
ranking does nothing, and the log says so.
Which preset it is goes by the card preset in use, read off the Cards screen, or by the kind of a Dissonant run; one named
from the apps (for the run, or since 2026-12-27 with the battle asked for: a start from Start or the queue carries it, and
the tool keeps it for that battle) is that one, also in a run that buys nothing. What
the game has is read off the PERKS box, not from the export, which may be from before you changed something; with nothing to change
nothing is tapped in it. A battle by RETRY starts on the perks the last one had: where the export says they are not the
preset's, the tool goes by HOME instead; so it does, since 2026-12-27, from an end box it finds as it starts. A tournament has no perks, and none are set for one. If they cannot all be set the battle is started all
the same: it is said in the log, and in the `perksSet` event. The battle after such a try is left to RETRY, the one after that is tried again,
and after three tries running that failed they are left for the rest of the run (since 2026-12-27). Since 2026-12-25 the apps show it too, under Upgrades among the run's
controls: the perks of the preset in use, and whether they were set as it has them, not all of them (with the reason), or not by the
tool in this run ([remote.md](remote.md), "The Mac app").
`./capture --perks-set "Dissonant Utility"` sets those of that preset and starts nothing.

A preset may also have one card swapped for another in the battle, once Demon Mode has fired (`"afterDemonMode"`) or from a wave
on (`"lateSwap"`, since 2026-12-26); not both: see "A card swapped after Demon Mode" and "A card swapped from a wave on".

A preset named on the command line that is not in the file ends the run before it starts, and so
does a key the tool does not know (`"fromwave"` for `"fromWave"`), in a preset or an entry. That is
with `--upgrades` asked for. Where buying is only on by default (the apps' starts name no preset for
"auto") a file the tool cannot take does not end the run: it goes on, buys nothing and sets no perks,
and says so once in the log. The Mac app's editor has the tool read a file through before it is saved.
Keys that start with `_`, and `notes` and `why`, are yours.

A preset is a list in priority order: an upgrade (as the Workshop names it) and the in-run level
to take it to, or `max`, and if wanted the wave it waits for. On each visit the entries are bought
in order, each as far as it wants. The first that the cash does not cover is bought as far as the
cash goes, and the list stops there: what comes after waits until it is met. `keepCash` is never
spent (Project Funding goes by the cash held).

**`gain` in place of `to`.** An entry may say how many levels the stat is to have gained this
battle (`"gain": 300`) where it would say the level (`"to": 2800`). Cash prices go by the levels
gained, so a rung written this way costs the same whatever the workshop's level, and needs no
change when the workshop's is raised. An entry has one of the two.

**Small rungs.** The list is a queue, not a budget: an entry that costs $27M takes every dollar
until it is met, and what is after it gets nothing meanwhile, while free upgrades take its cheap
rows. So a stat is best named many times, in small rungs set between the others' in the order the
cash should go (`gain` 50, then another stat's, then `gain` 100, ...): the cheap rows of every stat
are bought first, and free levels then land on dearer ones.

**Turns by the cash a minute.** A preset with `"bracketMinutes": 0.5` buys by turns: the stats go
round in the list's order, and a turn is over once half a minute of the battle's cash has gone on
the stat (always one level at the least; sooner when its entry is met). An entry's `"brackets": 3`
makes its stat's turn three times that. The cash a minute is the game's own count of the cash
earned (`CashEarnedThisRound`) over the time between the last two exports; until an export says
it, the list is the strict order it otherwise is. Turns share the cash evenly, which a list in
small rungs does not have to: a replay of the T7 farm of 2026-12-07 lost about 2.5% of its skipped
enemy level-ups to turns, whatever their length, so try a preset with `--upgrades-replay` before
it is given turns.

**A kept run, played again.** `./capture --upgrades-replay out/<run> [preset]` gives a preset the
cash and the free upgrades a kept run had (its `exports/`), buys by the same plan the tool makes
in a battle, and prints the levels by each wave beside what the run itself did, with the cash
spent, the Max Recovery x Health buffer over the workshop's, and the enemy level-ups skipped. With
`--upgrade-presets` it is another file's preset, so two orders can be compared on one battle. It
clicks nothing. The cash is taken as the run earned it, whatever is bought, and free levels are
shared evenly over each tab's stats.

**Interest.** Enough cash is always held for a wave to pay its most interest: the cap (the Max
Interest lab's: $50 with none, $5,000 at level 11, $15,000 at 15) over the rate (Interest / Wave's
table value at its level, times 1 + 0.02 a level of the Interest lab). With Interest / Wave at 99,
the Interest lab at 8 and Max Interest at 11 that is $72.6K. The labs' levels come from the export
(`ResearchLevel`), the rates from TheTowerSDK and the caps from the wiki (in-run-upgrades.ts says
why not the SDK's). Whichever is more of that and `keepCash` is held, which serves both, and no
visit is made for cash that only covers it. `--upgrades-plan` says what is held; `upgradeVisit` and
`upgradeCheck` lines have it as `interestReserve`. (On the runs of 2026-12-05 every played wave
already paid the $5,000, since kills refill the cash before a wave ends: the reserve is insurance.)
The Cash workshop enhancement, which raises the cap, is not counted; an account with utility
enhancements is told so.

The held cash is kept at the taps too, not only in the plan. The plan prices its levels by the
levels the tool believes, and a card can say a higher level (free levels since), whose prices are
higher; taps can also buy levels the count misses. So each burst of taps is sized by the cash the
panel shows then: it buys no level that would take the cash under what is held, and a buy spends
no more than the plan gave it. Where the card is ahead of the plan, what the plan gave it is the
price of the same levels at the card's level (the T7 farm of 2026-12-08: 221 of 1,716 buys were of
one level a free level had made a little dearer than planned, and the visit bought nothing with
the cash on hand for it); with the panel's cash unread it stays the plan's own cost. A buy ended or not begun for that says so (`note`, and
`"heldBack": true` on its `upgradeBought` line, which has what was held as `held`); what it left
is planned again at the next visit. Should a buy leave the cash under the held all the same (a cash
misread, a tap that bought more than a level), the log warns, its `upgradeBought` line has how far
under as `overspent`, and `events.jsonl` has an `upgradeOverspend` line with the stat, `held`,
`cashBefore`, `cashAfter`, `under`, the taps and the levels counted.

**Levels.** The panel shows no levels, so they come from the game's own export, `tool_export.json`
in its container under `~/Library/Containers` (or where `TOWER_TOOL_EXPORT` says). The game
rewrites it every five minutes, in a battle too, with every stat's in-run level, the workshop
levels, the cash and the card preset in use. The tool only reads it. To those levels it adds what
it has bought since, and on the panel it checks each card's price against them (below).

**Free upgrades.** They land every wave on any upgrade not yet at its highest. The export says each stat's
level and how many free levels each tab has had this battle, and the tool knows what it bought: a stat's gain
less that is what it had free, and so its rate, and levels it is expected to get free within the preset's
`freeHorizonWaves` are not bought. A battle the tool took over part-way (a start over a battle in hand, or by
`./capture` after a crash) has levels bought before it that it does not know of: there, since 2026-12-27, the
stats of a tab are counted no more free levels between them than the game counts for the tab.

**Prices.** At the x1 multiplier a card's price is one level's. It goes by the levels the stat has
gained in this battle, free or bought, not by its level: Damage at Workshop 805 costs $10 for its
first in-run level, the workshop table's first row. So a card's price says how many levels the
stat has gained, which is how a free level since the last export is seen. The prices come from
TheTowerSDK's npm package: `./capture` writes `in-run-upgrades.json` from it with
`in-run-upgrades.ts` (`pnpm upgrades` does the same by hand), which needs node and this folder's
packages (`pnpm install`). The table is written again after each `pnpm install`.

**Ten and a hundred levels a tap.** Since 2026-12-26 a buy of thirty levels or more is made at the panel's x10, and one of two
hundred or more at x100 first; what is left, and every smaller buy, at x1. The price of a tap is those levels' prices together:
the game gives no discount. A stat's level is always read at x1, before the first tap and after the last, and the panel is left at
x1. A tap at x10 or x100 is sent only on a card that the look just taken shows at that multiplier and at the price the table has
for that many levels, and only for levels the entry wants, the cash pays for with what is held kept, and the stat has left (at the
least as many again after it, so that the card can still show its price). What it bought is counted in whole taps, by the price and
the cash. When the multiplier or the price is not read as it should be the buy goes on at x1 (`stepRefused` on its `upgradeBought` line,
with the multiplier the panel stood at in its place, and a picture, `upgrade-step-refused-<time>.png`); after three such buys in a row, or at once when taps bought what they should
not have, the rest of the battle is bought for at x1, and the log says so. An `upgradeBought` line made so has `steps` (`["x100", "x10"]`)
and `levelsBySteps`; its `taps` are then fewer than its `levels`. The game's Max is not used: it spends all the cash, with what is held.
Why: at x1 the taps were 13 of the 28 minutes the farm of 2026-12-25 23:05 stood paused for 7,906 levels. On the game since the
farm of 2026-12-26 13:13: 51 buys that day were made so, and ten were refused.
A choice of the multiplier is tapped only once its row stands still. The row slides in from the right, and a label read on its way
is not where it will be when the tap lands: x100, which rests at 0.404 across, was read and tapped at 0.555 and at 0.443, and the
panel went to x10. So a choice is tapped where it was read when that is its resting place, or when three looks running have it in the
same place (a window of another shape); one that was not read, at its resting place, when the others are at theirs. This has been
tried on a painted panel whose row slides, and not yet on the game.

**The level is checked before every buy.** The plan is made from the levels the tool believes: the
export's, which can be five minutes old, with what the tool has bought since. Levels bought by hand,
or by an earlier run of the tool (`./capture` starts it again after a crash, part way through the
battle), are not in them. So before the first tap of each buy the stat's card is read, and its price
says the level the stat is at. Each entry of the preset is held to its own level (its `to`, less the
free levels expected within `freeHorizonWaves`): one the card shows at or past it is not bought
(`upgradeBought` says `levelBefore`, the card's level, `aim`, and the note), and one part of the way
there is bought only for the rest. That goes for every rung of a ladder ("Health to 1850", then "to
1950"): until 2026-12-05 only the first buy of a stat in a visit was checked, and the rungs after it
were bought in full from the level the plan had started from. A card whose price cannot be read, or
is not a price the table has near the level, is not bought at all. A battle the set-up could not
read the wave of is taken as met part way (it was taken as one at wave 1, bought for from the
workshop's levels), and so is one whose title goes down to a wave past 10.

**Each stat's info says its level.** A tap on a card's name opens the upgrade's info pop-up: its
name, what it does, "Current Level 2009" and "Max Level 6000", and for some an OTHER DETAILS box
with a row for each bonus ("Bonus from Death Wave ×1.96"). The Current Level is exact where a
price is only near it, so at the first buy of each stat in a visit the tool opens its info, takes
the level from it, and closes it (a tap outside it, above its top left: it has no X) before any tap
on the price. Later rungs of the same stat in that visit go by the count. Each read is an
`upgradeInfo` line: the `stat` (the table's name for the pop-up's `name`), the `level` and
`maxLevel`, the `wave` it was seen at, the `description`, the `details` rows as written
(`label`, `value`; a label on two lines is one, as "Damage absorbed this round (Berserker Card)"), what opened it (`why`: "before buying", or "found open"), and `counted` when
the tool had counted the stat at another level. The first of each upgrade in a run is kept as
`upgrade-info-<time>.png`. The `upgradeBought` line has `levelByInfo`, and `levelByPrice` when the
card's price said another level (or none near it). If the pop-up does not open, or its name is
not the card's, the price says the level as before; if it will not close, nothing more is tapped
for that stat. The log says "ⓘ Health at wave 250: level 2009 of 6000 (Bonus from Death Wave
x1.96)". The pop-up does not pause the game. It was once found open at the start of a tournament
battle, over the speed control: the set-up could not see the speed under it and ended the run
(2026-12-05). It is a known pop-up now: wherever the tool closes pop-ups it reads it first, and a
run started with one over the battle goes on to the set-up, which reads it, closes it and pauses.

**A visit.** When the export is rewritten with this battle's levels and its cash buys something of
the preset, the game is paused from home (so no wave goes by unread), the multiplier set to x1, and each upgrade's card found on its tab (the list is dragged
in the margin left of the cards). Taps come in bursts, and after each the card is read again: the
levels bought are how far its price has moved on. Far into a battle one more level does not move
the price as it is written (two neighbouring levels are both "$1.31M"), so the cash is read too:
what it fell by says how many levels a burst bought. At most `--upgrade-taps` (300) taps a visit (a tap at x100 is one), so
the game is not held paused for long; what is left waits for the next. Then the game's speed is
set again and the tool is back home on the battle screen. A battle caught at its start, or begun by RETRY, also
buys once at the set-up with its starting cash. `events.jsonl` has an `upgradeVisit` line for each
visit and an `upgradeBought` line for each upgrade, with the cash before and after and what it fell
by (`spent`), the card's price before and after as the screen showed it (`priceBefore`,
`priceAfter`), the taps sent, and whether the card's price or the cash gave the count (`countedBy`).
A price after a burst lower than the one before is misread (the recogniser has split "$131.03K" at
its point, and "$131" was recorded): the card is read once more, and if it is still lower the
price is not taken, and is `priceAfterRefused`.
`cost` is the table's price for the levels counted. A card that cannot be read after a burst of
taps is found again; if it still cannot, the burst is counted by the cash, the line says so
(`note`) and a picture is kept (`upgrade-unread-….png`). A card that is not found before any tap
keeps a picture too (`upgrade-card-not-found-….png`). A stat whose card has never been found this
battle, on a tab read to its end, is taken as not unlocked and not looked for again; one found
before, or missed because the tab could not be read, is looked for again at the next visit, and
given up after three misses in a row. Nothing is bought on a visit whose pause
could not be read back: with the game running, cash and levels move under the count.

**How far apart.** Each visit holds the game paused for some four seconds and a ninth for each tap (a level each until
2026-12-26; the figures here are from before), and
a farm earns nothing meanwhile: 6 to 7% of the Tier 7 farms of 2026-12-14 and 17, and 20% of the Dissonant runs of the
night of 2026-12-15. `--upgrades-replay` says how many visits a preset makes of a kept run and about how long the game
would stand for them (since 2026-12-17), so `"everyWaves"` can be chosen by it. On those two farms visits every 30 waves
in place of 12 came to 17 and 15 minutes of pauses in place of 28 and 24, with the same Max Recovery x Health by wave
3,000 and under a hundredth fewer enemy level-ups skipped; and on the Dissonant run without Defense, every 12 in
place of 5 to 10 minutes in place of 21, with all else the same. The visits made when the export is written come on
top, five minutes apart.

**When the cash buys something.** The cash is read on every look (see "The cash and the coins"),
so the tool knows at any moment whether it buys some level of the preset. When it does, and `--upgrade-every` waves (3 unless said) or more have been shown
since the last visit, the panel is visited (`upgradeVisit` with `"why": "cash"`). A preset's
`"everyWaves"` also holds those visits that many wave numbers apart, as `--upgrades-replay` counts
them;
`--upgrade-every 0` visits only when the export is written. A battle on a high tier
can be over before the game has written its export twice (the T14 pushes of 2026-12-04 lasted 3m56s
and 5m18s, and were bought for once, at wave 28, and not at all); this buys for it all the same.
The levels are the last export's (or the workshop's, for a battle seen from its start) with what
the tool has bought since, and a free level since then shows on its card's price, as above. A
battle met part way is not bought for this way until an export of its own has been read. When the
cash has not been read for ten seconds, a preset with `"everyWaves"` reads it off the battle
screen before pausing: when it buys nothing of the preset the game is never paused, and
`events.jsonl` has an `upgradeCheck` line.

**A visit, quickly.** A visit starts and ends at home, with the modal closed. The speed is read
from its own strip and checked on the frames as they come (see "How long things take"), as the
modal's X and the Tier / Wave tile are for each wave's cycle. The panel is read from its own part of the window. A tap on a
tab or the multiplier is followed by a watch for the heading to change, a burst by a watch for the
card to stand still, and a drag of the list by a watch for it to stop; the cards showing say how
far the one wanted is, and the list is moved that far at once. The cash before and after each
buy is read off the looks the buying makes anyway. The buys are made tab by tab, in the order of
the cards (the game is paused, so the cash pays for them in any order; `planOrder` on an
`upgradeBought` line says where the buy stood in the preset), unless the taps a visit may send
would not cover them all. A stat's info pop-up is read at its first buy in a battle, and again
only when its card's price says nothing of its level or says fewer levels than are counted.

**Info on a schedule.** When the tool drives the game, two info pop-ups are also read on a schedule, inside the
pauses the tool makes anyway (each visit to the panel, and a battle's set-up), as `upgradeInfo` with
`why` "survey": Health when it has not been read this battle or fifty waves have gone by since (its
OTHER DETAILS has the Death Wave bonus, which grows through a battle), and Damage once a visit (its
rows have Berserker's, and Project Funding's where it is equipped), unless a buy has just read them.
Each is about a second and
a half.

**Every upgrade's info, once.** `./capture --info-survey` pauses the battle on screen, opens every
in-run upgrade's info pop-up tab by tab, records each (`upgradeInfo`, `why` "survey", every picture
kept as `upgrade-info-<time>.png`), prints which upgrades have OTHER DETAILS and what their rows
are, and sets the speed back: 70 to 90 seconds, to run once per game version. It taps the tabs, the
list, the cards' names and outside the pop-ups; never a price.

```bash
./capture --info-survey                   # every upgrade's info pop-up, once
./capture --upgrades-plan                 # the levels the export gives, and what would be bought now
./capture --upgrades-replay out/<run>     # what the preset would have bought in a kept run
./capture --upgrades-probe                # the panel as the tool reads it, tab by tab; buys nothing
./capture --upgrades-read out/<run>/peek-<time>.png
```

## The Workshop

`./capture --workshop-survey` reads the Workshop out of a battle. It opens the Workshop from the
main menu (or starts on it), sets the multiplier to x1, and goes through the Attack, Defense and
Utility tabs from the top of each list to its end. As each upgrade's card comes into sight whole,
it taps the card's name, reads the info pop-up (Current Level, Max Level and what the upgrade
does), keeps its picture, and closes it with a tap in the blank margin left of the cards. On the
Ultimate tab it taps each weapon's drawing, left of its boxes: that opens the weapon's info (what it
does, its three stats, its Enhancements). It gives no level. Then it puts the multiplier back,
returns to the tab it began on, and goes back to the main menu if it started there. It takes about
two minutes.

It buys nothing. A Workshop tap spends wherever it lands near a figure: a card's button buys a
level, a weapon's box a stat level, "New Ultimate Weapon" a weapon, and a locked group's button
("Unlock The Wall 500.00M") the group. Every tap is put to a guard first (`WorkshopGuard.swift`). A
tap is refused unless it is one the survey makes, in the place it was read on the look it is aimed
from, and clear of every figure, Max, button that buys, Respec, the workshop presets and the bottom
bar. A refused tap is recorded with its picture, and is never moved and tried again. The first name
tapped is a card that cannot be bought: one showing Max, or one dearer than the coins held. After
each info is closed, the coins, gems and stones, and the tapped card's value and price (a weapon's
values and stones), must read as they did. Anything else stops the survey where it is. The game's
export is copied before and after, into `exports/`. A battle on screen, its modal or the box it ended
on is refused: go to the main menu or the Workshop first. (A battle left paused behind the main
menu is no matter: nothing the survey taps reaches it.)

It writes `out/workshop-<time>/workshop.json`, and its pictures, as `workshop-<tab>-NN.png` and
`workshop-info-<tab>-NN-<upgrade>.png`:

| Key | What it holds |
|---|---|
| `tabs[].upgrades[]` | Each upgrade of Attack, Defense and Utility: `name`, the SDK's `stat` key and `categoryIndex` (by `in-run-upgrades.json`), the `card` as read (`value`, `price` as written and `priceCoins`, `maxed`, `sightings`), the `info` (`title`, `level`, `maxLevel`, `description`, OTHER DETAILS as `details`, its picture as `file`) and `titleMatchesCard` |
| `tabs[].notSeen` | The tab's upgrades never read whole on the page: locked, or not read |
| `tabs[3].weapons[]` | Each weapon: `name`, its save `slot`, its three boxes as `stats` (`label`, `value`, `cost` and `costStones`, or `maxed`) and its `info` (`description`, `stats`, `enhancements`); `newWeapon.stones` is the next weapon's price |
| `topBar` | The coins, gems and stones `before` and `after`, and whether they are `unchanged` |
| `export` | The copies kept, whether the game rewrote its export meanwhile, and if so what it counts as spent before and after (`spendRises`, empty when nothing was bought) |
| `refusals`, `notes`, `aborted`, `stopped` | Taps the guard refused, what went other than planned, and why the survey ended early if it did |

Lone figures are the recogniser's weak point here. It drops a lone short word in a whole list, so the
list is read two ways and a button still short is read again by itself. It never reads a lone 0 in
the game's font, in any cut or preparation: a figure that is one glyph drawn as a ring is taken as 0
(Health Regen, Defense Absolute and the two Level Skips at level 0).

```bash
./capture --workshop-survey                       # the Workshop read through; buys nothing
./capture --workshop-read out/workshop-<time>     # each kept picture as the survey reads it, with the taps the guard allows
pnpm workshop-check out/workshop-<time>           # the survey against TheTowerSDK
```

`--workshop-read` clicks nothing. For each picture it prints the page, each card, the taps the
survey would make and the guard's verdicts. It also sweeps every point of everything that buys, for
every kind of tap, and says if any would be allowed.

### Workshop presets

Since 2026-12-17 the Workshop preset is switched when the phone or the Mac app asks
(`setWorkshopPreset`, [remote.md](remote.md)), and by `./capture --workshop-preset NAME`, which
switches it and exits. **A switch can spend coins.** The game's v29 notes say it is free, but on
2026-12-17 a tap on Dissonant (Farm in use, 132.14B coins) opened "NOT ENOUGH COINS: You need 1.09B
more coins to switch presets". Nothing was spent then, only because the coins fell short; how the
price is worked out, and whether the game asks first when there are enough, is not known. The presets are a row of buttons under
WORKSHOP and Respec, the one in use edged green and the others blue (Farm and Dissonant on the
account the tool was made on). The export names them and says which is in use
(`WorkshopPresetName`, `CurrentWorkshopPreset`), and keeps every preset's levels
(`PresetUpgradeWorkshop…Level`, five presets of the tab's width end to end). The apps offer those
with levels kept: the export names five slots whether they are unlocked or not.

It is done only with no battle in hand. From any screen out of a battle the main menu is reached
first, and a main menu that says RESUME BATTLE stops it there, nothing tapped. Then the Workshop tab
(`WorkshopPresets.swift`): the preset's button is tapped only where its name was read on the look just
taken, through the Workshop's guard (`WorkshopGuard.swift`), which keeps the presets' row a zone of its
own: no tap of the survey's reaches it, and a preset's tap reaches nothing else (not Respec, the top
bar or a figure). Nothing is tapped unless exactly one button shows the green edge, the edge must be
seen to move after the tap, and a button is tapped twice at most. The game is left on its Battle tab.
A `workshopPreset` event says each switch (`to`, `by`). One asked for with a battle to come that is not made is a
`presetNotSet` event, as with the cards, and the battle is started all the same (since 2026-12-23).

The export is written every five minutes, so for up to five minutes after a switch it has the preset
before. Until one written after the switch is read, the upgrades bought go by the levels the export
keeps for the preset switched to, and that is said once.

Not yet seen on the game: a switch that went through, and the page with another preset than Farm in
use. The one try ended on the coins' box, which the tool does not know: it tapped nothing more and
said "the Workshop could not be read", leaving the box open. The green is
measured on one picture (workshop.png of 2026-12-07: Farm's edge 0.127 to 0.131 down, (146, 227, 99)).
On 2026-12-17 the export's Dissonant preset kept no Utility levels at all (every one 0); what the
Utility tab shows on it has not been looked at.

```bash
./capture --workshop-preset Dissonant     # with no battle in hand: taps the game
```

## Perks

A battle earns a perk every so many waves, and with the Auto Pick Perks lab the game takes it
itself, with no choice shown that a screenshot could catch. What the screen always shows is the
bar at its top, "806 / 858": the wave, and the wave the next perk comes at. The tool reads it at
home once a wave, after the turn (one small read, no click), and every half second while a new
number waits to be read a second time. When its
second number moves, a perk was taken: `events.jsonl` gets a `perkBar` line, the log a line, and
the dashboard's EVENTS the same with the battle's count ("perk 7 taken"). A new number is believed
once it has been read twice, and only on the wave the modal's title shows. A battle met part way
(the tool started after wave 10) gets a `perkBar` line with `"start": true` for where its bar
stood, counts what it sees from there (`"fromStart": false`), and with `--perk-list` has its list
read at once, so the perks it took before the tool started are recorded too. The bar also says how far apart perks are, which the
Perk Wave Requirement perk changes.

Which perk it was is only in the game's list of the battle's perks: a tap on the bar opens a
"Perks" panel with one row for each perk the battle has, seven and a half rows at a time. A perk
taken more than once is still one row, with the value it has come to ("x2.18 max health",
"Orbs +2"), so the list has no count: a perk taken again shows as its value changing.
The rows stand newest first: a perk taken, or taken again, goes to the top. (A battle taken up again
after the game was started anew, on 2026-12-15, had the perks it came with in the catalog's order
instead, its trade-off last.) The panel opens where it was last left.

`--perk-list` (on unless `--no-perk-list` or `--no-stats`) reads it. After each perk, from home and with the game running, the
bar is tapped, the list filmed (see "Lists filmed") and the panel closed by its X. When the list has been read before in the battle, the top screen is
enough: what it shows new or changed is the perk just taken (`new` in the `perks` line, with `was`
for a value that changed). The first read of a battle, a read whose top screen shows nothing new,
and the read from the PERKS button when the battle ends go through every screen. A battle the tool
met part way is read in full at once. Each read is a `perks` line with `active` in the list's
order and a kept picture of each screen read. A battle never loses a perk, so since 2026-12-22 one
that an earlier read had and this one did not see makes the tool film the list once more, and if it
is still not seen it stays in `active` as it was last read and is named in `carried`. The names are matched to TheTowerSDK's catalog
(`perks.json`, written by `./capture` with `perks.ts`; `pnpm perks` does the same by hand): the
nearest name by its letters, so a misread letter does not make a new perk, with the row as it was
read kept as `raw`. "Unlock a Random Ultimate Weapon" is listed, once taken, as the weapon it gave
("Chrono Field unlocked"): the catalog has those lines too, one per weapon, from TheTowerSDK's
`listPerkUnlockTexts`, and such a row is perk 11 with the line as `unlock` and the weapon's index
as `ultimateWeapon`. Text that is no perk of the catalog is kept as read, with `"unmatched": true`.
The tool taps the bar or the button, drags the list and taps the X; never a perk, and never the
panel's Auto Pick Perks box.

**Who took a perk.** The panel's Auto Pick Perks box is read with the list (never tapped): its
tick is green. Each `perks` line has `"autoPick": true|false`, and each perk under `new` has
`"by": "auto"` or `"by": "player"` from it: with the box ticked the game takes a perk itself as
it is earned, with it clear the perk waits for the player. It is the box as it stood when the
list was read, so for a battle met part way it speaks for the perks taken before the tool was
watching only if the box was not changed meanwhile. A ticked box was read from the game's
pictures of 2026-12-03 and 2026-12-04; a clear box has not been seen yet, and is told by there
being no green in it. Without `--perk-list` the panel is not opened, and `perkBar` lines do not
say who took the perk.

**A perk that waits for the player.** With Auto Pick Perks off the game does not stop for a
perk: the bar says "New Perk" until one is picked. A wave is some eight seconds at x5 and the
modal opens for each wave's cycle, so the player can hardly get at the choice. Unless `--no-stats`, when the bar says
New Perk (`perkWaiting`), the tool pauses the game from home and taps the bar, which
opens the choice, and then waits, clicking nothing, until the bar shows its two numbers again or
five minutes are up. After a pick it reads the game's list of perks (the `perks` line, with
`"by": "player"`), sets the speed again and goes back home; the `perkChoice` line has
`picked`, the seconds `waited` and a picture of the choice (`perk-choice-<time>.png`). With
several perks waiting the choice is opened again while the bar still says so. If nobody picks,
the choice is closed by its X, the capture carries on, and the choice is opened again ten
minutes later if the bar still says New Perk. A perk is never tapped. This was written on
2026-12-04 from the bar's words alone: the choice itself had not been seen, and what closes it
is taken to be what closes the list.

The panel is a pop-up the tool knows (see Screens), so one left open is closed like any other.
`--perk-list` is on by default since 2026-12-05 (`--no-perk-list` turns it off). Until then it
had to be asked for, because it paused the game for a few seconds at every perk. It was run against the game on 2026-12-03 (a battle met part way: five
screens, 21 perks) and on 2026-12-04 (perks at waves 192, 300 and 450, each read from the top
screen right after it was taken, and the list read again at GAME STATS). If the tap opens nothing that names
a perk, the tool says so and keeps the picture. Since 2027-01-01 it taps again ten seconds later, three times in all;
after that it waits for the next perk (or for the Boss's health on WAVE INFO to ask for the list, see
[reading.md](reading.md), "When readings are incomplete") and tries once at each. A panel that will not close is left as it is, and the
list is not opened again in that battle.

```bash
./capture --perks-probe                   # open the list once, print what it shows, close it
./capture --perks-read out/<run>/peek-<time>.png    # the bar and the perks a kept picture shows
./capture --perks-read out/<run>          # the bar of each whole-window picture, and the perks they add up to
```

## Tournaments

**For the phone and the Mac app.** A tournament battle is shown by its league and its heat: Live
has the league's hexagon ("Gold League", "5+") in place of the tier's, the wave the heat next steps
up at, how many conditions it has and the last change of them, and the rank once the end box gives
it; the widgets and the run's notification write the tier as the game does ("5+"), and History
marks the battle with its league and rank (`tournament`, `league`, `rank` on each battle). From the
game's export the catalog has the account's tournaments (`catalog.tournament`: the league, the
highest, the tournament under way and whether a run has been entered in it, the last results), and
Start's Tournament card has them, with whether one is open (they open every Wednesday and Saturday
at 00:00 UTC) and how long until the next.

**On battery.** Since 2026-12-16 a tournament is not entered with the Mac on battery under 25%
(`Power.swift`): four times from 2026-12-10 to -16 text recognition stopped at about 11% or less, the last in a
tournament's Intro Sprint. One asked for at a start, or in place of the battle in hand, is refused with
the reason, and no battle is ended for it. One waiting for the battle in hand to end goes on waiting,
the farm playing on (auto-restart or not), and is tried again at each battle's end (`tournamentHeld`; the phone is told).
Plugged in, or with no charge to read, nothing is held back.

**Its presets** (since 2026-12-23). The card preset and the Workshop preset asked for with a tournament that waits for the battle in
hand are set at the main menu before it is entered (`takePresetsForTournament`). The farm after it goes back to the cards it had, and
not to its Workshop preset, as a switch can cost coins. Held back on battery, its presets wait with it.
Not yet seen on the game.

**Starting one.** Start's **Tournament** asks for one (`start` with `kind: 'tournament'`; the tool's
`--auto-start --tournament`): with the free ticket, or with none, the free extra one the game offers,
or one bought for at most the gems the phone names (`--ticket-gems N`, asked first on the phone); after the battle
in hand ends (the farm's), or in its place. From the main menu (never with a battle in hand: a
farm's battle is ended through its own end box first) the tool taps the trophy while it says OPEN,
claims the free ticket the first visit to each tournament gives ("1 TICKET", CLAIM; since 2026-12-15),
then taps the tournament screen's BATTLE. With a ticket in hand that starts the battle; or it
shows the tournament's heat first, and a second BATTLE under it uses the ticket (since 2026-12-15: on
the evening of that day the heat came at the first press, and at the next the battle came at once). With none the
game opens Buy Ticket. For the first extra ticket its button has a play sign and no price: the ticket an
advert pays for, free with the Disable Ads pack. The tool presses it whatever gems are allowed (since 2026-12-16).
The game then gives the ticket as it gives the free one ("1 TICKET", CLAIM), and BATTLE on the tournament's
screen starts the battle with it (2026-12-16 15:01: no advert, and the battle five seconds after the press). It assumes the pack, as `--gems` does: without it the press starts an advert, which the tool
does not sit through. The sign is known by its drawing, so a price that was not read is never taken for it.
For the next ones the box has a price in gems (20 for the day's second extra ticket, 2026-12-12):
the tool buys it only when the price is within the gems allowed and held, and the battle starts
at once. Otherwise it presses Cancel and goes back to the main menu with nothing spent. The price
is read on two looks, and bought only when both say the same (since 2026-12-14: one reading that
drops a digit would pass a limit ten times too low); the gems allowed are 200 at the most, whoever
asks (the stepper, the agent and the tool each refuse more). The gems before and after, the price
the league and whether a ticket's CLAIM was pressed (the first free one's, or the play sign's) are recorded (`tournamentEntry`, its `ticket` "held", "free" for the play sign's, or "bought"; `priceAgain` when the two looks differed). The screens were learned from
pictures kept with the tests (`Tests/Fixtures/main-menu-*.png`, `tournament-*.png`). A Buy Ticket box left open is cancelled by the next start (since 2026-12-16). A screen that is
none of them is not tapped: it is kept (`tournament-unknown-<time>.png`) and the entry given up.

Asked for with a battle in hand, the tournament waits for that battle's end, or ends it first
(`--start-when now`), with auto-restart on or off, and whether the tool was running already or was
started for it (since 2026-12-15). The battle asked for last is the one that comes: one asked for
after a tournament takes its place. Start offers a tournament when the tool as built says it can
enter one, which the agent asks of it with or without a capture (`--catalog-json`, since 2026-12-15).

**After it.** A tournament the tool entered from a farm ends as below, and then its
box is closed by its OK (and the tournament's own screen, if that comes, by Tap To Return To Game; any
other screen is kept as `tournament-box-<time>.png` and not tapped) and the farm started again, its tier and kind as they were. One it entered
from the main menu is followed by a farm only with auto-restart on as it ends: on the tier the menu
was on, with the cards as they are (since 2026-12-15). Any other tournament's end ends the run, the
box left for the player, unless a card was swapped in the battle: then it is closed, and the card put
back (since 2026-12-16, "A card swapped after Demon Mode").

A tournament battle has no perks. The bar at the top of the screen is its heat: drawn in flames,
it says the wave and the wave the heat next steps up at ("751 / 800"), and a tap on it opens the
TOURNAMENT HEAT modal, not a list of perks. The modal has two tabs. Heat ("- Increasing Heat -")
lists the battle conditions in force, each with its level ("Knockback Resistance, Level 50:
Knockback force applied to enemies is reduced to 50.0%"); it ramps up with the waves. Overheat
("- Activate on Wave -") lists those fixed by the league, each with the wave it starts at ("More
Bosses, Wave 1: Bosses spawn every 8 waves instead of 10").

**Telling one.** The modal's title says "Tier 5 - Wave 753" in a tournament as in a battle of Tier
5, but the Tier / Wave tile on the battle screen writes the league as a tier with a plus, "Tier 5+",
behind a trophy. So a look at the battle screen with the modal closed (the set-up makes one before
anything else, and a gem taken, the upgrade visits and the perk reads make more) says the
battle is a tournament. So does the heat modal itself, if it is ever showing. It is said once and
recorded (`tournament`). From then on, in that battle:

- the bar is followed as the heat's, by its second number: each step is a `heatBar` line. Its first
  number is not always the wave (it read "2 / 20" at wave 10, and ran nine behind the title in the
  Intro Sprint), so it is not held to the title: each row keeps it as `heatBarWave`, and says
  `tournament: true`.
- nothing is done for perks: no `perkBar`, no list read, no choice offered, and no PERKS read at
  the end.
- it ends on a TOURNAMENT STATS box, not GAME STATS: the league ("Gold League"), the wave, what
  killed the tower, "currently at rank: 6", More Stats, the coins earned (and the ad's), and OK.
  It has no RETRY. Its rank comes a moment after the box ("currently at rank: ..." first), so it is
  waited for, ten seconds at most, and looked for once more after ROUND STATS (after a tournament's
  first battle it can take longer: the second entry of 2026-12-11 still said "..." after ten
  seconds); not shown by then, `battleEnded` says `rankShown: false`. The tool keeps it (`battle-ended-<time>.png`), records it as `battleEnded` with
  `by` "TOURNAMENT STATS", `league`, `rank`, `coinsEarned` and `adCoinsEarned` as written
  ("2.98M"), and opens More Stats for ROUND STATS as at GAME STATS. No other tournament battle is
  started, with `--auto-restart` or without: it takes a ticket. Where a farm follows (**After it**,
  above) the box is closed by its OK; otherwise the run ends, and the box is left for you to close.

**Reading the heat** (`--perk-list`, which reads what the bar opens). Once, as soon as the battle is
known to be a tournament, the bar is tapped from home, as for the list of perks (the game is not
paused), both tabs read (the tab it opens on first, then the other by tapping its tab), and
the modal closed by its X, left on the tab read last: it opens where it was left, and is not
switched back. Then again at each step of the heat, the Heat tab only (Overheat does not change):
a tap on Heat first if the modal opens on Overheat. Each read is a `tournamentHeat` line and a picture of each tab
(`heat-<time>.png`, `overheat-<time>.png`), and the log says what changed ("🔥 heat at wave 800:
Knockback Resistance 50 → 55"). A row is a condition's name with its level or wave at the right,
and the line or two under it that says what it does, kept as written. The names are folded onto
TheTowerSDK's battle conditions (`battle-conditions.json`, written by `./capture` with `names.ts`;
`pnpm names` by hand), the row as it was read kept as `raw`, and a name that is none of them kept
as read with `"unmatched": true`. A list longer than the modal shows is dragged to its end and
back. Only the bar, the tabs and the X are tapped; never the modal's (i).

This was written from the runs of 2026-12-04 at 21:42 and 22:27 (Gold league), where the tool did
not yet know the modal: it tapped the bar as the perks', took the modal for a screen it did not
know, and after a minute ended the run. Read again from the pictures they kept, the Heat tab says
Knockback Resistance 50 and Tank's Ultimate 80, and the Overheat tab Skip Decay, Skip Reduction -
Multiply and More Bosses, each from wave 1. The run of 2026-12-05 at 02:07 knew both, and showed
the end box: the tool took its "Wave 771" for the battle's tile and tapped it for eight minutes,
until it was stopped. The box is known now, from the picture kept of it
(`Tests/Fixtures/tournament-stats.png`).

```bash
./capture --heat-read out/<run>/heat-<time>.png   # what a kept picture of the modal shows, as the tool reads it
./capture --heat-read out/<run>                   # each picture of a run's folder that shows it
```

## Second Wind and Demon Mode

Second Wind (a card) brings the tower back at half health, with a shield for 10 to 40 seconds,
when a hit would end it. Demon Mode (a card) is turned on by hand, by its button on the battle
screen: 300 times the damage and no damage taken for 180 to 300 seconds. Each fires once a battle,
unless its lab makes it recharge (every 300 to 2,000 waves); in a tournament both stop after a limit.

**When each fires.** The STATS tab counts both, in its Counts section, and the frame each wave's
film holds on the Utility section has Counts under it: the two rows (and, since 2026-12-26, the three above them: Death Defy,
Hits Absorbed By Energy Shield and Nuke, see "The order of the life saves") are read there by the
same rules as Utility's (glyph by glyph, or two readings of the recogniser that agree), and
written in the wave's row as `counts`. Each time a count rises is a
`secondWind` or `demonMode` line in `events.jsonl` and a line of the log ("💨 Second Wind fired at
wave 1234 (1st this battle)"): `wave` is the reading that first showed it and `since` the one
before, so it fired between them (one wave apart, since every wave's film reads them). A count the battle's
first reading already shows fired before the tool was watching (`beforeWatching`). A count read
lower than the last is held back, as Utility's are, so a misread makes no rise. The closing lines
list each battle's. This is always on when the tool drives the game: it reads nothing each wave's film does not
already take. Every wave's film reads Counts, so a rise is seen at the next wave's turn.

**Demon Mode after Second Wind** (`--demon-on-second-wind`). A rise of Second Wind makes Demon
Mode due, and so does a battle met part way whose first reading shows Second Wind fired and Demon
Mode not. So does Second Wind seen on the health bar (since 2026-12-16): from anywhere under half to
exactly half the most, in one step ("15.12B", then "21.19B / 42.38B", 2026-12-16), recorded as
`secondWindOnBar`; the film's count of it later is the same one. It is not tapped then: Second Wind
leaves the tower at half its health, and Demon Mode is
kept for when the health falls under half again. From then until the tap the bar and the button
are read on every frame at home (the game draws about sixty a second; health comes back fast, so a
dip may show for a moment only). Every
reading of the bar that changes goes to `health.csv`. The button is tapped when it is enabled and a
reading shows the health under half: one whose max is the one the battle's readings agree on, or
two running with the same max (a misread max, or one just raised). Exactly half is not under. If
the bar cannot be read at all (no `health-glyphs.json`), or is not read for three seconds, the
button is tapped as soon as it is enabled, as before: held for a health it cannot see, the battle
could be lost with Demon Mode unused. A tower at 0 is dead, and nothing is tapped (since 2026-12-16).
Outside a tournament everything else goes on from home as before: each wave's
cycle still opens the modal for its four or five seconds, when the bar is out of sight, and an
upgrade visit pauses the game, so the health cannot fall during it. `demonModeArmed` marks the
watch's start.

**At x1 meanwhile** (since 2026-12-16). From Second Wind until Demon Mode is tapped or given up the game
goes at x1.0, so that what was two seconds at x5.0 is ten; a pause of the tool's goes back to x1.0
too. Then it goes on at the speed it had. `demonModeSpeed` says when, each way. Second Wind leaves exactly
half, which is not under it: its shield runs out at x1.0, and the next fall under half is tapped for. It
is not slowed where the frame that showed Second Wind already asks for the tap (a boss, or one hit that would end the tower), where Demon Mode is spent, or again
once the phone has asked for a speed. A wait takes five times as long: the longest kept, 290 s at x5.0
(2026-12-09, Tier 7), would be some 24 minutes.

**Out of a tournament, a tower in danger is watched before Second Wind** (since 2026-12-24). The
wave's cycle hides the bar and the button for five to eight seconds of a wave of nine (Tier 12 at
x6, `out/2026-12-24T20-29-30`: no reading of the bar came within five seconds of a film's start in
the whole battle). So while Second Wind and Demon Mode are both still to come and the tower is in
danger, the modal stays closed and the wave is let by with no row, as under the guard below
(`demonModeDanger` marks the start). In danger is a tower at its most health or under within a
minute of holding more (its overheal just lost), or one under half; the hold lasts ten seconds past
the last such reading, so overheal that comes back ends it. A tower that stays without overheal for
longer is not held for: every battle begins so. Meanwhile a reading of exactly half the most is
taken for Second Wind from anywhere, not only from under half (one hit can end a tower that holds
more), and Demon Mode then follows as above; a film's count that does not bear it out takes it back.
After eight waves let by running one is filmed all the same. Nothing is tapped any sooner for it.
Not verified in a battle: the rule is from the readings of one, and a tower hit from more than its
most straight to nothing gives no warning to hold for.

**In a tournament the watch begins before Second Wind** (since 2026-12-16). The game lets nobody turn
Demon Mode on during the Intro Sprint, and in the five tournaments kept with a Second Wind, it fired
within about a wave of the sprint's end. On 2026-12-15 it fired behind the modal while wave 980 was
filmed, and the battle was over before the modal closed; 2026-12-08 went the same way at wave 702. So
once the tower has no more than its most health, having had more (its overheal is gone), the modal
stays closed: no film, no WAVE INFO and no heat read, until Demon Mode is tapped (`demonModeGuard`
marks the start). Upgrade visits go on, for they pause the game. The button is tapped when it is
enabled and the health under half, Second Wind seen or not: its count is read by films only, and it
fires by itself whichever comes first. Overheal that comes back does not end the guard. The waves let
by have no row: from wave 850 to 981 on 2026-12-15 it would have been 13. A battle joined part way, its overheal never
seen, is guarded from its first reading under half. With no button on the screen for half a minute in
all, the guard is given up.

**A boss that would end the tower** (since 2026-12-16). With a boss alive (the Boss Stats bar shows), the
button is tapped as soon as one hit of it is as much as the tower holds, overheal and all, in any kind
of battle and whether Second Wind has fired or not (but see the end of this paragraph). The hit is worked out: WAVE INFO gives a boss the
attack of a Basic, before the tower's defenses, and that less the Defense % on its upgrade card is
what the bar loses (with 69.10%, 0.31 to 0.32 of the attack on four runs of Tier 14 and of tournaments);
5% is added, as an enemy's second hit is 4% more. Before Second Wind two things are asked besides: that the Defense % has been
read, and that the tower held more than the hit of an earlier boss. In the Tier 7 battles of 2026-12-15,
with a most of 2 at wave 10, every boss would have ended the tower from the first, and none came near
it for 1,500 waves. On the runs kept the rule comes at Tier 14's bosses of waves 45 to 81, mostly the one
that took Second Wind, and never in a tournament, where a boss's hit was about a tenth of the most.
Since 2026-12-24, before Second Wind and out of a tournament, it is tapped for a boss only where bosses
come every 9 waves or closer (Tier 14, and since 2026-12-26 Tier 15 and up): on a tier with a boss every 10, Second Wind takes
that hit and Demon Mode follows it. On Tier 12 that day it was tapped at wave 590, Second Wind fired at 710
with nothing after it, and the tower died that wave; the run with Second Wind at 702 and Demon Mode at 703
reached 747. One run each way.

**With an Energy Shield charge ready** (since 2026-12-26, `EnergyShield.swift`). The Energy Shield card takes one hit
whole, whatever its size, and comes before Second Wind, Demon Mode and Nuke. So out of a tournament, while its charge is
ready, neither Demon Mode nor Nuke is tapped only because one hit, or a boss's, would end the tower. The first frame
that does not show the charge ready taps as before. A health under half, the wave before a boss and a bar that cannot be
read tap whatever the shield shows. The charge is read off the battle screen ([reading.md](reading.md), "The Energy
Shield"); one that is hidden or not made out counts as not ready. Of the 16 taps for one hit whose picture was kept, two had a
charge in hand, both on Tier 15 on 2026-12-24: Demon Mode at wave 33 and Nuke at wave 43. A hold is a `shieldHold` line, once for each charge,
and `demonModeTap` and `nukeTap` say what the bar showed (`shield`: ready, recharging or none). The apps' Events say each of the
three, a tap with why it was made ("Demon Mode tapped: boss due at wave 32"), without the figures behind it. One charge takes one hit: where a
second lands before the next frame, the tower is gone with the button unused. How often that is has not been seen: the rule was tried on
kept pictures and made-up battles, and in no live one.

**Nuke** (since 2026-12-24, `NukeWatch.swift`). With the Nuke card in the card preset its button is the first of
the row over the stat panels, a yellow frame, and Missile Barrage's and Demon Mode's stand one place to the
right. Demon Mode comes first, by the rules above. Nuke is tapped after it: once Second Wind has fired, Demon
Mode is spent (or is not in the card preset) and is over, and then the tower is under half its health or one hit
of the wave's enemies is as much as it holds, overheal and all (on Tier 15 the tower stood at seven times its most
and was gone at the next look). Demon Mode is over when its button, whose horns stand in a ring while it runs, has
been gone a second and a half; where the tool did not make Demon Mode's tap, and so does not know where to look
for the button, it waits by the clock instead: twice what Demon Mode lasts at the card's level (180 to 300 of the game's seconds;
the level is the export's), or at level 7 where the level is not known. A picture is kept before and after the
tap (`nuke-<time>.png`, `nuke-after-<time>.png`) and `nukeTap` says what the button showed after; two taps at the
most. Only the yellow frame is tapped: the button was looked at through two Tier 15 battles
(out/2026-12-24T18-42-05 and 19-24-30) in which nothing pressed it, and a third in which it was
tapped (out/2026-12-24T19-42-47: at wave 43, as Demon Mode ended, with 105.49B held against a hit of 117B; the
battle ended at wave 46, 24 seconds later). Once Nuke is spent its button is gone and Missile Barrage's stands
first. What it shows during an Intro Sprint, or with the Recharge Nuke lab, has not been seen.

**Missile Barrage** (since 2026-12-26, `MissileBarrage.swift`, with `--barrage-on-boss`; off unless asked for). Missile
Barrage is a lab's ability, not a card: once a battle, by hand, it launches 20 missiles at the same time (25 to 50 with the
Missile Barrage Quantity lab, and again after 1,500 to 200 waves with Recharge Missile Barrage). Its button is the pale
green frame with three missiles in it, second of the row with Nuke in the card preset and first without. It is tapped at
the first boss that threatens: a boss alive (the Boss Stats bar shows) whose one hit, worked out as above, is as much as
the tower holds, once the Defense % has been read and an earlier boss was outlasted. It is no life save, so it waits for
none of them and is not held for the Energy Shield; in a tournament the rule is the same. Where the game's export says the
lab is not researched it is off, and said once (`barrageOff`). A picture is kept before and after the tap
(`barrage-<time>.png`, `barrage-after-<time>.png`) and `barrageTap` says why it was tapped and what the button showed
after; two taps at the most. Only that frame is tapped. Not seen in a battle: nothing had pressed the button in any run
kept, so what it shows once pressed, during an Intro Sprint or with the recharge lab is not known, nor what 20 missiles do
to a Tier 15 boss. Nor whether its going moves Demon Mode's button a place to the left while Demon Mode runs: Nuke's watch
looks for Demon Mode's horns where its button was tapped, and would then take it for over (noted 2026-12-27; the first
battle with `--barrage-on-boss`, Demon Mode and Nuke together is the one to look at). That is in rows each wave's film already reads: Damage / Smart Missiles and Enemies Destroyed By /
Smart Missiles, in the sweeps either side of the tap. `--find-demon` says where the button is in a kept picture.

**The order of the life saves** (since 2026-12-26, `LifeSaves.swift`). The game answers a hit that would end the tower
with the first of these that can: Death Defy (a chance), the Energy Shield (which takes any hit, not only a fatal one),
Second Wind, and then Demon Mode and Nuke, those two only with the Vault's Smart Demon Mode Automation and Smart Nuke
Automation. The Vault's Life Saving Ordering puts them in another order, and its Energy Shield Restriction keeps a charge
for a hit that would be fatal. The game's export says all of it (`LifeSavingOrder`, `EnergyShieldRestrictionToggle`, the
Vault's levels), named by `life-saves.json` (written by `./capture` from TheTowerSDK, with `names.ts`), and each export
that is recent enough to say the cards in use is read for it: a `lifeSaves` line when it is first known and when it has
changed. With a Smart automation owned the game presses that button itself at the killing blow, so the tool leaves it
alone: no tap, no watch, no game slowed and no wave let by for Demon Mode, and no tap of Nuke. Second Wind is still
counted, and Nuke by hand still follows a Demon Mode the game turned on. The plain automations press as soon as the button
is charged, and the watch then finds it spent. The order moves no tap: with a shield charge ready some save takes the hit
wherever the shield stands. The other three saves' counts are read with Second Wind's each wave (Death Defy, Hits Absorbed
By Energy Shield, Nuke), and each rise is a `deathDefy`, `energyShieldHit` or `nuke` line. Not seen on an account: the
player's export of 2026-12-26 has the default order, the restriction off and nothing bought in the Vault, so the tool
does today what it did before, and how a bought upgrade is written is taken from TheTowerSDK's reader.

**Where any hit would end the tower** (since 2026-12-16). Outside a tournament, and on every tier but 14 (whose
next boss is waited for), the button is tapped as soon as Second Wind is seen if one hit, worked out the same
way, is as much as the tower holds. In those battles the most was 10 at the end and an attack 1.73B or more: the bar went from
full to 0 and never showed under half. Where the Defense % has not been read the whole attack is taken.

**The button's changes** while it is watched, between enabled, disabled and not found, are
`demonModeButton` lines, forty a battle at the most (since 2026-12-16). A Second Wind that only the
first film after the tap counts does not make Demon Mode due again.

**At the wave before a boss.** On Tier 14 and up, whose bosses come every 9 waves or closer (WAVE
INFO shows Boss 100% at waves 9, 18, 27 ... on Tier 14), the button is also tapped, enabled, once the wave
before the next boss begins; whichever of the two comes first. A T14 boss lands one hit and dies
to Thorns, and that hit takes the whole overheal buffer at once, so the health never shows under
half before the tower dies: in the nine T14 battles of 2026-12-06 to 11 Demon Mode never fired,
and on 2026-12-11 it was tapped at "health 0% (0 / 7.26B)". At level 1 Demon Mode lasts 180 s,
about five T14 waves, so tapped a wave ahead the boss's hit falls inside it. The next boss is the
first wave after the one Second Wind was seen at that the boss waves fall on, counted from the
last three boss waves the panel showed, which must be whole steps of the tier's spacing apart (one misread Chance
does not set it; a boss wave Wave Skip jumped or the panel missed is stepped over: the Rush run of
2026-12-11 saw bosses at 54, 72 and 81). The tap's `reason` is "boss due at wave N".
The spacing is the tier's, from TheTowerSDK (`bossSpacing` in `battle-conditions.json`): 9 on Tier 14, 8 on 15,
7 on 16, 6 on 17, 5 from 18 (since 2026-12-26). It is not worked out from the waves seen, as bosses at 10, 20 and 30 are
steps of 5 too. Where the tier or the list is not known it is taken to be 9. On Tier 15, unlike Tier 14, one hit that would
end the tower still taps with a boss ahead, as the Basics end it there too.
Tournaments, and tiers whose bosses come every 10 waves, keep the health rule alone: a T7 farm
dies to Ranged and Basic, where the tap at 48% fired Demon Mode (2026-12-09).

The button is the square right of the Nuke's, with a demon's horns in it, and it is found by its
frame's colour: a light pink in a magenta glow when it is enabled, a dull mauve when it is
disabled. It is disabled when Demon Mode is spent or recharging, and in a tournament through its
Intro Sprint (the run of 2026-12-04 21:42 showed it so from wave 10 to 740, and enabled at 751). A
disabled button is waited for (`demonModeWaiting`, once). A picture is kept before and after each
tap (`demon-<time>.png`, `demon-after-<time>.png`), and `demonModeTap` says why it was tapped
(`reason`, "health 43% (2.10B / 4.88B)"), the `health` read and how long it waited
(`waitedSeconds`); if the button still shows enabled it is tapped once more, and the `demonMode`
line that follows, with `byTool`, confirms it. With no button for three seconds while the battle
is in sight (the card is not in the preset, or Demon Mode was tapped by hand), that Second Wind is
given up. When neither the bar nor the button shows for two seconds (the battle has ended, a
pop-up), the run's own looks have the screen.

The card preset in use decides whether it can work at all: the game's export says which cards are
in use (`CardActive`), and `cards.json` (written by `./capture` from TheTowerSDK, with `names.ts`)
which of them are Second Wind and Demon Mode. When a recent export (six minutes or less) says the
card preset lacks either, it is off for the battle, and said once (`demonModeOff`). When it is not
known, the screen decides: Second Wind cannot fire without its card, and without Demon Mode's there
is no button. The export there is as a battle starts was written before it, and the cards change
between battles: since 2026-12-25 it is gone by only for a battle started by RETRY (the cards are
the last battle's) and for one met part way whose export is its own (a round under way, at no later
a wave). For a battle started from the main menu the cards are not known until the game next writes
its export, five minutes at the most, and the watch is on meanwhile. The cards a preset swaps after
Demon Mode are noted by the same rule.

What the button looks like while Demon Mode runs has not been seen: anything that is neither of the
two frames is not tapped.

```bash
./capture --find-demon out/<run>/peek-<time>.png   # where the button is in a kept picture, and whether it is enabled
```

## A card swapped after Demon Mode

Since 2026-12-16 (`CardSwap.swift`). An upgrade preset may ask for one card to be changed for another
in the battles it is used in, once Demon Mode has fired:

```json
"Tournament": { "afterDemonMode": { "out": "Cash", "in": "Land Mine Stun", "waves": 5 }, "buy": [] }
```

Without the key nothing is done, and it goes by the upgrade preset in use, so there is no option and no
button for it (and nothing under `--no-upgrades`). It is for the end of a tournament: Cash multiplies the cash earned (by 2.4 at level 7),
which is worth a slot only while there is something to buy, and Land Mine Stun may hold the last waves
off longer (a mine has a 40% chance to stun any enemy but a boss for 3.8 s at level 7). That it does is
the community's advice: it has not been measured here.

**When.** Demon Mode's count in STATS has to rise, by the tool's tap or the player's, and nothing is
begun while the tap is still waited for or the game is at x1 for it. Then the upgrade preset buys what
the cash covers; `waves` waves after the tap (5 when it is not said) it buys once more, and the swap is
made at the first moment no boss is alive. The wait is because nothing can hurt the tower meanwhile and
Cash still earns: in the four battles kept, Demon Mode at level 2 lasted seven to eight waves. A boss that
lives on past that only puts it off. Its turn comes as a wave begins, before the wave is filmed (since 2026-12-17): at
x5.0 the films leave no second over for it, and on 2026-12-16 one due at wave 1,006 was first tried at 1,011. Everything is done with the game paused (18 s and 14 s, the two made
by hand on 2026-12-16), so it takes nothing from Demon Mode.

**Whether a boss is alive.** The game changes no card while a boss or a fleet enemy is, and its Cards
screen does not say so. WAVE INFO says only which wave a boss belongs to, and late in a battle one lives
on into the waves after. The battle screen's Boss Stats bar, under the perk bar (or the heat's), is there
while one is alive. It is found by the two bright lines of its frame, not by its words, which may be the
boss's health ("162.12K / 352.44K"): on the 855 battle screens kept, each line is whole where the bar is
and covers half at the most where it is not, and 49 of them were past the boss's own wave. A fleet enemy
has no bar that is known: the game then refuses the tap, and nothing has changed.

**The swap.** The menu, its Cards icon, and the INVENTORY list, worked as for a Dissonant run: with the
expected card preset's button green, both cards are found and must be one in and the other out before
either is tapped, and each is tapped once. "Tap To Return To Game" leads back. The locked cards (the ten
with a padlock, Demon Mode and Second Wind among them) are refused when the presets are read. If the first
card does not come out, nothing has changed, and it is tried at a later wave, three times in all. If the
second does not go in, the first is put back. If the screen is lost with the slot empty, it is opened again
and the slot filled. `cardSwap` says how each try ended, and `cardSwapOff`, once, why none is made: the cards
in use rule it out, Demon Mode was not seen to fire, or no moment came.

**Put back.** The game keeps a card changed in a battle in the card preset, for every battle after. So the
swap is written to `~/Library/Application Support/towercollect/cards-swapped.json` before its first tap, and
undone when the battle has ended (`cardSwapUndone`). A tournament's box, otherwise left for you, is then
closed by its OK for it, once its rank and ROUND STATS are read, and the ranking the OK may lead to is left by
its own way back (since 2026-12-17). A farm with auto-restart goes on from the
main menu and not by RETRY. After a run that was stopped in the battle it is put back before the next
battle the tool starts: one started by hand before that has the swapped cards. Cards you have changed
yourself since are left as they are.

```bash
./capture --card-swap "Cash,Land Mine Stun"   # the swap made once in the battle showing, and no more
./capture --card-swap "Land Mine Stun,Cash"   # and undone
./capture --cards-probe boss                  # a battle's Cards screen kept as pictures, no card tapped
```

The swap and its undoing were made on the game by `--card-swap` on 2026-12-16 (Tier 7, the Tournament
preset). In the tournament of 15:09 that day it was made after Demon Mode (tapped at wave 920, swapped at 927, the
battle lost at 936), and not put back: OK led to the ranking, and the tool stopped there. In the tournaments of 2026-12-18,
12-22 and 12-25 it was made (16 to 21 s paused) and the card put back by itself after each (`cardSwapUndone`).

## A card swapped from a wave on

Since 2026-12-26. The same swap for a farm, whose cards have no Demon Mode to wait for:

```json
"Farm": { "lateSwap": { "out": "Cash", "in": "Land Mine Stun", "wave": 3000 }, "buy": [] }
```

From that wave on the upgrade preset buys once what the cash covers, and the swap is made at the first moment no boss is
alive. All else is as above: the locked cards refused, three tries, the swap written down, and the card put back when the
battle has ended, so that a farm with auto-restart goes on from the main menu and not by RETRY. `cardSwap` has `fromWave` in
place of `demonModeWave`. A battle that ends before the wave says so (`cardSwapOff`). A preset has one of the two keys, never both.

It is for the waves in which the cash buys nothing that counts: the farm of 2026-12-26 06:16 had $19 billion unspent at wave
3,871, and waves past 3,000 paid 26 to 31 billion coins an hour where the whole battle paid 17. It goes by a wave and not by the
list being bought, for a list that ends by taking everything to its maximum never is. What is taken out earns no more
cash, so such an ending is bought more slowly after it.

**Not known: whether it gets a farm further.** Seven of the last eight Tier 7 farms to 2026-12-26 ended by a Vampire, and
Land Mine Stun is the community's advice against them for a tower with no Wall. Those farms ended anywhere from wave 4,495 to
4,935 without it, so a few farms with it and a few without show only a large gain. It has not been made on the game.

## A battle lost behind the modal

When the tower dies with the modal open, the GAME STATS box comes up *under* the modal: the
background goes a little darker and the modal goes on showing the last wave. Since 2026-12-05 the
tool is at home on the battle screen with the modal closed, and opens it for the few seconds of a
wave's film: the box a battle ends on is seen where it comes up, and nothing looks behind the modal
any more ([changelog.md](changelog.md), 2026-12-05, has how it did). A folder of before then may
have an `ended-under-modal-<time>.png`.
