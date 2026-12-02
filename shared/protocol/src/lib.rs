// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! RemoteLinkDesk wire protocol, Phase 1.
//!
//! Strict, versioned framing with hard size limits. Anything malformed is
//! rejected and never guessed (docs/v2/14, docs/v2/12 T-04 and T-05).
//! This crate contains NO cryptography. Encryption and authentication wrap
//! these frames in a later phase using audited libraries only.
//!
//! Frame layout (big endian):
//! `version u16 | session_id u64 | message_id u64 | counter u64 | kind u8 | len u32 | payload`

pub const PROTOCOL_VERSION: u16 = 1;
pub const HEADER_LEN: usize = 31;
/// Hard cap for one control frame payload.
pub const MAX_PAYLOAD: usize = 64 * 1024;
pub const MAX_CAPABILITIES: usize = 64;

/// Priority classes P0..P4 from docs/v2/13.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum StreamClass {
    Control,
    Audio,
    Video,
    Clipboard,
    Bulk,
}

impl StreamClass {
    /// 0 is the highest priority.
    pub fn priority(self) -> u8 {
        match self {
            StreamClass::Control => 0,
            StreamClass::Audio => 1,
            StreamClass::Video => 2,
            StreamClass::Clipboard => 3,
            StreamClass::Bulk => 4,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DecodeError {
    Truncated,
    BadVersion(u16),
    UnknownKind(u8),
    PayloadTooLarge(usize),
    TrailingBytes,
    InvalidField,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EncodeError {
    TooManyCapabilities,
    PayloadTooLarge,
}

/// 32 secret bytes. They never show in `Debug` output, so they cannot leak into logs.
#[derive(Clone, PartialEq, Eq)]
pub struct SecretBytes(pub [u8; 32]);

impl std::fmt::Debug for SecretBytes {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("SecretBytes(<redacted>)")
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Message {
    Hello { device_id: [u8; 16], capabilities: Vec<u16> },
    Ping { nonce: u64 },
    Pong { nonce: u64 },
    Disconnect { reason: u8 },
    CapabilityRequest { capability: u16 },
    CapabilityResult { capability: u16, granted: bool },
    /// The pair secret (docs/v2/05 step 5). Only ever sent inside the encrypted channel, once.
    PairSecret { secret: SecretBytes },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Envelope {
    pub version: u16,
    pub session_id: u64,
    pub message_id: u64,
    pub counter: u64,
    pub message: Message,
}

struct Reader<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    fn new(buf: &'a [u8]) -> Self {
        Reader { buf, pos: 0 }
    }

    fn take(&mut self, n: usize) -> Result<&'a [u8], DecodeError> {
        let end = self.pos.checked_add(n).ok_or(DecodeError::Truncated)?;
        if end > self.buf.len() {
            return Err(DecodeError::Truncated);
        }
        let slice = &self.buf[self.pos..end];
        self.pos = end;
        Ok(slice)
    }

    fn u8(&mut self) -> Result<u8, DecodeError> {
        Ok(self.take(1)?[0])
    }

    fn u16(&mut self) -> Result<u16, DecodeError> {
        let b = self.take(2)?;
        Ok(u16::from_be_bytes([b[0], b[1]]))
    }

    fn u32(&mut self) -> Result<u32, DecodeError> {
        let b = self.take(4)?;
        Ok(u32::from_be_bytes([b[0], b[1], b[2], b[3]]))
    }

    fn u64(&mut self) -> Result<u64, DecodeError> {
        let b = self.take(8)?;
        let mut a = [0u8; 8];
        a.copy_from_slice(b);
        Ok(u64::from_be_bytes(a))
    }

    fn finished(&self) -> bool {
        self.pos == self.buf.len()
    }
}

impl Message {
    pub fn kind(&self) -> u8 {
        match self {
            Message::Hello { .. } => 1,
            Message::Ping { .. } => 2,
            Message::Pong { .. } => 3,
            Message::Disconnect { .. } => 4,
            Message::CapabilityRequest { .. } => 5,
            Message::CapabilityResult { .. } => 6,
            Message::PairSecret { .. } => 7,
        }
    }

    /// Every message in this crate is a control message.
    pub fn stream_class(&self) -> StreamClass {
        StreamClass::Control
    }

    fn encode_payload(&self, out: &mut Vec<u8>) -> Result<(), EncodeError> {
        match self {
            Message::Hello { device_id, capabilities } => {
                if capabilities.len() > MAX_CAPABILITIES {
                    return Err(EncodeError::TooManyCapabilities);
                }
                out.extend_from_slice(device_id);
                out.extend_from_slice(&(capabilities.len() as u16).to_be_bytes());
                for c in capabilities {
                    out.extend_from_slice(&c.to_be_bytes());
                }
            }
            Message::Ping { nonce } => out.extend_from_slice(&nonce.to_be_bytes()),
            Message::Pong { nonce } => out.extend_from_slice(&nonce.to_be_bytes()),
            Message::Disconnect { reason } => out.push(*reason),
            Message::CapabilityRequest { capability } => {
                out.extend_from_slice(&capability.to_be_bytes());
            }
            Message::CapabilityResult { capability, granted } => {
                out.extend_from_slice(&capability.to_be_bytes());
                out.push(if *granted { 1 } else { 0 });
            }
            Message::PairSecret { secret } => out.extend_from_slice(&secret.0),
        }
        Ok(())
    }

    fn decode_payload(kind: u8, payload: &[u8]) -> Result<Message, DecodeError> {
        let mut r = Reader::new(payload);
        let message = match kind {
            1 => {
                let id_bytes = r.take(16)?;
                let mut device_id = [0u8; 16];
                device_id.copy_from_slice(id_bytes);
                let count = r.u16()? as usize;
                if count > MAX_CAPABILITIES {
                    return Err(DecodeError::InvalidField);
                }
                let mut capabilities: Vec<u16> = Vec::with_capacity(count);
                for _ in 0..count {
                    let c = r.u16()?;
                    if capabilities.contains(&c) {
                        return Err(DecodeError::InvalidField);
                    }
                    capabilities.push(c);
                }
                Message::Hello { device_id, capabilities }
            }
            2 => Message::Ping { nonce: r.u64()? },
            3 => Message::Pong { nonce: r.u64()? },
            4 => Message::Disconnect { reason: r.u8()? },
            5 => Message::CapabilityRequest { capability: r.u16()? },
            6 => {
                let capability = r.u16()?;
                let granted = match r.u8()? {
                    0 => false,
                    1 => true,
                    _ => return Err(DecodeError::InvalidField),
                };
                Message::CapabilityResult { capability, granted }
            }
            7 => {
                let bytes = r.take(32)?;
                let mut secret = [0u8; 32];
                secret.copy_from_slice(bytes);
                if secret.iter().all(|b| *b == 0) {
                    return Err(DecodeError::InvalidField);
                }
                Message::PairSecret { secret: SecretBytes(secret) }
            }
            other => return Err(DecodeError::UnknownKind(other)),
        };
        if !r.finished() {
            return Err(DecodeError::InvalidField);
        }
        Ok(message)
    }
}

/// Encode one frame.
pub fn encode(env: &Envelope) -> Result<Vec<u8>, EncodeError> {
    let mut payload: Vec<u8> = Vec::new();
    env.message.encode_payload(&mut payload)?;
    if payload.len() > MAX_PAYLOAD {
        return Err(EncodeError::PayloadTooLarge);
    }
    let mut out: Vec<u8> = Vec::with_capacity(HEADER_LEN + payload.len());
    out.extend_from_slice(&PROTOCOL_VERSION.to_be_bytes());
    out.extend_from_slice(&env.session_id.to_be_bytes());
    out.extend_from_slice(&env.message_id.to_be_bytes());
    out.extend_from_slice(&env.counter.to_be_bytes());
    out.push(env.message.kind());
    out.extend_from_slice(&(payload.len() as u32).to_be_bytes());
    out.extend_from_slice(&payload);
    Ok(out)
}

/// Decode exactly one frame. The input must be one whole frame, nothing more.
pub fn decode(bytes: &[u8]) -> Result<Envelope, DecodeError> {
    if bytes.len() < HEADER_LEN {
        return Err(DecodeError::Truncated);
    }
    let mut r = Reader::new(&bytes[..HEADER_LEN]);
    let version = r.u16()?;
    let session_id = r.u64()?;
    let message_id = r.u64()?;
    let counter = r.u64()?;
    let kind = r.u8()?;
    let len = r.u32()? as usize;
    if version != PROTOCOL_VERSION {
        return Err(DecodeError::BadVersion(version));
    }
    if len > MAX_PAYLOAD {
        return Err(DecodeError::PayloadTooLarge(len));
    }
    let total = HEADER_LEN + len;
    if bytes.len() < total {
        return Err(DecodeError::Truncated);
    }
    if bytes.len() > total {
        return Err(DecodeError::TrailingBytes);
    }
    let message = Message::decode_payload(kind, &bytes[HEADER_LEN..total])?;
    Ok(Envelope { version, session_id, message_id, counter, message })
}

/// Sliding replay window of 64 counters (docs/v2/12 T-04).
#[derive(Debug, Clone)]
pub struct ReplayWindow {
    highest: u64,
    bitmap: u64,
    started: bool,
}

impl ReplayWindow {
    pub fn new() -> Self {
        ReplayWindow { highest: 0, bitmap: 0, started: false }
    }

    /// Returns true if the counter is new and records it; false if it is a
    /// replay or too old to judge.
    pub fn check_and_update(&mut self, counter: u64) -> bool {
        if !self.started {
            self.started = true;
            self.highest = counter;
            self.bitmap = 1;
            return true;
        }
        if counter > self.highest {
            let shift = counter - self.highest;
            self.bitmap = if shift >= 64 { 0 } else { self.bitmap << (shift as u32) };
            self.bitmap |= 1;
            self.highest = counter;
            return true;
        }
        let offset = self.highest - counter;
        if offset >= 64 {
            return false;
        }
        let mask = 1u64 << (offset as u32);
        if self.bitmap & mask != 0 {
            return false;
        }
        self.bitmap |= mask;
        true
    }
}

impl Default for ReplayWindow {
    fn default() -> Self {
        ReplayWindow::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // Known-answer vectors produced by tools/reference-model (verified there).
    const KAT_PING: &str = "000100000000000000070000000000000009000000000000000b02000000080000000000000001";
    const KAT_HELLO: &str = "000100000000000000070000000000000009000000000000000b010000001803030303030303030303030303030303000300010002000a";
    const KAT_CAPRES: &str = "000100000000000000070000000000000009000000000000000b0600000003002801";

    fn from_hex(s: &str) -> Vec<u8> {
        let mut out = Vec::new();
        let bytes = s.as_bytes();
        let mut i = 0;
        while i + 1 < bytes.len() {
            let pair = std::str::from_utf8(&bytes[i..i + 2]).unwrap();
            out.push(u8::from_str_radix(pair, 16).unwrap());
            i += 2;
        }
        out
    }

    fn env(message: Message) -> Envelope {
        Envelope { version: PROTOCOL_VERSION, session_id: 7, message_id: 9, counter: 11, message }
    }

    #[test]
    fn known_answer_vectors_decode_and_encode_identically() {
        let ping = env(Message::Ping { nonce: 1 });
        assert_eq!(encode(&ping).unwrap(), from_hex(KAT_PING));
        assert_eq!(decode(&from_hex(KAT_PING)).unwrap(), ping);

        let hello = env(Message::Hello { device_id: [3u8; 16], capabilities: vec![1, 2, 10] });
        assert_eq!(encode(&hello).unwrap(), from_hex(KAT_HELLO));
        assert_eq!(decode(&from_hex(KAT_HELLO)).unwrap(), hello);

        let cap = env(Message::CapabilityResult { capability: 40, granted: true });
        assert_eq!(encode(&cap).unwrap(), from_hex(KAT_CAPRES));
        assert_eq!(decode(&from_hex(KAT_CAPRES)).unwrap(), cap);
    }

    #[test]
    fn round_trip_all_messages() {
        let msgs = vec![
            Message::Hello { device_id: [3u8; 16], capabilities: vec![1, 2, 10] },
            Message::Ping { nonce: 42 },
            Message::Pong { nonce: 42 },
            Message::Disconnect { reason: 2 },
            Message::CapabilityRequest { capability: 40 },
            Message::CapabilityResult { capability: 40, granted: true },
            Message::CapabilityResult { capability: 40, granted: false },
        ];
        for m in msgs {
            let e = env(m);
            let bytes = encode(&e).unwrap();
            assert_eq!(decode(&bytes).unwrap(), e);
        }
    }

    #[test]
    fn truncated_is_rejected_at_every_length() {
        let bytes = encode(&env(Message::Hello { device_id: [1u8; 16], capabilities: vec![1, 2] })).unwrap();
        for n in 0..bytes.len() {
            assert!(decode(&bytes[..n]).is_err());
        }
    }

    #[test]
    fn trailing_bytes_rejected() {
        let mut bytes = encode(&env(Message::Ping { nonce: 1 })).unwrap();
        bytes.push(0);
        assert_eq!(decode(&bytes), Err(DecodeError::TrailingBytes));
    }

    #[test]
    fn bad_version_rejected() {
        let mut bytes = encode(&env(Message::Ping { nonce: 1 })).unwrap();
        bytes[0] = 0;
        bytes[1] = 9;
        assert_eq!(decode(&bytes), Err(DecodeError::BadVersion(9)));
    }

    #[test]
    fn unknown_kind_rejected() {
        let mut bytes = encode(&env(Message::Ping { nonce: 1 })).unwrap();
        bytes[26] = 200; // kind byte
        assert_eq!(decode(&bytes), Err(DecodeError::UnknownKind(200)));
    }

    #[test]
    fn oversize_payload_rejected_before_reading() {
        let mut bytes = encode(&env(Message::Ping { nonce: 1 })).unwrap();
        let big = (MAX_PAYLOAD as u32 + 1).to_be_bytes();
        bytes[27..31].copy_from_slice(&big);
        assert_eq!(decode(&bytes), Err(DecodeError::PayloadTooLarge(MAX_PAYLOAD + 1)));
    }

    #[test]
    fn duplicate_capabilities_rejected() {
        let mut bytes = encode(&env(Message::Hello { device_id: [1u8; 16], capabilities: vec![1, 2] })).unwrap();
        // payload starts at 31: device id 31..47, count 47..49, first cap 49..51, second cap 51..53
        let first = [bytes[49], bytes[50]];
        bytes[51] = first[0];
        bytes[52] = first[1];
        assert_eq!(decode(&bytes), Err(DecodeError::InvalidField));
    }

    #[test]
    fn too_many_capabilities_cannot_be_encoded() {
        let caps: Vec<u16> = (0..(MAX_CAPABILITIES as u16 + 1)).collect();
        let e = env(Message::Hello { device_id: [0u8; 16], capabilities: caps });
        assert_eq!(encode(&e), Err(EncodeError::TooManyCapabilities));
    }

    #[test]
    fn bad_bool_rejected() {
        let mut bytes = encode(&env(Message::CapabilityResult { capability: 1, granted: true })).unwrap();
        let last = bytes.len() - 1;
        bytes[last] = 2;
        assert_eq!(decode(&bytes), Err(DecodeError::InvalidField));
    }

    #[test]
    fn random_bytes_never_panic() {
        let mut x: u64 = 0x1234_5678_9abc_def0;
        let mut next = || {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            x
        };
        let valid = encode(&env(Message::Hello { device_id: [5u8; 16], capabilities: vec![1, 2, 3] })).unwrap();
        for _ in 0..5000 {
            let len = (next() % 80) as usize;
            let random: Vec<u8> = (0..len).map(|_| (next() & 0xff) as u8).collect();
            let _ = decode(&random);
            let mut mutated = valid.clone();
            let idx = (next() as usize) % mutated.len();
            mutated[idx] = (next() & 0xff) as u8;
            let _ = decode(&mutated);
        }
    }

    #[test]
    fn replay_window_behaviour() {
        let mut w = ReplayWindow::new();
        assert!(w.check_and_update(10));
        assert!(!w.check_and_update(10)); // replay
        assert!(w.check_and_update(9)); // late but new
        assert!(!w.check_and_update(9)); // replay of late
        assert!(w.check_and_update(11));
        assert!(w.check_and_update(200)); // big jump clears the window
        assert!(!w.check_and_update(10)); // now too old
        assert!(!w.check_and_update(200));
    }

    #[test]
    fn priorities_are_ordered() {
        assert!(StreamClass::Control.priority() < StreamClass::Audio.priority());
        assert!(StreamClass::Video.priority() < StreamClass::Bulk.priority());
    }

    // Same constant as tools/reference-model/test_pair_secret_model.py
    const KAT_PAIRSECRET: &str = "000100000000000000070000000000000009000000000000000b07000000200102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20";

    fn pair_secret_message() -> Message {
        let mut s = [0u8; 32];
        for (i, b) in s.iter_mut().enumerate() {
            *b = i as u8 + 1;
        }
        Message::PairSecret { secret: SecretBytes(s) }
    }

    #[test]
    fn pair_secret_known_answer_and_round_trip() {
        let e = env(pair_secret_message());
        let bytes = encode(&e).unwrap();
        assert_eq!(bytes, from_hex(KAT_PAIRSECRET));
        assert_eq!(decode(&bytes).unwrap(), e);
        assert_eq!(e.message.kind(), 7);
        assert_eq!(e.message.stream_class(), StreamClass::Control);
    }

    #[test]
    fn pair_secret_never_shows_in_debug_output() {
        let text = format!("{:?}", env(pair_secret_message()));
        assert!(text.contains("redacted"));
        assert!(!text.contains("[1, 2, 3"));
    }

    #[test]
    fn all_zero_or_cut_pair_secret_is_refused() {
        let zero = env(Message::PairSecret { secret: SecretBytes([0u8; 32]) });
        let bytes = encode(&zero).unwrap();
        assert_eq!(decode(&bytes), Err(DecodeError::InvalidField));
        let mut cut = encode(&env(pair_secret_message())).unwrap();
        cut.truncate(cut.len() - 1);
        assert_eq!(decode(&cut), Err(DecodeError::Truncated));
    }
}
