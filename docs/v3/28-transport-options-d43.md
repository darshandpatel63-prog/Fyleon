# Transport layer: options and recommendation (decision D-43)

Status: **Proposed, waiting for the owner.** Nothing is built. Written 2026-10-30. Plan source: docs/v2/15 phase 4 ("QUIC-style transport, reconnect, manual connect, stats"), docs/v2/04 (connection migration), docs/v2/13 (video needs low delay).

## What already exists (tested in CI)

`rld_crypto::SecureChannel` seals and opens packets with counters and replay protection, so it works on datagrams as well as on streams. Pairing (QR secret), identity pinning, the pair secret, private discovery, reconnect planning and the session table are done and tested. What is missing is the part that moves bytes between two devices.

## Options

| | A. Own thin UDP layer | B. QUIC library (`quinn`) with our Noise channel inside | C. TCP first, QUIC later |
|---|---|---|---|
| New libraries | None | `quinn`, `rustls`, `tokio`, a crypto backend (`ring` or `aws-lc-rs`) | `tokio` first, the QUIC set later |
| Reliable streams, loss recovery, congestion control, connection migration | We would have to write all of it (very large, high bug risk) | Included and widely used | TCP gives reliability only; no migration; slow on bad Wi-Fi |
| Unreliable messages for video and audio | Yes | Yes (QUIC datagrams) | No (head-of-line blocking) |
| Reuses our tested security code | Yes | Yes, 100 % (see below) | Yes |
| Effort | Largest | Medium | Smallest now, extra work later |
| Risk | Our own mistakes in network code | Dependency size and supply chain | Rework |

## Recommendation: B

Use QUIC only as the pipe. Our Noise channel (`SecureChannel`) stays on top of it, so the QR secret, the identity pinning and the replay checks keep working exactly as tested. The QUIC layer may use a throw-away certificate that nobody trusts: a man in the middle at the QUIC level can stop the connection but cannot read or change anything, because every byte is also sealed by the Noise channel that only the two paired devices can open. (`rustls` has no support for our QR pre-shared secret, which is another reason to keep Noise as the authentication layer.)

Why not A: writing reliability, congestion control and migration ourselves is exactly where most serious bugs live. Why not C: it would be thrown away later.

## What the owner is asked to approve

Adding these Rust libraries (all open source, licences MIT or Apache-2.0 to be checked when adding): `quinn`, `rustls`, `tokio`, and one crypto backend. They are **libraries, not online services**; nothing is paid and no account is needed. Free-only rule is kept.

## Conditions before adding them (supply chain)

1. `Cargo.lock` is committed first (the CI Summary has said "NO Cargo.lock committed yet" three times), so versions cannot change silently.
2. Exact versions are checked on the day of adding (this note could not confirm the newest releases).
3. An advisory check of the dependency list is added to `ci-check` later (Planned; not a new workflow).
4. The first use is only the LAN slice: Windows host and one Android phone, as in docs/v2/15 vertical slice 1.

## Not decided here

How the Rust core is called from Flutter on Android and Windows (binding tool and build of the Rust library for each system). That is a separate decision (D-44) and needs its own note.

## Change log

| Date | Change |
|---|---|
| 2026-10-30 | Created, D-43 proposed |

## Decision update (2026-10-30)

The owner answered "do what you think is best". **D-43 is decided by the planner: option B**, built in two steps so that it does not wait for the new libraries:

1. **Done now:** `shared/networking`, a transport core with no I/O (framing, handshake over bytes, secure session; 12 Rust tests and 5 Python tests). It needs no new library and does not change when the QUIC library is added. Status: **Built-untested**.
2. **Later:** a thin adapter that gives received bytes to `Connector::on_bytes` / `Session::on_bytes` and writes the returned bytes to the peer, using `quinn` (and `rustls`, `tokio`, one crypto backend). The condition stays: `Cargo.lock` must be committed first, and exact versions are checked on the day of adding. The first use is only the LAN slice (Windows host and one Android phone).

| Date | Change |
|---|---|
| 2026-10-30 | D-43 decided by the planner; sans-IO core built |

## Progress, 2026-11-02

A std-only TCP adapter now exists in `shared/networking/src/tcp.rs` (5 loopback tests) and the whole QR pairing is also tested over a real socket (`app/rust/tests/pairing_over_tcp.rs`). It serves the first LAN slice and is the fallback; the QUIC adapter stays the plan for video and audio. `Cargo.lock` is committed now, so the condition for adding the QUIC libraries is met; exact versions are still checked on the day of adding. Status: **Built-untested**.

## Progress, 2026-11-03: step 2 started (QUIC adapter, isolated)

`ci-check #15` passed the TCP adapter and the pairing over real TCP. The QUIC adapter is now written as the new crate `shared/quic` (**Built-untested**). Checked on the web today: `quinn 0.11.12` (released 2026-09-14) is current, uses `rustls 0.23`, and its own tests use `rcgen 0.14`; its default features include a platform verifier that is not needed, so they are switched off (`runtime-tokio` and `rustls-ring` stay on).

| Library | Use | Note |
|---|---|---|
| `quinn 0.11.12` | QUIC streams and datagrams | default features off |
| `rustls 0.23` (`ring`, `std`) | TLS 1.3 for QUIC | explicit crypto provider, TLS 1.3 only |
| `rcgen 0.14` | throw-away certificate in memory | no certificate or key is stored in the repository |
| `tokio 1` | async runtime | features `rt`, `time`, `net`, `sync`, `macros` |

Licences (all expected to be MIT or Apache-2.0, `ring` has its own permissive licence) are to be checked from the lock file once it exists (R-46). The crate is isolated (own workspace, own `Cargo.lock`, tested as a separate CI step) so that a mistake in new, untried library code cannot hide the other results. **The outer TLS accepts any certificate on purpose**; the Noise channel inside authenticates (R-47).

## Progress, 2026-11-06: QUIC adapter proven

`ci-check #16` compiled `shared/quic` with the new libraries on the first try and all 4 loopback tests passed (handshake and message over QUIC, a server with another identity refused, connect timeout, accept timeout); the isolated CI step is PASS. The adapter stays isolated until the owner commits `shared/quic/Cargo.lock` (the Summary shows the text). Not yet done: QUIC datagrams for video, connection migration test, running the whole QR pairing and reconnect over QUIC (needs a dev-dependency edge, to be added together with the lock).
