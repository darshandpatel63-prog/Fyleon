# Networking

Reserved for LAN discovery, authenticated direct transports, NAT traversal, and encrypted relay fallback. Local connections must not require cloud routing.


## Status (2026-10-30)

`rld-networking` is now a real crate and has **no I/O** (sans-IO): `framing.rs` (2-byte length frames, rebuilt from pieces of any size, a zero length kills the reader), `connect.rs` (`Connector`: Noise handshake over bytes, first pairing with the QR secret or normal reconnect with identity pinning, returns a `SecureChannel`, the six digits and the remote identity; frames that follow the last handshake frame are kept) and `session.rs` (`Session`: protocol messages sealed and framed; a damaged, forged or replayed packet kills the session). The network adapter (QUIC library, TCP, Bluetooth LE) only passes bytes in and out. Python model: `tools/reference-model/networking_model.py`. Status: **Built-untested** until the next `ci-check`. The adapter itself is **Planned** (D-43, `docs/v3/28`).


## Update 2026-11-02

New module `tcp.rs`: a thin adapter over plain TCP (standard library only, no new library): `TcpLink` (connect, send all, receive with a time limit), `accept_timeout`, `run_handshake` (whole handshake with a total time limit, default 10 s), `send_message`, `recv_messages`. Errors are `Io`, `Closed`, `Timeout`, `Transport`. Tests: `tests/tcp.rs` (5 tests on loopback sockets: handshake and message, silent server, closed connection, garbage, nobody connecting). The core modules `framing`, `connect`, `session` stay free of I/O. Status: **Built-untested** until the next `ci-check`.
