# Build workflow: Android and Windows test builds (D-45)

Status (2026-11-18): **Built-untested**. The scripts and the workflow are written; the Python parts are tested (19 tests in `tools/build`, all pass here), the shell scripts were tried with a fake `gh`. Nothing has run on GitHub yet, so the first real run decides. The workflow file must be added **by hand** (see "Steps for the owner").

## Decision

The owner decided on 2026-11-18: build **both** the Android and the Windows app, because the apps can only be tested when two real devices connect to each other. This replaces D-40 (no builds until the full release app). It is option B of `docs/v3/33`.

## What it does

* One workflow `build.yml`, **manual only** ("Run workflow"), with the choice `android-and-windows` (default), `android` or `windows`.
* Per system it runs `tools/build/build.sh` (installs Flutter 3.47.1, builds), then `tools/build/release.sh`, which calls `tools/build/make_zip.py` and publishes a **GitHub Release** (marked as pre-release).
* **One zip per system** (`docs/v3/19`): `direct/` (Android: the `.apk`; Windows: the unzipped program), `store/` (Android: the `.aab`; Windows: a note that the Store package is not built yet), `BUILD-INFO.txt`, `SHA256SUMS.txt` and `INSTALL.txt` in English and Gujarati. Android always has both `.apk` and `.aab`.
* For Android the plain `.apk` is also attached to the Release (the same file as in `direct/`), so the phone can install it without unzipping.
* No Actions artifacts and no commits to the repository: the 500 MB Actions storage that filled up before is not used, and the repository does not grow by about 85 MB per build. Only the newest 3 test builds per system are kept; older Releases and their tags are deleted.
* No third-party actions (no `uses:` line at all). A test in `tools/build/test_build_tools.py` checks this and also that the workflow stays manual.

## A bug found and fixed

`releases/windows/RemoteLinkDesk-windows-test.zip` from 2026-10-27 is **22 bytes**: an empty zip. `build.sh` picked the program folder with `find build/windows -type d -name Release | head -1`, which can pick an empty `Release` folder of CMake. Now it uses `build/windows/x64/runner/Release` and stops with an error if there is no `.exe`; `make_zip.py` also refuses a Windows zip without an `.exe` or with a program under 1 MB. Tests cover both. (The old empty file stays in the repository history; the owner may delete `releases/windows` and `releases/android` by hand later.)

## Steps for the owner (phone)

1. Upload the zip of this round as usual. It adds the scripts, tests and docs. It does **not** add the workflow (the zip workflow never touches `.github/workflows/`).
2. Add the workflow by hand: GitHub, the repository, **Add file**, **Create new file**, name it `.github/workflows/build.yml`, paste the text of the delivered `build.yml`, **Commit**.
3. Cost safety: GitHub, **Settings** of your account, **Billing**, **Budgets**: keep the budget for Actions at **$0**. Then nothing is ever charged; a build just stops when the free amount is used up.
4. Run: the repository, **Actions**, **build**, **Run workflow**, choose `android-and-windows`, **Run workflow**. It takes roughly 15 to 30 minutes (an estimate; the first run also downloads Flutter).
5. When it is green, open the repository main page, **Releases** (or add `/releases` to the address). Open `RemoteLinkDesk test build: android #N`, download the `.apk`, tap it to install. On the Windows PC download the `...-windows.zip` from `RemoteLinkDesk test build: windows #N`, unzip, run the `.exe` (`INSTALL.txt` explains SmartScreen).
6. Send me the result: a screenshot if it is green, or the text of the failing step if it is red (open the red step and copy the last 30 lines).

The repository is private, so only the owner (logged in) can see and download the Releases.

## Cost (checked 2026-11-18, GitHub Free, private repository)

Linux minute $0.006, Windows minute $0.010, from the included $12 a month; artifact storage 500 MB is not used. One click on `android-and-windows` is estimated at 20 to 30 minutes in total, so about 15 to 25 US cents of the $12. This estimate must be replaced by the real number after the first run.

## What this build can and cannot do (honest)

* **Can:** install on the owner's Android phone and on a Windows PC and show the screens that exist.
* **Cannot yet:** connect two devices. The Flutter app does not call the tested Rust logic at all: `app/pubspec.yaml` has no `flutter_rust_bridge`, and `app/lib` has no FFI code. `BUILD-INFO.txt` of every build says "interface preview only; real connections are not built yet", and that stays true.

## Proposed way to real connection (needs the owner's go for each step)

1. **Now:** this build pipeline.
2. **Bridge:** put the Rust app-core into the app (`flutter_rust_bridge`, D-44) and build the Rust part for Android (arm64) and Windows inside the same workflow. New build tools would be added (`cargo-ndk`, the bridge code generator): I will ask before adding them.
3. **First real link:** a pairing screen (QR or code) and a pairing over the same Wi-Fi between the phone and the PC (the Rust parts `pairing_ceremony` and `pairing_over_tcp` are Tested in CI). Result: "two devices are paired and connected", still without a picture.
4. **Then:** screen capture and sharing, input, clipboard and files, one feature at a time, using the platform parts that are still Planned (Android screen capture needs a permission and a foreground service; Windows needs its capture API).

## Known risks of the first run

* The Flutter app has not been built since 2026-10-27; many things changed in the repository since then (the Dart code did not change in the Rust rounds, but this is not proven). A red first run is possible and is normal; the log tells what to fix.
* Windows build: Visual Studio and the Flutter Windows desktop support must work on the runner image (they did on 2026-10-27, but the output was empty).
* `gh` must be present on the runner images (it is installed on GitHub's runners).
* The Android test build is signed with the debug key (cannot go to Google Play). Real signing comes with the release workflow.

## Change log

| Date | Change |
|---|---|
| 2026-11-18 | Created: decision D-45, scripts, workflow, tests, steps |

## Update 2026-11-18: the build now includes the Rust core

`build.sh` builds the Rust core first (`tools/build/build_rust.sh`) and the app is built for arm64 only; the zip step refuses a build without the core. The statement "the Flutter app does not call the Rust logic at all" above is **no longer true**: the first real connection (pair two devices on the same Wi-Fi, connect, ping) is in the app (`docs/v3/35`). `build.yml` itself did not change; if it is already on GitHub it needs no edit. Expect a longer first run (the Rust build adds a few minutes) and, as before, a red first run is possible.
