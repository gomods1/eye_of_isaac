"""Release check: every language table has exactly the keys of en.lua (START_HERE 14)."""
import glob, os, re, sys
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mod", "IsaacAccess", "scripts", "lang")
def keys(p): return set(re.findall(r'(\w+)\s*=\s*"', open(p, encoding="utf-8").read()))
en = keys(os.path.join(root, "en.lua"))
bad = 0
for f in sorted(glob.glob(os.path.join(root, "*.lua"))):
    k = keys(f)
    missing, extra = sorted(en - k), sorted(k - en)
    print(os.path.basename(f), len(k), "keys", "missing:", missing or "-", "extra:", extra or "-")
    bad += bool(missing or extra)
print("languages present:", [os.path.basename(f)[:-4] for f in glob.glob(os.path.join(root, "*.lua"))], "of 8 the game supports")
sys.exit(1 if bad else 0)
