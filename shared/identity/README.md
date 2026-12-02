# shared/identity

Read-only device profile, local nicknames, single-use invites with a brute-force
limiter, the pairing state machine (Away / Paused / Disconnected / Blocked /
NeedsReview), select-and-disconnect, signed revocation records and a hash-chained
audit log. Hashing and signature checks are injected; **no cryptography is
implemented here** and production code must use audited libraries.

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.