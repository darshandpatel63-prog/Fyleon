// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Handshake and messages over plain byte pipes, in pieces of every size, with no network.

use rld_crypto::{pairing_psk, CryptoError, IdentityKeys, NoiseStatic};
use rld_identity::DeviceId;
use rld_networking::connect::{Connector, Established, Role};
use rld_networking::framing::encode_frame;
use rld_networking::framing::FrameError;
use rld_networking::session::Session;
use rld_networking::TransportError;
use rld_protocol::{Envelope, Message, PROTOCOL_VERSION};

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

/// Runs the whole handshake between a client (initiator) and a server (responder), moving the
/// bytes in pieces of `chunk` bytes.
fn connect(
    chunk: usize,
    client_psk: Option<[u8; 32]>,
    server_psk: Option<[u8; 32]>,
    client_expects: Option<DeviceId>,
    server_expects: Option<DeviceId>,
) -> Result<(Established, Established), TransportError> {
    let client_keys = keys(2);
    let server_keys = keys(1);
    let client_noise = NoiseStatic::generate().unwrap();
    let server_noise = NoiseStatic::generate().unwrap();
    let mut client =
        Connector::new(Role::Initiator, &client_noise, &client_keys, client_psk.as_ref(), client_expects)?;
    let mut server =
        Connector::new(Role::Responder, &server_noise, &server_keys, server_psk.as_ref(), server_expects)?;
    let mut to_server: Vec<u8> = client.start()?;
    let mut to_client: Vec<u8> = server.start()?;
    let mut client_done: Option<Established> = None;
    let mut server_done: Option<Established> = None;
    for _ in 0..10 {
        let bytes = std::mem::take(&mut to_server);
        for piece in bytes.chunks(chunk) {
            let step = server.on_bytes(piece)?;
            to_client.extend_from_slice(&step.send);
            if step.established.is_some() {
                server_done = step.established;
            }
        }
        let bytes = std::mem::take(&mut to_client);
        for piece in bytes.chunks(chunk) {
            let step = client.on_bytes(piece)?;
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
        _ => Err(TransportError::BadState),
    }
}

fn deliver(session: &mut Session, bytes: &[u8], chunk: usize) -> Vec<Envelope> {
    let mut got: Vec<Envelope> = Vec::new();
    for piece in bytes.chunks(chunk) {
        got.extend(session.on_bytes(piece).unwrap());
    }
    got
}

#[test]
fn normal_reconnect_and_messages_work_with_every_piece_size() {
    for chunk in [1usize, 3, 7, 64, 100_000] {
        let (client, server) =
            connect(chunk, None, None, Some(keys(1).device_id()), Some(keys(2).device_id())).unwrap();
        assert_eq!(client.remote.device_id, keys(1).device_id());
        assert_eq!(server.remote.device_id, keys(2).device_id());
        assert_eq!(client.sas, server.sas);

        let mut client_session = Session::new(client.channel);
        let mut server_session = Session::new(server.channel);
        let wire = client_session.send(&ping(1, 11)).unwrap();
        assert_eq!(deliver(&mut server_session, &wire, chunk), vec![ping(1, 11)]);
        let mut both = server_session.send(&ping(2, 22)).unwrap();
        both.extend_from_slice(&server_session.send(&ping(3, 33)).unwrap());
        assert_eq!(deliver(&mut client_session, &both, chunk), vec![ping(2, 22), ping(3, 33)]);
    }
}

#[test]
fn first_pairing_with_the_qr_secret_over_the_transport() {
    let psk = pairing_psk(b"0123456789abcdef-this-is-the-qr-secret").unwrap();
    let (client, server) = connect(5, Some(psk), Some(psk), Some(keys(1).device_id()), None).unwrap();
    assert_eq!(client.sas.len(), 6);
    assert_eq!(client.sas, server.sas);
    assert_eq!(server.remote.device_id, keys(2).device_id());
}

#[test]
fn a_wrong_qr_secret_ends_the_handshake() {
    let good = pairing_psk(b"0123456789abcdef-this-is-the-qr-secret").unwrap();
    let bad = pairing_psk(b"a-completely-different-secret-value").unwrap();
    let result = connect(64, Some(bad), Some(good), None, None);
    assert_eq!(result.err(), Some(TransportError::Crypto(CryptoError::HandshakeFailed)));
}

#[test]
fn a_device_with_another_identity_is_refused() {
    let result = connect(64, None, None, Some(keys(9).device_id()), None);
    assert_eq!(result.err(), Some(TransportError::Crypto(CryptoError::WrongPeer)));
}

#[test]
fn data_that_follows_the_last_handshake_frame_is_not_lost() {
    let client_noise = NoiseStatic::generate().unwrap();
    let server_noise = NoiseStatic::generate().unwrap();
    let mut client = Connector::new(Role::Initiator, &client_noise, &keys(2), None, None).unwrap();
    let mut server = Connector::new(Role::Responder, &server_noise, &keys(1), None, None).unwrap();
    let first = client.start().unwrap();
    let second = server.on_bytes(&first).unwrap().send;
    let step = client.on_bytes(&second).unwrap();
    let mut client_session = Session::new(step.established.unwrap().channel);
    // handshake message 3 and the first data frame arrive together
    let mut together = step.send.clone();
    together.extend_from_slice(&client_session.send(&ping(1, 77)).unwrap());
    let last = server.on_bytes(&together).unwrap();
    assert_eq!(last.leftover.len(), 1);
    let mut server_session = Session::new(last.established.unwrap().channel);
    assert_eq!(server_session.on_frames(last.leftover).unwrap(), vec![ping(1, 77)]);
}

#[test]
fn garbage_kills_the_connector() {
    let noise = NoiseStatic::generate().unwrap();
    let mut server = Connector::new(Role::Responder, &noise, &keys(1), None, None).unwrap();
    server.start().unwrap();
    let junk = encode_frame(&[0xabu8; 40]).unwrap();
    assert!(server.on_bytes(&junk).is_err());
    assert!(server.is_failed());
    assert_eq!(server.on_bytes(&junk).err(), Some(TransportError::Broken));

    let mut other = Connector::new(Role::Responder, &noise, &keys(1), None, None).unwrap();
    assert_eq!(other.on_bytes(&[0, 0]).err(), Some(TransportError::Frame(FrameError::Empty)));
}

#[test]
fn a_replayed_or_changed_packet_kills_the_session() {
    let (client, server) = connect(64, None, None, None, None).unwrap();
    let mut client_session = Session::new(client.channel);
    let mut server_session = Session::new(server.channel);
    let wire = client_session.send(&ping(1, 5)).unwrap();
    assert_eq!(server_session.on_bytes(&wire).unwrap(), vec![ping(1, 5)]);
    assert_eq!(
        server_session.on_bytes(&wire).err(),
        Some(TransportError::Crypto(CryptoError::Replay))
    );
    assert!(server_session.is_failed());
    assert_eq!(server_session.on_bytes(&wire).err(), Some(TransportError::Broken));

    let (client, server) = connect(64, None, None, None, None).unwrap();
    let mut client_session = Session::new(client.channel);
    let mut server_session = Session::new(server.channel);
    let mut wire = client_session.send(&ping(1, 5)).unwrap();
    let last = wire.len() - 1;
    wire[last] ^= 1;
    assert_eq!(
        server_session.on_bytes(&wire).err(),
        Some(TransportError::Crypto(CryptoError::Decrypt))
    );
}
