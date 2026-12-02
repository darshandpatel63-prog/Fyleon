// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The messages of one file transfer and their wire format (tools/reference-model/xfer_model.py).
//!
//! `kind u8 | transfer_id u64 | body`, all numbers big endian. The carrier (one stream of the secure
//! channel) delimits the messages, so a message is always decoded from exactly its own bytes.
//!
//! | kind | message | body |
//! |---|---|---|
//! | 1 | Offer | `chunk_size u32`, `file_count u16`, per file `path_len u16`, path (UTF-8), `size u64` |
//! | 2 | Accept | nothing |
//! | 3 | Reject | `reason u8` |
//! | 4 | Want | `file_index u32`, `map_len u32`, map (a `ChunkMap`, bit set = chunk already there) |
//! | 5 | Chunk | `file_index u32`, `chunk_index u32`, `data_len u32`, data |
//! | 6 | FileEnd | `file_index u32`, SHA-256 of the whole file (32 bytes) |
//! | 7 | FileResult | `file_index u32`, `ok u8` (0 or 1) |
//! | 8 | Cancel | `reason u8` |
//!
//! Decoding checks every field and refuses anything else. The meaning of the names (no `..`, no
//! absolute paths, no reserved names) is checked by the receiver with `rld_transfer`, not here.

use rld_transfer::MAX_PATH_BYTES;

pub const MIN_CHUNK: u32 = 16 * 1024;
pub const MAX_CHUNK: u32 = 1024 * 1024;
pub const DEFAULT_CHUNK: u32 = 256 * 1024;
pub const MAX_FILES: usize = 10_000;
pub const MAX_MAP_BYTES: usize = 1024 * 1024;

pub const KIND_OFFER: u8 = 1;
pub const KIND_ACCEPT: u8 = 2;
pub const KIND_REJECT: u8 = 3;
pub const KIND_WANT: u8 = 4;
pub const KIND_CHUNK: u8 = 5;
pub const KIND_FILE_END: u8 = 6;
pub const KIND_FILE_RESULT: u8 = 7;
pub const KIND_CANCEL: u8 = 8;

/// Reason codes of `Reject` and `Cancel` (and of the `Aborted` actions).
pub mod reason {
    pub const USER_CANCELLED: u8 = 0;
    pub const DECLINED: u8 = 1;
    /// Refused by the plan or by the owner's limits (too many files, too big, same name twice).
    pub const POLICY: u8 = 2;
    /// A bad name, a bad chunk size or an empty offer.
    pub const INVALID: u8 = 3;
    pub const BUSY: u8 = 4;
    pub const NO_SPACE: u8 = 5;
    pub const PROTOCOL: u8 = 6;
    pub const FAILED: u8 = 7;
    pub const MAX: u8 = 7;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum XferError {
    Truncated,
    UnknownKind(u8),
    TrailingBytes,
    TooLarge,
    InvalidField,
    BadChunkSize,
    BadFileCount,
    BadPath,
    WrongState,
    NeedsConfirm,
    OutOfRange,
    BadLength,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FileSpec {
    /// Relative path written with `/`.
    pub path: String,
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Message {
    Offer { transfer_id: u64, chunk_size: u32, files: Vec<FileSpec> },
    Accept { transfer_id: u64 },
    Reject { transfer_id: u64, reason: u8 },
    Want { transfer_id: u64, file_index: u32, map: Vec<u8> },
    Chunk { transfer_id: u64, file_index: u32, chunk_index: u32, data: Vec<u8> },
    FileEnd { transfer_id: u64, file_index: u32, hash: [u8; 32] },
    FileResult { transfer_id: u64, file_index: u32, ok: bool },
    Cancel { transfer_id: u64, reason: u8 },
}

struct Reader<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    fn new(buf: &'a [u8]) -> Self {
        Reader { buf, pos: 0 }
    }

    fn take(&mut self, n: usize) -> Result<&'a [u8], XferError> {
        let end = self.pos.checked_add(n).ok_or(XferError::Truncated)?;
        if end > self.buf.len() {
            return Err(XferError::Truncated);
        }
        let slice = &self.buf[self.pos..end];
        self.pos = end;
        Ok(slice)
    }

    fn u8(&mut self) -> Result<u8, XferError> {
        Ok(self.take(1)?[0])
    }

    fn u16(&mut self) -> Result<u16, XferError> {
        let b = self.take(2)?;
        Ok(u16::from_be_bytes([b[0], b[1]]))
    }

    fn u32(&mut self) -> Result<u32, XferError> {
        let b = self.take(4)?;
        Ok(u32::from_be_bytes([b[0], b[1], b[2], b[3]]))
    }

    fn u64(&mut self) -> Result<u64, XferError> {
        let b = self.take(8)?;
        let mut a = [0u8; 8];
        a.copy_from_slice(b);
        Ok(u64::from_be_bytes(a))
    }

    fn finished(&self) -> bool {
        self.pos == self.buf.len()
    }
}

fn check_reason(code: u8) -> Result<(), XferError> {
    if code > reason::MAX {
        return Err(XferError::InvalidField);
    }
    Ok(())
}

impl Message {
    pub fn transfer_id(&self) -> u64 {
        match self {
            Message::Offer { transfer_id, .. } => *transfer_id,
            Message::Accept { transfer_id } => *transfer_id,
            Message::Reject { transfer_id, .. } => *transfer_id,
            Message::Want { transfer_id, .. } => *transfer_id,
            Message::Chunk { transfer_id, .. } => *transfer_id,
            Message::FileEnd { transfer_id, .. } => *transfer_id,
            Message::FileResult { transfer_id, .. } => *transfer_id,
            Message::Cancel { transfer_id, .. } => *transfer_id,
        }
    }

    pub fn encode(&self) -> Result<Vec<u8>, XferError> {
        let mut out: Vec<u8> = Vec::new();
        match self {
            Message::Offer { transfer_id, chunk_size, files } => {
                if *chunk_size < MIN_CHUNK || *chunk_size > MAX_CHUNK {
                    return Err(XferError::BadChunkSize);
                }
                if files.is_empty() || files.len() > MAX_FILES {
                    return Err(XferError::BadFileCount);
                }
                out.push(KIND_OFFER);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.extend_from_slice(&chunk_size.to_be_bytes());
                out.extend_from_slice(&(files.len() as u16).to_be_bytes());
                for f in files {
                    let raw = f.path.as_bytes();
                    if raw.is_empty() || raw.len() > MAX_PATH_BYTES {
                        return Err(XferError::InvalidField);
                    }
                    out.extend_from_slice(&(raw.len() as u16).to_be_bytes());
                    out.extend_from_slice(raw);
                    out.extend_from_slice(&f.size.to_be_bytes());
                }
            }
            Message::Accept { transfer_id } => {
                out.push(KIND_ACCEPT);
                out.extend_from_slice(&transfer_id.to_be_bytes());
            }
            Message::Reject { transfer_id, reason: code } => {
                check_reason(*code)?;
                out.push(KIND_REJECT);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.push(*code);
            }
            Message::Want { transfer_id, file_index, map } => {
                if map.len() > MAX_MAP_BYTES {
                    return Err(XferError::TooLarge);
                }
                out.push(KIND_WANT);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.extend_from_slice(&file_index.to_be_bytes());
                out.extend_from_slice(&(map.len() as u32).to_be_bytes());
                out.extend_from_slice(map);
            }
            Message::Chunk { transfer_id, file_index, chunk_index, data } => {
                if data.is_empty() || data.len() > MAX_CHUNK as usize {
                    return Err(XferError::TooLarge);
                }
                out.push(KIND_CHUNK);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.extend_from_slice(&file_index.to_be_bytes());
                out.extend_from_slice(&chunk_index.to_be_bytes());
                out.extend_from_slice(&(data.len() as u32).to_be_bytes());
                out.extend_from_slice(data);
            }
            Message::FileEnd { transfer_id, file_index, hash } => {
                out.push(KIND_FILE_END);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.extend_from_slice(&file_index.to_be_bytes());
                out.extend_from_slice(hash);
            }
            Message::FileResult { transfer_id, file_index, ok } => {
                out.push(KIND_FILE_RESULT);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.extend_from_slice(&file_index.to_be_bytes());
                out.push(u8::from(*ok));
            }
            Message::Cancel { transfer_id, reason: code } => {
                check_reason(*code)?;
                out.push(KIND_CANCEL);
                out.extend_from_slice(&transfer_id.to_be_bytes());
                out.push(*code);
            }
        }
        Ok(out)
    }

    pub fn decode(data: &[u8]) -> Result<Message, XferError> {
        let mut r = Reader::new(data);
        let kind = r.u8()?;
        if kind < KIND_OFFER || kind > KIND_CANCEL {
            return Err(XferError::UnknownKind(kind));
        }
        let transfer_id = r.u64()?;
        let msg = match kind {
            KIND_OFFER => {
                let chunk_size = r.u32()?;
                if chunk_size < MIN_CHUNK || chunk_size > MAX_CHUNK {
                    return Err(XferError::BadChunkSize);
                }
                let count = usize::from(r.u16()?);
                if count == 0 || count > MAX_FILES {
                    return Err(XferError::BadFileCount);
                }
                let mut files: Vec<FileSpec> = Vec::with_capacity(count);
                for _ in 0..count {
                    let plen = usize::from(r.u16()?);
                    if plen == 0 || plen > MAX_PATH_BYTES {
                        return Err(XferError::InvalidField);
                    }
                    let raw = r.take(plen)?;
                    let path = match std::str::from_utf8(raw) {
                        Ok(s) => s.to_string(),
                        Err(_) => return Err(XferError::InvalidField),
                    };
                    let size = r.u64()?;
                    files.push(FileSpec { path, size });
                }
                Message::Offer { transfer_id, chunk_size, files }
            }
            KIND_ACCEPT => Message::Accept { transfer_id },
            KIND_REJECT => {
                let code = r.u8()?;
                check_reason(code)?;
                Message::Reject { transfer_id, reason: code }
            }
            KIND_WANT => {
                let file_index = r.u32()?;
                let len = r.u32()? as usize;
                if len > MAX_MAP_BYTES {
                    return Err(XferError::TooLarge);
                }
                let map = r.take(len)?.to_vec();
                Message::Want { transfer_id, file_index, map }
            }
            KIND_CHUNK => {
                let file_index = r.u32()?;
                let chunk_index = r.u32()?;
                let len = r.u32()? as usize;
                if len == 0 || len > MAX_CHUNK as usize {
                    return Err(XferError::TooLarge);
                }
                let bytes = r.take(len)?.to_vec();
                Message::Chunk { transfer_id, file_index, chunk_index, data: bytes }
            }
            KIND_FILE_END => {
                let file_index = r.u32()?;
                let raw = r.take(32)?;
                let mut hash = [0u8; 32];
                hash.copy_from_slice(raw);
                Message::FileEnd { transfer_id, file_index, hash }
            }
            KIND_FILE_RESULT => {
                let file_index = r.u32()?;
                let flag = r.u8()?;
                if flag > 1 {
                    return Err(XferError::InvalidField);
                }
                Message::FileResult { transfer_id, file_index, ok: flag == 1 }
            }
            KIND_CANCEL => {
                let code = r.u8()?;
                check_reason(code)?;
                Message::Cancel { transfer_id, reason: code }
            }
            _ => return Err(XferError::UnknownKind(kind)),
        };
        if !r.finished() {
            return Err(XferError::TrailingBytes);
        }
        Ok(msg)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // The same strings are constants in tools/reference-model/test_xfer_model.py
    const KAT_OFFER: &str = "0100000000000000070000400000010005612e7478740000000000000003";
    const KAT_ACCEPT: &str = "020000000000000007";
    const KAT_REJECT: &str = "03000000000000000701";
    const KAT_WANT: &str = "040000000000000007000000010000000105";
    const KAT_CHUNK: &str = "050000000000000007000000010000000200000003616263";
    const KAT_FILE_END: &str = "06000000000000000700000001000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f";
    const KAT_FILE_RESULT: &str = "0700000000000000070000000101";
    const KAT_CANCEL: &str = "08000000000000000700";

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    fn unhex(s: &str) -> Vec<u8> {
        (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
    }

    fn err_of(data: &[u8]) -> XferError {
        Message::decode(data).unwrap_err()
    }

    fn head(kind: u8) -> Vec<u8> {
        let mut v: Vec<u8> = vec![kind];
        v.extend_from_slice(&7u64.to_be_bytes());
        v
    }

    #[test]
    fn known_answers() {
        let mut h = [0u8; 32];
        for (i, b) in h.iter_mut().enumerate() {
            *b = i as u8;
        }
        let cases: Vec<(Message, &str)> = vec![
            (
                Message::Offer {
                    transfer_id: 7,
                    chunk_size: 16384,
                    files: vec![FileSpec { path: "a.txt".to_string(), size: 3 }],
                },
                KAT_OFFER,
            ),
            (Message::Accept { transfer_id: 7 }, KAT_ACCEPT),
            (Message::Reject { transfer_id: 7, reason: 1 }, KAT_REJECT),
            (Message::Want { transfer_id: 7, file_index: 1, map: vec![5] }, KAT_WANT),
            (Message::Chunk { transfer_id: 7, file_index: 1, chunk_index: 2, data: b"abc".to_vec() }, KAT_CHUNK),
            (Message::FileEnd { transfer_id: 7, file_index: 1, hash: h }, KAT_FILE_END),
            (Message::FileResult { transfer_id: 7, file_index: 1, ok: true }, KAT_FILE_RESULT),
            (Message::Cancel { transfer_id: 7, reason: 0 }, KAT_CANCEL),
        ];
        for (msg, kat) in cases {
            assert_eq!(hex(&msg.encode().unwrap()), kat);
            assert_eq!(Message::decode(&unhex(kat)).unwrap(), msg);
            assert_eq!(msg.transfer_id(), 7);
        }
    }

    #[test]
    fn decode_refuses_bad_input() {
        let good = unhex(KAT_CHUNK);
        assert_eq!(err_of(&[]), XferError::Truncated);
        assert_eq!(err_of(&[0u8; 9]), XferError::UnknownKind(0));
        let mut nine = vec![9u8];
        nine.extend_from_slice(&[0u8; 8]);
        assert_eq!(err_of(&nine), XferError::UnknownKind(9));
        assert_eq!(err_of(&good[..good.len() - 1]), XferError::Truncated);
        let mut longer = good.clone();
        longer.push(b'x');
        assert_eq!(err_of(&longer), XferError::TrailingBytes);
        let mut accept = unhex(KAT_ACCEPT);
        accept.push(b'x');
        assert_eq!(err_of(&accept), XferError::TrailingBytes);
        let mut reject = unhex(KAT_REJECT);
        let last = reject.len() - 1;
        reject[last] = 8;
        assert_eq!(err_of(&reject), XferError::InvalidField);
        let mut result = unhex(KAT_FILE_RESULT);
        let last = result.len() - 1;
        result[last] = 2;
        assert_eq!(err_of(&result), XferError::InvalidField);

        // Offer: chunk size 100, zero files, empty path, bad UTF-8
        let mut offer = head(KIND_OFFER);
        offer.extend_from_slice(&100u32.to_be_bytes());
        offer.extend_from_slice(&[0, 1]);
        assert_eq!(err_of(&offer), XferError::BadChunkSize);
        let mut offer = head(KIND_OFFER);
        offer.extend_from_slice(&16384u32.to_be_bytes());
        offer.extend_from_slice(&[0, 0]);
        assert_eq!(err_of(&offer), XferError::BadFileCount);
        let mut offer = head(KIND_OFFER);
        offer.extend_from_slice(&16384u32.to_be_bytes());
        offer.extend_from_slice(&[0, 1, 0, 0]);
        assert_eq!(err_of(&offer), XferError::InvalidField);
        let mut offer = head(KIND_OFFER);
        offer.extend_from_slice(&16384u32.to_be_bytes());
        offer.extend_from_slice(&[0, 1, 0, 1, 0xFF]);
        offer.extend_from_slice(&[0u8; 8]);
        assert_eq!(err_of(&offer), XferError::InvalidField);

        // Chunk with data_len 0 and over the limit (the data itself is never read)
        let mut chunk = head(KIND_CHUNK);
        chunk.extend_from_slice(&0u32.to_be_bytes());
        chunk.extend_from_slice(&0u32.to_be_bytes());
        let mut zero = chunk.clone();
        zero.extend_from_slice(&0u32.to_be_bytes());
        assert_eq!(err_of(&zero), XferError::TooLarge);
        let mut big = chunk.clone();
        big.extend_from_slice(&(MAX_CHUNK + 1).to_be_bytes());
        assert_eq!(err_of(&big), XferError::TooLarge);

        // Want with a map length over the limit
        let mut want = head(KIND_WANT);
        want.extend_from_slice(&0u32.to_be_bytes());
        want.extend_from_slice(&(MAX_MAP_BYTES as u32 + 1).to_be_bytes());
        assert_eq!(err_of(&want), XferError::TooLarge);
    }

    #[test]
    fn encode_refuses_bad_input() {
        let spec = |p: &str| FileSpec { path: p.to_string(), size: 1 };
        let long = "a".repeat(1025);
        let bad: Vec<Message> = vec![
            Message::Offer { transfer_id: 1, chunk_size: 100, files: vec![spec("a")] },
            Message::Offer { transfer_id: 1, chunk_size: MIN_CHUNK, files: Vec::new() },
            Message::Offer { transfer_id: 1, chunk_size: MIN_CHUNK, files: vec![spec("")] },
            Message::Offer { transfer_id: 1, chunk_size: MIN_CHUNK, files: vec![spec(long.as_str())] },
            Message::Reject { transfer_id: 1, reason: 8 },
            Message::Cancel { transfer_id: 1, reason: 9 },
            Message::Chunk { transfer_id: 1, file_index: 0, chunk_index: 0, data: Vec::new() },
            Message::Chunk { transfer_id: 1, file_index: 0, chunk_index: 0, data: vec![0u8; MAX_CHUNK as usize + 1] },
        ];
        for m in bad {
            assert!(m.encode().is_err());
        }
    }

    #[test]
    fn largest_legal_messages_round_trip() {
        let chunk = Message::Chunk { transfer_id: 9, file_index: 3, chunk_index: 4, data: vec![7u8; MAX_CHUNK as usize] };
        assert_eq!(Message::decode(&chunk.encode().unwrap()).unwrap(), chunk);
        let want = Message::Want { transfer_id: 9, file_index: 3, map: vec![1u8; MAX_MAP_BYTES] };
        assert_eq!(Message::decode(&want.encode().unwrap()).unwrap(), want);
        let files: Vec<FileSpec> =
            (0..MAX_FILES).map(|i| FileSpec { path: format!("dir/file-{}.bin", i), size: i as u64 }).collect();
        let offer = Message::Offer { transfer_id: 9, chunk_size: DEFAULT_CHUNK, files };
        assert_eq!(Message::decode(&offer.encode().unwrap()).unwrap(), offer);
    }
}
