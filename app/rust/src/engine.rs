// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The engine that turns events into commands for the platform (G1, G2): it ties the pair list,
//! the reconnect planner, private discovery and the session table together. No I/O, no clock of
//! its own: the app gives it events and carries out the commands.
//!
//! * `Tick` (about once a second), `NetworkUp`, `Beacon` (a discovery packet arrived), `PairEvent`
//!   (link lost, pause, disconnect, block ...), `ConnectFailed`, `Connected` (a handshake with a
//!   paired device finished).
//! * Commands: `Connect` (try this device now, with an address if it was seen), `Reject` (close
//!   the connection), `ShowIndicator` (the "someone is connected" indicator on or off).
//!
//! Rules kept here: only an Away pair with auto-reconnect on is ever retried; waits grow 1, 2, 4 ...
//! 300 seconds with a little jitter; a sighting of the peer or the network coming back starts
//! again at once; nothing is tried while our own network is down; a Disconnected, Blocked, Paused
//! or NeedsReview pair is never retried; a connection is accepted only through `authorize_remote`;
//! a returning device inside the resume window gets its old session back (never more rights).

use crate::ceremony::Device;
use crate::platform::Platform;
use rld_crypto::RemoteIdentity;
use rld_discovery::beacon::make_beacon;
use rld_discovery::peers::Discovery;
use rld_identity::pairing::{Event, PairState, ReconnectKind};
use rld_identity::DeviceId;
use rld_session::reconnect::{plan, Plan, ReconnectPlanner, ReconnectPolicy};
use rld_session::table::{SessionState, SessionTable};
use std::collections::{BTreeMap, BTreeSet};
use std::net::{IpAddr, SocketAddr};

pub const RESUME_WINDOW_SECS: u64 = 600;
pub const SIGHTING_TTL_SECS: u64 = 120;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EngineEvent {
    Tick,
    NetworkUp(bool),
    Beacon { data: Vec<u8>, source: IpAddr },
    PairEvent { peer: DeviceId, event: Event },
    ConnectFailed { peer: DeviceId },
    /// A handshake with a paired device finished: its id and the public key it showed.
    Connected { device_id: DeviceId, ed_public: [u8; 32] },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    Connect { peer: DeviceId, addr: Option<SocketAddr>, kind: ReconnectKind },
    Reject { peer: DeviceId },
    ShowIndicator(bool),
}

pub struct Engine {
    network_up: bool,
    planners: BTreeMap<DeviceId, ReconnectPlanner>,
    in_flight: BTreeSet<DeviceId>,
    discovery: Discovery,
    known: BTreeSet<DeviceId>,
    pair_ids: BTreeMap<DeviceId, u64>,
    next_pair_id: u64,
    table: SessionTable,
    indicator: bool,
}

impl Engine {
    pub fn new<P: Platform>(device: &Device<P>) -> Engine {
        let mut engine = Engine {
            network_up: true,
            planners: BTreeMap::new(),
            in_flight: BTreeSet::new(),
            discovery: Discovery::new(device.device_id()),
            known: BTreeSet::new(),
            pair_ids: BTreeMap::new(),
            next_pair_id: 1,
            table: SessionTable::new(),
            indicator: false,
        };
        engine.sync(device);
        engine
    }

    fn pair_id(&mut self, peer: DeviceId) -> u64 {
        if let Some(id) = self.pair_ids.get(&peer) {
            return *id;
        }
        let id = self.next_pair_id;
        self.next_pair_id += 1;
        self.pair_ids.insert(peer, id);
        id
    }

    /// Brings discovery in line with the pair list. Called by `new` and after every event.
    pub fn sync<P: Platform>(&mut self, device: &Device<P>) {
        let mut wanted: BTreeSet<DeviceId> = BTreeSet::new();
        for info in device.list_pairs() {
            if !info.has_keys || info.state == PairState::Blocked || info.state == PairState::Disconnected {
                continue;
            }
            wanted.insert(info.peer);
            if self.known.contains(&info.peer) {
                continue;
            }
            let key = match device.load_pair(&info.peer).and_then(|r| r.pair_secret.discovery_key().ok()) {
                Some(k) => k,
                None => continue,
            };
            let id = self.pair_id(info.peer);
            self.discovery.add_peer(id, info.peer, key);
            self.known.insert(info.peer);
        }
        let gone: Vec<DeviceId> = self.known.iter().copied().filter(|p| !wanted.contains(p)).collect();
        for peer in gone {
            if let Some(id) = self.pair_ids.get(&peer) {
                self.discovery.remove_peer(*id);
            }
            self.known.remove(&peer);
        }
    }

    fn attach_session(&mut self, peer: DeviceId, now: u64) {
        let pid = self.pair_id(peer);
        let existing = self
            .table
            .visible()
            .into_iter()
            .find(|s| s.pair_id == pid)
            .map(|s| (s.id, s.state, s.grants.clone()));
        match existing {
            Some((id, SessionState::Suspended { .. }, grants)) => {
                let _ = self.table.resume(id, now, RESUME_WINDOW_SECS, &grants);
            }
            Some(_) => {}
            None => {
                let _ = self.table.open(pid, peer, &[], now);
            }
        }
    }

    /// The beacons to announce now: one for every Away pair with auto-reconnect on (so the number
    /// of beacons does not tell how many pairs exist).
    pub fn beacons<P: Platform>(&self, device: &Device<P>, port: u16) -> Vec<Vec<u8>> {
        let now = device.platform().now();
        let own = device.device_id();
        let mut out: Vec<Vec<u8>> = Vec::new();
        for info in device.list_pairs() {
            if info.state != PairState::Away || !info.auto_reconnect || !info.has_keys {
                continue;
            }
            let key = match device.load_pair(&info.peer).and_then(|r| r.pair_secret.discovery_key().ok()) {
                Some(k) => k,
                None => continue,
            };
            if let Ok(beacon) = make_beacon(&key, &own, port, now) {
                out.push(beacon.encode().to_vec());
            }
        }
        out
    }

    pub fn handle<P: Platform>(&mut self, device: &mut Device<P>, event: EngineEvent) -> Vec<Command> {
        let now = device.platform().now();
        let mut out: Vec<Command> = Vec::new();
        self.table.expire_suspended(now, RESUME_WINDOW_SECS);
        match event {
            EngineEvent::Tick => {}
            EngineEvent::NetworkUp(up) => {
                self.network_up = up;
                if up {
                    for planner in self.planners.values_mut() {
                        planner.reset(now);
                    }
                }
            }
            EngineEvent::Beacon { data, source } => {
                if let Ok(Some(pair_id)) = self.discovery.on_packet(&data, source, now) {
                    let peer = self.pair_ids.iter().find(|(_, id)| **id == pair_id).map(|(p, _)| *p);
                    if let Some(peer) = peer {
                        self.planners
                            .entry(peer)
                            .or_insert_with(|| ReconnectPlanner::new(ReconnectPolicy::default()))
                            .reset(now);
                    }
                }
            }
            EngineEvent::PairEvent { peer, event } => {
                if let Ok(state) = device.apply_pair_event(&peer, event) {
                    let pid = self.pair_id(peer);
                    self.table.on_pair_state(pid, state, now);
                    self.in_flight.remove(&peer);
                    match state {
                        PairState::Away => {
                            self.planners
                                .entry(peer)
                                .or_insert_with(|| ReconnectPlanner::new(ReconnectPolicy::default()))
                                .reset(now);
                        }
                        PairState::Disconnected | PairState::Blocked | PairState::NeedsReview => {
                            self.planners.remove(&peer);
                        }
                        _ => {}
                    }
                }
            }
            EngineEvent::ConnectFailed { peer } => {
                self.in_flight.remove(&peer);
                let mut byte = [0u8; 1];
                device.platform_mut().random(&mut byte);
                let jitter = u64::from(byte[0]) * 200 / 255;
                self.planners
                    .entry(peer)
                    .or_insert_with(|| ReconnectPlanner::new(ReconnectPolicy::default()))
                    .record_failure(now, jitter);
            }
            EngineEvent::Connected { device_id, ed_public } => {
                let peer = device_id;
                let remote = RemoteIdentity { device_id, ed_public };
                match device.authorize_remote(&remote) {
                    Ok(_) => {
                        self.in_flight.remove(&peer);
                        if let Some(planner) = self.planners.get_mut(&peer) {
                            planner.record_success();
                        }
                        self.attach_session(peer, now);
                    }
                    Err(_) => out.push(Command::Reject { peer }),
                }
            }
        }
        self.sync(device);
        for info in device.list_pairs() {
            if info.state != PairState::Away || !info.has_keys || self.in_flight.contains(&info.peer) {
                continue;
            }
            let pairing = match device.pairing_of(&info.peer) {
                Some(p) => p,
                None => continue,
            };
            let planner = self
                .planners
                .entry(info.peer)
                .or_insert_with(|| ReconnectPlanner::new(ReconnectPolicy::default()));
            if let Plan::Attempt(kind) = plan(&pairing, planner, now, RESUME_WINDOW_SECS, self.network_up) {
                self.in_flight.insert(info.peer);
                let addr = self.pair_ids.get(&info.peer).and_then(|pid| {
                    self.discovery.book().recent(*pid, now, SIGHTING_TTL_SECS).map(|s| s.endpoint)
                });
                out.push(Command::Connect { peer: info.peer, addr, kind });
            }
        }
        let want = self.table.indicator_required();
        if want != self.indicator {
            self.indicator = want;
            out.push(Command::ShowIndicator(want));
        }
        out
    }
}
