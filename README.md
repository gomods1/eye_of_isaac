# The Eye of Isaac

Screen reader accessibility for The Binding of Isaac: Repentance+ on Windows (an early version).
Speech goes through your screen reader (NVDA, JAWS and others) or Windows speech, and positional
audio cues tell you where enemies, shots, doors and items are.

It does not work with plain Repentance or older versions of the game, and online co-op is not
supported.

## Install

You need The Binding of Isaac: Rebirth with the Repentance+ DLC on Steam, installed and up to date.

1. Download `IsaacAccessibilityInstaller.exe` from the
   [latest release](https://github.com/gomods1/eye_of_isaac/releases/latest) and run it. Its window
   works with a screen reader; `--cli` gives a terminal version.
2. Press Install. The installer finds the game through Steam, or lets you browse to it.
3. Answer its question about Lua debug (see below).
4. When it finishes, press Start the game, or use the new shortcut called The Eye of Isaac, on your
   desktop or in the Start menu. Steam must be running.

The installer sets up everything the mod needs: the mod, the REPENTOGON launcher, the launcher's
settings, and Microsoft's 32-bit Visual C++ runtime if your PC lacks a recent one (Windows then asks
for permission).

The first start takes longer, because the launcher downloads REPENTOGON and prepares its own copy of
the game (about 1 GB). Your normal game stays as it was. A message says when REPENTOGON is
installed; press Enter to close it, and the game opens a few seconds later. You should hear "Isaac
Access loaded". Escape skips the opening cutscene.

Run the installer again to update the mod. REPENTOGON and its launcher update themselves.

### The Play button in Steam

Play starts the normal game, without speech. To make it start the accessible one, open the game's
Properties in Steam and put this in Launch options, with your own path:

```
"C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth\REPENTOGONLauncher\REPENTOGONLauncher.exe" --isaac=%command%
```

### Lua debug

Isaac normally stops mods from running programs or touching your files. The Eye of Isaac needs the
launcher's Lua debug setting to load its speech, and that setting removes the limit for **every** mod
you have, Steam Workshop mods included: any of them can then run programs and read or change any file
your account can. Only keep mods you trust.

The installer asks before turning it on. Uninstalling turns it off again, unless it was already on
before you installed.

### Uninstall

Run the installer and press Uninstall. It removes the mod and the shortcuts. REPENTOGON stays, since
other mods may use it; to remove it too, delete the `REPENTOGONLauncher` and `Repentogon` folders
inside the game folder.

### If the game starts without speech

- You started it with Steam's Play button. Use the Eye of Isaac shortcut.
- The launcher says the game is not compatible. This can happen for about a day after a game update,
  until REPENTOGON's authors publish a patch for it.
- The launcher says the installation is broken. Open its window (Cancel and Open Launcher during the
  countdown), then Update/Repair Installation.

### By hand

1. Extract [REPENTOGON's launcher](https://repentogon.com/install.html) into a folder called
   `REPENTOGONLauncher` inside the game folder, run it and follow its setup.
2. Turn on Lua debug in its advanced options, or set `LuaDebug = 1` under `[Vanilla]` in
   `Documents\My Games\repentogon_launcher.ini`.
3. Extract `EyeOfIsaac-<version>.zip` into the game folder, so that you get `mods\IsaacAccess`.

## Keys

Game keys are unchanged (WASD move, arrows shoot, E bomb, Space item, Q pill or card, Left Ctrl drop,
Tab map, P pause, R restart). The mod adds:

| Key | Does |
|---|---|
| Ctrl+Up / Ctrl+Down | Read more about the focused thing / go back |
| Ctrl+Left / Ctrl+Right | Switch between the Focus, Events and Room lists |
| F2 | Repeat |
| H | Health |
| C | Coins, bombs and keys |
| I | Items: active item and charge, card or pill, trinket |
| L | Where am I: floor, room, every door (and where it leads, locked or spiked) and what is in the room; also which walls the map suggests bombing for a secret room |
| V | Your stats: speed, tears, damage, range, shot speed, luck |
| B | Boss health |
| Z | Scan the room: enemies first, then hazards, then everything else, with direction, distance and sound |
| G / Shift+G | Choose something in the room to go to (doors, items, pickups, machines, trapdoors, walls worth bombing); a beacon sound plays where you should walk next, a tick when you line up with it, and "Arrived" when you reach it. If a rock, poop or locked block is in the way it says what to do ("Rock in the way, bomb it"), and "The way is open" once it is gone |
| T | Where is the thing I chose? |
| J / Shift+J | Map: choose a room the map shows; the mod then guides you door by door until you arrive |
| Shift+arrows | Room cursor: move a cursor one tile at a time and hear what is on that tile (enemy, pickup, rock, pit, floor, wall), with its offset from you |
| Shift+Home / Shift+Enter | Room cursor: back to you / guide me to the cursor's tile |
| F3 | Silence the sounds / bring them back |
| F1 | Help for the screen you are on (Up and Down to read, Left and Right to change section, F1 to close) |
| Shift+F1 | The tutorial: how the game plays and how to use the mod |

After choosing something with G or J, Ctrl+Up reads its details (an item's description, a price
and whether you can afford it, a devil deal's cost).

The mod also tells you, without a key: what you pick up into your pocket or trinket slot, when your
active item is charged (and if you press Space before it is), when a boss is defeated, what appears
(drops, the trapdoor, new doors), and why a pickup you walked onto stayed on the floor (health full,
not enough coins). A new floor starts with its name; the death screen says what killed you; a won run
says which ending plays and what it shows when it has no narration.

Left Ctrl is the game's Drop key: tap it alone to drop or swap as usual; hold it alone to drop a
trinket. Combined with arrows it reads the lists instead and does not shoot.

## Gamepad

The two stick buttons open the mod's functions. Everything else on the pad keeps its game action.

| Buttons | Does |
|---|---|
| Right stick button held + D-pad | Read the lists (like Ctrl+arrows) |
| Right stick button held + RB / LB | Next / previous thing to go to |
| Right stick button held + RT / LT / View | Where is it / scan the room / choose a room on the map |
| Left stick button held + Y / X / RB | Health / coins, bombs and keys / items |
| Left stick button held + LB / RT / LT | Stats / boss health / where am I |
| Left stick button held + A / B | Previous map room / silence the sounds |
| Tap a stick button | Repeat |
| Both stick buttons | Help |

## Sounds

Buzz = enemy, high chirp = a shot coming at you, wooden knock = door, sparkle = item, bell = pickup,
metallic buzz = spikes, fire or a lit bomb near you, soft thud = you are walking into a rock, pit or wall
(quieter for walls), soft ping = the guidance beacon, tick = lined up with your target,
two-note chime = arrived. Left and right follow where the thing is; higher and faster = closer;
muffled = below you.

## Settings

On the main menu, go to Options and press Down once more: "The Eye of Isaac settings". Up and Down move,
Left and Right or Enter change a setting, Tab jumps between sections, Ctrl+Up explains the setting,
Escape closes. Changes are saved at once. You can change which events are announced, the volume
of all sounds, and turn each sound family on or off.

## Assists

Assists change how the game plays. They are **off** unless you turn them on in the settings:

- **Aim assist**: while you hold any arrow key, you shoot in the direction that faces the nearest
  enemy you can hit.
- **Tear steering**: a tear you fire roughly toward an enemy (within 60 degrees) flies straight at it,
  aimed ahead of a moving enemy, so you do not have to line up exactly. Works with or without aim
  assist.
- **Slow motion**: uses the game's own slowdown effect (the one the Broken Watch item gives) to slow
  enemies and their shots, during fights or always.

## Sounds while fighting

Besides the enemy buzz and the incoming-shot chirp: a short high ping means an enemy is lined up with
one of your four shooting directions; the metallic buzz also warns about enemy lasers passing near
you and damaging puddles under you; a chirp from an enemy itself means it is charging at you.
When Mom's (or Satan's) foot is about to come down on you, the mod says "Stomp, move!" and the
metallic buzz sounds where it will land until you are out from under it.

## Languages

English, Spanish, French, German, Russian, Japanese, Korean and Simplified Chinese; the mod follows
the game's language. Note for AZERTY and other non-US keyboards: Isaac reads keys by their position
on a US keyboard, so the mod's letter keys (H, C, I, L, V, B, Z, G, T, J) are at those positions.
