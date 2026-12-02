# File transfer session (`shared/xfer`)

Status (2026-11-18): **Built-untested**. Rust: 41 tests written (not compiled or run yet; the planning environment has no Rust toolchain). Python model: 40 tests, run and passing. Wiring into the app, the platform file access, the real SHA-256 and the confirm screen are **Planned**. Next `ci-check` decides the Rust part.

## What it is

The logic of sending one or more files from one paired device to another, as two state machines that only take messages and return actions. It does not read or write files, open a network connection, keep time or compute hashes. The platform does those and calls back. This is the same style as the app-core engine: events in, commands out, so everything can be tested with plain bytes.

This round builds only the file part. The clipboard session and the wiring of both into the engine are the next steps.

## The flow

1. Sender: `Sender::new(id, chunk_size, files)` then sends `offer()`.
2. Receiver: `on_message(Offer)` checks everything (see "Rules"), then returns `AskUser(summary)`, or `Reject` if the offer is refused.
3. The user decides. `accept(confirm_risky, resume_maps)` returns `Accept`, one `CreatePartial` and one `Want` per file. `decline()` returns `Reject(DECLINED)`.
4. The `Want` carries the chunk map of that file (all empty for a new file, partly full for a resume). The sender sends only the missing chunks.
5. The platform asks the sender `next_work()`: `Read` (a chunk) or `Hash` (the whole source file). It answers with `chunk()` or `file_hash()`, which return the `Chunk` and `FileEnd` messages to send.
6. The receiver writes each new chunk (`Write`). When every chunk of a file is there and `FileEnd` has arrived it asks the platform for `ComputeHash`; the platform hashes the partial file and calls `file_hash()`.
7. Same hash: `Finalize` (rename `name.rldpart` to `name`) and `FileResult(ok)`. Different hash: `DeletePartial` and `FileResult(not ok)`. Other files continue.
8. When every file has a result both sides finish (`Finished`).

## Wire format

`kind u8 | transfer_id u64 | body`, big endian, one message per carrier frame. Full table in `shared/xfer/src/message.rs`. Decoding refuses unknown kinds, short or long messages, reasons above 7, `ok` other than 0 or 1, empty chunks, chunks over 1 MiB, maps over 1 MiB, more than 10,000 files, empty or over-long paths, and text that is not UTF-8.

Constants: chunk size 16 KiB to 1 MiB (default 256 KiB), at most 10,000 files per offer.

## Rules the receiver enforces (the receiver is the security boundary)

| Rule | Where | Test |
|---|---|---|
| Chunk size in range, offer not empty | `check_offer` | `bad_chunk_size_or_no_files_is_invalid` |
| Every name through `sanitize_path` (no `..`, no absolute path, no reserved or bidi characters, depth and length limits) | `check_offer` | `bad_paths_are_invalid` |
| Plan limits, same name in another letter case, file that is also a folder | `validate_manifest` | `limits_are_policy_refusals` |
| Limits are checked BEFORE a chunk map is allocated, so a claimed size of 2^60 costs nothing | `check_offer` order | `huge_size_is_refused_before_anything_is_allocated` |
| Free space plus a 64 MiB reserve | `check_space` | `not_enough_space` |
| Executables need a second confirmation; archives are never unpacked by this crate | `accept` | `executable_needs_second_tap`, `archive_does_not_need_second_tap` |
| Only chunks of a known file, a known index, the exact length (the last chunk exactly the remainder) | `on_chunk` | `wrong_chunk_length`, `last_chunk_must_have_the_exact_remainder`, `index_out_of_range` |
| A repeated chunk is ignored, never written twice | `on_chunk` | `duplicate_chunk_is_ignored` |
| Wrong transfer id, message before the offer, chunk before the user said yes, unexpected message kinds, `FileEnd` twice, chunk after the file is complete: the transfer ends with `Cancel(PROTOCOL)` | `on_message` | the violation tests |
| A file is complete only when every chunk is there AND the hash from the sender equals the hash the platform computed; a bad file is deleted and does not stop the others | `file_hash`, `finish` | `corrupted_chunk_fails_only_that_file` |
| Cancel deletes partial files and keeps verified ones; a lost connection keeps partial files for resume | `cancel`, `connection_lost` | cancel and connection tests |
| Resume: a saved map that does not fit the file is ignored and that file starts again | `accept` | `resume_with_bad_map_starts_that_file_again` |

The sender treats any message it did not expect (a second `Want`, a wrong map length or stray bits, a result before it sent `FileEnd`, a wrong id) as the end of the transfer, and sends only what the receiver asked for.

## What the platform must do (Planned, not built)

* Write only inside the folder the user chose, using the checked `path` parts from the actions, never the original text. Do not follow symbolic links. Never overwrite an existing file without asking: use a free name.
* Create `name.rldpart` first, rename only on `Finalize`. Delete on `DeletePartial`.
* Compute SHA-256 of the whole file (`ComputeHash`, `Hash`). The core accepts any 32 bytes, so the platform must use the real hash from `rld-crypto`.
* Save `chunk_map_bytes(i)` for each file when the connection drops, so that the next attempt can resume.
* Show the offer (names, sizes, total, risk) and ask for the second confirmation for executables.
* Choose a random 64-bit `transfer_id` (the core treats it as a label), and run timeouts: the core has no clock, so a sender that goes silent is ended by the platform calling `connection_lost()`.
* Keep the messages of one transfer in order on one stream (the core assumes `Accept` arrives before the `Want`s).
* Quarantine or warning marks of the operating system for received files.

## Known limits

* One `Receiver` and one `Sender` handle exactly one transfer. Several transfers at the same time need several machines, routed by `transfer_id` (engine work).
* A saved chunk map is trusted. If the partial file was damaged, the final hash catches it, the file fails and is sent again from the start.
* If `FileEnd` ever arrives before the last chunks, the receiver checks completeness on every chunk (linear in the number of chunks). The sender always sends it last.
* Not wired to the engine, to `rld-networking`, or to the plan limits of `rld-premium` yet.

## Evidence

| Part | Status |
|---|---|
| Python model, 40 tests | Run in the planning environment: all pass. A run with eight deliberate bugs in the model showed that each makes a test fail |
| Rust crate, 41 tests | **Built-untested**: written but not compiled or run (no Rust toolchain here). `Cargo.lock` was edited by hand (new entry `rld-xfer`, depends on `rld-transfer`); if CI says the lock file needs to be updated, that is the first thing to fix |
| Real phones | Not tested |

## Change log

| Date | Change |
|---|---|
| 2026-11-18 | Created: design, wire format, rules, platform duties, limits |

## Update 2026-11-18: tested in CI

The pasted `ci-check` result shows `rld_xfer: 4 passed` and `xfer_flow: 37 passed` (0 failed), and 307 Rust tests in total. So the crate compiled at the first try and the by-hand `Cargo.lock` entry was accepted. Status of the Rust crate: **Tested in CI** (logic only; the platform part and the wiring stay **Planned**; real phones not tested).

| Date | Change |
|---|---|
| 2026-11-18 | Evidence added: Tested in CI (41 Rust tests pass) |
