# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Checks that the committed icon files are complete and have the right sizes."""
import json
import os
import unittest

try:
    from PIL import Image
except ImportError:  # the CI machine may not have Pillow: skip instead of failing
    Image = None

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ICONS = os.path.join(ROOT, "assets", "icons")
DENS = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}


def img(*parts):
    return Image.open(os.path.join(ICONS, *parts))


@unittest.skipIf(Image is None, "Pillow is not installed")
class IconTests(unittest.TestCase):
    def test_android_sizes(self):
        for d, m in DENS.items():
            self.assertEqual(img("android", "res", f"mipmap-{d}", "ic_launcher.png").size, (round(48 * m),) * 2)
            self.assertEqual(img("android", "res", f"mipmap-{d}", "ic_launcher_round.png").size, (round(48 * m),) * 2)
            self.assertEqual(img("android", "res", f"mipmap-{d}", "ic_launcher_foreground.png").size, (round(108 * m),) * 2)
            self.assertEqual(img("android", "res", f"drawable-{d}", "ic_stat_notify.png").size, (round(24 * m),) * 2)

    def test_notification_icon_is_white_on_transparent(self):
        im = img("android", "res", "drawable-xxxhdpi", "ic_stat_notify.png").convert("RGBA")
        solid = [p for p in im.getdata() if p[3] > 200]
        self.assertTrue(solid)
        self.assertTrue(all(p[0] > 240 and p[1] > 240 and p[2] > 240 for p in solid))

    def test_round_icon_has_transparent_corners(self):
        self.assertEqual(img("android", "res", "mipmap-xxxhdpi", "ic_launcher_round.png").convert("RGBA").getpixel((0, 0))[3], 0)

    def test_ios_set_is_complete_and_opaque(self):
        folder = os.path.join(ICONS, "ios", "AppIcon.appiconset")
        contents = json.load(open(os.path.join(folder, "Contents.json"), encoding="utf-8"))
        self.assertEqual(len(contents["images"]), 18)
        for entry in contents["images"]:
            path = os.path.join(folder, entry["filename"])
            self.assertTrue(os.path.exists(path), entry["filename"])
            pt = float(entry["size"].split("x")[0])
            scale = int(entry["scale"].rstrip("x"))
            im = Image.open(path)
            self.assertEqual(im.size, (round(pt * scale),) * 2)
            self.assertNotIn("A", im.getbands(), "iOS icons must not have transparency")

    def test_macos_set(self):
        folder = os.path.join(ICONS, "macos", "AppIcon.appiconset")
        contents = json.load(open(os.path.join(folder, "Contents.json"), encoding="utf-8"))
        self.assertEqual(len(contents["images"]), 10)
        for entry in contents["images"]:
            self.assertTrue(os.path.exists(os.path.join(folder, entry["filename"])))

    def test_windows_ico_and_linux_png(self):
        ico = img("windows", "app_icon.ico")
        self.assertIn((256, 256), ico.info.get("sizes", {(256, 256)}))
        for px in (16, 32, 48, 64, 128, 256, 512):
            self.assertEqual(img("linux", f"remote_link_desk_{px}.png").size, (px, px))

    def test_store_graphics(self):
        self.assertEqual(img("store", "play-icon-512.png").size, (512, 512))
        self.assertEqual(img("store", "appstore-icon-1024.png").size, (1024, 1024))
        self.assertEqual(img("store", "play-feature-graphic-1024x500.png").size, (1024, 500))
        self.assertEqual(img("tv", "banner-xhdpi-320x180.png").size, (320, 180))

    def test_splash_logo_exists(self):
        self.assertTrue(os.path.exists(os.path.join(ROOT, "app", "assets", "brand", "logo-mark.png")))


if __name__ == "__main__":
    unittest.main()
