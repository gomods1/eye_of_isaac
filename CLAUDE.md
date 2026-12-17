# The Eye of Isaac: screen reader accessibility for The Binding of Isaac: Repentance+

Players see the name "The Eye of Isaac" (repository gomods1/eye_of_isaac; renamed from Isaac Access on
2026-12-17). `IsaacAccess` stays as the internal name: the mod folder, the Lua global, the bridge, the
logs and the saved settings (`data/isaacaccess`). The name is not translated in any language.

Read `STATUS.md` first, then `ROADMAP.md`. The playbook is `docs/START_HERE.md` plus
`docs/template_roguelike.md` (runs, items, meta progression) and `docs/template_shooter.md`
(real-time action: cues, threat awareness, speech timing). Isaac is a real-time top-down twin-stick
shooter roguelike, so both templates apply; where they disagree, the shooter template wins for
moment-to-moment play and the roguelike template for runs and menus.

## Reconnaissance (2026-12-06, session 1)

| Question | Answer |
|---|---|
| Game | The Binding of Isaac: Repentance+ (Steam app 250900), build 26934614. Install `S:\steam\steamapps\common\The Binding of Isaac Rebirth` |
| Engine | Custom native C++ engine, OpenGL (GLFW window class `GLFW30`), OpenAL audio. 32-bit (`isaac-ng.exe` machine 0x14C) |
| Extender | **REPENTOGON** 1.1.3a (auto-updated by its launcher; was 1.1.2g). Lives in `<game>\Repentogon\` (a copy of the game with REPENTOGON injected). Started by `REPENTOGONLauncher\REPENTOGONLauncher.exe`, which validates the vanilla install first and injects `zhlLoader.dll`. "DONT RUN THE EXE DIRECTLY" |
| Lua | REPENTOGON 1.1.3a runs **Lua 5.4.6** inside a DLL still named `Lua5.3.3r.dll`. The bridge links no Lua library: it resolves 7 core functions from the loaded module at `luaopen` time |
| Mod loading | Lua mod in `<game>\mods\IsaacAccess\` (metadata.xml + main.lua). `--luadebug` (launcher ini `[Vanilla] LuaDebug = 1`) enables `package.loadlib`, `io`, `debug` |
| Speech | x64 Prism cannot load in the 32-bit game: `bridge/isaacaccess_bridge.dll` (x86 Lua C module) spawns `bridge/SpeechHost.exe` (x64, Prism + miniaudio) and writes lines to `\\.\pipe\IsaacAccess-<pid>` from a background thread |
| UI | Menus drawn as sprites (text is in images, not strings). Keyboard navigable (tier A). REPENTOGON exposes every menu's selection (`MenuManager`, `MainMenu`, `CharacterMenu`, `OptionsMenu`, `PauseMenu`...). Labels for index-based menus are hand-mapped from screenshots |
| Strings | `resources/stringtable.sta` (XML) with categories Players, Items, PocketItems, Entities, Stages, Curses, Minibosses, Default (INPUT_* labels), RunStatus (rich presence, not room names). Read at runtime with `Isaac.GetString(category, key)`; data files store "#KEY" |
| Languages | 8: English 0, Japanese 2, French 3, Spanish 4, German 5, Russian 10, Korean 11, Chinese 13 (`Options.Language`) |
| Game accessibility | None relevant for blind players (no narration, no audio cues) |
| Online | Repentance+ has online co-op (EOSSDK). REPENTOGON ships `onlinestub.lua`; online menus are announced as unsupported. **TODO**: detect an online session in game and go inert (rule 25) |
| Anti-cheat | None |

### Default keyboard bindings (Key Config screen, verified 2026-12-06)

Walk W/A/S/D, shoot arrows, bomb E, active item Space, pill/card Q, drop **Left Ctrl**, map Tab,
emote Left Alt, fullscreen F, restart R (hold), mute M, pause P (and Esc), menu confirm Enter,
REPENTOGON changelog Tab on the title screen. Mods list: Tab on the main menu.

### Mod keys

| Key | Action |
|---|---|
| Ctrl+Up / Ctrl+Down | Review buffer: deeper / back toward the top (focused item's details after focusing) |
| Ctrl+Left / Ctrl+Right | Switch buffer (Focus, Events, Room) |
| F2 | Repeat focused menu item (menus) or the last spoken line (in a run) |
| H / C / I / L / V | In a run: health / coins, bombs, keys / items / location (floor, room, every door, secret room hints from minimap gaps) / stats |
| B | Boss health (the boss bar); crossing 75/50/25 % is also announced |
| Z | Scan the room: enemies first, then hazards, then the rest; nearest first; plays each one's cue |
| G / Shift+G | Next / previous guidance target in the room (doors, items, pickups, machines, trapdoors, walls to bomb); beacon at the next path point, alignment tick on its centre lines, "Arrived"; obstacles in the way named with what clears them |
| Shift+arrows / Shift+Home / Shift+Enter | Room cursor: move one tile and hear what is there / back to the player / guide to the cursor tile |
| Space (observed, not taken) | If the active item lacks charge, "X not charged: n of m" |
| T | Where is my target (half-tile precision within 3 tiles) |
| J / Shift+J | Map: cycle the rooms the minimap shows; choosing one starts a route (guidance re-targets the right door in every room) |
| F3 | Silence or restore cues (momentary, not saved) |
| F1 | Help for the current context (menus, run, pause, settings, change log): short entries in sections; Up/Down entries, Left/Right sections |
| Shift+F1 | The Eye of Isaac tutorial (how the game plays and how to use the mod, 10 chapters); also on the main menu below the settings entry |
| Gamepad | Right stick button held: D-pad = Ctrl+arrows, RB/LB = G/Shift+G, RT = T, LT = Z, View = J. Left stick button held (playing): Y = H, X = C, RB = I, LB = V, RT = B, LT = L, A = Shift+J, B = F3. Tap a stick button = F2, both = F1. Mod lists: D-pad, A = Enter, B = Escape, LB/RB = Home/End. Menus: D-pad/A/B also reach the mod as arrows/Enter/Escape |
| F9 / F10 / F11 / F12 | **Dev only** (`IsaacAccess.Dev`): spawn Monstro / spawn an item / die / toggle `debug 3` invincibility |

Ctrl is also the game's Drop key: `input.lua` holds Drop back while Ctrl is down and replays a tap
if Ctrl is released with no mod combo, or passes Drop through if Ctrl is held alone > 350 ms.

## Coordinates and spatial mapping (verified in game 2026-12-06)

Room coordinates are screen aligned: x right, **y down**; one grid tile = 40 units. Directions are
spoken in screen terms (up = toward the top wall), 8 sectors. Cue mapping (rule 21, CUES.md): pan =
horizontal offset, pitch and repetition = closeness, muffled = the thing is below the player.

## Architecture

```
native/bridge/isaacaccess_bridge.c   x86 Lua C module: start/send/status/isforeground/shutdown/actionbuttons
native/speechhost/speechhost.c       x64: Prism speech + miniaudio cues, line protocol (see file header)
native/build.cmd                     MSVC (vswhere) build of both -> mod/IsaacAccess/bridge/
mod/IsaacAccess/main.lua             startup order, callbacks, key layers
mod/IsaacAccess/scripts/
  log.lua safe.lua                   logging (log.txt + IsaacAccess.log/speech.log/events.log), fault-isolated callbacks
  loc.lua lang/en.lua                mod strings (one table per language; "_one" singular variants)
  gamestrings.lua                    the game's own localized strings ("#KEY")
  text.lua speech.lua                cleanup pipeline; Say / SayEvent / Channel (sent next frame by priority, no pacing) / Cue
  buffers.lua input.lua              review buffers; key polling, layers, suppression, menu input mask
  menus.lua pause.lua                main menu screens; pause screen
  changelog.lua                      REPENTOGON change log (Tab on the title): line cursor, page follow
  spatial.lua world.lua gameplay.lua directions; room readers (entities, pickups, doors, grid, hazards); run play, HUD keys, scan, cues, sensors
  guidance.lua map.lua               G/T targets, path, beacon, alignment ticks; J floor map and routes
  combat.lua                         aim cue, laser/creep/charge/stomp warnings, aim assist, tear steering, slow motion
  roomcursor.lua                     Shift+arrows tile cursor
  devcmd.lua                         dev: command file channel (console, Lua, state dump, virtual keys)
  settings.lua help.lua              settings screen (main menu: Down from Options), mod SaveData; F1 help and the tutorial
  gamepad.lua                        pad buttons -> the mod's key events (stick-button layers), suppression by the game's own bindings
  scenes.lua                         timed scene descriptions of the intro and the epilogue (and a retelling outside English)
  lang/*.lua                         en es fr de ru jp kr zh (all 8 game languages; es verified in game,
                                     the others written by translation agents, checked by loccheck only)
  probe.lua                          dev: dumps the live API to api_dump*.txt (copied to docs/api/)
mod/IsaacAccess/bridge/cues/*.wav    generated with genny-reloaded (cues/batch.json)
tools/deploy.ps1                     copy mod to the game
tools/package.py                     release zip: out/EyeOfIsaac-<tag>.zip without the dev helpers (Dev = false)
.github/workflows/release.yml        a pushed v*.*.* tag builds the zip and publishes it with installer/*.exe
installer/                           the built IsaacAccessibilityInstaller.exe (source: ../installer)
tools/luacheck.py                    syntax check (lupa)
tools/playtest/isaac.py              launch / shot / keys / speech / log / kill
tools/playtest/bot.py                blindfold bot: walks to targets and fights using only speech.log
tools/loccheck.py                    every language table has exactly en.lua's keys
tools/addkeys.py                     add or replace string keys in all 8 tables from a JSON spec
tools/anm2render.py                  render frames and contact sheets of a game .anm2 (cutscenes) to write descriptions
```

Build: `native\build.cmd`, then `python tools\luacheck.py`, then `powershell -File tools\deploy.ps1`.
Test loop: `python tools\playtest\isaac.py launch`, Esc (intro), Space x2 (title, file), drive with
`k` (virtual keys through the mod) or `keys` (OS keys: letters, Space, Esc only on this machine),
run console/Lua with `dev "con ..."` / `dev "lua ..."`, read `speech` / `events`, look with `shot`
(PrintWindow: a desktop capture misses the GL window). Hot reload after deploy: `dev "con luamod
IsaacAccess"`. Run isaac.py with plain `python` (not `-I`: PIL is in user site-packages).

## Installer and releases (2026-12-17)

- The installer is the shared Rust project `../installer`: entry 19 of `src/games.rs` plus
  `src/isaac.rs`. It installs the mod zip, the REPENTOGON launcher (official release, SHA-256 checked,
  into `<game>\REPENTOGONLauncher`), the x86 VC++ runtime when older than 14.44, the launcher's ini and
  "The Eye of Isaac" shortcuts. After changing it, rebuild and copy the exe to `installer/`.
- With `IsaacExecutable` and `RanWizard = 1` in the ini the launcher skips its wizard and installs
  REPENTOGON by itself on its first start (verified on a clean game copy: 25 s to "The Eye of Isaac loaded").
- The launcher reads `%USERPROFILE%\Documents\My Games\repentogon_launcher.ini` literally (not the
  moved Documents folder), as bytes in the system code page. `--configuration-file <path>` makes it use
  another file: use it with a copy of the game to test a first start without touching the real setup.
- Lua debug is asked for first and turned off on uninstall if it was off before
  (`repentogon_launcher.ini.isaacaccess.bak` holds the state from before the install).
- Release: `python tools/package.py vX.Y.Z` to check, then push the tag. The tag sets the version in
  main.lua and metadata.xml; the numbers in the source do not matter.

## Deliberate exception to rule 23

Guidance computes a walking path itself: a BFS over the engine's collision grid
(`Room:GetGridCollision`), with the engine's own line check (`Room:CheckLine`, ENTITY) choosing the
look-ahead point. The engine's pathfinder (`Pathfinder:FindGridPath`) only steers an entity and returns
no path. Walkability still comes entirely from the engine's data.

## Pitfalls (learned)

- `Options.Language` is the language CODE string ("en", "es"...), not the numeric `Language` enum
  (REPENTOGON 1.1.3a). The game's own language comes from options.ini via REPENTOGON's
  ReEnableGameLanguageSettings patch; menu art stays English, strings follow the language.
- When no run is saved the main menu skips the greyed Continue (Down goes New run -> Online). The
  Continue widget sprite plays "Dissapear" (sic) in that state.
- Key config: `GetSelectedColumn` 0 = right column (default keys), 1 = left column (custom slots).
- Enemy counts bounce (jumping bosses stop being active enemies): only announce a new low per room.
- `MC_POST_ENTITY_TAKE_DMG` fires for hits that cost no health (shields, invincibility): compare health.
- Scripted Enter during a menu transition is swallowed; wait ~2 s after opening the main menu. Right
  after launch the intro can ignore input for a while: wait ~8 s.
- Settings live in a virtual main-menu entry after Options; the menu mask blocks the game's Down on
  Options and every menu action (incl. Tab) while a mod screen is open.
- Stats: StatsMenu exposes only the list; the mod counts Left/Right for the 6 panel pages.
- Collection: entries = valid collectible IDs in order, 120 per page (verified with Teleport 2.0).
- Bestiary: GetNumPages returns the last page index (show +1). Cell -> enemy mapping unknown.
- Mods: XMLData.GetEntryById(XMLNode.MOD, n) works (1-based); GetEntryByOrder returns nil.
- Isaac reads keys by US-layout position (GLFW key codes): AZERTY players find H/C/Z... elsewhere.
- Lua 5.4 prints 6/2 as "3.0": use math.tointeger for whole numbers in speech.

- REPENTOGON updates itself through the launcher and swapped Lua 5.3 -> 5.4 under the same DLL
  name. Never link the bridge against the game's Lua; never assume `_VERSION`.
- The launcher refuses to start if the vanilla `isaac-ng.exe` is missing from the game root (it opens
  its Setup wizard). Steam must have the game installed.
- `MC_POST_NEW_ROOM` fires before `MC_POST_GAME_STARTED` at run start, and before
  `MC_POST_NEW_LEVEL`. Room announcements are deferred one frame. The floor name comes from the
  game's banner via `MC_PRE_ITEM_TEXT_DISPLAY` (also on Continue).
- Menu Up/Down do not pass through `MC_MENU_INPUT_ACTION` / `MC_INPUT_ACTION` (only confirm, back,
  fullscreen, mute, menu left/right do). Main menu: `MenuManager.SetInputMask` removes claimed
  arrows. Pause menu: the selection is pinned with `PauseMenu.SetSelectedElement` while Ctrl is held.
- `MenuManager` functions throw outside the main menu: always call through `Safe.Call`.
- Hidden secret-room doors exist as door objects: never list a secret/super/ultra secret door that
  is not open.
- Screenshots: `isaac.py` must be DPI aware and use `PrintWindow(PW_RENDERFULLCONTENT)`.
- Isaac moves fast: ~1 s of held movement crosses most of a room. Scripted walking overshoots.
- SpeechHost must start miniaudio BEFORE Prism. miniaudio joins the main thread to the COM MTA; if
  that happens after Prism created its NVDA backend, every speak returns PRISM_OK and NVDA is
  silent. `speechhost.log` "say:" lines only prove a line was sent, not that it was heard.
- The local module table named `Input` shadows the game's `Input` class: use `_G.Input` (GameInput).
- On this machine OS-injected Enter and arrow keys never reach the game (a low-level hook sees them
  twice; likely the screen reader or another hook re-sending them; on 2026-12-13 OS Left/Right
  did reach REPENTOGON's change log). Letters, Space, Tab and Esc work;
  Space confirms on title, file select, main menu and pause. Use the dev virtual keys otherwise.
  Virtual Esc/Enter do not work in the pause menu (it does not read MC_INPUT_ACTION): use OS Esc and
  Space there, `PauseMenu.SetSelectedElement` / `MainMenu.SetSelectedElement` to move.
- The intro cutscene ignores Enter; Escape skips it. MC_PRE_RENDER still fires during cutscenes and
  floor transitions while MC_POST_RENDER / MC_MAIN_MENU_RENDER do not: that gap is how the mod tells
  a cutscene (outside a run) from a floor transition (in a run).
- Entity userdata from two queries is never `==`: compare InitSeed/Index keys.
- A `local` declared below a function that uses it makes that use a global (nil): the dev build
  logs "GLOBAL read/write" for the mod's own files.
- `string.format("%d", x)` errors on a float in Lua 5.4 (positions are floats): use `%.0f`.
- Room entry: entity positions are only right from the room's first update (`Room:GetFrameCount()
  >= 1`); a boss "VS" splash keeps the frame count at 0.
- Mom's foot (45.10) and Satan's (84.10): `NpcState.STATE_STOMP` (7) when it picks the spot, lands
  at sprite frame ~29 of "Stomp". Its EntityRef as a damage source may have no Entity: use the
  ref's Type/Variant.
- Console commands disable achievements for that run; test unlocks with
  `Isaac.GetPersistentGameData():TryUnlock(id)` (changes the save: back it up).
- Options value labels are sprites: read them from `gfx/ui/main menu/optionsmenu.anm2` frames.
- Speech is never paced or held back (user decision 2026-12-12): no speech-time estimate, no
  screen reader "is speaking" query. Send text when it happens; the screen reader queues it. The
  one exception the user approved: running totals pass `merge = Speech.BURST_MS` (0.7 s), so a
  burst on that key collapses into its newest message; nothing else waits.
- The launcher may stop at a hidden "REPENTOGON Launcher Updater" prompt; `isaac.py launch` answers
  No (the install stays as it is).
- REPENTOGON switches `MenuManager.SetInputMask` off while MC_MAIN_MENU_RENDER callbacks run
  (`RunMainMenuRenderCallback`), so Lua menus drawn there (its change log, menu id 0) see every
  key and the mod cannot block them. Their `Input.IsActionTriggered` calls never pass through
  MC_INPUT_ACTION either, so the dev virtual keys do not reach them: use OS keys.
- REPENTOGON's change log: `REPENTOGON.Extras.ChangeLog` (`CurrentState`, `Sheets[i].Text`); the
  page shown is the local `CurrentPage`, read with `debug.getupvalue(ChangeLog.MenuRender, i)`.
- Screenshots are black while the game is fullscreen (`Options.Fullscreen`).
- The pause menu's Options page is `PauseMenuStates.OPTIONS` (2); `OptionsMenu` reads the pause
  menu's list in a run. That list reads the keyboard directly (MC_INPUT_ACTION never sees it):
  pin row and value while the mod owns the arrows. `OptionsMenu.SetSelectedElement` does not
  scroll the list on screen.
- `Options.MapOpacity = 0.3` from Lua stores 0.01 (REPENTOGON 1.1.3a); use the game's slider.
- The Options screen reopens on the row last used, not on the top row.
- `x and v or nil` turns a `false` option value into nil: test `ok` separately.
- Main menu: the game moves its selection before the mod's render callback polls keys, so a Down
  pressed on Stats arrives with Options already selected. The mod entries below Options open only
  for a Down pressed while Options was selected on the previous frame (`selBefore`, 2026-12-13).
- Cutscenes: the intro and epilogue are .anm2 pencil drawings (gfx/cutscenes) with an English
  narrator in the MUSIC track (music ids 100/101): at a low Music volume the story is nearly
  silent. Subtitles (.srt, translated) live only in the packed archives: Lua cannot read them.
- Gamepad: `Input.IsButtonPressed(b, idx)` with the game's controller codes (PATCH_TARGETS.md
  "Gamepad"); idx 0 is the keyboard. The installed REPENTOGON has no Lua call for an action's
  bindings: the bridge's `actionbuttons` calls the game's `InputManager::GetActionButtons` (found
  by signature). The controller defaults are not in a data table; they are read at runtime.
- The dev harness has virtual pad buttons (`k pad_r3+pad_up`): mod side only, the game never
  sees them, so suppression of real pad input needs a real pad.
- The first room of a run (stage 1, start room) has the controls drawn on its floor
  (gfx/backdrop/controls.anm2, frame = PlayerType; key glyphs follow the bindings).

## Installed tools (this machine)

MSVC 2022/18 (x86+x64), Python 3.14 with pillow, mss, soundcard, lupa, pywin32. No new installs.
Third-party code vendored: `native/third_party/miniaudio/miniaudio.h` (v0.11.26, public domain / MIT-0).
REPENTOGON source + docs cloned to `re/REPENTOGON` (gitignored), game resources extracted to
`re/resources` with the game's own ResourceExtractor (gitignored, never shipped).
