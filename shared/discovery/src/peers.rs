// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Recognising paired devices, and remembering where they were seen.
//!
//! * Only beacons of **paired** devices are recognised; everything else is dropped without being
//!   stored, so a flood of strange packets cannot grow memory (the book holds at most one entry
//!   per pair).
//! * Slots before, now and after are accepted, so clocks may differ by a few minutes.
//! * Removing a pair (Disconnect, Block) stops recognising it at once.
//! * A sighting is only a hint for the reconnect planner (`ReconnectPlanner::reset`); the
//!   handshake decides trust.

use crate::beacon::{epoch_of, Beacon, BeaconError};
use rld_crypto::{beacon_tag, CryptoError};
use rld_identity::DeviceId;
use std::net::{IpAddr, SocketAddr};

struct KnownPeer {
    pair_id: u64,
    peer: DeviceId,
    key: [u8; 32],
}

fn same_tag(a: &[u8; 16], b: &[u8; 16]) -> bool {
    let mut diff = 0u8;
    for i in 0..16 {
        diff |= a[i] ^ b[i];
    }
    diff == 0
}

pub struct Matcher {
    own_id: DeviceId,
    peers: Vec<KnownPeer>,
    table: Vec<([u8; 16], u64)>,
    table_epoch: Option<u64>,
}

impl Matcher {
    pub fn new(own_id: DeviceId) -> Self {
        Matcher { own_id, peers: Vec::new(), table: Vec::new(), table_epoch: None }
    }

    pub fn own_id(&self) -> &DeviceId {
        &self.own_id
    }

    pub fn peer_count(&self) -> usize {
        self.peers.len()
    }

    /// `key` is `rld_crypto::discovery_key(pair_secret)`. The key is never printed or logged.
    pub fn add_peer(&mut self, pair_id: u64, peer: DeviceId, key: [u8; 32]) {
        self.peers.retain(|p| p.pair_id != pair_id);
        self.peers.push(KnownPeer { pair_id, peer, key });
        self.table_epoch = None;
    }

    pub fn remove_peer(&mut self, pair_id: u64) {
        self.peers.retain(|p| p.pair_id != pair_id);
        self.table_epoch = None;
    }

    fn rebuild(&mut self, epoch: u64) -> Result<(), CryptoError> {
        let mut table: Vec<([u8; 16], u64)> = Vec::new();
        let first = epoch.saturating_sub(1);
        let last = epoch.saturating_add(1);
        for p in &self.peers {
            for slot in first..=last {
                let tag = beacon_tag(&p.key, slot, &p.peer)?;
                table.push((tag, p.pair_id));
            }
        }
        self.table = table;
        self.table_epoch = Some(epoch);
        Ok(())
    }

    /// The pair id whose peer sent this tag, or `None` for strangers and for our own echo.
    /// Compares against every stored tag without stopping early.
    pub fn recognize(&mut self, tag: &[u8; 16], now: u64) -> Result<Option<u64>, CryptoError> {
        let epoch = epoch_of(now);
        if self.table_epoch != Some(epoch) {
            self.rebuild(epoch)?;
        }
        let mut found: Option<u64> = None;
        for (expected, pair_id) in &self.table {
            if same_tag(expected, tag) {
                found = Some(*pair_id);
            }
        }
        Ok(found)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Sighting {
    pub pair_id: u64,
    pub last_seen: u64,
    pub endpoint: SocketAddr,
}

#[derive(Debug, Default)]
pub struct SightingBook {
    items: Vec<Sighting>,
}

impl SightingBook {
    pub fn new() -> Self {
        SightingBook::default()
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub fn observe(&mut self, pair_id: u64, endpoint: SocketAddr, now: u64) {
        if let Some(s) = self.items.iter_mut().find(|s| s.pair_id == pair_id) {
            s.last_seen = now;
            s.endpoint = endpoint;
            return;
        }
        self.items.push(Sighting { pair_id, last_seen: now, endpoint });
    }

    pub fn recent(&self, pair_id: u64, now: u64, ttl_secs: u64) -> Option<Sighting> {
        self.items
            .iter()
            .find(|s| s.pair_id == pair_id && now.saturating_sub(s.last_seen) <= ttl_secs)
            .copied()
    }

    pub fn forget(&mut self, pair_id: u64) {
        self.items.retain(|s| s.pair_id != pair_id);
    }

    pub fn purge(&mut self, now: u64, ttl_secs: u64) {
        self.items.retain(|s| now.saturating_sub(s.last_seen) <= ttl_secs);
    }
}

#[derive(Debug, PartialEq)]
pub enum DiscoveryError {
    Beacon(BeaconError),
    Crypto(CryptoError),
}

pub struct Discovery {
    matcher: Matcher,
    book: SightingBook,
}

impl Discovery {
    pub fn new(own_id: DeviceId) -> Self {
        Discovery { matcher: Matcher::new(own_id), book: SightingBook::new() }
    }

    pub fn add_peer(&mut self, pair_id: u64, peer: DeviceId, key: [u8; 32]) {
        self.matcher.add_peer(pair_id, peer, key);
    }

    /// Call when a pair is Disconnected or Blocked: stop recognising it and forget where it was.
    pub fn remove_peer(&mut self, pair_id: u64) {
        self.matcher.remove_peer(pair_id);
        self.book.forget(pair_id);
    }

    pub fn book(&self) -> &SightingBook {
        &self.book
    }

    pub fn book_mut(&mut self) -> &mut SightingBook {
        &mut self.book
    }

    /// Handles one received packet. `Ok(Some(pair_id))`: a paired device was seen (tell the
    /// reconnect planner). `Ok(None)`: a stranger or our own echo; nothing is stored.
    pub fn on_packet(
        &mut self,
        data: &[u8],
        source: IpAddr,
        now: u64,
    ) -> Result<Option<u64>, DiscoveryError> {
        let beacon = Beacon::decode(data).map_err(DiscoveryError::Beacon)?;
        let found = self
            .matcher
            .recognize(&beacon.tag, now)
            .map_err(DiscoveryError::Crypto)?;
        if let Some(pair_id) = found {
            self.book.observe(pair_id, SocketAddr::new(source, beacon.port), now);
        }
        Ok(found)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::beacon::make_beacon;
    use rld_crypto::discovery_key;

    const A: DeviceId = [1u8; 16];
    const B: DeviceId = [2u8; 16];
    const C: DeviceId = [3u8; 16];

    fn key_for(n: u8) -> [u8; 32] {
        discovery_key(&[n; 32]).unwrap()
    }

    fn ip(text: &str) -> IpAddr {
        text.parse::<IpAddr>().unwrap()
    }

    #[test]
    fn peer_is_recognised_in_the_slots_before_now_and_after() {
        let key = key_for(9);
        let mut m = Matcher::new(A);
        m.add_peer(7, B, key);
        let tag = beacon_tag(&key, 10, &B).unwrap();
        for now in [9 * 300, 10 * 300, 11 * 300 + 299] {
            assert_eq!(m.recognize(&tag, now).unwrap(), Some(7));
        }
        assert_eq!(m.recognize(&tag, 8 * 300 + 299).unwrap(), None);
        assert_eq!(m.recognize(&tag, 12 * 300).unwrap(), None);
    }

    #[test]
    fn own_echo_strangers_and_removed_peers_are_not_recognised() {
        let key = key_for(9);
        let mut m = Matcher::new(A);
        m.add_peer(7, B, key);
        let now = 10 * 300;
        let own = beacon_tag(&key, 10, &A).unwrap();
        assert_eq!(m.recognize(&own, now).unwrap(), None);
        assert_eq!(m.recognize(&[0u8; 16], now).unwrap(), None);
        let stranger = beacon_tag(&key_for(1), 10, &B).unwrap();
        assert_eq!(m.recognize(&stranger, now).unwrap(), None);
        let good = beacon_tag(&key, 10, &B).unwrap();
        assert_eq!(m.recognize(&good, now).unwrap(), Some(7));
        m.remove_peer(7);
        assert_eq!(m.recognize(&good, now).unwrap(), None);
        assert_eq!(m.peer_count(), 0);
    }

    #[test]
    fn several_pairs_are_told_apart_and_a_late_pair_is_picked_up() {
        let (k1, k2) = (key_for(1), key_for(2));
        let mut m = Matcher::new(A);
        m.add_peer(7, B, k1);
        let now = 10 * 300;
        let t1 = beacon_tag(&k1, 10, &B).unwrap();
        let t2 = beacon_tag(&k2, 10, &C).unwrap();
        assert_eq!(m.recognize(&t1, now).unwrap(), Some(7));
        assert_eq!(m.recognize(&t2, now).unwrap(), None);
        m.add_peer(8, C, k2);
        assert_eq!(m.recognize(&t2, now).unwrap(), Some(8));
        assert_eq!(m.recognize(&t1, now).unwrap(), Some(7));
        assert_eq!(m.peer_count(), 2);
    }

    #[test]
    fn sightings_expire_and_can_be_forgotten() {
        let mut book = SightingBook::new();
        let a: SocketAddr = "192.168.1.20:47600".parse().unwrap();
        let b: SocketAddr = "192.168.1.21:47600".parse().unwrap();
        book.observe(7, a, 1000);
        assert_eq!(book.recent(7, 1120, 120).map(|s| s.endpoint), Some(a));
        assert_eq!(book.recent(7, 1121, 120), None);
        book.observe(8, b, 1100);
        book.observe(8, a, 1150);
        assert_eq!(book.len(), 2);
        assert_eq!(book.recent(8, 1150, 120).map(|s| s.endpoint), Some(a));
        book.purge(1200, 120);
        assert_eq!(book.recent(7, 1200, 120), None);
        assert!(book.recent(8, 1200, 120).is_some());
        book.forget(8);
        assert!(book.is_empty());
    }

    #[test]
    fn a_packet_from_a_paired_device_is_recognised_and_remembered() {
        let key = key_for(9);
        let mut d = Discovery::new(A);
        d.add_peer(7, B, key);
        let now = 10 * 300 + 5;
        let beacon = make_beacon(&key, &B, 47600, now).unwrap();
        let got = d.on_packet(&beacon.encode(), ip("192.168.1.20"), now).unwrap();
        assert_eq!(got, Some(7));
        let seen = d.book().recent(7, now + 1, 120).unwrap();
        assert_eq!(seen.endpoint, "192.168.1.20:47600".parse::<SocketAddr>().unwrap());
    }

    #[test]
    fn strangers_and_our_own_echo_leave_no_trace() {
        let key = key_for(9);
        let mut d = Discovery::new(A);
        d.add_peer(7, B, key);
        let now = 10 * 300;
        let echo = make_beacon(&key, &A, 47600, now).unwrap();
        assert_eq!(d.on_packet(&echo.encode(), ip("192.168.1.99"), now).unwrap(), None);
        for n in 0..1000u32 {
            let mut tag = [0u8; 16];
            tag[..4].copy_from_slice(&n.to_be_bytes());
            let beacon = Beacon { tag, port: 5000 };
            assert_eq!(d.on_packet(&beacon.encode(), ip("10.0.0.7"), now).unwrap(), None);
        }
        assert!(d.book().is_empty());
    }

    #[test]
    fn damaged_packets_are_errors() {
        let mut d = Discovery::new(A);
        assert_eq!(
            d.on_packet(&[1u8; 5], ip("192.168.1.5"), 0),
            Err(DiscoveryError::Beacon(BeaconError::BadLength))
        );
    }

    #[test]
    fn a_removed_pair_is_no_longer_recognised_or_remembered() {
        let key = key_for(9);
        let mut d = Discovery::new(A);
        d.add_peer(7, B, key);
        let now = 10 * 300;
        let beacon = make_beacon(&key, &B, 47600, now).unwrap();
        assert_eq!(d.on_packet(&beacon.encode(), ip("192.168.1.20"), now).unwrap(), Some(7));
        d.remove_peer(7);
        assert!(d.book().is_empty());
        assert_eq!(d.on_packet(&beacon.encode(), ip("192.168.1.20"), now).unwrap(), None);
        assert!(d.book().is_empty());
    }
}
