"""Syntax-check every Lua file of the mod, or of the folder given (uses lupa's embedded Lua; the game runs Lua 5.4)."""
import glob, os, sys
import lupa
root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mod", "IsaacAccess")
rt = lupa.LuaRuntime()
check = rt.eval("function(src, name) local f, err = load(src, name) return err end")
bad = 0
for f in sorted(glob.glob(os.path.join(root, "**", "*.lua"), recursive=True)):
    err = check(open(f, encoding="utf-8").read(), "@" + os.path.relpath(f, root))
    if err:
        print("ERR", err)
        bad += 1
print("lua files ok" if not bad else f"{bad} file(s) with errors")
sys.exit(1 if bad else 0)
