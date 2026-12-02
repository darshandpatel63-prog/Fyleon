// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Capability registry, permission templates, per-device permissions,
//! per-app policy and inbound policy (docs/v2/06, docs/v3/02).
//!
//! Rules: deny by default; a grant never implies another grant; sensitive
//! capabilities prompt unless the owner trusted that exact capability;
//! blocked or under-review devices cannot gain permissions.
//! Time is always passed in (`now` in seconds); this crate never reads a clock.

use std::collections::{BTreeMap, BTreeSet};

pub type DeviceId = [u8; 16];

#[repr(u16)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Capability {
    ViewScreen = 1,
    ViewAudio = 2,
    Record = 3,
    Pointer = 10,
    Keyboard = 11,
    Gamepad = 12,
    AssistantTrigger = 13,
    FileBrowse = 20,
    FileRead = 21,
    FileWrite = 22,
    FileDelete = 23,
    ClipboardReceive = 30,
    ClipboardSend = 31,
    Camera = 40,
    Microphone = 41,
    Speaker = 42,
    Cast = 43,
    DeviceInfo = 50,
    NotificationMirror = 51,
    Power = 52,
    Wake = 53,
    TaskList = 54,
    Terminal = 55,
    UnattendedAccess = 56,
    AllowChain = 60,
}

impl Capability {
    pub const ALL: &'static [Capability] = &[
        Capability::ViewScreen,
        Capability::ViewAudio,
        Capability::Record,
        Capability::Pointer,
        Capability::Keyboard,
        Capability::Gamepad,
        Capability::AssistantTrigger,
        Capability::FileBrowse,
        Capability::FileRead,
        Capability::FileWrite,
        Capability::FileDelete,
        Capability::ClipboardReceive,
        Capability::ClipboardSend,
        Capability::Camera,
        Capability::Microphone,
        Capability::Speaker,
        Capability::Cast,
        Capability::DeviceInfo,
        Capability::NotificationMirror,
        Capability::Power,
        Capability::Wake,
        Capability::TaskList,
        Capability::Terminal,
        Capability::UnattendedAccess,
        Capability::AllowChain,
    ];

    pub fn id(self) -> u16 {
        self as u16
    }

    pub fn from_id(id: u16) -> Option<Capability> {
        Capability::ALL.iter().copied().find(|c| c.id() == id)
    }

    /// Sensitive capabilities still prompt unless the owner trusted them.
    pub fn is_sensitive(self) -> bool {
        matches!(
            self,
            Capability::Camera
                | Capability::Microphone
                | Capability::Terminal
                | Capability::FileDelete
                | Capability::UnattendedAccess
                | Capability::AllowChain
        )
    }
}

/// Capability negotiation: unknown ids are refused, never guessed.
/// Returns (accepted, rejected_ids).
pub fn negotiate(requested: &[u16]) -> (Vec<Capability>, Vec<u16>) {
    let mut accepted: Vec<Capability> = Vec::new();
    let mut rejected: Vec<u16> = Vec::new();
    for id in requested {
        match Capability::from_id(*id) {
            Some(c) => {
                if !accepted.contains(&c) {
                    accepted.push(c);
                }
            }
            None => rejected.push(*id),
        }
    }
    (accepted, rejected)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PermissionTemplate {
    pub name: String,
    pub grants: BTreeSet<Capability>,
}

impl PermissionTemplate {
    pub fn new(name: &str, caps: &[Capability]) -> Self {
        PermissionTemplate { name: name.to_string(), grants: caps.iter().copied().collect() }
    }

    pub fn view_only() -> Self {
        PermissionTemplate::new("View only", &[Capability::ViewScreen])
    }

    pub fn guest() -> Self {
        PermissionTemplate::new("Guest", &[Capability::ViewScreen])
    }

    pub fn family() -> Self {
        PermissionTemplate::new(
            "Family",
            &[
                Capability::ViewScreen,
                Capability::Pointer,
                Capability::Keyboard,
                Capability::ClipboardReceive,
                Capability::ClipboardSend,
                Capability::FileWrite,
            ],
        )
    }

    pub fn work() -> Self {
        PermissionTemplate::new(
            "Work",
            &[
                Capability::ViewScreen,
                Capability::ViewAudio,
                Capability::Pointer,
                Capability::Keyboard,
                Capability::ClipboardReceive,
                Capability::ClipboardSend,
                Capability::FileBrowse,
                Capability::FileRead,
                Capability::FileWrite,
                Capability::Camera,
                Capability::Microphone,
                Capability::Speaker,
                Capability::Cast,
            ],
        )
    }

    /// Everything except terminal and delete (those stay off).
    pub fn full_trust() -> Self {
        let caps: Vec<Capability> = Capability::ALL
            .iter()
            .copied()
            .filter(|c| !matches!(*c, Capability::Terminal | Capability::FileDelete))
            .collect();
        PermissionTemplate::new("Full trust", &caps)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Override {
    Grant,
    Deny,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Source {
    None,
    Inherited,
    Overridden,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Decision {
    Allow,
    Prompt,
    Deny,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PermError {
    Locked,
}

/// Permissions one device holds toward us. Everything starts denied.
#[derive(Debug, Clone, Default)]
pub struct DevicePermissions {
    template: Option<PermissionTemplate>,
    overrides: BTreeMap<Capability, Override>,
    expiries: BTreeMap<Capability, u64>,
    trusted_sensitive: BTreeSet<Capability>,
    locked: bool,
}

impl DevicePermissions {
    pub fn new() -> Self {
        DevicePermissions::default()
    }

    /// Apply a template. Overrides are kept ("update inherited only").
    pub fn apply_template(&mut self, template: &PermissionTemplate) -> Result<(), PermError> {
        if self.locked {
            return Err(PermError::Locked);
        }
        self.template = Some(template.clone());
        Ok(())
    }

    /// Drop all overrides and expiries so the device follows the template again.
    pub fn reset_to_template(&mut self) {
        self.overrides.clear();
        self.expiries.clear();
    }

    /// A locked device (blocked or under review) can never gain a grant.
    pub fn set_override(&mut self, cap: Capability, value: Override) -> Result<(), PermError> {
        if self.locked && value == Override::Grant {
            return Err(PermError::Locked);
        }
        self.overrides.insert(cap, value);
        Ok(())
    }

    pub fn clear_override(&mut self, cap: Capability) {
        self.overrides.remove(&cap);
    }

    pub fn set_expiry(&mut self, cap: Capability, until: u64) {
        self.expiries.insert(cap, until);
    }

    pub fn clear_expiry(&mut self, cap: Capability) {
        self.expiries.remove(&cap);
    }

    /// Mark one sensitive capability as trusted for this exact device.
    pub fn trust_sensitive(&mut self, cap: Capability) {
        self.trusted_sensitive.insert(cap);
    }

    pub fn untrust_sensitive(&mut self, cap: Capability) {
        self.trusted_sensitive.remove(&cap);
    }

    pub fn lock(&mut self) {
        self.locked = true;
    }

    pub fn unlock(&mut self) {
        self.locked = false;
    }

    pub fn is_locked(&self) -> bool {
        self.locked
    }

    pub fn allowed(&self, cap: Capability, now: u64) -> bool {
        if self.locked {
            return false;
        }
        if let Some(until) = self.expiries.get(&cap) {
            if now >= *until {
                return false;
            }
        }
        match self.overrides.get(&cap) {
            Some(Override::Deny) => false,
            Some(Override::Grant) => true,
            None => match &self.template {
                Some(t) => t.grants.contains(&cap),
                None => false,
            },
        }
    }

    pub fn decision(&self, cap: Capability, now: u64) -> Decision {
        if !self.allowed(cap, now) {
            return Decision::Deny;
        }
        if cap.is_sensitive() && !self.trusted_sensitive.contains(&cap) {
            return Decision::Prompt;
        }
        Decision::Allow
    }

    pub fn source(&self, cap: Capability) -> Source {
        if self.overrides.contains_key(&cap) {
            return Source::Overridden;
        }
        match &self.template {
            Some(t) if t.grants.contains(&cap) => Source::Inherited,
            _ => Source::None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppAccess {
    Hidden,
    ViewOnly,
    Controllable,
    Ask,
}

/// Per-app visibility and control for one peer. Unknown apps are Hidden.
#[derive(Debug, Clone, Default)]
pub struct AppPolicy {
    rules: BTreeMap<String, AppAccess>,
}

impl AppPolicy {
    pub fn new() -> Self {
        AppPolicy::default()
    }

    pub fn set(&mut self, app_id: &str, access: AppAccess) {
        self.rules.insert(app_id.to_string(), access);
    }

    pub fn access(&self, app_id: &str) -> AppAccess {
        match self.rules.get(app_id) {
            Some(a) => *a,
            None => AppAccess::Hidden,
        }
    }

    pub fn can_see(&self, app_id: &str) -> bool {
        self.access(app_id) != AppAccess::Hidden
    }

    pub fn can_control(&self, app_id: &str) -> bool {
        self.access(app_id) == AppAccess::Controllable
    }

    pub fn needs_prompt(&self, app_id: &str) -> bool {
        self.access(app_id) == AppAccess::Ask
    }

    /// Only apps the peer may see are listed; hidden apps do not appear at all.
    pub fn visible_apps(&self, installed: &[String]) -> Vec<String> {
        installed.iter().filter(|a| self.can_see(a)).cloned().collect()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InboundMode {
    AskEveryTime,
    AutoAcceptTrusted,
    DoNotDisturb,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InboundDecision {
    Allow,
    Prompt,
    Refuse,
}

/// Who may connect to me at all (layer 1 of docs/v2/06).
#[derive(Debug, Clone)]
pub struct InboundPolicy {
    pub mode: InboundMode,
    blocked: BTreeSet<DeviceId>,
    trusted: BTreeSet<DeviceId>,
    admins: BTreeSet<DeviceId>,
}

impl InboundPolicy {
    pub fn new(mode: InboundMode) -> Self {
        InboundPolicy {
            mode,
            blocked: BTreeSet::new(),
            trusted: BTreeSet::new(),
            admins: BTreeSet::new(),
        }
    }

    pub fn block(&mut self, id: DeviceId) {
        self.blocked.insert(id);
        self.trusted.remove(&id);
        self.admins.remove(&id);
    }

    pub fn unblock(&mut self, id: &DeviceId) {
        self.blocked.remove(id);
    }

    pub fn trust(&mut self, id: DeviceId) {
        if !self.blocked.contains(&id) {
            self.trusted.insert(id);
        }
    }

    pub fn make_admin(&mut self, id: DeviceId) {
        if !self.blocked.contains(&id) {
            self.admins.insert(id);
        }
    }

    pub fn decide(&self, id: &DeviceId) -> InboundDecision {
        if self.blocked.contains(id) {
            return InboundDecision::Refuse;
        }
        match self.mode {
            InboundMode::DoNotDisturb => {
                if self.admins.contains(id) && self.trusted.contains(id) {
                    InboundDecision::Allow
                } else {
                    InboundDecision::Refuse
                }
            }
            InboundMode::AutoAcceptTrusted => {
                if self.trusted.contains(id) {
                    InboundDecision::Allow
                } else {
                    InboundDecision::Prompt
                }
            }
            InboundMode::AskEveryTime => InboundDecision::Prompt,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_round_trip_and_are_unique() {
        for c in Capability::ALL {
            assert_eq!(Capability::from_id(c.id()), Some(*c));
        }
        let mut seen = BTreeSet::new();
        for c in Capability::ALL {
            assert!(seen.insert(c.id()));
        }
        assert_eq!(Capability::from_id(9999), None);
    }

    #[test]
    fn negotiation_refuses_unknown_ids() {
        let (ok, rejected) = negotiate(&[1, 40, 40, 9999, 3]);
        assert_eq!(ok, vec![Capability::ViewScreen, Capability::Camera, Capability::Record]);
        assert_eq!(rejected, vec![9999]);
    }

    #[test]
    fn deny_by_default_then_template() {
        let mut p = DevicePermissions::new();
        assert!(!p.allowed(Capability::ViewScreen, 0));
        p.apply_template(&PermissionTemplate::new("t", &[Capability::ViewScreen, Capability::Pointer])).unwrap();
        assert!(p.allowed(Capability::ViewScreen, 0));
        assert_eq!(p.source(Capability::ViewScreen), Source::Inherited);
        assert!(!p.allowed(Capability::Keyboard, 0));
        assert_eq!(p.source(Capability::Keyboard), Source::None);
    }

    #[test]
    fn override_survives_template_update_and_reset_clears_it() {
        let mut p = DevicePermissions::new();
        p.apply_template(&PermissionTemplate::new("t", &[Capability::ViewScreen, Capability::Pointer])).unwrap();
        p.set_override(Capability::Pointer, Override::Deny).unwrap();
        p.set_override(Capability::Keyboard, Override::Grant).unwrap();
        assert!(!p.allowed(Capability::Pointer, 0));
        assert!(p.allowed(Capability::Keyboard, 0));
        assert_eq!(p.source(Capability::Pointer), Source::Overridden);

        let updated = PermissionTemplate::new(
            "t",
            &[Capability::ViewScreen, Capability::Pointer, Capability::ClipboardSend],
        );
        p.apply_template(&updated).unwrap();
        assert!(!p.allowed(Capability::Pointer, 0)); // override kept
        assert!(p.allowed(Capability::ClipboardSend, 0)); // new inherited grant

        p.reset_to_template();
        assert!(p.allowed(Capability::Pointer, 0));
        assert!(!p.allowed(Capability::Keyboard, 0));
    }

    #[test]
    fn sensitive_capabilities_prompt_unless_trusted() {
        let mut p = DevicePermissions::new();
        p.apply_template(&PermissionTemplate::new("t", &[Capability::Camera, Capability::ViewScreen])).unwrap();
        assert_eq!(p.decision(Capability::Camera, 0), Decision::Prompt);
        assert_eq!(p.decision(Capability::ViewScreen, 0), Decision::Allow);
        assert_eq!(p.decision(Capability::Microphone, 0), Decision::Deny);
        p.trust_sensitive(Capability::Camera);
        assert_eq!(p.decision(Capability::Camera, 0), Decision::Allow);
    }

    #[test]
    fn expiry_closes_a_grant() {
        let mut p = DevicePermissions::new();
        p.apply_template(&PermissionTemplate::view_only()).unwrap();
        p.set_expiry(Capability::ViewScreen, 100);
        assert!(p.allowed(Capability::ViewScreen, 99));
        assert!(!p.allowed(Capability::ViewScreen, 100));
    }

    #[test]
    fn locked_device_cannot_gain_permissions() {
        let mut p = DevicePermissions::new();
        p.apply_template(&PermissionTemplate::view_only()).unwrap();
        p.lock();
        assert!(!p.allowed(Capability::ViewScreen, 0));
        assert_eq!(p.apply_template(&PermissionTemplate::family()), Err(PermError::Locked));
        assert_eq!(p.set_override(Capability::Keyboard, Override::Grant), Err(PermError::Locked));
        assert!(p.set_override(Capability::Keyboard, Override::Deny).is_ok());
        p.unlock();
        assert!(p.allowed(Capability::ViewScreen, 0));
    }

    #[test]
    fn built_in_templates_follow_the_rules() {
        let full = PermissionTemplate::full_trust();
        assert!(!full.grants.contains(&Capability::Terminal));
        assert!(!full.grants.contains(&Capability::FileDelete));
        assert!(full.grants.contains(&Capability::ViewScreen));
        assert_eq!(PermissionTemplate::view_only().grants.len(), 1);
        assert!(!PermissionTemplate::family().grants.contains(&Capability::Terminal));
    }

    #[test]
    fn app_policy_hides_by_default() {
        let mut a = AppPolicy::new();
        assert_eq!(a.access("mail"), AppAccess::Hidden);
        a.set("mail", AppAccess::ViewOnly);
        a.set("notes", AppAccess::Controllable);
        a.set("bank", AppAccess::Ask);
        assert!(a.can_see("mail") && !a.can_control("mail"));
        assert!(a.can_control("notes"));
        assert!(a.needs_prompt("bank"));
        let installed = vec!["mail".to_string(), "notes".to_string(), "photos".to_string(), "bank".to_string()];
        assert_eq!(a.visible_apps(&installed), vec!["mail".to_string(), "notes".to_string(), "bank".to_string()]);
    }

    #[test]
    fn inbound_policy_decisions() {
        let a = [1u8; 16];
        let b = [2u8; 16];
        let c = [3u8; 16];
        let z = [9u8; 16];
        let mut p = InboundPolicy::new(InboundMode::AskEveryTime);
        p.trust(a);
        p.trust(b);
        p.make_admin(a);
        p.block(c);
        assert_eq!(p.decide(&a), InboundDecision::Prompt);
        assert_eq!(p.decide(&c), InboundDecision::Refuse);
        p.mode = InboundMode::AutoAcceptTrusted;
        assert_eq!(p.decide(&b), InboundDecision::Allow);
        assert_eq!(p.decide(&z), InboundDecision::Prompt);
        p.mode = InboundMode::DoNotDisturb;
        assert_eq!(p.decide(&a), InboundDecision::Allow);
        assert_eq!(p.decide(&b), InboundDecision::Refuse);
        assert_eq!(p.decide(&c), InboundDecision::Refuse);
    }

    #[test]
    fn blocking_removes_trust_and_admin() {
        let a = [1u8; 16];
        let mut p = InboundPolicy::new(InboundMode::AutoAcceptTrusted);
        p.trust(a);
        p.make_admin(a);
        p.block(a);
        p.trust(a); // ignored while blocked
        assert_eq!(p.decide(&a), InboundDecision::Refuse);
        p.unblock(&a);
        assert_eq!(p.decide(&a), InboundDecision::Prompt); // trust was removed
    }
}
