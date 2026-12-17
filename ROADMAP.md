# ROADMAP

Each item is ticked only when exercised in the running game.

## M0 Foundation
- [x] Native bridge x86 Lua module -> x64 SpeechHost (Prism) over a named pipe
- [x] Survives REPENTOGON Lua 5.3 -> 5.4 swap (runtime-resolved Lua API)
- [x] Logging: log.txt, IsaacAccess.log, speech.log, events.log
- [x] Review buffers (Focus, Events, Room), Ctrl+arrows, suppression of game arrows
- [x] Playtest harness (launch, PrintWindow shots, scancode keys, logs)
- [ ] Recover when the screen reader starts after the game (code in SpeechHost; not exercised)
- [ ] Unsupported-build announcement (REPENTOGON missing is logged; not spoken)
- [x] Online: REPENTOGON strips mod callbacks online; the mod also goes silent if a non-local player exists (not testable offline)
- [x] Gamepad support: stick-button layers for every mod function, mod lists and menus by pad, suppression by the game's own bindings (2026-12-13; virtual pad tested, real pad not yet)
- [ ] Gamepad: test with a real pad (defaults read from the game, suppression, floor controls line, PlayStation/Switch names)

## M1 Menus
- [x] Title, File select, Main menu, Character select (normal page), Challenges list (partially), Options rows, Pause
- [x] Options value names for Bullet visibility, J&E controls, MP HUD (read from optionsmenu.anm2 frames; 2026-12-12)
- [ ] Options: Pop-ups 0/2 order and online player colors confirmed on screen
- [ ] Tainted character page; seed entry (Tab) text field
- [x] Stats (6 pages), Collection (verified mapping), Endings, Bestiary (position only), Mods
- [ ] Daily run, Special seeds, Bestiary entry names, greyed endings
- [ ] Delete-file confirmation flow; "Continue" widget details (time, character, floor)
- [x] Key config labels (game strings) and columns; controller names
- [x] Death screen (natural death: "Killed by Spider / Gusher")
- [x] Victory with the ending described (Mom kill, 2026-12-12), unlock notices (Magdalene, Challenge 5), cutscenes ("Escape skips"; intro needs Escape, not Enter)
- [ ] Run summary / score sheet; Greed mode end
- [x] F1 help (menus, run, pause, settings, change log) as short entries in sections (2026-12-13)
- [x] Tutorial (Shift+F1, main menu entry): the game and the mod in 10 chapters (2026-12-13)
- [x] Intro and epilogue scene descriptions, timed (2026-12-13); story retold outside English (not yet heard in game)
- [ ] Scene descriptions for the video endings, the final ending and the credits
- [x] Character select details: starting hearts, items, pickups, completion marks, win/losing streak

## M2 Core run
- [x] Room entry, floor banner, item banners, HUD keys H C I L, scan Z, room cleared, damage, counts
- [x] Room described on entry with directions: enemies grouped, doors (came-in door), wares, pickups, machines, hazards, obstacles (2026-12-13)
- [x] First room's floor controls drawing read (2026-12-13; default characters verified, tainted words unverified)
- [x] Obstacles and hazards: walking sensor cue, hazards in scan, obstacle summary in L (pits/rocks in the scan only as a summary)
- [x] Guidance to a chosen target (G/T): path beacon, alignment tick, arrival; bot reached doors and an item from speech alone
- [x] Projectile warning cues fire (counted); boss health key B and 75/50/25 % events
- [x] Aim cue, laser/creep/charge warnings (counted in game)
- [x] Assists: aim assist (direction verified against scan), slow motion (game reports active), tear steering (A/B: frozen Gaper survives without, dies with)
- [x] Room cursor (Shift+arrows) reads tiles; guidance routes around or through clearable obstacles
- [x] Seen in game: boss intro ("Boss: Mom"), boss defeated, victory and unlock notices, "item charged" and "not charged", doors appearing after a boss (devil room, boss rush), trapdoor
- [ ] Seen in game: Curse of the Unknown health, laser and creep warnings
- [x] Stomp telegraph (Mom's foot verified; Satan's foot by the same entity layout, unverified)
- [ ] More per-boss telegraphs (Monstro's jump landing, Mom's hands at the doors, Satan, Mega Satan, ...)
- [x] Item description, price and affordability, deal cost under Ctrl+Up after G (verified: item description)
- [x] G says what a target does (item quote, pickup kinds, machines); Ctrl+Up adds item kind and charges (2026-12-13)
- [x] Shop (buy a sack, prices, "not enough coins" reason) and devil room (heart-container costs) checked
- [x] Map: J cycles minimap rooms with route; guidance follows the route door by door (one step verified)
- [x] Pills (colour, identified effect), cards, trinkets picked up ("Now holding"), active charge events
- [ ] Runes, soul stones, transformations
- [x] Bombable walls and secret room hints from the minimap gaps (found and opened a real secret room); rocks, poop and key blocks in the way of a target
- [ ] Chests and locked doors checked in a real run

## M3 Full game
- [ ] Every floor family, alternate path, every boss, Greed mode, challenges, daily
- [ ] Special characters: Jacob and Esau (two at once), Forgotten (bone/soul switch), Keeper (coins as health), Lilith (familiar shoots)
- [ ] Tainted characters and their mechanics (Bag of Crafting, etc.)
- [ ] The Mines escape sequence (timed chase), later chapters (Womb, Cathedral/Sheol, Chest/Dark Room, alt path) and final bosses (Mega Satan, Hush, Delirium, Mother, the Beast)
- [ ] Blindfold runs: win and loss, every character

## M4 Release
- [x] Mod settings screen in the main menu (verified), saved with mod SaveData
- [x] Spanish (es) verified in game
- [x] Strings in all 8 languages (6 by translation agents; key parity checked, not yet heard in game)
- [ ] Native speakers check fr, de, ru, jp, kr, zh (agents flagged uncertain terms, e.g. tinted rock, crawl space)
- [ ] Singular forms everywhere a count can be 1 (e.g. "1 red hearts" in character details)
- [ ] Non-US keyboard layouts (AZERTY): mod letter keys follow US key positions; decide how to present or remap
- [x] README with the luadebug warning, keys, cue list; release bundle without dev helpers (`tools/package.py`, 2026-12-17)
- [x] Installer: mod, REPENTOGON launcher, settings, shortcuts, uninstall (2026-12-17; window driven and first start run on a clean game copy)
- [ ] Installer on a PC without the x86 Visual C++ runtime (the download and the Windows prompt were never exercised)
- [x] Published gomods1/eye_of_isaac and v0.3.0; Install from GitHub and the release workflow checked (2026-12-17)
