// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Host-visible table of live sessions, resume rules and the connection log.
//!
//! * A session is **Active**, **Suspended** (link lost, waiting inside the resume window) or
//!   **Ended** with a reason.
//! * `visible()` lists every live session so the host can always show who is connected and offer
//!   one-tap Disconnect. `indicator_required()` is true while any session is Active: the
//!   "someone is connected" indicator is never hidden.
//! * `resume` gives back **at most** the grants the session had (docs/v3/02 rule 5): rights that
//!   were removed meanwhile are dropped, rights added meanwhile are NOT added.
//! * After the resume window a session is ended with `WindowExpired`; the pair itself stays and the
//!   next connection is a fresh handshake with the pair key (no QR).
//! * The log holds ids and reasons only, never keys or secrets, and keeps the newest `MAX_LOG`.

use rld_identity::pairing::PairState;
use rld_identity::DeviceId;
use rld_permissions::Capability;

pub const MAX_LOG: usize = 1000;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EndReason {
    UserDisconnect,
    Blocked,
    SecurityFinding,
    WindowExpired,
    Shutdown,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionState {
    Active,
    Suspended { since: u64 },
    Ended(EndReason),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SessionInfo {
    pub id: u64,
    pub pair_id: u64,
    pub peer: DeviceId,
    pub started_at: u64,
    pub grants: Vec<Capability>,
    pub state: SessionState,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionError {
    AlreadyOpen,
    UnknownSession,
    NotActive,
    NotSuspended,
    WindowExpired,
    AlreadyEnded,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LogKind {
    Opened,
    Suspended,
    Resumed,
    GrantsReduced,
    Ended(EndReason),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LogEntry {
    pub at: u64,
    pub session_id: u64,
    pub peer: DeviceId,
    pub kind: LogKind,
}

fn is_live(s: &SessionInfo) -> bool {
    !matches!(s.state, SessionState::Ended(_))
}

#[derive(Debug, Default)]
pub struct SessionTable {
    next_id: u64,
    sessions: Vec<SessionInfo>,
    log: Vec<LogEntry>,
}

impl SessionTable {
    pub fn new() -> Self {
        SessionTable::default()
    }

    fn record(&mut self, at: u64, session_id: u64, peer: DeviceId, kind: LogKind) {
        if self.log.len() >= MAX_LOG {
            self.log.remove(0);
        }
        self.log.push(LogEntry { at, session_id, peer, kind });
    }

    fn find_mut(&mut self, id: u64) -> Option<&mut SessionInfo> {
        self.sessions.iter_mut().find(|s| s.id == id)
    }

    /// One live session per pair. Grants are stored sorted and without duplicates.
    pub fn open(
        &mut self,
        pair_id: u64,
        peer: DeviceId,
        grants: &[Capability],
        now: u64,
    ) -> Result<u64, SessionError> {
        if self.sessions.iter().any(|s| s.pair_id == pair_id && is_live(s)) {
            return Err(SessionError::AlreadyOpen);
        }
        self.next_id += 1;
        let id = self.next_id;
        let mut sorted: Vec<Capability> = grants.to_vec();
        sorted.sort();
        sorted.dedup();
        self.sessions.push(SessionInfo {
            id,
            pair_id,
            peer,
            started_at: now,
            grants: sorted,
            state: SessionState::Active,
        });
        self.record(now, id, peer, LogKind::Opened);
        Ok(id)
    }

    /// The link was lost (or the user paused): keep the session for the resume window.
    pub fn suspend(&mut self, id: u64, now: u64) -> Result<(), SessionError> {
        let peer = {
            let s = self.find_mut(id).ok_or(SessionError::UnknownSession)?;
            if s.state != SessionState::Active {
                return Err(SessionError::NotActive);
            }
            s.state = SessionState::Suspended { since: now };
            s.peer
        };
        self.record(now, id, peer, LogKind::Suspended);
        Ok(())
    }

    /// Resume inside the window. `current` is what the host allows right now; the result is the
    /// old grants that are still allowed, never more.
    pub fn resume(
        &mut self,
        id: u64,
        now: u64,
        resume_window_secs: u64,
        current: &[Capability],
    ) -> Result<Vec<Capability>, SessionError> {
        let (peer, grants, reduced) = {
            let s = self.find_mut(id).ok_or(SessionError::UnknownSession)?;
            let since = match s.state {
                SessionState::Suspended { since } => since,
                _ => return Err(SessionError::NotSuspended),
            };
            if now.saturating_sub(since) > resume_window_secs {
                return Err(SessionError::WindowExpired);
            }
            let before = s.grants.len();
            s.grants.retain(|c| current.contains(c));
            s.state = SessionState::Active;
            (s.peer, s.grants.clone(), s.grants.len() < before)
        };
        self.record(now, id, peer, LogKind::Resumed);
        if reduced {
            self.record(now, id, peer, LogKind::GrantsReduced);
        }
        Ok(grants)
    }

    /// Call from a timer: ends suspended sessions that are past the window.
    pub fn expire_suspended(&mut self, now: u64, resume_window_secs: u64) -> Vec<u64> {
        let mut expired: Vec<(u64, DeviceId)> = Vec::new();
        for s in self.sessions.iter_mut() {
            if let SessionState::Suspended { since } = s.state {
                if now.saturating_sub(since) > resume_window_secs {
                    s.state = SessionState::Ended(EndReason::WindowExpired);
                    expired.push((s.id, s.peer));
                }
            }
        }
        let mut ids: Vec<u64> = Vec::new();
        for (id, peer) in expired {
            self.record(now, id, peer, LogKind::Ended(EndReason::WindowExpired));
            ids.push(id);
        }
        ids
    }

    pub fn end(&mut self, id: u64, reason: EndReason, now: u64) -> Result<(), SessionError> {
        let peer = {
            let s = self.find_mut(id).ok_or(SessionError::UnknownSession)?;
            if !is_live(s) {
                return Err(SessionError::AlreadyEnded);
            }
            s.state = SessionState::Ended(reason);
            s.peer
        };
        self.record(now, id, peer, LogKind::Ended(reason));
        Ok(())
    }

    pub fn end_all(&mut self, reason: EndReason, now: u64) -> Vec<u64> {
        let ids: Vec<u64> = self.sessions.iter().filter(|s| is_live(s)).map(|s| s.id).collect();
        for id in &ids {
            let _ = self.end(*id, reason, now);
        }
        ids
    }

    /// Keeps the table in step with the pair state machine (`rld_identity::pairing`).
    /// Returns the ids of the sessions that changed.
    pub fn on_pair_state(&mut self, pair_id: u64, state: PairState, now: u64) -> Vec<u64> {
        let ids: Vec<u64> = self
            .sessions
            .iter()
            .filter(|s| s.pair_id == pair_id && is_live(s))
            .map(|s| s.id)
            .collect();
        let mut changed: Vec<u64> = Vec::new();
        for id in ids {
            let done = match state {
                PairState::Connected => false,
                PairState::Away | PairState::Paused => self.suspend(id, now).is_ok(),
                PairState::Disconnected => self.end(id, EndReason::UserDisconnect, now).is_ok(),
                PairState::Blocked => self.end(id, EndReason::Blocked, now).is_ok(),
                PairState::NeedsReview => self.end(id, EndReason::SecurityFinding, now).is_ok(),
            };
            if done {
                changed.push(id);
            }
        }
        changed
    }

    pub fn get(&self, id: u64) -> Option<&SessionInfo> {
        self.sessions.iter().find(|s| s.id == id)
    }

    /// Live sessions (Active and Suspended), oldest first, for the host's list.
    pub fn visible(&self) -> Vec<&SessionInfo> {
        self.sessions.iter().filter(|s| is_live(s)).collect()
    }

    pub fn active_count(&self) -> usize {
        self.sessions.iter().filter(|s| s.state == SessionState::Active).count()
    }

    /// True while anyone is connected: the indicator must be on and cannot be hidden.
    pub fn indicator_required(&self) -> bool {
        self.active_count() > 0
    }

    pub fn log(&self) -> &[LogEntry] {
        &self.log
    }

    /// Drops ended sessions from memory (the log keeps their history).
    pub fn forget_ended(&mut self) {
        self.sessions.retain(|s| is_live(s));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::reconnect::{plan, Plan, ReconnectPlanner, ReconnectPolicy};
    use rld_identity::pairing::{Event, Pairing, ReconnectKind};

    const PEER: DeviceId = [5u8; 16];
    const WINDOW: u64 = 600;
    const VIEW: Capability = Capability::ViewScreen;
    const KEYS: Capability = Capability::Keyboard;
    const MOUSE: Capability = Capability::Pointer;

    fn kinds(t: &SessionTable) -> Vec<LogKind> {
        t.log().iter().map(|e| e.kind).collect()
    }

    #[test]
    fn open_lists_the_session_and_turns_the_indicator_on() {
        let mut t = SessionTable::new();
        assert!(!t.indicator_required());
        let id = t.open(1, PEER, &[KEYS, VIEW, KEYS], 100).unwrap();
        assert_eq!(id, 1);
        assert!(t.indicator_required());
        assert_eq!(t.visible().len(), 1);
        assert_eq!(t.get(id).unwrap().grants, vec![VIEW, KEYS]);
        assert_eq!(t.get(id).unwrap().started_at, 100);
        assert_eq!(kinds(&t), vec![LogKind::Opened]);
    }

    #[test]
    fn one_live_session_per_pair() {
        let mut t = SessionTable::new();
        t.open(1, PEER, &[VIEW], 100).unwrap();
        assert_eq!(t.open(1, PEER, &[VIEW], 101), Err(SessionError::AlreadyOpen));
        assert_eq!(t.open(2, [6u8; 16], &[VIEW], 101), Ok(2));
    }

    #[test]
    fn resume_inside_the_window_restores_exactly_the_old_grants() {
        let mut t = SessionTable::new();
        let id = t.open(1, PEER, &[VIEW, KEYS], 100).unwrap();
        t.suspend(id, 200).unwrap();
        assert!(!t.indicator_required());
        assert_eq!(t.visible().len(), 1);
        let back = t.resume(id, 200 + WINDOW, WINDOW, &[VIEW, KEYS, MOUSE]).unwrap();
        assert_eq!(back, vec![VIEW, KEYS]);
        assert!(t.indicator_required());
        assert_eq!(kinds(&t), vec![LogKind::Opened, LogKind::Suspended, LogKind::Resumed]);
    }

    #[test]
    fn resume_never_adds_rights_and_drops_removed_ones() {
        let mut t = SessionTable::new();
        let id = t.open(1, PEER, &[VIEW, KEYS], 100).unwrap();
        t.suspend(id, 200).unwrap();
        let back = t.resume(id, 210, WINDOW, &[VIEW, MOUSE]).unwrap();
        assert_eq!(back, vec![VIEW]);
        assert_eq!(t.get(id).unwrap().grants, vec![VIEW]);
        assert!(kinds(&t).contains(&LogKind::GrantsReduced));
    }

    #[test]
    fn after_the_window_resume_is_refused_and_the_session_expires() {
        let mut t = SessionTable::new();
        let id = t.open(1, PEER, &[VIEW], 100).unwrap();
        t.suspend(id, 200).unwrap();
        assert_eq!(t.resume(id, 200 + WINDOW + 1, WINDOW, &[VIEW]), Err(SessionError::WindowExpired));
        assert_eq!(t.expire_suspended(200 + WINDOW, WINDOW), Vec::<u64>::new());
        assert_eq!(t.expire_suspended(200 + WINDOW + 1, WINDOW), vec![id]);
        assert_eq!(t.get(id).unwrap().state, SessionState::Ended(EndReason::WindowExpired));
        assert!(t.visible().is_empty());
        // the pair stays: a fresh session can be opened without any QR
        assert!(t.open(1, PEER, &[VIEW], 900).is_ok());
    }

    #[test]
    fn wrong_state_and_unknown_ids_are_errors() {
        let mut t = SessionTable::new();
        let id = t.open(1, PEER, &[VIEW], 100).unwrap();
        assert_eq!(t.resume(id, 101, WINDOW, &[VIEW]), Err(SessionError::NotSuspended));
        assert_eq!(t.suspend(99, 101), Err(SessionError::UnknownSession));
        t.suspend(id, 101).unwrap();
        assert_eq!(t.suspend(id, 102), Err(SessionError::NotActive));
        t.end(id, EndReason::UserDisconnect, 103).unwrap();
        assert_eq!(t.end(id, EndReason::UserDisconnect, 104), Err(SessionError::AlreadyEnded));
        assert_eq!(t.resume(id, 105, WINDOW, &[VIEW]), Err(SessionError::NotSuspended));
    }

    #[test]
    fn end_all_clears_the_list_and_the_indicator() {
        let mut t = SessionTable::new();
        t.open(1, PEER, &[VIEW], 100).unwrap();
        let second = t.open(2, [6u8; 16], &[VIEW], 100).unwrap();
        t.suspend(second, 101).unwrap();
        assert_eq!(t.end_all(EndReason::Shutdown, 110), vec![1, 2]);
        assert!(t.visible().is_empty());
        assert!(!t.indicator_required());
        t.forget_ended();
        assert!(t.get(1).is_none());
        assert_eq!(t.log().len(), 5);
    }

    #[test]
    fn pair_states_move_the_sessions() {
        let mut t = SessionTable::new();
        let a = t.open(1, PEER, &[VIEW], 100).unwrap();
        assert_eq!(t.on_pair_state(1, PairState::Away, 110), vec![a]);
        assert_eq!(t.get(a).unwrap().state, SessionState::Suspended { since: 110 });
        assert_eq!(t.on_pair_state(1, PairState::Away, 111), Vec::<u64>::new());
        assert_eq!(t.on_pair_state(1, PairState::Connected, 112), Vec::<u64>::new());
        assert_eq!(t.on_pair_state(1, PairState::Disconnected, 120), vec![a]);
        assert_eq!(t.get(a).unwrap().state, SessionState::Ended(EndReason::UserDisconnect));

        let b = t.open(2, [6u8; 16], &[VIEW], 130).unwrap();
        t.on_pair_state(2, PairState::Blocked, 131);
        assert_eq!(t.get(b).unwrap().state, SessionState::Ended(EndReason::Blocked));
        let c = t.open(3, [8u8; 16], &[VIEW], 140).unwrap();
        t.on_pair_state(3, PairState::NeedsReview, 141);
        assert_eq!(t.get(c).unwrap().state, SessionState::Ended(EndReason::SecurityFinding));
    }

    #[test]
    fn the_log_keeps_only_the_newest_entries() {
        let mut t = SessionTable::new();
        for pair in 0..600u64 {
            let id = t.open(pair, PEER, &[VIEW], pair).unwrap();
            t.end(id, EndReason::UserDisconnect, pair).unwrap();
        }
        assert_eq!(t.log().len(), MAX_LOG);
        assert_eq!(t.log()[0].session_id, 101);
        assert_eq!(t.log()[MAX_LOG - 1].session_id, 600);
    }

    #[test]
    fn power_cycle_reconnects_the_session_without_a_prompt() {
        // G1: link lost -> Away -> peer back -> same rights, no QR, no new grant
        let mut pair = Pairing::new(1, PEER, true, false);
        let mut t = SessionTable::new();
        let mut planner = ReconnectPlanner::new(ReconnectPolicy::default());
        let id = t.open(1, PEER, &[VIEW, KEYS], 100).unwrap();

        pair.apply(Event::LinkLost, 200).unwrap();
        t.on_pair_state(1, pair.state(), 200);
        planner.reset(200);
        assert_eq!(plan(&pair, &planner, 200, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
        planner.record_failure(200, 0);
        assert_eq!(plan(&pair, &planner, 200, WINDOW, true), Plan::Wait { until: 201 });

        pair.apply(Event::LinkRestored, 260).unwrap();
        planner.record_success();
        let back = t.resume(id, 260, WINDOW, &[VIEW, KEYS]).unwrap();
        assert_eq!(back, vec![VIEW, KEYS]);
        assert_eq!(pair.state(), PairState::Connected);
        assert!(t.indicator_required());
    }

    #[test]
    fn user_disconnect_is_final_for_pair_session_and_planner() {
        // G2: after the user disconnects nothing brings it back by itself
        let mut pair = Pairing::new(1, PEER, true, false);
        let mut t = SessionTable::new();
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());
        let id = t.open(1, PEER, &[VIEW], 100).unwrap();

        pair.apply(Event::UserDisconnect, 150).unwrap();
        t.on_pair_state(1, pair.state(), 150);
        pair.apply(Event::LinkRestored, 160).unwrap();
        t.on_pair_state(1, pair.state(), 160);

        assert_eq!(t.get(id).unwrap().state, SessionState::Ended(EndReason::UserDisconnect));
        assert_eq!(t.resume(id, 161, WINDOW, &[VIEW]), Err(SessionError::NotSuspended));
        assert!(matches!(plan(&pair, &planner, 170, WINDOW, true), Plan::Stop(_)));
    }
}
