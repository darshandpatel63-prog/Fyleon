// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Connecting again after pairing: no QR, and only for devices that are still paired.

use rld_app_core::ceremony::Device;
use rld_app_core::platform::Platform;
use rld_app_core::{CoreError, Event, PairState};
use rld_crypto::{IdentityKeys, NoiseStatic, RemoteIdentity};
use rld_networking::connect::{Connector, Established, Role};
use rld_networking::session::Session;
use rld_networking::tcp::{accept_timeout, recv_messages, run_handshake, send_message, TcpLink};
use rld_protocol::{Envelope, Message, PROTOCOL_VERSION};
use std::collections::BTreeMap;
use std::net::TcpListener;
use std::thread;
use std::time::Duration;

const T0: u64 = 1_700_000_000;
const WAIT: Duration = Duration::from_secs(5);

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

fn ping(message_id: u64, nonce: u64) -> Envelope {
    Envelope {
        version: PROTOCOL_VERSION,
        session_id: 1,
        message_id,
        counter: 0,
        message: Message::Ping { nonce },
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

/// Runs a handshake between a client and a server connector in memory.
fn run(client: &mut Connector, server: &mut Connector) -> Result<(Established, Established), CoreError> {
    let mut to_server = client.start()?;
    let mut to_client = server.start()?;
    let mut client_done: Option<Established> = None;
    let mut server_done: Option<Established> = None;
    for _ in 0..6 {
        let bytes = std::mem::take(&mut to_server);
        if !bytes.is_empty() {
            let step = server.on_bytes(&bytes)?;
            to_client.extend_from_slice(&step.send);
            if step.established.is_some() {
                server_done = step.established;
            }
        }
        let bytes = std::mem::take(&mut to_client);
        if !bytes.is_empty() {
            let step = client.on_bytes(&bytes)?;
            to_server.extend_from_slice(&step.send);
            if step.established.is_some() {
                client_done = step.established;
            }
        }
        if client_done.is_some() && server_done.is_some() {
            break;
        }
    }
    match (client_done, server_done) {
        (Some(c), Some(s)) => Ok((c, s)),
        _ => Err(CoreError::BadState),
    }
}

#[test]
fn a_paired_device_reconnects_without_a_qr_and_both_sides_agree() {
    let (mut host_dev, mut scan_dev) = paired();
    let host_id = host_dev.device_id();
    let mut client = scan_dev.begin_connect(&host_id).unwrap();
    let mut server = host_dev.begin_accept().unwrap();
    let (c, s) = run(&mut client, &mut server).unwrap();
    assert_eq!(c.remote.device_id, host_id);
    assert_eq!(s.remote.device_id, scan_dev.device_id());
    assert_eq!(host_dev.authorize_remote(&s.remote).unwrap(), PairState::Connected);
    assert_eq!(scan_dev.authorize_remote(&c.remote).unwrap(), PairState::Connected);
}

#[test]
fn an_away_pair_comes_back_even_when_auto_reconnect_is_off() {
    let (mut host_dev, mut scan_dev) = paired();
    let host_id = host_dev.device_id();
    let scan_id = scan_dev.device_id();
    host_dev.set_auto_reconnect(&scan_id, false).unwrap();
    assert_eq!(host_dev.apply_pair_event(&scan_id, Event::LinkLost).unwrap(), PairState::Away);
    scan_dev.apply_pair_event(&host_id, Event::LinkLost).unwrap();

    let mut client = scan_dev.begin_connect(&host_id).unwrap();
    let mut server = host_dev.begin_accept().unwrap();
    let (c, s) = run(&mut client, &mut server).unwrap();
    assert_eq!(host_dev.authorize_remote(&s.remote).unwrap(), PairState::Connected);
    assert_eq!(scan_dev.authorize_remote(&c.remote).unwrap(), PairState::Connected);
    assert_eq!(host_dev.list_pairs()[0].state, PairState::Connected);
}

#[test]
fn disconnected_paused_and_blocked_pairs_are_refused() {
    // disconnected: the keys are gone, the client cannot even start
    let (_host, mut scan_dev) = paired();
    let host_id = _host.device_id();
    scan_dev.apply_pair_event(&host_id, Event::UserDisconnect).unwrap();
    assert_eq!(
        scan_dev.begin_connect(&host_id).err(),
        Some(CoreError::NotAllowed(PairState::Disconnected))
    );

    // paused on the host: the handshake works, the host refuses
    let (mut host_dev, mut scan_dev) = paired();
    let host_id = host_dev.device_id();
    let scan_id = scan_dev.device_id();
    host_dev.apply_pair_event(&scan_id, Event::UserPause).unwrap();
    let mut client = scan_dev.begin_connect(&host_id).unwrap();
    let mut server = host_dev.begin_accept().unwrap();
    let (_c, s) = run(&mut client, &mut server).unwrap();
    assert_eq!(
        host_dev.authorize_remote(&s.remote).err(),
        Some(CoreError::NotAllowed(PairState::Paused))
    );

    // blocked on the host
    let (mut host_dev, mut scan_dev) = paired();
    let host_id = host_dev.device_id();
    let scan_id = scan_dev.device_id();
    host_dev.apply_pair_event(&scan_id, Event::UserBlock).unwrap();
    let mut client = scan_dev.begin_connect(&host_id).unwrap();
    let mut server = host_dev.begin_accept().unwrap();
    let (_c, s) = run(&mut client, &mut server).unwrap();
    assert_eq!(
        host_dev.authorize_remote(&s.remote).err(),
        Some(CoreError::NotAllowed(PairState::Blocked))
    );
}

#[test]
fn a_stranger_and_a_changed_key_are_refused() {
    let (mut host_dev, scan_dev) = paired();
    let host_id = host_dev.device_id();

    // a device that was never paired reaches the host
    let noise = NoiseStatic::generate().unwrap();
    let stranger_keys = IdentityKeys::from_seed(&[77u8; 32]);
    let mut client =
        Connector::new(Role::Initiator, &noise, &stranger_keys, None, Some(host_id)).unwrap();
    let mut server = host_dev.begin_accept().unwrap();
    let (_c, s) = run(&mut client, &mut server).unwrap();
    assert_eq!(host_dev.authorize_remote(&s.remote).err(), Some(CoreError::UnknownPair));

    // right id, wrong key
    let forged = RemoteIdentity { device_id: scan_dev.device_id(), ed_public: [0u8; 32] };
    assert_eq!(host_dev.authorize_remote(&forged).err(), Some(CoreError::KeyMismatch));

    // the client side refuses to start for someone who is not in its list
    let mut loner = Device::new(Fake::new(T0, 150)).unwrap();
    assert_eq!(loner.begin_connect(&host_id).err(), Some(CoreError::UnknownPair));
}

fn device_from_store(store: BTreeMap<String, Vec<u8>>) -> Device<Fake> {
    let mut fake = Fake::new(T0, 5);
    fake.store = store;
    Device::new(fake).unwrap()
}

#[test]
fn reconnect_over_a_real_tcp_socket_after_a_restart() {
    let (host_dev, scan_dev) = paired();
    let host_id = host_dev.device_id();
    let host_store = host_dev.platform().store.clone();
    let scan_store = scan_dev.platform().store.clone();
    drop(host_dev);
    drop(scan_dev);

    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || -> Result<PairState, String> {
        let mut dev = device_from_store(host_store);
        let mut conn = dev.begin_accept().map_err(|e| format!("{:?}", e))?;
        let mut link = accept_timeout(&listener, WAIT).map_err(|e| format!("{:?}", e))?;
        let (est, leftover) =
            run_handshake(&mut link, &mut conn, WAIT).map_err(|e| format!("{:?}", e))?;
        let state = dev.authorize_remote(&est.remote).map_err(|e| format!("{:?}", e))?;
        let mut session = Session::new(est.channel);
        let mut got = session.on_frames(leftover).map_err(|e| format!("{:?}", e))?;
        while got.is_empty() {
            got = recv_messages(&mut link, &mut session, WAIT).map_err(|e| format!("{:?}", e))?;
        }
        send_message(&mut link, &mut session, &ping(got[0].message_id + 1, 2))
            .map_err(|e| format!("{:?}", e))?;
        Ok(state)
    });

    let mut dev = device_from_store(scan_store);
    let mut conn = dev.begin_connect(&host_id).unwrap();
    let mut link = TcpLink::connect(addr, WAIT).unwrap();
    let (est, _left) = run_handshake(&mut link, &mut conn, WAIT).unwrap();
    assert_eq!(dev.authorize_remote(&est.remote).unwrap(), PairState::Connected);
    let mut session = Session::new(est.channel);
    send_message(&mut link, &mut session, &ping(7, 1)).unwrap();
    let mut answer: Vec<Envelope> = Vec::new();
    while answer.is_empty() {
        answer = recv_messages(&mut link, &mut session, WAIT).unwrap();
    }
    assert_eq!(answer, vec![ping(8, 2)]);
    assert_eq!(server.join().unwrap().unwrap(), PairState::Connected);
}
