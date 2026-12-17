# STATUS

## Session 8 (2026-12-17): installer and release workflow

User request: an exe that installs everything, the REPENTOGON launcher included, and a release workflow,
built on `../installer`.

- Installer: `IsaacAccessibilityInstaller.exe` (CLAUDE.md "Installer and releases"). Asks before turning
  Lua debug on; refuses a game that is not Repentance+ or is running.
- `tools/package.py` and `.github/workflows/release.yml`. README rewritten for players, with the gamepad.
- Verified on a separate copy of the game: the launcher's first start (no wizard, REPENTOGON 1.1.3a
  installed, mod speaking, release build, no errors in the log); the installer's window: No changes
  nothing, Install from file, both shortcuts, the last dialog, Uninstall (Lua debug off again).
- Released: v0.3.0 at gomods1/eye_of_isaac (first public release). The published installer was downloaded and
  used on a clean game copy: install from GitHub, Start the game (REPENTOGON installed, mod speaking after
  24 s), uninstall. The files GitHub builds also speak in the real install.
- Not verified: the Visual C++ runtime step (this PC has it), Steam's launch options line.
- Renamed for players from Isaac Access to The Eye of Isaac, in all 8 languages, the game's mod list, the
  installer and the shortcuts. `IsaacAccess` stays as the internal name (CLAUDE.md, top).

## Session 7 (2026-12-13): gamepad support

User request: if the game supports gamepads, add gamepad support so that every important mod
action is on buttons the game does not already use.

- Isaac supports pads (XInput, DirectInput, Steam Input; device remap tables for Xbox,
  DualSense, Switch Pro...). Button codes and the binding query: PATCH_TARGETS.md "Gamepad".
- Bridge 0.3.0: `actionbuttons(action, controller)` calls the game's own
  InputManager::GetActionButtons. Verified in game on controller 0 (keyboard): every action's
  binding matches inputconfigs_rgon.dat.
- `scripts/gamepad.lua`: the two stick buttons are layers. Right stick button held =
  getting around (D-pad review lists, RB/LB targets, RT where, LT scan, View map room); left
  stick button held = information during play (Y health, X coins bombs keys, RB items, LB
  stats, RT boss, LT location, A previous map room, B sounds). Tap = repeat, both = help.
  Mod lists (help, tutorial, settings): D-pad, A, B, LB/RB. Game menus: D-pad/A/B also reach
  the mod (Down past Options opens the mod's entries). On first use: "Gamepad: <name>. Hold the
  right stick button..."; if the player bound a stick button to a game action, it says so.
- Suppression: a pad button pressed for the mod holds back only the game actions bound to it
  (from GetActionButtons) until released; the main menu mask and the pause pin cover held
  layers. Walking on the stick is never held back.
- Help: a Gamepad section in playing, menus and pause help, with the pad's own button names
  (Xbox, PlayStation 4/5, Switch, from the device name); help opens on it when the pad was used
  last. Tutorial chapter 11. Setting "Gamepad support" (on). First-room controls line names the
  pad's bound buttons when player 1 plays on the pad.
- Verified in game with the harness's virtual pad (mod side only): tap repeat, layers and every
  chord in a run, help open/browse/close, main menu entries, settings, suppression decisions
  with a made-up binding table, the pad floor line's wording.
- Not verified (needs a real pad, the user's Xbox controller was off): the game's default pad
  bindings (are the stick buttons free?), real suppression, device names, PlayStation/Switch.

## Session 6 (2026-12-13): descriptions, tutorial, help, menu fix, beacon

User report (one message): rooms should be described on entry (doors, fires, traps, enemies,
with directions, naturally worded); help entries were huge blocks on one line; Down on the main
menu skipped Options; the beacons sounded like retro beeps; no tutorial or story, "thrown into the
run"; shop wares (sack, Fanny Pack) did not say what they do. Later: the tutorial should teach the
mod too; cutscenes need scene descriptions; outside English the story should be subtitled.

Done and verified in game (English, session 6 screenshots 0014-0021):
- Room description on entry (gameplay.lua `describeRoom`): room type, enemies grouped with English
  plurals and the nearest one's direction ("3 Attack Flies, the nearest 5 tiles right"), doors with
  the one you came in by last, wares for sale / deals / items / pickups, machines, the way down,
  hazards grouped (fires, spikes), obstacles in calm rooms. L reads the same with the floor and
  secret hints. Setting "Describe rooms in detail" (off = old summary). Shop and enemy room
  checked against screenshots.
- The game's only tutorial, the controls drawn on the first room's floor, is read on arrival with
  the character's own words (controls.anm2 frame per PlayerType; Forgotten Switch, J&E Hold,
  tainted verbs). Screenshot 0018 matches.
- Intro and epilogue scene descriptions (scenes.lua): 26 + 14 lines written from frames rendered
  with tools/anm2render.py, timed to the scene changes; time advances only while frames are drawn.
  Outside English the mod also retells the narrated story at the subtitle times (the narrator is
  English in every language; the translated .srt subtitles are in packed archives Lua cannot
  read). The narrator is music track 100/101 ("Intro Voiceover"): with Music under 3 of 10 the
  opening line says so (this machine: Music 1 of 10). Verified: intro at 7 s and 70 s, epilogue
  (from the Movies menu) at 21 s. Setting "Describe cutscenes".
- G says what a target does: the item's own quote ("Mom's Bottle of Pills, 10 coins... Reusable
  pill generator"), what a sack, chest, heart, key, bomb or battery kind does, what a machine is
  for. Ctrl+Up adds the item kind (active with charges / passive / familiar) and price vs coins.
- Help (F1) rewritten as short entries in sections (Left/Right jump sections, F2 repeats);
  tutorial (Shift+F1 anywhere, or the main menu entry below Isaac Access settings): 10 chapters
  teaching the game and the mod. Text checked against the humanizer rules.
- Main menu Down fix: Down on Stats no longer jumps past Options (the game moves its selection
  before the mod polls; the mod now needs Options selected on the previous frame). Logic tested
  with virtual keys; the real race needs a human keyboard (OS arrows do not reach the game here).
- Beacon and arrival cues re-rendered with genny-reloaded (kalimba + soft rim; kalimba arpeggio):
  CUES.md. Beacon fires during guidance (counted); not yet heard by the user.
- Doors to ordinary rooms no longer say "to Room".
- New strings in all 8 languages (es, fr, de, ru, jp, kr, zh by translation agents; 905 keys each, placeholders checked). Spanish heard in game: the intro adds the retold story ("Isaac y su madre vivían solos..."). Agents flagged their own wording for the tainted floor verbs (Phase, Kill, Repent, Hold).

Not verified: the real-keyboard Down race on the main menu; the epilogue video and credits lines (timed after the drawings);
tainted characters' floor drawings; the new sounds by ear.

## Session 5b (2026-12-13): pause menu Options

- User report: Options read nothing and sliders could not be changed. The log showed Options
  opened from the **pause menu** (PauseMenuStates.OPTIONS, state 2), which pause.lua ignored.
  The main menu's Options did read (verified again with real keys).
- Fix: `Menus.ReadOptionRow(inPause)` is shared by both lists. The pause list has 16 rows
  (screenshots): 0 "Change controller" (opens "Select a controller! Press any button on the
  controller you would like to use"; a keyboard key closes it and picks the keyboard), 1..15 as
  in the main menu, no online rows. Confirm on row 0 speaks that prompt; the next confirm reads
  the row again.
- Left/Right on a slider or choice now says only the new value ("5 of 10", "on"), in both lists.
- The pause options list reads the keyboard directly: Ctrl+Left toggled Fullscreen. While Ctrl
  or F1 help is held, pause.lua puts back the row and value from the frame before.
- Verified in game (English): walk, sliders, Fullscreen, Ctrl+arrows (no change), controller
  prompt, back to "Paused, Options"; main menu value-only speech. 3 new keys (637 each).
- The test changed and then restored SFX/Music/Map opacity/Fullscreen/Rumble (options.ini checked).

## Session 5 (2026-12-13)

- REPENTOGON change log (Tab on the title screen; was read as "Menu 0"): `scripts/changelog.lua`.
  Says "REPENTOGON change log" and "v1.1.3a, page 1 of 48"; Up/Down read the page line by line
  (bullets and REPENTOGON's /newline/ markers removed), Home/End jump; Left/Right are the game's
  page turns, followed through the script's own `CurrentPage` (an upvalue of
  `ChangeLog.MenuRender`); "First page" / "Last page" at the ends; F1 has a change log help
  context. The title line now says "Tab for the REPENTOGON change log". 11 new string keys in
  all 8 languages (634 each). Verified in game (English).
- Known limit: REPENTOGON's change log reads its keys inside MC_MAIN_MENU_RENDER, where its menu
  input mask is off, so the mod cannot hold keys back from it. Under F1 help, Escape or Tab also
  closes the change log (help closes with it and the title is announced; help text says so), and
  Left/Right still turn its pages (announced when help closes).
- The game was left in fullscreen (it was; screenshots are black in fullscreen: switch with
  `dev "lua Options.Fullscreen = false"` to take them, then back).

## Current state (2026-12-12, session 4)

Game: Repentance+ Steam build 26934614, `isaac-ng.exe` v1.9.7.12 under REPENTOGON 1.1.3a (Lua 5.4.6).
Mod: IsaacAccess 0.2.0 (dev build, `Dev = true`), bridge 0.2.1, Prism 0.18.4, miniaudio 0.11.26.
Test file: File 1. Saves backed up before this session in `saves_backup/20261212_before/` (Steam
cloud files and options.ini). This session unlocked Magdalene (and Challenge 5) on File 1 to test
the unlock notice, and won one run (win streak 1); restore the backup to undo.
All 8 language tables: 623 keys each, parity checked.

Done and verified in the running game this session (PLAYTEST.md session 4):
- Cutscenes: "Cutscene. Escape skips." (intro; MC_PRE_RENDER fallback when nothing else renders);
  silent during floor transitions; the title is re-announced afterwards.
- Floors: the floor name starts the first room line ("Depths II. Start room, clear").
- Rooms: start room named; enemies grouped by kind with the nearest one's direction; pickups,
  machines and trapdoors counted; L lists every door ("down to Curse room, spiked") and secret room
  hints from minimap gaps (only known rooms; the real secret room was found and opened).
- Guidance: Dijkstra over the collision grid through clearable obstacles; "In the way: Rock...
  Bomb it" / "Shoot it" / key blocks; "The way is open"; a pickup lying on a rock; walls to bomb as
  targets ("At the wall. Place a bomb with E"); pickups that stay on the floor say why (health full,
  not enough coins); route steps are part of the room line.
- Room cursor (Shift+arrows, Shift+Home, Shift+Enter).
- Pickup names for every heart, coin, key, bomb, battery, sack, chest, pill (colour, horse pill,
  identified effect), card back (tarot, suit, rune; special cards by name); machines and beggars.
- Events: "Now holding" (card, pill), trinket picked up, "charged" and "not charged" on Space, boss
  "defeated" (parts named after the boss: Mom's foot is Mom), coins after a purchase, drops built
  at speaking time, "Killed by" from the real damage source (Mom's foot, spikes, explosion...).
- Speech: no pacing. Channel messages go to the screen reader on the next frame (highest priority,
  then oldest) and the screen reader queues them. Running totals (coins/bombs/keys, enemies left,
  health gained, drops "Appeared", pocket, trinket, boss thresholds) merge bursts: the first goes at
  once, later ones on that key within 0.7 s collapse into the newest (verified: "1 coin", "4
  coins"). The user's call
  (2026-12-12): no speech-time estimate (16 chars/s was too slow) and no "is speaking" query (most
  screen readers do not report it). The speech-rate setting is gone. This replaces START_HERE
  13.8's estimate-and-pace advice for this mod.
- Combat: "Stomp, move!" plus a hazard cue at the landing spot (Mom); tear steering assist (opt-in);
  lit bombs are hazards (3 tiles).
- Victory: "You won the run!" with the ending described from cutscenes.xml notes when it has no
  narration; unlock notices; title screen after the ending.
- Menus: character select completion marks and win/losing streak; Options value names for bullet
  visibility, J&E controls and the multiplayer HUD (from the menu's sprite sheet).
- V key: stats. Dev: undeclared global reads/writes from the mod's files are logged ("GLOBAL").

Written but not yet seen in game: Satan's foot stomp, Curse of the Unknown health, laser and creep
warnings, online guard, recovery when the screen reader starts after the game.

Dev harness (Dev builds only): `scripts/devcmd.lua` polls `<mod>/devcmd.txt`; `isaac.py dev
"<line>"` runs console commands (`con`), Lua (`lua`), a state dump (`state`) or virtual keys (`key`);
`isaac.py k <steps>` sends virtual keys. `tools/playtest/bot.py` uses virtual keys. Hot reload:
`isaac.py dev "con luamod IsaacAccess"`.

## Next steps

1. Listening session with the user (new beacon and arrival sounds, cues incl. aim ping, stomp;
   tear steering feel); user check of room descriptions, help and tutorial wording.
2. Scene descriptions for the video endings (gfx/cutscenes/*.ogv, ffmpeg is installed) and the
   final.anm2 / Mother ending; credits.
3. Gamepad: a session with the user's Xbox controller (PAD bindings line in the log, chords,
   suppression in a fight, help); adjust the layout if the game uses a stick button.
4. More boss telegraphs (Monstro's landing, Mom's hands at the doors, Satan, Mega Satan, It Lives,
   Hush, Delirium, Mother, the Beast); champion enemies.
5. Special characters (Jacob and Esau, Forgotten, Lilith, Keeper), tainted characters and the
   crafting bag; the Mines escape sequence; later chapters and final bosses; Greed mode.
6. Daily run, special seeds, seed entry, tainted page, bestiary entry names, run summary, the
   "Continue" widget, delete-file flow.
7. Native speakers to check the 6 agent translations.
