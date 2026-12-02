// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! TEST-ONLY doubles. They are not cryptographically secure and are compiled
//! only for tests.

use crate::{DeviceId, Hasher256, SignatureVerifier};

pub struct TestHasher;

impl Hasher256 for TestHasher {
    fn hash(&self, data: &[u8]) -> [u8; 32] {
        let mut out = [0u8; 32];
        for lane in 0..4u64 {
            let mut h: u64 = 0xcbf2_9ce4_8422_2325 ^ lane.wrapping_mul(0x9e37_79b9_7f4a_7c15);
            for b in data {
                h ^= *b as u64;
                h = h.wrapping_mul(0x0000_0100_0000_01b3);
            }
            let start = (lane as usize) * 8;
            out[start..start + 8].copy_from_slice(&h.to_be_bytes());
        }
        out
    }
}

pub struct TestVerifier;

pub fn test_sign(signer: &DeviceId, message: &[u8]) -> Vec<u8> {
    let mut m = signer.to_vec();
    m.extend_from_slice(message);
    TestHasher.hash(&m).to_vec()
}

impl SignatureVerifier for TestVerifier {
    fn verify(&self, signer: &DeviceId, message: &[u8], signature: &[u8]) -> bool {
        test_sign(signer, message) == signature
    }
}
