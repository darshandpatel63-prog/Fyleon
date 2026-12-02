# shared/permissions

Capability registry (25 capabilities), permission templates with inherit/override,
per-device permissions (deny by default, sensitive prompts, expiry, lock),
per-app policy (hidden by default) and inbound policy (who may connect).

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.