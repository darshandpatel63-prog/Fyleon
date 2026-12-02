// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The sending side of one transfer (docs/v3/31, tools/reference-model/xfer_model.py).
//!
//! The platform drives it at its own pace: it asks `next_work()` what to do next (read one chunk
//! from the source file, or hash the whole source file), does it, and hands the bytes back to
//! `chunk()` or `file_hash()`, which return the message to send. Because the platform pulls, a slow
//! network never makes the program read ahead without limit (back-pressure).
//!
//! Messages of one transfer travel in order on one stream: `Accept` arrives before the `Want`s.
//! The sender sends only what the receiver asked for in its `Want` (so a resumed transfer skips
//! the chunks that are already there) and treats any unexpected message as the end of the transfer.

use crate::message::{reason, FileSpec, Message, XferError, MAX_CHUNK, MAX_FILES, MIN_CHUNK};
use rld_transfer::{chunk_count, sanitize_path, ChunkMap};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendState {
    /// The offer is out; waiting for Accept or Reject.
    Offered,
    Sending,
    Finished,
    Aborted,
}

/// Work for the platform.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SendWork {
    /// Read `len` bytes at `offset` from file `file_index`, then call `chunk`.
    Read { file_index: usize, chunk_index: u64, offset: u64, len: usize },
    /// Hash the whole file with SHA-256, then call `file_hash`.
    Hash { file_index: usize },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SendAction {
    /// Hand this message to the carrier.
    Send(Message),
    /// The other side said no (or could not take it); `reason` is one of `message::reason`.
    Rejected { reason: u8 },
    /// The transfer ended early.
    Aborted { reason: u8 },
    /// The receiver has decided about one file.
    FileDone { file_index: usize, ok: bool },
    /// Every file has a result.
    Finished { ok: usize, failed: usize },
}

#[derive(Debug)]
struct SendFile {
    size: u64,
    chunks: u64,
    wanted: bool,
    /// Chunk indexes still to read; the last element is the next one.
    todo: Vec<u64>,
    hash_asked: bool,
    end_sent: bool,
    result: Option<bool>,
}

#[derive(Debug)]
pub struct Sender {
    transfer_id: u64,
    chunk_size: u32,
    specs: Vec<FileSpec>,
    files: Vec<SendFile>,
    state: SendState,
}

impl Sender {
    pub fn new(transfer_id: u64, chunk_size: u32, specs: Vec<FileSpec>) -> Result<Sender, XferError> {
        if chunk_size < MIN_CHUNK || chunk_size > MAX_CHUNK {
            return Err(XferError::BadChunkSize);
        }
        if specs.is_empty() || specs.len() > MAX_FILES {
            return Err(XferError::BadFileCount);
        }
        let chunk = u64::from(chunk_size);
        let mut files: Vec<SendFile> = Vec::with_capacity(specs.len());
        for s in &specs {
            if sanitize_path(&s.path).is_err() {
                return Err(XferError::BadPath);
            }
            let chunks = match chunk_count(s.size, chunk) {
                Ok(c) => c,
                Err(_) => return Err(XferError::BadChunkSize),
            };
            files.push(SendFile {
                size: s.size,
                chunks,
                wanted: false,
                todo: Vec::new(),
                hash_asked: false,
                end_sent: false,
                result: None,
            });
        }
        Ok(Sender { transfer_id, chunk_size, specs, files, state: SendState::Offered })
    }

    pub fn state(&self) -> SendState {
        self.state
    }

    pub fn transfer_id(&self) -> u64 {
        self.transfer_id
    }

    /// The first message to send.
    pub fn offer(&self) -> Message {
        Message::Offer { transfer_id: self.transfer_id, chunk_size: self.chunk_size, files: self.specs.clone() }
    }

    /// One message from the receiver.
    pub fn on_message(&mut self, msg: &Message) -> Vec<SendAction> {
        if self.state == SendState::Finished || self.state == SendState::Aborted {
            return Vec::new();
        }
        if msg.transfer_id() != self.transfer_id {
            return self.end(reason::PROTOCOL, true);
        }
        if let Message::Cancel { reason: code, .. } = msg {
            return self.end(*code, false);
        }
        if self.state == SendState::Offered {
            return match msg {
                Message::Accept { .. } => {
                    self.state = SendState::Sending;
                    Vec::new()
                }
                Message::Reject { reason: code, .. } => {
                    self.state = SendState::Aborted;
                    vec![SendAction::Rejected { reason: *code }]
                }
                _ => self.end(reason::PROTOCOL, true),
            };
        }
        match msg {
            Message::Want { file_index, map, .. } => self.on_want(*file_index, map),
            Message::FileResult { file_index, ok, .. } => self.on_result(*file_index, *ok),
            _ => self.end(reason::PROTOCOL, true),
        }
    }

    fn on_want(&mut self, file_index: u32, map: &[u8]) -> Vec<SendAction> {
        let fi = file_index as usize;
        if fi >= self.files.len() {
            return self.end(reason::PROTOCOL, true);
        }
        if self.files[fi].wanted {
            return self.end(reason::PROTOCOL, true);
        }
        let total = self.files[fi].chunks as usize;
        // from_bytes checks the length before it allocates anything
        let parsed = match ChunkMap::from_bytes(total, map) {
            Ok(m) => m,
            Err(_) => return self.end(reason::PROTOCOL, true),
        };
        let mut todo: Vec<u64> = parsed.missing().into_iter().map(|i| i as u64).collect();
        todo.reverse();
        self.files[fi].todo = todo;
        self.files[fi].wanted = true;
        Vec::new()
    }

    fn on_result(&mut self, file_index: u32, ok: bool) -> Vec<SendAction> {
        let fi = file_index as usize;
        if fi >= self.files.len() {
            return self.end(reason::PROTOCOL, true);
        }
        if !self.files[fi].end_sent || self.files[fi].result.is_some() {
            return self.end(reason::PROTOCOL, true);
        }
        self.files[fi].result = Some(ok);
        let mut actions: Vec<SendAction> = vec![SendAction::FileDone { file_index: fi, ok }];
        if self.files.iter().all(|f| f.result.is_some()) {
            self.state = SendState::Finished;
            let good = self.files.iter().filter(|f| f.result == Some(true)).count();
            actions.push(SendAction::Finished { ok: good, failed: self.files.len() - good });
        }
        actions
    }

    /// The next thing the platform should do, or `None` for "nothing now".
    pub fn next_work(&mut self) -> Option<SendWork> {
        if self.state != SendState::Sending {
            return None;
        }
        let chunk = u64::from(self.chunk_size);
        for i in 0..self.files.len() {
            let f = &mut self.files[i];
            if !f.wanted {
                continue;
            }
            if let Some(ci) = f.todo.pop() {
                let offset = ci * chunk;
                let len = std::cmp::min(chunk, f.size - offset) as usize;
                return Some(SendWork::Read { file_index: i, chunk_index: ci, offset, len });
            }
            if !f.hash_asked {
                f.hash_asked = true;
                return Some(SendWork::Hash { file_index: i });
            }
        }
        None
    }

    /// The bytes the platform read for a `Read` work item. Returns the message to send.
    pub fn chunk(&self, file_index: usize, chunk_index: u64, data: Vec<u8>) -> Result<Message, XferError> {
        if self.state != SendState::Sending || file_index >= self.files.len() || !self.files[file_index].wanted {
            return Err(XferError::WrongState);
        }
        let f = &self.files[file_index];
        if chunk_index >= f.chunks {
            return Err(XferError::OutOfRange);
        }
        let chunk = u64::from(self.chunk_size);
        let expected = if chunk_index + 1 < f.chunks { chunk } else { f.size - chunk_index * chunk };
        if data.len() as u64 != expected {
            return Err(XferError::BadLength);
        }
        Ok(Message::Chunk {
            transfer_id: self.transfer_id,
            file_index: file_index as u32,
            chunk_index: chunk_index as u32,
            data,
        })
    }

    /// The SHA-256 of the whole source file, for a `Hash` work item. Returns the message to send.
    pub fn file_hash(&mut self, file_index: usize, hash: [u8; 32]) -> Result<Message, XferError> {
        if self.state != SendState::Sending || file_index >= self.files.len() {
            return Err(XferError::WrongState);
        }
        if !self.files[file_index].hash_asked || self.files[file_index].end_sent {
            return Err(XferError::WrongState);
        }
        self.files[file_index].end_sent = true;
        Ok(Message::FileEnd { transfer_id: self.transfer_id, file_index: file_index as u32, hash })
    }

    /// The user cancelled.
    pub fn cancel(&mut self) -> Vec<SendAction> {
        if self.state == SendState::Offered || self.state == SendState::Sending {
            return self.end(reason::USER_CANCELLED, true);
        }
        Vec::new()
    }

    /// The connection dropped.
    pub fn connection_lost(&mut self) -> Vec<SendAction> {
        if self.state == SendState::Offered || self.state == SendState::Sending {
            self.state = SendState::Aborted;
            return vec![SendAction::Aborted { reason: reason::FAILED }];
        }
        Vec::new()
    }

    fn end(&mut self, code: u8, tell_peer: bool) -> Vec<SendAction> {
        let mut actions: Vec<SendAction> = Vec::new();
        if tell_peer {
            actions.push(SendAction::Send(Message::Cancel { transfer_id: self.transfer_id, reason: code }));
        }
        self.state = SendState::Aborted;
        actions.push(SendAction::Aborted { reason: code });
        actions
    }
}
