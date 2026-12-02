// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Read-only device profile and local nicknames (docs/v3/02 section 3).
//!
//! The profile is created once by the device itself and has no setters.
//! Nicknames are local to the viewing device and are never part of a profile.

use crate::DeviceId;
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DeviceType {
    Phone,
    Tablet,
    Laptop,
    Desktop,
    Tv,
    Watch,
    Other,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProfileError {
    Empty(&'static str),
    TooLong(&'static str),
    BadChar(&'static str),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum NicknameError {
    Empty,
    TooLong,
    BadChar,
}

const MAX_FIELD_CHARS: usize = 64;
const MAX_NICKNAME_CHARS: usize = 40;

fn is_bidi_control(c: char) -> bool {
    matches!(
        c,
        '\u{200E}' | '\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'
    )
}

fn clean(field: &'static str, value: &str, required: bool) -> Result<String, ProfileError> {
    let t = value.trim();
    if t.is_empty() {
        if required {
            return Err(ProfileError::Empty(field));
        }
        return Ok(String::new());
    }
    if t.chars().count() > MAX_FIELD_CHARS {
        return Err(ProfileError::TooLong(field));
    }
    if t.chars().any(|c| c.is_control() || is_bidi_control(c)) {
        return Err(ProfileError::BadChar(field));
    }
    Ok(t.to_string())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceProfile {
    name: String,
    device_type: DeviceType,
    manufacturer: String,
    model: String,
    os: String,
    app_version: String,
    fingerprint: [u8; 8],
}

impl DeviceProfile {
    pub fn new(
        name: &str,
        device_type: DeviceType,
        manufacturer: &str,
        model: &str,
        os: &str,
        app_version: &str,
        fingerprint: [u8; 8],
    ) -> Result<DeviceProfile, ProfileError> {
        Ok(DeviceProfile {
            name: clean("name", name, true)?,
            device_type,
            manufacturer: clean("manufacturer", manufacturer, false)?,
            model: clean("model", model, true)?,
            os: clean("os", os, true)?,
            app_version: clean("app_version", app_version, true)?,
            fingerprint,
        })
    }

    pub fn name(&self) -> &str {
        &self.name
    }
    pub fn device_type(&self) -> DeviceType {
        self.device_type
    }
    pub fn manufacturer(&self) -> &str {
        &self.manufacturer
    }
    pub fn model(&self) -> &str {
        &self.model
    }
    pub fn os(&self) -> &str {
        &self.os
    }
    pub fn app_version(&self) -> &str {
        &self.app_version
    }
    pub fn fingerprint(&self) -> [u8; 8] {
        self.fingerprint
    }

    /// True when type, manufacturer or model changed. Normal updates (OS or app
    /// version) are not suspicious; a different model may be a different device.
    pub fn differs_suspiciously(&self, other: &DeviceProfile) -> bool {
        self.device_type != other.device_type
            || self.manufacturer != other.manufacturer
            || self.model != other.model
    }
}

/// Nicknames the local user gave to other devices. Local only.
#[derive(Debug, Clone, Default)]
pub struct NicknameBook {
    map: BTreeMap<DeviceId, String>,
}

impl NicknameBook {
    pub fn new() -> Self {
        NicknameBook::default()
    }

    pub fn set(&mut self, id: DeviceId, nickname: &str) -> Result<(), NicknameError> {
        let t = nickname.trim();
        if t.is_empty() {
            return Err(NicknameError::Empty);
        }
        if t.chars().count() > MAX_NICKNAME_CHARS {
            return Err(NicknameError::TooLong);
        }
        if t.chars().any(|c| c.is_control() || is_bidi_control(c)) {
            return Err(NicknameError::BadChar);
        }
        self.map.insert(id, t.to_string());
        Ok(())
    }

    pub fn clear(&mut self, id: &DeviceId) {
        self.map.remove(id);
    }

    pub fn get(&self, id: &DeviceId) -> Option<&str> {
        self.map.get(id).map(|s| s.as_str())
    }

    /// "Nickname · Original name" when a nickname exists, else the original name.
    pub fn label(&self, id: &DeviceId, profile: &DeviceProfile) -> String {
        match self.get(id) {
            Some(n) => format!("{} \u{00B7} {}", n, profile.name()),
            None => profile.name().to_string(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn profile(model: &str) -> DeviceProfile {
        DeviceProfile::new("Darshan's Laptop", DeviceType::Laptop, "ACME", model, "Windows 11", "0.1.0", [1u8; 8]).unwrap()
    }

    #[test]
    fn profile_validates_fields() {
        assert!(DeviceProfile::new("", DeviceType::Phone, "", "M1", "Android 15", "0.1.0", [0u8; 8]).is_err());
        assert_eq!(
            DeviceProfile::new("ok", DeviceType::Phone, "", "", "Android 15", "0.1.0", [0u8; 8]),
            Err(ProfileError::Empty("model"))
        );
        let long = "x".repeat(65);
        assert_eq!(
            DeviceProfile::new(&long, DeviceType::Phone, "", "M1", "A", "1", [0u8; 8]),
            Err(ProfileError::TooLong("name"))
        );
        assert_eq!(
            DeviceProfile::new("bad\nname", DeviceType::Phone, "", "M1", "A", "1", [0u8; 8]),
            Err(ProfileError::BadChar("name"))
        );
        // right-to-left override spoofing is rejected
        assert_eq!(
            DeviceProfile::new("evil\u{202E}name", DeviceType::Phone, "", "M1", "A", "1", [0u8; 8]),
            Err(ProfileError::BadChar("name"))
        );
        // manufacturer may be empty
        assert!(DeviceProfile::new("ok", DeviceType::Phone, "", "M1", "A", "1", [0u8; 8]).is_ok());
    }

    #[test]
    fn profile_has_no_setters_and_exposes_getters() {
        let p = profile("X1");
        assert_eq!(p.name(), "Darshan's Laptop");
        assert_eq!(p.model(), "X1");
        assert_eq!(p.device_type(), DeviceType::Laptop);
        assert_eq!(p.fingerprint(), [1u8; 8]);
    }

    #[test]
    fn suspicious_change_detection() {
        let a = profile("X1");
        let mut newer = DeviceProfile::new("Darshan's Laptop", DeviceType::Laptop, "ACME", "X1", "Windows 12", "0.2.0", [1u8; 8]).unwrap();
        assert!(!a.differs_suspiciously(&newer)); // OS and app update only
        newer = profile("Y9");
        assert!(a.differs_suspiciously(&newer));
        let tv = DeviceProfile::new("Darshan's Laptop", DeviceType::Tv, "ACME", "X1", "Windows 11", "0.1.0", [1u8; 8]).unwrap();
        assert!(a.differs_suspiciously(&tv));
    }

    #[test]
    fn nicknames_are_local_and_do_not_change_the_profile() {
        let id = [7u8; 16];
        let p = profile("X1");
        let mut book = NicknameBook::new();
        assert_eq!(book.label(&id, &p), "Darshan's Laptop");
        book.set(id, "  Office PC ").unwrap();
        assert_eq!(book.get(&id), Some("Office PC"));
        assert_eq!(book.label(&id, &p), "Office PC \u{00B7} Darshan's Laptop");
        assert_eq!(p.name(), "Darshan's Laptop"); // profile untouched
        // another viewer has its own book
        let other = NicknameBook::new();
        assert_eq!(other.get(&id), None);
        book.clear(&id);
        assert_eq!(book.get(&id), None);
    }

    #[test]
    fn nickname_validation() {
        let id = [1u8; 16];
        let mut book = NicknameBook::new();
        assert_eq!(book.set(id, "   "), Err(NicknameError::Empty));
        assert_eq!(book.set(id, &"n".repeat(41)), Err(NicknameError::TooLong));
        assert_eq!(book.set(id, "a\tb"), Err(NicknameError::BadChar));
        assert_eq!(book.set(id, "x\u{202E}y"), Err(NicknameError::BadChar));
        assert!(book.set(id, "\u{0AA6}\u{0AB0}\u{0ACD}\u{0AB6}\u{0AA8}").is_ok()); // Gujarati letters allowed
    }
}
