# shared/network

Device roster kept **on the devices** (never in Firebase): membership certificates
signed by an existing device, approval of new devices, plan limits (Free 5,
Premium 11, Premium+ 18, Ultra unlimited shown as "25+ (Unlimited)"), the Ultra
permission step at the 101st device, downgrade pausing, auto-link with zero
permissions, join-request rate limiting and lazy live-link planning.

Rules: `docs/v3/21` (Round 6) and `docs/v3/22`. Signature checking is injected
(`rld_identity::SignatureVerifier`); no cryptography is implemented here.

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.