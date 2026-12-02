// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Plan limits, lease validity and the vault state machine (docs/v3/05, docs/v3/08).
//!
//! No cryptography: signature checking is injected and the four layer results are
//! inputs. Time is always passed in. Security features are never limited by plan.

use rld_identity::{DeviceId, SignatureVerifier};
use rld_network::Plan;

pub const GB: u64 = 1024 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AdLevel {
    All,
    Reduced,
    None,
}

/// `None` in an `Option` field means unlimited.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PlanLimits {
    pub devices: Option<usize>,
    pub sessions: usize,
    pub max_height: u32,
    pub max_fps: u32,
    pub clipboard_items: Option<usize>,
    pub clipboard_ttl_secs: u64,
    pub clipboard_pins: Option<usize>,
    pub max_file_bytes: Option<u64>,
    pub policy_apps: Option<usize>,
    pub game_profiles: Option<usize>,
    pub guests_per_week: Option<u32>,
    pub notification_apps: Option<usize>,
    pub themes: Option<usize>,
    pub ads: AdLevel,
}

/// The Round 4 matrix. The owner can change these values later from Remote Config.
pub fn limits_for(plan: Plan) -> PlanLimits {
    match plan {
        Plan::Free => PlanLimits {
            devices: Some(5),
            sessions: 2,
            max_height: 1080,
            max_fps: 30,
            clipboard_items: Some(21),
            clipboard_ttl_secs: 3600,
            clipboard_pins: Some(0),
            max_file_bytes: Some(2 * GB),
            policy_apps: Some(5),
            game_profiles: Some(3),
            guests_per_week: Some(1),
            notification_apps: Some(1),
            themes: Some(4),
            ads: AdLevel::All,
        },
        Plan::Premium => PlanLimits {
            devices: Some(11),
            sessions: 4,
            max_height: 1080,
            max_fps: 60,
            clipboard_items: Some(100),
            clipboard_ttl_secs: 86_400,
            clipboard_pins: Some(5),
            max_file_bytes: None,
            policy_apps: Some(20),
            game_profiles: Some(8),
            guests_per_week: Some(7),
            notification_apps: Some(5),
            themes: None,
            ads: AdLevel::Reduced,
        },
        Plan::PremiumPlus => PlanLimits {
            devices: Some(18),
            sessions: 8,
            max_height: 1440,
            max_fps: 60,
            clipboard_items: Some(300),
            clipboard_ttl_secs: 86_400,
            clipboard_pins: Some(20),
            max_file_bytes: None,
            policy_apps: None,
            game_profiles: None,
            guests_per_week: None,
            notification_apps: None,
            themes: None,
            ads: AdLevel::None,
        },
        Plan::UltraPremiumPlus => PlanLimits {
            devices: None,
            sessions: 16,
            max_height: 2160,
            max_fps: 120,
            clipboard_items: None,
            clipboard_ttl_secs: 86_400,
            clipboard_pins: None,
            max_file_bytes: None,
            policy_apps: None,
            game_profiles: None,
            guests_per_week: None,
            notification_apps: None,
            themes: None,
            ads: AdLevel::None,
        },
    }
}

/// While the premium switch is OFF, or the vault is closed, everyone is on Free.
pub fn effective_plan(premium_enabled: bool, vault_open: bool, lease_plan: Plan) -> Plan {
    if premium_enabled && vault_open {
        lease_plan
    } else {
        Plan::Free
    }
}

/// A wall clock set backwards cannot extend a lease; set forwards it only shortens it.
pub fn trusted_now(last_server_time: u64, elapsed_since_sync_secs: u64, wall_now: u64) -> u64 {
    wall_now.max(last_server_time.saturating_add(elapsed_since_sync_secs))
}

fn plan_code(plan: Plan) -> u8 {
    match plan {
        Plan::Free => 0,
        Plan::Premium => 1,
        Plan::PremiumPlus => 2,
        Plan::UltraPremiumPlus => 3,
    }
}

/// A server-signed, device-bound, time-limited statement of the account's plan.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Lease {
    pub plan: Plan,
    pub not_before: u64,
    pub not_after: u64,
    pub device: DeviceId,
    pub nonce: [u8; 16],
    pub key_id: DeviceId,
    pub signature: Vec<u8>,
}

impl Lease {
    pub fn signing_bytes(&self) -> Vec<u8> {
        let mut v: Vec<u8> = b"RLD-LEASE-v1".to_vec();
        v.push(plan_code(self.plan));
        v.extend_from_slice(&self.not_before.to_be_bytes());
        v.extend_from_slice(&self.not_after.to_be_bytes());
        v.extend_from_slice(&self.device);
        v.extend_from_slice(&self.nonce);
        v
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LeaseError {
    WrongDevice,
    BadSignature,
    NotYetValid,
    Expired,
}

/// Returns the plan the lease grants right now. `now` should come from `trusted_now`.
/// Offline devices get a grace period after expiry (default 72 hours, set by the owner).
pub fn check_lease<V: SignatureVerifier>(
    verifier: &V,
    lease: &Lease,
    this_device: &DeviceId,
    now: u64,
    offline: bool,
    grace_secs: u64,
) -> Result<Plan, LeaseError> {
    if lease.device != *this_device {
        return Err(LeaseError::WrongDevice);
    }
    if !verifier.verify(&lease.key_id, &lease.signing_bytes(), &lease.signature) {
        return Err(LeaseError::BadSignature);
    }
    if now < lease.not_before {
        return Err(LeaseError::NotYetValid);
    }
    if now < lease.not_after {
        return Ok(lease.plan);
    }
    if offline && now < lease.not_after.saturating_add(grace_secs) {
        return Ok(lease.plan);
    }
    Err(LeaseError::Expired)
}

/// The four independent layers, in the only order they can be passed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Layer {
    Number,
    BiometricA,
    EquationAndBiometricB,
    Pattern,
}

impl Layer {
    fn index(self) -> u8 {
        match self {
            Layer::Number => 1,
            Layer::BiometricA => 2,
            Layer::EquationAndBiometricB => 3,
            Layer::Pattern => 4,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VaultState {
    Closed,
    Opening(u8),
    Open,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VaultError {
    PremiumOff,
    Locked,
    AlreadyOpen,
    OutOfOrder,
    LayerFailed,
}

pub struct Vault {
    premium_enabled: bool,
    max_failures: u32,
    lockout_secs: u64,
    passed: u8,
    failures: u32,
    locked_until: u64,
    open: bool,
}

impl Vault {
    pub fn new(premium_enabled: bool, max_failures: u32, lockout_secs: u64) -> Self {
        Vault { premium_enabled, max_failures, lockout_secs, passed: 0, failures: 0, locked_until: 0, open: false }
    }

    pub fn is_open(&self) -> bool {
        self.open
    }

    pub fn layers_passed(&self) -> u8 {
        self.passed
    }

    /// Report the result of one layer. Layers must come in order; a skipped layer or a
    /// failed one resets progress and counts toward the lockout.
    pub fn submit(&mut self, layer: Layer, ok: bool, now: u64) -> Result<VaultState, VaultError> {
        if !self.premium_enabled {
            return Err(VaultError::PremiumOff);
        }
        if now < self.locked_until {
            return Err(VaultError::Locked);
        }
        if self.open {
            return Err(VaultError::AlreadyOpen);
        }
        let out_of_order = layer.index() != self.passed + 1;
        if out_of_order || !ok {
            self.fail(now);
            return Err(if out_of_order { VaultError::OutOfOrder } else { VaultError::LayerFailed });
        }
        self.passed += 1;
        if self.passed == 4 {
            self.open = true;
            self.failures = 0;
            return Ok(VaultState::Open);
        }
        Ok(VaultState::Opening(self.passed))
    }

    fn fail(&mut self, now: u64) {
        self.passed = 0;
        self.failures += 1;
        if self.failures >= self.max_failures {
            self.locked_until = now.saturating_add(self.lockout_secs);
            self.failures = 0;
        }
    }

    /// Expiry, sign-out or a tamper signal: close and forget progress (keys are zeroised by the caller).
    pub fn close(&mut self) {
        self.open = false;
        self.passed = 0;
    }

    /// Call regularly: the vault closes by itself when the lease is no longer valid.
    pub fn tick(&mut self, lease_valid: bool) {
        if self.open && !lease_valid {
            self.close();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const D1: DeviceId = [1u8; 16];
    const D2: DeviceId = [2u8; 16];
    const KEY: DeviceId = [9u8; 16];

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

    fn lease(plan: Plan, not_before: u64, not_after: u64, device: DeviceId) -> Lease {
        let mut l = Lease { plan, not_before, not_after, device, nonce: [7u8; 16], key_id: KEY, signature: Vec::new() };
        l.signature = test_sign(&KEY, &l.signing_bytes());
        l
    }

    const ALL_PLANS: [Plan; 4] = [Plan::Free, Plan::Premium, Plan::PremiumPlus, Plan::UltraPremiumPlus];

    fn unlimited_u128<T: Into<u128>>(v: Option<T>) -> u128 {
        match v {
            Some(x) => x.into(),
            None => u128::MAX,
        }
    }

    #[test]
    fn round4_matrix_key_numbers() {
        let devices: Vec<Option<usize>> = ALL_PLANS.iter().map(|p| limits_for(*p).devices).collect();
        assert_eq!(devices, vec![Some(5), Some(11), Some(18), None]);
        let sessions: Vec<usize> = ALL_PLANS.iter().map(|p| limits_for(*p).sessions).collect();
        assert_eq!(sessions, vec![2, 4, 8, 16]);
        assert_eq!(limits_for(Plan::Free).max_file_bytes, Some(2 * GB));
        assert_eq!(limits_for(Plan::Free).clipboard_pins, Some(0));
        assert_eq!(limits_for(Plan::Free).clipboard_items, Some(21));
        assert_eq!(limits_for(Plan::UltraPremiumPlus).max_fps, 120);
        assert_eq!(limits_for(Plan::Free).ads, AdLevel::All);
        assert_eq!(limits_for(Plan::PremiumPlus).ads, AdLevel::None);
    }

    #[test]
    fn device_limits_agree_with_the_network_crate() {
        for p in ALL_PLANS {
            assert_eq!(limits_for(p).devices, p.device_limit());
        }
    }

    #[test]
    fn higher_plans_are_never_worse() {
        let columns: Vec<Vec<u128>> = vec![
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).devices.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| limits_for(*p).sessions as u128).collect(),
            ALL_PLANS.iter().map(|p| limits_for(*p).max_height as u128).collect(),
            ALL_PLANS.iter().map(|p| limits_for(*p).max_fps as u128).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).clipboard_items.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| limits_for(*p).clipboard_ttl_secs as u128).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).clipboard_pins.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).max_file_bytes)).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).policy_apps.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).game_profiles.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).guests_per_week)).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).notification_apps.map(|v| v as u64))).collect(),
            ALL_PLANS.iter().map(|p| unlimited_u128(limits_for(*p).themes.map(|v| v as u64))).collect(),
        ];
        for col in columns {
            let mut sorted = col.clone();
            sorted.sort();
            assert_eq!(col, sorted);
        }
    }

    #[test]
    fn premium_switch_off_means_free_for_everyone() {
        assert_eq!(effective_plan(false, true, Plan::UltraPremiumPlus), Plan::Free);
        assert_eq!(effective_plan(true, false, Plan::UltraPremiumPlus), Plan::Free);
        assert_eq!(effective_plan(true, true, Plan::Premium), Plan::Premium);
    }

    #[test]
    fn lease_window_and_offline_grace() {
        let l = lease(Plan::Premium, 100, 1000, D1);
        let v = TestVerifier;
        let grace = 259_200;
        assert_eq!(check_lease(&v, &l, &D1, 99, false, 0), Err(LeaseError::NotYetValid));
        assert_eq!(check_lease(&v, &l, &D1, 100, false, 0), Ok(Plan::Premium));
        assert_eq!(check_lease(&v, &l, &D1, 999, false, 0), Ok(Plan::Premium));
        assert_eq!(check_lease(&v, &l, &D1, 1000, false, grace), Err(LeaseError::Expired)); // online: no grace
        assert_eq!(check_lease(&v, &l, &D1, 1000 + grace - 1, true, grace), Ok(Plan::Premium));
        assert_eq!(check_lease(&v, &l, &D1, 1000 + grace, true, grace), Err(LeaseError::Expired));
    }

    #[test]
    fn lease_must_match_device_and_signature() {
        let l = lease(Plan::Premium, 100, 1000, D1);
        let v = TestVerifier;
        assert_eq!(check_lease(&v, &l, &D2, 500, false, 0), Err(LeaseError::WrongDevice));
        let mut forged = l.clone();
        forged.plan = Plan::UltraPremiumPlus; // upgrade attempt without a new signature
        assert_eq!(check_lease(&v, &forged, &D1, 500, false, 0), Err(LeaseError::BadSignature));
        let mut stretched = l.clone();
        stretched.not_after = 9_999_999;
        assert_eq!(check_lease(&v, &stretched, &D1, 500, false, 0), Err(LeaseError::BadSignature));
    }

    #[test]
    fn clock_cannot_be_wound_back() {
        assert_eq!(trusted_now(5000, 100, 4000), 5100); // wall clock set back is ignored
        assert_eq!(trusted_now(5000, 100, 9000), 9000); // forward only shortens the lease
        let l = lease(Plan::Premium, 100, 5050, D1);
        let now = trusted_now(5000, 100, 1);
        assert_eq!(check_lease(&TestVerifier, &l, &D1, now, false, 0), Err(LeaseError::Expired));
    }

    #[test]
    fn all_four_layers_in_order_open_the_vault() {
        let mut v = Vault::new(true, 3, 300);
        assert_eq!(v.submit(Layer::Number, true, 0), Ok(VaultState::Opening(1)));
        assert_eq!(v.submit(Layer::BiometricA, true, 0), Ok(VaultState::Opening(2)));
        assert_eq!(v.submit(Layer::EquationAndBiometricB, true, 0), Ok(VaultState::Opening(3)));
        assert!(!v.is_open());
        assert_eq!(v.submit(Layer::Pattern, true, 0), Ok(VaultState::Open));
        assert!(v.is_open());
        assert_eq!(v.submit(Layer::Number, true, 1), Err(VaultError::AlreadyOpen));
    }

    #[test]
    fn skipping_or_failing_a_layer_resets() {
        let mut v = Vault::new(true, 3, 300);
        v.submit(Layer::Number, true, 0).unwrap();
        assert_eq!(v.submit(Layer::EquationAndBiometricB, true, 0), Err(VaultError::OutOfOrder));
        assert_eq!(v.layers_passed(), 0);
        v.submit(Layer::Number, true, 0).unwrap();
        assert_eq!(v.submit(Layer::BiometricA, false, 0), Err(VaultError::LayerFailed));
        assert_eq!(v.layers_passed(), 0);
        assert!(!v.is_open());
    }

    #[test]
    fn repeated_failures_lock_the_vault() {
        let mut v = Vault::new(true, 3, 300);
        for t in 0..3u64 {
            assert_eq!(v.submit(Layer::Number, false, t), Err(VaultError::LayerFailed));
        }
        assert_eq!(v.submit(Layer::Number, true, 10), Err(VaultError::Locked));
        assert_eq!(v.submit(Layer::Number, true, 303), Ok(VaultState::Opening(1)));
    }

    #[test]
    fn premium_off_blocks_the_vault() {
        let mut v = Vault::new(false, 3, 300);
        assert_eq!(v.submit(Layer::Number, true, 0), Err(VaultError::PremiumOff));
        assert!(!v.is_open());
    }

    #[test]
    fn vault_closes_when_the_lease_ends_or_on_close() {
        let mut v = Vault::new(true, 3, 300);
        for l in [Layer::Number, Layer::BiometricA, Layer::EquationAndBiometricB, Layer::Pattern] {
            v.submit(l, true, 0).unwrap();
        }
        v.tick(true);
        assert!(v.is_open());
        v.tick(false);
        assert!(!v.is_open());
        for l in [Layer::Number, Layer::BiometricA, Layer::EquationAndBiometricB, Layer::Pattern] {
            v.submit(l, true, 5).unwrap();
        }
        v.close();
        assert!(!v.is_open());
        assert_eq!(v.layers_passed(), 0);
    }
}
