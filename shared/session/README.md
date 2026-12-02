# Sessions

Reserved for authenticated session lifecycle, replay handling, connection logs, and host-visible active-session state.


## Status (2026-10-29)

`rld-session` is now a real crate (pure logic, no network, no clock): `reconnect.rs` (when to retry an Away pair: 1, 2, 4 ... 300 seconds, reset on a sighting of the peer, nothing for Paused, Disconnected, Blocked or NeedsReview pairs, resume or new handshake by the resume window) and `table.rs` (host-visible live sessions, one live session per pair, resume gives back at most the old rights, expiry after the resume window, bounded connection log, indicator rule). Replay protection stays in `rld_protocol::ReplayWindow`. Python model: `tools/reference-model/session_model.py`. Status: **Built-untested** until the next `ci-check`.
