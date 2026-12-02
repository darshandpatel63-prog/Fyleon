# shared/premium

Plan limits as data (the Round 4 matrix in docs/v3/05), the premium master switch
(OFF means everyone is on the Free plan), lease validity (device-bound, time window,
offline grace, clock-tamper protection) and the four-layer vault state machine
(layers must pass in order, any failure resets, lockout after repeated failures,
closes when the lease ends). The cryptography of the layers, the server, Razorpay and
Firebase are **not** here; signature checking is injected and the layer results are
inputs.

Status (2026-10-22): **Tested in CI** — `ci-check` run #3 was green (commit 901709a), so this crate compiled and all of its tests passed (the individual test counts were not seen). The same rules also pass in `tools/reference-model`. See `../../docs/v3/23-implementation-status.md`.