// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The QR pairing ceremony (docs/v2/05), step by step, on top of the tested building blocks.
//!
//! Host (shows the QR):    `create_invite` -> `begin_host_pairing` -> feed bytes -> show the six
//!                         digits -> `confirm` -> receive the pair secret -> pair stored.
//! Scanner (scans the QR): `begin_scan_pairing(text)` -> feed bytes -> show the six digits ->
//!                         `confirm` (sends the pair secret) -> pair stored. `reject` if the digits differ.
//!
//! Rules kept here: the invite is used up only when the host finishes (after the host's own user
//! confirmed and the secret arrived); an expired or used invite ends the pairing without storing
//! anything; the scanner pins the inviter's identity from the QR; every error kills that pairing
//! object; no secret is ever printed by `Debug`.

use crate::platform::Platform;
use crate::CoreError;
use rld_crypto::{device_id_from_public_key, pairing_psk, IdentityKeys, NoiseStatic, PairSecret, Sha256Hasher};
use rld_identity::invite::{AttemptLimiter, InviteStore, MAX_INVITE_TTL_SECS};
use rld_identity::qr::{InvitePayload, QrError};
use rld_identity::DeviceId;
use rld_networking::connect::{Connector, Role, Step};
use rld_networking::session::Session;
use rld_protocol::{Envelope, Message, SecretBytes, PROTOCOL_VERSION};

const SEED_KEY: &str = "identity_seed";
/// Failed pairing attempts allowed before the invite is destroyed and pairing is locked.
const MAX_FAILED_PAIRINGS: u32 = 3;
const PAIRING_LOCKOUT_SECS: u64 = 60;

pub(crate) fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

pub(crate) fn pair_key(peer: &DeviceId) -> String {
    format!("pair:{}", hex(peer))
}

/// What the host shows as a QR code. The text contains the one-time secret.
pub struct Offer {
    pub text: String,
    pub expires_at: u64,
}

impl std::fmt::Debug for Offer {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Offer")
            .field("text", &format!("<redacted, {} characters>", self.text.len()))
            .field("expires_at", &self.expires_at)
            .finish()
    }
}

/// The result of a finished pairing, also stored by the platform.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairRecord {
    pub peer: DeviceId,
    pub peer_public: [u8; 32],
    pub pair_secret: PairSecret,
}

struct ActiveInvite {
    secret: Vec<u8>,
    expires_at: u64,
}

pub struct Device<P: Platform> {
    pub(crate) platform: P,
    pub(crate) identity: IdentityKeys,
    invites: InviteStore<Sha256Hasher>,
    active: Option<ActiveInvite>,
    limiter: AttemptLimiter,
}

impl<P: Platform> Device<P> {
    /// Loads the identity from secure storage, or creates it once from platform randomness.
    pub fn new(mut platform: P) -> Result<Device<P>, CoreError> {
        let mut seed = [0u8; 32];
        match platform.store_get(SEED_KEY) {
            Some(bytes) => {
                if bytes.len() != 32 {
                    return Err(CoreError::StoreCorrupt);
                }
                seed.copy_from_slice(&bytes);
            }
            None => {
                platform.random(&mut seed);
                if seed.iter().all(|b| *b == 0) {
                    return Err(CoreError::NoRandom);
                }
                platform.store_put(SEED_KEY, &seed);
            }
        }
        Ok(Device {
            platform,
            identity: IdentityKeys::from_seed(&seed),
            invites: InviteStore::new(Sha256Hasher),
            active: None,
            limiter: AttemptLimiter::new(MAX_FAILED_PAIRINGS, PAIRING_LOCKOUT_SECS),
        })
    }

    pub fn device_id(&self) -> DeviceId {
        self.identity.device_id()
    }

    pub fn platform(&self) -> &P {
        &self.platform
    }

    pub fn platform_mut(&mut self) -> &mut P {
        &mut self.platform
    }

    /// A failed pairing attempt (bad handshake, damaged data, digits that differ). After three the
    /// invite is destroyed and pairing is locked for a minute.
    fn record_failed_attempt(&mut self) {
        let now = self.platform.now();
        self.limiter.record_failure(now);
        if !self.limiter.allow(now) {
            self.active = None;
        }
    }

    /// Makes a new one-time invite (valid 5 minutes). A new invite replaces the old one.
    pub fn create_invite(&mut self, hints: Vec<String>) -> Result<Offer, CoreError> {
        let now = self.platform.now();
        if !self.limiter.allow(now) {
            return Err(CoreError::LockedOut);
        }
        let mut secret = [0u8; 32];
        self.platform.random(&mut secret);
        if secret.iter().all(|b| *b == 0) {
            return Err(CoreError::NoRandom);
        }
        self.invites.issue(&secret, now, MAX_INVITE_TTL_SECS)?;
        let expires_at = now + MAX_INVITE_TTL_SECS;
        let payload = InvitePayload {
            inviter: self.identity.device_id(),
            secret: secret.to_vec(),
            expires_at,
            scope: 0,
            hints,
        };
        let text = payload.encode()?;
        self.active = Some(ActiveInvite { secret: secret.to_vec(), expires_at });
        Ok(Offer { text, expires_at })
    }

    pub fn cancel_invite(&mut self) {
        self.active = None;
    }

    pub fn load_pair(&self, peer: &DeviceId) -> Option<PairRecord> {
        let value = self.platform.store_get(&pair_key(peer))?;
        if value.len() != 64 {
            return None;
        }
        let mut peer_public = [0u8; 32];
        peer_public.copy_from_slice(&value[..32]);
        if device_id_from_public_key(&peer_public) != *peer {
            return None;
        }
        let pair_secret = PairSecret::from_stored(&value[32..]).ok()?;
        Some(PairRecord { peer: *peer, peer_public, pair_secret })
    }

    fn save_pair(&mut self, record: &PairRecord) {
        let mut value: Vec<u8> = Vec::with_capacity(64);
        value.extend_from_slice(&record.peer_public);
        value.extend_from_slice(record.pair_secret.as_bytes());
        self.platform.store_put(&pair_key(&record.peer), &value);
        self.register_pair(&record.peer);
    }

    /// Host: starts the handshake side for the active invite.
    pub fn begin_host_pairing(&mut self) -> Result<HostPairing, CoreError> {
        let now = self.platform.now();
        if !self.limiter.allow(now) {
            return Err(CoreError::LockedOut);
        }
        let (secret, expires_at) = {
            let active = self.active.as_ref().ok_or(CoreError::NoActiveInvite)?;
            (active.secret.clone(), active.expires_at)
        };
        if now > expires_at {
            return Err(CoreError::Invite(QrError::Expired));
        }
        let psk = pairing_psk(&secret)?;
        let noise = NoiseStatic::generate()?;
        let mut connector = Connector::new(Role::Responder, &noise, &self.identity, Some(&psk), None)?;
        connector.start()?;
        Ok(HostPairing {
            connector,
            session: None,
            sas: None,
            invite_secret: secret,
            remote: None,
            confirmed: false,
            pending_secret: None,
            state: HostState::Connecting,
        })
    }

    /// Scanner: reads the scanned text and returns the first bytes to send to the host.
    pub fn begin_scan_pairing(&mut self, text: &str) -> Result<(ScannerPairing, Vec<u8>), CoreError> {
        let now = self.platform.now();
        let payload = InvitePayload::decode(text.trim())?;
        payload.check_time(now)?;
        if self.is_blocked(&payload.inviter) {
            return Err(CoreError::Blocked);
        }
        let psk = pairing_psk(&payload.secret)?;
        let noise = NoiseStatic::generate()?;
        let mut connector =
            Connector::new(Role::Initiator, &noise, &self.identity, Some(&psk), Some(payload.inviter))?;
        let first = connector.start()?;
        let scanner = ScannerPairing {
            connector,
            session: None,
            sas: None,
            inviter: payload.inviter,
            remote_public: None,
            state: ScanState::Connecting,
        };
        Ok((scanner, first))
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ScanState {
    Connecting,
    AwaitingConfirm,
    Done,
    Failed,
}

pub struct ScanStep {
    pub send: Vec<u8>,
    /// The six digits, once the secure channel exists. Both screens must show the same digits.
    pub sas: Option<String>,
}

pub struct ScannerPairing {
    connector: Connector,
    session: Option<Session>,
    sas: Option<String>,
    inviter: DeviceId,
    remote_public: Option<[u8; 32]>,
    state: ScanState,
}

impl ScannerPairing {
    pub fn sas(&self) -> Option<&str> {
        self.sas.as_deref()
    }

    pub fn on_bytes(&mut self, data: &[u8]) -> Result<ScanStep, CoreError> {
        if self.state != ScanState::Connecting {
            return Err(CoreError::BadState);
        }
        let result = self.process(data);
        if result.is_err() {
            self.state = ScanState::Failed;
        }
        result
    }

    fn process(&mut self, data: &[u8]) -> Result<ScanStep, CoreError> {
        let Step { send, established, leftover } = self.connector.on_bytes(data)?;
        if let Some(est) = established {
            if !leftover.is_empty() {
                return Err(CoreError::BadState);
            }
            self.sas = Some(est.sas.clone());
            self.remote_public = Some(est.remote.ed_public);
            self.session = Some(Session::new(est.channel));
            self.state = ScanState::AwaitingConfirm;
        }
        Ok(ScanStep { send, sas: self.sas.clone() })
    }

    /// The user saw the same six digits on both screens. Returns the bytes to send (the pair
    /// secret, inside the encrypted channel) and the stored pair.
    pub fn confirm<P: Platform>(
        &mut self,
        device: &mut Device<P>,
    ) -> Result<(Vec<u8>, PairRecord), CoreError> {
        if self.state != ScanState::AwaitingConfirm {
            return Err(CoreError::BadState);
        }
        let mut random = [0u8; 32];
        device.platform.random(&mut random);
        let secret = PairSecret::from_random(random)?;
        let peer_public = self.remote_public.ok_or(CoreError::BadState)?;
        let envelope = Envelope {
            version: PROTOCOL_VERSION,
            session_id: 0,
            message_id: 1,
            counter: 0,
            message: Message::PairSecret { secret: SecretBytes(*secret.as_bytes()) },
        };
        let session = self.session.as_mut().ok_or(CoreError::BadState)?;
        let send = session.send(&envelope)?;
        let record = PairRecord { peer: self.inviter, peer_public, pair_secret: secret };
        device.save_pair(&record);
        self.state = ScanState::Done;
        Ok((send, record))
    }

    /// The digits differ (or the user cancels): throw everything away.
    pub fn reject(&mut self) {
        self.state = ScanState::Failed;
        self.session = None;
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum HostState {
    Connecting,
    Established,
    Done,
    Failed,
}

pub struct HostStep {
    pub send: Vec<u8>,
    pub sas: Option<String>,
}

pub struct HostPairing {
    connector: Connector,
    session: Option<Session>,
    sas: Option<String>,
    invite_secret: Vec<u8>,
    remote: Option<(DeviceId, [u8; 32])>,
    confirmed: bool,
    pending_secret: Option<PairSecret>,
    state: HostState,
}

impl HostPairing {
    pub fn sas(&self) -> Option<&str> {
        self.sas.as_deref()
    }

    /// Any error here counts as a failed attempt for the device (see `record_failed_attempt`).
    pub fn on_bytes<P: Platform>(
        &mut self,
        device: &mut Device<P>,
        data: &[u8],
    ) -> Result<HostStep, CoreError> {
        if self.state == HostState::Failed || self.state == HostState::Done {
            return Err(CoreError::BadState);
        }
        let result = self.process(data);
        if result.is_err() {
            self.state = HostState::Failed;
            device.record_failed_attempt();
        }
        result
    }

    fn process(&mut self, data: &[u8]) -> Result<HostStep, CoreError> {
        let mut send: Vec<u8> = Vec::new();
        let mut envelopes: Vec<Envelope> = Vec::new();
        if self.session.is_none() {
            let Step { send: out, established, leftover } = self.connector.on_bytes(data)?;
            send = out;
            if let Some(est) = established {
                self.sas = Some(est.sas.clone());
                self.remote = Some((est.remote.device_id, est.remote.ed_public));
                let mut session = Session::new(est.channel);
                envelopes = session.on_frames(leftover)?;
                self.session = Some(session);
                self.state = HostState::Established;
            }
        } else {
            let session = self.session.as_mut().ok_or(CoreError::BadState)?;
            envelopes = session.on_bytes(data)?;
        }
        self.take_messages(envelopes)?;
        Ok(HostStep { send, sas: self.sas.clone() })
    }

    fn take_messages(&mut self, envelopes: Vec<Envelope>) -> Result<(), CoreError> {
        for envelope in envelopes {
            match envelope.message {
                Message::PairSecret { secret } => {
                    if self.pending_secret.is_some() {
                        return Err(CoreError::BadState);
                    }
                    self.pending_secret = Some(PairSecret::from_random(secret.0)?);
                }
                _ => return Err(CoreError::BadState),
            }
        }
        Ok(())
    }

    /// The user saw the same six digits on both screens. Finishes at once if the pair secret is
    /// already here; otherwise call `finish_if_ready` after the next `on_bytes`.
    pub fn confirm<P: Platform>(
        &mut self,
        device: &mut Device<P>,
    ) -> Result<Option<PairRecord>, CoreError> {
        if self.state != HostState::Established {
            return Err(CoreError::BadState);
        }
        self.confirmed = true;
        self.finish_if_ready(device)
    }

    /// Uses up the invite and stores the pair, but only when the user confirmed and the pair
    /// secret has arrived. An expired or used invite ends the pairing and stores nothing.
    pub fn finish_if_ready<P: Platform>(
        &mut self,
        device: &mut Device<P>,
    ) -> Result<Option<PairRecord>, CoreError> {
        if self.state == HostState::Failed || self.state == HostState::Done {
            return Err(CoreError::BadState);
        }
        if !self.confirmed {
            return Ok(None);
        }
        let secret = match self.pending_secret.take() {
            Some(s) => s,
            None => return Ok(None),
        };
        let (peer, peer_public) = self.remote.ok_or(CoreError::BadState)?;
        if device.is_blocked(&peer) {
            self.state = HostState::Failed;
            return Err(CoreError::Blocked);
        }
        let now = device.platform.now();
        if let Err(e) = device.invites.redeem(&self.invite_secret, now) {
            self.state = HostState::Failed;
            return Err(e.into());
        }
        let record = PairRecord { peer, peer_public, pair_secret: secret };
        device.save_pair(&record);
        device.active = None;
        device.limiter.record_success();
        self.state = HostState::Done;
        Ok(Some(record))
    }

    /// The digits differ (or the user cancels). Counts as a failed attempt: different digits can
    /// mean that someone stands in the middle.
    pub fn reject<P: Platform>(&mut self, device: &mut Device<P>) {
        self.state = HostState::Failed;
        self.session = None;
        self.pending_secret = None;
        device.record_failed_attempt();
    }
}
