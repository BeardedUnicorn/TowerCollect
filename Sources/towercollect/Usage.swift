// The option list: what `--help` prints. Every option `parseOptions` takes is here (a test holds
// the two together), so there is one list to keep.

let usageText = #"""
  ./capture                                       everything, the usual run
  ./capture --save-all
  ./capture --no-stats --every-wave --reader auto

Options:
  --plain                The run as the scrolling log, one coloured line a wave. It is what a
                         run in a terminal is (the terminal dashboard is no more: the Mac app
                         shows the views); the agent gives it, and it does no harm by hand.
  --help                 Print this list and exit.
  --version              Print which version the tool was built from, and its commit, and exit.
  --no-motion            The Mac app's dashboard is told to draw without what lights up for a
                         moment. (NO_COLOR and TOWER_REDUCE_MOTION=1 do the same.)
  --replay <dir>         A finished run's folder, read back. Captures nothing and writes nothing.
                         In a terminal it prints the run as the log would have. With --remote
                         (a running agent) it is played to the Mac app's dashboard in about ten
                         seconds instead (space pauses, e jumps to the end).
  --remote [socket]      Tell the run to the Mac agent (remote/agent) and take commands from it,
                         for the phone's companion app: the agent listens on a Unix socket
                         (~/Library/Application Support/towercollect/remote.sock unless named).
                         Goes with a capture, --replay and --browse. With no terminal (or
                         --plain) the run has no dashboard and is told to the agent alone.
                         This tool itself makes no network requests: the agent does.
  --no-remote            Do not tell the run to the Mac agent, though its socket is there (a run
                         by hand in a terminal links to a running agent by itself).
  --card-preset NAME     Switch the game's card preset from any screen out of a battle (a tab,
                         a page, a box over either, or the box a battle ended on: each is left
                         by its own way back), print how it went as one line of JSON, and
                         exit, the game left on its Battle tab. Refused with a battle in
                         progress. The agent runs it for the phone when no capture is attached.
  --workshop-preset NAME Switch the game's Workshop preset the same way, with no battle in hand
                         (refused when the main menu says RESUME BATTLE), print how it went as
                         one line of JSON, and exit. The agent runs it for the phone when no
                         capture is attached.
  --dissonant-cards <tab>  From any screen out of a battle: set the cards a Dissonant run without
                         that tab is played with (attack, defense, utility or weapons; the
                         "cards" of its preset in upgrade-presets.json), and exit. No battle is
                         started. The card preset they are in is left in use.
  --cards-set <preset>   From any screen out of a battle: put the cards an upgrade preset names
                         (its "cards" in upgrade-presets.json) into the game's card preset it
                         names, go back to the card preset that was in use, and exit. No battle
                         is started.
  --perks-set <preset>   From any screen out of a battle: ban the perks an upgrade preset names and put
                         the Auto Pick ranking in its order (its "perks" in upgrade-presets.json),
                         and exit. No battle is started.
  --cards-probe [boss|clear]
                         With a battle showing: pause it, open the Cards screen from the game's
                         menu, keep a picture and the words of each screen on the way, close it,
                         and set the game going again. With boss, wait first for a boss to be
                         alive; with clear, for none to be (five minutes at the most). Never taps
                         a card. Not beside a capture that is working the game.
  --card-swap "<out>,<in>"
                         With a battle showing: wait for no boss to be alive (five minutes at the
                         most), pause, take the first card out of the preset in use and put the
                         second in, and set the game going again. For trying the swap a preset's
                         "afterDemonMode" or "lateSwap" makes; it is undone by the two the other way
                         round. Not beside a capture that is working the game.
  --history-json [dir]   Print every run under out/ (or <dir>) as one line of JSON, the
                         oldest first, and exit. The agent reads the run history this way.
  --catalog-json         Print what the game's latest export says of the card presets (the
                         names, the one in use) and the account's tournaments, as one line
                         of JSON, and exit. The agent reads them this way before any battle.
  --summary-json <dir>   Write summary.json in a run's folder (or in each run's under a folder
                         of runs, such as out): each battle in the figures a coach decides by.
                         A capture writes its own as it goes (Summary.swift).
  --browse [dir]         The runs there are, with no capture, shown to the Mac agent (--remote):
                         it opens on the newest (or the one named), and the Mac app's keys go
                         to the others. The agent runs it when the app is open and nothing is
                         being captured. Nothing is written in the runs' folders.
  --every-wave           Record one reading for every wave. Looks at the game every 2 seconds
                         (change with --interval) and writes a row the first time each wave
                         reads completely. A wave the Wave Skip card skips is never shown by
                         the game, so it cannot be recorded.
  --collect auto|full|lean  How much of a battle a driven run films. auto (the default):
                         every wave of a tier and game build not yet recorded in full
                         --coverage times, lean after. full: every wave. lean: what the run
                         decides by, and the whole list every --sample-every waves.
  --sample-every N       A lean battle's whole film every N waves (default 50; 2 or more).
  --coverage N           How many battles of a kind recorded in full --collect auto wants
                         before it goes lean (default 3).
  --interval <seconds>   Time between captures (default 0.5; under --no-stats 45, or 2 with
                         --every-wave).
  --out <dir>            Where to write (default out/<start time> beside Package.swift).
  --app <name>           Window owner to capture (default "The Tower").
  --keep-every <n>       Also keep every nth screenshot as an audit sample (default 20, 0 = off).
  --keep-stats-every <n> Also keep every nth wave's STATS screenshot, cut down to the list, and one
                         whose rows beside the counts were not all read (200 a run at most): the
                         pictures a reading that passed can be held against (default 50, 0 = off).
  --keep-all             Keep the screenshot of every reading written, whole and as captured.
  --save-all             The same, with each screenshot cut down to the Wave Info panel so it
                         takes about half the space (roughly 0.7 MB a reading). With
                         --every-wave that is one screenshot for every wave, and --reread can
                         read any of them again later.
  --hours <n>            Stop after this many hours (default: run until Ctrl-C).
  --once                 One capture of the Wave Info panel, then exit. Clicks nothing.
  --ocr-file <image>     Read one existing image, print what was parsed, and exit. No capture.
  --reread <dir>         Read every .png in a folder of earlier captures again and write
                         reread.csv and reread.jsonl beside them. No capture.
  --reader vote|match|auto
                         How the panel is read. "vote" asks the system text recogniser several
                         ways and votes. "match" compares each glyph with stored pictures of the
                         game's own characters (glyph-templates.json); it is much faster in a
                         compiled build but only fits the window size the pictures were cut at.
                         "auto" (the default) matches first and falls back to the vote for any
                         screenshot the matcher cannot read completely.
  --no-learning          Under --reader auto the matcher keeps any drawing it was unsure of once the
                         vote has given it the same character at two sightings, and writes
                         it to glyph-templates.learned.json for later runs. This turns that off.
  --build-templates <dir>  Build glyph-templates.json from a folder of screenshots and the
                         reread.jsonl (or readings.jsonl) that says what each one shows.
  --build-stats-templates <dir>
                         Rebuild only the STATS set of glyph-templates.json, from a folder of
                         STATS screenshots and its stats.csv. The Wave Info sets are kept.
  --gather-templates <dir>
                         Add to glyph-templates.json every drawing the run folders under <dir>
                         show that it cannot already read, and the drawings of the learned
                         file. Nothing the file has is taken out.
  --no-cross-checks      Do not require cells the panel repeats to agree with each other. Use on
                         a tier or account where an enemy-specific lab or battle condition makes
                         them differ, or every reading will be marked incomplete.
  --no-sequence-checks   Do not require the wave and the two skip counters to follow on from the
                         reading before. Use where a counter can fall (the Skip Decay battle
                         condition).

Unless --no-stats or a one-off mode (--once, --replay, a probe, a -read or -survey) is given, the
tool drives the game. Launched before a battle it waits for it and pauses it the moment it
appears, so wave 1 is recorded; launched during one, it pauses it within about two seconds. It
sets the battle up (WAVE INFO, the STATS list, the upgrade panel), sets the game speed, closes
the modal and stays on the battle screen: the health bar read on every frame, the cash and
coins, gems taken as they show, Demon Mode's button when it is due. At each new wave it opens
the modal by the Tier / Wave tile, films the whole STATS list with the game running,
screenshots WAVE INFO and closes it again, and a row is written for every wave. Its clicks go
to the game in the background: the mouse is left alone and the game window can sit behind
other windows (not minimised). Stop it with q or Ctrl-C, or by holding Escape for a second in
any app. docs/driving.md has the whole of it.
  --observe              Drive nothing: the run goes through every step and sends the game no
                         tap. Each one it would make is written to taps.jsonl as not sent. The
                         game does not answer a tap it did not get, so this shows what the tool
                         would do first on each screen it meets, not a battle played. Its
                         set-up cannot open the Wave Info panel and ends the run: to watch a
                         battle from its screen, add --no-setup. With an agent running it is
                         told to it as a capture is: add --no-remote to keep it to itself.
  --no-stats             Do not drive the game: click nothing, and read the Wave Info panel as you
                         leave it open (add --every-wave for a row every wave). Options that work
                         the game (--speed, --gems, --upgrades, --auto-start and the like) are
                         refused with it.
  --no-perk-list         Do not read the game's list of perks after each perk.
  --no-upgrades          Do not buy in-run upgrades.
  --no-gems              Do not take the ad gem or floating gems.
  --no-demon             Do not tap Demon Mode after Second Wind.
  --no-health-trace      Write the tower's health bar once a wave, not at every change.
  --foreground-clicks    Click with the real mouse instead, for a system where
                         background clicks do not work. The game window must then be in front
                         and uncovered. Stop by holding Escape for a second; moving the mouse
                         makes the script hold off until it has been still for three seconds.
  --click-probe          Check that background clicks work here: opens the modal, changes tab,
                         drags the STATS list and closes the modal, and reports each.
  --scroll-probe         Check whether the game takes the scroll wheel: with the modal open on
                         STATS, turns it over the list and back, and says how far the list went.
  --speed <n>            The game speed set after a battle's set-up (default 5.0). When waves keep
                         ending before their STATS film and WAVE INFO are done, the tool lowers
                         it a step by itself, never under x1. At x5.0 it goes to the game's top
                         (x6.0 and the last click after it: x6.1 on 2026-12-27) once the
                         battle has the Increase Max Game Speed perk; from then on a wave
                         there is no time for goes by unread, and the speed is kept.
  --no-setup             Skip the set-up at the start (the pause, the first reads of WAVE INFO,
                         STATS and the upgrade panel, the speed) and go straight to the battle screen.
  --stats-probe          Print what the driver can find on the screen as it is. Clicks nothing.
  --auto-start           If the game is at its main menu, click BATTLE to start one.
  --tier <n>             With --auto-start: on the main menu, pick Tier <n> with the Difficulty
                         panel's arrows before clicking BATTLE. A tier that will not come up
                         ends the run with no battle started.
  --dissonant [tab]      With --auto-start: start Dissonant runs (the main menu's Dissonant Run
                         button, then the BATTLE of its box). With a tab (attack, defense,
                         utility or weapons) that tab is the one disabled; without, the game's
                         own last choice stands. Each battle after is started the same way, by
                         HOME and the main menu, not RETRY. The cards are set first, when the
                         upgrade preset for that tab says which ("cards"), and the battle after
                         that is not Dissonant goes back to the card preset before.
  --end-at-wave <n>      With --dissonant: that run is ended once it reaches wave <n>, as End battle
                         ends one. What comes after it is as if the tower had fallen: the battle
                         asked for after it, or with --auto-restart usual battles, or else the
                         capture stops at the main menu. Its boost stops growing at wave 5000.
  --tournament           With --auto-start: the battle started is a tournament's, entered from
                         the main menu's trophy with a ticket in hand, or the free extra
                         one the game offers by a play button. Not with --tier or
                         --dissonant. A tournament battle that ends is never started again.
  --ticket-gems N        With --tournament and no free ticket left: one may be bought for at most
                         N gems (0, the default: none is bought, and nothing is spent).
  --start-when next|now  With --auto-start and a battle already in hand: "next" (the default)
                         records it and starts the battle asked for when it ends; "now" ends
                         it first. A tournament battle in hand is never ended.
  --keep-speed           Keep the game at the speed it is found at, not at --speed's. Once
                         the battle has the Increase Max Game Speed perk it goes to the top all
                         the same, unless the phone has asked for a speed since.
  --auto-restart         When a battle ends, click RETRY on its GAME STATS box,
                         set the new battle up, and carry on recording in the same folder. The
                         run goes on until it is stopped, or for --hours.
  --gems                 On by default (--no-gems: off). When an ad gem is due (ten minutes after
                         the last claim), click the CLAIM button on the battle screen if it is
                         there; the floating gem is tapped as it shows. Each look is written to
                         events.jsonl and its screenshot kept as peek-<time>.png.
  --find-gem <path>      Say where the floating gem is in a picture, or each picture of a folder.
  --demon-on-second-wind On by default (--no-demon: off). When Second Wind fires (its count in
                         STATS rises, read with Utility each wave), watch Demon Mode's button
                         from the battle screen and tap it once it is enabled and the health is
                         under half, or (Tier 14 and up, whose bosses come every 9 waves or
                         closer, outside a tournament) at the wave before the next boss. A hit
                         that a ready Energy Shield would take does not count. Off for a battle whose card preset has no Second Wind or no
                         Demon Mode, by the game's export. With the Nuke card in use, its button is
                         tapped after Demon Mode is over, with the tower under half its health or a
                         boss alive that would end it.
  --barrage-on-boss      Tap Missile Barrage's button (a lab's ability, once a battle) at the
                         first boss alive whose hit would end the tower, once the Defense % has
                         been read and an earlier boss was outlasted. Off unless asked for: it
                         has not been seen in a battle yet. Off where the game's export says the
                         lab is not researched.
  --find-demon <path>    Say where Demon Mode's button is in a picture, or each picture of a
                         folder, and whether it is enabled; and Nuke's and Missile Barrage's
                         where they show ready.
  --upgrades <preset|auto>
                         On by default as auto (--no-upgrades: off). Buy in-run upgrades by a
                         preset of upgrade-presets.json ("auto": the one named like the card
                         preset in use, or that lists it
                         under "cardPresets"; a preset named here must be in the file). A
                         Dissonant run is bought for by the preset that says "dissonant" and the
                         tab it goes without, whatever is named here. Each stat's level
                         comes from the export the game rewrites every five minutes; when it is
                         rewritten and its cash buys something of the preset, the modal is
                         closed, the game paused, and the levels bought: many of one stat at
                         the x100 and x10 multipliers, the rest at x1.
                         Once at the set-up too, with the starting cash. And between exports:
                         the cash at the top left is read on every look, and when it buys some
                         level of the preset a visit is made (at most every --upgrade-every waves).
  --upgrade-every <n>    Visits by the cash at least n waves shown apart (default 3; and a
                         preset's "everyWaves" wave numbers apart; 0: only when the export is written).
  --upgrade-presets <path>  Another presets file than upgrade-presets.json.
  --upgrade-taps <n>     The taps one visit to the upgrade panel may make (default 300); at x10
                         and x100 a tap is that many levels.
  --upgrades-plan [preset]  Print the levels the game's export gives, its age, every card
                         preset with the upgrade preset it is bought by, and what the preset
                         ("auto" when none is named) would buy now. Clicks nothing.
  --upgrades-replay <run folder> [preset]  Play a kept run again (out/<run>: the cash and free
                         upgrades its exports say it had) and print what the preset ("auto":
                         the run's card preset's) would have bought by each wave, beside what
                         the run did. With --upgrade-presets, another file's. Clicks nothing.
  --upgrades-probe       Close the modal, set the upgrade panel's multiplier to x1, and print the
                         cards of each tab, scrolling each list down and back. Taps the tabs, the
                         multiplier and the lists, never a price. Keeps a picture of each tab.
  --upgrades-read <picture>  Print the upgrade panel a kept picture shows, as the driver reads it.
  --workshop-survey      Out of a battle: open the Workshop (from the main menu, or on it), set x1, and
                         read every tab through, each upgrade's info opened by its name (a weapon's
                         by its drawing), read and kept. Buys nothing: every tap is put to a guard,
                         the first is on a card that cannot be bought, and the coins, gems and
                         stones must read the same after each. Writes out/workshop-<time>/workshop.json,
                         for `pnpm workshop-check`. About two minutes.
  --workshop-read <picture|folder>
                         Print what a kept picture of the Workshop shows, as the survey reads it,
                         the taps it would make there, and the guard's verdict on each. Clicks nothing.
  --info-survey          Pause the battle on screen, open every in-run upgrade's info pop-up tab by
                         tab, record each (upgradeInfo, why "survey", every picture kept), print which
                         have OTHER DETAILS rows, and set the speed back. Once per game version:
                         70 to 90 seconds. Taps tabs, the list, card names; never a price.
  --perk-list            On by default (--no-perk-list: off). After each perk the bar at the top of
                         the battle screen shows taken, tap the bar, read the game's list of the
                         battle's perks (filming it as it is dragged to its end) and close it; and
                         read it once more from the PERKS button when the battle ends. (Without
                         it a perk taken is still recorded, with its wave, from the bar alone:
                         no click.) In a tournament, which has no perks, the bar opens the
                         TOURNAMENT HEAT modal instead: it is read (both tabs once, the Heat tab
                         again at each step of the heat) and closed the same way.
  --perks-probe          Open the game's list of perks once (by the bar on the battle screen, or
                         the PERKS button of the GAME STATS box), print every word it shows and
                         what was read as a perk, keep its picture, and close it. Never taps a perk.
  --perks-read <picture|folder>
                         Print the perk bar and the perks a kept picture shows, as the driver
                         reads them; for a run's folder, the bar of each whole-window picture.
  --heat-read <picture|folder>
                         Print what a kept picture of a tournament's heat modal shows, as the
                         driver reads it: its tab, its bar, each condition with its level (Heat)
                         or the wave it starts at (Overheat), and what it does. For a folder,
                         each heat-, overheat-, perks- and unknown- picture that shows it.
  --round-stats-read <picture|folder>
                         Print the ROUND STATS rows a kept picture shows, as the driver reads them;
                         for a run's folder, the whole list from its round-stats-*.png.
  --no-tower-stats-pass  Do not read the three tabs of upgrade cards through at a
                         battle's set-up (about 15 to 20 seconds paused). The cards' values are
                         still taken from every look at the panel the tool makes anyway.
  --health-read <picture>  Print the tower's health bar a kept picture of the battle screen shows, by each reader.
  --cash-read <picture>  Print the cash and the coins a kept picture's top left shows, and how long the read took.
  --coin-bonuses-read <picture>
                         Print the coin multiplier a kept picture of the battle screen shows, and
                         the All Coins Bonuses rows when the picture is of that pop-up.
  --health-learn <folder>  Make health-glyphs.json (the drawings the bar is read by) from the peek-*.png under a folder of runs.
  --stats-survey         Scroll through the whole STATS list once, keep each screenshot, and
                         print every section and row. Scrolls the list and changes nothing else.
  --learn-survey <dir>   Read the screenshots a --stats-survey kept and learn the list's drawings
                         from them. No game needed; nothing is clicked.
  --fold-names <dir>     Fold misread STATS names in a finished run (or every run under <dir>) onto
                         the game's own, into readings.folded.jsonl and stats-sections.folded.jsonl
                         beside the originals, which are left as they are. Prints what it changed.
                         With --dry-run it only prints. No game needed.
  --mend <dir>           Hold a finished run's figures (or every run's under <dir>) against the run's
                         own witnesses and put right the ones a witness settles, into
                         readings.mended.jsonl, stats-sections.mended.jsonl and events.mended.jsonl
                         beside the originals, which are left as they are; corrections.jsonl lists
                         every figure changed or only flagged, with its evidence. Names are folded
                         first, as --fold-names does. With --dry-run it only prints. No game needed.
  --repair <dir>         Put a finished run's own files right (or every run's under <dir>) where its
                         records settle a figure: a total's letter, a wave marked incomplete that
                         passes every check, a battle or a tier miscounted, a count come late. What
                         nothing settles is marked unread. The originals are kept in
                         repair-backup/<day>/ beside the runs, corrections.jsonl lists every change,
                         and summary.json is made again. With --dry-run it only prints. No game needed.
  --prune <dir>          Make room in finished runs (a run's folder, or every run under <dir>):
                         the pictures of complete readings are deleted (a panel's that its row
                         calls complete; and, in a run made with --save-all or --keep-all, a
                         STATS count's but for every 50th wave's: other runs kept only samples
                         of those, which stay). Every other file stays, with the pictures of incomplete readings and any
                         out/labels.jsonl names. A run pruned cannot be read again (--reread).
  --older-than <age>     With --prune: only runs finished that long ago (7d unless said; 36h).
  --dry-run              With --mend, --repair, --fold-names or --prune: only print what would be done.
  --battle-watch         A picture of the game every two seconds into <out>/watch, with the
                         words read from each. Clicks nothing. For reference pictures of the
                         battle screen: close the modal in the game first.
  --capture-check        Take the window's picture both ways (in memory, and by the screenshot
                         command) and say whether they match, how long each takes and what
                         each reads as. Clicks nothing.
  --look <png>           Keep a picture of the game's window and print every word on it with its
                         place (and, on the Cards screen, the presets and the one in use). For
                         learning a screen the tool does not know. Clicks nothing by itself.
  --tap-at fx,fy         With or without --look: click once at that point (fractions of the window
                         from its top left) before the picture. It sends a real click to the game.
  --where                Print the mouse position as window fractions once a second, to find
                         the two points --reopen needs. No capture.
  --reopen cx,cy,ox,oy   Before each capture, click the panel's close button at (cx,cy) and
                         then whatever opens the panel at (ox,oy). Fractions of the window,
                         from --where. OFF unless given: it sends real mouse clicks to the game.

The Wave Info panel has to be open for a capture to be useful. If the panel does not update
by itself while open, the CSV's `stale` column will read `yes` (panel wave far behind the wave
in the header bar) and you need --reopen.

Permissions (System Settings > Privacy & Security), for the app you run this from:
  Screen & System Audio Recording — always.
  Accessibility — for --reopen, and whenever the tool drives the game (not under --no-stats).
"""#
