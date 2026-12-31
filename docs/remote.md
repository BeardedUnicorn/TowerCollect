# The Mac app, the agent and the phone

Setting them up, what each shows and does, the commands, and what the agent says. Part of [TowerCollect](../README.md); the other pages are listed there.

## The Mac app, and the remote: an Android companion

`remote/` holds the Mac app (TowerCollect's one window on the Mac), a phone app that shows the run
and steers it from anywhere, and the agent on the Mac that runs the captures and keeps both in step:

```
Mac app  <->  agent (on this Mac: 127.0.0.1)  <->  towercollect --remote
phone app  <->  Firebase Realtime Database  <->  agent    (only while the phone link is on)
```

The capture tool itself never touches the network. Under `--remote` it connects to the agent's
Unix socket (`~/Library/Application Support/towercollect/remote.sock`) and talks to it as it does
to the dashboard: the run in plain figures, the events that are news, and the dashboard's own
frames, so the apps draw the views the terminal does. The agent keeps all of it on the Mac for the
Mac app, mirrors it into the database while the phone link is on, and brings the commands of both
back. A capture, replay or browse started by hand links to the agent by itself when its socket is
there (`--no-remote` leaves it alone), so a run started in a terminal is in the Mac app too.

| Part | Where | What it is |
|---|---|---|
| The shapes everything says | `remote/protocol/protocol.ts` | One TypeScript file the agent and the apps share. The Swift copy is `RemoteProtocol.swift`. |
| The agent | `remote/agent` | Node. The Mac app starts it; or run it in a Terminal tab: `pnpm agent`. |
| The apps | `remote/app` | Tauri 2, React, TypeScript; Recharts for the graphs. One project: Android is the phone app, macOS the Mac app (`src/mac`, `src-tauri/src/mac.rs`). |
| The database's rules | `remote/firebase` | Each account reads and writes its own data, and only once it has been let in. |
| The alerts' sender | `remote/firebase/functions` | A Cloud Function: it sends the phone what the agent leaves for it. |

**Setting it up, once.**

1. The Firebase project is `towercollect-remote`: the Realtime Database, Authentication with Google
   and Email/Password (`localhost` among its authorized domains, for the agent's sign-in window),
   and the pay-as-you-go plan, which the Cloud Function needs.
2. Its web app's settings go in `remote/app/.env` (`.env.example` says which). The agent reads them
   there too, or from `~/Library/Application Support/towercollect/remote.json` (`apiKey`,
   `authDomain`, `databaseURL`, `projectId`, `appId`). None of them is a secret.
3. `firebase deploy --only database,functions` in `remote/firebase` (`npm install` in its
   `functions` first). The Firebase CLI is 15 or later, and its emulators need Java 25 or later
   (the newest CLI refuses an older one, as seen on GitHub on 2026-12-16).
4. `pnpm install`, then open the Mac app (below), turn its **Phone link** on, and sign in in the
   window the browser opens. (Or `pnpm agent --login` in a Terminal tab, and leave it running: a
   capture it starts then has that terminal's Screen Recording and Accessibility grants.)
5. Build the app and put it on the phone: `cd remote/app && pnpm tauri android build --debug --apk
   --target aarch64`, then `adb install` the APK it names. Sign in with the account the Mac has.

**Signing in.**

The agent runs signed out: the Mac app and the captures need no account. The **phone link** (the
sign-in, the database, the phones' commands and alerts) is a switch: the Mac app's header has it,
and the agent starts with it as it was left. Turned on with no sign-in kept, the agent opens a
window in the browser to sign in; no window ever opens by itself. An account not let in, a sign-in
that is no longer good, or another Mac already at work for the account turns it off again, and the
Mac app says why; the agent goes on (it used to stop).

| Command | Does |
|---|---|
| `pnpm agent --login` | Opens a window in the browser to sign in, with Google or an email and password, starts the agent and turns the phone link on. The sign-in is kept in the Mac's Keychain. |
| `pnpm agent` | Starts the agent, the phone link as it was left (on, signed in as last time, or off). Its log is plain lines (`--plain` is still taken). |
| `pnpm agent --logout` | Forgets the sign-in on this Mac. (The phone's is behind the account button on Live.) |
| `pnpm agent --invite EMAIL` | Lets an account in; `--uninvite EMAIL` shuts it out. The owner's alone: `/owner` in the database is the owner's uid. |

Each account has its own Mac, phone and data, under `/users/{uid}`, and can see no other's. (The
owner of the Firebase project can see everybody's in its console.) An account has one Mac at a
time: a second agent says where the first is and leaves. An address given with a password has to be
shown to be one's own, by the link in an email, before it is let in.

**What the app does.**

- **Live**: how the run stands, its tier and wave, how near that is to the best and what the battle earns beside what is usual, what it
  has earned, Pause and the game speed, whose stepper goes by halves and ends at the fastest the battle in hand goes: the figure
  the tool found (x6.1 with the speed perk and the lab at x1.14), or "top" while it has found none (since 2026-12-27; the Mac's
  dashboard has the same, and Start's ends at x5.0, the fastest a battle begins at). The other controls are under More controls. A run that has stopped, or a Mac that is not
  heard of, leaves the last run standing, with when it was last heard. Of a Mac that is not heard of it says why, as the
  agent's record has it (`gone` in `standing.ts`; since 2026-12-28): TowerCollect was quit or its phone link turned off, or
  the Mac slept, ran out of battery or lost its network. What is asked of the run waits where it was pressed until the Mac
  has answered ("Pausing…"; `waitingFor`, as on the Mac's dashboard), and is not sent twice; a speed picked and not yet set stands when
  the game's own changes under it (both apps; since 2026-12-28). The panels the dashboard always shows are under Wave
  data, with every event; the few that are news (`news` in `blocks/plain.ts`) are shown without it.
- **Start**: one Start button, for every kind of start: a **Battle** or a **Dissonant** run on a
  tier (typed, stepped, or picked from the tiers played), a **Tournament**, or, apart from them, **Record current battle** (the battle the game is already in, recorded as it stands: what
  monitoring was). With a battle being recorded, what Start describes comes **after it ends** (the default: the
  button is then **Add to queue**, below), or **ends it now** (asked first,
  also with no capture running to say whether there is one; never a tournament's). The game's speed chosen
  there is set when the battle asked for starts. With no capture running the agent starts
  `./capture --remote --plain --auto-start --tier N` (and `--start-when now`, `--auto-restart`,
  `--speed`), or for the battle in hand `--keep-speed`. Its presets
  are the card presets the game's export names (and the one in use), its Workshop presets (those with
  levels kept: a slot never saved is not offered; since 2026-12-17), and your upgrade presets
  (`upgrade-presets.json` in the TowerCollect folder, read by the agent: nothing is bundled in the
  apps). The agent reads the latest export when it starts, when the Mac app opens, when the phone
  link comes on, and every five minutes with no capture attached (`towercollect --catalog-json`;
  a capture sends its own), so they are there before any battle.
  **Everything chosen on Start is of the battle described there, and nothing is sent for a choice** (since 2026-12-23): the
  battle in hand goes on with the presets and the switches it has, and each row says which is in use now. The
  cards and the Workshop are set in the game as the run is started, or, with no battle in hand, at once by **Set in the game now**. They
  are kept while the app is open; the upgrade preset (`--upgrades NAME`) and the three switches (what `--no-gems`,
  `--no-demon` and `--no-upgrades` say) are kept on the device, and may be chosen with the Mac offline. A battle that ends the one in
  hand is given the switches Start shows. What the battle in hand buys by and does is changed with the
  run's own controls, on the Mac's dashboard and under More controls on Live.
  For a Dissonant run, Start says the upgrade preset and the cards kept for the tab chosen, which are
  the ones it will have (the catalog's `dissonantPresets`, read from the same file).
  Under the tab chosen for a Dissonant run it says what the run is worth (since 2026-12-17): the best wave a run
  without that tab has reached on the tier and the boost it gave, and what reaching each of the next waves would
  add; for Utility on the tier farmed, also in how many days the coins make up for the farm's battle given up. With **End
  it now** it says what the battle in hand is earning an hour: a farm earns most in its last waves.
  There too, since 2026-12-30, **End at a wave** ends the run at a wave typed or picked (those waves, and 5,000), as if the
  tower had fallen there ([driving.md](driving.md), "Starting battles"). It is off until it is first used, is kept on the device,
  and goes with a saved setup and a battle of the queue. A wave at or under the best so far is said to add nothing, and
  one past 5,000 to gain nothing more. For the run in hand it is changed under More controls on Live and on the Mac's dashboard.
  Since 2026-12-24: in one column (the phone, a narrow window on the Mac) the screen reads what to start, the presets, the
  queue, with the button at the foot over all of it. Since 2026-12-28 the kinds are side by side on the phone too, what becomes of the
  current battle is in sight on the first screen and said once, and the line over the button is one line: it leaves out upgrades bought by the
  cards, which is the usual thing. With no capture the choice is worded "If the game is in a battle"
  (**Record it first** or **End it now**), and with one it says what the buttons then do. A tier past the highest the
  game's export has unlocked is said before it is asked for (`topTier`, by `account.ts` from each tier's best wave and
  TheTowerSDK's rule; where there is no export, a tier never recorded): it is said and not refused, for the export may
  be older than the tier. **Record it** says which auto-restart it takes. A battle of the queue left half changed by
  closing the app leaves the screen as it stood before.
- **Labs** (on Live, and on the Mac's Upcoming; since 2026-12-17): what each lab slot is at work on, how long it has
  left with its speed-up counted, and which stands idle. The phone is told when a lab is done and what its slot does then, and once of a slot
  that stands idle. The agent reads them from the game's export every ten minutes, with a capture running or not,
  by `account.ts`, which asks TheTowerSDK for every figure: the boosts are the game's own formula, the coins a day an
  estimate from the account's last runs.
  Under each slot stands what is worth most in it next (since 2026-12-17): the lab, the coins to have ready, and how soon they are paid
  back. It is the SDK's schedule (`scheduleLabsFromSave`) of the labs that are paid back within thirty days (`slowDays`). Its own,
  left as it is, goes by the coins an hour of a slot adds and gave the next slot of that day to Gold Bot Duration: 86.8B coins of
  106.6B in hand, and 82 days. Where none of those is left for a slot, Labs Speed is said for it, with how much faster every lab goes:
  nobody has worked it out in coins. An alert of a lab done, or of an idle slot, says the same.
  **The times** have each speed-up bought again as it ends, as far as the cells earned keep them up (`keptEndsAt`; since 2026-12-17),
  with the time it would be without beside them: in the 2,617 exports kept since 2026-12-05 four slots of five always had one.
- **Payback.** A lab is paid back by the coins a day it adds, so from when its level is **done**: "paid back 6 days after it finishes".
  The research comes on top; under a slot the day both come to is said too. The SDK ranks each lab's next level alone: of a later
  one the app says "payback not worked out".
- **Next moves** (under Labs; since 2026-12-17): the labs worth most next, by the coins a day they are reckoned to add for
  each hour of a slot, with what each costs, the hours it takes at the account's lab speed with no speed-up (right since 2026-12-18), whether it must wait for the level of it that is in a slot now, whether the coins in hand pay for it, and in how many days it has made
  up for them (those that take over thirty stand apart, as slow); what else coins buy, with what must be had first and the days it pays back in by the SDK's likely gain and its least (first of all
  where the coins in hand pay for it and it adds more than any lab; a lab it waits for that is in a slot is paid for, and not in its price);
  the speed-ups the cells earned keep up, by the wiki's prices; and a Dissonant run, where its coins make up
  for the farm given up in under three days. All of it is TheTowerSDK's reckoning, and it buys nothing.
  **What it is reckoned with** is said under it (since 2026-12-21): the coins a day of the middle one of the latest runs, at the hours of battle a
  day counted over the last week, or over the days the export's thirty runs go back where that is less, and what a lean run and a good one
  would make of it (one in four is under the first, one in four over the second). So `account.ts` calls the parts of the SDK's plan and not
  `planSpendingFromSave`, which counts the last day; and the SDK's own week is not used, as it divides by seven days whatever the runs cover
  (13.2 hours on 2026-12-21, of an account that had run 18.7). The speed-ups say what a lean run's cells keep up, where that is less.
  **Not ranked** (since 2026-12-21) names what has no worth in coins worked out, with why: a list without it looks whole.
  **To unlock** has the next ultimate weapon (stones) and what each Workshop tab opens next (coins), with what is short of each. What a
  Workshop unlock would add nobody has worked out, and it is not called advice. Under them are the stones for the next level of each stat of the
  weapons owned, and on the Mac about how many tournaments the next weapon is away, at what the last four paid (both since 2026-12-21).
  **Milestones** (since 2026-12-26) has up to five rewards of the tiers' milestones not claimed yet, with what each pays and how far the
  best wave is from it: of each tier unlocked the next one, and the next that pays stones where that is another. First those that
  are reached and only wait to be claimed, then those that pay stones, then the rest, each by the share of the way the best wave has
  gone. The premium passes' are not said, and neither is whether a run would get there: nobody has worked that out.
  Wherever a lab is named to be begun (the plan, Upcoming, the alerts), it is said that research cannot be undone (since 2026-12-21). Where the game's build is newer than any the
  SDK was checked against, that is said, with a word to check a price in the game first.
  What is in hand (coins, cells and stones; gems, medals, bits and keys too since 2026-12-21) is shown on the Mac alone: `forPhones` takes them out of what goes to the database.
- **Saved setups** (since 2026-12-21; at the top of Start on the Mac and the phone). A start with all it is played with, under a name: the kind
  and the tier, the card, Workshop and upgrade presets, the speed and the switches. Picking one fills Start in, and Start starts it.
  Where a setup names cards or a Workshop preset they are set in the game first. With no battle in hand, nothing is started if either
  is refused (the Workshop's can be, for coins), and it says why. With a battle in hand they are kept for the main menu, as they are when chosen by
  hand: refused there, the tool goes on and starts the battle with what is in use, and that is told (`presetNotSet`, an alert since
  2026-12-23). The agent keeps the setups, 24 at the most.
- **The queue** (since 2026-12-21). Add to queue puts what Start says at the end of a list of battles, 20 at the most, and Play next
  before the others (since 2026-12-23), to be put in another order or taken out there (asked first, by its name; since 2026-12-28). A press on one fills Start in with it, to be changed and saved in its
  place (`queueEdit`; since 2026-12-23); Start is then as it was. Each battle is played with the cards, the Workshop, the upgrades and the switches it was queued
  with: the cards and the Workshop are set at the main menu before it, the rest as it starts. Behind a Dissonant run or a tournament
  no cards are named unless they are chosen, as the tool goes back to the farm's. The card says what is being recorded, and what comes after the last. The dashboard and Live say what is next ("Next: Tier 9 · 2 more"), or, with the Mac out of reach or no capture under way, only that it is queued ("Queued: Tier 9 · 2 more"; since 2026-12-28). The tool holds one battle to
  come; the agent keeps the list, and hands over the next one as a battle starts (`remote/agent/src/queue.ts`). A battle asked for
  from Start that still waits for the battle in hand to end is played first (since 2026-12-28): the tool's status says one waits
  (`startNext`), the queue hands its first over once that battle has started, and its line says "After the battle asked for: Tier 9 · 2
  more" until then. Continue hands the queue's first over in its place. **Auto-restart is off
  while battles are queued** (since 2026-12-23): the agent turns it off once the tool has the queue's battle, or the queue waits, and its
  switch is greyed. After the last the game goes to its main menu and the tool stops; it can be turned on again once the queue is
  empty. A tournament that is the last goes back to the farm it broke into for one battle more. While the queue waits, the tool stops when the battle in hand ends.
  No entry ends a battle early, and a tournament is entered by the free ticket alone, never for gems. After
  Stop, a start that failed, or a start of the agent, the queue waits, and says why, until Continue is pressed (with no capture it is Start the queue, which since 2026-12-28 also stands where Live and the Mac's dashboard say that none runs, before Start a run); `./capture` starting itself
  again after a crash is no stop.
- **A goal** (since 2026-12-21; on Upcoming, and under Labs on Live). A number of coins to save for, typed, or taken from a next move with Save for
  this. It says between which days it is likely reached: by the coins a day of a good run and of a lean one, off the game's last export.
  The phone is sent its name and its days; how much of it is there would say what is in hand, and is shown on the Mac alone.
- **While you were away** (since 2026-12-21; on the Mac's dashboard and on Live). Said once on coming back after two hours or more: the battles that ended,
  what they earned, the best wave, and what went wrong meanwhile. Each device remembers when it was last looked at (`away.ts`).
- **History**: what was earned today, yesterday and in seven days, and every run under `out/` with
  its battles (the agent reads `towercollect --history-json`; the phone is sent the newest 200). A
  battle stopped as it began, with one wave read and nothing earned, is not listed. Coins and cells
  are a day's when they were earned in it (since 2026-12-14; see "All time" under The Mac app): a
  battle that goes past midnight has each day's part, where before all of it was the day's it ended in.
  The list is kept to a stretch of days, a kind, a tier or the cards played with, and put in order by coins, coins an hour, cells, wave or
  length (since 2026-12-21; `runFilter.ts`): in a row over the Mac's list, and behind Filter and sort on the phone. The choice is kept on the device.
  On the phone the run opened, and how far down the list one was, are kept while the app runs (since 2026-12-28).
  A battle's card says what killed the tower, or that it was ended by hand (since 2026-12-21; `remote/app/src/ends.ts`): the end box then names no
  enemy. Each of the export's thirty runs of that day agrees, where it was recorded.
- **Start's Tournament card** says what is at stake (since 2026-12-21; `remote/protocol/stakes.ts`): who goes up from the league and who goes
  down, what each rank is paid, and of the last results what each was paid and whether it went up or down. The rule and the prizes are
  TheTowerSDK's. The rank of a tournament still open can change, and is said "so far".
- **Graphs**: the views of the dashboard (the same frames, drawn with Recharts), of the run in
  hand or any past run and battle: what it earned first, and what is kept of each wave last, in one
  group (`graphGroups.ts`). The run is picked from a list, and its battles stepped through (since 2026-12-28). Opened on a run from
  History, the phone's Back goes back there; opened by its tab, Back leaves the app. With no capture running the agent starts
  `towercollect --browse --remote` to serve them; it taps nothing.

**A start waits for the build** (since 2026-12-17). The agent builds the tool before it starts `./capture`, and the start is
timed from there: its five minutes are the game's and the main menu's. Live and the dashboard say for how long it has been built, with
**Don't start it** beside it. With no capture running the build has the whole Mac; beside one it is made in the background. A start that
was to end the battle in hand, and has waited over a minute for the build, is not made: it says that the tool is ready, and is asked
for again.
Since 2026-12-24 the start is answered when the capture has reached the game, with what it found there: the battle it
started, the battle it is recording, or that none is showing and it waits for one (a `waitingForBattle` event). Until
then it says that the capture is up and looking for the game.

**Commands**, and what each does today:

| Command | Does |
|---|---|
| pause, resume | As the dashboard's `p` and `u`: the game is paused at x0.0 when the step in hand is done. |
| stop tool | As `q`: the tool stops after its look; the game is left as it is (paused, where the stop came while the tool had it paused for a visit to the upgrades or a card swap: the log says so, since 2026-12-27). With a start waiting for the tool to be built, that start is called off. |
| speed | Sets the game's speed and the speed the run keeps it at. |
| saved setups, the queue, the goal, the alerts | Since 2026-12-21. Kept by the agent (`saveSetup`, `queueAdd`, `queueEdit`, `setGoal`, `setAlerts` and their like), in its own tree under `agent/plans`, so the Mac and every phone show the same. None but a queue's next battle reaches the tool. |
| auto-restart | Turns RETRY at a battle's end on or off for the rest of the run. Refused with battles queued (since 2026-12-23): it is off until the queue is empty. A tool that `./capture` starts again after a crash has it as it was last (since 2026-12-23). |
| upgrade preset | Buys by another preset, or `auto` (the card preset's own). A Dissonant run is bought for by the preset for its kind all the same (since 2026-12-15: [driving.md](driving.md), "Buying upgrades"). |
| start | One command for every kind of start (`start`; the phone's older `startRun` and `startMonitor` are still taken, as a start that ends the battle in hand when a capture has one, and as the battle in hand). With no capture running: starts one, which starts the battle asked for from the main menu, or records a battle the game is already in and starts the asked one when it ends (`--start-when now`: ends it first). With a capture: waiting for a battle, it is the one started; with a battle in hand, it comes next, by HOME and the main menu once the battle ends, auto-restart or not, or (when now) the battle is ended (as end battle does) and the asked one started; if it cannot be ended, nothing of what was asked is taken (since 2026-12-16). The battle is the main menu's BATTLE on the tier (the Difficulty arrows set it), or a **Dissonant run**: the Dissonant Run button, the upgrade tab to disable in its box (Attack, Defense, Utility or Ultimate Weapons, checked by the boost the box names; or left as the game last had it), and the box's own BATTLE. A Dissonant run is made once (since 2026-12-17): with auto-restart on, usual battles on its tier come after it, by HOME and the main menu, with the cards there were before it. The **battle in hand** (`--keep-speed`, no `--auto-start`) starts and ends no battle, does not open the game, and keeps the game at the speed it finds, until the battle has the Increase Max Game Speed perk: then it goes to x6.0, as any run does (a battle found at x6.0 stays there). Ending a tournament's battle is refused: ask for the battle after it. |
| end battle | Pauses the game (x0.0), opens its menu, taps EXIT BATTLE and then Surrender; or, in a battle's first waves, END ROUND and then the Yes of its box ("Are you sure you want to end the round?", since 2026-12-16): either way the battle ends on GAME STATS. Any other box is kept as `end-battle-unknown-<time>.png` and not answered. The battle's end is recorded, the game goes to its main menu and the tool stops, auto-restart on or off (since 2026-12-16); a battle or tournament asked for after this one is started all the same, and the answer says so. Asked for while the run is paused, the pause is over with the battle. If the battle does not end, the box is closed (by its No, or its X) and the speed put back. One sent in a battle that has ended does not end the next: so with every start that ends the battle in hand. Refused in a tournament battle, and not offered with no battle in hand. |
| end at a wave | `setEndWave`, since 2026-12-30. The wave the Dissonant run in hand is ended at (`endWave`, 2 to 99,999), or with none that it goes on until the tower falls. Refused in any other battle, for a wave already reached (End battle is for that), and when it was sent in a battle that has ended. It taps nothing until the wave comes. |
| card preset | The game changes its card preset only with no battle in hand, so the tool never taps for it in one. The preset asked for is kept, and taken at the main menu (the Cards tab, then the preset's button, checked by its green edge) before the next battle the tool starts: that battle is started by HOME and BATTLE, not RETRY. With no battle in hand it is switched at once, from whatever screen out of a battle the game shows: each tab of the bottom bar, each page the Battle tab's buttons open (left by its "Tap To Return To Game"), and each box over them (closed by its X, found by its look) is known, and the game is left on its Battle tab. |
| Workshop preset | Since 2026-12-17. **It can spend coins**: the game asked 1.09B more than there were for Farm to Dissonant on 2026-12-17 ([driving.md](driving.md), "Workshop presets"). The Workshop preset is changed only with no battle in hand, as the cards are (the player's choice): asked for in a battle it is kept, and taken at the main menu before the next battle the tool starts (or when a run stops on the box a battle ended on); refused in a tournament's battle. With none in hand, it is switched at once: the main menu is looked at first, and a RESUME BATTLE there leaves it for the next battle; then the Workshop tab, and the preset's button, tapped only through the Workshop's guard and only when exactly one button shows the green edge of the one in use (the edge is checked again after, twice at most). With no capture the agent runs `towercollect --workshop-preset NAME`, one switch of either kind at a time, and no start meanwhile. Until the game writes its export again (every five minutes), the upgrades bought go by the levels the export keeps for the preset switched to. ([driving.md](driving.md), "Workshop presets".) |

**Notifications.** The phone is sent a push notification when a battle ends, when the
capture stops or is started again after a crash, when a battle is started without a preset it was asked for with (since 2026-12-23), when text recognition starts failing, and, since
2026-12-16, when the Mac is on battery at 25% and at 15%, and when a tournament waits for it to be plugged in. Since
2026-12-17 it is also told that the Mac sleeps, or is gone, with a capture running (below). The
app asks Android once whether it may show them. The agent leaves each in the account's `outbox`
and the Cloud Function sends it; one not taken within a minute is taken back. The log says so once,
and again when they get through, with how long they did not and the alerts that were lost; Live
says meanwhile how long alerts have not reached the phone. The function runs only while the
project has an open billing account: on 2026-12-11 the account was closed, and from 03:14 nothing
was sent (`firebase functions:log --only sendtophones` said "billing is disabled").

**Which alerts** (since 2026-12-21). A switch for each kind, on the Mac (Settings, Alerts) and on the phone (the account button): a battle
ended, the capture stopped or stuck, text recognition, battery and sleep, labs and speed-ups, tournaments, an idle tower. **Quiet hours**, by the Mac's
clock, hold back all but the capture's and the battery's, and those too where that is asked for. One choice serves every phone and the Mac's
own alerts. One held back is not told afterwards, and the widgets are brought up to date all the same. "The Mac has gone
quiet" is sent by the Cloud Function, which does not know of these, and always comes.

**The Mac asleep, or gone** (since 2026-12-17). A closed lid puts a Mac to sleep whatever keeps it awake, and
the farm with it: in the night of 2026-12-15 one stood for eight hours, and nothing said so. Nothing on the Mac can say
it at the time, so the database does: when the agent's line drops it writes `away: "lost"` by itself, and the Cloud
Function `macgone` looks again two minutes later. If a capture was running, the agent had not been stopped (it says
`quit` first), and the Mac is still away, the phone is told where the run was. A Mac asleep wakes for some
seconds every quarter of an hour, and its line drops each time: it is told again only once the run has gone on
twenty waves. When the Mac is awake again the tool says how long it slept (`slept`, five minutes or more), once for a
night of such sleeps, and the Mac app says it where the phone link is off. Start says, on battery, that a closed
lid stops the farm. The function needs deploying (`firebase deploy --only functions`, in `remote/firebase`).

**A speed-up about to end, and an idle tower** (since 2026-12-17). An hour before the first lab speed-up ends the phone is told,
with every other that ends in the ten hours after: the five of that day were to end between 22:10 and 05:46. One
bought again is told of again when its turn comes. And it is told once when no battle has been on in the game for a
quarter of an hour with no capture running, and Live says since when: on 2026-12-16 the tower stood from 06:59 to 11:35, and all
that was said was that the capture had stopped. Both go by the game's export, and only by a fresh one: an old one says that the game
is closed, or played on the phone. The Mac app says both where the phone link is off. Neither taps anything.

**A tournament open and not entered** (since 2026-12-17). The phone is told as it opens (Wednesdays and Saturdays, 00:00 UTC), and once more
four hours before its day is over, with the league, when it closes and where the farm stands. It is not told of one that the export says
is entered or has a result of, one asked for on Start, or one being played; nor by an export over an hour old, or written before
it opened. What has been told is kept in `tournament-told.json` beside `agent.log`, so an agent started again does not say it afresh. The Mac app says it
where the phone link is off. It taps nothing.

**Live battle.** While a run goes on, the battle in hand stays in the phone's notifications: its
wave, the coins it has earned and the coins an hour. From Android 17 it is a Live Update, on the
lock screen and with the wave in the status bar (`RunNotification.kt`); before that an ordinary
notification. Its wave is green while the run is captured, amber while it is paused, and red when
no new wave comes or the reader is failing. It makes no sound and has no buttons, so nothing in it
reaches the game; one swiped away stays away until the next battle.

**Widgets.** The app has four home-screen widgets (long-press the home screen, Widgets, TowerCollect
Remote). **Active run** shows the tier, the wave, the coins the battle has earned and the coins an
hour, or "No capture running". Where there is room the coins say "Earned" over them (since 2026-12-21). Its hexagon and border are green while the run is captured, amber
while it is paused, red when it is stuck (no new wave for a long while, or the reader failing),
and gray when its figures are more than fifteen minutes old. The hexagon's edge is a gauge: it
fills toward the best wave the history has for that tier. Made larger, the widget has room for
more. **Today and 7 days** has a tile for each: coins, cells, gems and the time captured, with
yesterday's coins under today's. **Recent battles** has a row for each of the last, up to six: how
near it came to the best wave on its tier, its coins, when it ended and how long it took. (Their numbers are drawn as pictures, `WidgetArt.kt`: Android takes no font of the app's
own in a widget's text.) "Today" is the Mac's own day, and a battle counts toward the
day it ended; the time captured leaves out any stretch of more than five minutes with nothing
recorded. The same totals head the app's History screen, with yesterday's.

**Game speed** is the one widget that reaches the game (it goes by halves to x6.0 and then "top", which is asked for as x6.5
and with the speed perk gives the game's most; since 2026-12-27 a − from that top, x6.1, is x6.0, and it has no + there). Its − and + change a number on the phone and
nothing else; a **Set** then appears, away from both, and that alone sends the speed to the Mac, as
the app's own does. It sends nothing for a number picked more than a minute before, on a locked
phone, or when the run has not been heard of for fifteen minutes; and it is not offered for the lock
screen. "asked x6.0" stands under the speed until the Mac has set it; "not sent" says the database
was not reached (nothing is kept to be sent later), and "not set" that the Mac could not, or has not
answered. With no room for the buttons it shows the speed alone. A widget works with the app closed,
out of reach of the page's sign-in, so the phone signs in for it once more, with the same Google
account: tap the widget, or the account button on Live (`SpeedLink.kt`), where it is turned off again
too. An account with a password alone has the speed to look at.

The figures come from the Mac, not from the phone asking: they are sent as a silent push
about once a minute while a capture runs, and at once when a battle starts or ends, the capture
stops, the run is paused or stuck, or its speed changes. Android may hold a push back while the phone sleeps, so each
says when its figures are from ("Wave at 14:32"), and a push that comes after a newer one is passed
over. Opening the app brings them up to date at once.

A command older than a minute when the agent sees it is refused: a tap must never fire long after
it was asked for. (The phone says when it was tapped: one it could not send until later is as old
as its tap.) Every command is answered (accepted, running, done, or failed and why), and the
app shows the answer.

Since 2026-12-14 three more things hold a command to that. It must say when it was tapped
(`askedAt`): the database's rules take no command without it, and the agent refuses one, since a
command queued on a phone that was cut off is stamped as new when the phone is back. Each command
the capture thread is to do goes to the tool with the time the agent gives it up (`notAfter`, three
minutes on): a command the tool only comes to after that is answered "too late" and not done. And
a step of the viewer (to another battle or run) is one of six names and nothing else: its name
goes to the tool as a command's, and `endBattle` asked for as a step was done unchecked. The
rules' change takes effect when they are deployed (`firebase deploy --only database`, in
`remote/firebase`).

**The Mac app.** The macOS build of `remote/app`: one window with the dashboard `./capture` draws,
in full. The run shown and a list of the others; the header (of a finished run or an earlier battle with what it earned, by the history; since 2026-12-28); THIS WAVE and TOTAL ENEMIES with the run's controls
(game speed, auto-restart, pause and resume, End battle and Stop capture, which ask first; under Upgrades, since 2026-12-25, why that
upgrade preset is the one in use, and a Perks row with the perks it bans and ranks and how the tool's setting of them went, as the
phone's Live has them under More controls: `upgradePresetWhy` and `perksSet` in the status, `upgradePresetPerks` in the catalog); the Overview, every view
of the seven groups and each view's own graphs; a wave's table (`d`); LAST WAVES and EVENTS; the run's
log with its filter and the agent's, in a drawer (`l`). With the agent not reached it says so, and that a capture's state is not known, and
keeps the last figures, dimmed, with when they were heard. The keys are the ones the terminal dashboard had
(`src/mac/keys.ts`, with that program's own tests kept in `keys.test.ts`), but for `q`, which stops nothing. With no capture
running the agent starts a viewer of past runs for it, so it opens on the newest run; `{` `}` and
History open any other. Its other screens are the phone's Start (⌘2, with Presets and, on the Mac alone, their editor) and History (⌘3), Upcoming (⌘4)
and Performance (⌘5), below, and **Settings** (⌘,; since 2026-12-21): the alerts, the phone link and why it is off if it is, the size of the
text, the permissions, and how the agent stands with its log. There too is which build the app, the agent and the tool are, and a line
where they are not all of one commit (since 2026-12-23; the phone says its own behind the account button). Its view, run and battle are
its own, apart from the phone's.

It finds the agent where the agent writes it listens (`ui.json`, beside `remote.sock`: a port on
127.0.0.1 and a token made at each start, readable by this user alone; a page of another origin is
refused). With no agent there it starts one, from `~/code/TowerCollect` (or the `repo` named in
`mac-app.json` beside `ui.json`, or `TOWER_REPO`), with a login shell's `PATH`. The agent it starts
is a process of the app's, so a capture the agent starts has the app's grants, not the terminal's:
Screen Recording, Accessibility, and leave to read the game's export, which is in the game's
container and so another app's data (Full Disk Access, or App Data where System Settings lists it;
macOS records a refusal without asking, and the capture then says the export cannot be read). Grant
them to TowerCollect once, and sign the app with one identity
(an Apple Development certificate, or a self-signed one) so that a rebuilt app keeps them. The
identity is named when the app is built, in `APPLE_SIGNING_IDENTITY`, and is in no file here. **Settings, Permissions** checks each of these
from the app itself, every two seconds while it shows, and opens System Settings at the right
pane; the app opens on it when a capture would be missing one, and Settings has a mark in the header while one is. It also checks that the agent is
this app's: an agent started in a terminal, or left running by a TowerCollect that has since quit
(a rebuilt app opened again), is responsible for itself, and its captures have none of the app's
grants whatever System Settings shows, so it offers to restart it here (a capture running goes
on). An entry an older build left can show as on and count for nothing: it clears the app's own
entries (`tccutil reset`) to be turned on again. Closing
the window hides it: the app, the agent and a capture go on. The menu bar item says how the run
stands, shows the window, and quits (the agent and a capture go on, and the app finds them again)
or stops the agent and quits. While the phone link is off the Mac app gives the phone's alerts
itself, in the Notification Center: a battle ended, the capture stopped, text recognition out and
back again (each once an outage, however often the tool is started again inside it, as on the phone).

**The upgrade presets' editor** (Start, Edit upgrade presets; since 2026-12-21; the Mac alone). `upgrade-presets.json` without a text editor: each
preset's buying list, put in order by its handle, by the arrow keys on it or by a number typed in; what is bought and how far (to a level, levels
gained, to the highest) and from which wave; the reason noted beside it; and the preset's own settings. Since 2026-12-24 its perks too: those never offered and Auto Pick's order,
dragged into place, with a line where the slots of today's labs end (by the newest export kept with a run). A preset can be copied and taken out. What the
editor does not know (the cards of a Dissonant run, a card swapped after Demon Mode, notes) is said and written back as it was.
- **Save** has the tool read the whole new file first (`--upgrades-plan`, which taps nothing). What it refuses is not saved, and its reason stands at the entry it
  is about. The file as it was goes to `out/presets-backup/`, and the new one takes its place in one step. A file changed by
  something else since it was opened is not written over: it is read again, or left. A capture that is running takes the saved presets up at its next battle (since 2026-12-27), as it does their perks and a Dissonant run's cards; the battle in hand is bought for as it was.
- **Try on a past battle** plays the list as it stands on a battle that was kept (`--upgrades-replay`, which taps nothing), and sets the levels it would have
  gained beside those the battle did. Not while a capture runs.

**Upcoming** (⌘4; since 2026-12-17). What comes next, in one place. **Coming up** is a list by the clock of the next seven days: when the
battle in hand ends as a rule, each lab done with what goes in its slot then and what it opens, the lab that follows where it is done in those
days too, each lab speed-up ending, and the tournaments that open, or the open one that closes and whether it has been entered. Before them, under
**Do now**, is each lab slot that stands idle, and a tournament open and not entered, and the screen's name in the header has a mark while one does. A battle's end is told by the wave it is at: how much longer the last
seven of its tier, kind and cards that fell to an enemy went on from there (`usualEnd`), the middle one, and nothing with under three to go
by. Beside and under it are the labs, the next moves and what opens next. An export over an hour old is said to be.

**Performance** (⌘5; since 2026-12-18; the Mac app alone). Like runs beside each other by the wave: is this kind of run getting
better, at which waves, and what was other in the tower when it did. The battles are chosen by kind (a tier's, a Dissonant run's by the tab
it goes without, a tournament's by its league), by tier and by the cards they were played with; each can be any. It opens on those like the
newest there is a line to draw of. Every battle that fits is taken, and one too short to draw is in the table at the foot.

- **The graphs by the wave.** Coins and cells an hour, the total health, the current health and the margin (the least the current health
  was, as a multiple of the total: some sixteen while Recovery Packages keep it past the maximum, and nought at the end). Every battle is a
  line, the oldest dim and the newest bright. An hour is of the stretch of some fifty waves that ends at the point, or of the run so far. The
  current health is the least it was in the stretch, or as last read in it. The two healths are on a scale of tens, with nought at its
  foot. The battle nearest the pointer is lit in all of them and says what it was played with; a click pins it (below), and a
  drag cuts every graph to the waves dragged over (Esc, or the button that names them, shows all). A row of the table at the foot opens its
  run in the History.
- **Why it changed** (since 2026-12-21). A battle pinned, by a click on its line or its dot, stays lit, and the perks that move each graph are
  marked on its line there. Beside it are its largest lasting jumps in the figure chosen: three stretches set against the three before,
  further apart than its stretches usually are. A jump picked, or a range dragged over (its first wave against its last), is split among its
  causes, and the parts add up to the difference. Below them is what else happened between the two, with no amount: the other perks, the
  in-run levels, the game's speed set, a card swapped, Demon Mode, Second Wind, Nuke (since 2026-12-26), a pause. Esc takes the waves away, and then the pin.
  Past battles are drawn in grey, and the newest and those picked in colour with their day at the line's end (since 2026-12-21).
- **Battle by battle.** The wave each reached (hollow: not seen to end), and its coins an hour, cells an hour or total health at one wave,
  chosen on a slider; it starts at the furthest wave that half of them got to.
- **What changed.** What was other from one of these battles to the next: the cards in use, the Workshop's levels, the relics, the labs,
  the weapons' stats and the modules worn, and since 2026-12-26 the bots in use, the guardian's chips and how far out the Extra
  Orbs are set (in the save's own measure: what it is in metres is not known). A battle's build is read from one export, the first the game wrote in it,
  so what is set during a battle shows from the next one. With one picked, the battles before it and those from it on are drawn in two colours, and the
  middle one of the five nearest on each side that got to the wave is set beside the other (three at least to a figure), with what else had
  changed between them. That is before and after, not cause.

**How a difference is split.** A figure is a product, so each cause is a factor, and its part of the difference is its share of the ratio's
logarithm (`remote/protocol/causes.ts`). What a perk or a level multiplies is TheTowerSDK's word, by the export kept in the battle.

| Graph | Its causes |
|---|---|
| Coins an hour | the game's speed, how fast the waves went by, the enemies killed a wave, the All Coin Bonuses and coin trade-off perks, the Coins / Kill Bonus upgrade, and, as "about", the Golden Tower Bonus perk and the enemies killed under Golden Tower and under Spotlight |
| Cells an hour | the speed and the waves, the elites the tier's spawn chances come to and those killed beside them, and the cells from each |
| Total health | the Max Health perks and the two trade-offs that take from it, the Health upgrade, Death Wave's bonus as the Health card said it |
| Current health | the same, the Max Recovery upgrade, and how full it was kept |
| Margin | the Max Recovery upgrade, and how full it was kept |

What none of them accounts for is a part of its own, "The rest". Three are worked out from the battle and are near, not exact: the Golden Tower
Bonus perk is taken to multiply the part of the coins STATS credits to Golden Tower, and the enemies killed under a weapon to move the coins by the
part credited to it. The game's rows of Coins overlap, and are not added up. A difference no larger than three in four of the battle's
stretches differ by, with what is known taken out, is said to be small: it may mean nothing. On the 27 battles past wave 3,000 of 2026-12-06 to
-21, the rest of a lasting jump was ×0.99 to ×1.02 in the total health and ×0.90 to ×1.32 in the coins, for eight in ten of them.

It is read from the run's own files by `causes.ts` as a battle is pinned: the app asks the agent for one battle, by its run and number
(`ask`, and its `answer`, on the Mac link), and an answer is kept until the battle has gone on. The battle in hand is read up to that
minute, so its line goes on past where the history has it. An agent started before 2026-12-21 does not answer, and the screen says so after 45 seconds.

The health by the wave is a battle's `health` in the history (`RunLibrary.swift` `healthByWave`, off `health.csv`, its suspect lines left
out). What each battle was played with is read by `builds.ts` from one copy of the export kept of it, the first the game wrote in it (the
copy made as a battle starts can be of the battle before). The agent runs it after `changes.ts`, as it starts and as a battle ends (some
twenty seconds at background priority, beside a capture, for the 171 battles of that day). Neither goes to the phones or leaves this Mac.

**Two runs side by side** (History, Compare with…; since 2026-12-21; the Mac alone). The run open and another picked from the list: their
figures with the difference, the coins, cells and health by the wave on graphs they share, and what was other in the cards, the Workshop, the relics, the labs and the
weapons (`builds.ts`). Of a run with several battles one is set beside the other's, the one that got furthest unless another is chosen.

**What is usual.** The dashboard sets coins an hour beside what battles of the same tier, kind and cards had come to at
the same wave; History sets a run beside those before it on its tier; and Start says what to expect. Each is the
middle one of the last seven (since 2026-12-17), or of as many as there are, so it goes with the farm as it earns more. A run with under
ten minutes of battle is left out, and so is one ended by hand (since 2026-12-21), unless there is no other. The best wave is of every run there is.

**All time.** The Mac app's History has a second view beside its runs (Runs, All time at its
top): all of them together by the day, for 14, 30 or 90 days or as far back as they go. It is for
three questions. What is the farm earning, and is that going up: the coins and the cells earned
each day, and the days shown together beside the same number of days before them. How much of
the time is it running, and when does it stop: the hours recorded each day, and each of the last
fourteen days hour by hour, filled where a capture was recording, with a tick where a recording
was started again. Is the tower getting stronger: coins per hour of battle each day (the rate,
with the stopped hours left out), and the wave each battle that fell to an enemy reached, by tier, with the
tier's best so far (one ended by hand is left out since 2026-12-21). Where a few days tower over the rest their bars are cut short, marked,
and have their figure over them (since 2026-12-21). The graphs by the day share one axis and one pointer, so a day that earned
little is seen at once to be one that was not recorded, or one that was and earned less.

**Tiers side by side** (in All time; since 2026-12-21). For each tier the middle one of its newest seven battles that fell to an enemy: the
wave, the coins and the cells an hour, when the last was, and what ended them. Usual battles alone, of ten minutes or more, from what was recorded: the
SDK's own ranking of tiers (`rankFarmingTiersFromSave`) put Tier 15 first that day at 21.7B coins an hour, where a battle there had made 0.26B. A
tier with under three battles is said to have too few to go by, and is not called best. Start names the best where another tier is chosen.

**What changed** (under All time's graphs; since 2026-12-17). What was raised in the account, by the day a battle first showed
it: labs done, cards, the weapons' stats, the Workshop's levels (a line to a tab), the best wave of a Dissonant run, and the coin
bonus's relics, themes, packs and enhancement. Its days are marked on the graph of coins per hour. It is for the
question the graph leaves open: the Tier 7 farm went from some 2B coins an hour to 7B between 2026-12-10 and -17, and
nothing said what had been bought meanwhile. `changes.ts` reads the first and the last copy of the export kept of each
battle (`exports/`); the agent runs it as it starts and as a battle ends (six seconds for the 230 copies of that day), and
its answer stays on this Mac. A level counts once it is over every one seen before, so a Workshop preset taken and put back is no
purchase. Beside a day stands what the farm earned an hour before and after it: the middle one of the five battles
nearest on each side (three at least) that got half as far as the tier's best. That is before and after, not cause.

A day's figures are what was earned in it (`remote/protocol/days.ts`, which the agent's totals
use too). A battle's course says what it had earned by when: the coins, and since 2026-12-14 the
cells, that the game's Battle Report gave at every fiftieth wave, with the seconds the battle had
run by the game's own clock. It is laid on the wall clock from the battle's start (its end less
the game's Real Time, so a battle a capture took over part-way begins when the game says it did),
and what was earned between two midnights is read off it. A battle with no course is taken to
have earned evenly; one whose course has no cells has them evenly, and the graph says how many
such battles there are. Gems are few and whole, and are the day's the battle was last seen in.
Hours recorded are a battle's time less the stretches with nothing recorded. On the runs of
2026-12-05 to -14 the days' coins and cells came to the battles' own to the last cell (362.46B and
294,959), and on the days recorded without a stop they were within one part in a hundred of what
the raw STATS passes add up to (which is a little under: what was earned before a folder's first
pass is not in them).

```bash
export APPLE_SIGNING_IDENTITY="Apple Development: <your name> (<id>)"   # security find-identity -v -p codesigning lists yours
cd remote/app && pnpm tauri build --bundles app      # src-tauri/target/release/bundle/macos/TowerCollect.app
pnpm --filter @towercollect/app dev:mac              # the same page in a browser, against a running agent (port 5185)
```

The Mac build's page may load its own files, talk to the app's own side and to the agent on this
Mac (`ws://127.0.0.1`), and nothing else (the content security policy in `tauri.macos.conf.json`;
the phone's build, which talks to Firebase, has none yet). What the agent prints when the app
starts it is kept in `agent-app.log` beside `agent.log`, 5 MB of it and one old copy. A page that
fails as it is drawn says so, with a button to load it again, in place of an empty window.

The page shown in a browser on the sample frames is `pnpm --filter @towercollect/app dev:fixture`
at `#scene=mac` (`mac-off`, `mac-failed`; `&tab=start`, `history`, `upcoming`, `performance`, `settings`; `&state=stalled` and the others of
`macStates` in `MacFixture.tsx`; `&edit=presets` for the editor).

**What the agent says.** One line to an event, in the Mac app's AGENT LOG, in the terminal it runs in and in
`~/Library/Application Support/towercollect/agent.log` (5 MB of it, and one old copy):

```
22:15:09   command   startRun {"tier":7,"upgrades":"Push"} from phone dm0n4
22:15:09   capture   starting ./capture --plain --upgrades Push --auto-start --tier 7
22:15:25   run       capturing: Tier 7, wave 1
22:16:02 ! command   endBattle from phone dm0n4 refused: sent 73 seconds ago: too old to act on
```

A `!` marks what went wrong. In a terminal it is in colour: what a phone did in cyan, the game and
the tool in green, the cloud in magenta, trouble in yellow (`NO_COLOR=1` for none; the file has
none). Everything a phone does is there (the app opened and left, the graphs
looked at, each command and how it ended), with the run's own news, the database lost and found,
and the alerts sent. A line said again within a minute is folded into one, with how often it was
said. `TOWER_REMOTE_VERBOSE=1` says more.

**Asleep.** The Mac is kept awake for as long as the agent runs, by macOS's own `caffeinate`
(`-ims`: the display may still go dark). Closing a laptop's lid puts it to sleep all the same.
`TOWER_REMOTE_ALLOW_SLEEP=1` leaves the Mac to sleep as it will.

**Stopping the agent.** From the Mac app's menu bar item, or Ctrl-C in the terminal it was started
in: Ctrl-C stops the capture the agent started, which saves what it has read, and then the agent. The game is left as it is. A second Ctrl-C leaves without waiting.
A capture started in a terminal of its own goes on, and so does any when the agent's terminal is
closed; the log says so.

**One tool at a time** has the agent's line. A capture takes it from a viewer of past runs; a second
capture, or a viewer left over, is left out and that is said in the log.

**Without the cloud.** `firebase emulators:start --only auth,database,functions` in
`remote/firebase`, `TOWER_REMOTE_EMULATOR=1 pnpm agent --login`, and `pnpm --filter @towercollect/app dev:emulator` run the
whole chain on this Mac; `towercollect --replay <run> --remote` gives it a run to show.
`pnpm --filter @towercollect/app dev:fixture` shows the app alone, from the dashboard's test frames.
The page's address chooses the state it is shown in (`#scene=paused&tab=presets`; the scenes are in
`src/fixtureScenes.ts`), and an app built with `VITE_FIXTURE=1` is the same sample on a phone or
an emulator.
