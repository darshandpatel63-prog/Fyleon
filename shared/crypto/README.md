# shared/crypto

Connects the rules crates to **audited cryptography libraries**. No algorithm is
implemented here:

* SHA-256 (`sha2`) for the `Hasher256` trait and for device ids.
* Ed25519 (`ed25519-dalek`) for device identity signatures (revocations, certificates, leases).
* The **Noise XX** handshake (`snow`, `Noise_XX_25519_ChaChaPoly_BLAKE2s`) for the secure
  channel: mutual authentication, forward secrecy, per-direction keys. Each side proves,
  inside the handshake, that its Noise key belongs to its Ed25519 identity (a signed
  binding), and the peer is checked against the expected device id.
* Replay protection: the Noise packet counter is checked with `rld_protocol::ReplayWindow`
  **after** the packet authenticates.

Honest limits: private keys here live in ordinary memory (production keys belong in the
Android Keystore, Secure Enclave, TPM or Secret Service; those adapters are not written),
random seeds must come from the platform, and the composition (binding signature plus
Noise) is **our design built from standard parts**, so it needs an external security review
before release (docs/v2/12, Phase 17).

Status (2026-10-22): **Built, untested**: it is not yet known whether `ci-check` run #3 (green, 16 seconds) included this crate; the run was probably the build before it. Use `ci-check` version 3, which prints the tested commit and every crate's result. Known-answer tests: SHA-256
("abc") and the RFC 8032 Ed25519 test vector 1 (both verified with an independent library).
