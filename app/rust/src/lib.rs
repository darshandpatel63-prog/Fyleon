// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! The only Rust surface the Flutter app will see (decision D-44, docs/v3/29).
//!
//! Rules for everything in this crate:
//! * Secrets (identity seeds, pair secrets, channel keys, the QR secret once it is in use) stay in
//!   Rust. The app gets only what a screen needs: safety numbers, six-digit codes, names, states.
//! * Every function checks its inputs and returns an error value; none of them panics on bad input.
//! * No unsafe code here. The generated glue of the binding tool is the only unsafe code and is
//!   produced by a pinned tool version.
//! * Keys are kept by the platform's secure storage; randomness comes from the platform.
//!
//! Built so far: version, the read-only view of a scanned invite, and the whole QR pairing
//! ceremony (`ceremony`: invite, scan, handshake, six-digit check, pair secret, stored pair).

pub mod ceremony;
pub mod connect;
pub mod engine;
pub mod invite_view;
pub mod platform;
pub mod roster;

pub use rld_identity::pairing::{Event, PairState};

use rld_crypto::CryptoError;
use rld_identity::invite::{IssueError, RedeemError};
use rld_identity::pairing::TransitionError;
use rld_identity::profile::NicknameError;
use rld_identity::qr::QrError;
use rld_networking::TransportError;

pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[derive(Debug, PartialEq)]
pub enum CoreError {
    /// The platform gave no usable random bytes (all zero).
    NoRandom,
    /// A stored secret has the wrong size; the core refuses to invent a new identity silently.
    StoreCorrupt,
    NoActiveInvite,
    /// Too many failed pairing attempts; try again after the lockout.
    LockedOut,
    /// The other device is blocked; unblock it first.
    Blocked,
    UnknownPair,
    /// The pair exists but is not in a state that allows a connection (paused, disconnected,
    /// blocked, needs review).
    NotAllowed(PairState),
    /// The device has a known id but another key than the one stored at pairing.
    KeyMismatch,
    BadState,
    Nickname(NicknameError),
    Transition(TransitionError),
    Invite(QrError),
    Issue(IssueError),
    Redeem(RedeemError),
    Transport(TransportError),
    Crypto(CryptoError),
}

impl From<QrError> for CoreError {
    fn from(e: QrError) -> Self {
        CoreError::Invite(e)
    }
}

impl From<IssueError> for CoreError {
    fn from(e: IssueError) -> Self {
        CoreError::Issue(e)
    }
}

impl From<RedeemError> for CoreError {
    fn from(e: RedeemError) -> Self {
        CoreError::Redeem(e)
    }
}

impl From<TransportError> for CoreError {
    fn from(e: TransportError) -> Self {
        CoreError::Transport(e)
    }
}

impl From<CryptoError> for CoreError {
    fn from(e: CryptoError) -> Self {
        CoreError::Crypto(e)
    }
}

impl From<NicknameError> for CoreError {
    fn from(e: NicknameError) -> Self {
        CoreError::Nickname(e)
    }
}

impl From<TransitionError> for CoreError {
    fn from(e: TransitionError) -> Self {
        CoreError::Transition(e)
    }
}
