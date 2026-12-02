// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Security Health Check engine (docs/v2/12 section 7).
//!
//! Pure logic: platform adapters collect the facts, this crate judges them.
//! Everything runs locally; nothing is sent anywhere. Time is passed in.

pub const OS_PATCH_WARN_DAYS: u32 = 120;
pub const OS_PATCH_CRIT_DAYS: u32 = 365;
pub const KEY_ROTATION_DAYS: u32 = 365;
pub const STALE_INFO_DAYS: u64 = 30;
pub const STALE_WARN_DAYS: u64 = 90;
pub const CLOCK_SKEW_WARN_SECS: u64 = 300;
pub const ADVISORY_STALE_DAYS: u32 = 30;
pub const ANOMALY_DENIALS: u32 = 3;
pub const CHECK_INTERVAL_SECS: u64 = 6 * 3600;
pub const MIN_EVENT_GAP_SECS: u64 = 30;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Integrity {
    Ok,
    Failed,
    Unknown,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tri {
    Yes,
    No,
    Unknown,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Severity {
    Info,
    Warning,
    Critical,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FindingId {
    AppIntegrityFailed,
    AppIntegrityUnknown,
    AppVersionTooOld,
    OsUnsupported,
    OsPatchesOld,
    OsPatchesVeryOld,
    DeviceModified,
    DebuggerAttached,
    NoSecureStorage,
    KeyRotationDue,
    StalePairings,
    UnexpectedPorts,
    UnusedPermissions,
    AnomalyDetected,
    AdvisoriesMatch,
    AdvisoryListStale,
    ScreenLockOff,
    DiskNotEncrypted,
    ClockSkew,
    IndicatorMismatch,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Finding {
    pub id: FindingId,
    pub severity: Severity,
    pub count: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Action {
    DisableUnattendedAccess,
    RestrictSensitiveCapabilities,
    ClosePorts,
    RequireReapproval,
    PromptKeyRotation,
    SuggestRevoke(Vec<u64>),
    UpdateApp,
    RefreshAdvisories,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Level {
    Good,
    Fair,
    Poor,
    Critical,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HealthReport {
    pub findings: Vec<Finding>,
    pub actions: Vec<Action>,
    pub score: u32,
    pub level: Level,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PairingInfo {
    pub id: u64,
    pub last_used: u64,
}

#[derive(Debug, Clone)]
pub struct HealthInputs {
    pub now: u64,
    pub app_integrity: Integrity,
    pub app_version_too_old: bool,
    pub os_supported: bool,
    pub os_patch_age_days: Option<u32>,
    pub modified_device: Tri,
    pub debugger_attached: bool,
    pub secure_storage: bool,
    pub key_age_days: u32,
    pub pairings: Vec<PairingInfo>,
    pub unattended: bool,
    pub unexpected_ports: u32,
    pub unused_grants: u32,
    pub request_burst: bool,
    pub repeated_denials: u32,
    pub new_network_odd_hours: bool,
    pub advisories_matching: u32,
    pub advisory_list_age_days: Option<u32>,
    pub screen_lock: bool,
    pub disk_encrypted: Tri,
    pub clock_skew_secs: i64,
    pub indicator_mismatch: bool,
}

impl HealthInputs {
    /// A fully healthy device (also the baseline for tests).
    pub fn healthy(now: u64) -> Self {
        HealthInputs {
            now,
            app_integrity: Integrity::Ok,
            app_version_too_old: false,
            os_supported: true,
            os_patch_age_days: Some(10),
            modified_device: Tri::No,
            debugger_attached: false,
            secure_storage: true,
            key_age_days: 30,
            pairings: Vec::new(),
            unattended: false,
            unexpected_ports: 0,
            unused_grants: 0,
            request_burst: false,
            repeated_denials: 0,
            new_network_odd_hours: false,
            advisories_matching: 0,
            advisory_list_age_days: Some(1),
            screen_lock: true,
            disk_encrypted: Tri::Yes,
            clock_skew_secs: 0,
            indicator_mismatch: false,
        }
    }
}

fn add(findings: &mut Vec<Finding>, id: FindingId, severity: Severity, count: u32) {
    findings.push(Finding { id, severity, count });
}

fn act(actions: &mut Vec<Action>, a: Action) {
    if !actions.contains(&a) {
        actions.push(a);
    }
}

/// Judge the facts. Same input always gives the same report.
pub fn evaluate(i: &HealthInputs) -> HealthReport {
    let mut findings: Vec<Finding> = Vec::new();
    let mut actions: Vec<Action> = Vec::new();
    let un = i.unattended;

    match i.app_integrity {
        Integrity::Failed => {
            add(&mut findings, FindingId::AppIntegrityFailed, Severity::Critical, 0);
            act(&mut actions, Action::RestrictSensitiveCapabilities);
            if un {
                act(&mut actions, Action::DisableUnattendedAccess);
            }
        }
        Integrity::Unknown => add(&mut findings, FindingId::AppIntegrityUnknown, Severity::Info, 0),
        Integrity::Ok => {}
    }
    if i.app_version_too_old {
        add(&mut findings, FindingId::AppVersionTooOld, Severity::Critical, 0);
        act(&mut actions, Action::UpdateApp);
    }
    if !i.os_supported {
        add(&mut findings, FindingId::OsUnsupported, Severity::Warning, 0);
    }
    if let Some(age) = i.os_patch_age_days {
        if age > OS_PATCH_CRIT_DAYS {
            add(&mut findings, FindingId::OsPatchesVeryOld, Severity::Critical, 0);
            if un {
                act(&mut actions, Action::DisableUnattendedAccess);
            }
        } else if age > OS_PATCH_WARN_DAYS {
            add(&mut findings, FindingId::OsPatchesOld, Severity::Warning, 0);
        }
    }
    if i.modified_device == Tri::Yes {
        let sev = if un { Severity::Critical } else { Severity::Warning };
        add(&mut findings, FindingId::DeviceModified, sev, 0);
        act(&mut actions, Action::RestrictSensitiveCapabilities);
        if un {
            act(&mut actions, Action::DisableUnattendedAccess);
        }
    }
    if i.debugger_attached {
        add(&mut findings, FindingId::DebuggerAttached, Severity::Critical, 0);
        act(&mut actions, Action::RestrictSensitiveCapabilities);
    }
    if !i.secure_storage {
        add(&mut findings, FindingId::NoSecureStorage, Severity::Critical, 0);
        act(&mut actions, Action::RestrictSensitiveCapabilities);
        if un {
            act(&mut actions, Action::DisableUnattendedAccess);
        }
    }
    if i.key_age_days > KEY_ROTATION_DAYS {
        add(&mut findings, FindingId::KeyRotationDue, Severity::Warning, 0);
        act(&mut actions, Action::PromptKeyRotation);
    }

    let mut warn_ids: Vec<u64> = Vec::new();
    let mut info_count: u32 = 0;
    for p in &i.pairings {
        let days = i.now.saturating_sub(p.last_used) / 86_400;
        if days > STALE_WARN_DAYS {
            warn_ids.push(p.id);
        } else if days > STALE_INFO_DAYS {
            info_count += 1;
        }
    }
    if !warn_ids.is_empty() {
        add(&mut findings, FindingId::StalePairings, Severity::Warning, warn_ids.len() as u32);
        act(&mut actions, Action::SuggestRevoke(warn_ids));
    } else if info_count > 0 {
        add(&mut findings, FindingId::StalePairings, Severity::Info, info_count);
    }

    if i.unexpected_ports > 0 {
        add(&mut findings, FindingId::UnexpectedPorts, Severity::Critical, i.unexpected_ports);
        act(&mut actions, Action::ClosePorts);
        if un {
            act(&mut actions, Action::DisableUnattendedAccess);
        }
    }
    if i.unused_grants > 0 {
        add(&mut findings, FindingId::UnusedPermissions, Severity::Info, i.unused_grants);
    }
    if i.request_burst || i.repeated_denials >= ANOMALY_DENIALS || (un && i.new_network_odd_hours) {
        add(&mut findings, FindingId::AnomalyDetected, Severity::Warning, 0);
        act(&mut actions, Action::RequireReapproval);
    }
    if i.advisories_matching > 0 {
        add(&mut findings, FindingId::AdvisoriesMatch, Severity::Warning, i.advisories_matching);
        act(&mut actions, Action::UpdateApp);
    }
    let advisory_stale = match i.advisory_list_age_days {
        None => true,
        Some(d) => d > ADVISORY_STALE_DAYS,
    };
    if advisory_stale {
        add(&mut findings, FindingId::AdvisoryListStale, Severity::Info, 0);
        act(&mut actions, Action::RefreshAdvisories);
    }
    if !i.screen_lock {
        let sev = if un { Severity::Critical } else { Severity::Warning };
        add(&mut findings, FindingId::ScreenLockOff, sev, 0);
        if un {
            act(&mut actions, Action::DisableUnattendedAccess);
        }
    }
    if i.disk_encrypted == Tri::No {
        let sev = if un { Severity::Warning } else { Severity::Info };
        add(&mut findings, FindingId::DiskNotEncrypted, sev, 0);
    }
    if i.clock_skew_secs.unsigned_abs() > CLOCK_SKEW_WARN_SECS {
        add(&mut findings, FindingId::ClockSkew, Severity::Warning, 0);
    }
    if i.indicator_mismatch {
        add(&mut findings, FindingId::IndicatorMismatch, Severity::Critical, 0);
        act(&mut actions, Action::RestrictSensitiveCapabilities);
        if un {
            act(&mut actions, Action::DisableUnattendedAccess);
        }
    }

    let crit = findings.iter().filter(|f| f.severity == Severity::Critical).count() as u32;
    let warn = findings.iter().filter(|f| f.severity == Severity::Warning).count() as u32;
    let info = findings.iter().filter(|f| f.severity == Severity::Info).count() as u32;
    let score = 100u32.saturating_sub(30 * crit + 10 * warn + 2 * info);
    let mut level = if score >= 90 {
        Level::Good
    } else if score >= 70 {
        Level::Fair
    } else if score >= 40 {
        Level::Poor
    } else {
        Level::Critical
    };
    if crit > 0 && (level == Level::Good || level == Level::Fair) {
        level = Level::Poor;
    }
    HealthReport { findings, actions, score, level }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Trigger {
    Timer,
    AppStart,
    NetworkChange,
    PermissionChange,
    AppUpdate,
}

/// When to run the check again: on a timer (default every 6 hours) and after
/// events (start, network change, permission change, update) with a small gap
/// so repeated events do not thrash.
pub fn should_run(last_run: Option<u64>, now: u64, trigger: Trigger) -> bool {
    let last = match last_run {
        None => return true,
        Some(t) => t,
    };
    let gap = now.saturating_sub(last);
    match trigger {
        Trigger::Timer => gap >= CHECK_INTERVAL_SECS,
        _ => gap >= MIN_EVENT_GAP_SECS,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // large enough that "NOW - 200 days" never underflows an unsigned number
    const NOW: u64 = 100_000_000;
    const DAY: u64 = 86_400;

    fn sev(r: &HealthReport, id: FindingId) -> Option<Severity> {
        r.findings.iter().find(|f| f.id == id).map(|f| f.severity)
    }

    fn has(r: &HealthReport, id: FindingId) -> bool {
        sev(r, id).is_some()
    }

    #[test]
    fn healthy_device_scores_100() {
        let r = evaluate(&HealthInputs::healthy(NOW));
        assert!(r.findings.is_empty());
        assert!(r.actions.is_empty());
        assert_eq!((r.score, r.level), (100, Level::Good));
    }

    #[test]
    fn integrity_failure_is_critical_and_disables_unattended() {
        let mut i = HealthInputs::healthy(NOW);
        i.app_integrity = Integrity::Failed;
        i.unattended = true;
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::AppIntegrityFailed), Some(Severity::Critical));
        assert!(r.actions.contains(&Action::DisableUnattendedAccess));
        assert!(r.actions.contains(&Action::RestrictSensitiveCapabilities));
        assert_eq!(r.level, Level::Poor);
        i.unattended = false;
        assert!(!evaluate(&i).actions.contains(&Action::DisableUnattendedAccess));
    }

    #[test]
    fn rooted_severity_depends_on_unattended() {
        let mut i = HealthInputs::healthy(NOW);
        i.modified_device = Tri::Yes;
        assert_eq!(sev(&evaluate(&i), FindingId::DeviceModified), Some(Severity::Warning));
        i.unattended = true;
        assert_eq!(sev(&evaluate(&i), FindingId::DeviceModified), Some(Severity::Critical));
        i.modified_device = Tri::Unknown;
        assert!(!has(&evaluate(&i), FindingId::DeviceModified));
    }

    #[test]
    fn os_patch_age_thresholds() {
        let mut i = HealthInputs::healthy(NOW);
        i.os_patch_age_days = Some(120);
        assert!(evaluate(&i).findings.is_empty());
        i.os_patch_age_days = Some(121);
        assert_eq!(sev(&evaluate(&i), FindingId::OsPatchesOld), Some(Severity::Warning));
        i.os_patch_age_days = Some(366);
        assert_eq!(sev(&evaluate(&i), FindingId::OsPatchesVeryOld), Some(Severity::Critical));
        i.os_patch_age_days = None;
        assert!(evaluate(&i).findings.is_empty());
    }

    #[test]
    fn stale_pairings_and_revoke_suggestion() {
        let mut i = HealthInputs::healthy(NOW);
        i.pairings = vec![
            PairingInfo { id: 1, last_used: NOW - 10 * DAY },
            PairingInfo { id: 2, last_used: NOW - 40 * DAY },
            PairingInfo { id: 3, last_used: NOW - 100 * DAY },
            PairingInfo { id: 4, last_used: NOW - 200 * DAY },
        ];
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::StalePairings), Some(Severity::Warning));
        assert!(r.actions.contains(&Action::SuggestRevoke(vec![3, 4])));
        i.pairings = vec![
            PairingInfo { id: 1, last_used: NOW - 10 * DAY },
            PairingInfo { id: 2, last_used: NOW - 40 * DAY },
        ];
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::StalePairings), Some(Severity::Info));
        assert!(r.actions.is_empty());
    }

    #[test]
    fn unexpected_ports_critical() {
        let mut i = HealthInputs::healthy(NOW);
        i.unexpected_ports = 2;
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::UnexpectedPorts), Some(Severity::Critical));
        assert!(r.actions.contains(&Action::ClosePorts));
    }

    #[test]
    fn anomaly_triggers() {
        let mut i = HealthInputs::healthy(NOW);
        i.repeated_denials = 2;
        assert!(!has(&evaluate(&i), FindingId::AnomalyDetected));
        i.repeated_denials = 3;
        assert!(evaluate(&i).actions.contains(&Action::RequireReapproval));
        let mut j = HealthInputs::healthy(NOW);
        j.new_network_odd_hours = true;
        assert!(!has(&evaluate(&j), FindingId::AnomalyDetected)); // only matters when unattended
        j.unattended = true;
        assert!(has(&evaluate(&j), FindingId::AnomalyDetected));
    }

    #[test]
    fn screen_lock_and_disk() {
        let mut i = HealthInputs::healthy(NOW);
        i.screen_lock = false;
        i.disk_encrypted = Tri::No;
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::ScreenLockOff), Some(Severity::Warning));
        assert_eq!(sev(&r, FindingId::DiskNotEncrypted), Some(Severity::Info));
        i.unattended = true;
        let r = evaluate(&i);
        assert_eq!(sev(&r, FindingId::ScreenLockOff), Some(Severity::Critical));
        assert_eq!(sev(&r, FindingId::DiskNotEncrypted), Some(Severity::Warning));
        assert!(r.actions.contains(&Action::DisableUnattendedAccess));
    }

    #[test]
    fn misc_findings() {
        let mut i = HealthInputs::healthy(NOW);
        i.key_age_days = 400;
        i.clock_skew_secs = -301;
        i.advisory_list_age_days = None;
        i.advisories_matching = 1;
        i.unused_grants = 4;
        i.indicator_mismatch = true;
        let r = evaluate(&i);
        for id in [
            FindingId::KeyRotationDue,
            FindingId::ClockSkew,
            FindingId::AdvisoryListStale,
            FindingId::AdvisoriesMatch,
            FindingId::UnusedPermissions,
            FindingId::IndicatorMismatch,
        ] {
            assert!(has(&r, id));
        }
        for a in [
            Action::PromptKeyRotation,
            Action::RefreshAdvisories,
            Action::UpdateApp,
            Action::RestrictSensitiveCapabilities,
        ] {
            assert!(r.actions.contains(&a));
        }
    }

    #[test]
    fn score_and_level_math() {
        let mut i = HealthInputs::healthy(NOW);
        i.os_patch_age_days = Some(200); // one warning
        let r = evaluate(&i);
        assert_eq!((r.score, r.level), (90, Level::Good));
        i.key_age_days = 400; // two warnings
        let r = evaluate(&i);
        assert_eq!((r.score, r.level), (80, Level::Fair));
        let mut j = HealthInputs::healthy(NOW);
        j.debugger_attached = true; // one critical: 70, capped at Poor
        let r = evaluate(&j);
        assert_eq!((r.score, r.level), (70, Level::Poor));
        j.unexpected_ports = 1;
        j.indicator_mismatch = true;
        let r = evaluate(&j);
        assert_eq!((r.score, r.level), (10, Level::Critical));
        j.app_integrity = Integrity::Failed;
        j.app_version_too_old = true;
        assert_eq!(evaluate(&j).score, 0);
    }

    #[test]
    fn schedule() {
        assert!(should_run(None, 5, Trigger::Timer));
        assert!(!should_run(Some(100), 100 + CHECK_INTERVAL_SECS - 1, Trigger::Timer));
        assert!(should_run(Some(100), 100 + CHECK_INTERVAL_SECS, Trigger::Timer));
        assert!(!should_run(Some(100), 129, Trigger::NetworkChange));
        assert!(should_run(Some(100), 130, Trigger::NetworkChange));
        assert!(should_run(Some(100), 130, Trigger::PermissionChange));
        assert!(should_run(Some(100), 130, Trigger::AppStart));
        assert!(should_run(Some(100), 130, Trigger::AppUpdate));
    }
}
