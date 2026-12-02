# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Writes BUILD-INFO.txt and SHA256SUMS.txt for a release folder and refuses files that are too
big (90 MB for git; change it with the environment variable RLD_SIZE_LIMIT_MB). Usage: python3 package_release.py <platform> <folder> [flutter_version]
"""
import datetime
import hashlib
import os
import sys

LIMIT_BYTES = 90 * 1024 * 1024  # GitHub blocks files above 100 MB
SKIP = {"BUILD-INFO.txt", "SHA256SUMS.txt"}
NOTES = {
    "android": "Signed with the DEBUG key: installs on a phone for testing, but cannot be uploaded to Google Play.",
    "windows": "Not signed: Windows SmartScreen may warn. Choose More info, then Run anyway. Unzip and run the .exe.",
    "linux": "Unpack the archive and run ./remote_link_desk from the bundle folder.",
    "macos": "Not notarized: macOS shows a warning. Right-click the app and choose Open.",
    "ios": "Not signed: this cannot be installed on a normal iPhone. It only proves the iOS build works.",
}


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def release_files(folder):
    return sorted(n for n in os.listdir(folder) if n not in SKIP and os.path.isfile(os.path.join(folder, n)))


def check_sizes(folder, names, limit=LIMIT_BYTES):
    too_big = [n for n in names if os.path.getsize(os.path.join(folder, n)) > limit]
    if too_big:
        raise ValueError("too big to commit to git (over %d MB): %s" % (limit // (1024 * 1024), ", ".join(too_big)))


def build_info(platform, folder, names, flutter_version, commit, when):
    lines = [
        "RemoteLinkDesk TEST BUILD (not a store release)",
        f"Platform: {platform}",
        f"Built (UTC): {when}",
        f"Source commit: {commit}",
        f"Flutter: {flutter_version}",
        f"Note: {NOTES.get(platform, 'Test build.')}",
        "Test build: pairing two devices on the same Wi-Fi and a live ping are built (docs/v3/35). Screen sharing, input, clipboard and files are not built yet.",
        "",
        "Files:",
    ]
    for n in names:
        size = os.path.getsize(os.path.join(folder, n))
        lines.append(f"  {n}  {size / (1024 * 1024):.1f} MB  sha256 {sha256_file(os.path.join(folder, n))}")
    return "\n".join(lines) + "\n"


def package(platform, folder, flutter_version="unknown", commit=None, when=None, limit=LIMIT_BYTES):
    names = release_files(folder)
    if not names:
        raise ValueError("no release files found in " + folder)
    check_sizes(folder, names, limit)
    commit = commit or os.environ.get("GITHUB_SHA", "unknown")[:10]
    when = when or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M")
    with open(os.path.join(folder, "SHA256SUMS.txt"), "w", encoding="utf-8") as f:
        for n in names:
            f.write(f"{sha256_file(os.path.join(folder, n))}  {n}\n")
    info = build_info(platform, folder, names, flutter_version, commit, when)
    with open(os.path.join(folder, "BUILD-INFO.txt"), "w", encoding="utf-8") as f:
        f.write(info)
    return names


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    # The default (90 MB) is for files that are committed to git. The build workflow that publishes a
    # GitHub Release sets RLD_SIZE_LIMIT_MB (a Release file may be up to 2 GB).
    try:
        limit = int(os.environ.get("RLD_SIZE_LIMIT_MB", "90")) * 1024 * 1024
    except ValueError:
        print("ERROR: RLD_SIZE_LIMIT_MB must be a whole number")
        return 2
    try:
        names = package(argv[1], argv[2], argv[3] if len(argv) > 3 else "unknown", limit=limit)
    except ValueError as e:
        print("ERROR:", e)
        return 1
    print("packaged:", ", ".join(names))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
