// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! QUIC as the pipe under the I/O-free transport core (decision D-43, docs/v3/28).
//!
//! QUIC gives reliable streams, loss recovery, congestion control and datagrams for video later.
//! **It does not authenticate anybody.** The outer TLS certificate is made in memory on the
//! server and the client accepts any certificate ON PURPOSE: every byte that matters is sealed
//! again by the Noise channel of `rld-networking` (QR secret, identity pinning, replay checks),
//! which only the two paired devices can open. A man in the middle at the QUIC level can stop
//! the connection but cannot read or change anything. Do not use this crate without the
//! `Connector` and `Session` on top.
//!
//! The first bidirectional stream carries the handshake and the protocol messages; the initiator
//! writes first (QUIC shows a stream to the other side only after its first data).
//!
//! Limits of this first version: IPv4 only for the client socket, one stream per connection, no
//! datagrams yet, no connection migration test yet.

use quinn::{Endpoint, RecvStream, SendStream};
use rld_networking::connect::{Connector, Established};
use rld_networking::session::Session;
use rld_networking::TransportError;
use rld_protocol::Envelope;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::{Duration, Instant};

const ALPN: &[u8] = b"rld/1";
const SERVER_NAME: &str = "rld.invalid";
pub const READ_CHUNK: usize = 16 * 1024;
pub const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, PartialEq)]
pub enum QuicError {
    Setup(String),
    Connect(String),
    Stream(String),
    Closed,
    Timeout,
    Transport(TransportError),
}

impl From<TransportError> for QuicError {
    fn from(e: TransportError) -> Self {
        QuicError::Transport(e)
    }
}

/// Accepts every certificate. Safe here only because the Noise channel inside authenticates.
#[derive(Debug)]
struct AcceptAnyCert(Arc<rustls::crypto::CryptoProvider>);

impl ServerCertVerifier for AcceptAnyCert {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &self.0.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.0.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.0.signature_verification_algorithms.supported_schemes()
    }
}

fn setup<E: std::fmt::Display>(e: E) -> QuicError {
    QuicError::Setup(e.to_string())
}

fn server_config() -> Result<quinn::ServerConfig, QuicError> {
    let certified = rcgen::generate_simple_self_signed(vec![SERVER_NAME.to_string()]).map_err(setup)?;
    let cert = certified.cert.der().clone();
    let key = PrivatePkcs8KeyDer::from(certified.signing_key.serialize_der());
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let mut tls = rustls::ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(setup)?
        .with_no_client_auth()
        .with_single_cert(vec![cert], PrivateKeyDer::Pkcs8(key))
        .map_err(setup)?;
    tls.alpn_protocols = vec![ALPN.to_vec()];
    let quic = quinn::crypto::rustls::QuicServerConfig::try_from(tls).map_err(setup)?;
    Ok(quinn::ServerConfig::with_crypto(Arc::new(quic)))
}

fn client_config() -> Result<quinn::ClientConfig, QuicError> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let mut tls = rustls::ClientConfig::builder_with_provider(provider.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(setup)?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(AcceptAnyCert(provider)))
        .with_no_client_auth();
    tls.alpn_protocols = vec![ALPN.to_vec()];
    let quic = quinn::crypto::rustls::QuicClientConfig::try_from(tls).map_err(setup)?;
    Ok(quinn::ClientConfig::new(Arc::new(quic)))
}

pub struct QuicEndpoint {
    endpoint: Endpoint,
}

impl QuicEndpoint {
    /// Listens on `bind` (port 0 = any free port). Must be called inside a tokio runtime.
    pub fn server(bind: SocketAddr) -> Result<QuicEndpoint, QuicError> {
        let endpoint = Endpoint::server(server_config()?, bind).map_err(setup)?;
        Ok(QuicEndpoint { endpoint })
    }

    /// An endpoint that only connects out. Must be called inside a tokio runtime.
    pub fn client() -> Result<QuicEndpoint, QuicError> {
        let mut endpoint = Endpoint::client(SocketAddr::from(([0, 0, 0, 0], 0))).map_err(setup)?;
        endpoint.set_default_client_config(client_config()?);
        Ok(QuicEndpoint { endpoint })
    }

    pub fn local_addr(&self) -> Result<SocketAddr, QuicError> {
        self.endpoint.local_addr().map_err(setup)
    }

    /// Waits for one client (and for its first data), at most `wait`.
    pub async fn accept(&self, wait: Duration) -> Result<QuicLink, QuicError> {
        let work = async {
            let incoming = self.endpoint.accept().await.ok_or(QuicError::Closed)?;
            let conn = incoming.await.map_err(|e| QuicError::Connect(e.to_string()))?;
            let (send, recv) =
                conn.accept_bi().await.map_err(|e| QuicError::Stream(e.to_string()))?;
            Ok::<QuicLink, QuicError>(QuicLink { _conn: conn, send, recv })
        };
        match tokio::time::timeout(wait, work).await {
            Ok(result) => result,
            Err(_) => Err(QuicError::Timeout),
        }
    }

    pub async fn connect(&self, addr: SocketAddr, wait: Duration) -> Result<QuicLink, QuicError> {
        let work = async {
            let connecting = self
                .endpoint
                .connect(addr, SERVER_NAME)
                .map_err(|e| QuicError::Connect(e.to_string()))?;
            let conn = connecting.await.map_err(|e| QuicError::Connect(e.to_string()))?;
            let (send, recv) =
                conn.open_bi().await.map_err(|e| QuicError::Stream(e.to_string()))?;
            Ok::<QuicLink, QuicError>(QuicLink { _conn: conn, send, recv })
        };
        match tokio::time::timeout(wait, work).await {
            Ok(result) => result,
            Err(_) => Err(QuicError::Timeout),
        }
    }
}

pub struct QuicLink {
    _conn: quinn::Connection,
    send: SendStream,
    recv: RecvStream,
}

impl QuicLink {
    pub async fn send_all(&mut self, bytes: &[u8]) -> Result<(), QuicError> {
        if bytes.is_empty() {
            return Ok(());
        }
        self.send.write_all(bytes).await.map_err(|e| QuicError::Stream(e.to_string()))
    }

    /// Waits up to `wait` for bytes. `Ok(None)`: nothing arrived in time. `Err(Closed)`: the peer
    /// finished its stream.
    pub async fn recv(&mut self, wait: Duration) -> Result<Option<Vec<u8>>, QuicError> {
        let mut buf = vec![0u8; READ_CHUNK];
        match tokio::time::timeout(wait, self.recv.read(&mut buf)).await {
            Err(_) => Ok(None),
            Ok(Ok(Some(n))) => {
                buf.truncate(n);
                Ok(Some(buf))
            }
            Ok(Ok(None)) => Err(QuicError::Closed),
            Ok(Err(e)) => Err(QuicError::Stream(e.to_string())),
        }
    }
}

/// The whole handshake on a connected link; the initiator sends first. Gives up after `limit`.
pub async fn run_handshake(
    link: &mut QuicLink,
    connector: &mut Connector,
    limit: Duration,
) -> Result<(Established, Vec<Vec<u8>>), QuicError> {
    let started = Instant::now();
    let first = connector.start()?;
    link.send_all(&first).await?;
    loop {
        let left = limit.checked_sub(started.elapsed()).ok_or(QuicError::Timeout)?;
        match link.recv(left).await? {
            None => return Err(QuicError::Timeout),
            Some(bytes) => {
                let step = connector.on_bytes(&bytes)?;
                link.send_all(&step.send).await?;
                if let Some(established) = step.established {
                    return Ok((established, step.leftover));
                }
            }
        }
    }
}

pub async fn send_message(
    link: &mut QuicLink,
    session: &mut Session,
    envelope: &Envelope,
) -> Result<(), QuicError> {
    let bytes = session.send(envelope)?;
    link.send_all(&bytes).await
}

/// Waits up to `wait` for data and returns the messages that are complete (possibly none).
pub async fn recv_messages(
    link: &mut QuicLink,
    session: &mut Session,
    wait: Duration,
) -> Result<Vec<Envelope>, QuicError> {
    match link.recv(wait).await? {
        None => Ok(Vec::new()),
        Some(bytes) => Ok(session.on_bytes(&bytes)?),
    }
}
