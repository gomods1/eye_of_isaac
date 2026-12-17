"""Blindfold bot: plays using ONLY the mod's speech (speech.log), never the screen.

  python bot.py goto            walk to the current guidance target (press G first) via T readouts
  python bot.py fight [rounds]  scan with Z, shoot at the first enemy the scan names, repeat

Parses the English wording of lang/en.lua: "N tiles DIR", "half a tile DIR", "N and a half tiles DIR",
"1 tile right, half a tile down". Every key sent and every line heard is printed.
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isaac  # noqa: E402

SPEECH = os.path.join(isaac.MOD, "speech.log")
MS_PER_TILE = 150
DIRS = {"up": (0, -1), "down": (0, 1), "left": (-1, 0), "right": (1, 0),
        "up left": (-1, -1), "up right": (1, -1), "down left": (-1, 1), "down right": (1, 1)}
DIR_RE = r"(up left|up right|down left|down right|up|down|left|right)"


def last_lines(n=1):
    with open(SPEECH, encoding="utf-8", errors="replace") as f:
        lines = [l.split(" ", 1)[1].strip() if " " in l.strip() else l.strip() for l in f.readlines()]
    return lines[-n:]


def send(keys):
    """Virtual keys through the mod's dev channel (no OS input). Accepts "hold:k:ms" or "k:ms"."""
    steps = []
    for k in keys:
        if k.startswith("hold:"):
            _, name, ms = k.split(":")
            steps.append(f"{name}:{ms}")
        else:
            steps.append(k)
    if steps:
        isaac.cmd_vkeys(steps)


def say_after(keys, wait=0.9):
    before = len(open(SPEECH, encoding="utf-8", errors="replace").readlines())
    send(keys)
    time.sleep(wait)
    lines = open(SPEECH, encoding="utf-8", errors="replace").readlines()[before:]
    heard = [l.strip().split(" ", 1)[-1] for l in lines]
    for h in heard:
        print("  heard:", h)
    return heard


def parse_offset(text):
    """Returns (dx, dy) in tiles from a description, or None."""
    dx = dy = 0.0
    found = False
    for m in re.finditer(r"(?:(\d+) and a half tiles|(\d+) tiles?|half a tile) " + DIR_RE, text):
        if m.group(1):
            n = int(m.group(1)) + 0.5
        elif m.group(2):
            n = float(m.group(2))
        else:
            n = 0.5
        vx, vy = DIRS[m.group(3)]
        if vx and vy:
            n = n / 1.41
        dx += vx * n
        dy += vy * n
        found = True
    if "here" in text and not found:
        return (0.0, 0.0)
    return (dx, dy) if found else None


def move(dx, dy):
    keys = []
    if abs(dx) >= 0.25:
        keys.append(f"hold:{'d' if dx > 0 else 'a'}:{int(min(abs(dx), 3) * MS_PER_TILE)}")
    if abs(dy) >= 0.25:
        keys.append(f"hold:{'s' if dy > 0 else 'w'}:{int(min(abs(dy), 3) * MS_PER_TILE)}")
    if keys:
        send(keys)


def goto(max_steps=12):
    for _ in range(max_steps):
        heard = say_after(["t"], 1.2)
        if not heard:
            print("silence; stop")
            return
        text = heard[-1]
        if "No target" in text or "Arrived" in text or "clear" in text.lower() or "enemies" in text:
            print("done:", text)
            return
        off = parse_offset(text.split(",", 1)[-1])
        if off is None and "here" in text:
            off = (0.0, 0.0)
        if off is None:
            print("cannot parse:", text)
            return
        dx, dy = off
        m = re.search(r"Door (up|down|left|right)", text)
        if m and abs(dx) <= 1.5 and abs(dy) <= 1.5:
            # At a door: push through it in the door's direction.
            key = {"up": "w", "down": "s", "left": "a", "right": "d"}[m.group(1)]
            say_after([f"hold:{key}:600"], 1.5)
            return
        if abs(dx) < 0.25 and abs(dy) < 0.25:
            print("at target")
            return
        move(dx, dy)


ARROW = {(0, -1): "up", (0, 1): "down", (-1, 0): "left", (1, 0): "right"}


def fight(rounds=15):
    for _ in range(rounds):
        heard = say_after(["z"], 1.0)
        if not heard:
            continue
        NOT_ENEMY = ("Door", "Coin", "Heart", "Key", "Bomb", "Chest", "Pill", "Card", "Trinket", "Spikes",
                     "Sack", "Battery", "Trapdoor", "Nothing", "Fire")
        parts = [x for x in heard[-1].split(". ") if not x.startswith(NOT_ENEMY)]
        if not parts:
            print("no enemy in scan; stop:", heard[-1])
            return
        first = parts[0]
        off = parse_offset(first)
        if off is None:
            continue
        dx, dy = off
        key = ARROW[(1 if dx > 0 else -1, 0)] if abs(dx) >= abs(dy) else ARROW[(0, 1 if dy > 0 else -1)]
        send([f"hold:{key}:900"])
        say_after([], 0.3)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "goto":
        goto()
    elif cmd == "fight":
        fight(int(sys.argv[2]) if len(sys.argv) > 2 else 15)
    else:
        print(__doc__)
