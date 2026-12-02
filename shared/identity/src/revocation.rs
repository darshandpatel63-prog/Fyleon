// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Signed revocation records ordered by counters, not clocks (docs/v2/05).
//! A revoked device id stays revoked; a new device uses a new key and id.

use crate::{DeviceId, SignatureVerifier};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RevocationRecord {
    pub target: DeviceId,
    pub counter: u64,
    pub signer: DeviceId,
    pub signature: Vec<u8>,
}

impl RevocationRecord {
    /// The exact bytes that are signed.
    pub fn signing_bytes(&self) -> Vec<u8> {
        let mut v: Vec<u8> = b"RLD-REVOKE-v1".to_vec();
        v.extend_from_slice(&self.target);
        v.extend_from_slice(&self.counter.to_be_bytes());
        v.extend_from_slice(&self.signer);
        v
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RevokeError {
    NotAdmin,
    BadSignature,
    Replay,
}

pub struct RevocationList<V: SignatureVerifier> {
    verifier: V,
    last_counter: BTreeMap<DeviceId, u64>,
}

impl<V: SignatureVerifier> RevocationList<V> {
    pub fn new(verifier: V) -> Self {
        RevocationList { verifier, last_counter: BTreeMap::new() }
    }

    pub fn apply(&mut self, rec: &RevocationRecord, admins: &BTreeSet<DeviceId>) -> Result<(), RevokeError> {
        if !admins.contains(&rec.signer) {
            return Err(RevokeError::NotAdmin);
        }
        if !self.verifier.verify(&rec.signer, &rec.signing_bytes(), &rec.signature) {
            return Err(RevokeError::BadSignature);
        }
        if let Some(last) = self.last_counter.get(&rec.target) {
            if rec.counter <= *last {
                return Err(RevokeError::Replay);
            }
        }
        self.last_counter.insert(rec.target, rec.counter);
        Ok(())
    }

    pub fn is_revoked(&self, id: &DeviceId) -> bool {
        self.last_counter.contains_key(id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{test_sign, TestVerifier};

    fn record(target: DeviceId, counter: u64, signer: DeviceId) -> RevocationRecord {
        let mut r = RevocationRecord { target, counter, signer, signature: Vec::new() };
        r.signature = test_sign(&signer, &r.signing_bytes());
        r
    }

    #[test]
    fn valid_record_revokes_and_replay_is_rejected() {
        let admin = [1u8; 16];
        let victim = [2u8; 16];
        let mut admins = BTreeSet::new();
        admins.insert(admin);
        let mut list = RevocationList::new(TestVerifier);
        assert!(!list.is_revoked(&victim));
        assert_eq!(list.apply(&record(victim, 5, admin), &admins), Ok(()));
        assert!(list.is_revoked(&victim));
        assert_eq!(list.apply(&record(victim, 5, admin), &admins), Err(RevokeError::Replay));
        assert_eq!(list.apply(&record(victim, 4, admin), &admins), Err(RevokeError::Replay));
        assert_eq!(list.apply(&record(victim, 6, admin), &admins), Ok(()));
    }

    #[test]
    fn non_admin_and_forged_signature_are_rejected() {
        let admin = [1u8; 16];
        let stranger = [3u8; 16];
        let victim = [2u8; 16];
        let mut admins = BTreeSet::new();
        admins.insert(admin);
        let mut list = RevocationList::new(TestVerifier);
        assert_eq!(list.apply(&record(victim, 1, stranger), &admins), Err(RevokeError::NotAdmin));
        let mut forged = record(victim, 1, admin);
        forged.signature[0] ^= 0xff;
        assert_eq!(list.apply(&forged, &admins), Err(RevokeError::BadSignature));
        let mut tampered = record(victim, 1, admin);
        tampered.counter = 2; // signature no longer matches
        assert_eq!(list.apply(&tampered, &admins), Err(RevokeError::BadSignature));
        assert!(!list.is_revoked(&victim));
    }
}
