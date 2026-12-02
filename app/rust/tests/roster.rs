// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The pair list on a device: names, states, keys deleted on Disconnect and Block.

use rld_app_core::ceremony::Device;
use rld_app_core::invite_view::safety_number;
use rld_app_core::platform::Platform;
use rld_app_core::{CoreError, Event, PairState};
use rld_identity::pairing::TransitionError;
use rld_identity::profile::NicknameError;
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

/// Two devices that finished the QR pairing; returns the host and the scanner.
fn paired() -> (Device<Fake>, Device<Fake>) {
    let mut host_dev = Device::new(Fake::new(T0, 1)).unwrap();
    let mut scan_dev = Device::new(Fake::new(T0, 100)).unwrap();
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
    let (secret_bytes, _) = scanner.confirm(&mut scan_dev).unwrap();
    host.on_bytes(&mut host_dev, &secret_bytes).unwrap();
    assert!(host.confirm(&mut host_dev).unwrap().is_some());
    (host_dev, scan_dev)
}

#[test]
fn a_new_pair_is_listed_as_connected_with_auto_reconnect_on() {
    let (host_dev, scan_dev) = paired();
    let list = host_dev.list_pairs();
    assert_eq!(list.len(), 1);
    let peer = scan_dev.device_id();
    assert_eq!(list[0].peer, peer);
    assert_eq!(list[0].safety_number, safety_number(&peer));
    assert_eq!(list[0].nickname, None);
    assert_eq!(list[0].state, PairState::Connected);
    assert!(list[0].auto_reconnect);
    assert!(list[0].has_keys);
    assert_eq!(scan_dev.list_pairs().len(), 1);
}

#[test]
fn nicknames_follow_the_rules_and_survive_a_restart() {
    let (mut host_dev, scan_dev) = paired();
    let peer = scan_dev.device_id();
    host_dev.set_nickname(&peer, "  Dad's laptop ").unwrap();
    assert_eq!(host_dev.list_pairs()[0].nickname.as_deref(), Some("Dad's laptop"));
    assert_eq!(
        host_dev.set_nickname(&peer, &"x".repeat(41)).err(),
        Some(CoreError::Nickname(NicknameError::TooLong))
    );
    assert_eq!(host_dev.set_nickname(&peer, "   ").err(), Some(CoreError::Nickname(NicknameError::Empty)));
    assert_eq!(
        host_dev.set_nickname(&peer, "bad\nname").err(),
        Some(CoreError::Nickname(NicknameError::BadChar))
    );
    assert_eq!(host_dev.list_pairs()[0].nickname.as_deref(), Some("Dad's laptop"));

    let mut again = Fake::new(T0, 9);
    again.store = host_dev.platform().store.clone();
    let restarted = Device::new(again).unwrap();
    assert_eq!(restarted.list_pairs()[0].nickname.as_deref(), Some("Dad's laptop"));
    host_dev.clear_nickname(&peer).unwrap();
    assert_eq!(host_dev.list_pairs()[0].nickname, None);
}

#[test]
fn link_loss_and_return_follow_the_auto_reconnect_setting() {
    let (mut dev, other) = paired();
    let peer = other.device_id();
    assert_eq!(dev.apply_pair_event(&peer, Event::LinkLost).unwrap(), PairState::Away);
    assert_eq!(dev.apply_pair_event(&peer, Event::LinkRestored).unwrap(), PairState::Connected);

    dev.set_auto_reconnect(&peer, false).unwrap();
    assert!(!dev.list_pairs()[0].auto_reconnect);
    dev.apply_pair_event(&peer, Event::LinkLost).unwrap();
    assert_eq!(dev.apply_pair_event(&peer, Event::LinkRestored).unwrap(), PairState::Away);
}

#[test]
fn disconnect_deletes_the_keys_and_nothing_brings_the_pair_back() {
    let (mut dev, other) = paired();
    let peer = other.device_id();
    assert!(dev.load_pair(&peer).is_some());
    assert_eq!(dev.apply_pair_event(&peer, Event::UserDisconnect).unwrap(), PairState::Disconnected);
    assert!(dev.load_pair(&peer).is_none());
    let info = dev.list_pairs();
    assert_eq!(info[0].state, PairState::Disconnected);
    assert!(!info[0].has_keys);
    assert_eq!(dev.apply_pair_event(&peer, Event::LinkRestored).unwrap(), PairState::Disconnected);
    assert_eq!(
        dev.apply_pair_event(&peer, Event::UserReconnect).err(),
        Some(CoreError::Transition(TransitionError::NotAllowed {
            from: PairState::Disconnected,
            event: Event::UserReconnect
        }))
    );
}

#[test]
fn a_blocked_device_cannot_pair_again_until_it_is_unblocked() {
    let (mut dev, other) = paired();
    let peer = other.device_id();
    assert_eq!(dev.apply_pair_event(&peer, Event::UserBlock).unwrap(), PairState::Blocked);
    assert!(dev.load_pair(&peer).is_none());

    // the blocked device shows a QR and this device scans it: refused
    let mut other_again = other;
    let offer = other_again.create_invite(Vec::new()).unwrap();
    assert_eq!(dev.begin_scan_pairing(&offer.text).err(), Some(CoreError::Blocked));

    assert_eq!(dev.apply_pair_event(&peer, Event::UserUnblock).unwrap(), PairState::Disconnected);
    assert!(dev.begin_scan_pairing(&offer.text).is_ok());
}

#[test]
fn forget_works_only_for_disconnected_or_blocked_devices() {
    let (mut dev, other) = paired();
    let peer = other.device_id();
    assert_eq!(dev.forget_pair(&peer).err(), Some(CoreError::BadState));
    dev.apply_pair_event(&peer, Event::UserDisconnect).unwrap();
    dev.forget_pair(&peer).unwrap();
    assert!(dev.list_pairs().is_empty());
    assert_eq!(dev.forget_pair(&peer).err(), Some(CoreError::UnknownPair));
    assert_eq!(dev.set_nickname(&peer, "x").err(), Some(CoreError::UnknownPair));
    assert_eq!(dev.apply_pair_event(&peer, Event::LinkLost).err(), Some(CoreError::UnknownPair));
}

#[test]
fn a_paused_pair_resumes_as_away_after_a_restart_and_a_damaged_record_needs_review() {
    let (mut dev, other) = paired();
    let peer = other.device_id();
    assert_eq!(dev.apply_pair_event(&peer, Event::UserPause).unwrap(), PairState::Paused);

    let mut again = Fake::new(T0, 9);
    again.store = dev.platform().store.clone();
    let mut restarted = Device::new(again).unwrap();
    assert_eq!(restarted.list_pairs()[0].state, PairState::Paused);
    assert_eq!(restarted.apply_pair_event(&peer, Event::UserResume).unwrap(), PairState::Away);

    let mut broken = Fake::new(T0, 9);
    broken.store = dev.platform().store.clone();
    let key = format!("pair_meta:{}", peer.iter().map(|b| format!("{:02x}", b)).collect::<String>());
    broken.store.insert(key, vec![9, 9, 9]);
    let damaged = Device::new(broken).unwrap();
    assert_eq!(damaged.list_pairs()[0].state, PairState::NeedsReview);
    assert!(!damaged.list_pairs()[0].auto_reconnect);
}
