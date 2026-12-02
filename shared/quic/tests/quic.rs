// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The transport core over real QUIC on this computer (loopback UDP). Server and client run
//! side by side in one task set (`join!`), so nothing has to be `Send`.

use rld_crypto::{CryptoError, IdentityKeys, NoiseStatic};
use rld_networking::connect::{Connector, Role};
use rld_networking::session::Session;
use rld_networking::TransportError;
use rld_protocol::{Envelope, Message, PROTOCOL_VERSION};
use rld_quic::{
    recv_messages, run_handshake, send_message, QuicEndpoint, QuicError, HANDSHAKE_TIMEOUT,
};
use std::net::SocketAddr;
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

fn loopback() -> SocketAddr {
    "127.0.0.1:0".parse().unwrap()
}

async fn echo_server(endpoint: &QuicEndpoint) -> Result<[u8; 16], QuicError> {
    let noise = NoiseStatic::generate().unwrap();
    let mut connector = Connector::new(Role::Responder, &noise, &keys(1), None, None)?;
    let mut link = endpoint.accept(WAIT).await?;
    let (established, leftover) = run_handshake(&mut link, &mut connector, HANDSHAKE_TIMEOUT).await?;
    let remote = established.remote.device_id;
    let mut session = Session::new(established.channel);
    let mut got = session.on_frames(leftover)?;
    while got.is_empty() {
        got = recv_messages(&mut link, &mut session, WAIT).await?;
    }
    let answer = ping(got[0].message_id + 1, 99);
    send_message(&mut link, &mut session, &answer).await?;
    // keep the connection open until the client has read the answer
    let _ = link.recv(Duration::from_millis(500)).await;
    Ok(remote)
}

async fn client(
    endpoint: &QuicEndpoint,
    addr: SocketAddr,
    expect_server: [u8; 16],
) -> Result<Vec<Envelope>, QuicError> {
    let noise = NoiseStatic::generate().unwrap();
    let mut connector =
        Connector::new(Role::Initiator, &noise, &keys(2), None, Some(expect_server))?;
    let mut link = endpoint.connect(addr, WAIT).await?;
    let (established, _leftover) = run_handshake(&mut link, &mut connector, HANDSHAKE_TIMEOUT).await?;
    let mut session = Session::new(established.channel);
    send_message(&mut link, &mut session, &ping(7, 1)).await?;
    let mut answer: Vec<Envelope> = Vec::new();
    while answer.is_empty() {
        answer = recv_messages(&mut link, &mut session, WAIT).await?;
    }
    Ok(answer)
}

#[tokio::test]
async fn handshake_and_a_message_work_over_quic() {
    let server_ep = QuicEndpoint::server(loopback()).unwrap();
    let addr = server_ep.local_addr().unwrap();
    let client_ep = QuicEndpoint::client().unwrap();
    let (server_result, client_result) =
        tokio::join!(echo_server(&server_ep), client(&client_ep, addr, keys(1).device_id()));
    assert_eq!(client_result.unwrap(), vec![ping(8, 99)]);
    assert_eq!(server_result.unwrap(), keys(2).device_id());
}

#[tokio::test]
async fn a_server_with_another_identity_is_refused_by_the_client() {
    let server_ep = QuicEndpoint::server(loopback()).unwrap();
    let addr = server_ep.local_addr().unwrap();
    let client_ep = QuicEndpoint::client().unwrap();
    let (_server_result, client_result) =
        tokio::join!(echo_server(&server_ep), client(&client_ep, addr, keys(9).device_id()));
    assert_eq!(
        client_result.err(),
        Some(QuicError::Transport(TransportError::Crypto(CryptoError::WrongPeer)))
    );
}

#[tokio::test]
async fn connecting_to_nobody_times_out() {
    let client_ep = QuicEndpoint::client().unwrap();
    let nobody: SocketAddr = "127.0.0.1:9".parse().unwrap();
    let result = client_ep.connect(nobody, Duration::from_millis(500)).await;
    assert!(matches!(result.err(), Some(QuicError::Timeout) | Some(QuicError::Connect(_))));
}

#[tokio::test]
async fn waiting_for_a_client_that_never_comes_times_out() {
    let server_ep = QuicEndpoint::server(loopback()).unwrap();
    let result = server_ep.accept(Duration::from_millis(300)).await;
    assert_eq!(result.err(), Some(QuicError::Timeout));
}
