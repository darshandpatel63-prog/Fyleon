// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Device network rules (docs/v3/21 Round 6, docs/v3/22).
//!
//! * The roster lives on the devices, never on a server.
//! * A new device joins only when an existing approved admin device signs its
//!   membership certificate (a stolen account password alone is not enough).
//! * "Linked" grants nothing: permissions are separate (`rld-permissions`).
//! * Plan limits: Free 5, Premium 11, Premium+ 18, Ultra unlimited ("25+ (Unlimited)").
//!   Ultra asks the user, on their own device, at the 101st device.
//! Time is always passed in as `now` (seconds). No cryptography is implemented here.

use rld_identity::{DeviceId, SignatureVerifier};
use std::collections::BTreeMap;

pub const REQUEST_TTL_SECS: u64 = 600;
pub const DEFAULT_ULTRA_CEILING: usize = 100;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Plan {
    Free,
    Premium,
    PremiumPlus,
    UltraPremiumPlus,
}

impl Plan {
    /// `None` means no plan cap (Ultra).
    pub fn device_limit(self) -> Option<usize> {
        match self {
            Plan::Free => Some(5),
            Plan::Premium => Some(11),
            Plan::PremiumPlus => Some(18),
            Plan::UltraPremiumPlus => None,
        }
    }

    /// Text shown on the plan card.
    pub fn limit_label(self) -> String {
        match self.device_limit() {
            Some(n) => n.to_string(),
            None => "25+ (Unlimited)".to_string(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MemberStatus {
    Approved,
    Paused,
    Removed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Member {
    pub status: MemberStatus,
    pub seq: u64,
    pub is_admin: bool,
    pub link_blocked: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MembershipCert {
    pub device: DeviceId,
    pub issuer: DeviceId,
    pub serial: u64,
    pub signature: Vec<u8>,
}

impl MembershipCert {
    /// The exact bytes that are signed.
    pub fn signing_bytes(&self) -> Vec<u8> {
        let mut v: Vec<u8> = b"RLD-MEMBER-v1".to_vec();
        v.extend_from_slice(&self.device);
        v.extend_from_slice(&self.issuer);
        v.extend_from_slice(&self.serial.to_be_bytes());
        v
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum JoinError {
    AlreadyMember,
    AlreadyPending,
    NotAdmin,
    WrongIssuer,
    NoPendingRequest,
    RequestExpired,
    BadCertificate,
    LimitReached { limit: usize },
    /// Ultra only: the user must give permission on their own device.
    NeedsConsent { device_number: usize },
    UnknownDevice,
    LastAdmin,
    NotPaused,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConsentScope {
    ThisOne,
    PlusN(usize),
    AllUntilOff,
}

pub struct Roster<V: SignatureVerifier> {
    verifier: V,
    members: BTreeMap<DeviceId, Member>,
    requests: BTreeMap<DeviceId, u64>,
    next_seq: u64,
    auto_link: bool,
    ceiling: usize,
    extra_left: usize,
    all_until_off: bool,
}

impl<V: SignatureVerifier> Roster<V> {
    /// The first device of the account creates the roster and is its admin.
    pub fn new(verifier: V, first: DeviceId) -> Self {
        let mut members: BTreeMap<DeviceId, Member> = BTreeMap::new();
        members.insert(
            first,
            Member { status: MemberStatus::Approved, seq: 0, is_admin: true, link_blocked: false },
        );
        Roster {
            verifier,
            members,
            requests: BTreeMap::new(),
            next_seq: 1,
            auto_link: true,
            ceiling: DEFAULT_ULTRA_CEILING,
            extra_left: 0,
            all_until_off: false,
        }
    }

    pub fn approved_count(&self) -> usize {
        self.members.values().filter(|m| m.status == MemberStatus::Approved).count()
    }

    pub fn member(&self, id: &DeviceId) -> Option<&Member> {
        self.members.get(id)
    }

    /// A signed-in device asks to join. Always starts as a pending request.
    pub fn request_join(&mut self, device: DeviceId, now: u64) -> Result<(), JoinError> {
        self.requests.retain(|_, expires| *expires > now);
        if let Some(m) = self.members.get(&device) {
            if m.status == MemberStatus::Approved || m.status == MemberStatus::Paused {
                return Err(JoinError::AlreadyMember);
            }
        }
        if self.requests.contains_key(&device) {
            return Err(JoinError::AlreadyPending);
        }
        self.requests.insert(device, now.saturating_add(REQUEST_TTL_SECS));
        Ok(())
    }

    pub fn refuse(&mut self, device: &DeviceId) {
        self.requests.remove(device);
    }

    fn check_capacity(&self, plan: Plan) -> Result<(), JoinError> {
        let count = self.approved_count();
        match plan.device_limit() {
            Some(limit) => {
                if count >= limit {
                    Err(JoinError::LimitReached { limit })
                } else {
                    Ok(())
                }
            }
            None => {
                if self.all_until_off || count < self.ceiling || self.extra_left > 0 {
                    Ok(())
                } else {
                    Err(JoinError::NeedsConsent { device_number: count + 1 })
                }
            }
        }
    }

    /// An approved admin device signs the new device's certificate.
    pub fn approve(
        &mut self,
        plan: Plan,
        approver: &DeviceId,
        cert: &MembershipCert,
        now: u64,
    ) -> Result<(), JoinError> {
        match self.members.get(approver) {
            Some(m) if m.status == MemberStatus::Approved && m.is_admin => {}
            _ => return Err(JoinError::NotAdmin),
        }
        if cert.issuer != *approver {
            return Err(JoinError::WrongIssuer);
        }
        let expires = match self.requests.get(&cert.device) {
            Some(e) => *e,
            None => return Err(JoinError::NoPendingRequest),
        };
        if now >= expires {
            self.requests.remove(&cert.device);
            return Err(JoinError::RequestExpired);
        }
        if !self.verifier.verify(&cert.issuer, &cert.signing_bytes(), &cert.signature) {
            return Err(JoinError::BadCertificate);
        }
        self.check_capacity(plan)?;
        let count = self.approved_count();
        if plan.device_limit().is_none() && !self.all_until_off && count >= self.ceiling && self.extra_left > 0 {
            self.extra_left -= 1;
        }
        self.requests.remove(&cert.device);
        let seq = self.next_seq;
        self.next_seq += 1;
        self.members.insert(
            cert.device,
            Member { status: MemberStatus::Approved, seq, is_admin: false, link_blocked: false },
        );
        Ok(())
    }

    /// The user's permission, given on their own device, for devices beyond the ceiling.
    pub fn grant_consent(&mut self, scope: ConsentScope) {
        match scope {
            ConsentScope::ThisOne => self.extra_left += 1,
            ConsentScope::PlusN(n) => self.extra_left += n,
            ConsentScope::AllUntilOff => self.all_until_off = true,
        }
    }

    pub fn revoke_consent(&mut self) {
        self.extra_left = 0;
        self.all_until_off = false;
    }

    pub fn remove(&mut self, admin: &DeviceId, target: &DeviceId) -> Result<(), JoinError> {
        match self.members.get(admin) {
            Some(m) if m.status == MemberStatus::Approved && m.is_admin => {}
            _ => return Err(JoinError::NotAdmin),
        }
        let target_is_admin = match self.members.get(target) {
            Some(t) => t.is_admin,
            None => return Err(JoinError::UnknownDevice),
        };
        let admin_count = self
            .members
            .values()
            .filter(|m| m.is_admin && m.status == MemberStatus::Approved)
            .count();
        if target_is_admin && admin_count <= 1 {
            return Err(JoinError::LastAdmin);
        }
        if let Some(t) = self.members.get_mut(target) {
            t.status = MemberStatus::Removed;
            t.is_admin = false;
        }
        Ok(())
    }

    /// Plan changed. Devices above the new limit are Paused (never deleted);
    /// the oldest devices stay active. Returns the paused ids.
    pub fn apply_plan(&mut self, plan: Plan) -> Vec<DeviceId> {
        let limit = match plan.device_limit() {
            Some(l) => l,
            None => return Vec::new(),
        };
        let mut approved: Vec<(u64, DeviceId)> = self
            .members
            .iter()
            .filter(|(_, m)| m.status == MemberStatus::Approved)
            .map(|(d, m)| (m.seq, *d))
            .collect();
        approved.sort();
        let mut paused: Vec<DeviceId> = Vec::new();
        for (_, d) in approved.iter().skip(limit) {
            paused.push(*d);
        }
        for d in &paused {
            if let Some(m) = self.members.get_mut(d) {
                m.status = MemberStatus::Paused;
            }
        }
        paused
    }

    pub fn pause(&mut self, id: &DeviceId) {
        if let Some(m) = self.members.get_mut(id) {
            if m.status == MemberStatus::Approved {
                m.status = MemberStatus::Paused;
            }
        }
    }

    pub fn resume(&mut self, plan: Plan, id: &DeviceId) -> Result<(), JoinError> {
        match self.members.get(id) {
            Some(m) if m.status == MemberStatus::Paused => {}
            _ => return Err(JoinError::NotPaused),
        }
        self.check_capacity(plan)?;
        if let Some(m) = self.members.get_mut(id) {
            m.status = MemberStatus::Approved;
        }
        Ok(())
    }

    pub fn set_auto_link(&mut self, on: bool) {
        self.auto_link = on;
    }

    pub fn set_link_blocked(&mut self, id: &DeviceId, blocked: bool) {
        if let Some(m) = self.members.get_mut(id) {
            m.link_blocked = blocked;
        }
    }

    /// Two devices are "Linked" automatically when both are approved and neither
    /// is excluded. Linking itself grants NO permission.
    pub fn are_linked(&self, a: &DeviceId, b: &DeviceId) -> bool {
        if a == b || !self.auto_link {
            return false;
        }
        let ok = |m: &Member| m.status == MemberStatus::Approved && !m.link_blocked;
        match (self.members.get(a), self.members.get(b)) {
            (Some(ma), Some(mb)) => ok(ma) && ok(mb),
            _ => false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GateError {
    RateLimited,
    DeviceBlocked,
}

/// Limits join-request spam (prompt bombing, docs/v3/21 T-45).
#[derive(Debug, Clone)]
pub struct RequestGate {
    max_per_hour: usize,
    max_refusals: u32,
    block_secs: u64,
    window: Vec<u64>,
    refusals: BTreeMap<DeviceId, u32>,
    blocked_until: BTreeMap<DeviceId, u64>,
}

impl RequestGate {
    pub fn new(max_per_hour: usize, max_refusals: u32, block_secs: u64) -> Self {
        RequestGate {
            max_per_hour,
            max_refusals,
            block_secs,
            window: Vec::new(),
            refusals: BTreeMap::new(),
            blocked_until: BTreeMap::new(),
        }
    }

    pub fn check(&mut self, device: &DeviceId, now: u64) -> Result<(), GateError> {
        self.window.retain(|t| now.saturating_sub(*t) < 3600);
        if let Some(until) = self.blocked_until.get(device) {
            if *until > now {
                return Err(GateError::DeviceBlocked);
            }
        }
        if self.window.len() >= self.max_per_hour {
            return Err(GateError::RateLimited);
        }
        self.window.push(now);
        Ok(())
    }

    pub fn record_refusal(&mut self, device: DeviceId, now: u64) {
        let count = {
            let c = self.refusals.entry(device).or_insert(0);
            *c += 1;
            *c
        };
        if count >= self.max_refusals {
            self.blocked_until.insert(device, now.saturating_add(self.block_secs));
            self.refusals.remove(&device);
        }
    }
}

/// With many devices only a few encrypted channels stay live; the rest are
/// opened on demand. Picks the most recently used devices.
pub fn plan_live_links(candidates: &[(DeviceId, u64)], max_live: usize) -> Vec<DeviceId> {
    let mut v: Vec<(DeviceId, u64)> = candidates.to_vec();
    v.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    v.into_iter().take(max_live).map(|(d, _)| d).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use rld_permissions::{Capability, DevicePermissions};

    const A: DeviceId = [1u8; 16];

    // TEST-ONLY signature double (not secure).
    fn fnv(data: &[u8]) -> Vec<u8> {
        let mut out = vec![0u8; 32];
        for lane in 0..4u64 {
            let mut h: u64 = 0xcbf2_9ce4_8422_2325 ^ lane.wrapping_mul(0x9e37_79b9_7f4a_7c15);
            for b in data {
                h ^= *b as u64;
                h = h.wrapping_mul(0x0000_0100_0000_01b3);
            }
            let start = (lane as usize) * 8;
            out[start..start + 8].copy_from_slice(&h.to_be_bytes());
        }
        out
    }

    fn test_sign(signer: &DeviceId, msg: &[u8]) -> Vec<u8> {
        let mut m = signer.to_vec();
        m.extend_from_slice(msg);
        fnv(&m)
    }

    struct TestVerifier;

    impl SignatureVerifier for TestVerifier {
        fn verify(&self, signer: &DeviceId, message: &[u8], signature: &[u8]) -> bool {
            test_sign(signer, message) == signature
        }
    }

    fn dev(i: u16) -> DeviceId {
        let mut d = [0u8; 16];
        d[0] = (i % 256) as u8;
        d[1] = (i / 256) as u8;
        d
    }

    fn cert(device: DeviceId, issuer: DeviceId, serial: u64) -> MembershipCert {
        let mut c = MembershipCert { device, issuer, serial, signature: Vec::new() };
        c.signature = test_sign(&issuer, &c.signing_bytes());
        c
    }

    fn join(r: &mut Roster<TestVerifier>, plan: Plan, device: DeviceId, now: u64) {
        r.request_join(device, now).unwrap();
        let c = cert(device, A, 1);
        r.approve(plan, &A, &c, now).unwrap();
    }

    fn fill(plan: Plan, total: u16) -> Roster<TestVerifier> {
        let mut r = Roster::new(TestVerifier, A);
        for i in 2..=total {
            join(&mut r, plan, dev(i), 0);
        }
        r
    }

    fn try_add(r: &mut Roster<TestVerifier>, plan: Plan, device: DeviceId, now: u64) -> Result<(), JoinError> {
        r.request_join(device, now).unwrap();
        let c = cert(device, A, 1);
        r.approve(plan, &A, &c, now + 1)
    }

    #[test]
    fn plan_limits_and_label() {
        assert_eq!(Plan::Free.device_limit(), Some(5));
        assert_eq!(Plan::Premium.device_limit(), Some(11));
        assert_eq!(Plan::PremiumPlus.device_limit(), Some(18));
        assert_eq!(Plan::UltraPremiumPlus.device_limit(), None);
        assert_eq!(Plan::Free.limit_label(), "5");
        assert_eq!(Plan::UltraPremiumPlus.limit_label(), "25+ (Unlimited)");
    }

    #[test]
    fn first_device_is_admin() {
        let r = Roster::new(TestVerifier, A);
        assert_eq!(r.approved_count(), 1);
        assert!(r.member(&A).unwrap().is_admin);
    }

    #[test]
    fn join_flow_and_rejections() {
        let mut r = Roster::new(TestVerifier, A);
        let b = dev(2);
        assert_eq!(r.approve(Plan::Free, &A, &cert(b, A, 1), 0), Err(JoinError::NoPendingRequest));
        r.request_join(b, 0).unwrap();
        assert_eq!(r.request_join(b, 1), Err(JoinError::AlreadyPending));
        let stranger = dev(9);
        assert_eq!(r.approve(Plan::Free, &stranger, &cert(b, stranger, 1), 1), Err(JoinError::NotAdmin));
        assert_eq!(r.approve(Plan::Free, &A, &cert(b, dev(7), 1), 1), Err(JoinError::WrongIssuer));
        let mut bad = cert(b, A, 1);
        bad.signature = vec![0u8; 32];
        assert_eq!(r.approve(Plan::Free, &A, &bad, 1), Err(JoinError::BadCertificate));
        assert_eq!(r.approve(Plan::Free, &A, &cert(b, A, 1), 600), Err(JoinError::RequestExpired));
        r.request_join(b, 1000).unwrap();
        assert_eq!(r.approve(Plan::Free, &A, &cert(b, A, 1), 1001), Ok(()));
        assert_eq!(r.member(&b).unwrap().status, MemberStatus::Approved);
        assert_eq!(r.request_join(b, 1002), Err(JoinError::AlreadyMember));
        assert_eq!(r.approve(Plan::Free, &A, &cert(b, A, 1), 1003), Err(JoinError::NoPendingRequest));
    }

    #[test]
    fn fixed_plan_limits_are_enforced() {
        let cases = [(Plan::Free, 5u16), (Plan::Premium, 11), (Plan::PremiumPlus, 18)];
        for (plan, limit) in cases {
            let mut r = fill(plan, limit);
            assert_eq!(r.approved_count(), limit as usize);
            assert_eq!(
                try_add(&mut r, plan, dev(500), 0),
                Err(JoinError::LimitReached { limit: limit as usize })
            );
        }
    }

    #[test]
    fn ultra_asks_at_the_101st_device_on_the_users_own_device() {
        let plan = Plan::UltraPremiumPlus;
        let mut r = fill(plan, 100);
        assert_eq!(r.approved_count(), 100);
        assert_eq!(try_add(&mut r, plan, dev(1001), 0), Err(JoinError::NeedsConsent { device_number: 101 }));
        r.grant_consent(ConsentScope::ThisOne);
        assert_eq!(r.approve(plan, &A, &cert(dev(1001), A, 1), 2), Ok(()));
        assert_eq!(r.approved_count(), 101);

        assert_eq!(try_add(&mut r, plan, dev(1002), 3), Err(JoinError::NeedsConsent { device_number: 102 }));
        r.grant_consent(ConsentScope::PlusN(3)); // one is used by the 102nd, two remain
        assert_eq!(r.approve(plan, &A, &cert(dev(1002), A, 1), 5), Ok(()));
        assert_eq!(r.approved_count(), 102);
        join(&mut r, plan, dev(1003), 10);
        join(&mut r, plan, dev(1004), 10);
        assert_eq!(r.approved_count(), 104);

        assert_eq!(try_add(&mut r, plan, dev(1005), 20), Err(JoinError::NeedsConsent { device_number: 105 }));
        r.grant_consent(ConsentScope::AllUntilOff);
        assert_eq!(r.approve(plan, &A, &cert(dev(1005), A, 1), 22), Ok(()));
        join(&mut r, plan, dev(1006), 30);
        assert_eq!(r.approved_count(), 106);

        r.revoke_consent();
        assert_eq!(try_add(&mut r, plan, dev(1007), 40), Err(JoinError::NeedsConsent { device_number: 107 }));
    }

    #[test]
    fn lower_plans_cannot_be_raised_by_consent() {
        let mut r = fill(Plan::Free, 5);
        r.grant_consent(ConsentScope::AllUntilOff);
        assert_eq!(try_add(&mut r, Plan::Free, dev(600), 0), Err(JoinError::LimitReached { limit: 5 }));
    }

    #[test]
    fn downgrade_pauses_newest_and_resume_needs_room() {
        let mut r = fill(Plan::UltraPremiumPlus, 8);
        let paused = r.apply_plan(Plan::Free);
        assert_eq!(paused, vec![dev(6), dev(7), dev(8)]);
        assert_eq!(r.approved_count(), 5);
        assert_eq!(r.member(&A).unwrap().status, MemberStatus::Approved);
        assert_eq!(r.resume(Plan::Free, &dev(6)), Err(JoinError::LimitReached { limit: 5 }));
        r.pause(&dev(5));
        assert_eq!(r.resume(Plan::Free, &dev(6)), Ok(()));
        assert_eq!(r.member(&dev(6)).unwrap().status, MemberStatus::Approved);
        assert!(r.apply_plan(Plan::UltraPremiumPlus).is_empty());
        assert_eq!(r.resume(Plan::Free, &dev(2)), Err(JoinError::NotPaused));
    }

    #[test]
    fn auto_link_rules_and_zero_permissions() {
        let mut r = Roster::new(TestVerifier, A);
        let b = dev(2);
        let c = dev(3);
        join(&mut r, Plan::Free, b, 0);
        assert!(r.are_linked(&A, &b));
        assert!(!r.are_linked(&A, &c)); // unknown
        r.request_join(c, 0).unwrap();
        assert!(!r.are_linked(&A, &c)); // pending
        r.set_link_blocked(&b, true);
        assert!(!r.are_linked(&A, &b)); // per-device switch
        r.set_link_blocked(&b, false);
        r.set_auto_link(false);
        assert!(!r.are_linked(&A, &b)); // global switch
        r.set_auto_link(true);
        assert!(!r.are_linked(&A, &A));

        // Linked is not trusted: a fresh permission set denies everything.
        let perms = DevicePermissions::new();
        for cap in Capability::ALL {
            assert!(!perms.allowed(*cap, 0));
        }
    }

    #[test]
    fn remove_and_last_admin() {
        let mut r = Roster::new(TestVerifier, A);
        let b = dev(2);
        join(&mut r, Plan::Free, b, 0);
        assert_eq!(r.remove(&A, &A), Err(JoinError::LastAdmin));
        assert_eq!(r.remove(&b, &A), Err(JoinError::NotAdmin));
        assert_eq!(r.remove(&A, &dev(99)), Err(JoinError::UnknownDevice));
        assert_eq!(r.remove(&A, &b), Ok(()));
        assert!(!r.are_linked(&A, &b));
        join(&mut r, Plan::Free, b, 100); // must be approved again
        assert!(r.are_linked(&A, &b));
    }

    #[test]
    fn request_gate_rate_limit_and_refusal_block() {
        let mut g = RequestGate::new(3, 3, 100);
        for t in 0..3u64 {
            assert_eq!(g.check(&dev(2), t), Ok(()));
        }
        assert_eq!(g.check(&dev(2), 3), Err(GateError::RateLimited));
        assert_eq!(g.check(&dev(2), 3700), Ok(()));

        let mut g2 = RequestGate::new(10, 3, 100);
        for t in 0..3u64 {
            g2.record_refusal(dev(5), t);
        }
        assert_eq!(g2.check(&dev(5), 50), Err(GateError::DeviceBlocked));
        assert_eq!(g2.check(&dev(5), 200), Ok(()));
    }

    #[test]
    fn live_links_pick_most_recent() {
        let c = vec![(dev(1), 5u64), (dev(2), 9), (dev(3), 9), (dev(4), 1)];
        assert_eq!(plan_live_links(&c, 2), vec![dev(2), dev(3)]);
        assert_eq!(plan_live_links(&c, 10).len(), 4);
    }
}
