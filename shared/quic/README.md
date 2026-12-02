# shared/quic (rld-quic)

QUIC as the pipe under the I/O-free transport core (decision D-43, `docs/v3/28`). **Isolated**: it has its own `[workspace]` and its own `Cargo.lock`, and the root `Cargo.toml` lists it under `exclude`, so a problem here cannot hide the results of the other crates. `tools/ci/run-all.sh` tests it as a separate step ("shared/quic (isolated)"). When it is proven in CI it moves into the workspace.

Libraries (first version, versions fixed by `shared/quic/Cargo.lock` once the owner commits it): `quinn 0.11.12` (default features off, `runtime-tokio` and `rustls-ring` on), `rustls 0.23` (`ring`, `std`), `rcgen 0.14`, `tokio 1`.

**Security design:** QUIC does not authenticate anybody here. The outer TLS certificate is made in memory and the client accepts any certificate on purpose; everything that matters is sealed again by the Noise channel of `rld-networking` (QR secret, identity pinning, replay checks). Never use this crate without the `Connector` and `Session` on top.

Tests (`tests/quic.rs`, 4): handshake and a message over loopback QUIC, a server with another identity is refused by the client, connecting to nobody times out, waiting for a client that never comes times out.

Status (2026-11-06): **Tested in CI** (`ci-check #16`: 4 passed, own step PASS). Waiting for the owner to commit `shared/quic/Cargo.lock` (shown in the Summary); until then the libraries are not pinned.
