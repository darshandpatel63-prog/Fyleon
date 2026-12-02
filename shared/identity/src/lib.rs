// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Device profile and nicknames, single-use invites, pairing state machine,
//! revocation records and a hash-chained audit log (docs/v2/05, docs/v3/02, 21).
//!
//! This crate contains NO cryptographic algorithms. Hashing and signature
//! checking are injected through the `Hasher256` and `SignatureVerifier`
//! traits. Production implementations must come from audited libraries
//! (no custom cryptography). Unit tests use clearly named test doubles.

pub type DeviceId = [u8; 16];

pub trait Hasher256 {
    fn hash(&self, data: &[u8]) -> [u8; 32];
}

pub trait SignatureVerifier {
    fn verify(&self, signer: &DeviceId, message: &[u8], signature: &[u8]) -> bool;
}

pub mod audit;
pub mod invite;
pub mod pairing;
pub mod profile;
pub mod qr;
pub mod revocation;

#[cfg(test)]
mod testutil;
