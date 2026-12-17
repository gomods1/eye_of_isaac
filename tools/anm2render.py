"""Render frames of an Isaac .anm2 animation to PNG, for writing scene descriptions (rule 26).

Usage:
  python tools/anm2render.py <file.anm2> <animation> <out_dir> [--every SECONDS] [--sheet N]
      [--size WxH] [--origin X,Y]

Writes one PNG per sampled time (t_<seconds>.png) and contact sheets of N frames each
(sheet_<k>.png) labelled with the time, so a long cutscene can be looked at in a few images.
The game files stay where they are (re/, gitignored); nothing rendered here is shipped.

Model (from the anm2 XML): spritesheets, layers bound to a sheet, a root animation (whole-scene
transform) and per-layer key frames with Delay (frames), crop rectangle, pivot, position,
scale (percent), rotation (degrees), tint and alpha (0-255), and Interpolated (linear blend to the
next key). 30 frames per second unless the Info says otherwise.
"""
import argparse, math, os, re, xml.etree.ElementTree as ET
from PIL import Image, ImageDraw

def f(e, k, d=0.0):
    v = e.get(k)
    return float(v) if v not in (None, "") else d

def keyframes(node):
    out, t = [], 0
    for fr in node.findall("Frame"):
        d = int(f(fr, "Delay", 1))
        out.append((t, d, fr))
        t += d
    return out

def sample(keys, frame):
    """Attributes of a layer at `frame` (None when outside the keys or invisible)."""
    for i, (t, d, fr) in enumerate(keys):
        if t <= frame < t + d:
            if fr.get("Visible") == "false":
                return None
            a = {k: f(fr, k) for k in ("XPosition", "YPosition", "XPivot", "YPivot", "XCrop", "YCrop", "Width",
                                       "Height", "XScale", "YScale", "Rotation", "RedTint", "GreenTint", "BlueTint",
                                       "AlphaTint")}
            if fr.get("Interpolated") == "true" and i + 1 < len(keys):
                nxt = keys[i + 1][2]
                u = (frame - t) / d
                for k in ("XPosition", "YPosition", "XScale", "YScale", "Rotation", "RedTint", "GreenTint",
                          "BlueTint", "AlphaTint"):
                    a[k] = a[k] + (f(nxt, k) - a[k]) * u
            return a
    return None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("anm2"); ap.add_argument("anim"); ap.add_argument("out")
    ap.add_argument("--every", type=float, default=1.0)
    ap.add_argument("--sheet", type=int, default=12)
    ap.add_argument("--size", default="427x240")
    ap.add_argument("--origin", default="center")
    a = ap.parse_args()
    W, H = (int(x) for x in a.size.split("x"))
    ox, oy = (W / 2, H / 2) if a.origin == "center" else (float(x) for x in a.origin.split(","))
    root = ET.parse(a.anm2).getroot()
    base = os.path.dirname(os.path.abspath(a.anm2))
    fps = float(root.find("Info").get("Fps") or 30)
    sheets = {}
    for s in root.iter("Spritesheet"):
        p = os.path.join(base, s.get("Path").replace("\\", "/"))
        if not os.path.exists(p):   # case differs on disk (Intro6.png / intro6.png)
            d, n = os.path.split(p)
            for c in os.listdir(d):
                if c.lower() == n.lower(): p = os.path.join(d, c)
        sheets[s.get("Id")] = Image.open(p).convert("RGBA") if os.path.exists(p) else None
    layer_sheet = {l.get("Id"): l.get("SpritesheetId") for l in root.iter("Layer")}
    layer_name = {l.get("Id"): l.get("Name") for l in root.iter("Layer")}
    anim = next(x for x in root.iter("Animation") if x.get("Name") == a.anim)
    total = int(anim.get("FrameNum"))
    rootkeys = keyframes(anim.find("RootAnimation"))
    layers = [(la.get("LayerId"), keyframes(la)) for la in anim.find("LayerAnimations").findall("LayerAnimation")
              if la.get("Visible") != "false"]
    os.makedirs(a.out, exist_ok=True)
    shots = []
    t = 0.0
    while t * fps < total:
        frame = int(t * fps)
        img = Image.new("RGBA", (W, H), (0, 0, 0, 255))
        r = sample(rootkeys, frame) or {"XPosition": 0, "YPosition": 0, "XScale": 100, "YScale": 100}
        for lid, keys in layers:
            at = sample(keys, frame)
            sheet = sheets.get(layer_sheet.get(lid))
            if not at or sheet is None or at["Width"] <= 0 or at["Height"] <= 0 or at["AlphaTint"] <= 0:
                continue
            crop = sheet.crop((int(at["XCrop"]), int(at["YCrop"]), int(at["XCrop"] + at["Width"]),
                               int(at["YCrop"] + at["Height"])))
            sx, sy = at["XScale"] / 100 * r["XScale"] / 100, at["YScale"] / 100 * r["YScale"] / 100
            if sx == 0 or sy == 0:
                continue
            w, h = max(1, int(abs(crop.width * sx))), max(1, int(abs(crop.height * sy)))
            piece = crop.resize((w, h), Image.NEAREST)
            if sx < 0: piece = piece.transpose(Image.FLIP_LEFT_RIGHT)
            if sy < 0: piece = piece.transpose(Image.FLIP_TOP_BOTTOM)
            # Tint (multiply) and alpha.
            rt, gt, bt, al = at["RedTint"] / 255, at["GreenTint"] / 255, at["BlueTint"] / 255, at["AlphaTint"] / 255
            if (rt, gt, bt, al) != (1, 1, 1, 1):
                ch = piece.split()
                ch = [c.point(lambda v, m=m: int(min(255, v * m))) for c, m in zip(ch, (rt, gt, bt, al))]
                piece = Image.merge("RGBA", ch)
            px, py = at["XPivot"] * abs(sx), at["YPivot"] * abs(sy)
            if at["Rotation"]:
                # Rotate about the pivot: expand, then place so the pivot lands on the position.
                big = Image.new("RGBA", (w * 3, h * 3), (0, 0, 0, 0))
                big.paste(piece, (w, h))
                cx, cy = w + px, h + py
                big = big.rotate(-at["Rotation"], center=(cx, cy), resample=Image.BICUBIC)
                dx = ox + r["XPosition"] + at["XPosition"] - cx
                dy = oy + r["YPosition"] + at["YPosition"] - cy
                img.alpha_composite(big, (0, 0), None) if False else img.paste(big, (int(dx), int(dy)), big)
            else:
                dx = ox + r["XPosition"] + at["XPosition"] - px
                dy = oy + r["YPosition"] + at["YPosition"] - py
                img.paste(piece, (int(round(dx)), int(round(dy))), piece)
        name = os.path.join(a.out, "t_%06.1f.png" % t)
        img.convert("RGB").save(name)
        shots.append((t, img.convert("RGB")))
        t += a.every
    # Contact sheets: 3 columns, labelled.
    cols = 3
    for k in range(0, len(shots), a.sheet):
        group = shots[k:k + a.sheet]
        rows = math.ceil(len(group) / cols)
        sheet = Image.new("RGB", (cols * W, rows * (H + 14)), "white")
        d = ImageDraw.Draw(sheet)
        for i, (tt, im) in enumerate(group):
            x, y = (i % cols) * W, (i // cols) * (H + 14)
            d.text((x + 3, y), "%d:%04.1f" % (tt // 60, tt % 60), fill="black")
            sheet.paste(im, (x, y + 14))
        sheet.save(os.path.join(a.out, "sheet_%02d.png" % (k // a.sheet)))
    print(len(shots), "frames,", total, "anim frames at", fps, "fps; sheets in", a.out)

if __name__ == "__main__":
    main()
