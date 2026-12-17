# CUES

Rendered with genny-reloaded 0.3.0 from `cues/batch.json` into `mod/IsaacAccess/bridge/cues/`.
Played by SpeechHost (miniaudio, own output stream, 10 ms period). Tuning constants: `CUE` table in
`scripts/gameplay.lua`.

## Mapping (one for the whole mod; flat top-down 2D game)

- Pan = horizontal offset of the thing from the player (full pan at 280 units = 7 tiles).
- Pitch = closeness (higher = closer); repetition rate = closeness (faster = closer); gain = closeness.
- Muffled (900 Hz low-pass bus) = the thing is below the player on screen.
- Timbre = category. Position, never instruction (rule 21).

## Cues

| Cue | Meaning | When | Request (summary) |
|---|---|---|---|
| enemy | an active enemy | repeating for the 3 nearest; 260-1100 ms interval by distance | square E5, 70 ms, light distortion, lowpass 3.5 kHz, -8 dB |
| projectile | an enemy shot coming at you | within 4 tiles and approaching, every 110 ms | sine chirp 2.6 -> 2.0 kHz, 45 ms, -8 dB |
| door | a door | scan | two woodblocks 520 / 780 Hz |
| item | a collectible pedestal | scan | bell D6-F#6-A6 + glass, 300 ms |
| pickup | coin, heart, key, bomb, chest... | scan | bell A6, 160 ms |
| ui_tick | lined up with the guidance target (detent) | crossing the target's vertical/horizontal centre line | click, lowpass 3.5 kHz |
| hazard | spikes, spiked rock, burning fire place within 1.6 tiles; a lit bomb within 3 tiles | every 450 ms per thing | detuned squares A5/A#5, ringmod |
| obstacle | the cell you are walking into is blocked (rock, pit, poop, wall) | while moving, 350 ms per cell; walls quieter and lower | filtered noise thud 850 Hz |
| beacon | next point of the path to the guidance target | 800 ms far -> 230 ms near the target | kalimba E6 + soft rim click, small room, 220 ms (2026-12-13; was sine + marimba C6, "retro beeps") |
| arrive | reached the guidance target | once | kalimba C6-E6-G6, small room, 500 ms (2026-12-13; was marimba G5-C6) |
| aim | an enemy is lined up with a shooting direction and the projectile line is clear | every 220 ms while lined up, at the enemy | sine F#6 + glass, 70 ms |

Threat warnings reuse families: `hazard` for enemy lasers within 1.5 tiles (at the closest point of
the beam), enemy creep under the player and a stomp about to land on the player (Mom's or Satan's
foot, at the landing spot, from the moment it picks the spot until it lands or the player is clear;
spoken "Stomp, move!" once); `projectile` from an enemy that charges at the player. No new sound
files were needed in session 4 (2026-12-12).

## Measurements

- 2026-12-06: loopback capture with the game muted, 4 flies next to the player, gain 0.9 and 140 ms
  near interval: continuous buzz, RMS 0.33-0.46, peaks 0.98. Changed to 3 enemies, 260 ms, gain 0.55,
  master 0.6. Not yet listened to by the user.
