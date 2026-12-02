// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Pairing state machine (docs/v3/02 sections 1-2).
//!
//! * Power off, restart, sleep or a network change is "Away", never "Disconnected".
//! * Only an explicit user action ends a connection.
//! * A disconnected or blocked pair never reconnects by itself.
//! * Link observations (`LinkLost`, `LinkRestored`) never fail.

use crate::DeviceId;
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PairState {
    Connected,
    Away,
    Paused,
    Disconnected,
    Blocked,
    NeedsReview,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Event {
    LinkLost,
    LinkRestored,
    UserReconnect,
    UserPause,
    UserResume,
    UserDisconnect,
    UserBlock,
    UserUnblock,
    SecurityFinding,
    ReviewApproved,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyAction {
    None,
    InvalidateKeys,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Transition {
    pub from: PairState,
    pub to: PairState,
    pub key_action: KeyAction,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransitionError {
    NotAllowed { from: PairState, event: Event },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReconnectKind {
    /// Resume with the existing resume ticket.
    Resume,
    /// Window passed: new handshake with the pair key, still no QR.
    Rehandshake,
}

#[derive(Debug, Clone)]
pub struct Pairing {
    id: u64,
    peer: DeviceId,
    state: PairState,
    auto_reconnect: bool,
    strict_rotate_on_drop: bool,
    link_up: bool,
    away_since: Option<u64>,
}

impl Pairing {
    pub fn new(id: u64, peer: DeviceId, auto_reconnect: bool, strict_rotate_on_drop: bool) -> Self {
        Pairing {
            id,
            peer,
            state: PairState::Connected,
            auto_reconnect,
            strict_rotate_on_drop,
            link_up: true,
            away_since: None,
        }
    }

    /// Rebuilds a pair from saved data after a restart. The link is treated as down unless the
    /// state is Connected, so a resume leads to Away and the reconnect planner takes over.
    pub fn restore(
        id: u64,
        peer: DeviceId,
        auto_reconnect: bool,
        strict_rotate_on_drop: bool,
        state: PairState,
        away_since: Option<u64>,
    ) -> Self {
        Pairing {
            id,
            peer,
            state,
            auto_reconnect,
            strict_rotate_on_drop,
            link_up: state == PairState::Connected,
            away_since,
        }
    }

    pub fn away_since(&self) -> Option<u64> {
        self.away_since
    }

    pub fn id(&self) -> u64 {
        self.id
    }

    pub fn peer(&self) -> &DeviceId {
        &self.peer
    }

    pub fn state(&self) -> PairState {
        self.state
    }

    pub fn link_up(&self) -> bool {
        self.link_up
    }

    /// The per-device auto-reconnect setting (docs/v3/02 rule 3).
    pub fn auto_reconnect(&self) -> bool {
        self.auto_reconnect
    }

    /// Only meaningful while Away: whether a resume ticket may still be used.
    pub fn reconnect_kind(&self, now: u64, resume_window_secs: u64) -> Option<ReconnectKind> {
        if self.state != PairState::Away {
            return None;
        }
        match self.away_since {
            Some(t) if now.saturating_sub(t) <= resume_window_secs => Some(ReconnectKind::Resume),
            _ => Some(ReconnectKind::Rehandshake),
        }
    }

    pub fn apply(&mut self, event: Event, now: u64) -> Result<Transition, TransitionError> {
        let from = self.state;
        if event == Event::LinkLost {
            self.link_up = false;
        }
        if event == Event::LinkRestored {
            self.link_up = true;
        }
        let not_allowed = TransitionError::NotAllowed { from, event };
        let resume_target = if self.link_up { PairState::Connected } else { PairState::Away };

        let result: (PairState, KeyAction) = match from {
            PairState::Connected => match event {
                Event::LinkLost => {
                    if self.strict_rotate_on_drop {
                        (PairState::Disconnected, KeyAction::InvalidateKeys)
                    } else {
                        self.away_since = Some(now);
                        (PairState::Away, KeyAction::None)
                    }
                }
                Event::LinkRestored => (PairState::Connected, KeyAction::None),
                Event::UserReconnect => (PairState::Connected, KeyAction::None),
                Event::UserPause => (PairState::Paused, KeyAction::None),
                Event::UserDisconnect => (PairState::Disconnected, KeyAction::InvalidateKeys),
                Event::UserBlock => (PairState::Blocked, KeyAction::InvalidateKeys),
                Event::SecurityFinding => (PairState::NeedsReview, KeyAction::None),
                _ => return Err(not_allowed),
            },
            PairState::Away => match event {
                Event::LinkLost => (PairState::Away, KeyAction::None),
                Event::LinkRestored => {
                    if self.auto_reconnect {
                        (PairState::Connected, KeyAction::None)
                    } else {
                        (PairState::Away, KeyAction::None)
                    }
                }
                Event::UserReconnect => (resume_target, KeyAction::None),
                Event::UserPause => (PairState::Paused, KeyAction::None),
                Event::UserDisconnect => (PairState::Disconnected, KeyAction::InvalidateKeys),
                Event::UserBlock => (PairState::Blocked, KeyAction::InvalidateKeys),
                Event::SecurityFinding => (PairState::NeedsReview, KeyAction::None),
                _ => return Err(not_allowed),
            },
            PairState::Paused => match event {
                Event::LinkLost => (PairState::Paused, KeyAction::None),
                Event::LinkRestored => (PairState::Paused, KeyAction::None),
                Event::UserResume => (resume_target, KeyAction::None),
                Event::UserDisconnect => (PairState::Disconnected, KeyAction::InvalidateKeys),
                Event::UserBlock => (PairState::Blocked, KeyAction::InvalidateKeys),
                Event::SecurityFinding => (PairState::NeedsReview, KeyAction::None),
                _ => return Err(not_allowed),
            },
            PairState::Disconnected => match event {
                Event::LinkLost => (PairState::Disconnected, KeyAction::None),
                Event::LinkRestored => (PairState::Disconnected, KeyAction::None),
                Event::UserBlock => (PairState::Blocked, KeyAction::None),
                _ => return Err(not_allowed),
            },
            PairState::Blocked => match event {
                Event::LinkLost => (PairState::Blocked, KeyAction::None),
                Event::LinkRestored => (PairState::Blocked, KeyAction::None),
                Event::UserUnblock => (PairState::Disconnected, KeyAction::None),
                _ => return Err(not_allowed),
            },
            PairState::NeedsReview => match event {
                Event::LinkLost => (PairState::NeedsReview, KeyAction::None),
                Event::LinkRestored => (PairState::NeedsReview, KeyAction::None),
                Event::ReviewApproved => (resume_target, KeyAction::None),
                Event::UserDisconnect => (PairState::Disconnected, KeyAction::InvalidateKeys),
                Event::UserBlock => (PairState::Blocked, KeyAction::InvalidateKeys),
                _ => return Err(not_allowed),
            },
        };

        self.state = result.0;
        if self.state == PairState::Connected {
            self.away_since = None;
        }
        Ok(Transition { from, to: result.0, key_action: result.1 })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RegistryError {
    UnknownPair,
    Transition(TransitionError),
}

/// All pairings of this device. Each pair is independent of the others.
#[derive(Debug, Clone, Default)]
pub struct PairingRegistry {
    pairings: BTreeMap<u64, Pairing>,
    next_id: u64,
}

impl PairingRegistry {
    pub fn new() -> Self {
        PairingRegistry { pairings: BTreeMap::new(), next_id: 1 }
    }

    pub fn add(&mut self, peer: DeviceId, auto_reconnect: bool, strict_rotate_on_drop: bool) -> u64 {
        let id = self.next_id;
        self.next_id += 1;
        self.pairings.insert(id, Pairing::new(id, peer, auto_reconnect, strict_rotate_on_drop));
        id
    }

    pub fn get(&self, id: u64) -> Option<&Pairing> {
        self.pairings.get(&id)
    }

    pub fn apply(&mut self, id: u64, event: Event, now: u64) -> Result<Transition, RegistryError> {
        match self.pairings.get_mut(&id) {
            None => Err(RegistryError::UnknownPair),
            Some(p) => p.apply(event, now).map_err(RegistryError::Transition),
        }
    }

    /// Disconnect only the chosen pairs. Returns the ids that were really disconnected.
    pub fn disconnect_selected(&mut self, ids: &[u64], now: u64) -> Vec<u64> {
        let mut done: Vec<u64> = Vec::new();
        for id in ids {
            if let Some(p) = self.pairings.get_mut(id) {
                if p.apply(Event::UserDisconnect, now).is_ok() {
                    done.push(*id);
                }
            }
        }
        done
    }

    /// Disconnect every pair that can be disconnected.
    pub fn disconnect_all(&mut self, now: u64) -> Vec<u64> {
        let ids: Vec<u64> = self.pairings.keys().copied().collect();
        self.disconnect_selected(&ids, now)
    }

    /// This device lost its network or powered down: every pair becomes Away.
    pub fn link_lost_all(&mut self, now: u64) {
        for p in self.pairings.values_mut() {
            let _ = p.apply(Event::LinkLost, now);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pair(auto: bool, strict: bool) -> Pairing {
        Pairing::new(1, [9u8; 16], auto, strict)
    }

    fn step(p: &mut Pairing, e: Event, now: u64) -> (PairState, KeyAction) {
        let t = p.apply(e, now).unwrap();
        (t.to, t.key_action)
    }

    #[test]
    fn power_cycle_reconnects_without_prompt() {
        let mut p = pair(true, false);
        assert_eq!(step(&mut p, Event::LinkLost, 10), (PairState::Away, KeyAction::None));
        assert_eq!(p.reconnect_kind(20, 600), Some(ReconnectKind::Resume));
        assert_eq!(p.reconnect_kind(10_000, 600), Some(ReconnectKind::Rehandshake));
        assert_eq!(step(&mut p, Event::LinkRestored, 30), (PairState::Connected, KeyAction::None));
        assert_eq!(p.reconnect_kind(31, 600), None);
    }

    #[test]
    fn strict_mode_drops_to_disconnected_and_invalidates() {
        let mut p = pair(true, true);
        assert_eq!(step(&mut p, Event::LinkLost, 1), (PairState::Disconnected, KeyAction::InvalidateKeys));
    }

    #[test]
    fn user_disconnect_is_final() {
        let mut p = pair(true, false);
        assert_eq!(step(&mut p, Event::UserDisconnect, 1), (PairState::Disconnected, KeyAction::InvalidateKeys));
        assert_eq!(step(&mut p, Event::LinkRestored, 2), (PairState::Disconnected, KeyAction::None));
        for e in [Event::UserReconnect, Event::UserResume, Event::ReviewApproved] {
            assert!(p.apply(e, 3).is_err());
        }
        assert_eq!(p.state(), PairState::Disconnected);
    }

    #[test]
    fn pause_and_resume() {
        let mut p = pair(true, false);
        assert_eq!(step(&mut p, Event::UserPause, 1), (PairState::Paused, KeyAction::None));
        step(&mut p, Event::LinkLost, 5);
        assert_eq!(p.state(), PairState::Paused);
        assert_eq!(step(&mut p, Event::UserResume, 6), (PairState::Away, KeyAction::None)); // link is down
        assert_eq!(step(&mut p, Event::LinkRestored, 7), (PairState::Connected, KeyAction::None));
    }

    #[test]
    fn auto_reconnect_off_waits_for_the_user() {
        let mut p = pair(false, false);
        step(&mut p, Event::LinkLost, 1);
        assert_eq!(step(&mut p, Event::LinkRestored, 2), (PairState::Away, KeyAction::None));
        assert_eq!(step(&mut p, Event::UserReconnect, 3), (PairState::Connected, KeyAction::None));
    }

    #[test]
    fn block_and_unblock_need_a_new_pairing() {
        let mut p = pair(true, false);
        assert_eq!(step(&mut p, Event::UserBlock, 1), (PairState::Blocked, KeyAction::InvalidateKeys));
        assert_eq!(step(&mut p, Event::UserUnblock, 2), (PairState::Disconnected, KeyAction::None));
        assert!(p.apply(Event::UserReconnect, 3).is_err());
    }

    #[test]
    fn security_finding_suspends_until_reviewed() {
        let mut p = pair(true, false);
        assert_eq!(step(&mut p, Event::SecurityFinding, 1), (PairState::NeedsReview, KeyAction::None));
        assert_eq!(step(&mut p, Event::LinkLost, 2), (PairState::NeedsReview, KeyAction::None));
        assert_eq!(step(&mut p, Event::ReviewApproved, 3), (PairState::Away, KeyAction::None));
    }

    #[test]
    fn select_two_of_four_and_disconnect_all() {
        let mut r = PairingRegistry::new();
        let ids: Vec<u64> = (0..4u8).map(|i| r.add([i; 16], true, false)).collect();
        let done = r.disconnect_selected(&ids[..2], 5);
        assert_eq!(done, vec![ids[0], ids[1]]);
        assert_eq!(r.get(ids[0]).unwrap().state(), PairState::Disconnected);
        assert_eq!(r.get(ids[1]).unwrap().state(), PairState::Disconnected);
        assert_eq!(r.get(ids[2]).unwrap().state(), PairState::Connected);
        assert_eq!(r.get(ids[3]).unwrap().state(), PairState::Connected);

        let all = r.disconnect_all(6);
        assert_eq!(all, vec![ids[2], ids[3]]); // the first two were already disconnected
        assert!(r.disconnect_all(7).is_empty());
    }

    #[test]
    fn power_loss_marks_every_pair_away_not_disconnected() {
        let mut r = PairingRegistry::new();
        let a = r.add([1u8; 16], true, false);
        let b = r.add([2u8; 16], true, false);
        r.apply(b, Event::UserPause, 1).unwrap();
        r.link_lost_all(2);
        assert_eq!(r.get(a).unwrap().state(), PairState::Away);
        assert_eq!(r.get(b).unwrap().state(), PairState::Paused);
        assert_eq!(r.apply(99, Event::LinkLost, 3), Err(RegistryError::UnknownPair));
    }
}
