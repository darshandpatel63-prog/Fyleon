// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The handshake over bytes (Noise XX, 3 messages), without any I/O.
//!
//! * First pairing: pass `psk = Some(pairing_psk(qr_secret))` on both sides.
//! * Normal reconnect: `psk = None` and `expected_peer = Some(id of the paired device)`; a device
//!   with another identity is refused (`WrongPeer`).
//!
//! Usage: the initiator sends the bytes of `start()`; then both sides feed every received byte to
//! `on_bytes` and write the returned `send` bytes to the peer, until `established` appears. Frames
//! that arrive in the same call after the last handshake frame are returned in `leftover` and
//! belong to the `Session`.

use crate::framing::{encode_frame, FrameReader};
use crate::TransportError;
use rld_crypto::{Handshake, IdentityKeys, NoiseStatic, RemoteIdentity, SecureChannel};
use rld_identity::DeviceId;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    Initiator,
    Responder,
}

pub struct Established {
    pub channel: SecureChannel,
    pub remote: RemoteIdentity,
    /// The six digits both screens show during first pairing.
    pub sas: String,
}

pub struct Step {
    pub send: Vec<u8>,
    pub established: Option<Established>,
    pub leftover: Vec<Vec<u8>>,
}

pub struct Connector {
    hs: Option<Handshake>,
    role: Role,
    reader: FrameReader,
    expected_peer: Option<DeviceId>,
    failed: bool,
    started: bool,
}

impl Connector {
    pub fn new(
        role: Role,
        noise: &NoiseStatic,
        identity: &IdentityKeys,
        psk: Option<&[u8; 32]>,
        expected_peer: Option<DeviceId>,
    ) -> Result<Connector, TransportError> {
        let hs = match (role, psk) {
            (Role::Initiator, None) => Handshake::initiator(noise, identity)?,
            (Role::Initiator, Some(key)) => Handshake::initiator_paired(noise, identity, key)?,
            (Role::Responder, None) => Handshake::responder(noise, identity)?,
            (Role::Responder, Some(key)) => Handshake::responder_paired(noise, identity, key)?,
        };
        Ok(Connector {
            hs: Some(hs),
            role,
            reader: FrameReader::new(),
            expected_peer,
            failed: false,
            started: false,
        })
    }

    pub fn is_failed(&self) -> bool {
        self.failed
    }

    /// Bytes to send first (the initiator's first message; nothing for the responder).
    pub fn start(&mut self) -> Result<Vec<u8>, TransportError> {
        if self.failed || self.started {
            return Err(TransportError::BadState);
        }
        self.started = true;
        let result = self.first_message();
        if result.is_err() {
            self.failed = true;
        }
        result
    }

    fn first_message(&mut self) -> Result<Vec<u8>, TransportError> {
        if self.role == Role::Responder {
            return Ok(Vec::new());
        }
        let hs = self.hs.as_mut().ok_or(TransportError::BadState)?;
        let first = hs.write()?;
        Ok(encode_frame(&first)?)
    }

    /// Feed received bytes. After an error the connector is dead and the connection must close.
    pub fn on_bytes(&mut self, data: &[u8]) -> Result<Step, TransportError> {
        if self.failed {
            return Err(TransportError::Broken);
        }
        let result = self.process(data);
        if result.is_err() {
            self.failed = true;
        }
        result
    }

    fn process(&mut self, data: &[u8]) -> Result<Step, TransportError> {
        let frames = self.reader.push(data)?;
        let mut send: Vec<u8> = Vec::new();
        let mut established: Option<Established> = None;
        let mut leftover: Vec<Vec<u8>> = Vec::new();
        for frame in frames {
            if established.is_some() {
                leftover.push(frame);
                continue;
            }
            let mut hs = self.hs.take().ok_or(TransportError::BadState)?;
            hs.read(&frame)?;
            if !hs.is_finished() {
                let out = hs.write()?;
                send.extend_from_slice(&encode_frame(&out)?);
            }
            if hs.is_finished() {
                let sas = hs.sas().unwrap_or_default();
                let (channel, remote) = hs.finish(self.expected_peer.as_ref())?;
                established = Some(Established { channel, remote, sas });
            } else {
                self.hs = Some(hs);
            }
        }
        Ok(Step { send, established, leftover })
    }
}
