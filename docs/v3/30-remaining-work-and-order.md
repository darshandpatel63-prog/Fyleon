# What is done, what is left, and why connection came first

Status: **written 2026-11-06** after the owner asked whether anything besides connection and QR is being built.

## Why so much on connection first

Everything the app does (screen, input, files, clipboard, audio) travels over the connection. If pairing, reconnect and the secure channel are wrong, everything built on them is wrong too. It is also the part that can be **proven by automatic tests without a phone**: 17 CI runs, all green. Parts that need a phone or a real screen cannot be proven that way.

## The whole picture

| Area | State | What blocks the rest |
|---|---|---|
| Pairing (QR), reconnect without QR, pair list, block and disconnect, discovery logic, crypto, transport over TCP and QUIC | Built and **Tested in CI** (not on a real phone yet) | Platform storage and randomness |
| Permissions, security health check, audit logic, attempt limits, reconnect rules, session table | Built, **Tested in CI** (logic) | Screens |
| Clipboard and file transfer logic | Built, **Tested in CI** (logic) | Not yet wired to the session; platform clipboard and file access |
| Plans and premium | Built, switched OFF (`premium_enabled=false`) | Owner says when |
| Input from the computer to the phone, game key map (G56, G57) | Core logic built this round, **Built-untested** | Capturing the keyboard on the computer, performing touches on the phone (control path D-38), editor screen |
| Screen sharing logic (packets, frame reassembly, adaptive bitrate), 2026-11-09 | Core logic built, **Built-untested** |
| Screen sharing capture, encode, decode, draw, and audio | **Not started** | Needs platform code: capture, encode, decode, show (Android and Windows each different) and a real phone |
| App screens (pairing, list, permissions, settings) | Shell with splash, icons and 3 languages exists; screens **not built** | The Rust-to-Flutter binding (D-44) and builds |
| Ads, Firebase, store releases, release packaging (`direct/` and `store/` zips, signing) | **Not started** | Owner accounts, builds, store policy checks |
| Game controller (phone as gamepad) | **Not started** | Platform input and builds |

## The real blocker for everything visible

Builds were stopped by the owner (D-40) and the owner has no computer. Without a build, nothing that needs the phone or the Flutter screens can be run or seen. What can still be done without builds is pure logic, which is why recent rounds went into it.

## Proposed order if builds are allowed again (one free workflow)

1. Rust-to-Flutter binding and the first real screens: pair with a QR on two real devices (one Android phone, one Windows PC).
2. Screen view from the PC to the phone, view only.
3. Input and the game key map on top of it.
4. Files and clipboard through the existing logic.
5. Audio, then the rest of the toolbox, then ads and plans, then release packaging.

## Proposed order if builds stay stopped

More pure logic only: screen frame chunking and bitrate steps, file and clipboard wiring to the session, key-map editor logic. This keeps adding tested parts but nothing can be seen or tried on a phone.

## Change log

| Date | Change |
|---|---|
| 2026-11-06 | Created |
| 2026-11-17 | Evidence: the app-core engine is Tested in CI (266 Rust tests pass); the build-workflow question is still open, builds stay stopped (D-40) |
| 2026-11-18 | Built the file transfer session (`shared/xfer`, Built-untested); next small steps: the same for the clipboard, then wire both into the engine; build-workflow question still open |
| 2026-11-18 | Evidence: the file transfer session is Tested in CI (307 Rust tests pass); build-workflow question still open |
| 2026-11-18 | Built the clipboard session (`shared/clipsync`, Built-untested); next small step: wire the file and clipboard sessions into the engine; build-workflow question still open |
| 2026-11-18 | Evidence: ci-check #22 PASS (clipboard session Tested in CI); wrote `33` explaining the free build workflow options; decision still open |
| 2026-11-18 | Owner decided D-45: build both Android and Windows. Wrote the build workflow, scripts and tests (Built-untested); next: first run, then the Flutter-Rust bridge and the first real pairing between two devices (`docs/v3/34`) |
| 2026-11-18 | Built the first real connection (pair, connect, ping; `docs/v3/35`, D-46); next: `ci-check` once, then the build, then try it with a second device; after that discovery, QR scan (asks for camera permission, ask the owner first), then screen sharing |
| 2026-11-18 | ci-check #23: the first real connection compiles; fixed the 4 failing tests (helper mistake and the Forget bug); next: second `ci-check`, then the first Android build, then discovery |
