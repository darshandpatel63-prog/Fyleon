// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The two clipboard messages and their wire format (tools/reference-model/clipsync_model.py).
//!
//! `kind u8 | seq u64 | body`, all numbers big endian. The carrier delimits the messages, so a
//! message is always decoded from exactly its own bytes.
//!
//! | kind | message | body |
//! |---|---|---|
//! | 1 | Push | `item_kind u8` (0 Text, 1 RichText, 2 Image, 3 FileList), `data_len u32`, data |
//! | 2 | Reply | `result u8` (0 Stored, 1 NotAllowed, 2 TooLarge, 3 BadData, 4 TooFast) |
//!
//! Text and RichText must be valid UTF-8; data is never empty; data is at most 8 MiB (the largest
//! item the clipboard rules allow, an image). The per-kind limits (for example 1 MiB for text) are
//! applied by the session, which tells the other side with a `Reply`. A sensitive item has no wire
//! form: nothing in this format can say "sensitive", because such an item is never sent.

use rld_clipboard::{ItemKind, MAX_SYNC_IMAGE};

pub const MAX_DATA: usize = MAX_SYNC_IMAGE;
pub const KIND_PUSH: u8 = 1;
pub const KIND_REPLY: u8 = 2;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyResult {
    Stored,
    NotAllowed,
    TooLarge,
    BadData,
    TooFast,
}

impl ReplyResult {
    pub fn code(self) -> u8 {
        match self {
            ReplyResult::Stored => 0,
            ReplyResult::NotAllowed => 1,
            ReplyResult::TooLarge => 2,
            ReplyResult::BadData => 3,
            ReplyResult::TooFast => 4,
        }
    }

    pub fn from_code(code: u8) -> Option<ReplyResult> {
        match code {
            0 => Some(ReplyResult::Stored),
            1 => Some(ReplyResult::NotAllowed),
            2 => Some(ReplyResult::TooLarge),
            3 => Some(ReplyResult::BadData),
            4 => Some(ReplyResult::TooFast),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipSyncError {
    Truncated,
    UnknownKind(u8),
    UnknownItemKind(u8),
    UnknownResult(u8),
    TrailingBytes,
    TooLarge,
    EmptyData,
    InvalidUtf8,
    /// `send_now`: no such item (or it has expired).
    ItemNotFound,
    /// `send_now`: the item came from this very peer.
    BackToOrigin,
    /// `send_now`: this peer is not allowed to receive from this device.
    NotAllowed,
    /// `send_now`: the item is sensitive and is never sent.
    Sensitive,
    /// `send_now`: the item is empty, or text that is not valid UTF-8.
    InvalidData,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Message {
    Push { seq: u64, kind: ItemKind, data: Vec<u8> },
    Reply { seq: u64, result: ReplyResult },
}

pub fn is_text(kind: ItemKind) -> bool {
    kind == ItemKind::Text || kind == ItemKind::RichText
}

/// Not empty, and text kinds must be valid UTF-8.
pub fn payload_ok(kind: ItemKind, data: &[u8]) -> bool {
    if data.is_empty() {
        return false;
    }
    if is_text(kind) && std::str::from_utf8(data).is_err() {
        return false;
    }
    true
}

fn kind_code(kind: ItemKind) -> u8 {
    match kind {
        ItemKind::Text => 0,
        ItemKind::RichText => 1,
        ItemKind::Image => 2,
        ItemKind::FileList => 3,
    }
}

fn kind_from_code(code: u8) -> Option<ItemKind> {
    match code {
        0 => Some(ItemKind::Text),
        1 => Some(ItemKind::RichText),
        2 => Some(ItemKind::Image),
        3 => Some(ItemKind::FileList),
        _ => None,
    }
}

struct Reader<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    fn new(buf: &'a [u8]) -> Self {
        Reader { buf, pos: 0 }
    }

    fn take(&mut self, n: usize) -> Result<&'a [u8], ClipSyncError> {
        let end = self.pos.checked_add(n).ok_or(ClipSyncError::Truncated)?;
        if end > self.buf.len() {
            return Err(ClipSyncError::Truncated);
        }
        let slice = &self.buf[self.pos..end];
        self.pos = end;
        Ok(slice)
    }

    fn u8(&mut self) -> Result<u8, ClipSyncError> {
        Ok(self.take(1)?[0])
    }

    fn u32(&mut self) -> Result<u32, ClipSyncError> {
        let b = self.take(4)?;
        Ok(u32::from_be_bytes([b[0], b[1], b[2], b[3]]))
    }

    fn u64(&mut self) -> Result<u64, ClipSyncError> {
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
    pub fn seq(&self) -> u64 {
        match self {
            Message::Push { seq, .. } => *seq,
            Message::Reply { seq, .. } => *seq,
        }
    }

    pub fn encode(&self) -> Result<Vec<u8>, ClipSyncError> {
        let mut out: Vec<u8> = Vec::new();
        match self {
            Message::Push { seq, kind, data } => {
                if data.is_empty() {
                    return Err(ClipSyncError::EmptyData);
                }
                if data.len() > MAX_DATA {
                    return Err(ClipSyncError::TooLarge);
                }
                if !payload_ok(*kind, data) {
                    return Err(ClipSyncError::InvalidUtf8);
                }
                out.push(KIND_PUSH);
                out.extend_from_slice(&seq.to_be_bytes());
                out.push(kind_code(*kind));
                out.extend_from_slice(&(data.len() as u32).to_be_bytes());
                out.extend_from_slice(data);
            }
            Message::Reply { seq, result } => {
                out.push(KIND_REPLY);
                out.extend_from_slice(&seq.to_be_bytes());
                out.push(result.code());
            }
        }
        Ok(out)
    }

    pub fn decode(data: &[u8]) -> Result<Message, ClipSyncError> {
        let mut r = Reader::new(data);
        let kind = r.u8()?;
        if kind != KIND_PUSH && kind != KIND_REPLY {
            return Err(ClipSyncError::UnknownKind(kind));
        }
        let seq = r.u64()?;
        let msg = if kind == KIND_PUSH {
            let code = r.u8()?;
            let item_kind = match kind_from_code(code) {
                Some(k) => k,
                None => return Err(ClipSyncError::UnknownItemKind(code)),
            };
            let len = r.u32()? as usize;
            if len == 0 {
                return Err(ClipSyncError::EmptyData);
            }
            if len > MAX_DATA {
                return Err(ClipSyncError::TooLarge);
            }
            let body = r.take(len)?.to_vec();
            if !payload_ok(item_kind, &body) {
                return Err(ClipSyncError::InvalidUtf8);
            }
            Message::Push { seq, kind: item_kind, data: body }
        } else {
            let code = r.u8()?;
            let result = match ReplyResult::from_code(code) {
                Some(x) => x,
                None => return Err(ClipSyncError::UnknownResult(code)),
            };
            Message::Reply { seq, result }
        };
        if !r.finished() {
            return Err(ClipSyncError::TrailingBytes);
        }
        Ok(msg)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // The same strings are constants in tools/reference-model/test_clipsync_model.py
    const KAT_PUSH_TEXT: &str = "01000000000000000500000000026869";
    const KAT_PUSH_IMAGE: &str = "0100000000000000060200000003000102";
    const KAT_PUSH_FILES: &str = "010000000000000007030000000161";
    const KAT_REPLY: &str = "02000000000000000500";
    const KAT_REPLY_FAST: &str = "02000000000000000904";

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    fn unhex(s: &str) -> Vec<u8> {
        (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
    }

    fn err_of(data: &[u8]) -> ClipSyncError {
        Message::decode(data).unwrap_err()
    }

    fn head(kind: u8) -> Vec<u8> {
        let mut v: Vec<u8> = vec![kind];
        v.extend_from_slice(&5u64.to_be_bytes());
        v
    }

    #[test]
    fn known_answers() {
        let cases: Vec<(Message, &str)> = vec![
            (Message::Push { seq: 5, kind: ItemKind::Text, data: b"hi".to_vec() }, KAT_PUSH_TEXT),
            (Message::Push { seq: 6, kind: ItemKind::Image, data: vec![0, 1, 2] }, KAT_PUSH_IMAGE),
            (Message::Push { seq: 7, kind: ItemKind::FileList, data: b"a".to_vec() }, KAT_PUSH_FILES),
            (Message::Reply { seq: 5, result: ReplyResult::Stored }, KAT_REPLY),
            (Message::Reply { seq: 9, result: ReplyResult::TooFast }, KAT_REPLY_FAST),
        ];
        for (msg, kat) in cases {
            assert_eq!(hex(&msg.encode().unwrap()), kat);
            assert_eq!(Message::decode(&unhex(kat)).unwrap(), msg);
        }
    }

    #[test]
    fn decode_refuses_bad_input() {
        assert_eq!(err_of(&[]), ClipSyncError::Truncated);
        assert_eq!(err_of(&head(0)), ClipSyncError::UnknownKind(0));
        assert_eq!(err_of(&head(3)), ClipSyncError::UnknownKind(3));
        let push = unhex(KAT_PUSH_TEXT);
        assert_eq!(err_of(&push[..push.len() - 1]), ClipSyncError::Truncated);
        let mut longer = push.clone();
        longer.push(b'x');
        assert_eq!(err_of(&longer), ClipSyncError::TrailingBytes);
        let mut reply = unhex(KAT_REPLY);
        reply.push(b'x');
        assert_eq!(err_of(&reply), ClipSyncError::TrailingBytes);

        let mut bad_kind = head(KIND_PUSH);
        bad_kind.push(4);
        bad_kind.extend_from_slice(&1u32.to_be_bytes());
        bad_kind.push(b'x');
        assert_eq!(err_of(&bad_kind), ClipSyncError::UnknownItemKind(4));

        let mut empty = head(KIND_PUSH);
        empty.push(0);
        empty.extend_from_slice(&0u32.to_be_bytes());
        assert_eq!(err_of(&empty), ClipSyncError::EmptyData);

        let mut big = head(KIND_PUSH);
        big.push(2);
        big.extend_from_slice(&(MAX_DATA as u32 + 1).to_be_bytes());
        assert_eq!(err_of(&big), ClipSyncError::TooLarge);

        let mut bad_text = head(KIND_PUSH);
        bad_text.push(0);
        bad_text.extend_from_slice(&1u32.to_be_bytes());
        bad_text.push(0xFF);
        assert_eq!(err_of(&bad_text), ClipSyncError::InvalidUtf8);

        let mut bad_rich = head(KIND_PUSH);
        bad_rich.push(1);
        bad_rich.extend_from_slice(&2u32.to_be_bytes());
        bad_rich.extend_from_slice(&[0xC3, 0x28]);
        assert_eq!(err_of(&bad_rich), ClipSyncError::InvalidUtf8);

        let mut bad_result = head(KIND_REPLY);
        bad_result.push(5);
        assert_eq!(err_of(&bad_result), ClipSyncError::UnknownResult(5));

        // an image may contain any bytes
        let mut image = head(KIND_PUSH);
        image.push(2);
        image.extend_from_slice(&1u32.to_be_bytes());
        image.push(0xFF);
        assert_eq!(
            Message::decode(&image).unwrap(),
            Message::Push { seq: 5, kind: ItemKind::Image, data: vec![0xFF] }
        );
    }

    #[test]
    fn encode_refuses_bad_input() {
        let bad: Vec<Message> = vec![
            Message::Push { seq: 1, kind: ItemKind::Text, data: Vec::new() },
            Message::Push { seq: 1, kind: ItemKind::Image, data: vec![0u8; MAX_DATA + 1] },
            Message::Push { seq: 1, kind: ItemKind::Text, data: vec![0xFF] },
            Message::Push { seq: 1, kind: ItemKind::RichText, data: vec![0xC3, 0x28] },
        ];
        for m in bad {
            assert!(m.encode().is_err());
        }
    }

    #[test]
    fn largest_legal_push_round_trips() {
        let msg = Message::Push { seq: u64::MAX, kind: ItemKind::Image, data: vec![0u8; MAX_DATA] };
        assert_eq!(Message::decode(&msg.encode().unwrap()).unwrap(), msg);
        assert_eq!(msg.seq(), u64::MAX);
    }

    #[test]
    fn reply_codes_round_trip() {
        for code in 0u8..5 {
            let r = ReplyResult::from_code(code).unwrap();
            assert_eq!(r.code(), code);
        }
        assert!(ReplyResult::from_code(5).is_none());
    }
}
