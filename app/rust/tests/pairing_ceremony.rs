// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The whole QR pairing between two app cores that only exchange bytes (no network).

use rld_app_core::ceremony::{Device, HostPairing, ScannerPairing};
use rld_app_core::invite_view::parse_invite_text;
use rld_app_core::platform::Platform;
use rld_app_core::CoreError;
use rld_identity::invite::RedeemError;
use rld_networking::framing::encode_frame;
use rld_identity::qr::QrError;
use std::collections::BTreeMap;

const T0: u64 = 1_700_000_000;

struct Fake {
    now: u64,
    counter: u8,
    store: BTreeMap<String, Vec<u8>>,
}

impl Fake {
    fn new(now: u64, start: u8) -> Fake {
        Fake { now, counter: start, store: BTreeMap::new() }
    }
}

impl Platform for Fake {
    fn now(&self) -> u64 {
        self.now
    }
    fn random(&mut self, out: &mut [u8]) {
        for b in out.iter_mut() {
            self.counter = self.counter.wrapping_add(37);
            *b = self.counter | 1;
        }
    }
    fn store_get(&self, key: &str) -> Option<Vec<u8>> {
        self.store.get(key).cloned()
    }
    fn store_put(&mut self, key: &str, value: &[u8]) {
        self.store.insert(key.to_string(), value.to_vec());
    }
    fn store_delete(&mut self, key: &str) {
        self.store.remove(key);
    }
}

struct Setup {
    host_dev: Device<Fake>,
    scan_dev: Device<Fake>,
    host: HostPairing,
    scanner: ScannerPairing,
    first: Vec<u8>,
    qr_text: String,
}

fn setup() -> Setup {
    let mut host_dev = Device::new(Fake::new(T0, 1)).unwrap();
    let mut scan_dev = Device::new(Fake::new(T0, 100)).unwrap();
    let offer = host_dev.create_invite(vec!["192.168.1.20:47600".to_string()]).unwrap();
    let host = host_dev.begin_host_pairing().unwrap();
    let (scanner, first) = scan_dev.begin_scan_pairing(&offer.text).unwrap();
    Setup { host_dev, scan_dev, host, scanner, first, qr_text: offer.text }
}

/// Moves bytes both ways in pieces of `chunk` bytes until both sides show their six digits.
fn pump(s: &mut Setup, chunk: usize) -> Result<(), CoreError> {
    let mut to_host: Vec<u8> = s.first.clone();
    let mut to_scanner: Vec<u8> = Vec::new();
    for _ in 0..10 {
        let bytes = std::mem::take(&mut to_host);
        for piece in bytes.chunks(chunk) {
            let step = s.host.on_bytes(&mut s.host_dev, piece)?;
            to_scanner.extend_from_slice(&step.send);
        }
        let bytes = std::mem::take(&mut to_scanner);
        for piece in bytes.chunks(chunk) {
            let step = s.scanner.on_bytes(piece)?;
            to_host.extend_from_slice(&step.send);
        }
        if s.host.sas().is_some() && s.scanner.sas().is_some() {
            break;
        }
    }
    Ok(())
}

#[test]
fn full_pairing_with_every_piece_size() {
    for chunk in [1usize, 5, 64, 100_000] {
        let mut s = setup();
        pump(&mut s, chunk).unwrap();
        let sas = s.scanner.sas().unwrap().to_string();
        assert_eq!(sas.len(), 6);
        assert_eq!(Some(sas.as_str()), s.host.sas());

        // both users compare the digits; the scanner agrees first, the host later
        let (secret_bytes, scan_record) = s.scanner.confirm(&mut s.scan_dev).unwrap();
        assert!(s.host.confirm(&mut s.host_dev).unwrap().is_none());
        s.host.on_bytes(&mut s.host_dev, &secret_bytes).unwrap();
        let host_record = s.host.finish_if_ready(&mut s.host_dev).unwrap().unwrap();

        assert_eq!(scan_record.pair_secret, host_record.pair_secret);
        assert_eq!(scan_record.peer, s.host_dev.device_id());
        assert_eq!(host_record.peer, s.scan_dev.device_id());
        assert_eq!(s.scan_dev.load_pair(&s.host_dev.device_id()), Some(scan_record));
        assert_eq!(s.host_dev.load_pair(&s.scan_dev.device_id()), Some(host_record));

        // the same QR cannot be used again
        assert_eq!(s.host_dev.begin_host_pairing().err(), Some(CoreError::NoActiveInvite));
    }
}

#[test]
fn the_host_may_confirm_after_the_secret_arrived() {
    let mut s = setup();
    pump(&mut s, 64).unwrap();
    let (secret_bytes, _) = s.scanner.confirm(&mut s.scan_dev).unwrap();
    s.host.on_bytes(&mut s.host_dev, &secret_bytes).unwrap();
    assert!(s.host.finish_if_ready(&mut s.host_dev).unwrap().is_none());
    assert!(s.host.confirm(&mut s.host_dev).unwrap().is_some());
}

#[test]
fn different_digits_mean_nothing_is_stored() {
    let mut s = setup();
    pump(&mut s, 64).unwrap();
    s.scanner.reject();
    assert_eq!(s.scanner.confirm(&mut s.scan_dev).err(), Some(CoreError::BadState));
    s.host.reject(&mut s.host_dev);
    assert_eq!(s.host.confirm(&mut s.host_dev).err(), Some(CoreError::BadState));
    assert!(s.scan_dev.load_pair(&s.host_dev.device_id()).is_none());
    assert!(s.host_dev.load_pair(&s.scan_dev.device_id()).is_none());
}

#[test]
fn an_expired_qr_is_refused_by_the_scanner() {
    let mut host_dev = Device::new(Fake::new(T0, 1)).unwrap();
    let mut scan_dev = Device::new(Fake::new(T0 + 400, 100)).unwrap();
    let offer = host_dev.create_invite(Vec::new()).unwrap();
    assert_eq!(
        scan_dev.begin_scan_pairing(&offer.text).err(),
        Some(CoreError::Invite(QrError::Expired))
    );
}

#[test]
fn a_host_that_confirms_after_the_invite_expired_stores_nothing() {
    let mut s = setup();
    pump(&mut s, 64).unwrap();
    let (secret_bytes, _) = s.scanner.confirm(&mut s.scan_dev).unwrap();
    s.host.on_bytes(&mut s.host_dev, &secret_bytes).unwrap();
    s.host_dev.platform_mut().now = T0 + 301;
    assert_eq!(
        s.host.confirm(&mut s.host_dev).err(),
        Some(CoreError::Redeem(RedeemError::Expired))
    );
    assert!(s.host_dev.load_pair(&s.scan_dev.device_id()).is_none());
}

#[test]
fn a_second_pair_secret_is_refused() {
    let mut s = setup();
    pump(&mut s, 64).unwrap();
    let (secret_bytes, _) = s.scanner.confirm(&mut s.scan_dev).unwrap();
    s.host.on_bytes(&mut s.host_dev, &secret_bytes).unwrap();
    // the same bytes again are a replay of the sealed packet and kill the pairing
    assert!(s.host.on_bytes(&mut s.host_dev, &secret_bytes).is_err());
    assert_eq!(s.host.confirm(&mut s.host_dev).err(), Some(CoreError::BadState));
}

#[test]
fn identity_survives_a_restart_and_a_damaged_store_is_not_replaced() {
    let first = Device::new(Fake::new(T0, 1)).unwrap();
    let id = first.device_id();
    let kept = first.platform().store.clone();

    let mut again = Fake::new(T0, 77);
    again.store = kept.clone();
    assert_eq!(Device::new(again).unwrap().device_id(), id);

    let mut broken = Fake::new(T0, 77);
    broken.store = kept;
    broken.store.insert("identity_seed".to_string(), vec![1, 2, 3]);
    assert_eq!(Device::new(broken).err(), Some(CoreError::StoreCorrupt));
}

#[test]
fn the_qr_text_is_never_printed_and_the_view_matches_the_host() {
    let mut s = setup();
    let view = parse_invite_text(&s.qr_text, T0 + 5).unwrap();
    assert_eq!(view.seconds_left, 295);
    let offer = s.host_dev.create_invite(Vec::new()).unwrap();
    let shown = format!("{:?}", offer);
    assert!(shown.contains("redacted"));
    assert!(!shown.contains("RLD1:"));
}

#[test]
fn three_failed_attempts_destroy_the_qr_and_lock_pairing_for_a_minute() {
    let mut host_dev = Device::new(Fake::new(T0, 1)).unwrap();
    host_dev.create_invite(Vec::new()).unwrap();
    let junk = encode_frame(&[0xabu8; 40]).unwrap();
    for i in 0..3u64 {
        host_dev.platform_mut().now = T0 + i;
        let mut host = host_dev.begin_host_pairing().unwrap();
        assert!(host.on_bytes(&mut host_dev, &junk).is_err());
    }
    // locked: no new pairing, no new invite, and the old QR is gone
    assert_eq!(host_dev.begin_host_pairing().err(), Some(CoreError::LockedOut));
    assert_eq!(host_dev.create_invite(Vec::new()).err(), Some(CoreError::LockedOut));
    host_dev.platform_mut().now = T0 + 2 + 59;
    assert_eq!(host_dev.begin_host_pairing().err(), Some(CoreError::LockedOut));
    host_dev.platform_mut().now = T0 + 2 + 60;
    assert_eq!(host_dev.begin_host_pairing().err(), Some(CoreError::NoActiveInvite));

    // after the lockout a new invite works and a good pairing clears the failures
    let mut scan_dev = Device::new(Fake::new(T0 + 62, 100)).unwrap();
    host_dev.platform_mut().now = T0 + 62;
    let offer = host_dev.create_invite(Vec::new()).unwrap();
    let mut host = host_dev.begin_host_pairing().unwrap();
    let (mut scanner, first) = scan_dev.begin_scan_pairing(&offer.text).unwrap();
    let mut to_host = first;
    let mut to_scanner: Vec<u8> = Vec::new();
    for _ in 0..4 {
        let bytes = std::mem::take(&mut to_host);
        if !bytes.is_empty() {
            to_scanner.extend_from_slice(&host.on_bytes(&mut host_dev, &bytes).unwrap().send);
        }
        let bytes = std::mem::take(&mut to_scanner);
        if !bytes.is_empty() {
            to_host.extend_from_slice(&scanner.on_bytes(&bytes).unwrap().send);
        }
    }
    assert_eq!(scanner.sas(), host.sas());
    let (secret_bytes, _) = scanner.confirm(&mut scan_dev).unwrap();
    host.on_bytes(&mut host_dev, &secret_bytes).unwrap();
    assert!(host.confirm(&mut host_dev).unwrap().is_some());
}

#[test]
fn different_digits_count_as_a_failed_attempt() {
    let mut s = setup();
    pump(&mut s, 64).unwrap();
    s.host.reject(&mut s.host_dev);
    // two more rejections lock pairing
    for i in 0..2u64 {
        s.host_dev.platform_mut().now = T0 + 1 + i;
        let mut again = match s.host_dev.begin_host_pairing() {
            Ok(h) => h,
            Err(e) => panic!("pairing was locked too early: {:?}", e),
        };
        again.reject(&mut s.host_dev);
    }
    assert_eq!(s.host_dev.begin_host_pairing().err(), Some(CoreError::LockedOut));
}
