#!/usr/bin/env python3
"""Turn Android auto-backup OFF in AndroidManifest.xml (idempotent), or check it.

Why (D-075): the device signing key lives in the Android Keystore through
flutter_secure_storage. The plugin README says Android's default Google Drive
backup can restore its data on a new phone where the Keystore key does not
exist ("Failed to unwrap key"), and it also copies encrypted app data off the
phone. We never want the key material in a cloud backup, so:
`android:allowBackup="false"` on <application>.

  python3 scripts/patch_android_security.py            # patch the manifest
  python3 scripts/patch_android_security.py --check    # exit 1 if not "false"

Only the allowBackup attribute is touched.
"""
import argparse
import re
import sys

DEFAULT_MANIFEST = "android/app/src/main/AndroidManifest.xml"
APP_RE = re.compile(r"<application\b[^>]*>", re.S)
BACKUP_RE = re.compile(r'android:allowBackup\s*=\s*"([^"]*)"')


def current_value(text):
    """Returns the allowBackup value ('true'/'false'/...) or None if absent."""
    m = APP_RE.search(text)
    if not m:
        raise ValueError("no <application> tag found in the manifest")
    b = BACKUP_RE.search(m.group(0))
    return b.group(1) if b else None


def patch(text):
    """Returns (new_text, action) with action in added|updated|unchanged."""
    m = APP_RE.search(text)
    if not m:
        raise ValueError("no <application> tag found in the manifest")
    tag = m.group(0)
    b = BACKUP_RE.search(tag)
    if b:
        if b.group(1) == "false":
            return text, "unchanged"
        new_tag = BACKUP_RE.sub('android:allowBackup="false"', tag, count=1)
        action = "updated"
    else:
        new_tag = tag.replace(
            "<application", '<application\n        android:allowBackup="false"', 1
        )
        action = "added"
    return text[: m.start()] + new_tag + text[m.end():], action


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--manifest", default=DEFAULT_MANIFEST)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args(argv)
    try:
        text = open(args.manifest, encoding="utf-8").read()
    except OSError as e:
        print("error: cannot read %s: %s" % (args.manifest, e))
        return 2
    try:
        value = current_value(text)
        if args.check:
            if value == "false":
                print('OK: android:allowBackup="false"')
                return 0
            print("FAIL: android:allowBackup is %r, must be \"false\"" % value)
            return 1
        new_text, action = patch(text)
    except ValueError as e:
        print("error: %s" % e)
        return 2
    if action != "unchanged":
        open(args.manifest, "w", encoding="utf-8").write(new_text)
    print('%s: android:allowBackup="false"' % action)
    return 0


if __name__ == "__main__":
    sys.exit(main())
