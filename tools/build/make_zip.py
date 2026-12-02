# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Makes the one zip per system of a TEST build (docs/v3/19 and docs/v3/34).

Usage: python3 make_zip.py <android|windows> <folder> <tag>

<folder> is releases/<system> after build.sh and package_release.py have run. The zip is written to
<folder>/RemoteLinkDesk-test-<tag>-<system>.zip and contains:

  direct/            files that run without a store (Android: the .apk; Windows: the unzipped program)
  store/             files for a store (Android: the .aab; Windows: a note, the Store package is not built yet)
  BUILD-INFO.txt     what was built, from which commit, with which Flutter
  SHA256SUMS.txt     checksum of every other file in the zip
  INSTALL.txt        how to install, in English and Gujarati

It refuses to make a zip that would be useless: no .apk or no .aab (or an .apk without the Rust core) for
Android; no .exe, no rld_ffi.dll, or a program smaller than 1 MB, for Windows (the build of 2026-10-27 made an empty Windows zip without anybody noticing).
Development and build tool only, never shipped.
"""
import hashlib
import os
import sys
import zipfile

MIN_WINDOWS_BYTES = 1024 * 1024  # the Flutter engine alone is bigger than this
WINDOWS_DIR = "direct/RemoteLinkDesk-windows/"


class PackError(Exception):
    pass


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def _one(folder, suffix):
    names = sorted(n for n in os.listdir(folder) if n.lower().endswith(suffix) and os.path.isfile(os.path.join(folder, n)))
    if len(names) != 1:
        raise PackError("expected exactly one %s file in %s, found %d" % (suffix, folder, len(names)))
    return names[0]


ANDROID_CORE = "lib/arm64-v8a/librld_ffi.so"
WINDOWS_CORE = "rld_ffi.dll"


def collect_android(folder):
    """Entries are (name in the zip, source). A source is a file path (str) or bytes."""
    apk = _one(folder, ".apk")
    aab = _one(folder, ".aab")
    # Without the Rust core the app only shows screens: refuse such a build (docs/v3/35).
    try:
        with zipfile.ZipFile(os.path.join(folder, apk)) as z:
            if ANDROID_CORE not in z.namelist():
                raise PackError("the .apk has no Rust core (%s): the app would not connect to anything" % ANDROID_CORE)
    except zipfile.BadZipFile:
        raise PackError("%s is not a zip file" % apk)
    return [("direct/" + apk, os.path.join(folder, apk)), ("store/" + aab, os.path.join(folder, aab))], apk


NOT_AVAILABLE_WINDOWS = (
    "The Microsoft Store package (.msix) is not built yet.\n"
    "It needs a Microsoft developer account and a signing certificate (docs/v3/19). Planned.\n"
    "\n"
    "Microsoft Store package (.msix) હજી બન્યું નથી.\n"
    "તેના માટે Microsoft developer account અને signing certificate જોઈએ. Planned.\n"
)


def collect_windows(folder):
    inner_name = _one(folder, "-test.zip")
    inner_path = os.path.join(folder, inner_name)
    try:
        inner = zipfile.ZipFile(inner_path)
    except zipfile.BadZipFile:
        raise PackError("%s is not a zip file" % inner_name)
    entries = []
    exe = None
    total = 0
    with inner:
        for info in inner.infolist():
            name = info.filename
            if name.endswith("/"):
                continue
            if name.startswith("/") or ".." in name.split("/") or "\\" in name:
                raise PackError("unsafe name inside %s: %s" % (inner_name, name))
            total += info.file_size
            if name.lower().endswith(".exe") and "/" not in name and exe is None:
                exe = name
            entries.append((WINDOWS_DIR + name, ("zip", inner_path, name)))
    if exe is None:
        raise PackError("the Windows build has no .exe at the top of the program folder (%d files)" % len(entries))
    if not any(arc == WINDOWS_DIR + WINDOWS_CORE for arc, _ in entries):
        raise PackError("the Windows build has no Rust core (%s): the app would not connect to anything" % WINDOWS_CORE)
    if total < MIN_WINDOWS_BYTES:
        raise PackError("the Windows program is only %d bytes: the build is empty or broken" % total)
    entries.append(("store/NOT-AVAILABLE.txt", NOT_AVAILABLE_WINDOWS.encode("utf-8")))
    return entries, exe


def install_text(platform, main_file):
    if platform == "android":
        en = (
            "RemoteLinkDesk TEST BUILD for Android (not a store release)\n"
            "\n"
            "1. Unzip this file and copy direct/%s to your phone.\n"
            "2. Tap the .apk file. If Android asks, allow installing apps from this source (your browser or Files app).\n"
            "3. The file in store/ (.aab) is only for Google Play. You cannot install it by tapping it.\n"
            "4. This test build is signed with a debug key. Later releases are signed with the real key.\n"
        ) % main_file
        gu = (
            "RemoteLinkDesk TEST build (Android), store release નથી\n"
            "\n"
            "1. આ zip ખોલો અને direct ફોલ્ડરની %s ફાઇલ તમારા ફોનમાં નાખો.\n"
            "2. .apk ફાઇલ પર tap કરો. Android પૂછે તો આ source (browser અથવા Files app) ને app install કરવાની મંજૂરી આપો.\n"
            "3. store ફોલ્ડરની .aab ફાઇલ ફક્ત Google Play માટે છે. તેના પર tap કરવાથી install નહીં થાય.\n"
            "4. આ test build debug key થી સહી કરેલી છે. પછીની releases સાચી key થી સહી થશે.\n"
        ) % main_file
    else:
        en = (
            "RemoteLinkDesk TEST BUILD for Windows (not a store release)\n"
            "\n"
            "1. Unzip this file anywhere (for example on the Desktop).\n"
            "2. Open the folder direct/RemoteLinkDesk-windows and run %s.\n"
            "3. Windows SmartScreen may warn because the file is not signed yet. Choose More info, then Run anyway.\n"
            "4. Do not move the .exe out of its folder: it needs the other files next to it.\n"
            "5. store/ has only a note: the Microsoft Store package is not built yet.\n"
        ) % main_file
        gu = (
            "RemoteLinkDesk TEST build (Windows), store release નથી\n"
            "\n"
            "1. આ zip કોઈ પણ જગ્યાએ ખોલો (જેમ કે Desktop પર).\n"
            "2. direct/RemoteLinkDesk-windows ફોલ્ડર ખોલો અને %s ચલાવો.\n"
            "3. ફાઇલ હજી signed નથી, એટલે Windows SmartScreen ચેતવણી આપી શકે. More info અને પછી Run anyway દબાવો.\n"
            "4. .exe ફાઇલને તેના ફોલ્ડરમાંથી બહાર ન લઈ જાઓ: તેને બાજુની ફાઇલો જોઈએ.\n"
            "5. store ફોલ્ડરમાં ફક્ત એક નોંધ છે: Microsoft Store package હજી બન્યું નથી.\n"
        ) % main_file
    return en + "\n----\n\n" + gu


def make_zip(platform, folder, tag):
    if platform == "android":
        entries, main_file = collect_android(folder)
    elif platform == "windows":
        entries, main_file = collect_windows(folder)
    else:
        raise PackError("unknown system: %s (only android and windows)" % platform)
    info_path = os.path.join(folder, "BUILD-INFO.txt")
    if not os.path.isfile(info_path):
        raise PackError("BUILD-INFO.txt is missing: run package_release.py first")
    out = os.path.join(folder, "RemoteLinkDesk-test-%s-%s.zip" % (tag, platform))
    if os.path.exists(out):
        os.remove(out)
    sums = []
    inner_open = {}
    try:
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            for arc, src in entries:
                if isinstance(src, bytes):
                    z.writestr(arc, src)
                    sums.append((sha256_bytes(src), arc))
                elif isinstance(src, tuple):
                    _, inner_path, member = src
                    if inner_path not in inner_open:
                        inner_open[inner_path] = zipfile.ZipFile(inner_path)
                    data = inner_open[inner_path].read(member)
                    z.writestr(arc, data)
                    sums.append((sha256_bytes(data), arc))
                else:
                    z.write(src, arc)
                    sums.append((sha256_file(src), arc))
            z.write(info_path, "BUILD-INFO.txt")
            sums.append((sha256_file(info_path), "BUILD-INFO.txt"))
            text = install_text(platform, main_file).encode("utf-8")
            z.writestr("INSTALL.txt", text)
            sums.append((sha256_bytes(text), "INSTALL.txt"))
            lines = "".join("%s  %s\n" % (digest, arc) for digest, arc in sorted(sums, key=lambda x: x[1]))
            z.writestr("SHA256SUMS.txt", lines.encode("utf-8"))
    finally:
        for z in inner_open.values():
            z.close()
    return out


def main(argv):
    if len(argv) != 4:
        print(__doc__)
        return 2
    try:
        out = make_zip(argv[1], argv[2], argv[3])
    except (PackError, OSError) as e:
        print("ERROR:", e)
        return 1
    print("zip: %s (%.1f MB)" % (out, os.path.getsize(out) / (1024 * 1024)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
