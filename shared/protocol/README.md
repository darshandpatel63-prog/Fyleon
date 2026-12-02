# shared/protocol

Strict, versioned wire framing with hard size limits, a replay window and
stream priority classes. No cryptography (encryption wraps these frames later).

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.