// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Reconnect planner (G1, G2).
//!
//! * Only a pair that is **Away** with auto-reconnect on is ever retried (G2: nothing else, no
//!   timer and no error, brings a Disconnected, Blocked, Paused or NeedsReview pair back).
//! * Retries wait 1, 2, 4 ... seconds up to a cap (default 300) so a sleeping peer does not
//!   drain the battery; a little jitter, chosen by the caller, spreads retries out.
//! * A sighting of the peer (discovery) or a network change calls [`ReconnectPlanner::reset`]
//!   and the next try is immediate.
//! * Inside the resume window the attempt is `Resume`, after it `Rehandshake` (pair key, no QR).

use rld_identity::pairing::{PairState, Pairing, ReconnectKind};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReconnectPolicy {
    pub first_delay_secs: u64,
    pub max_delay_secs: u64,
    /// Largest jitter the caller may ask for, in parts per thousand of the delay.
    pub max_jitter_permille: u64,
}

impl Default for ReconnectPolicy {
    fn default() -> Self {
        ReconnectPolicy { first_delay_secs: 1, max_delay_secs: 300, max_jitter_permille: 200 }
    }
}

impl ReconnectPolicy {
    /// Wait before the next try, after `failures` failed tries in a row (0 = the first failure).
    pub fn delay(&self, failures: u32, jitter_permille: u64) -> u64 {
        let shift = failures.min(20);
        let base = self.first_delay_secs.saturating_mul(1u64 << shift).min(self.max_delay_secs);
        let jitter = jitter_permille.min(self.max_jitter_permille);
        base.saturating_add(base.saturating_mul(jitter) / 1000)
    }
}

#[derive(Debug, Clone)]
pub struct ReconnectPlanner {
    policy: ReconnectPolicy,
    failures: u32,
    next_at: u64,
}

impl ReconnectPlanner {
    pub fn new(policy: ReconnectPolicy) -> Self {
        ReconnectPlanner { policy, failures: 0, next_at: 0 }
    }

    pub fn failures(&self) -> u32 {
        self.failures
    }

    pub fn next_at(&self) -> u64 {
        self.next_at
    }

    /// A try failed: wait longer before the next one.
    pub fn record_failure(&mut self, now: u64, jitter_permille: u64) {
        let delay = self.policy.delay(self.failures, jitter_permille);
        self.failures = self.failures.saturating_add(1);
        self.next_at = now.saturating_add(delay);
    }

    /// The peer was seen again, or the network changed: try now and start the waits over.
    pub fn reset(&mut self, now: u64) {
        self.failures = 0;
        self.next_at = now;
    }

    /// A try worked.
    pub fn record_success(&mut self) {
        self.failures = 0;
        self.next_at = 0;
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StopReason {
    Paused,
    Disconnected,
    Blocked,
    NeedsReview,
    AutoReconnectOff,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Plan {
    /// Connected, nothing to do.
    Idle,
    /// Our own network is down: no tries, no battery use.
    WaitForNetwork,
    Wait { until: u64 },
    Attempt(ReconnectKind),
    Stop(StopReason),
}

/// What to do now for one pair. `network_up` comes from the operating system.
pub fn plan(
    pairing: &Pairing,
    planner: &ReconnectPlanner,
    now: u64,
    resume_window_secs: u64,
    network_up: bool,
) -> Plan {
    match pairing.state() {
        PairState::Connected => Plan::Idle,
        PairState::Paused => Plan::Stop(StopReason::Paused),
        PairState::Disconnected => Plan::Stop(StopReason::Disconnected),
        PairState::Blocked => Plan::Stop(StopReason::Blocked),
        PairState::NeedsReview => Plan::Stop(StopReason::NeedsReview),
        PairState::Away => {
            if !pairing.auto_reconnect() {
                return Plan::Stop(StopReason::AutoReconnectOff);
            }
            if !network_up {
                return Plan::WaitForNetwork;
            }
            if now < planner.next_at() {
                return Plan::Wait { until: planner.next_at() };
            }
            match pairing.reconnect_kind(now, resume_window_secs) {
                Some(kind) => Plan::Attempt(kind),
                None => Plan::Idle,
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rld_identity::pairing::Event;

    const PEER: [u8; 16] = [7u8; 16];
    const WINDOW: u64 = 600;

    fn away_pair(auto: bool) -> Pairing {
        let mut p = Pairing::new(1, PEER, auto, false);
        p.apply(Event::LinkLost, 100).unwrap();
        assert_eq!(p.state(), PairState::Away);
        p
    }

    #[test]
    fn delays_double_and_stop_at_the_cap() {
        let policy = ReconnectPolicy::default();
        let got: Vec<u64> = (0..11).map(|n| policy.delay(n, 0)).collect();
        assert_eq!(got, vec![1, 2, 4, 8, 16, 32, 64, 128, 256, 300, 300]);
        assert_eq!(policy.delay(500, 0), 300);
    }

    #[test]
    fn jitter_is_added_but_limited() {
        let policy = ReconnectPolicy::default();
        assert_eq!(policy.delay(9, 200), 360);
        assert_eq!(policy.delay(9, 999), 360);
        assert_eq!(policy.delay(9, 100), 330);
        assert_eq!(policy.delay(0, 500), 1);
    }

    #[test]
    fn connected_pair_needs_nothing() {
        let p = Pairing::new(1, PEER, true, false);
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());
        assert_eq!(plan(&p, &planner, 100, WINDOW, true), Plan::Idle);
    }

    #[test]
    fn away_pair_is_retried_with_growing_waits() {
        let p = away_pair(true);
        let mut planner = ReconnectPlanner::new(ReconnectPolicy::default());
        planner.reset(100);
        assert_eq!(plan(&p, &planner, 100, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
        planner.record_failure(100, 0);
        assert_eq!(plan(&p, &planner, 100, WINDOW, true), Plan::Wait { until: 101 });
        assert_eq!(plan(&p, &planner, 101, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
        planner.record_failure(101, 0);
        assert_eq!(plan(&p, &planner, 102, WINDOW, true), Plan::Wait { until: 103 });
        assert_eq!(planner.failures(), 2);
    }

    #[test]
    fn after_the_resume_window_the_attempt_is_a_new_handshake_without_qr() {
        let p = away_pair(true);
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());
        assert_eq!(plan(&p, &planner, 100 + WINDOW, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
        assert_eq!(
            plan(&p, &planner, 100 + WINDOW + 1, WINDOW, true),
            Plan::Attempt(ReconnectKind::Rehandshake)
        );
    }

    #[test]
    fn no_network_means_no_tries() {
        let p = away_pair(true);
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());
        assert_eq!(plan(&p, &planner, 200, WINDOW, false), Plan::WaitForNetwork);
        assert_eq!(plan(&p, &planner, 200, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
    }

    #[test]
    fn auto_reconnect_off_is_respected() {
        let p = away_pair(false);
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());
        assert_eq!(plan(&p, &planner, 200, WINDOW, true), Plan::Stop(StopReason::AutoReconnectOff));
    }

    #[test]
    fn a_sighting_of_the_peer_starts_the_waits_over() {
        let p = away_pair(true);
        let mut planner = ReconnectPlanner::new(ReconnectPolicy::default());
        for t in 0..9u64 {
            planner.record_failure(100 + t, 0);
        }
        assert_eq!(planner.next_at(), 108 + 256);
        planner.reset(500);
        assert_eq!(plan(&p, &planner, 500, WINDOW, true), Plan::Attempt(ReconnectKind::Resume));
        assert_eq!(planner.failures(), 0);
        planner.record_failure(500, 0);
        planner.record_success();
        assert_eq!(planner.failures(), 0);
        assert_eq!(planner.next_at(), 0);
    }

    #[test]
    fn only_the_user_ends_a_pair_and_nothing_else_brings_it_back() {
        let planner = ReconnectPlanner::new(ReconnectPolicy::default());

        let mut gone = Pairing::new(1, PEER, true, false);
        gone.apply(Event::UserDisconnect, 100).unwrap();
        gone.apply(Event::LinkRestored, 110).unwrap();
        assert_eq!(plan(&gone, &planner, 200, WINDOW, true), Plan::Stop(StopReason::Disconnected));

        let mut blocked = Pairing::new(2, PEER, true, false);
        blocked.apply(Event::UserBlock, 100).unwrap();
        assert_eq!(plan(&blocked, &planner, 200, WINDOW, true), Plan::Stop(StopReason::Blocked));

        let mut paused = Pairing::new(3, PEER, true, false);
        paused.apply(Event::UserPause, 100).unwrap();
        assert_eq!(plan(&paused, &planner, 200, WINDOW, true), Plan::Stop(StopReason::Paused));

        let mut review = Pairing::new(4, PEER, true, false);
        review.apply(Event::SecurityFinding, 100).unwrap();
        assert_eq!(plan(&review, &planner, 200, WINDOW, true), Plan::Stop(StopReason::NeedsReview));
    }
}
