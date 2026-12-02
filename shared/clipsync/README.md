# shared/clipsync

The clipboard session (`rld-clipsync`): the two messages between paired devices (`Push` an item, `Reply` to it) and one `ClipSession` per peer, as pure logic. No operating-system clipboard, no network, no clock (time is passed in), no unsafe code. It is built on the rules of `shared/clipboard` (history, expiry, sensitive items, `decide_send`, `decide_receive`). Design and rules: `docs/v3/32-clipboard-session.md`.

* `src/message.rs`: strict wire format with known-answer strings shared with the Python model. A sensitive item has no wire form.
* `src/session.rs`: what is pushed (peer mode, size limit, share mode, never sensitive, never back to the device it came from), what is accepted (mode, size, valid text, speed limit), one reply per push, forgetting on disconnect, optional wipe of what came from that peer.
* Python model: `tools/reference-model/clipsync_model.py` (27 tests, pass).

Status (2026-11-18): **Built-untested**. 28 Rust tests are written (5 in `message.rs`, 23 in `tests/clipsync_flow.rs`); they have not been compiled or run yet (the planning environment has no Rust toolchain), so the next `ci-check` decides. Not wired into the engine or networking yet; reading and writing the real clipboard is **Planned** (platform part).

## Update 2026-11-18

`ci-check` #22: Rust workspace PASS and 190 Python tests PASS: **Tested in CI** (logic only). It compiled at the first try; the hand-edited `Cargo.lock` entry was accepted. The per-crate count was not visible in the screenshot.
