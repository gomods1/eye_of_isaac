"""Adds or replaces string keys in the mod's language tables (scripts/lang/*.lua).

Usage: python tools/addkeys.py spec.json

spec.json: a list of entries
  {"key": "buffer_switch_one", "after": "buffer_switch",
   "en": "{name}, 1 item", "es": "{name}, 1 elemento", "fr": "...", ...}
A key already present in a table is replaced in place; otherwise it is inserted on its own line
after the line that defines "after" (or before the closing brace when "after" is missing).
Languages not given in an entry are left alone (loccheck.py reports them).
"""
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mod", "IsaacAccess", "scripts", "lang")
LANGS = ["en", "es", "fr", "de", "ru", "jp", "kr", "zh"]


def lua_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def apply(path, key, value, after):
    text = open(path, encoding="utf-8").read()
    line = f"    {key} = {lua_string(value)},"
    pat = re.compile(r'(?m)^(\s*)' + re.escape(key) + r'\s*=\s*"(?:[^"\\]|\\.)*",?[ \t]*$')
    if pat.search(text):
        text = pat.sub(lambda m: line, text, count=1)
    elif re.search(r'(?<![\w])' + re.escape(key) + r'\s*=\s*"', text):
        # Defined inside a line holding several keys: replace just that assignment.
        text = re.sub(r'(?<![\w])' + re.escape(key) + r'\s*=\s*"(?:[^"\\]|\\.)*"',
                      lambda m: f"{key} = {lua_string(value)}", text, count=1)
    else:
        m = None
        if after:
            m = re.search(r'(?m)^.*(?<![\w])' + re.escape(after) + r'\s*=\s*"(?:[^"\\]|\\.)*".*$', text)
        if m:
            text = text[:m.end()] + "\n" + line + text[m.end():]
        else:
            idx = text.rstrip().rfind("}")
            text = text[:idx] + line + "\n" + text[idx:]
    open(path, "w", encoding="utf-8").write(text)


def main():
    spec = json.load(open(sys.argv[1], encoding="utf-8"))
    for entry in spec:
        for lang in LANGS:
            if lang in entry:
                apply(os.path.join(ROOT, lang + ".lua"), entry["key"], entry[lang], entry.get("after"))
    print("applied", len(spec), "entries")


if __name__ == "__main__":
    main()
