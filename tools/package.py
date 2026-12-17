"""Builds a release of the mod.

    python tools/package.py v0.3.0 [--no-build]

1. native\\build.cmd (bridge and speech host; --no-build packages the ones already built)
2. out\\stage: the mod without its development helpers. Dev is set to false, probe.lua and
   devcmd.lua are left out (devcmd.lua runs any Lua written to a file: never ship it), and the
   tag's version goes into main.lua and metadata.xml.
3. syntax check of the staged files, and the language table check
4. out\\EyeOfIsaac-<tag>.zip, laid out like the game folder (mods\\IsaacAccess\\...). The
   installer (..\\installer, IsaacAccessibilityInstaller.exe) extracts it there.
"""
import argparse
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD = ROOT / "mod" / "IsaacAccess"
OUT = ROOT / "out"
STAGE = OUT / "stage"
DEV_SCRIPTS = {"probe": "Probe", "devcmd": "DevCmd"}
BRIDGE = ["isaacaccess_bridge.dll", "SpeechHost.exe", "prism.dll"]
MINIAUDIO = ROOT / "native" / "third_party" / "miniaudio" / "miniaudio.h"


def prism_dir():
    """The same folder native\\build.cmd uses: %PRISM%, else the default written there."""
    import os
    if os.environ.get("PRISM"):
        return Path(os.environ["PRISM"])
    text = (ROOT / "native" / "build.cmd").read_text(encoding="utf-8")
    return Path(re.search(r"if not defined PRISM set PRISM=(.+)", text).group(1).strip())


def replace_once(text, pattern, new, what):
    text, n = re.subn(pattern, lambda _: new, text)
    if n != 1:
        sys.exit(f"expected one {what}, found {n}")
    return text


def stage(version):
    if STAGE.exists():
        shutil.rmtree(STAGE)
    dst = STAGE / "mods" / "IsaacAccess"
    dst.mkdir(parents=True)

    # Only what is listed here ships: logs, dumps and command files of a running mod never do.
    (dst / "scripts" / "lang").mkdir(parents=True)
    for f in MOD.glob("scripts/*.lua"):
        if f.stem not in DEV_SCRIPTS:
            shutil.copyfile(f, dst / "scripts" / f.name)
    for f in MOD.glob("scripts/lang/*.lua"):
        shutil.copyfile(f, dst / "scripts" / "lang" / f.name)
    (dst / "bridge" / "cues").mkdir(parents=True)
    for name in BRIDGE:
        shutil.copyfile(MOD / "bridge" / name, dst / "bridge" / name)
    for f in MOD.glob("bridge/cues/*.wav"):
        shutil.copyfile(f, dst / "bridge" / "cues" / f.name)
    shutil.copyfile(ROOT / "README.md", dst / "README.md")

    main = (MOD / "main.lua").read_text(encoding="utf-8")
    main = replace_once(main, r"\bDev = true,[^\n]*", "Dev = false,", "Dev flag")
    main = replace_once(main, r'\bVersion = "[^"]*"', f'Version = "{version}"', "mod version")
    for script, name in DEV_SCRIPTS.items():
        main = replace_once(main, rf'IsaacAccess\.{name} = include\("scripts/{script}"\)\n', "",
                            f"include of {script}.lua")
    (dst / "main.lua").write_text(main, encoding="utf-8", newline="\n")
    meta = (MOD / "metadata.xml").read_text(encoding="utf-8")
    meta = replace_once(meta, r"<version>[^<]*</version>", f"<version>{version}</version>", "metadata version")
    (dst / "metadata.xml").write_text(meta, encoding="utf-8", newline="\n")

    licenses = dst / "licenses"
    prism = prism_dir()
    shutil.copytree(prism / "LICENSES", licenses / "prism" / "LICENSES")
    shutil.copyfile(prism / "NOTICE", licenses / "prism" / "NOTICE")
    header = MINIAUDIO.read_text(encoding="utf-8")
    text = header[header.rindex("This software is available as a choice"):].rsplit("*/", 1)[0]
    (licenses / "miniaudio.txt").write_text(text, encoding="utf-8", newline="\n")
    return dst


def check(dst):
    lua = "".join(f.read_text(encoding="utf-8") for f in dst.rglob("*.lua"))
    if "Dev = true" in lua or 'include("scripts/devcmd")' in lua or (dst / "scripts" / "devcmd.lua").exists():
        sys.exit("development helpers are still in the package")
    included = set(re.findall(r'include\("scripts/(\w+)"\)', (dst / "main.lua").read_text(encoding="utf-8")))
    missing = [n for n in sorted(included) if not (dst / "scripts" / f"{n}.lua").exists()]
    if missing or not included:
        sys.exit(f"main.lua includes missing scripts: {missing}")
    cues = [f for f in (dst / "bridge" / "cues").glob("*.wav")]
    if len(cues) < 11 or len(list((dst / "scripts" / "lang").glob("*.lua"))) != 8:
        sys.exit("cue sounds or language tables are missing")
    subprocess.run([sys.executable, str(ROOT / "tools" / "luacheck.py"), str(dst)], check=True)
    subprocess.run([sys.executable, str(ROOT / "tools" / "loccheck.py")], check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tag", help="release tag, e.g. v0.3.0")
    ap.add_argument("--no-build", action="store_true", help="use the bridge files already built")
    args = ap.parse_args()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.tag):
        sys.exit("tag must look like v1.2.3")

    if not args.no_build:
        subprocess.run(["cmd", "/c", str(ROOT / "native" / "build.cmd")], check=True)

    dst = stage(args.tag[1:])
    check(dst)

    zip_path = OUT / f"EyeOfIsaac-{args.tag}.zip"
    files = sorted(f for f in STAGE.rglob("*") if f.is_file())
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for f in files:
            z.write(f, f.relative_to(STAGE).as_posix())
    print(f"{zip_path} ({zip_path.stat().st_size:,} bytes, {len(files)} files)")


if __name__ == "__main__":
    main()
