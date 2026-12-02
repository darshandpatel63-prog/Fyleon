// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The transport core over real sockets on this computer (loopback).

use rld_crypto::{IdentityKeys, NoiseStatic};
use rld_identity::DeviceId;
use rld_networking::connect::{Connector, Role};
use rld_networking::framing::encode_frame;
use rld_networking::session::Session;
use rld_networking::tcp::{
    accept_timeout, recv_messages, run_handshake, send_message, NetError, TcpLink,
};
use rld_networking::TransportError;
use rld_protocol::{Envelope, Message, PROTOCOL_VERSION};
use std::io::Write;
use std::net::{TcpListener, TcpStream};
use std::thread;
use std::time::Duration;

const WAIT: Duration = Duration::from_secs(5);

fn keys(n: u8) -> IdentityKeys {
    IdentityKeys::from_seed(&[n; 32])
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

/// Server side: accepts, runs the handshake, answers one message with the next message id.
fn echo_server(listener: TcpListener) -> Result<DeviceId, NetError> {
    let noise = NoiseStatic::generate().unwrap();
    let mut connector = Connector::new(Role::Responder, &noise, &keys(1), None, None)?;
    let mut link = accept_timeout(&listener, WAIT)?;
    let (established, leftover) = run_handshake(&mut link, &mut connector, WAIT)?;
    let remote = established.remote.device_id;
    let mut session = Session::new(established.channel);
    let mut got = session.on_frames(leftover)?;
    while got.is_empty() {
        got = recv_messages(&mut link, &mut session, WAIT)?;
    }
    let answer = ping(got[0].message_id + 1, 99);
    send_message(&mut link, &mut session, &answer)?;
    Ok(remote)
}

#[test]
fn handshake_and_a_message_work_over_a_real_socket() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || echo_server(listener));

    let noise = NoiseStatic::generate().unwrap();
    let mut connector =
        Connector::new(Role::Initiator, &noise, &keys(2), None, Some(keys(1).device_id())).unwrap();
    let mut link = TcpLink::connect(addr, WAIT).unwrap();
    let (established, leftover) = run_handshake(&mut link, &mut connector, WAIT).unwrap();
    assert!(leftover.is_empty());
    assert_eq!(established.remote.device_id, keys(1).device_id());
    let mut session = Session::new(established.channel);
    send_message(&mut link, &mut session, &ping(7, 1)).unwrap();
    let mut answer: Vec<Envelope> = Vec::new();
    while answer.is_empty() {
        answer = recv_messages(&mut link, &mut session, WAIT).unwrap();
    }
    assert_eq!(answer, vec![ping(8, 99)]);
    assert_eq!(server.join().unwrap().unwrap(), keys(2).device_id());
}

#[test]
fn a_silent_server_ends_the_handshake_with_a_timeout() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || {
        let link = accept_timeout(&listener, WAIT).unwrap();
        thread::sleep(Duration::from_millis(1500));
        drop(link);
    });
    let noise = NoiseStatic::generate().unwrap();
    let mut connector = Connector::new(Role::Initiator, &noise, &keys(2), None, None).unwrap();
    let mut link = TcpLink::connect(addr, WAIT).unwrap();
    let result = run_handshake(&mut link, &mut connector, Duration::from_millis(300));
    assert_eq!(result.err(), Some(NetError::Timeout));
    server.join().unwrap();
}

#[test]
fn a_connection_closed_during_the_handshake_is_an_error() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || {
        let link = accept_timeout(&listener, WAIT).unwrap();
        drop(link);
    });
    let noise = NoiseStatic::generate().unwrap();
    let mut connector = Connector::new(Role::Initiator, &noise, &keys(2), None, None).unwrap();
    let mut link = TcpLink::connect(addr, WAIT).unwrap();
    server.join().unwrap();
    let result = run_handshake(&mut link, &mut connector, WAIT);
    assert!(matches!(result.err(), Some(NetError::Closed) | Some(NetError::Io(_))));
}

#[test]
fn garbage_from_a_raw_client_is_refused_by_the_server() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || echo_server(listener));
    let mut raw = TcpStream::connect(addr).unwrap();
    raw.write_all(&encode_frame(&[0xabu8; 40]).unwrap()).unwrap();
    let result = server.join().unwrap();
    assert!(matches!(
        result.err(),
        Some(NetError::Transport(TransportError::Crypto(_)))
    ));
}

#[test]
fn nobody_connecting_ends_the_wait() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let result = accept_timeout(&listener, Duration::from_millis(200));
    assert_eq!(result.err(), Some(NetError::Timeout));
}
