# app/rust (rld-app-core)

The only Rust surface the Flutter app will see (decision D-44, `docs/v3/29`). Plain Rust for now; the binding tool and the `cdylib` part are added when the first build is allowed again (D-40).

Status (2026-10-30): first slice `core_version()` and `parse_invite_text()` (what the "pair with this device?" screen shows after a scan). **Built-untested** until the next `ci-check`.


## Update 2026-10-31

`ci-check #11` passed the first slice (5 tests). New: `platform.rs` (what the core needs from the system: clock, secure random, secure storage), `ceremony.rs` (the whole QR pairing: `Device::create_invite`, `begin_host_pairing`, `begin_scan_pairing`, `HostPairing`, `ScannerPairing`, six-digit check, pair secret, stored `PairRecord`) and `tests/pairing_ceremony.rs` (two cores that only exchange bytes, in pieces of 1, 5, 64 and 100000 bytes). Status: **Built-untested** until the next `ci-check`. Not yet built: the attempt limiter on the host, the pair list and permission screens, the binding glue.


## Update 2026-10-31 (later)

`ci-check #12` passed the pairing ceremony (8 tests). Added the host attempt limiter: after three failed or rejected pairings the QR is destroyed and pairing is locked for 60 seconds (`CoreError::LockedOut`); `HostPairing::on_bytes` and `reject` now take the `Device` so that failures are counted by the core and not left to the app. 10 integration tests. Status of the limiter: **Built-untested**.


## Update 2026-11-02

`ci-check #13` passed the attempt limiter (pairing_ceremony 10 tests). New: `roster.rs`, the pair list: `list_pairs`, `set_nickname`, `clear_nickname`, `set_auto_reconnect`, `apply_pair_event` (link lost or back, pause, resume, disconnect, block, unblock; Disconnect and Block delete the keys), `forget_pair`. A blocked device cannot be paired again until unblocked. `Platform` got `store_delete`. `Pairing::restore` (identity crate) rebuilds a pair after a restart. 7 tests in `tests/roster.rs`. Status: **Built-untested** until the next `ci-check`.


## Update 2026-11-02 (later)

`ci-check #14` passed the pair list (`roster` 7 tests). New: `tests/pairing_over_tcp.rs`: the whole QR pairing between two app cores in two threads over a real TCP socket on loopback. Status: **Built-untested** until the next `ci-check`.


## Update 2026-11-06

`ci-check #16` passed the TCP pairing test. New: `connect.rs`, connecting again after pairing without a QR: `begin_connect(peer)` (client, refuses unless the pair has keys and is Connected or Away), `begin_accept()` (server) and `authorize_remote(remote)` (after the handshake: the device must be in the list, hold its keys, show the same key as at pairing, and be Connected or Away; Paused, Disconnected, Blocked and NeedsReview pairs are refused; an accepted Away pair goes back to Connected even when auto-reconnect is off). `roster.rs` got `apply_pair_events` (several events on the same restored pair). 5 tests in `tests/reconnect.rs`, one of them over a real TCP socket after a "restart" (devices rebuilt from their stored data). Status: **Built-untested** until the next `ci-check`.


## Update 2026-11-10

`ci-check #19` passed the input and media cores. New: `engine.rs`, the engine that ties the pair list, the reconnect planner, private discovery and the session table together (events in, commands out, no I/O): `Engine::handle(device, event)` with `Tick`, `NetworkUp`, `Beacon`, `PairEvent`, `ConnectFailed`, `Connected`; commands `Connect` (with the address if the peer was seen), `Reject`, `ShowIndicator`; `Engine::beacons` (announce only for Away pairs). Rules: only an Away pair with auto-reconnect on is retried, waits 1, 2, 4 ... seconds with jitter, a sighting or the network coming back starts a try at once, nothing while our network is down, a returning device inside the 10-minute window gets its old session back, a connection is accepted only through `authorize_remote`. `app/rust` now also depends on `rld-discovery` and `rld-session` (written into `Cargo.lock` by hand). 10 tests in `tests/engine.rs`. Status: **Built-untested** until the next `ci-check`.

## Update 2026-11-17

The pasted `ci-check` result shows `engine: 10 passed` and `rld_app_core: 5 passed`: the engine (`engine.rs`) is **Tested in CI**. All of `app/rust` now has 38 passing tests (5 + engine 10 + pairing_ceremony 10 + pairing_over_tcp 1 + reconnect 5 + roster 7). Still not on a real phone.
