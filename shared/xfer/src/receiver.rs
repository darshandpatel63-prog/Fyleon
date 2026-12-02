// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The receiving side of one transfer (docs/v3/31, tools/reference-model/xfer_model.py).
//!
//! One `Receiver` handles exactly one transfer. Messages go in, actions come out; the platform does
//! what the actions say (ask the user, create and write the `.rldpart` file, hash it, rename it) and
//! calls back with the answer. Nothing here touches a disk or a network.
//!
//! Safety rules, in the order they are applied to an offer:
//!
//! 1. The chunk size must be in range and the offer must not be empty.
//! 2. Every path goes through `rld_transfer::sanitize_path` (no `..`, no absolute path, no reserved
//!    or bidi characters).
//! 3. `validate_manifest` applies the plan's limits and refuses the same name twice (any letter
//!    case) and a name that is both a file and a folder. This happens BEFORE any chunk map is
//!    allocated, so a huge claimed size cannot use up memory.
//! 4. There must be room on the disk (`check_space`, with a reserve).
//! 5. Only then the user is asked. Executables need a second confirmation; archives are never
//!    unpacked by this crate.
//!
//! After that the receiver accepts only chunks it can account for: the right file, the right index,
//! the exact length. A file counts as complete only when every chunk is there AND the hash sent by
//! the other side equals the hash the platform computed from the written file.
//! Anything else from the other side ends the transfer with `Cancel(PROTOCOL)`.

use crate::message::{reason, FileSpec, Message, XferError, MAX_CHUNK, MIN_CHUNK};
use rld_transfer::{
    check_space, chunk_count, file_risk, finish, sanitize_path, validate_manifest, ChunkMap, FileRisk, ManifestEntry,
    DEFAULT_SPACE_RESERVE,
};

/// Limits come from the plan (for example 2 GB per file on Free) and from the owner's settings.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Limits {
    pub max_files: usize,
    pub max_total_bytes: u64,
    pub max_file_bytes: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RecvState {
    Idle,
    Offered,
    Receiving,
    Finished,
    Aborted,
}

/// What the user sees before accepting.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OfferSummary {
    pub transfer_id: u64,
    pub file_count: usize,
    pub total_bytes: u64,
    /// The paths as the sender wrote them (already checked), in the order of the offer.
    pub names: Vec<String>,
    pub risks: Vec<FileRisk>,
}

impl OfferSummary {
    pub fn has_executable(&self) -> bool {
        self.risks.iter().any(|r| *r == FileRisk::Executable)
    }

    pub fn has_archive(&self) -> bool {
        self.risks.iter().any(|r| *r == FileRisk::Archive)
    }
}

/// What the platform must do. File indexes are positions in the offer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RecvAction {
    /// Hand this message to the carrier.
    Send(Message),
    /// Show the offer to the user, then call `accept` or `decline`.
    AskUser(OfferSummary),
    /// Create (or, with `resume`, open) the file `<name>.rldpart` for this file.
    CreatePartial { file_index: usize, path: Vec<String>, size: u64, resume: bool },
    /// Write `data` into the partial file at `offset`.
    Write { file_index: usize, offset: u64, data: Vec<u8> },
    /// Hash the whole partial file with SHA-256 and call `file_hash`.
    ComputeHash { file_index: usize },
    /// The file is verified: rename the partial file to its real name.
    Finalize { file_index: usize, path: Vec<String> },
    /// Delete the partial file (it failed, or the transfer was cancelled).
    DeletePartial { file_index: usize, path: Vec<String> },
    /// Every file is decided.
    Finished { verified: usize, failed: usize },
    /// The transfer ended early; `reason` is one of `message::reason`.
    Aborted { reason: u8 },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum FileStatus {
    Pending,
    Hashing,
    Verified,
    Failed,
}

#[derive(Debug)]
struct RecvFile {
    path: Vec<String>,
    size: u64,
    chunks: u64,
    map: ChunkMap,
    expected: Option<[u8; 32]>,
    status: FileStatus,
}

#[derive(Debug)]
pub struct Receiver {
    limits: Limits,
    state: RecvState,
    transfer_id: u64,
    chunk_size: u64,
    files: Vec<RecvFile>,
    summary: Option<OfferSummary>,
}

impl Receiver {
    pub fn new(limits: Limits) -> Receiver {
        Receiver { limits, state: RecvState::Idle, transfer_id: 0, chunk_size: 0, files: Vec::new(), summary: None }
    }

    pub fn state(&self) -> RecvState {
        self.state
    }

    pub fn summary(&self) -> Option<&OfferSummary> {
        self.summary.as_ref()
    }

    pub fn transfer_id(&self) -> u64 {
        self.transfer_id
    }

    /// The chunk map of one file as bytes, for the platform to save so that a later attempt can resume.
    pub fn chunk_map_bytes(&self, file_index: usize) -> Option<Vec<u8>> {
        match self.files.get(file_index) {
            Some(f) => Some(f.map.to_bytes()),
            None => None,
        }
    }

    /// One message from the sender. `free_space` is the free disk space in bytes (used for an offer).
    pub fn on_message(&mut self, msg: &Message, free_space: u64) -> Vec<RecvAction> {
        match self.state {
            RecvState::Finished | RecvState::Aborted => return Vec::new(),
            RecvState::Idle => {
                if let Message::Offer { transfer_id, chunk_size, files } = msg {
                    return self.on_offer(*transfer_id, *chunk_size, files, free_space);
                }
                self.transfer_id = msg.transfer_id();
                return self.end(reason::PROTOCOL, true);
            }
            RecvState::Offered | RecvState::Receiving => {}
        }
        if msg.transfer_id() != self.transfer_id {
            return self.end(reason::PROTOCOL, true);
        }
        if let Message::Cancel { reason: code, .. } = msg {
            return self.end(*code, false);
        }
        if self.state == RecvState::Offered {
            return self.end(reason::PROTOCOL, true);
        }
        match msg {
            Message::Chunk { file_index, chunk_index, data, .. } => self.on_chunk(*file_index, *chunk_index, data),
            Message::FileEnd { file_index, hash, .. } => self.on_file_end(*file_index, *hash),
            _ => self.end(reason::PROTOCOL, true),
        }
    }

    fn check_offer(
        &self,
        chunk_size: u32,
        specs: &[FileSpec],
        free_space: u64,
    ) -> Result<(Vec<RecvFile>, OfferSummary), u8> {
        if chunk_size < MIN_CHUNK || chunk_size > MAX_CHUNK || specs.is_empty() {
            return Err(reason::INVALID);
        }
        let mut entries: Vec<ManifestEntry> = Vec::with_capacity(specs.len());
        for spec in specs {
            let path = match sanitize_path(&spec.path) {
                Ok(p) => p,
                Err(_) => return Err(reason::INVALID),
            };
            entries.push(ManifestEntry { path, size: spec.size });
        }
        if validate_manifest(&entries, self.limits.max_files, self.limits.max_total_bytes, self.limits.max_file_bytes)
            .is_err()
        {
            return Err(reason::POLICY);
        }
        let mut total: u64 = 0;
        for e in &entries {
            total = total.saturating_add(e.size);
        }
        if check_space(free_space, total, DEFAULT_SPACE_RESERVE).is_err() {
            return Err(reason::NO_SPACE);
        }
        // Only now, with every size bounded by the limits, are the chunk maps allocated.
        let chunk = u64::from(chunk_size);
        let mut files: Vec<RecvFile> = Vec::with_capacity(entries.len());
        let mut risks: Vec<FileRisk> = Vec::with_capacity(entries.len());
        for e in entries {
            let chunks = match chunk_count(e.size, chunk) {
                Ok(c) => c,
                Err(_) => return Err(reason::INVALID),
            };
            let last = match e.path.last() {
                Some(n) => n.clone(),
                None => return Err(reason::INVALID),
            };
            risks.push(file_risk(&last));
            files.push(RecvFile {
                path: e.path,
                size: e.size,
                chunks,
                map: ChunkMap::new(chunks as usize),
                expected: None,
                status: FileStatus::Pending,
            });
        }
        let names: Vec<String> = specs.iter().map(|s| s.path.clone()).collect();
        let summary = OfferSummary { transfer_id: self.transfer_id, file_count: files.len(), total_bytes: total, names, risks };
        Ok((files, summary))
    }

    fn on_offer(&mut self, transfer_id: u64, chunk_size: u32, specs: &[FileSpec], free_space: u64) -> Vec<RecvAction> {
        self.transfer_id = transfer_id;
        match self.check_offer(chunk_size, specs, free_space) {
            Err(code) => {
                self.state = RecvState::Aborted;
                vec![
                    RecvAction::Send(Message::Reject { transfer_id, reason: code }),
                    RecvAction::Aborted { reason: code },
                ]
            }
            Ok((files, summary)) => {
                self.chunk_size = u64::from(chunk_size);
                self.files = files;
                self.summary = Some(summary.clone());
                self.state = RecvState::Offered;
                vec![RecvAction::AskUser(summary)]
            }
        }
    }

    /// The user said yes. `confirm_risky` is the second tap that executables need. `resume` has one
    /// entry per file: `None`, or the chunk map bytes saved from an earlier attempt (the partial
    /// file must still be on disk). A saved map that does not fit the file is ignored and that
    /// file starts again from nothing.
    pub fn accept(&mut self, confirm_risky: bool, resume: &[Option<Vec<u8>>]) -> Result<Vec<RecvAction>, XferError> {
        if self.state != RecvState::Offered {
            return Err(XferError::WrongState);
        }
        let risky = match &self.summary {
            Some(s) => s.has_executable(),
            None => false,
        };
        if risky && !confirm_risky {
            return Err(XferError::NeedsConfirm);
        }
        self.state = RecvState::Receiving;
        let mut actions: Vec<RecvAction> = vec![RecvAction::Send(Message::Accept { transfer_id: self.transfer_id })];
        for i in 0..self.files.len() {
            let mut resumed = false;
            if let Some(Some(bytes)) = resume.get(i) {
                let total = self.files[i].chunks as usize;
                match ChunkMap::from_bytes(total, bytes) {
                    Ok(m) => {
                        self.files[i].map = m;
                        resumed = true;
                    }
                    Err(_) => {
                        actions.push(RecvAction::DeletePartial { file_index: i, path: self.files[i].path.clone() });
                    }
                }
            }
            actions.push(RecvAction::CreatePartial {
                file_index: i,
                path: self.files[i].path.clone(),
                size: self.files[i].size,
                resume: resumed,
            });
            actions.push(RecvAction::Send(Message::Want {
                transfer_id: self.transfer_id,
                file_index: i as u32,
                map: self.files[i].map.to_bytes(),
            }));
        }
        Ok(actions)
    }

    /// The user said no.
    pub fn decline(&mut self) -> Vec<RecvAction> {
        if self.state != RecvState::Offered {
            return Vec::new();
        }
        self.state = RecvState::Aborted;
        vec![
            RecvAction::Send(Message::Reject { transfer_id: self.transfer_id, reason: reason::DECLINED }),
            RecvAction::Aborted { reason: reason::DECLINED },
        ]
    }

    /// The user cancelled. Partial files are deleted; files already verified stay.
    pub fn cancel(&mut self) -> Vec<RecvAction> {
        match self.state {
            RecvState::Offered => self.decline(),
            RecvState::Receiving => self.end(reason::USER_CANCELLED, true),
            _ => Vec::new(),
        }
    }

    /// The connection dropped. Partial files stay on disk so that the transfer can be resumed
    /// (save `chunk_map_bytes` for each file first).
    pub fn connection_lost(&mut self) -> Vec<RecvAction> {
        if self.state == RecvState::Offered || self.state == RecvState::Receiving {
            self.state = RecvState::Aborted;
            return vec![RecvAction::Aborted { reason: reason::FAILED }];
        }
        Vec::new()
    }

    fn on_chunk(&mut self, file_index: u32, chunk_index: u32, data: &[u8]) -> Vec<RecvAction> {
        let fi = file_index as usize;
        if fi >= self.files.len() {
            return self.end(reason::PROTOCOL, true);
        }
        let ci = u64::from(chunk_index);
        let (size, chunks, status) = {
            let f = &self.files[fi];
            (f.size, f.chunks, f.status)
        };
        if status != FileStatus::Pending || ci >= chunks {
            return self.end(reason::PROTOCOL, true);
        }
        let expected = if ci + 1 < chunks { self.chunk_size } else { size - ci * self.chunk_size };
        if data.len() as u64 != expected {
            return self.end(reason::PROTOCOL, true);
        }
        let mut actions: Vec<RecvAction> = Vec::new();
        match self.files[fi].map.mark(ci as usize) {
            Ok(true) => {
                actions.push(RecvAction::Write { file_index: fi, offset: ci * self.chunk_size, data: data.to_vec() });
            }
            Ok(false) => {}
            Err(_) => return self.end(reason::PROTOCOL, true),
        }
        self.maybe_hash(fi, &mut actions);
        actions
    }

    fn on_file_end(&mut self, file_index: u32, hash: [u8; 32]) -> Vec<RecvAction> {
        let fi = file_index as usize;
        if fi >= self.files.len() {
            return self.end(reason::PROTOCOL, true);
        }
        if self.files[fi].status != FileStatus::Pending || self.files[fi].expected.is_some() {
            return self.end(reason::PROTOCOL, true);
        }
        self.files[fi].expected = Some(hash);
        let mut actions: Vec<RecvAction> = Vec::new();
        self.maybe_hash(fi, &mut actions);
        actions
    }

    fn maybe_hash(&mut self, fi: usize, actions: &mut Vec<RecvAction>) {
        let ready = {
            let f = &self.files[fi];
            f.status == FileStatus::Pending && f.expected.is_some() && f.map.is_complete()
        };
        if ready {
            self.files[fi].status = FileStatus::Hashing;
            actions.push(RecvAction::ComputeHash { file_index: fi });
        }
    }

    /// The answer to `ComputeHash`. Calls in a wrong state are ignored.
    pub fn file_hash(&mut self, file_index: usize, actual: [u8; 32]) -> Vec<RecvAction> {
        if self.state != RecvState::Receiving
            || file_index >= self.files.len()
            || self.files[file_index].status != FileStatus::Hashing
        {
            return Vec::new();
        }
        let expected = match self.files[file_index].expected {
            Some(h) => h,
            None => return Vec::new(),
        };
        let ok = finish(&self.files[file_index].map, &expected, &actual).is_ok();
        let path = self.files[file_index].path.clone();
        let mut actions: Vec<RecvAction> = Vec::new();
        if ok {
            self.files[file_index].status = FileStatus::Verified;
            actions.push(RecvAction::Finalize { file_index, path });
        } else {
            self.files[file_index].status = FileStatus::Failed;
            actions.push(RecvAction::DeletePartial { file_index, path });
        }
        actions.push(RecvAction::Send(Message::FileResult {
            transfer_id: self.transfer_id,
            file_index: file_index as u32,
            ok,
        }));
        let done = self.files.iter().all(|f| f.status == FileStatus::Verified || f.status == FileStatus::Failed);
        if done {
            self.state = RecvState::Finished;
            let verified = self.files.iter().filter(|f| f.status == FileStatus::Verified).count();
            actions.push(RecvAction::Finished { verified, failed: self.files.len() - verified });
        }
        actions
    }

    fn end(&mut self, code: u8, tell_sender: bool) -> Vec<RecvAction> {
        let mut actions: Vec<RecvAction> = Vec::new();
        if tell_sender {
            actions.push(RecvAction::Send(Message::Cancel { transfer_id: self.transfer_id, reason: code }));
        }
        if self.state == RecvState::Receiving {
            for (i, f) in self.files.iter().enumerate() {
                if f.status == FileStatus::Pending || f.status == FileStatus::Hashing {
                    actions.push(RecvAction::DeletePartial { file_index: i, path: f.path.clone() });
                }
            }
        }
        self.state = RecvState::Aborted;
        actions.push(RecvAction::Aborted { reason: code });
        actions
    }
}
