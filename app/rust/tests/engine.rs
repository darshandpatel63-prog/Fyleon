// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The engine: events in, commands out. Power cycles, sightings, network loss, refusals.

use rld_app_core::ceremony::Device;
use rld_app_core::engine::{Command, Engine, EngineEvent};
use rld_app_core::platform::Platform;
use rld_app_core::{Event, PairState};
use rld_discovery::beacon::{make_beacon, Beacon};
use rld_identity::pairing::ReconnectKind;
use rld_identity::DeviceId;
use std::collections::BTreeMap;
use std::net::IpAddr;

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

/// Two devices that finished the QR pairing; returns (host, scanner).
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

fn connect_cmd(peer: DeviceId, kind: ReconnectKind) -> Command {
    Command::Connect { peer, addr: None, kind }
}

fn link_lost(peer: DeviceId) -> EngineEvent {
    EngineEvent::PairEvent { peer, event: Event::LinkLost }
}

fn at<P: Platform>(dev: &mut Device<P>, f: impl FnOnce(&mut P)) {
    f(dev.platform_mut());
}

#[test]
fn a_connected_pair_needs_nothing() {
    let (_host, mut dev) = paired();
    let mut engine = Engine::new(&dev);
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
}

#[test]
fn an_away_pair_is_retried_with_growing_waits() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    // the link is lost: try at once
    assert_eq!(
        engine.handle(&mut dev, link_lost(host_id)),
        vec![connect_cmd(host_id, ReconnectKind::Resume)]
    );
    // a try is in flight: no second command
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
    // it failed: wait one second
    assert!(engine.handle(&mut dev, EngineEvent::ConnectFailed { peer: host_id }).is_empty());
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
    at(&mut dev, |p| p.now = T0 + 1);
    assert_eq!(
        engine.handle(&mut dev, EngineEvent::Tick),
        vec![connect_cmd(host_id, ReconnectKind::Resume)]
    );
    // failed again: wait two seconds
    engine.handle(&mut dev, EngineEvent::ConnectFailed { peer: host_id });
    at(&mut dev, |p| p.now = T0 + 2);
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
    at(&mut dev, |p| p.now = T0 + 3);
    assert_eq!(
        engine.handle(&mut dev, EngineEvent::Tick),
        vec![connect_cmd(host_id, ReconnectKind::Resume)]
    );
}

#[test]
fn a_sighting_of_the_peer_starts_a_try_at_once_with_its_address() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    engine.handle(&mut dev, link_lost(host_id));
    engine.handle(&mut dev, EngineEvent::ConnectFailed { peer: host_id });
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());

    // the host announces itself; both hold the same pair secret
    let key = host.load_pair(&dev.device_id()).unwrap().pair_secret.discovery_key().unwrap();
    let beacon = make_beacon(&key, &host_id, 47600, T0).unwrap();
    let source: IpAddr = "192.168.1.20".parse().unwrap();
    let cmds = engine.handle(&mut dev, EngineEvent::Beacon { data: beacon.encode().to_vec(), source });
    assert_eq!(
        cmds,
        vec![Command::Connect {
            peer: host_id,
            addr: Some("192.168.1.20:47600".parse().unwrap()),
            kind: ReconnectKind::Resume
        }]
    );
}

#[test]
fn a_stranger_beacon_changes_nothing() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    engine.handle(&mut dev, link_lost(host_id));
    engine.handle(&mut dev, EngineEvent::ConnectFailed { peer: host_id });
    let stranger = Beacon { tag: [9u8; 16], port: 47600 };
    let source: IpAddr = "10.0.0.9".parse().unwrap();
    let cmds = engine.handle(&mut dev, EngineEvent::Beacon { data: stranger.encode().to_vec(), source });
    assert!(cmds.is_empty());
}

#[test]
fn nothing_is_tried_while_our_own_network_is_down() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    assert!(engine.handle(&mut dev, EngineEvent::NetworkUp(false)).is_empty());
    assert!(engine.handle(&mut dev, link_lost(host_id)).is_empty());
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
    assert_eq!(
        engine.handle(&mut dev, EngineEvent::NetworkUp(true)),
        vec![connect_cmd(host_id, ReconnectKind::Resume)]
    );
}

#[test]
fn after_the_resume_window_the_try_is_a_new_handshake() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    engine.handle(&mut dev, link_lost(host_id));
    engine.handle(&mut dev, EngineEvent::ConnectFailed { peer: host_id });
    at(&mut dev, |p| p.now = T0 + 601);
    assert_eq!(
        engine.handle(&mut dev, EngineEvent::Tick),
        vec![connect_cmd(host_id, ReconnectKind::Rehandshake)]
    );
}

#[test]
fn auto_reconnect_off_and_ended_pairs_are_never_retried() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    dev.set_auto_reconnect(&host_id, false).unwrap();
    let mut engine = Engine::new(&dev);
    assert!(engine.handle(&mut dev, link_lost(host_id)).is_empty());
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());

    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    let ended = EngineEvent::PairEvent { peer: host_id, event: Event::UserDisconnect };
    assert!(engine.handle(&mut dev, ended).is_empty());
    assert!(engine.handle(&mut dev, link_lost(host_id)).is_empty());
    assert!(engine.handle(&mut dev, EngineEvent::Tick).is_empty());
    assert!(engine.handle(&mut dev, EngineEvent::NetworkUp(true)).is_empty());
}

#[test]
fn a_returning_device_gets_its_session_back_and_the_indicator_follows() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let host_key = dev.load_pair(&host_id).unwrap().peer_public;
    let mut engine = Engine::new(&dev);
    engine.handle(&mut dev, link_lost(host_id));

    let connected = EngineEvent::Connected { device_id: host_id, ed_public: host_key };
    assert_eq!(engine.handle(&mut dev, connected.clone()), vec![Command::ShowIndicator(true)]);
    assert_eq!(dev.list_pairs()[0].state, PairState::Connected);

    // the link drops: indicator off, and a try starts at once
    assert_eq!(
        engine.handle(&mut dev, link_lost(host_id)),
        vec![connect_cmd(host_id, ReconnectKind::Resume), Command::ShowIndicator(false)]
    );
    // it comes back inside the window: the same session, indicator on again
    at(&mut dev, |p| p.now = T0 + 30);
    assert_eq!(engine.handle(&mut dev, connected), vec![Command::ShowIndicator(true)]);
}

#[test]
fn a_device_that_may_not_connect_is_rejected() {
    let (mut host, scanner) = paired();
    let scan_id = scanner.device_id();
    let scan_key = host.load_pair(&scan_id).unwrap().peer_public;
    host.apply_pair_event(&scan_id, Event::UserPause).unwrap();
    let mut engine = Engine::new(&host);
    let cmds = engine.handle(&mut host, EngineEvent::Connected { device_id: scan_id, ed_public: scan_key });
    assert_eq!(cmds, vec![Command::Reject { peer: scan_id }]);

    // a device that is not in the list at all
    let cmds = engine.handle(&mut host, EngineEvent::Connected { device_id: [9u8; 16], ed_public: [9u8; 32] });
    assert_eq!(cmds, vec![Command::Reject { peer: [9u8; 16] }]);
}

#[test]
fn beacons_are_announced_only_for_away_pairs() {
    let (host, mut dev) = paired();
    let host_id = host.device_id();
    let mut engine = Engine::new(&dev);
    assert!(engine.beacons(&dev, 47600).is_empty());
    engine.handle(&mut dev, link_lost(host_id));
    let list = engine.beacons(&dev, 47600);
    assert_eq!(list.len(), 1);
    let key = dev.load_pair(&host_id).unwrap().pair_secret.discovery_key().unwrap();
    let expected = make_beacon(&key, &dev.device_id(), 47600, T0).unwrap();
    assert_eq!(Beacon::decode(&list[0]).unwrap(), expected);
    dev.set_auto_reconnect(&host_id, false).unwrap();
    assert!(engine.beacons(&dev, 47600).is_empty());
}
