// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Single-use, short-lived invitations and a brute-force limiter
//! (docs/v2/05). Only the HASH of an invite secret is stored.

use crate::Hasher256;
use std::collections::BTreeMap;

pub const MAX_INVITE_TTL_SECS: u64 = 300;
pub const MIN_SECRET_LEN: usize = 16;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum IssueError {
    BadTtl,
    WeakSecret,
    AlreadyIssued,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RedeemError {
    Unknown,
    Expired,
    AlreadyUsed,
}

pub struct InviteStore<H: Hasher256> {
    hasher: H,
    live: BTreeMap<[u8; 32], u64>,
    used: BTreeMap<[u8; 32], u64>,
}

impl<H: Hasher256> InviteStore<H> {
    pub fn new(hasher: H) -> Self {
        InviteStore { hasher, live: BTreeMap::new(), used: BTreeMap::new() }
    }

    pub fn issue(&mut self, secret: &[u8], now: u64, ttl_secs: u64) -> Result<(), IssueError> {
        if ttl_secs == 0 || ttl_secs > MAX_INVITE_TTL_SECS {
            return Err(IssueError::BadTtl);
        }
        if secret.len() < MIN_SECRET_LEN {
            return Err(IssueError::WeakSecret);
        }
        let h = self.hasher.hash(secret);
        if self.live.contains_key(&h) || self.used.contains_key(&h) {
            return Err(IssueError::AlreadyIssued);
        }
        self.live.insert(h, now.saturating_add(ttl_secs));
        Ok(())
    }

    /// Redeem exactly once. A used or expired invite can never be redeemed again.
    pub fn redeem(&mut self, secret: &[u8], now: u64) -> Result<(), RedeemError> {
        let h = self.hasher.hash(secret);
        if self.used.contains_key(&h) {
            return Err(RedeemError::AlreadyUsed);
        }
        match self.live.remove(&h) {
            None => Err(RedeemError::Unknown),
            Some(expires_at) => {
                self.used.insert(h, expires_at);
                if now > expires_at {
                    Err(RedeemError::Expired)
                } else {
                    Ok(())
                }
            }
        }
    }

    /// Forget invites that are already past expiry (they stay rejected as Unknown).
    pub fn purge(&mut self, now: u64) {
        self.live.retain(|_, expires_at| *expires_at >= now);
        self.used.retain(|_, expires_at| *expires_at >= now);
    }

    pub fn live_count(&self) -> usize {
        self.live.len()
    }
}

/// Locks after too many failures (short codes, docs/v2/05 "Brute force").
#[derive(Debug, Clone)]
pub struct AttemptLimiter {
    max_failures: u32,
    lockout_secs: u64,
    failures: u32,
    locked_until: u64,
}

impl AttemptLimiter {
    pub fn new(max_failures: u32, lockout_secs: u64) -> Self {
        AttemptLimiter { max_failures, lockout_secs, failures: 0, locked_until: 0 }
    }

    pub fn allow(&self, now: u64) -> bool {
        now >= self.locked_until
    }

    pub fn record_failure(&mut self, now: u64) {
        if now < self.locked_until {
            return;
        }
        self.failures += 1;
        if self.failures >= self.max_failures {
            self.locked_until = now.saturating_add(self.lockout_secs);
            self.failures = 0;
        }
    }

    pub fn record_success(&mut self) {
        self.failures = 0;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TestHasher;

    #[test]
    fn single_use_and_expiry() {
        let mut s = InviteStore::new(TestHasher);
        let secret = b"0123456789abcdef";
        s.issue(secret, 100, 300).unwrap();
        assert_eq!(s.redeem(secret, 150), Ok(()));
        assert_eq!(s.redeem(secret, 151), Err(RedeemError::AlreadyUsed));

        let second = b"fedcba9876543210";
        s.issue(second, 100, 60).unwrap();
        assert_eq!(s.redeem(second, 161), Err(RedeemError::Expired));
        assert_eq!(s.redeem(second, 120), Err(RedeemError::AlreadyUsed)); // an expired invite stays dead
        assert_eq!(s.redeem(b"never-issued-secret", 1), Err(RedeemError::Unknown));
    }

    #[test]
    fn rejects_bad_inputs() {
        let mut s = InviteStore::new(TestHasher);
        assert_eq!(s.issue(b"0123456789abcdef", 0, 0), Err(IssueError::BadTtl));
        assert_eq!(s.issue(b"0123456789abcdef", 0, 301), Err(IssueError::BadTtl));
        assert_eq!(s.issue(b"short", 0, 60), Err(IssueError::WeakSecret));
        s.issue(b"0123456789abcdef", 0, 60).unwrap();
        assert_eq!(s.issue(b"0123456789abcdef", 0, 60), Err(IssueError::AlreadyIssued));
    }

    #[test]
    fn purge_removes_old_entries() {
        let mut s = InviteStore::new(TestHasher);
        s.issue(b"0123456789abcdef", 0, 10).unwrap();
        assert_eq!(s.live_count(), 1);
        s.purge(11);
        assert_eq!(s.live_count(), 0);
        assert_eq!(s.redeem(b"0123456789abcdef", 12), Err(RedeemError::Unknown));
    }

    #[test]
    fn limiter_locks_then_recovers() {
        let mut l = AttemptLimiter::new(3, 60);
        for t in 0..3u64 {
            assert!(l.allow(t));
            l.record_failure(t);
        }
        assert!(!l.allow(3));
        assert!(l.allow(62));
        l.record_failure(62);
        l.record_success();
        l.record_failure(63);
        l.record_failure(64);
        assert!(l.allow(65)); // success reset the counter, only 2 failures since
    }
}
