# First real connection: pair two devices on the same Wi-Fi and ping (D-46)

Status (2026-11-18): **Built-untested**. Everything below is written but nothing has been compiled or run yet: the planning environment has no Rust, Dart or Flutter toolchain. The Python parts (build tools, language files) are tested; the Rust crate has 14 tests written for `ci-check`; the Dart code has **no tests** and has never been compiled. The first `ci-check` and the first build decide. The owner decided to run `ci-check` only after a whole feature is done; this is that feature.

## What the owner gets

* The app no longer shows demo cards. "My devices" lists the devices that are really paired (empty at first).
* **Add a device**: one device taps **Show my invite**, the other taps **Paste an invite** (the invite is text; it is copied on one device and pasted on the other, for example through a message). Both screens then show the same six digits. If they match, both people tap **Yes, same code**, and the devices are paired.
* A paired device can be **Connected** (a live, encrypted link), **Ping**ed (shows the round trip in milliseconds), **Disconnect**ed and **Forget**ten. After a restart the pairs are still there.
* Screen sharing, input, clipboard and files are not built into the app yet (their logic is Tested in CI, but not connected to screens).

## What the owner can test with one Android phone (no laptop yet)

1. Install the build. The app should start and show "My devices" (empty) and **Add a device**. If instead a red box says "The connection part of the app did not start: ...", send me the text of the box: it names the reason.
2. Tap **Add a device**, **Show my invite**. After a moment an invite text appears (with the phone's Wi-Fi address inside). This proves that the Rust core is inside the app, starts, makes the identity and listens. Tap **Copy invite** and **Cancel**.
3. Close and open the app again: no crash. (The identity is kept.)

Pairing and ping need a second device (the Windows build later, or a second phone).

## Steps with a laptop later (Windows)

1. Both devices on the same Wi-Fi (a guest network that separates devices will not work).
2. Windows asks once whether the app may use the network: choose **Private networks**. Without it the phone cannot reach the laptop.
3. Laptop: **Add a device**, **Show my invite**, **Copy invite**, send the text to the phone (any message app). Phone: **Add a device**, **Paste an invite**. Compare the six digits on both screens and tap **Yes, same code** on both.
4. The laptop appears in the phone's list. Tap **Connect** on the phone (it connects to the laptop; the laptop must have the app open). Then **Ping**.
5. A device can also host the invite and the other connect later: the one that joined remembers the address of the host.

## How it is built (layers)

`Flutter screens` (`app/lib/home.dart`, `controller.dart`) call `core.dart` (`dart:ffi`) which calls the C functions of `app/ffi` (`rld-ffi`), which drives `rld-app-core` (the tested `Device`, the QR ceremony, `begin_connect`, `begin_accept`) on **one worker thread**. The screen never waits for the network: commands are queued, events are polled every 250 ms.

### The C interface (`app/ffi/src/ffi.rs`, the only unsafe code)

| Function | What it does | Returns |
|---|---|---|
| `rld_version()` | version of the interface (the app checks it) | 1 |
| `rld_alloc(len)`, `rld_free(ptr, len)` | memory for text, so no extra Dart package is needed | pointer or null |
| `rld_start(dir, len, port)` | starts the core in the app's private folder | 0, or -1 bad arguments, -2 already started, -3 start failed |
| `rld_send(cmd, len)` | queues one command | 0, -1 bad text, -4 command refused, -5 not started |
| `rld_poll(out, cap)` | takes waiting events (lines) | length, or -1, -5 |
| `rld_last_error(out, cap)` | text of the last problem | length |
| `rld_stop()` | stops and waits for the thread | 0 |

Every pointer is checked for null, every length is limited (64 KB for text, 1 MB for buffers), text must be UTF-8, panics are caught and become -9. Nothing secret crosses: the screen sees six-digit codes, safety numbers, names, states and the invite text (shown on purpose). Tests call these functions with raw pointers (`tests/ffi_c_api.rs`).

### Commands and events (`app/ffi/src/core.rs`)

Commands: `host_start`, `join|<invite>`, `confirm|1` or `confirm|0`, `cancel`, `list`, `connect|<id>`, `ping`, `disconnect`, `forget|<id>`, `stop`.
Events: `ready`, `invite`, `joining`, `sas`, `paired`, `pair_failed`, `peer`, `peers_end`, `link_up`, `link_down`, `link_failed`, `link_refused`, `connect_failed`, `pong`, `error` (`name|key=value|...`, with `%25 %7C %0A %0D` escaping).

### Pairing and connecting

* Host: `create_invite` with the address `ip:port` (found without sending a packet), `begin_host_pairing`; the first connection while the invite is open is the pairing; the code appears; after the user confirms, the pair is stored.
* Join: `parse_invite_text`, `begin_scan_pairing`, TCP to the address in the invite (3 seconds per try), code, confirm, the pair secret is sent.
* Live link: `begin_connect(peer)` to the address remembered at pairing, or `begin_accept` for an incoming connection; `authorize_remote` lets only **paired** devices in (G2); no prompt is needed for a reconnect (G1). Ping and Pong are the tested protocol messages.
* After pairing the device gets the name "Device XXXX" (first four hex digits of its id); a rename screen is a later step.

## Decision D-46 (planner, 2026-11-18): a small hand-written C interface instead of `flutter_rust_bridge`

D-44 chose `flutter_rust_bridge` (decided by the planner). For the first connection I use a hand-written C interface with `dart:ffi` instead, because: no code generator and no version pairing of a generator and a Dart package (a known cause of breakage, `docs/v3/29`); no new package at all; five functions are easy to review; and neither can be tried here, so fewer moving parts is safer. The cost: about 150 lines of unsafe code that a generator would have written, so they are small, checked at every pointer, and tested from Rust. If the owner prefers D-44, the C layer can be replaced later without changing the Rust core or the screens' meaning. **The owner may overrule.**

## Risks and honest limits

* **R-49 (storage):** keys and pair secrets are small files in the app's private folder (mode 0600 on Android), **not** in the Android Keystore or the Windows credential store. `FilePlatform` says so. Must be replaced before any real release.
* **R-50 (invite text):** the invite contains the one-time pairing secret, like a QR picture shown in a room. Anyone who sees it within 5 minutes can try to pair. Protection: the six-digit comparison. Send the invite only through a channel you trust, and tap **No** if the other device shows no code or a different one. The invite expires after 5 minutes.
* **R-51 (open port):** while the app is open it listens on TCP port 47600 (or a free port if that is taken). A stranger on the same network can open a connection, but only a paired device passes the handshake; the first connection while an invite is open is treated as the pairing attempt (three wrong attempts end the invite, as the ceremony already does). One live link and one pairing at a time.
* **R-52 (addresses):** the joiner remembers the host's address from the invite; the host remembers the joiner's address and assumes port 47600. Addresses change with the router (DHCP), IPv4 only, no discovery yet. If **Connect** fails, pair again or use the other direction. Discovery (`rld-discovery`, tested) is the next step.
* No camera and no QR picture yet (they need a camera permission and a QR package; the owner will be asked first). The invite is text.
* Android only arm64 phones (the Rust core is built for arm64). The app only works in the foreground; background and reboot behaviour is not built.
* The Dart screens are the first Dart with logic in this project and have not been compiled.

## Build changes (all in `tools/build`, tested in `tools/build/test_build_tools.py`)

* `build_rust.sh` builds `rld-ffi`: Android arm64 with the linker of the Android NDK that GitHub's runner already has (no extra tool, `--locked`, 16 KB page alignment), copied to `app/android/app/src/main/jniLibs/arm64-v8a`; Windows with the normal build, `rld_ffi.dll`.
* `build.sh` runs it first, builds the Android app for arm64 only, and copies the DLL next to the Windows program.
* `make_zip.py` refuses an `.apk` without `lib/arm64-v8a/librld_ffi.so` and a Windows build without `rld_ffi.dll`: a build without the core would only show screens.
* `AndroidManifest.xml` gets one permission: `INTERNET`. No other permission was added.
* No third-party tool or package was added. `getrandom` (already in `Cargo.lock` through the crypto crates) is now also a direct dependency of `rld-ffi`.

## Tests

| Part | Tests | Status |
|---|---|---|
| `app/ffi` unit tests (`platform.rs` 5, `core.rs` 4) | 9 | Built-untested |
| `app/ffi/tests/pair_and_ping.rs`: two cores over real TCP: pair, six digits equal, connect, ping both ways, disconnect, restart keeps the identity, forget, different codes pair nothing, bad input | 4 | Built-untested |
| `app/ffi/tests/ffi_c_api.rs`: the C functions with raw pointers | 1 | Built-untested |
| `tools/build` (zip rules, Rust core check, manifest, workflow policy) | 22 | Tested here (Python) |
| Language files (95 entries per language) | check script | Tested here: 0 problems |
| Dart screens and `core.dart` | none | Not compiled, not tested |

## Change log

| Date | Change |
|---|---|
| 2026-11-18 | Created |

## Update 2026-11-18 (later): first `ci-check` (#23)

Result: **FAIL, but the Rust code compiled at the first try**, including the hand-edited `Cargo.lock` entry and the new crate. All Python tests pass (190 reference-model, 22 build, 8 icons, 6 language-check, 95 texts per language). In `rld-ffi` 4 tests failed, all four at `pair_and_ping.rs:80` (the helper that fails a test when an unexpected failure event arrives). The message was not in the Summary, so I read the code: two causes.

1. **Test mistake (3 tests):** the helper treated a failure event as a surprise even when the test was waiting for exactly that event (`pair_failed`, `error`). Fixed: only a different failure event is a surprise now, and the panic message lists all events seen.
2. **Real bug (1 test):** "Forget" failed on a device that was just paired, because the pair machine only removes a device that is Disconnected or Blocked (`forget_pair`). Fixed: Forget first applies `UserDisconnect` (which also drops the keys) and then removes the device. This is also the meaning for the owner: forgetting a device means it must be paired again.

The Summary now prints the message line after every "panicked at". Not yet seen: whether the other tests of the crate (platform, core unit tests, the C-level test) passed; they are expected to, because only the four tests above are listed as failed. The second `ci-check` decides. No Dart code is checked by `ci-check`; the first build decides that.
