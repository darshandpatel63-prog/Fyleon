// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The pair secret (docs/v2/05 step 5, decision D-41).
//!
//! After the handshake the scanning device creates 32 random bytes with the **platform's secure
//! random generator** (this crate never makes randomness), sends them once inside the encrypted
//! channel, and both devices keep them in secure storage. Nothing else is derived from the QR
//! secret or the handshake hash, because an observer of the QR or of the transcript may know
//! those. The secret is used for private discovery (`discovery_key`) and is deleted when the
//! pair gets `KeyAction::InvalidateKeys` (Disconnect, Block, "Rotate everything").
//!
//! The host accepts exactly ONE pair-secret message per pairing. A second one (rotation by a peer)
//! is refused; rotation is a separate, user-approved step.

use crate::{CryptoError, SecureChannel};
use rld_protocol::{decode, encode, Envelope, Message, SecretBytes, PROTOCOL_VERSION};

const PAIRING_SESSION_ID: u64 = 0;

#[derive(Clone, PartialEq, Eq)]
pub struct PairSecret([u8; 32]);

impl std::fmt::Debug for PairSecret {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("PairSecret(<redacted>)")
    }
}

impl PairSecret {
    /// `random` must come from the platform's secure random generator. All zero is refused.
    pub fn from_random(random: [u8; 32]) -> Result<PairSecret, CryptoError> {
        if random.iter().all(|b| *b == 0) {
            return Err(CryptoError::BadKey);
        }
        Ok(PairSecret(random))
    }

    /// Loads a secret from secure storage.
    pub fn from_stored(bytes: &[u8]) -> Result<PairSecret, CryptoError> {
        if bytes.len() != 32 {
            return Err(CryptoError::BadKey);
        }
        let mut a = [0u8; 32];
        a.copy_from_slice(bytes);
        PairSecret::from_random(a)
    }

    /// For writing to secure storage only. Never log or print this.
    pub fn as_bytes(&self) -> &[u8; 32] {
        &self.0
    }

    pub fn discovery_key(&self) -> Result<[u8; 32], CryptoError> {
        crate::discovery_key(&self.0)
    }
}

/// Scanner side: the packet to send right after the handshake.
pub fn seal_pair_secret(
    channel: &mut SecureChannel,
    secret: &PairSecret,
) -> Result<Vec<u8>, CryptoError> {
    let env = Envelope {
        version: PROTOCOL_VERSION,
        session_id: PAIRING_SESSION_ID,
        message_id: 1,
        counter: 0,
        message: Message::PairSecret { secret: SecretBytes(secret.0) },
    };
    let bytes = encode(&env).map_err(|_| CryptoError::TooLarge)?;
    channel.seal(&bytes)
}

/// Host side: takes the first valid pair-secret packet and refuses everything after it.
pub struct SecretReceiver {
    received: bool,
}

impl SecretReceiver {
    pub fn new() -> Self {
        SecretReceiver { received: false }
    }

    pub fn open(
        &mut self,
        channel: &mut SecureChannel,
        packet: &[u8],
    ) -> Result<PairSecret, CryptoError> {
        if self.received {
            return Err(CryptoError::BadState);
        }
        let plain = channel.open(packet)?;
        let env = decode(&plain).map_err(|_| CryptoError::Decrypt)?;
        match env.message {
            Message::PairSecret { secret } => {
                let accepted = PairSecret::from_random(secret.0)?;
                self.received = true;
                Ok(accepted)
            }
            _ => Err(CryptoError::BadState),
        }
    }
}

impl Default for SecretReceiver {
    fn default() -> Self {
        SecretReceiver::new()
    }
}
