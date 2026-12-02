// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! A thin adapter that moves the bytes of the I/O-free core over a plain TCP socket (standard
//! library only, no new library). All security logic stays in `connect` and `session`.
//!
//! * Every wait has a time limit, so a silent or slow peer cannot hold a thread forever.
//! * The handshake as a whole must finish within a limit (default 10 seconds).
//! * A closed connection is `Closed`, an expired wait is `Timeout`; after any error the caller
//!   drops the link and the connector or session.
//! * TCP is used for the first LAN slice and as a fallback; video and audio will use a transport
//!   without head-of-line blocking later (D-43).

use crate::connect::{Connector, Established};
use crate::session::Session;
use crate::TransportError;
use rld_protocol::Envelope;
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::thread;
use std::time::{Duration, Instant};

pub const READ_CHUNK: usize = 16 * 1024;
pub const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, PartialEq)]
pub enum NetError {
    Io(io::ErrorKind),
    Closed,
    Timeout,
    Transport(TransportError),
}

impl From<io::Error> for NetError {
    fn from(e: io::Error) -> Self {
        NetError::Io(e.kind())
    }
}

impl From<TransportError> for NetError {
    fn from(e: TransportError) -> Self {
        NetError::Transport(e)
    }
}

pub struct TcpLink {
    stream: TcpStream,
}

impl TcpLink {
    pub fn connect(addr: SocketAddr, timeout: Duration) -> Result<TcpLink, NetError> {
        let stream = TcpStream::connect_timeout(&addr, timeout)?;
        TcpLink::from_stream(stream)
    }

    pub fn from_stream(stream: TcpStream) -> Result<TcpLink, NetError> {
        stream.set_nodelay(true)?;
        Ok(TcpLink { stream })
    }

    pub fn peer_addr(&self) -> Result<SocketAddr, NetError> {
        Ok(self.stream.peer_addr()?)
    }

    pub fn send_all(&mut self, bytes: &[u8]) -> Result<(), NetError> {
        if bytes.is_empty() {
            return Ok(());
        }
        self.stream.write_all(bytes)?;
        self.stream.flush()?;
        Ok(())
    }

    /// Waits up to `wait` for bytes. `Ok(None)`: nothing arrived in time. `Err(Closed)`: the peer
    /// closed the connection.
    pub fn recv(&mut self, wait: Duration) -> Result<Option<Vec<u8>>, NetError> {
        let wait = if wait.is_zero() { Duration::from_millis(1) } else { wait };
        self.stream.set_read_timeout(Some(wait))?;
        let mut buf = vec![0u8; READ_CHUNK];
        match self.stream.read(&mut buf) {
            Ok(0) => Err(NetError::Closed),
            Ok(n) => {
                buf.truncate(n);
                Ok(Some(buf))
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock || e.kind() == io::ErrorKind::TimedOut => Ok(None),
            Err(e) => Err(NetError::from(e)),
        }
    }
}

/// Accepts one connection, waiting at most `wait`.
pub fn accept_timeout(listener: &TcpListener, wait: Duration) -> Result<TcpLink, NetError> {
    listener.set_nonblocking(true)?;
    let started = Instant::now();
    loop {
        match listener.accept() {
            Ok((stream, _)) => {
                stream.set_nonblocking(false)?;
                return TcpLink::from_stream(stream);
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                if started.elapsed() >= wait {
                    return Err(NetError::Timeout);
                }
                thread::sleep(Duration::from_millis(10));
            }
            Err(e) => return Err(NetError::from(e)),
        }
    }
}

/// Runs the whole handshake on a connected link. The initiator sends first. Gives up after
/// `limit` in total. Returns the secure channel and the frames that came right after the handshake.
pub fn run_handshake(
    link: &mut TcpLink,
    connector: &mut Connector,
    limit: Duration,
) -> Result<(Established, Vec<Vec<u8>>), NetError> {
    let started = Instant::now();
    let first = connector.start()?;
    link.send_all(&first)?;
    loop {
        let left = limit.checked_sub(started.elapsed()).ok_or(NetError::Timeout)?;
        match link.recv(left)? {
            None => return Err(NetError::Timeout),
            Some(bytes) => {
                let step = connector.on_bytes(&bytes)?;
                link.send_all(&step.send)?;
                if let Some(established) = step.established {
                    return Ok((established, step.leftover));
                }
            }
        }
    }
}

pub fn send_message(
    link: &mut TcpLink,
    session: &mut Session,
    envelope: &Envelope,
) -> Result<(), NetError> {
    let bytes = session.send(envelope)?;
    link.send_all(&bytes)
}

/// Waits up to `wait` for data and returns the messages that are complete. An empty list means
/// nothing complete arrived yet (a piece of a frame may be waiting); call again.
pub fn recv_messages(
    link: &mut TcpLink,
    session: &mut Session,
    wait: Duration,
) -> Result<Vec<Envelope>, NetError> {
    match link.recv(wait)? {
        None => Ok(Vec::new()),
        Some(bytes) => Ok(session.on_bytes(&bytes)?),
    }
}
