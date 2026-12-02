// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Connecting again after pairing: no QR, no prompt (G1), and only for devices that are still
//! paired (G2).
//!
//! Client: `begin_connect(peer)` gives a `Connector` that must end with exactly that peer's
//! identity. Server: `begin_accept()` gives a `Connector` for whoever comes, and after the
//! handshake `authorize_remote` decides: the device must be in the list, still hold its keys, show
//! the same key as at pairing, and be Connected or Away. Paused, Disconnected, Blocked and
//! NeedsReview pairs are refused. A connection that is accepted moves an Away pair back to
//! Connected through the tested state machine.
//!
//! Known limit (R-48): with the XX handshake a stranger who reaches the port learns the host's
//! public identity key; it cannot go further. A keyed first message is planned.

use crate::ceremony::Device;
use crate::platform::Platform;
use crate::CoreError;
use rld_crypto::{NoiseStatic, RemoteIdentity};
use rld_identity::pairing::{Event, PairState};
use rld_identity::DeviceId;
use rld_networking::connect::{Connector, Role};

impl<P: Platform> Device<P> {
    /// Client side: a connector for a paired device. Refuses unless the pair is in the list, still
    /// has its keys, and is Connected or Away.
    pub fn begin_connect(&mut self, peer: &DeviceId) -> Result<Connector, CoreError> {
        match self.pair_state(peer) {
            None => return Err(CoreError::UnknownPair),
            Some(PairState::Connected) | Some(PairState::Away) => {}
            Some(other) => return Err(CoreError::NotAllowed(other)),
        }
        if self.load_pair(peer).is_none() {
            return Err(CoreError::UnknownPair);
        }
        let noise = NoiseStatic::generate()?;
        Ok(Connector::new(Role::Initiator, &noise, &self.identity, None, Some(*peer))?)
    }

    /// Server side: a connector for any device that comes. Call `authorize_remote` when it is done.
    pub fn begin_accept(&mut self) -> Result<Connector, CoreError> {
        let noise = NoiseStatic::generate()?;
        Ok(Connector::new(Role::Responder, &noise, &self.identity, None, None)?)
    }

    /// After a handshake (either side): may this device connect? Returns the new state.
    pub fn authorize_remote(&mut self, remote: &RemoteIdentity) -> Result<PairState, CoreError> {
        let peer = remote.device_id;
        match self.pair_state(&peer) {
            None => return Err(CoreError::UnknownPair),
            Some(PairState::Connected) | Some(PairState::Away) => {}
            Some(other) => return Err(CoreError::NotAllowed(other)),
        }
        let record = self.load_pair(&peer).ok_or(CoreError::UnknownPair)?;
        if record.peer_public != remote.ed_public {
            return Err(CoreError::KeyMismatch);
        }
        // Both events on the same pair: the first tells the machine that the link is up, the second
        // is the user-level "connect", which brings an Away pair back even when auto-reconnect is off.
        self.apply_pair_events(&peer, &[Event::LinkRestored, Event::UserReconnect])
    }
}
