# shared/clipboard

The clipboard manager rules (docs/v2/09, plan limits in docs/v3/05): the last copy is
always one tap away, history with a time to live (clamped between 5 minutes and the
plan maximum), pinned items, sensitive items (masked, short life, **never shared**),
per-peer modes (off, send only, receive only, both), "shared" or "separate"
clipboards, size limits that turn big items into file transfers, no echo loops, and
wiping what came from a peer.

No operating-system clipboard access here: the platform adapters read and write the
real clipboard (and carry the Android and iOS background limits).

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.

## Update 2026-11-18

The session built on these rules now exists: `shared/clipsync` (`rld-clipsync`, Built-untested). Nothing in this crate changed.
