// towercollect
//
// Screenshots the game's window, reads the Wave Info panel out of each screenshot (and, with
// --stats, the STATS tab's Total Enemies), and writes what it read to a CSV and a JSONL file.
//
// README.md, beside Package.swift, says how to run it, what it writes and how the dashboard
// works. This file keeps the option list; the code is in the files beside it, by subject.
//
//   ./capture --stats --reader auto --save-all
//   ./capture --every-wave --reader auto
//
// Options:
//   --plain                The scrolling log instead of the dashboard: one coloured line a wave.
//                          Used by itself when the output is not a terminal.
//   --no-motion            The dashboard without what lights up for a moment. (NO_COLOR and
//                          TOWER_REDUCE_MOTION=1 do the same.)
//   --replay <dir>         Show a finished run's folder in the dashboard, played through in about
//                          ten seconds (space pauses, e jumps to the end).
//                          Captures nothing and writes nothing. With --plain it prints the run as
//                          the log would have; with --render 120x34 it draws each graph's
//                          dashboard once, as text, at that size.
//   --every-wave           Record one reading for every wave. Looks at the game every 2 seconds
//                          (change with --interval) and writes a row the first time each wave
//                          reads completely. A wave the Wave Skip card skips is never shown by
//                          the game, so it cannot be recorded.
//   --interval <seconds>   Time between captures (default 45; 2 with --every-wave; 0.5 with --stats).
//   --out <dir>            Where to write (default out/<start time> beside Package.swift).
//   --app <name>           Window owner to capture (default "The Tower").
//   --keep-every <n>       Also keep every nth screenshot as an audit sample (default 20, 0 = off).
//   --keep-all             Keep the screenshot of every reading written, whole and as captured.
//   --save-all             The same, with each screenshot cut down to the Wave Info panel so it
//                          takes about half the space (roughly 0.7 MB a reading). With
//                          --every-wave that is one screenshot for every wave, and --reread can
//                          read any of them again later.
//   --hours <n>            Stop after this many hours (default: run until Ctrl-C).
//   --once                 One capture, then exit. Not with --stats, which runs until stopped.
//   --ocr-file <image>     Read one existing image, print what was parsed, and exit. No capture.
//   --reread <dir>         Read every .png in a folder of earlier captures again and write
//                          reread.csv and reread.jsonl beside them. No capture.
//   --reader vote|match|auto
//                          How the panel is read. "vote" asks the system text recogniser several
//                          ways and votes. "match" compares each glyph with stored pictures of the
//                          game's own characters (glyph-templates.json); it is much faster in a
//                          compiled build but only fits the window size the pictures were cut at.
//                          "auto" (the default) matches first and falls back to the vote for any
//                          screenshot the matcher cannot read completely.
//   --no-learning          Under --reader auto the matcher keeps any drawing it was unsure of once the
//                          vote has given it the same character at two sightings, and writes
//                          it to glyph-templates.learned.json for later runs. This turns that off.
//   --build-templates <dir>  Build glyph-templates.json from a folder of screenshots and the
//                          reread.jsonl (or readings.jsonl) that says what each one shows.
//   --build-stats-templates <dir>
//                          Rebuild only the STATS set of glyph-templates.json, from a folder of
//                          STATS screenshots and its stats.csv. The Wave Info sets are kept.
//   --gather-templates <dir>
//                          Add to glyph-templates.json every drawing the run folders under <dir>
//                          show that it cannot already read, and the drawings of the learned
//                          file. Nothing the file has is taken out.
//   --no-cross-checks      Do not require cells the panel repeats to agree with each other. Use on
//                          a tier or account where an enemy-specific lab or battle condition makes
//                          them differ, or every reading will be marked incomplete.
//   --no-sequence-checks   Do not require the wave and the two skip counters to follow on from the
//                          reading before. Use where a counter can fall (the Skip Decay battle
//                          condition).
//   --stats                Also record the STATS tab's Total Enemies each wave (a running count of
//                          every enemy type). The script works the game itself: it pauses it,
//                          opens the modal, scrolls STATS to Total Enemies, sets the game speed,
//                          and then stays on STATS, screenshotting it twice a second. When the
//                          title shows a new wave it goes to WAVE INFO for one screenshot and
//                          comes straight back. Every STATS screenshot is read; the last one read
//                          completely before the wave ends is the count written for that wave.
//                          Implies --every-wave.
//                          Its clicks go to the game in the background: the mouse is left alone
//                          and the game window can sit behind other windows (not minimised).
//                          Counts go to stats.csv and into each wave's row of readings.jsonl.
//                          Stop it with q or Ctrl-C, or by holding Escape for a second in any app.
//                          Launch it before starting a battle and it waits for the battle and
//                          pauses it the moment it appears, so wave 1 is recorded; launched during
//                          a battle, it pauses that battle within about two seconds.
//   --foreground-clicks    With --stats: click with the real mouse instead, for a system where
//                          background clicks do not work. The game window must then be in front
//                          and uncovered. Stop by holding Escape for a second; moving the mouse
//                          makes the script hold off until it has been still for three seconds.
//   --click-probe          Check that background clicks work here: opens the modal, changes tab,
//                          drags the STATS list and closes the modal, and reports each.
//   --scroll-probe         Check whether the game takes the scroll wheel: with the modal open on
//                          STATS, turns it over the list and back, and says how far the list went.
//   --speed <n>            The game speed --stats sets after its set-up (default 5.0). Lower it if
//                          a wave ends before both tabs have been read.
//   --utility-every <n>    With --stats, the list is dragged to the Utility section once a wave for
//                          one screenshot (recovery packages, free upgrades, enemy levels skipped)
//                          and back, about four seconds in which Total Enemies is not watched.
//                          <n> makes that every n-th wave; 0 never. Counts go to utility.csv and
//                          into each wave's row as "utility".
//   --health-trace <k,m>   With --stats, an experiment: for k waves every m the modal is kept closed
//                          and the tower's health bar read on every frame, each change written to
//                          health-trace.csv with the wave the perk bar says. STATS is not read in
//                          those waves, which have no rows. Needs health-glyphs.json. Off unless given.
//   --survival-every <n>   With --stats, a Utility visit also drags on up to Damage Taken for a
//                          second screenshot (Damage Taken, Bonus Health Gained, Health Regenerated,
//                          Damage Blocked), about a second and a half more: every n-th visit (1 by
//                          default), 0 never. Left out of a wave too short for it. Figures go to
//                          survival.csv and into each wave's row as "survival".
//   --no-setup             With --stats: skip the set-up and start switching tabs at once. The
//                          modal must be open and STATS already scrolled to Total Enemies.
//   --stats-probe          Print what --stats can find on the screen as it is. Clicks nothing.
//   --auto-start           With --stats: if the game is at its main menu, click BATTLE to start one.
//   --tier <n>             With --auto-start: on the main menu, pick Tier <n> with the Difficulty
//                          panel's arrows before clicking BATTLE. A tier that will not come up
//                          ends the run with no battle started.
//   --auto-restart         With --stats: when a battle ends, click RETRY on its GAME STATS box,
//                          set the new battle up, and carry on recording in the same folder. The
//                          run goes on until it is stopped, or for --hours.
//   --gems                 With --stats: when an ad gem is due (ten minutes after the last claim),
//                          close the modal for a moment, click the CLAIM button if it is there,
//                          and go back to STATS. Each look is written to events.jsonl and its
//                          screenshot kept as peek-<time>.png. The floating gem is tapped on the same look.
//   --find-gem <path>      Say where the floating gem is in a picture, or each picture of a folder.
//   --demon-on-second-wind With --stats: when Second Wind fires (its count in STATS rises, read
//                          with Utility each wave), close the modal and read the tower's health
//                          bar on every frame; tap Demon Mode's button once it is enabled and the
//                          health is under half. STATS, WAVE INFO, Utility, sweeps, gems and perks
//                          wait meanwhile; upgrades are still bought. Off for a battle whose card
//                          preset has no Second Wind or no Demon Mode, by the game's export.
//   --find-demon <path>    Say where Demon Mode's button is in a picture, or each picture of a
//                          folder, and whether it is enabled.
//   --upgrades <preset|auto>
//                          With --stats: buy in-run upgrades by a preset of upgrade-presets.json
//                          ("auto": the one named like the card preset in use, or that lists it
//                          under "cardPresets"; a preset named here must be in the file). Each stat's level
//                          comes from the export the game rewrites every five minutes; when it is
//                          rewritten and its cash buys something of the preset, the modal is
//                          closed, the game paused, and the levels bought at the x1 multiplier.
//                          Once at the set-up too, with the starting cash. And between exports:
//                          the cash at the top left is read on every look, and when it buys some
//                          level of the preset a visit is made (at most every --upgrade-every waves).
//   --upgrade-every <n>    Visits by the cash at least n waves shown apart (default 3; a preset's
//                          "everyWaves" when it asks for more; 0: only when the export is written).
//   --upgrade-presets <path>  Another presets file than upgrade-presets.json.
//   --upgrade-taps <n>     The taps one visit to the upgrade panel may make (default 300).
//   --upgrades-plan [preset]  Print the levels the game's export gives, its age, every card
//                          preset with the upgrade preset it is bought by, and what the preset
//                          ("auto" when none is named) would buy now. Clicks nothing.
//   --upgrades-probe       Close the modal, set the upgrade panel's multiplier to x1, and print the
//                          cards of each tab, scrolling each list down and back. Taps the tabs, the
//                          multiplier and the lists, never a price. Keeps a picture of each tab.
//   --upgrades-read <picture>  Print the upgrade panel a kept picture shows, as the driver reads it.
//   --info-survey          Pause the battle on screen, open every in-run upgrade's info pop-up tab by
//                          tab, record each (upgradeInfo, why "survey", every picture kept), print which
//                          have OTHER DETAILS rows, and set the speed back. Once per game version:
//                          70 to 90 seconds. Taps tabs, the list, card names; never a price.
//   --perk-list            With --stats: after each perk the bar at the top of the battle screen shows
//                          taken, close the modal, pause the game, tap the bar, read the game's
//                          list of the battle's perks (dragging it to its end) and close it; and
//                          read it once more from the PERKS button when the battle ends. (Without
//                          it a perk taken is still recorded, with its wave, from the bar alone:
//                          no click.) In a tournament, which has no perks, the bar opens the
//                          TOURNAMENT HEAT modal instead: it is read (both tabs once, the Heat tab
//                          again at each step of the heat) and closed the same way.
//   --perks-probe          Open the game's list of perks once (by the bar on the battle screen, or
//                          the PERKS button of the GAME STATS box), print every word it shows and
//                          what was read as a perk, keep its picture, and close it. Never taps a perk.
//   --perks-read <picture|folder>
//                          Print the perk bar and the perks a kept picture shows, as the driver
//                          reads them; for a run's folder, the bar of each whole-window picture.
//   --heat-read <picture|folder>
//                          Print what a kept picture of a tournament's heat modal shows, as the
//                          driver reads it: its tab, its bar, each condition with its level (Heat)
//                          or the wave it starts at (Overheat), and what it does. For a folder,
//                          each heat-, overheat-, perks- and unknown- picture that shows it.
//   --round-stats-read <picture|folder>
//                          Print the ROUND STATS rows a kept picture shows, as the driver reads them;
//                          for a run's folder, the whole list from its round-stats-*.png.
//   --no-health-looks      With --stats: do not close the modal as each wave begins to read the tower's health bar.
//   --no-tower-stats-pass  With --stats: do not read the three tabs of upgrade cards through at a
//                          battle's set-up (about 15 to 20 seconds paused). The cards' values are
//                          still taken from every look at the panel the tool makes anyway.
//   --health-read <picture>  Print the tower's health bar a kept picture of the battle screen shows, by each reader.
//   --cash-read <picture>  Print the cash and the coins a kept picture's top left shows, and how long the read took.
//   --coin-bonuses-read <picture>
//                          Print the coin multiplier a kept picture of the battle screen shows, and
//                          the All Coins Bonuses rows when the picture is of that pop-up.
//   --health-learn <folder>  Make health-glyphs.json (the drawings the bar is read by) from the peek-*.png under a folder of runs.
//   --stats-sweep <waves>  With --stats: every <waves> waves (10 unless given; 0 never), scroll through
//                          the whole STATS list and write every section's rows to stats-sections.jsonl.
//   --stats-survey         Scroll through the whole STATS list once, keep each screenshot, and
//                          print every section and row. Scrolls the list and changes nothing else.
//   --learn-survey <dir>   Read the screenshots a --stats-survey kept and learn the list's drawings
//                          from them. No game needed; nothing is clicked.
//   --fold-names <dir>     Fold misread STATS names in a finished run (or every run under <dir>) onto
//                          the game's own, into readings.folded.jsonl and stats-sections.folded.jsonl
//                          beside the originals, which are left as they are. Prints what it changed.
//                          With --dry-run it only prints. No game needed.
//   --battle-watch         A picture of the game every two seconds into <out>/watch, with the
//                          words read from each. Clicks nothing. For reference pictures of the
//                          battle screen: close the modal in the game first.
//   --capture-check        Take the window's picture both ways (in memory, and by the screenshot
//                          command) and say whether they match, how long each takes and what
//                          each reads as. Clicks nothing.
//   --where                Print the mouse position as window fractions once a second, to find
//                          the two points --reopen needs. No capture.
//   --reopen cx,cy,ox,oy   Before each capture, click the panel's close button at (cx,cy) and
//                          then whatever opens the panel at (ox,oy). Fractions of the window,
//                          from --where. OFF unless given: it sends real mouse clicks to the game.
//
// The Wave Info panel has to be open for a capture to be useful. If the panel does not update
// by itself while open, the CSV's `stale` column will read `yes` (panel wave far behind the wave
// in the header bar) and you need --reopen.
//
// Permissions (System Settings > Privacy & Security), for the app you run this from:
//   Screen & System Audio Recording — always.
//   Accessibility — only for --reopen and --stats.


runMain()
