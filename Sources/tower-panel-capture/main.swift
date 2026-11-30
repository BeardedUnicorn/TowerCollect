// tower-panel-capture
//
// Screenshots the game's window on a timer, reads the Wave Info panel out of each screenshot with
// the system text recogniser, and writes what it read to a CSV and a JSONL file. It keeps the
// screenshots that matter (the ones either side of any change) and deletes the rest.
//
// It is a Swift package (Package.swift, two folders up). Run it through the wrapper beside that
// file, which builds it when the sources have changed and keeps the Mac awake:
//
//   ./capture --every-wave --reader auto
//   ./capture --stats --reader auto --save-all
//
// The first build fetches and compiles SwiftTUI and SwiftTUICharts, which takes a few minutes.
//
// In a terminal a capture shows a live dashboard (Dashboard.swift): the wave being read, the
// enemy totals, graphs of what has been collected, and what has changed. Keys: 1 to 6 or the
// left and right arrows choose the graph; l switches the log panel between everything, only the
// lines about votes and glyph training, and off; the up and down arrows (and Page Up, Page Down,
// Home, End) scroll it; q or Ctrl-C stops (the look in hand is finished first; press again to
// leave at once). Everything said during the run is also written to capture.log in the run's
// folder.
//
// Options:
//   --plain                The scrolling log instead of the dashboard: one coloured line a wave.
//                          Used by itself when the output is not a terminal.
//   --replay <dir>         Show a finished run's folder in the dashboard, played through quickly.
//                          Captures nothing and writes nothing. With --plain it prints the run as
//                          the log would have; with --render 120x34 it draws each graph's
//                          dashboard once, as text, at that size.
//   --every-wave           Record one reading for every wave. Looks at the game every 2 seconds
//                          (change with --interval) and writes a row the first time each wave
//                          reads completely. A wave the Wave Skip card skips is never shown by
//                          the game, so it cannot be recorded.
//   --interval <seconds>   Time between captures (default 45, or 2 with --every-wave).
//   --out <dir>            Where to write (default ./out/<start time>).
//   --app <name>           Window owner to capture (default "The Tower").
//   --keep-every <n>       Also keep every nth screenshot as an audit sample (default 20, 0 = off).
//   --keep-all             Keep the screenshot of every reading written, whole and as captured.
//   --save-all             The same, with each screenshot cut down to the Wave Info panel so it
//                          takes about half the space (roughly 0.7 MB a reading). With
//                          --every-wave that is one screenshot for every wave, and --reread can
//                          read any of them again later.
//   --hours <n>            Stop after this many hours (default: run until Ctrl-C).
//   --once                 One capture, then exit.
//   --ocr-file <image>     Read one existing image, print what was parsed, and exit. No capture.
//   --reread <dir>         Read every .png in a folder of earlier captures again and write
//                          reread.csv and reread.jsonl beside them. No capture.
//   --reader vote|match|auto
//                          How the panel is read. "vote" (the default) asks the system text
//                          recogniser several ways and votes. "match" compares each glyph with
//                          stored pictures of the game's own characters (glyph-templates.json);
//                          it is much faster in a compiled build but only fits the window size
//                          the pictures were cut at. "auto" matches first and falls back to the
//                          vote for any screenshot the matcher cannot read completely.
//   --no-learning          Under --reader auto the matcher keeps any drawing it was unsure of once the
//                          vote has given it the same character at two different waves, and writes
//                          it to glyph-templates.learned.json for later runs. This turns that off.
//   --build-templates <dir>  Build glyph-templates.json from a folder of screenshots and the
//                          reread.jsonl (or readings.jsonl) that says what each one shows.
//   --build-stats-templates <dir>
//                          Rebuild only the STATS set of glyph-templates.json, from a folder of
//                          STATS screenshots and its stats.csv. The Wave Info sets are kept.
//   --no-cross-checks      Do not require cells the panel repeats to agree with each other. Use on
//                          a tier or account where an enemy-specific lab or battle condition makes
//                          them differ, or every reading will be marked incomplete.
//   --no-sequence-checks   Do not require the wave and the two skip counters to follow on from the
//                          reading before. Use where a counter can fall (the Skip Decay battle
//                          condition).
//   --stats                Also record the STATS tab's Total Enemies each wave (a running count of
//                          every enemy type). The script works the game itself: it pauses it,
//                          opens the modal, scrolls STATS to Total Enemies, sets the game speed,
//                          then switches between the two tabs every wave. Implies --every-wave.
//                          Its clicks go to the game in the background: the mouse is left alone
//                          and the game window can sit behind other windows (not minimised).
//                          Counts go to stats.csv and into each wave's row of readings.jsonl.
//                          Stop it with Ctrl-C, or by holding Escape for a second in any app.
//   --foreground-clicks    With --stats: click with the real mouse instead, for a system where
//                          background clicks do not work. The game window must then be in front
//                          and uncovered. Stop by holding Escape for a second or by pushing the
//                          pointer into the top-left corner of the screen; moving the mouse makes
//                          the script hold off until it has been still for three seconds.
//   --click-probe          Check that background clicks work here: opens the modal, changes tab,
//                          drags the STATS list and closes the modal, and reports each.
//                          Launch it before starting a battle and it waits for the battle and
//                          pauses it the moment it appears, so wave 1 is recorded; launched during
//                          a battle, it pauses that battle within about two seconds.
//   --speed <n>            The game speed --stats sets after its set-up (default 5.0). Lower it if
//                          a wave ends before both tabs have been read.
//   --no-setup             With --stats: skip the set-up and start switching tabs at once. The
//                          modal must be open and STATS already scrolled to Total Enemies.
//   --stats-probe          Print what --stats can find on the screen as it is. Clicks nothing.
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
