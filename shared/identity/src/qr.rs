// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The content of a pairing QR code or invite link (docs/v2/05).
//!
//! Text form: `RLD1:` followed by the bytes in Base32 (RFC 4648, upper case, no padding). Upper
//! case letters and digits keep the QR code small. Binary layout:
//!
//! `version u8 | inviter id 16 | expires_at u64 BE | scope u16 BE | secret_len u8 | secret |
//! hint_count u8 | (hint_len u8 | hint)*`
//!
//! Rules:
//! * The secret is 16 to 64 bytes (at least 128 bits) and is meant to be used ONCE (`InviteStore`).
//! * `inviter` is the fingerprint of the inviter's identity key (its `DeviceId`). The scanning
//!   device must require exactly this id in the handshake, so a man in the middle who only knows
//!   the secret is refused.
//! * Connection hints (for example `192.168.1.20:47600`) are **not trusted**. They only say where
//!   to try; trust comes from the secret and the handshake.
//! * `scope` is the permission set the inviter asks for (bits defined later by the permissions
//!   crate); `0` asks for nothing, which is the default (deny).
//! * The secret never appears in `Debug` output, so it cannot leak into logs.
//!
//! This module has no cryptography. It only reads and writes bytes and checks the format.

use crate::invite::{MAX_INVITE_TTL_SECS, MIN_SECRET_LEN};
use crate::DeviceId;

pub const QR_PREFIX: &str = "RLD1:";
pub const FORMAT_VERSION: u8 = 1;
pub const MAX_SECRET_LEN: usize = 64;
pub const MAX_HINTS: usize = 4;
pub const MAX_HINT_LEN: usize = 64;
/// Allowed difference between the two devices' clocks, in seconds.
pub const CLOCK_SKEW_SECS: u64 = 30;

const ALPHABET: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum QrError {
    BadPrefix,
    BadEncoding,
    Truncated,
    UnsupportedVersion,
    BadSecretLength,
    TooManyHints,
    BadHint,
    TrailingBytes,
    Expired,
    TooFarInFuture,
}

#[derive(Clone, PartialEq, Eq)]
pub struct InvitePayload {
    pub inviter: DeviceId,
    pub secret: Vec<u8>,
    pub expires_at: u64,
    pub scope: u16,
    pub hints: Vec<String>,
}

impl std::fmt::Debug for InvitePayload {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let hidden = format!("<redacted, {} bytes>", self.secret.len());
        f.debug_struct("InvitePayload")
            .field("inviter", &self.inviter)
            .field("secret", &hidden)
            .field("expires_at", &self.expires_at)
            .field("scope", &self.scope)
            .field("hints", &self.hints)
            .finish()
    }
}

fn base32_encode(data: &[u8]) -> String {
    let mut out = String::with_capacity((data.len() * 8 + 4) / 5);
    let mut buffer: u32 = 0;
    let mut bits: u32 = 0;
    for &byte in data {
        buffer = (buffer << 8) | u32::from(byte);
        bits += 8;
        while bits >= 5 {
            let index = ((buffer >> (bits - 5)) & 31) as usize;
            out.push(ALPHABET[index] as char);
            bits -= 5;
            buffer &= (1u32 << bits) - 1;
        }
    }
    if bits > 0 {
        let index = ((buffer << (5 - bits)) & 31) as usize;
        out.push(ALPHABET[index] as char);
    }
    out
}

/// Strict decoder: letters A-Z (also a-z) and digits 2-7 only, no padding, and the unused
/// trailing bits must be zero (one text for one value).
fn base32_decode(text: &str) -> Option<Vec<u8>> {
    let mut out: Vec<u8> = Vec::with_capacity(text.len() * 5 / 8);
    let mut buffer: u32 = 0;
    let mut bits: u32 = 0;
    for raw in text.bytes() {
        let c = raw.to_ascii_uppercase();
        let value: u32 = match c {
            b'A'..=b'Z' => u32::from(c - b'A'),
            b'2'..=b'7' => u32::from(c - b'2') + 26,
            _ => return None,
        };
        buffer = (buffer << 5) | value;
        bits += 5;
        if bits >= 8 {
            out.push(((buffer >> (bits - 8)) & 0xff) as u8);
            bits -= 8;
            buffer &= (1u32 << bits) - 1;
        }
    }
    if bits >= 5 || buffer != 0 {
        return None;
    }
    Some(out)
}

struct Cursor<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> Cursor<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], QrError> {
        let data: &'a [u8] = self.data;
        let end = self.pos.checked_add(n).ok_or(QrError::Truncated)?;
        if end > data.len() {
            return Err(QrError::Truncated);
        }
        let slice = &data[self.pos..end];
        self.pos = end;
        Ok(slice)
    }

    fn byte(&mut self) -> Result<u8, QrError> {
        let s = self.take(1)?;
        Ok(s[0])
    }
}

fn hint_is_valid(hint: &[u8]) -> bool {
    !hint.is_empty() && hint.len() <= MAX_HINT_LEN && hint.iter().all(|b| b.is_ascii_graphic())
}

impl InvitePayload {
    fn validate(&self) -> Result<(), QrError> {
        if self.secret.len() < MIN_SECRET_LEN || self.secret.len() > MAX_SECRET_LEN {
            return Err(QrError::BadSecretLength);
        }
        if self.hints.len() > MAX_HINTS {
            return Err(QrError::TooManyHints);
        }
        for hint in &self.hints {
            if !hint_is_valid(hint.as_bytes()) {
                return Err(QrError::BadHint);
            }
        }
        Ok(())
    }

    /// The text that goes into the QR code (or the invite link).
    pub fn encode(&self) -> Result<String, QrError> {
        self.validate()?;
        let mut out: Vec<u8> = Vec::new();
        out.push(FORMAT_VERSION);
        out.extend_from_slice(&self.inviter);
        out.extend_from_slice(&self.expires_at.to_be_bytes());
        out.extend_from_slice(&self.scope.to_be_bytes());
        out.push(self.secret.len() as u8);
        out.extend_from_slice(&self.secret);
        out.push(self.hints.len() as u8);
        for hint in &self.hints {
            out.push(hint.len() as u8);
            out.extend_from_slice(hint.as_bytes());
        }
        let mut text = String::from(QR_PREFIX);
        text.push_str(&base32_encode(&out));
        Ok(text)
    }

    /// Reads scanned text. Every length is checked before it is used.
    pub fn decode(text: &str) -> Result<InvitePayload, QrError> {
        let body = text.strip_prefix(QR_PREFIX).ok_or(QrError::BadPrefix)?;
        let bytes = base32_decode(body).ok_or(QrError::BadEncoding)?;
        let mut cursor = Cursor { data: &bytes, pos: 0 };
        if cursor.byte()? != FORMAT_VERSION {
            return Err(QrError::UnsupportedVersion);
        }
        let mut inviter: DeviceId = [0u8; 16];
        inviter.copy_from_slice(cursor.take(16)?);
        let mut expires = [0u8; 8];
        expires.copy_from_slice(cursor.take(8)?);
        let mut scope_bytes = [0u8; 2];
        scope_bytes.copy_from_slice(cursor.take(2)?);
        let secret_len = usize::from(cursor.byte()?);
        if secret_len < MIN_SECRET_LEN || secret_len > MAX_SECRET_LEN {
            return Err(QrError::BadSecretLength);
        }
        let secret = cursor.take(secret_len)?.to_vec();
        let hint_count = usize::from(cursor.byte()?);
        if hint_count > MAX_HINTS {
            return Err(QrError::TooManyHints);
        }
        let mut hints: Vec<String> = Vec::new();
        for _ in 0..hint_count {
            let len = usize::from(cursor.byte()?);
            let raw = cursor.take(len)?;
            if !hint_is_valid(raw) {
                return Err(QrError::BadHint);
            }
            hints.push(String::from_utf8(raw.to_vec()).map_err(|_| QrError::BadHint)?);
        }
        if cursor.pos != bytes.len() {
            return Err(QrError::TrailingBytes);
        }
        Ok(InvitePayload {
            inviter,
            secret,
            expires_at: u64::from_be_bytes(expires),
            scope: u16::from_be_bytes(scope_bytes),
            hints,
        })
    }

    /// Convenience check on the scanning device before any network use. The inviter's own
    /// `InviteStore` stays the authority; this only avoids pointless attempts and refuses
    /// a QR that claims a lifetime longer than the rules allow.
    pub fn check_time(&self, now: u64) -> Result<(), QrError> {
        if now > self.expires_at.saturating_add(CLOCK_SKEW_SECS) {
            return Err(QrError::Expired);
        }
        if self.expires_at > now.saturating_add(MAX_INVITE_TTL_SECS + CLOCK_SKEW_SECS) {
            return Err(QrError::TooFarInFuture);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // Same constant as tools/reference-model/test_qr_model.py (made there with Python's own Base32).
    const KNOWN_ANSWER: &str = "RLD1:AEAQEAYEAUDAOCAJBIFQYDIOB4IAAAAAABSVH4RMAABSAUSMIQWXIZLTOQWXGZLDOJSXILJQGEZDGNBVGY3TQOLBMJRWIZLGAIJDCOJSFYYTMOBOGEXDEMB2GQ3TMMBQARWWI3TT";

    fn sample() -> InvitePayload {
        InvitePayload {
            inviter: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16],
            secret: b"RLD-test-secret-0123456789abcdef".to_vec(),
            expires_at: 1_700_000_300,
            scope: 3,
            hints: vec!["192.168.1.20:47600".to_string(), "mdns".to_string()],
        }
    }

    fn raw_bytes(text: &str) -> Vec<u8> {
        base32_decode(&text[QR_PREFIX.len()..]).unwrap()
    }

    fn text_of(bytes: &[u8]) -> String {
        format!("{}{}", QR_PREFIX, base32_encode(bytes))
    }

    #[test]
    fn base32_matches_the_rfc_4648_vectors() {
        let cases = [
            ("", ""),
            ("f", "MY"),
            ("fo", "MZXQ"),
            ("foo", "MZXW6"),
            ("foob", "MZXW6YQ"),
            ("fooba", "MZXW6YTB"),
            ("foobar", "MZXW6YTBOI"),
        ];
        for (plain, encoded) in cases.iter() {
            assert_eq!(base32_encode(plain.as_bytes()), *encoded);
            assert_eq!(base32_decode(encoded), Some(plain.as_bytes().to_vec()));
        }
    }

    #[test]
    fn base32_refuses_bad_text() {
        for bad in ["M", "MZX", "MZXW6Y", "M1", "M0", "M8", "M9", "MY=", "M Y", "MZ"] {
            assert_eq!(base32_decode(bad), None, "{}", bad);
        }
        assert_eq!(base32_decode("mzxw6ytboi"), Some(b"foobar".to_vec()));
    }

    #[test]
    fn known_answer_from_the_python_model() {
        assert_eq!(sample().encode().unwrap(), KNOWN_ANSWER);
    }

    #[test]
    fn round_trip() {
        let decoded = InvitePayload::decode(KNOWN_ANSWER).unwrap();
        assert_eq!(decoded, sample());
        let plain = InvitePayload { hints: Vec::new(), ..sample() };
        assert_eq!(InvitePayload::decode(&plain.encode().unwrap()).unwrap(), plain);
    }

    #[test]
    fn encode_refuses_bad_values() {
        let short = InvitePayload { secret: vec![7u8; 15], ..sample() };
        assert_eq!(short.encode(), Err(QrError::BadSecretLength));
        let long = InvitePayload { secret: vec![7u8; 65], ..sample() };
        assert_eq!(long.encode(), Err(QrError::BadSecretLength));
        let many = InvitePayload { hints: vec!["a".to_string(); 5], ..sample() };
        assert_eq!(many.encode(), Err(QrError::TooManyHints));
        let big = InvitePayload { hints: vec!["x".repeat(65)], ..sample() };
        assert_eq!(big.encode(), Err(QrError::BadHint));
        let spaced = InvitePayload { hints: vec!["has space".to_string()], ..sample() };
        assert_eq!(spaced.encode(), Err(QrError::BadHint));
        let empty = InvitePayload { hints: vec![String::new()], ..sample() };
        assert_eq!(empty.encode(), Err(QrError::BadHint));
    }

    #[test]
    fn decode_refuses_damaged_input() {
        assert_eq!(InvitePayload::decode("XYZ1:AAAA"), Err(QrError::BadPrefix));
        assert_eq!(InvitePayload::decode("RLD1:1"), Err(QrError::BadEncoding));
        let data = raw_bytes(KNOWN_ANSWER);

        let mut other_version = data.clone();
        other_version[0] = 2;
        assert_eq!(InvitePayload::decode(&text_of(&other_version)), Err(QrError::UnsupportedVersion));

        let mut extra = data.clone();
        extra.push(0);
        assert_eq!(InvitePayload::decode(&text_of(&extra)), Err(QrError::TrailingBytes));

        let cut = &data[..data.len() - 3];
        assert_eq!(InvitePayload::decode(&text_of(cut)), Err(QrError::Truncated));

        // the secret length byte sits after version (1) + inviter (16) + expiry (8) + scope (2)
        let mut weak = data.clone();
        weak[27] = 8;
        assert_eq!(InvitePayload::decode(&text_of(&weak)), Err(QrError::BadSecretLength));

        let count_at = 28 + sample().secret.len();
        let mut many = data.clone();
        many[count_at] = 5;
        assert_eq!(InvitePayload::decode(&text_of(&many)), Err(QrError::TooManyHints));
    }

    #[test]
    fn time_checks() {
        let p = InvitePayload { expires_at: 1000, ..sample() };
        assert_eq!(p.check_time(1000), Ok(()));
        assert_eq!(p.check_time(1030), Ok(()));
        assert_eq!(p.check_time(1031), Err(QrError::Expired));
        let far_ok = InvitePayload { expires_at: 1330, ..sample() };
        assert_eq!(far_ok.check_time(1000), Ok(()));
        let far_bad = InvitePayload { expires_at: 1331, ..sample() };
        assert_eq!(far_bad.check_time(1000), Err(QrError::TooFarInFuture));
    }

    #[test]
    fn the_secret_never_appears_in_debug_output() {
        let text = format!("{:?}", sample());
        assert!(text.contains("redacted"));
        assert!(!text.contains("RLD-test-secret"));
    }
}
