# Clipboard session (`shared/clipsync`)

Status (2026-11-18): **Built-untested**. Rust: 28 tests written (not compiled or run yet; the planning environment has no Rust toolchain). Python model: 27 tests, run and passing. Wiring into the engine, the real clipboard on each platform and the history screen are **Planned**. The next `ci-check` decides the Rust part.

## What it is

The logic of sharing the clipboard with one paired device, in the same style as the file transfer session (`docs/v3/31`): messages and calls go in, actions come out. It does not read or write the real clipboard, open a connection, or keep time. It builds on `shared/clipboard`, which already holds the owner-approved rules (history, expiry, pins, sensitive items, per-peer mode, size limits per kind). Those rules are called, not copied.

## Messages (wire format in `shared/clipsync/src/message.rs`)

| kind | message | body |
|---|---|---|
| 1 | Push | item kind (Text, RichText, Image, FileList), length, data |
| 2 | Reply | Stored, NotAllowed, TooLarge, BadData, TooFast |

Decoding refuses unknown kinds, short or long messages, empty data, data over 8 MiB, an unknown item kind or reply code, and text that is not valid UTF-8. Nothing in the format can say "sensitive": a sensitive item is never sent, so it has no wire form.

## Rules

| Rule | Where | Test |
|---|---|---|
| Automatic push only in `Shared` mode; in `Separate` mode nothing leaves unless the user sends an item on purpose (`send_now`) | `local_copy` | `nothing_is_pushed_when_it_must_not_be`, `send_now_works_in_separate_mode` |
| The peer mode decides: `Off` and `ReceiveOnly` never push; `Off` and `SendOnly` never accept | `decide_send`, `decide_receive` | the mode tests |
| Sensitive items are never pushed, not even on purpose; no second copy of them is made in memory for pushing | `local_copy`, `send_now` | `sensitive_is_never_pushed` |
| A kind has its own size limit (text 1 MiB, image 8 MiB, file list 64 KiB); a bigger item is not pushed, the platform is told to offer a file transfer | `SuggestFileTransfer` | `too_big_suggests_a_file_transfer` |
| An item that came from a peer is never pushed back to that peer; received items are never pushed on automatically (no echo loop) | `send_now`, `on_push` | `send_now_errors`, `accepted_push_is_stored_and_answered` |
| Empty data and text that is not UTF-8 are not pushed, and are refused on receiving with `BadData` | `payload_ok` | `empty_or_broken_text_is_not_pushed`, `too_large_and_bad_data` |
| Every push gets exactly one reply, so the sender can tell the user; a reply for an unknown or repeated push is ignored; at most 16 pushes wait for a reply | `on_reply` | `reply_is_matched_to_a_pending_push`, `pending_list_is_bounded` |
| A peer may have at most 10 items accepted in 10 seconds (`TooFast` after that); refused pushes do not use up the allowance | `on_push` | `rate_limit`, `refused_pushes_do_not_use_up_the_rate_limit` |
| A received item is stored as "from that peer" and is never marked sensitive; the same item twice is one history entry | `on_push` | `a_received_item_is_never_marked_sensitive`, `same_item_twice_is_one_history_entry` |
| On disconnect, waiting replies are forgotten; with the owner's wipe setting everything that came from that peer is deleted (the device's own items stay) | `on_disconnect` | `disconnect_wipes_what_came_from_the_peer` |

## What the platform must do (Planned, not built)

* Read the real clipboard, tell the session about each new copy (with `sensitive` set for password managers and similar sources) and keep the `Clipboard` of the device.
* On `Received { apply: true }` (Shared mode) put the item on the real clipboard; with `apply: false` (Separate mode) keep it in the history only. Showing a short notice when the clipboard was replaced by a peer is recommended.
* On `SuggestFileTransfer` show "too big for the clipboard, send as a file?" and start the file transfer session (`docs/v3/31`).
* On `PeerReply` show the result when it is not `Stored` (for example "the other device does not accept clipboard items").
* A `FileList` item is only a list for display. This crate never writes files from it; files travel only through the file transfer session, with its checks and consent.
* Call `on_disconnect` when the connection ends, with the owner's wipe setting.
* Show the history with `Clipboard::preview` (sensitive items are masked).

## Known limits

* A refused push still gets a reply, so a peer that floods bad pushes gets a flood of replies; the engine should end such a connection (not built).
* The speed limit counts items per peer. A limit over all peers together is not built.
* The session sends whole items in one message (up to 8 MiB). Streaming and progress for big images are not built; bigger items go through file transfer.
* Not wired to the engine or `rld-networking`.

## Evidence

| Part | Status |
|---|---|
| Python model, 27 tests | Run in the planning environment: all pass. A run with eleven deliberate bugs in the model showed that each makes a test fail |
| Rust crate, 28 tests | **Built-untested**: written but not compiled or run. `Cargo.toml` (member `shared/clipsync`) and `Cargo.lock` (new entry `rld-clipsync`, depends on `rld-clipboard`) were edited by hand; if CI says the lock file needs to be updated, that is the first thing to fix |
| Real phones | Not tested |

## Change log

| Date | Change |
|---|---|
| 2026-11-18 | Created: design, wire format, rules, platform duties, limits |

## Update 2026-11-18: tested in CI

`ci-check` #22 (commit `1b64805`) is **PASS**: the Rust workspace passes (so the new crate compiled and all its tests passed) and all 190 Python tests pass. The exact Rust count was not visible in the screenshot (expected 28). Status of the Rust crate: **Tested in CI** (logic only; the platform part and the wiring stay **Planned**; real phones not tested).

| Date | Change |
|---|---|
| 2026-11-18 | Evidence added: Tested in CI (workspace PASS) |
