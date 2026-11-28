"""Lists the keys each languages/*.txt file is missing compared with english.txt.

Run from the repository root: python tools/lang_coverage.py
Exit code 1 when any language is missing a key, so it can guard a release.
"""
import os
import sys

LANG_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "languages")


def keys(path):
    with open(path, "rb") as f:
        raw = f.read()
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        print(f"{os.path.basename(path)}: not UTF-8; Clipnik reads it as UTF-8 (FileEncoding), so accents will break")
        text = raw.decode("cp1252")
    out = set()
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        p = line.find("=")
        if p > 0:
            out.add(line[:p].strip())
    return out


def main():
    en = keys(os.path.join(LANG_DIR, "english.txt"))
    bad = False
    for name in sorted(os.listdir(LANG_DIR)):
        if not name.endswith(".txt") or name == "english.txt":
            continue
        missing = sorted(en - keys(os.path.join(LANG_DIR, name)))
        print(f"{name}: {len(en) - len(missing)}/{len(en)} keys" + (f", missing: {', '.join(missing)}" if missing else ""))
        bad = bad or bool(missing)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
