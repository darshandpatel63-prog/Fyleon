# shared/transfer

The safety rules of file transfer (docs/v2/09, threats T-12 to T-14): file-name and
path sanitising (path traversal, reserved Windows names, stream names, control and
right-to-left override characters), executable and archive warnings, manifest
limits (count, size, case-insensitive duplicates, file/folder conflicts), the chunk
map used for exact resume, "complete only when every chunk is present and the final
hash matches", zip-bomb ratio limit and free-space check.

No file system, no network, no cryptography here: the platform layer reads and
writes files and supplies the hash.

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.

## Update 2026-11-18

The session built on these rules now exists: `shared/xfer` (`rld-xfer`, Built-untested). Nothing in this crate changed.
