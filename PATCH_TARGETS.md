# PATCH_TARGETS

Verified scripting surface. Game build 26934614 (v1.9.7.12), REPENTOGON 1.1.3a, Lua 5.4.6.
Full live dumps: `docs/api/api_dump.txt`, `docs/api/api_dump_instances.txt` (scripts/probe.lua).

## Callbacks used

| Callback | Args | Use | Verified |
|---|---|---|---|
| MC_MAIN_MENU_RENDER (1023) | - | per-frame in menus: input poll, menu reader, menu mask | yes |
| MC_POST_RENDER | - | per-frame in a run (also while paused) | yes |
| MC_INPUT_ACTION / MC_MENU_INPUT_ACTION (1464) | entity, InputHook, ButtonAction | suppress shoot actions while Ctrl held; Drop arbitration. Menu Up/Down are NOT queried here | yes (shoot); menu only L/R, confirm, back, fullscreen, mute |
| MC_POST_GAME_STARTED | continued | run state reset, cue volume | yes |
| MC_POST_NEW_ROOM | - | room announcement (deferred a frame) | yes |
| MC_POST_NEW_LEVEL | - | unused (banner covers it) | - |
| MC_POST_ENTITY_TAKE_DMG (1006), param ENTITY_PLAYER | entity, amount, flags, source | damage speech, killer for death screen | yes (damage) |
| MC_PRE_ITEM_TEXT_DISPLAY (1484) | title, subtitle, sticky, isCurse | item and floor banners | yes |
| MC_POST_GAME_END | isGameOver | death screen | not yet |
| MC_PRE_GAME_EXIT | shouldSave | leave run state | yes |
| MC_PRE_MOD_UNLOAD | mod | shut down the speech host | not exercised |

## Functions used

| Call | Notes |
|---|---|
| MenuManager.GetActiveMenu, GetInputMask, SetInputMask | throw outside the main menu |
| SaveMenu.GetSelectedElement, IsDeleteActive | 0-2 files, 3 delete button |
| MainMenu.GetSelectedElement | 0-5 |
| CharacterMenu.GetSelectedCharacterID / PlayerType / GetIsCharacterUnlocked / GetActiveStatus / GetDifficulty | id 0 = Random (ptype nil); locked secret characters are skipped by the wheel |
| ChallengeMenu.GetSelectedChallengeID, XMLData.GetEntryById(XMLNode.CHALLENGE, id), Isaac.IsChallengeDone, PersistentGameData:Unlocked | locked = any achievement in `achievements` locked |
| OptionsMenu.GetSelectedElement + Options.* fields | rows 0-22 |
| PauseMenu.GetState / GetSelectedElement / SetSelectedElement | PauseMenuStates OPEN 1 |
| EntityConfig.GetPlayer(ptype):GetName(), EntityConfig.GetEntity(t,v,s):GetName() | "#KEY" -> Isaac.GetString |
| Isaac.GetString(category, key) | current language |
| Isaac.ExecuteCommand("debug 3") | dev helper only |

## Gamepad (2026-12-13)

| Item | Value | How verified |
|---|---|---|
| Controller button codes for `Input.IsButtonPressed(b, controllerIndex)` | 0 D-pad left, 1 right, 2 up, 3 down, 4 A (bottom), 5 B (right), 6 X (left), 7 Y (top), 8 LB, 9 LT, 10 left stick button, 11 RB, 12 RT, 13 right stick button, 14 Back/View, 15 Start/Menu; 0xABAB0000-3 left stick directions, 0xABAB0004-7 right stick | Disassembly of `InputManager::GetControllerButtonFrame` (Repentogon/isaac-ng.exe 0x934130, REPENTOGON signature `558bec8b45??83f80c`): code -> glyph frame; the frames of `gfx/backdrop/controls_buttons.anm2` (XboxOne) rendered and read (frame 0 Y, 1 A, 2 B, 3 X, 4-7 D-pad down/up/right/left, 8/9 stick buttons, 10 LB, 11 RB, 12 LT, 13 RT, 16-19 L stick, 20-23 R stick, 24/25 Start/Back arrows) |
| Controller indices | 0 = keyboard (`Input.GetDeviceNameByIdx(0)` = "Keyboard"); 1+ = pads, nil when none | in game, no pad connected (1-8 nil) |
| `InputManager::GetActionButtons(action, controller, int out[2])` | __thiscall at 0x9EE850, on the global InputManager (`mov ecx, 0xBCE438` at 0x68687F). Called from the bridge (`actionbuttons`), found by REPENTOGON's signatures, each matching once | in game: controller 0 returns the keyboard bindings exactly as `inputconfigs_rgon.dat` (Left 65, ShootLeft 263, Drop 341, Map 258, MenuConfirm 32/257, Emotes 342) |
| Default controller bindings | NOT known statically (not a data table; the per-device tables at 0xBA84D8+ are vendor/product button remaps for "Xbox Wireless Controller", "DualSense", ...). Read at runtime with GetActionButtons once a pad is connected | - |
| `Input.GetActionButtons` / `GetButtonFrame` | only in REPENTOGON after 1.1.3a (LuaJIT ffi branch); not in the installed API | api_dump.txt |
