# SCREENS

Status: not started / announced / navigable / verified (START_HERE 6). Screenshots in `shots/20261206/`
and `shots/20261212/` (session 4).

## Screens

| Screen | Class / id | Focus model | Info a sighted player sees | Hover/spatial-only info | Status |
|---|---|---|---|---|---|
| Intro cutscene | anm2 drawings | none | drawings, voiced narration (music track) with subtitles | pictures only | described: 26 timed scene lines written from rendered frames, plus the story retold outside English; verified in game 2026-12-13 (screens at 7 s and 70 s match the lines) |
| Title | MainMenuType.TITLE 1 | Enter | "Press start", Tab changelog (REPENTOGON) | - | verified (title line names the Tab change log, 2026-12-13) |
| REPENTOGON change log | menu id 0 (reserved by REPENTOGON), `REPENTOGON.Extras.ChangeLog` | Left/Right page (1 = newest of 48), Up/Down scroll, Tab/Esc close; the mod adds a line cursor (Up/Down, Home/End) | one paper page per REPENTOGON version | - | verified (2026-12-13: open, lines, pages, first/last page, F1 help, Tab/Esc close) |
| File select | SAVES 2, SaveMenu | tier A, 0-2 File 1-3, 3 Delete file | each file's drawing shows progress | file progress | navigable (delete flow untested) |
| Main menu | GAME 3, MainMenu | tier A: 0 New run, 1 Continue, 2 Online, 3 Challenges, 4 Stats, 5 Options; Tab Mods | Continue widget: time, character, floor | Continue widget | navigable (widget not read) |
| Character select | CHARACTER 5, CharacterMenu | Left/Right character, Up/Down difficulty, Tab seed | name, locked + requirement, stat ticks, win streak, completion marks | stat ticks, marks | verified (Ctrl+Up: hearts, items, pickups, marks, streak; stat ticks not read) |
| Challenges | CHALLENGE 7, ChallengeMenu | Up/Down; Tab custom | "N. name" or "N. Locked" | - | navigable (list walk pending) |
| Options | OPTIONS 10, OptionsMenu | Up/Down rows 0-22, Left/Right value | label + value bars | - | verified (values from the menu's sprite sheet; Pop-ups order and player colours unconfirmed) |
| Controller select | CONTROLS 11 | Up/Down devices | device names | - | announced ("Item N") |
| Key config | KEYCONFIG 12 | rows 0-17 actions, 18 Reset to default; two columns | action, custom key, default key | - | announced ("Item N") |
| Stats, Daily, Special seeds, Collection, Bestiary, Endings, Mods, Mod challenges | 9,4,6,8,14,13,16,15 | various | - | - | announced only |
| Online menus | 17-22 | - | - | - | announced as unsupported |
| Pause | PauseMenu (in run) | 0 Options, 1 Resume, 2 Exit | seed, 6 stat bars, My stuff | - | navigable |
| Pause > Options | PauseMenuStates.OPTIONS | - | - | - | not started |
| Death screen | MC_POST_GAME_END | Space restart, Esc exit | killer icon, floor, seed | killer is an icon | verified ("Killed by Fatty in Basement I. Seed ..."; killer from the damage source) |
| Item / floor banners | MC_PRE_ITEM_TEXT_DISPLAY | - | name + description | - | verified |
| Boss intro ("VS") | MC_POST_NEW_ROOM, boss NPCs | - | boss portrait and name | - | verified ("Boss: Mom", "Isaac VS Sloth" banner) |
| Unlock papers | MC_POST_ACHIEVEMENT_UNLOCK | - | paper with the unlock | - | verified ("You unlocked Magdalene") |
| Victory and ending | MC_POST_GAME_END (won) | Escape skips | ending cutscene | video-only endings | verified for Mom (ending described from cutscenes.xml notes) |
| Floor transition | stage transition | - | pixel wipe, floor banner | - | verified (silent, then floor name with the first room) |
| Fortunes, run summary / score sheet | - | - | - | - | not started |

## Play modes

| Mode | Perceived by a sighted player | Mod keys and cues | Status |
|---|---|---|---|
| Exploring a cleared room | room shape, doors, pickups, obstacles | room entry speech, L (doors, secret hints), Z scan, G guidance with obstacles, room cursor | verified |
| Combat | enemies, their shots, hearts | enemy pings, projectile and stomp warnings, aim cue, aim assist, tear steering, damage speech, H | verified (laser and creep warnings not yet hit) |
| Shop / deals | prices on pedestals | prices in scan and G, affordability, coins after buying | verified |
| Map (Tab) | floor layout | J rooms and routes, L secret room hints | verified |
| Boss fight | boss health bar | B, 75/50/25 %, defeated, stomp telegraph | verified (Dingle, Sloth, Mom) |
| Item use, pills, cards | banners, charge bar | banners, "Now holding", charged / not charged | verified |
