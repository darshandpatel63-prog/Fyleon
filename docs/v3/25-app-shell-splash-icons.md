# App shell, splash screen and icons (round 9)

Owner wishes (2026-10-24): a good start animation with "Powered by" text, icons for every system (round, square, notification, all others), and a first testable app.

## 1. What exists now

| Part | Where | Status |
|---|---|---|
| Flutter app shell: animated splash, 3D keycap buttons, home preview with demo cards, language switch (English, Gujarati, Hindi) | `app/` | **Built, untested** (first `build` run will compile it) |
| Splash: pulse rings, seven device chips (phone, laptop, tablet, TV, watch, laptop, game pad) fly in and orbit the logo, links to the centre, then **RemoteLinkDesk**, **Connect · Control · Anywhere**, **Powered by D.D. Tech Labs**; 3.2 s, 0.7 s with reduce motion | `app/lib/splash.dart` | Built, untested |
| Icons for every system, generated from the owner's artwork | `assets/icons/`, `tools/icons/make_icons.py` | **Tested** (files and sizes, `tools/icons/test_icons.py`, 8 tests) |
| Tools that put icons, names and the navy start colour into the generated platform folders | `tools/build/apply_branding.py` | **Tested** (`tools/build/test_build_tools.py`) |

## 2. Icon set (from the owner's artwork, only the central "R + chain" mark)

| System | Files |
|---|---|
| Android | Legacy square and **round** icons (5 sizes), **adaptive** icon (background and foreground layers, 5 sizes), **themed/monochrome** layer (Android 13), **notification** icon (white silhouette, 5 sizes), adaptive XML |
| Android TV | 320x180 banner with name and tagline |
| iPhone and iPad | Full set of 18 sizes with `Contents.json` (opaque, as Apple requires) |
| macOS | Rounded icon, 16 to 1024 px, `Contents.json` |
| Windows | `app_icon.ico` (16 to 256 px) |
| Linux | PNG 16 to 512 px |
| Stores | Play icon 512, Play feature graphic 1024x500, App Store icon 1024 |
| In-app | `app/assets/brand/logo-mark.png` (transparent, used by the splash and home) |

Cleaning applied to the artwork: the mark was cut out of its dark tile, stray specks were removed (the chain was kept), and a navy gradient background was added. The notification icon is white on transparent as Android requires.

**Not used on purpose:** the Android, Windows and Apple logos, the robot and the books that appear in the artwork. They belong to other companies or are decoration; app stores can reject icons that copy a platform logo. Also confirm that you own the right to use the artwork commercially (an AI-made image may have terms of use).

Regenerate: `python3 tools/icons/make_icons.py` (needs Pillow and numpy). The original art is kept in `assets/icons/source/`.

## 3. Honest limits

* The splash and screens are **not yet verified on a device**; the first build may need small fixes.
* Android 12 and newer show a system start screen with the app icon before our animation (a system rule). We only set its colour to navy.
* This is a **UI preview**: the devices on the home screen are demo cards.
* The Gujarati and Hindi text was written by the assistant and needs the owner's review ([../../shared/l10n/README.md](../../shared/l10n/README.md)).
