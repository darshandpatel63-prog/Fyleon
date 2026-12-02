# How the Rust core is called from the Flutter app (decision D-44)

Status: **Decided by the planner** (the owner said "do what you think is best"), 2026-10-30. First slice built (`app/rust`, Built-untested). The binding glue is **Planned**.

## What was checked on the web today

* `flutter_rust_bridge` v2 is an actively used generator for Dart-to-Rust calls. Its documentation lists Android, iOS, Windows, Linux, macOS and Web, a one-line project setup, and build integration through Cargokit or native assets.
* The generator tool and the Dart package must be the same version; mixed versions are a known cause of breakage. Generating code needs the Rust and Flutter toolchains and, on Windows, LLVM (clang) on the machine.
* I could not confirm the newest version number (the pages I found listed a 2.11 release and a 2.13 beta). The exact version is chosen and pinned on the day of adding.

## Options

| | A. `flutter_rust_bridge` v2 | B. Hand-written `dart:ffi` | C. Community UniFFI for Dart | D. Rust as a separate local process |
|---|---|---|---|---|
| Boilerplate | Generated | We write and review every function | Generated | IPC protocol to design |
| Unsafe code | Only in generated glue | In our own code | Generated | None in the app |
| Maturity | High, widely used | Always works, easy to get wrong | Younger | Not possible on Android or iOS |
| Fit for 5 systems | Yes | Yes | Less proven | No |

## Decision: A, with these rules (security first)

1. **Secrets stay in Rust.** Identity seeds, pair secrets, channel keys and the QR secret in use never go to Dart. The app gets safety numbers, six-digit codes, names, states and lists.
2. **Small, reviewed surface.** All app-visible functions live in `app/rust` (crate `rld-app-core`), each checks its input and returns an error value instead of panicking. The crate has `#![forbid(unsafe_code)]`; the generated glue is the only unsafe code and comes from a pinned tool version.
3. **Platform storage and randomness.** Keys are kept by the platform's secure storage (Android Keystore, Windows credential storage) through a small interface that the app implements; random bytes for seeds and the pair secret come from the platform's secure generator. This matches the functions that already exist (`IdentityKeys::from_seed`, `PairSecret::from_random`).
4. **No secrets in logs or error text.** Values that hold secrets already print as `<redacted>`.
5. **Pinned versions and `Cargo.lock`.** The binding crates are added only after `Cargo.lock` is committed (R-36).

## Proposed app-visible functions (in order of building)

1. `core_version`, `parse_invite_text` (**built**: what the "pair with this device?" screen shows after a scan, no secret in it).
2. `create_invite`, `begin_pairing`, `confirm_pairing` (six-digit code compared by the owners).
3. `list_pairs`, `set_nickname`, `set_auto_reconnect`, `pause`, `disconnect`, `block`.
4. `list_sessions`, `end_session`, the "someone is connected" indicator state.
5. Discovery on or off, and an event stream for state changes.

## Limit the owner must know

The owner works from a phone and has no computer. Code generation and the Flutter build can run only in GitHub Actions, and builds are stopped (D-40). So the Rust side is built and tested now (`cargo test` in `ci-check`), but the generated glue and the real Flutter-to-Rust calls cannot be checked until a build workflow is allowed again. When that time comes, the planner will ask first. It would be one workflow, free GitHub minutes only, nothing paid.

## Change log

| Date | Change |
|---|---|
| 2026-10-30 | Created, D-44 decided (option A); first slice `app/rust` built |

## Progress, 2026-10-31

Step 2 of the function list (`create_invite`, `begin_pairing`, `confirm_pairing`) is built in `app/rust/src/ceremony.rs` and tested with two cores that exchange only bytes. The system interface (`Platform`: clock, secure random, secure storage) is defined; the app will implement it for Android and Windows. Status: **Built-untested**.

## Progress, 2026-11-02

Step 3 of the function list is built in `app/rust/src/roster.rs`: `list_pairs`, `set_nickname`, `set_auto_reconnect`, disconnect, block, pause and resume through the tested state machine, and `forget_pair`. Disconnect and Block delete the pair keys (D-41). Status: **Built-untested**.

## Progress, 2026-11-10

Step 4 and 5 of the function list (sessions, indicator state, discovery on or off, event stream) are covered by the engine in `app/rust/src/engine.rs`: events in, commands out. It is the one object the Flutter side will call on a timer and on system events. Status: **Built-untested**.

## Update 2026-11-18

For the first real connection the planner chose a small hand-written C interface with `dart:ffi` instead (decision D-46, `docs/v3/35`): no generator, no new package. D-44 stays the option for a later, larger surface.
