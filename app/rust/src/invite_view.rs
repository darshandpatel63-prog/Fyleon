// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! What the "pair with this device?" screen shows after a QR code was scanned.
//!
//! The view holds no secret. The scanned text itself contains the one-time secret, so the app
//! passes it straight back to the core when the user agrees, and never stores or logs it.

use rld_identity::qr::{InvitePayload, QrError};
use rld_identity::DeviceId;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InviteView {
    /// The inviter's key fingerprint, in groups of four, e.g. `0102-0304-...`.
    pub safety_number: String,
    pub seconds_left: u64,
    /// Where to try first. Not trusted; only shown on request.
    pub hints: Vec<String>,
    /// Rights the inviter asks for; `0` asks for nothing.
    pub scope: u16,
}

pub fn safety_number(id: &DeviceId) -> String {
    let mut out = String::with_capacity(39);
    for (i, pair) in id.chunks(2).enumerate() {
        if i > 0 {
            out.push('-');
        }
        out.push_str(&format!("{:02X}{:02X}", pair[0], pair[1]));
    }
    out
}

/// Reads scanned text (a trailing line break is fine) and refuses damaged or expired invites.
pub fn parse_invite_text(text: &str, now: u64) -> Result<InviteView, QrError> {
    let payload = InvitePayload::decode(text.trim())?;
    payload.check_time(now)?;
    Ok(InviteView {
        safety_number: safety_number(&payload.inviter),
        seconds_left: payload.expires_at.saturating_sub(now),
        hints: payload.hints.clone(),
        scope: payload.scope,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const SECRET: &[u8] = b"RLD-test-secret-0123456789abcdef";

    fn sample_text() -> String {
        InvitePayload {
            inviter: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16],
            secret: SECRET.to_vec(),
            expires_at: 1_700_000_300,
            scope: 3,
            hints: vec!["192.168.1.20:47600".to_string()],
        }
        .encode()
        .unwrap()
    }

    #[test]
    fn safety_number_is_grouped_in_fours() {
        let id: DeviceId = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16];
        assert_eq!(safety_number(&id), "0102-0304-0506-0708-090A-0B0C-0D0E-0F10");
    }

    #[test]
    fn a_good_invite_gives_a_view_without_the_secret() {
        let view = parse_invite_text(&sample_text(), 1_700_000_100).unwrap();
        assert_eq!(view.safety_number, "0102-0304-0506-0708-090A-0B0C-0D0E-0F10");
        assert_eq!(view.seconds_left, 200);
        assert_eq!(view.hints, vec!["192.168.1.20:47600".to_string()]);
        assert_eq!(view.scope, 3);
        let shown = format!("{:?}", view);
        assert!(!shown.contains("RLD-test-secret"));
    }

    #[test]
    fn a_line_break_after_the_scan_is_fine() {
        let text = format!("{}\r\n", sample_text());
        assert!(parse_invite_text(&text, 1_700_000_100).is_ok());
    }

    #[test]
    fn expired_or_damaged_text_is_an_error_not_a_panic() {
        assert_eq!(parse_invite_text(&sample_text(), 1_700_000_400), Err(QrError::Expired));
        assert_eq!(parse_invite_text("hello", 0), Err(QrError::BadPrefix));
        assert_eq!(parse_invite_text("", 0), Err(QrError::BadPrefix));
        assert_eq!(parse_invite_text("RLD1:!!!", 0), Err(QrError::BadEncoding));
    }

    #[test]
    fn version_is_the_crate_version() {
        assert_eq!(crate::core_version(), "0.0.1");
    }
}
