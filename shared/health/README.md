# shared/health

The Security Health Check engine (docs/v2/12 section 7): turns facts that platform
adapters collect (app integrity, OS patch age, modified device, key age, stale
pairings, open ports, anomalies, advisories, screen lock, disk encryption, clock
skew, indicator mismatch) into findings, a score, a level and recommended
actions such as "disable unattended access". It never touches the OS, a clock or the
network, and nothing it sees leaves the device.

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.