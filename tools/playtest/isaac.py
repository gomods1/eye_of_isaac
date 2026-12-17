"""Playtest harness for IsaacAccess (START_HERE 17.1): eyes, hands, ears.

Usage (each a separate invocation, so every step is logged and rerunnable):
  python -I isaac.py launch                 start through the REPENTOGON launcher, wait for the window
  python -I isaac.py shot <label>           screenshot the game window -> shots/<session>/NNNN_<label>.png
  python -I isaac.py keys <k1> [k2 ...]     tap keys (scancodes); k may be "ctrl+up", "hold:right:600", "wait:500"
  python -I isaac.py speech [n]             last n spoken lines (speech.log)
  python -I isaac.py log [n] [filter]       last n lines of IsaacAccess.log
  python -I isaac.py kill                   close the game and the speech host
  python -I isaac.py status                 is the game running, window rect
  python -I isaac.py dev <line> [line ...]  dev command file (no focus needed): "con stage 6",
                                            "lua return Game():GetLevel():GetStage()", "state"
  python -I isaac.py events [n]             last n lines of events.log
  python -I isaac.py k <step> [step ...]    virtual keys through the mod (no focus needed):
                                            "w:300", "wait:500", "ctrl+up", "space"

Keys are only sent when the game window is verified to be in the foreground.
"""
import ctypes
import ctypes.wintypes as wt
import os
import subprocess
import sys
import time

GAME = r"S:\steam\steamapps\common\The Binding of Isaac Rebirth"
LAUNCHER = os.path.join(GAME, "REPENTOGONLauncher", "REPENTOGONLauncher.exe")
MOD = os.path.join(GAME, "mods", "IsaacAccess")
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHOTS = os.path.join(ROOT, "shots")
KEYLOG = os.path.join(ROOT, "shots", "keys.log")

user32 = ctypes.WinDLL("user32", use_last_error=True)
try:  # window coordinates in physical pixels, matching the screen capture
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except OSError:
    user32.SetProcessDPIAware()

SCAN = {
    "esc": 0x01, "1": 0x02, "2": 0x03, "3": 0x04, "4": 0x05, "5": 0x06, "6": 0x07, "7": 0x08,
    "8": 0x09, "9": 0x0A, "0": 0x0B, "backspace": 0x0E, "tab": 0x0F, "q": 0x10, "w": 0x11,
    "e": 0x12, "r": 0x13, "t": 0x14, "y": 0x15, "u": 0x16, "i": 0x17, "o": 0x18, "p": 0x19,
    "enter": 0x1C, "ctrl": 0x1D, "a": 0x1E, "s": 0x1F, "d": 0x20, "f": 0x21, "g": 0x22,
    "h": 0x23, "j": 0x24, "k": 0x25, "l": 0x26, "grave": 0x29, "shift": 0x2A, "z": 0x2C,
    "x": 0x2D, "c": 0x2E, "v": 0x2F, "b": 0x30, "n": 0x31, "m": 0x32, "space": 0x39,
    "f1": 0x3B, "f2": 0x3C, "f3": 0x3D, "f4": 0x3E, "f5": 0x3F, "f6": 0x40, "f7": 0x41,
    "f8": 0x42, "f9": 0x43, "f10": 0x44, "f11": 0x57, "f12": 0x58, "home": (0x47, True), "up": (0x48, True),
    "pgup": (0x49, True), "left": (0x4B, True), "right": (0x4D, True), "end": (0x4F, True),
    "down": (0x50, True), "pgdn": (0x51, True), "del": (0x53, True),
}


class KEYBDINPUT(ctypes.Structure):
    _fields_ = [("wVk", wt.WORD), ("wScan", wt.WORD), ("dwFlags", wt.DWORD),
                ("time", wt.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class INPUT(ctypes.Structure):
    class _U(ctypes.Union):
        _fields_ = [("ki", KEYBDINPUT), ("pad", ctypes.c_byte * 32)]
    _anonymous_ = ("u",)
    _fields_ = [("type", wt.DWORD), ("u", _U)]


def _key(name, up):
    sc = SCAN[name]
    ext = False
    if isinstance(sc, tuple):
        sc, ext = sc
    flags = 0x0008 | (0x0002 if up else 0) | (0x0001 if ext else 0)
    inp = INPUT(type=1)
    inp.ki = KEYBDINPUT(0, sc, flags, 0, 0)
    user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))


def game_pids():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq isaac-ng.exe", "/FO", "CSV", "/NH"],
                         capture_output=True, text=True).stdout
    return [int(line.split('","')[1]) for line in out.splitlines() if line.startswith('"isaac-ng.exe"')]


def find_window():
    pids = set(game_pids())
    found = []

    @ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    def cb(hwnd, _):
        pid = wt.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if pid.value in pids and user32.IsWindowVisible(hwnd):
            found.append(hwnd)
        return True
    user32.EnumWindows(cb, 0)
    return found[0] if found else None


def foreground(hwnd):
    if user32.GetForegroundWindow() == hwnd:
        return True
    user32.ShowWindow(hwnd, 9)
    # Alt tap lets SetForegroundWindow succeed from a background process.
    user32.keybd_event(0x12, 0, 0, 0)
    user32.SetForegroundWindow(hwnd)
    user32.keybd_event(0x12, 0, 2, 0)
    time.sleep(0.25)
    return user32.GetForegroundWindow() == hwnd


def client_rect(hwnd):
    r = wt.RECT()
    user32.GetClientRect(hwnd, ctypes.byref(r))
    pt = wt.POINT(0, 0)
    user32.ClientToScreen(hwnd, ctypes.byref(pt))
    return pt.x, pt.y, r.right, r.bottom


def decline_launcher_update():
    """The REPENTOGON launcher can stop at a "Launcher Updater" prompt (update the launcher
    itself?). Answer No so the install stays as it is; the user decides about updates."""
    found = []

    def on_window(h, _):
        if user32.IsWindowVisible(h) and _window_text(h) == "REPENTOGON Launcher Updater":
            found.append(h)
        return True
    user32.EnumWindows(_ENUMPROC(on_window), 0)
    for top in found:
        buttons = []

        def on_child(c, _):
            if _window_text(c) == "&No":
                buttons.append(c)
            return True
        user32.EnumChildWindows(top, _ENUMPROC(on_child), 0)
        for b in buttons:
            user32.SendMessageW(b, 0x00F5, 0, 0)   # BM_CLICK
            print("declined the launcher self-update prompt")
            return True
    return False


_ENUMPROC = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)


def _window_text(h):
    n = user32.GetWindowTextLengthW(h)
    buf = ctypes.create_unicode_buffer(n + 1)
    user32.GetWindowTextW(h, buf, n + 1)
    return buf.value


def cmd_launch():
    if game_pids():
        print("already running", game_pids())
        return
    subprocess.Popen([LAUNCHER], cwd=os.path.dirname(LAUNCHER))
    for _ in range(120):
        time.sleep(1)
        decline_launcher_update()
        hwnd = find_window()
        if hwnd:
            print("game window up, pid", game_pids())
            return
    print("TIMEOUT: no game window after 120 s")


class _BIH(ctypes.Structure):
    _fields_ = [("biSize", wt.DWORD), ("biWidth", wt.LONG), ("biHeight", wt.LONG), ("biPlanes", wt.WORD),
                ("biBitCount", wt.WORD), ("biCompression", wt.DWORD), ("biSizeImage", wt.DWORD),
                ("x", wt.LONG), ("y", wt.LONG), ("c", wt.DWORD), ("i", wt.DWORD)]


def cmd_shot(label):
    # PrintWindow with PW_RENDERFULLCONTENT: a desktop grab misses the OpenGL window here.
    from PIL import Image
    gdi32 = ctypes.windll.gdi32
    hwnd = find_window()
    if not hwnd:
        print("no game window")
        return
    _, _, w, h = client_rect(hwnd)
    hdc = user32.GetDC(hwnd)
    mdc = gdi32.CreateCompatibleDC(hdc)
    bmp = gdi32.CreateCompatibleBitmap(hdc, w, h)
    gdi32.SelectObject(mdc, bmp)
    user32.PrintWindow(hwnd, mdc, 3)
    bi = _BIH(biSize=40, biWidth=w, biHeight=-h, biPlanes=1, biBitCount=32)
    buf = ctypes.create_string_buffer(w * h * 4)
    gdi32.GetDIBits(mdc, bmp, 0, h, buf, ctypes.byref(bi), 0)
    gdi32.DeleteObject(bmp)
    gdi32.DeleteDC(mdc)
    user32.ReleaseDC(hwnd, hdc)
    session = time.strftime("%Y%m%d")
    d = os.path.join(SHOTS, session)
    os.makedirs(d, exist_ok=True)
    n = len(os.listdir(d))
    path = os.path.join(d, f"{n:04d}_{label}.png")
    Image.frombuffer("RGBA", (w, h), buf, "raw", "BGRA", 0, 1).convert("RGB").save(path)
    print(path)


def cmd_keys(keys):
    hwnd = find_window()
    if not hwnd or not foreground(hwnd):
        print("ABORT: game window not in foreground")
        return
    os.makedirs(SHOTS, exist_ok=True)
    with open(KEYLOG, "a", encoding="utf-8") as log:
        for k in keys:
            log.write(time.strftime("%H:%M:%S ") + k + "\n")
            if k.startswith("wait:"):
                time.sleep(int(k[5:]) / 1000)
                continue
            if user32.GetForegroundWindow() != hwnd:
                print("ABORT: lost foreground before", k)
                return
            hold = 0.06
            if k.startswith("hold:"):
                _, k, ms = k.split(":")
                hold = int(ms) / 1000
            parts = k.split("+")
            for p in parts:
                _key(p, False)
                time.sleep(0.02)
            time.sleep(hold)
            for p in reversed(parts):
                _key(p, True)
                time.sleep(0.02)
            time.sleep(0.25)
    print("sent", " ".join(keys))


def tail(path, n, flt=None):
    if not os.path.exists(path):
        print("(no", path, ")")
        return
    with open(path, encoding="utf-8", errors="replace") as f:
        lines = f.readlines()
    if flt:
        lines = [l for l in lines if flt in l]
    sys.stdout.write("".join(lines[-n:]))


def cmd_vkeys(steps):
    """Virtual keys through the mod (no OS input, no focus needed). Steps as in cmd_keys."""
    total = 0
    for s in steps:
        parts = s.split(":")
        if len(parts) == 2 and parts[1].isdigit():
            total += int(parts[1])
        else:
            total += 80
        total += 70
    cmd_dev(["key " + " ".join(steps)], timeout=total / 1000 + 6)


def cmd_dev(lines, timeout=6.0):
    """Writes lines to devcmd.txt and prints what the mod answered in devout.txt."""
    out = os.path.join(MOD, "devout.txt")
    start = os.path.getsize(out) if os.path.exists(out) else 0
    with open(os.path.join(MOD, "devcmd.txt"), "a", encoding="utf-8") as f:
        for line in lines:
            f.write(line + "\n")
    t0 = time.time()
    while time.time() - t0 < timeout:
        time.sleep(0.2)
        if os.path.exists(out) and os.path.getsize(out) > start:
            with open(out, encoding="utf-8", errors="replace") as f:
                f.seek(start)
                text = f.read()
            if text.rstrip().endswith("--"):
                sys.stdout.write(text)
                return
    print("TIMEOUT: no answer (is the game rendering frames?)")


def cmd_kill():
    for pid in game_pids():
        subprocess.run(["taskkill", "/PID", str(pid), "/F"], capture_output=True)
    subprocess.run(["taskkill", "/IM", "SpeechHost.exe", "/F"], capture_output=True)
    subprocess.run(["taskkill", "/IM", "REPENTOGONLauncher.exe", "/F"], capture_output=True)
    print("killed")


def main():
    a = sys.argv[1:]
    if not a:
        print(__doc__)
        return
    c = a[0]
    if c == "launch":
        cmd_launch()
    elif c == "shot":
        cmd_shot(a[1] if len(a) > 1 else "shot")
    elif c == "keys":
        cmd_keys(a[1:])
    elif c == "speech":
        tail(os.path.join(MOD, "speech.log"), int(a[1]) if len(a) > 1 else 15)
    elif c == "log":
        tail(os.path.join(MOD, "IsaacAccess.log"), int(a[1]) if len(a) > 1 else 30, a[2] if len(a) > 2 else None)
    elif c == "kill":
        cmd_kill()
    elif c == "dev":
        cmd_dev(a[1:])
    elif c == "k":
        cmd_vkeys(a[1:])
    elif c == "events":
        tail(os.path.join(MOD, "events.log"), int(a[1]) if len(a) > 1 else 15)
    elif c == "status":
        hwnd = find_window()
        print("pids", game_pids(), "window", hwnd, client_rect(hwnd) if hwnd else None)


if __name__ == "__main__":
    main()
