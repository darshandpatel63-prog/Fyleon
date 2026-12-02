// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Transport core with **no I/O** (sans-IO): it only turns bytes into bytes.
//!
//! * [`framing`]: length-prefixed frames on a byte stream (2-byte length, 1 to 65535 bytes).
//! * [`connect`]: the Noise handshake over frames, for first pairing (QR secret) and for normal
//!   reconnects (identity pinning). The result is a `SecureChannel`.
//! * [`session`]: sealed and framed protocol messages in both directions.
//!
//! * [`tcp`]: the one module that touches a socket: a thin adapter over plain TCP (standard library
//!   only). Everything above it stays free of I/O.
//!
//! The network adapter (QUIC library, TCP, Bluetooth LE, a test pipe) only has to do two things:
//! give every received byte to `on_bytes` and write every returned byte to the peer. That keeps
//! all security-relevant logic here, tested in CI without any network. Decision D-43 (docs/v3/28)
//! puts a QUIC library underneath later; this crate does not change when that happens.
//!
//! A stream adapter may deliver bytes in pieces of any size; the readers rebuild the frames.
//! After any error the connection is dead (`Broken`) and must be closed by the adapter.

pub mod connect;
pub mod framing;
pub mod session;
pub mod tcp;

use rld_crypto::CryptoError;
use rld_protocol::{DecodeError, EncodeError};

use crate::framing::FrameError;

#[derive(Debug, PartialEq)]
pub enum TransportError {
    Frame(FrameError),
    Crypto(CryptoError),
    Decode(DecodeError),
    Encode(EncodeError),
    BadState,
    Broken,
}

impl From<FrameError> for TransportError {
    fn from(e: FrameError) -> Self {
        TransportError::Frame(e)
    }
}

impl From<CryptoError> for TransportError {
    fn from(e: CryptoError) -> Self {
        TransportError::Crypto(e)
    }
}

impl From<DecodeError> for TransportError {
    fn from(e: DecodeError) -> Self {
        TransportError::Decode(e)
    }
}

impl From<EncodeError> for TransportError {
    fn from(e: EncodeError) -> Self {
        TransportError::Encode(e)
    }
}
