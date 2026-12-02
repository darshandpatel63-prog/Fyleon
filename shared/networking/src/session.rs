// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Protocol messages over the secure channel, framed for a byte stream.
//!
//! `send` returns the bytes to write to the peer. `on_bytes` takes received bytes (any piece size)
//! and returns the messages that are now complete. Any error (a damaged, forged or replayed
//! packet, an unreadable message) kills the session: later calls return `Broken`.

use crate::framing::{encode_frame, FrameReader};
use crate::TransportError;
use rld_crypto::SecureChannel;
use rld_protocol::{decode, encode, Envelope};

pub struct Session {
    channel: SecureChannel,
    reader: FrameReader,
    failed: bool,
}

impl Session {
    pub fn new(channel: SecureChannel) -> Session {
        Session { channel, reader: FrameReader::new(), failed: false }
    }

    pub fn is_failed(&self) -> bool {
        self.failed
    }

    pub fn send(&mut self, envelope: &Envelope) -> Result<Vec<u8>, TransportError> {
        if self.failed {
            return Err(TransportError::Broken);
        }
        let plain = encode(envelope)?;
        let sealed = self.channel.seal(&plain)?;
        Ok(encode_frame(&sealed)?)
    }

    pub fn on_bytes(&mut self, data: &[u8]) -> Result<Vec<Envelope>, TransportError> {
        if self.failed {
            return Err(TransportError::Broken);
        }
        let frames = match self.reader.push(data) {
            Ok(f) => f,
            Err(e) => {
                self.failed = true;
                return Err(e.into());
            }
        };
        self.open_frames(frames)
    }

    /// For the frames that came right after the handshake (`Step::leftover`).
    pub fn on_frames(&mut self, frames: Vec<Vec<u8>>) -> Result<Vec<Envelope>, TransportError> {
        if self.failed {
            return Err(TransportError::Broken);
        }
        self.open_frames(frames)
    }

    fn open_frames(&mut self, frames: Vec<Vec<u8>>) -> Result<Vec<Envelope>, TransportError> {
        let mut out: Vec<Envelope> = Vec::new();
        for frame in frames {
            let plain = match self.channel.open(&frame) {
                Ok(p) => p,
                Err(e) => {
                    self.failed = true;
                    return Err(e.into());
                }
            };
            let envelope = match decode(&plain) {
                Ok(env) => env,
                Err(e) => {
                    self.failed = true;
                    return Err(e.into());
                }
            };
            out.push(envelope);
        }
        Ok(out)
    }
}
