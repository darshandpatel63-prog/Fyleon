# shared/xfer

The file transfer session (`rld-xfer`): the messages of one transfer and the two state machines, sender and receiver, as pure logic. No file system, no network, no clock, no hashing, no unsafe code. It is built on the rules of `shared/transfer` (names, limits, chunk map, "complete only when every chunk is there and the hash matches"). Design and rules: `docs/v3/31-file-transfer-session.md`.

* `src/message.rs`: eight messages (Offer, Accept, Reject, Want, Chunk, FileEnd, FileResult, Cancel) with a strict wire format (known-answer strings shared with the Python model).
* `src/receiver.rs`: the receiving side. Checks the whole offer before anything is allocated, asks the user (executables need a second tap), writes only chunks it can account for, verifies the hash, cleans up on cancel.
* `src/sender.rs`: the sending side. The platform pulls work (`next_work`), so reading never runs ahead of the network.
* Python model: `tools/reference-model/xfer_model.py` (40 tests, pass).

Status (2026-11-18): **Built-untested**. 41 Rust tests (4 in `message.rs`, 37 in `tests/xfer_flow.rs`) are written; they have not been compiled or run yet (the planning environment has no Rust toolchain), so the next `ci-check` decides. Not wired into the engine or the networking layer yet; the platform part (reading and writing files, SHA-256, the confirm screen) is **Planned**.

## Update 2026-11-18

`ci-check` result: `rld_xfer: 4 passed`, `xfer_flow: 37 passed`: **Tested in CI** (logic only). It compiled at the first try; the hand-edited `Cargo.lock` entry was accepted.
