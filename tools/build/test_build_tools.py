# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import io
import os
import tempfile
import unittest
import zipfile
from unittest import mock

import apply_branding as ab
import make_zip as mz
import package_release as pr

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


class BrandingTests(unittest.TestCase):
    def test_android(self):
        with tempfile.TemporaryDirectory() as app:
            main = os.path.join(app, "android", "app", "src", "main")
            write(os.path.join(main, "AndroidManifest.xml"), '<application android:label="remote_link_desk" android:icon="@mipmap/ic_launcher">')
            write(os.path.join(main, "res", "drawable", "launch_background.xml"), "<white/>")
            write(os.path.join(main, "res", "drawable-v21", "launch_background.xml"), "<white/>")
            notes = ab.apply("android", ROOT, app)
            self.assertIn('android:label="RemoteLinkDesk"', read(os.path.join(main, "AndroidManifest.xml")))
            self.assertTrue(os.path.exists(os.path.join(main, "res", "mipmap-xxxhdpi", "ic_launcher.png")))
            self.assertTrue(os.path.exists(os.path.join(main, "res", "mipmap-anydpi-v26", "ic_launcher.xml")))
            self.assertTrue(os.path.exists(os.path.join(main, "res", "drawable-xxhdpi", "ic_stat_notify.png")))
            self.assertIn("#0A1330", read(os.path.join(main, "res", "drawable", "launch_background.xml")))
            self.assertIn("#0A1330", read(os.path.join(main, "res", "drawable-v21", "launch_background.xml")))
            self.assertFalse([n for n in notes if n.startswith("WARN")])

    def test_ios_and_macos(self):
        with tempfile.TemporaryDirectory() as app:
            plist = os.path.join(app, "ios", "Runner", "Info.plist")
            write(plist, "<key>CFBundleDisplayName</key>\n\t<string>Remote Link Desk</string>\n<key>CFBundleName</key>\n\t<string>remote_link_desk</string>")
            old = os.path.join(app, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset", "old.png")
            write(old, "x")
            ab.apply("ios", ROOT, app)
            self.assertEqual(read(plist).count("RemoteLinkDesk"), 2)
            self.assertFalse(os.path.exists(old))
            self.assertTrue(os.path.exists(os.path.join(app, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset", "Contents.json")))
            xc = os.path.join(app, "macos", "Runner", "Configs", "AppInfo.xcconfig")
            write(xc, "PRODUCT_NAME = remote_link_desk\nOTHER = 1\n")
            ab.apply("macos", ROOT, app)
            self.assertIn("PRODUCT_NAME = RemoteLinkDesk", read(xc))
            self.assertTrue(os.path.exists(os.path.join(app, "macos", "Runner", "Assets.xcassets", "AppIcon.appiconset", "app_icon_1024.png")))

    def test_windows_and_linux(self):
        with tempfile.TemporaryDirectory() as app:
            cpp = os.path.join(app, "windows", "runner", "main.cpp")
            rc = os.path.join(app, "windows", "runner", "Runner.rc")
            write(cpp, 'if (!window.Create(L"remote_link_desk", origin, size)) {')
            write(rc, 'VALUE "FileDescription", "remote_link_desk" "\\0"\nVALUE "OriginalFilename", "remote_link_desk.exe" "\\0"')
            ab.apply("windows", ROOT, app)
            self.assertIn('L"RemoteLinkDesk"', read(cpp))
            self.assertIn('"FileDescription", "RemoteLinkDesk"', read(rc))
            self.assertIn("remote_link_desk.exe", read(rc))  # the real file name is kept
            self.assertTrue(os.path.getsize(os.path.join(app, "windows", "runner", "resources", "app_icon.ico")) > 1000)
            cc = os.path.join(app, "linux", "runner", "my_application.cc")
            write(cc, 'gtk_window_set_title(window, "remote_link_desk");')
            ab.apply("linux", ROOT, app)
            self.assertIn('"RemoteLinkDesk"', read(cc))
            self.assertTrue(os.path.exists(os.path.join(app, "linux", "icons", "remote_link_desk_256.png")))

    def test_missing_patterns_only_warn_and_running_twice_is_safe(self):
        with tempfile.TemporaryDirectory() as app:
            notes = ab.apply("windows", ROOT, app)
            self.assertTrue([n for n in notes if n.startswith("WARN")])
            ab.apply("windows", ROOT, app)


class PackageTests(unittest.TestCase):
    def test_package_writes_hashes_and_info(self):
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "a.apk"), "wb") as f:
                f.write(b"hello")
            names = pr.package("android", d, "Flutter 3.47.1", commit="abc123", when="2026-10-25 08:00")
            self.assertEqual(names, ["a.apk"])
            sums = read(os.path.join(d, "SHA256SUMS.txt"))
            self.assertIn("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824  a.apk", sums)
            info = read(os.path.join(d, "BUILD-INFO.txt"))
            self.assertIn("abc123", info)
            self.assertIn("DEBUG key", info)
            self.assertIn("Flutter 3.47.1", info)
            # running again does not hash the info files
            self.assertEqual(pr.package("android", d, "x", commit="c", when="w"), ["a.apk"])

    def test_big_files_and_empty_folders_are_refused(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError):
                pr.package("linux", d)
            with open(os.path.join(d, "big.bin"), "wb") as f:
                f.write(b"x")
            with self.assertRaises(ValueError):
                pr.check_sizes(d, ["big.bin"], limit=0)


def make_inner_zip(path, members):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in members:
            z.writestr(name, data)


def make_apk(path, core=True):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("classes.dex", b"dex")
        if core:
            z.writestr(mz.ANDROID_CORE, b"elf")


def android_folder(d, apk=True, aab=True, info=True, core=True):
    if apk:
        make_apk(os.path.join(d, "RemoteLinkDesk-android-test.apk"), core)
    if aab:
        write(os.path.join(d, "RemoteLinkDesk-android-test.aab"), "aab-bytes")
    if info:
        write(os.path.join(d, "BUILD-INFO.txt"), "info")


def windows_folder(d, members):
    make_inner_zip(os.path.join(d, "RemoteLinkDesk-windows-test.zip"), members)
    write(os.path.join(d, "BUILD-INFO.txt"), "info")


BIG = b"x" * (1536 * 1024)  # 1.5 MB, so that the program counts as a real one


class MakeZipTests(unittest.TestCase):
    def test_android_zip_has_direct_store_and_the_info_files(self):
        with tempfile.TemporaryDirectory() as d:
            android_folder(d)
            out = mz.make_zip("android", d, "7")
            self.assertEqual(os.path.basename(out), "RemoteLinkDesk-test-7-android.zip")
            with zipfile.ZipFile(out) as z:
                self.assertEqual(sorted(z.namelist()), ["BUILD-INFO.txt", "INSTALL.txt", "SHA256SUMS.txt",
                                                        "direct/RemoteLinkDesk-android-test.apk",
                                                        "store/RemoteLinkDesk-android-test.aab"])
                sums = z.read("SHA256SUMS.txt").decode("utf-8")
                apk_bytes = read_bytes(os.path.join(d, "RemoteLinkDesk-android-test.apk"))
                self.assertIn(mz.sha256_bytes(apk_bytes) + "  direct/RemoteLinkDesk-android-test.apk", sums)
                self.assertIn(mz.sha256_bytes(b"aab-bytes") + "  store/RemoteLinkDesk-android-test.aab", sums)
                self.assertNotIn("SHA256SUMS.txt", sums)  # the list does not list itself
                text = z.read("INSTALL.txt").decode("utf-8")
                self.assertIn("RemoteLinkDesk-android-test.apk", text)
                self.assertTrue(any("\u0a80" <= ch <= "\u0aff" for ch in text))  # Gujarati script is in there

    def test_android_needs_both_the_apk_and_the_aab(self):
        for apk, aab in [(False, True), (True, False), (False, False)]:
            with tempfile.TemporaryDirectory() as d:
                android_folder(d, apk=apk, aab=aab)
                with self.assertRaises(mz.PackError):
                    mz.make_zip("android", d, "1")
        with tempfile.TemporaryDirectory() as d:
            android_folder(d)
            write(os.path.join(d, "second.apk"), "other")
            with self.assertRaises(mz.PackError):  # two apks: which one is it?
                mz.make_zip("android", d, "1")

    def test_windows_zip_unpacks_the_program_under_direct(self):
        with tempfile.TemporaryDirectory() as d:
            windows_folder(d, [("remote_link_desk.exe", BIG), ("flutter_windows.dll", b"dll"), ("rld_ffi.dll", b"core"),
                               ("data/flutter_assets/AssetManifest.json", b"{}")])
            out = mz.make_zip("windows", d, "9")
            with zipfile.ZipFile(out) as z:
                names = sorted(z.namelist())
                self.assertIn("direct/RemoteLinkDesk-windows/remote_link_desk.exe", names)
                self.assertIn("direct/RemoteLinkDesk-windows/data/flutter_assets/AssetManifest.json", names)
                self.assertIn("store/NOT-AVAILABLE.txt", names)  # a system without a store file says why
                self.assertIn("remote_link_desk.exe", z.read("INSTALL.txt").decode("utf-8"))
                self.assertEqual(z.read("direct/RemoteLinkDesk-windows/remote_link_desk.exe"), BIG)
                sums = z.read("SHA256SUMS.txt").decode("utf-8")
                self.assertIn(mz.sha256_bytes(BIG) + "  direct/RemoteLinkDesk-windows/remote_link_desk.exe", sums)

    def test_the_empty_windows_zip_of_october_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            windows_folder(d, [])  # an empty zip is 22 bytes, just like releases/windows in the repository
            self.assertEqual(os.path.getsize(os.path.join(d, "RemoteLinkDesk-windows-test.zip")), 22)
            with self.assertRaises(mz.PackError):
                mz.make_zip("windows", d, "1")

    def test_windows_zip_without_exe_or_too_small_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            windows_folder(d, [("data/big.bin", BIG)])  # big, but no .exe at the top
            with self.assertRaises(mz.PackError):
                mz.make_zip("windows", d, "1")
        with tempfile.TemporaryDirectory() as d:
            windows_folder(d, [("remote_link_desk.exe", b"tiny"), ("rld_ffi.dll", b"core")])  # an .exe, but the program is under 1 MB
            with self.assertRaises(mz.PackError):
                mz.make_zip("windows", d, "1")

    def test_a_build_without_the_rust_core_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            android_folder(d, core=False)  # an apk that only has screens
            with self.assertRaises(mz.PackError):
                mz.make_zip("android", d, "1")
        with tempfile.TemporaryDirectory() as d:
            android_folder(d)
            write(os.path.join(d, "RemoteLinkDesk-android-test.apk"), "not a zip")
            with self.assertRaises(mz.PackError):
                mz.make_zip("android", d, "1")
        with tempfile.TemporaryDirectory() as d:
            windows_folder(d, [("remote_link_desk.exe", BIG), ("flutter_windows.dll", b"dll")])  # no rld_ffi.dll
            with self.assertRaises(mz.PackError):
                mz.make_zip("windows", d, "1")

    def test_unsafe_names_inside_the_windows_zip_are_refused(self):
        for bad in ["../evil.exe", "/abs.exe", "a/../../b.exe"]:
            with tempfile.TemporaryDirectory() as d:
                windows_folder(d, [("remote_link_desk.exe", BIG), ("rld_ffi.dll", b"core"), (bad, b"x")])
                with self.assertRaises(mz.PackError):
                    mz.make_zip("windows", d, "1")

    def test_other_refusals(self):
        with tempfile.TemporaryDirectory() as d:
            android_folder(d, info=False)
            with self.assertRaises(mz.PackError):  # BUILD-INFO.txt is made by package_release.py first
                mz.make_zip("android", d, "1")
            with self.assertRaises(mz.PackError):
                mz.make_zip("linux", d, "1")  # only android and windows

    def test_running_twice_replaces_the_zip(self):
        with tempfile.TemporaryDirectory() as d:
            android_folder(d)
            mz.make_zip("android", d, "1")
            mz.make_zip("android", d, "1")
            # the first zip must not be packed into the second, and the loose files stay
            with zipfile.ZipFile(os.path.join(d, "RemoteLinkDesk-test-1-android.zip")) as z:
                self.assertEqual(len(z.namelist()), 5)

    def test_command_line_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            android_folder(d)
            with mock.patch("sys.stdout", new_callable=io.StringIO):
                self.assertEqual(mz.main(["make_zip.py", "android", d, "3"]), 0)
                self.assertEqual(mz.main(["make_zip.py", "windows", d, "3"]), 1)
                self.assertEqual(mz.main(["make_zip.py"]), 2)


class SizeLimitTests(unittest.TestCase):
    def test_the_limit_can_be_set_for_a_github_release(self):
        with tempfile.TemporaryDirectory() as d:
            write(os.path.join(d, "a.apk"), "x" * 2048)
            with mock.patch.dict(os.environ, {"RLD_SIZE_LIMIT_MB": "1900"}):
                with mock.patch("sys.stdout", new_callable=io.StringIO):
                    self.assertEqual(pr.main(["package_release.py", "android", d]), 0)
            with mock.patch.dict(os.environ, {"RLD_SIZE_LIMIT_MB": "lots"}):
                with mock.patch("sys.stdout", new_callable=io.StringIO):
                    self.assertEqual(pr.main(["package_release.py", "android", d]), 2)
            with self.assertRaises(ValueError):
                pr.package("android", d, limit=1024)


class WorkflowPolicyTests(unittest.TestCase):
    """build.yml must stay small, manual, free and free of third-party actions (docs/v3/34).
    The owner adds the file by hand, so these tests do nothing while it is not in the repository."""

    WORKFLOW = os.path.join(ROOT, ".github", "workflows", "build.yml")

    @unittest.skipUnless(os.path.exists(WORKFLOW), "build.yml is not in the repository yet")
    def test_build_workflow_is_manual_free_and_has_no_third_party_actions(self):
        text = read(self.WORKFLOW)
        self.assertIn("workflow_dispatch:", text)
        for forbidden in ["schedule:", "push:", "pull_request", "upload-artifact", "download-artifact", "uses:",
                          "write-all", "secrets.", "macos", "ios", "linux"]:
            self.assertNotIn(forbidden, text.replace("Linux minutes", ""), forbidden)
        self.assertIn("contents: write", text)
        self.assertIn("android-and-windows", text)
        self.assertIn("RLD_SIZE_LIMIT_MB", text)

    def test_build_script_does_not_pick_the_windows_folder_with_find_and_head(self):
        text = read(os.path.join(ROOT, "tools", "build", "build.sh"))
        self.assertNotIn("find build/windows -type d -name Release", text)  # the cause of the empty zip
        self.assertIn("build/windows/x64/runner/Release", text)
        self.assertIn("no .exe found", text)

    def test_the_rust_core_is_built_first_without_extra_tools(self):
        build = read(os.path.join(ROOT, "tools", "build", "build.sh"))
        self.assertIn("build_rust.sh", build)
        self.assertIn("--target-platform android-arm64", build)
        self.assertIn("rld_ffi.dll", build)
        self.assertLess(build.index("build_rust.sh"), build.index("flutter build apk"))
        rust = read(os.path.join(ROOT, "tools", "build", "build_rust.sh"))
        for needed in ["--locked", "aarch64-linux-android", "max-page-size=16384", "jniLibs/arm64-v8a", "librld_ffi.so",
                       "rld_ffi.dll", "-p rld-ffi"]:
            self.assertIn(needed, rust)
        for forbidden in ["cargo install", "cargo-ndk", "flutter_rust_bridge", "curl", "wget"]:
            self.assertNotIn(forbidden, rust)

    def test_the_android_manifest_asks_only_for_the_internet(self):
        manifest = read(os.path.join(ROOT, "app", "android", "app", "src", "main", "AndroidManifest.xml"))
        self.assertEqual(manifest.count("<uses-permission"), 1)
        self.assertIn("android.permission.INTERNET", manifest)

    def test_release_script_publishes_a_release_without_artifacts(self):
        text = read(os.path.join(ROOT, "tools", "build", "release.sh"))
        self.assertIn("gh release create", text)
        self.assertIn("--prerelease", text)
        self.assertIn("make_zip.py", text)
        self.assertNotIn("git push", text)  # nothing is committed to the repository
        self.assertNotIn("upload-artifact", text)


if __name__ == "__main__":
    unittest.main()
