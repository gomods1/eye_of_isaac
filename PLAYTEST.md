# PLAYTEST

## Session 1 (2026-12-06), sighted pass with the harness

Build: game 26934614 / REPENTOGON 1.1.3a / IsaacAccess 0.2.0. Save: File 1.

- Title -> File select -> Main menu -> Character select (walked the whole wheel) -> Challenges ->
  Options (all rows) -> Controller select -> Key config (all rows). Screens and indices recorded in
  SCREENS.md. Unlock requirements transcribed from `charreq_sheet.png`, `0046_eve.png`.
- Continued run (Basement I): HUD keys, scan, walking to a door took four tries with screenshots:
  direction words alone are not enough to line up with a door (needs guidance, ROADMAP M2).
- Entered a room with a Pooter and a fly; the fly that killed the player was not counted as an enemy
  (classification bug, the DebugDump on room entry was added to catch it next time); scan revealed a
  hidden secret room door (fixed: secret doors only once open).
- New run: treasure room, Teleport 2.0 banner spoken, F12 invincibility, 4 flies, room cleared spoken.
- Pause menu indices verified; Ctrl+arrows pinned.

## Coverage map

| Row | Screenshot | Speech | Verdict |
|---|---|---|---|
| Title / File select / Main menu | 0004, 0006, 0007 | yes | ok |
| Character select normal page | 0015, charreq_sheet | yes | ok (stats missing) |
| Challenges | 0047 | yes | locked handling added, recheck |
| Options | 0048, opt_sheet, 0065 | rows logged | values recheck after change |
| Pause | 0083 | yes | ok |
| Death screen | 0079 | none (before fix) | recheck |
| Treasure room pickup | 0080 | yes | ok |

## Session 2 (2026-12-06), sighted checks + first blindfold bot

Build: game 26934614 / REPENTOGON 1.1.3a / IsaacAccess 0.2.0 (dev). Tools: `tools/playtest/bot.py`.

- Key config labels and columns (0084_kc_col), controller select.
- Spanish (options.ini Language=4, restored afterwards): every screen and the run spoke Spanish; UTF-8
  verified in speechhost.log (0091, 0092).
- Blindfold bot (speech only): start room -> door up (2 moves), -> item pedestal (2 moves, "Arrived",
  item picked up), curse room entered and died to Spiders ("Killed by Spider"), Gusher room fought from
  scan output (8 -> 2 Gushers) and died ("Killed by Gusher").
- Findings fixed: scan put doors/coins before enemies; damage spam with no health lost; door
  "Arrived" after the room announcement; alignment tick repeating inside the band; boss threshold off
  by one band; enemy count repeating; Options.Language is a string; key config columns inverted;
  "1 casillas y media".
- Open: the bot cannot chase enemies (it only shoots); route of more than one room not yet followed.

| Row | Screenshot | Speech | Verdict |
|---|---|---|---|
| Key config | 0084 | "Walk Up. default column" | ok |
| Death screen (natural) | - | "Killed by Spider in Basement I" | ok |
| Spanish menus and run | 0091, 0092 | yes | ok |
| Sacrifice room spikes | 0088 | "Spikes, 2 tiles up" + hazard cues | ok |
| Guidance to door / item | 0087 | bot transcript | ok |
| Boss health | 0095, 0096 | "Monstro below 75 percent" | ok |

## Session 4 (2026-12-12), full pass with the dev command channel

Build: game 26934614 / REPENTOGON 1.1.3a / IsaacAccess 0.2.0 (dev). Input on this machine: OS-sent
Enter and arrow keys never reach the game (seen twice by a low-level hook, probably re-sent by the
screen reader or another hook); letters, Space and Esc work. The mod's dev channel (`isaac.py dev`,
`isaac.py k`) feeds virtual keys through the mod instead. Screenshots in `shots/20261212/`.

- Intro: Enter does not skip it, Escape does; the mod now says "Cutscene. Escape skips."
- Character select -> new run; Basement I: treasure room behind four fires (guidance: "In the way:
  Fire, shoot it", then "The way is open"), item picked up by the bot from speech alone.
- Fight with 2 Fatty, 2 Attack Fly, Moter: the bot died (it only shoots along its axis); room line
  now groups enemies and names the nearest one.
- Boss Dingle: thresholds 75/50/25, drops and trapdoor appeared (no "defeated" line yet: added
  afterwards and heard on Mom); trapdoor to Basement II (the floor transition no longer says
  "Cutscene").
- Shop: bought a sack; the coin count and the sack's drops are now spoken (they were lost behind
  the bot's own readouts: messages no longer age while the reader is busy, and the "Appeared" line
  is built when spoken).
- Miniboss Sloth ("Isaac VS Sloth"); room line waits for the room's first update (positions were
  wrong after a teleport).
- Secret room: L said "gap that may hold a secret room: left, up wall"; G -> "Wall to bomb", "At the
  wall, place a bomb with E", bomb -> "Door left to Secret room, open".
- Pill, card (on a rock: "Rock in the way, bomb it"), trinket, Yum Heart charge and use.
- Devil room deals ("costs 1 heart container"); unlock notice (Magdalene).
- Depths II: Mom killed the player once with a stomp ("Killed by Gusher" was wrong: fixed to the
  damage source); "Stomp, move!" now warns; Mom defeated -> "You won the run! The epilogue plays..."
  -> title screen. Second kill: devil room door, boss rush door, trapdoor all in the scan.
- Options rows 14-16 value names; character marks and streak.

| Row | Screenshot | Speech | Verdict |
|---|---|---|---|
| Treasure room with fires | 0013 | "In the way: Fire... Shoot it", "The way is open" | ok |
| Boss Dingle | 0017-0021 | thresholds, appeared | ok |
| Floor transition | 0022 | (silent wipe), "Basement II" | ok after fix |
| Shop purchase | 0023 | "4 coins", "Appeared: Battery..., Penny..." | ok after fix |
| Secret room | 0027 | hint, wall target, new door | ok |
| Mom stomp / death | 0029 | "Stomp, move!", "Killed by ..." | ok after fix |
| Ending | 0032-0033 | won line, title screen | ok |

## Session 5 (2026-12-13), REPENTOGON change log

- Before: Tab on the title screen opened REPENTOGON's change log and the mod said only "Menu 0"
  (speech.log). Screenshot `shots/20261213/0002_changelog_windowed.png`: a paper titled "Change
  Log" with page arrows, the version heading and its notes.
- After (OS Tab/Left/Right/Esc, virtual Down/End/Home/F1): "REPENTOGON change log", "v1.1.3a, page
  1 of 48"; Down reads "Fixes:", then the line; "Last item" + the line again at the end; Right "v1.1.3,
  page 2 of 48"; End/Home; Left back to page 1, Left again "First page"; page 47 -> Right "v1.0.1,
  page 48 of 48" -> Right "Last page"; F1 "Help, change log, 4 entries"; Left under help is announced
  after F1 closes it ("v1.0.2, page 47 of 48"); Tab or Esc under help close both ("Help closed",
  title line); Esc closes the change log.
- Harness: the dev virtual keys do not reach REPENTOGON's Lua menus (they read
  `Input.IsActionTriggered`, which never passes through MC_INPUT_ACTION); OS Tab, Left, Right and Esc
  did reach the game this session.


## Session 6 (2026-12-13), descriptions, tutorial, help, menu

Screenshots `shots/20261213/0014`-`0021`. Dev virtual keys for the mod's keys; OS Space/Esc for
the game's menus.

| Row | Screenshot | Speech | Verdict |
|---|---|---|---|
| Intro at 7 s | 0014 | "From here on the story is drawn in pencil. Isaac, a small boy, stands next to his mom..." | ok |
| Intro at 70 s | 0015 | "Mom slams Isaac's door shut. He lies on the floor inside, alone." | ok |
| Title + tutorial | - | title line names Shift+F1; tutorial chapters, Left back to heading, End, F2, Esc | ok |
| Main menu entries | - | Options, Isaac Access settings, Isaac Access tutorial, Last item; Up back to Options; Enter opens | ok |
| Down on Stats | - | stays (virtual Down); real race not reproducible here | logic ok |
| First room | 0018 | "Basement I. Start room, clear. Doors: up to the Sacrifice room; right; down" + floor controls | ok |
| Shop | 0019 | "Shop. One door: left, where you came in. For sale: Sack, 7 coins, 4 tiles right; ..." | ok |
| G in the shop | - | "Sack, 7 coins, 4 tiles right. Opens into a few random pickups..."; Ctrl+Up kind and price | ok |
| Enemy room | 0020 | "Room. 1 enemy: Fly, 6 tiles right. Doors: right; left, where you came in" | ok |
| Groups (L) | - | "6 enemies: Fly, right next to you; 3 Attack Flies, the nearest 5 tiles right; 2 Frowning Gapers..." | ok |
| F1 in a run | - | 5 sections, Left/Right jumps, "Last section" | ok |
| Beacon | - | CUES beacon=10 in 5 s while guiding | fires |
| Epilogue (Movies) | 0021 | opening + 14 lines; at 21 s "Mom stands over him. On a shelf above her are a Bible and a vase." | ok |

## Session 7 (2026-12-13), gamepad (virtual pad)

The harness's virtual pad (`k pad_r3+pad_up`) is seen by the mod only. No real pad connected.

| Row | Speech / log | Verdict |
|---|---|---|
| Bridge actionbuttons, controller 0 | 0=65/-1 ... 11=341/-1 ... 30=342/-1 (matches inputconfigs_rgon.dat) | ok |
| First pad press | "Gamepad: Virtual pad. Hold the right stick button for Isaac Access, and press both stick buttons for help." | ok |
| Right stick tap on the main menu | "Continue" repeated | ok |
| Both stick buttons | help opens on "Gamepad"; D-pad reads; B closes ("Help closed", "Continue") | ok |
| D-pad down past Options | "Isaac Access settings", "Isaac Access tutorial"; A opens settings; RB = last; B closes | ok |
| In a run, left stick + Y/X/RB/LB/LT | health, coins, items, stats, location | ok |
| In a run, right stick + RB/RT/LT | next target, where, scan | ok |
| Left stick + B twice | "Cues off", "Cues on" | ok |
| Suppression (made-up bindings) | right stick + RB holds back action 10 only; left stick + A holds back 7 and 14; D-pad alone nothing | ok |
| Pad floor line (made-up bindings) | "...shown with your gamepad's buttons. Move: left stick or D-pad; Attack: right stick or the face buttons; Bomb: LB; Item: RT." | wording ok |
