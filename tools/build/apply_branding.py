# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Puts the RemoteLinkDesk icons, names and splash colour into the platform folders that
`flutter create` generates. Safe to run twice. Missing patterns only give a WARN line.

Usage: python3 apply_branding.py <android|ios|macos|windows|linux> [repo_root] [app_dir]
"""
import os
import re
import shutil
import sys

NAME = "RemoteLinkDesk"
NAVY = "#0A1330"
LAUNCH_XML = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <item>\n        <shape android:shape="rectangle">\n'
    f'            <solid android:color="{NAVY}"/>\n'
    '        </shape>\n    </item>\n</layer-list>\n'
)


def copy_tree(src, dst):
    count = 0
    for base, _dirs, files in os.walk(src):
        rel = os.path.relpath(base, src)
        target = dst if rel == "." else os.path.join(dst, rel)
        os.makedirs(target, exist_ok=True)
        for name in files:
            shutil.copyfile(os.path.join(base, name), os.path.join(target, name))
            count += 1
    return count


def edit(path, pattern, replacement, notes, label):
    if not os.path.exists(path):
        notes.append(f"WARN: {label}: file not found ({os.path.basename(path)})")
        return
    with open(path, encoding="utf-8") as f:
        text = f.read()
    new, n = re.subn(pattern, replacement, text)
    if n == 0:
        notes.append(f"WARN: {label}: pattern not found in {os.path.basename(path)}")
        return
    with open(path, "w", encoding="utf-8") as f:
        f.write(new)
    notes.append(f"OK: {label} ({n} change)")


def apply(platform, repo_root, app_dir):
    notes = []
    icons = os.path.join(repo_root, "assets", "icons")
    if platform == "android":
        res = os.path.join(app_dir, "android", "app", "src", "main", "res")
        n = copy_tree(os.path.join(icons, "android", "res"), res)
        notes.append(f"OK: {n} Android icon files copied")
        edit(os.path.join(app_dir, "android", "app", "src", "main", "AndroidManifest.xml"),
             r'android:label="[^"]*"', f'android:label="{NAME}"', notes, "app name")
        for base, _dirs, files in os.walk(res):
            if "launch_background.xml" in files and os.path.basename(base).startswith("drawable"):
                with open(os.path.join(base, "launch_background.xml"), "w", encoding="utf-8") as f:
                    f.write(LAUNCH_XML)
                notes.append(f"OK: navy start background in {os.path.basename(base)}")
    elif platform in ("ios", "macos"):
        folder = "Runner"
        target = os.path.join(app_dir, platform, folder, "Assets.xcassets", "AppIcon.appiconset")
        if os.path.isdir(target):
            shutil.rmtree(target)
        n = copy_tree(os.path.join(icons, platform, "AppIcon.appiconset"), target)
        notes.append(f"OK: {n} {platform} icon files copied")
        if platform == "ios":
            plist = os.path.join(app_dir, "ios", "Runner", "Info.plist")
            for key in ("CFBundleDisplayName", "CFBundleName"):
                edit(plist, rf"(<key>{key}</key>\s*<string>)[^<]*(</string>)", rf"\g<1>{NAME}\g<2>", notes, key)
        else:
            edit(os.path.join(app_dir, "macos", "Runner", "Configs", "AppInfo.xcconfig"),
                 r"PRODUCT_NAME = .*", f"PRODUCT_NAME = {NAME}", notes, "app name")
    elif platform == "windows":
        dst = os.path.join(app_dir, "windows", "runner", "resources", "app_icon.ico")
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(os.path.join(icons, "windows", "app_icon.ico"), dst)
        notes.append("OK: app_icon.ico copied")
        edit(os.path.join(app_dir, "windows", "runner", "main.cpp"),
             r'L"remote_link_desk"', f'L"{NAME}"', notes, "window title")
        edit(os.path.join(app_dir, "windows", "runner", "Runner.rc"),
             r'(VALUE "(?:FileDescription|InternalName|ProductName)", ")remote_link_desk(")',
             rf"\g<1>{NAME}\g<2>", notes, "file properties")
    elif platform == "linux":
        n = copy_tree(os.path.join(icons, "linux"), os.path.join(app_dir, "linux", "icons"))
        notes.append(f"OK: {n} Linux icon files copied")
        edit(os.path.join(app_dir, "linux", "runner", "my_application.cc"),
             r'"remote_link_desk"', f'"{NAME}"', notes, "window title")
    else:
        notes.append(f"WARN: unknown platform {platform}")
    return notes


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    root = argv[2] if len(argv) > 2 else os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    app = argv[3] if len(argv) > 3 else os.path.join(root, "app")
    for line in apply(argv[1], root, app):
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
