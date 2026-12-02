# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Checks the three language files in shared/l10n (development tool, not shipped).

Rules: same keys everywhere, no empty text, the same {placeholders} in every language,
and Gujarati / Hindi text must really use Gujarati / Devanagari letters.
Run: python3 check.py
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
L10N = os.path.join(HERE, "..", "..", "shared", "l10n")
LATIN_OK = {"app_name"}
SCRIPTS = {"gu": (0x0A80, 0x0AFF), "hi": (0x0900, 0x097F)}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def strings(d):
    return {k: v for k, v in d.items() if not k.startswith("@")}


def placeholders(text):
    return set(re.findall(r"\{(\w+)\}", text))


def check(files):
    """files: {'en': dict, 'gu': dict, 'hi': dict}. Returns a list of problems."""
    problems = []
    en = strings(files["en"])
    for loc, d in files.items():
        if d.get("@@locale") != loc:
            problems.append(f"{loc}: wrong @@locale")
        s = strings(d)
        s.pop("@@locale", None)
        extra = set(s) - (set(en) - {"@@locale"})
        missing = (set(en) - {"@@locale"}) - set(s)
        for key in sorted(missing):
            problems.append(f"{loc}: missing key {key}")
        for key in sorted(extra):
            problems.append(f"{loc}: extra key {key}")
        for key, text in s.items():
            if not isinstance(text, str) or not text.strip():
                problems.append(f"{loc}: empty text for {key}")
                continue
            if key in en and placeholders(text) != placeholders(en[key]):
                problems.append(f"{loc}: placeholders differ in {key}")
            if loc in SCRIPTS and key not in LATIN_OK:
                lo, hi = SCRIPTS[loc]
                if not any(lo <= ord(c) <= hi for c in text):
                    problems.append(f"{loc}: {key} has no {loc} script letters")
    return problems


def main():
    files = {loc: load(os.path.join(L10N, f"app_{loc}.arb")) for loc in ("en", "gu", "hi")}
    problems = check(files)
    for p in problems:
        print("PROBLEM:", p)
    count = len([k for k in files["en"] if not k.startswith("@")]) 
    print(f"{count} entries per language, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
