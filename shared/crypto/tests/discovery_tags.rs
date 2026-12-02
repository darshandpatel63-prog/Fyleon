// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Private discovery tags (docs/v2/12 "Private discovery"). The known answers come from the
//! Python model in tools/reference-model/discovery_model.py (HKDF written there with HMAC).

use rld_crypto::{beacon_tag, discovery_key};

const KEY_HEX: &str = "2f77c8177f1f631fa54bb7ce58c5bbb0c1c9d029673b6e3269555cacd34238ba";
const TAG_HEX: &str = "5665a4695cd04e94db404d96511ae44b";

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

fn pair_secret() -> [u8; 32] {
    let mut s = [0u8; 32];
    for (i, b) in s.iter_mut().enumerate() {
        *b = i as u8;
    }
    s
}

fn sender() -> [u8; 16] {
    let mut s = [0u8; 16];
    for (i, b) in s.iter_mut().enumerate() {
        *b = 100 + i as u8;
    }
    s
}

#[test]
fn known_answers_match_the_python_model() {
    let key = discovery_key(&pair_secret()).unwrap();
    assert_eq!(hex(&key), KEY_HEX);
    let tag = beacon_tag(&key, 5, &sender()).unwrap();
    assert_eq!(hex(&tag), TAG_HEX);
}

#[test]
fn tag_changes_with_the_slot_the_sender_and_the_key() {
    let key = discovery_key(&pair_secret()).unwrap();
    let base = beacon_tag(&key, 5, &sender()).unwrap();
    assert_eq!(base, beacon_tag(&key, 5, &sender()).unwrap());
    assert_ne!(base, beacon_tag(&key, 6, &sender()).unwrap());
    let mut other_sender = sender();
    other_sender[0] ^= 1;
    assert_ne!(base, beacon_tag(&key, 5, &other_sender).unwrap());
    let mut other_secret = pair_secret();
    other_secret[31] ^= 1;
    let other_key = discovery_key(&other_secret).unwrap();
    assert_ne!(key, other_key);
    assert_ne!(base, beacon_tag(&other_key, 5, &sender()).unwrap());
}
