// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The list of paired devices: names, state, auto-reconnect, and what happens to the keys.
//!
//! * Saved in the platform's secure storage: an index of ids and one small record per pair.
//! * The state changes only through the tested pair state machine (`rld_identity::pairing`).
//!   Disconnect and Block delete the pair secret and the stored keys for good (`InvalidateKeys`);
//!   afterwards only a new QR pairing makes the device a pair again (Block must be undone first).
//! * A blocked device cannot be paired again until it is unblocked.
//! * After a restart only Connected is trusted to have a live link; everything else resumes as
//!   Away and the reconnect planner takes over.
//! * An unreadable record is treated as `NeedsReview`, never as Connected.

use crate::ceremony::{hex, pair_key, Device};
use crate::invite_view::safety_number;
use crate::platform::Platform;
use crate::CoreError;
use rld_identity::pairing::{Event, KeyAction, PairState, Pairing};
use rld_identity::profile::NicknameBook;
use rld_identity::DeviceId;

const INDEX_KEY: &str = "pair_index";
const META_LEN: usize = 13;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairInfo {
    pub peer: DeviceId,
    pub safety_number: String,
    pub nickname: Option<String>,
    pub state: PairState,
    pub auto_reconnect: bool,
    /// False after Disconnect or Block: the keys are gone.
    pub has_keys: bool,
}

struct Meta {
    state: PairState,
    auto_reconnect: bool,
    strict: bool,
    away_since: Option<u64>,
    nickname: Option<String>,
}

fn meta_key(peer: &DeviceId) -> String {
    format!("pair_meta:{}", hex(peer))
}

fn state_to_byte(state: PairState) -> u8 {
    match state {
        PairState::Connected => 0,
        PairState::Away => 1,
        PairState::Paused => 2,
        PairState::Disconnected => 3,
        PairState::Blocked => 4,
        PairState::NeedsReview => 5,
    }
}

fn byte_to_state(byte: u8) -> PairState {
    match byte {
        0 => PairState::Connected,
        1 => PairState::Away,
        2 => PairState::Paused,
        3 => PairState::Disconnected,
        4 => PairState::Blocked,
        _ => PairState::NeedsReview,
    }
}

fn encode_meta(meta: &Meta) -> Vec<u8> {
    let mut out: Vec<u8> = Vec::with_capacity(META_LEN);
    out.push(1);
    out.push(state_to_byte(meta.state));
    out.push(u8::from(meta.auto_reconnect));
    out.push(u8::from(meta.strict));
    out.push(u8::from(meta.away_since.is_some()));
    out.extend_from_slice(&meta.away_since.unwrap_or(0).to_be_bytes());
    if let Some(name) = &meta.nickname {
        out.extend_from_slice(name.as_bytes());
    }
    out
}

fn decode_meta(bytes: &[u8]) -> Option<Meta> {
    if bytes.len() < META_LEN || bytes[0] != 1 {
        return None;
    }
    let mut away = [0u8; 8];
    away.copy_from_slice(&bytes[5..13]);
    let nickname = if bytes.len() > META_LEN {
        Some(String::from_utf8(bytes[META_LEN..].to_vec()).ok()?)
    } else {
        None
    };
    Some(Meta {
        state: byte_to_state(bytes[1]),
        auto_reconnect: bytes[2] == 1,
        strict: bytes[3] == 1,
        away_since: if bytes[4] == 1 { Some(u64::from_be_bytes(away)) } else { None },
        nickname,
    })
}

impl<P: Platform> Device<P> {
    fn index(&self) -> Vec<DeviceId> {
        let raw = self.platform.store_get(INDEX_KEY).unwrap_or_default();
        raw.chunks_exact(16)
            .map(|c| {
                let mut id: DeviceId = [0u8; 16];
                id.copy_from_slice(c);
                id
            })
            .collect()
    }

    fn save_index(&mut self, ids: &[DeviceId]) {
        let mut raw: Vec<u8> = Vec::with_capacity(ids.len() * 16);
        for id in ids {
            raw.extend_from_slice(id);
        }
        self.platform.store_put(INDEX_KEY, &raw);
    }

    fn load_meta(&self, peer: &DeviceId) -> Option<Meta> {
        let bytes = self.platform.store_get(&meta_key(peer))?;
        Some(decode_meta(&bytes).unwrap_or(Meta {
            state: PairState::NeedsReview,
            auto_reconnect: false,
            strict: false,
            away_since: None,
            nickname: None,
        }))
    }

    fn save_meta(&mut self, peer: &DeviceId, meta: &Meta) {
        self.platform.store_put(&meta_key(peer), &encode_meta(meta));
    }

    /// Called when a pairing finished: the pair is Connected, auto-reconnect on. A device that was
    /// disconnected before keeps its nickname.
    pub(crate) fn register_pair(&mut self, peer: &DeviceId) {
        let nickname = self.load_meta(peer).and_then(|m| m.nickname);
        let meta = Meta {
            state: PairState::Connected,
            auto_reconnect: true,
            strict: false,
            away_since: None,
            nickname,
        };
        self.save_meta(peer, &meta);
        let mut ids = self.index();
        if !ids.contains(peer) {
            ids.push(*peer);
            self.save_index(&ids);
        }
    }

    /// The pair as a state machine, rebuilt from the saved data (for the reconnect planner).
    pub(crate) fn pairing_of(&self, peer: &DeviceId) -> Option<Pairing> {
        let m = self.load_meta(peer)?;
        Some(Pairing::restore(0, *peer, m.auto_reconnect, m.strict, m.state, m.away_since))
    }

    /// The stored state of a pair, or `None` if the device is not in the list.
    pub(crate) fn pair_state(&self, peer: &DeviceId) -> Option<PairState> {
        self.load_meta(peer).map(|m| m.state)
    }

    pub(crate) fn is_blocked(&self, peer: &DeviceId) -> bool {
        match self.load_meta(peer) {
            Some(meta) => meta.state == PairState::Blocked,
            None => false,
        }
    }

    pub fn list_pairs(&self) -> Vec<PairInfo> {
        let mut out: Vec<PairInfo> = Vec::new();
        for peer in self.index() {
            if let Some(meta) = self.load_meta(&peer) {
                out.push(PairInfo {
                    peer,
                    safety_number: safety_number(&peer),
                    nickname: meta.nickname,
                    state: meta.state,
                    auto_reconnect: meta.auto_reconnect,
                    has_keys: self.platform.store_get(&pair_key(&peer)).is_some(),
                });
            }
        }
        out
    }

    /// A name only this device sees. Same rules as `NicknameBook` (not empty, at most 40 letters,
    /// no control or direction-changing characters).
    pub fn set_nickname(&mut self, peer: &DeviceId, name: &str) -> Result<(), CoreError> {
        let mut meta = self.load_meta(peer).ok_or(CoreError::UnknownPair)?;
        let mut book = NicknameBook::new();
        book.set(*peer, name)?;
        meta.nickname = book.get(peer).map(|s| s.to_string());
        self.save_meta(peer, &meta);
        Ok(())
    }

    pub fn clear_nickname(&mut self, peer: &DeviceId) -> Result<(), CoreError> {
        let mut meta = self.load_meta(peer).ok_or(CoreError::UnknownPair)?;
        meta.nickname = None;
        self.save_meta(peer, &meta);
        Ok(())
    }

    pub fn set_auto_reconnect(&mut self, peer: &DeviceId, on: bool) -> Result<(), CoreError> {
        let mut meta = self.load_meta(peer).ok_or(CoreError::UnknownPair)?;
        meta.auto_reconnect = on;
        self.save_meta(peer, &meta);
        Ok(())
    }

    /// Moves the pair through the state machine (link lost or back, pause, resume, disconnect,
    /// block, unblock). Disconnect and Block delete the keys.
    pub fn apply_pair_event(&mut self, peer: &DeviceId, event: Event) -> Result<PairState, CoreError> {
        self.apply_pair_events(peer, &[event])
    }

    /// Several events in one go on the same restored pair (the link state carries from one event
    /// to the next). Nothing is saved if one of them is refused.
    pub(crate) fn apply_pair_events(
        &mut self,
        peer: &DeviceId,
        events: &[Event],
    ) -> Result<PairState, CoreError> {
        let now = self.platform.now();
        let mut meta = self.load_meta(peer).ok_or(CoreError::UnknownPair)?;
        let mut pairing =
            Pairing::restore(0, *peer, meta.auto_reconnect, meta.strict, meta.state, meta.away_since);
        let mut invalidate = false;
        for event in events {
            let transition = pairing.apply(event.clone(), now)?;
            if transition.key_action == KeyAction::InvalidateKeys {
                invalidate = true;
            }
        }
        if invalidate {
            self.platform.store_delete(&pair_key(peer));
        }
        meta.state = pairing.state();
        meta.away_since = pairing.away_since();
        self.save_meta(peer, &meta);
        Ok(meta.state)
    }

    /// Removes a disconnected or blocked device from the list for good.
    pub fn forget_pair(&mut self, peer: &DeviceId) -> Result<(), CoreError> {
        let meta = self.load_meta(peer).ok_or(CoreError::UnknownPair)?;
        if meta.state != PairState::Disconnected && meta.state != PairState::Blocked {
            return Err(CoreError::BadState);
        }
        self.platform.store_delete(&pair_key(peer));
        self.platform.store_delete(&meta_key(peer));
        let ids: Vec<DeviceId> = self.index().into_iter().filter(|id| id != peer).collect();
        self.save_index(&ids);
        Ok(())
    }
}
