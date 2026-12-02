// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Local append-only, hash-chained audit log (docs/v2/12 T-24).
//! Trimming old entries keeps the chain verifiable through an anchor hash.

use crate::{DeviceId, Hasher256};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AuditEntry {
    pub seq: u64,
    pub time: u64,
    pub actor: DeviceId,
    pub action: String,
    pub result: String,
    pub prev_hash: [u8; 32],
    pub hash: [u8; 32],
}

pub struct AuditLog<H: Hasher256> {
    hasher: H,
    entries: Vec<AuditEntry>,
    anchor: [u8; 32],
    next_seq: u64,
    max_entries: usize,
}

fn entry_hash<H: Hasher256>(
    hasher: &H,
    seq: u64,
    time: u64,
    actor: &DeviceId,
    action: &str,
    result: &str,
    prev: &[u8; 32],
) -> [u8; 32] {
    let mut data: Vec<u8> = Vec::new();
    data.extend_from_slice(&seq.to_be_bytes());
    data.extend_from_slice(&time.to_be_bytes());
    data.extend_from_slice(actor);
    data.extend_from_slice(&(action.len() as u32).to_be_bytes());
    data.extend_from_slice(action.as_bytes());
    data.extend_from_slice(&(result.len() as u32).to_be_bytes());
    data.extend_from_slice(result.as_bytes());
    data.extend_from_slice(prev);
    hasher.hash(&data)
}

impl<H: Hasher256> AuditLog<H> {
    pub fn new(hasher: H, max_entries: usize) -> Self {
        let max = if max_entries == 0 { 1 } else { max_entries };
        AuditLog { hasher, entries: Vec::new(), anchor: [0u8; 32], next_seq: 0, max_entries: max }
    }

    pub fn append(&mut self, time: u64, actor: DeviceId, action: &str, result: &str) {
        let prev = match self.entries.last() {
            Some(e) => e.hash,
            None => self.anchor,
        };
        let seq = self.next_seq;
        self.next_seq += 1;
        let hash = entry_hash(&self.hasher, seq, time, &actor, action, result, &prev);
        self.entries.push(AuditEntry {
            seq,
            time,
            actor,
            action: action.to_string(),
            result: result.to_string(),
            prev_hash: prev,
            hash,
        });
        while self.entries.len() > self.max_entries {
            let removed = self.entries.remove(0);
            self.anchor = removed.hash;
        }
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn entries(&self) -> &[AuditEntry] {
        &self.entries
    }

    /// Ok(()) if the whole chain is intact, else Err(index of the first bad entry).
    pub fn verify(&self) -> Result<(), usize> {
        let mut prev = self.anchor;
        for (i, e) in self.entries.iter().enumerate() {
            if e.prev_hash != prev {
                return Err(i);
            }
            let expected = entry_hash(&self.hasher, e.seq, e.time, &e.actor, &e.action, &e.result, &e.prev_hash);
            if e.hash != expected {
                return Err(i);
            }
            prev = e.hash;
        }
        Ok(())
    }

    /// Test support: allows tampering to prove detection.
    #[cfg(test)]
    fn entries_mut(&mut self) -> &mut Vec<AuditEntry> {
        &mut self.entries
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TestHasher;

    #[test]
    fn chain_verifies_and_detects_tampering() {
        let mut log = AuditLog::new(TestHasher, 100);
        let actor = [4u8; 16];
        log.append(1, actor, "pair", "ok");
        log.append(2, actor, "grant:ViewScreen", "ok");
        log.append(3, actor, "disconnect", "ok");
        assert_eq!(log.len(), 3);
        assert_eq!(log.verify(), Ok(()));

        log.entries_mut()[1].action = "grant:Terminal".to_string();
        assert_eq!(log.verify(), Err(1));
    }

    #[test]
    fn removed_or_reordered_entries_are_detected() {
        let mut log = AuditLog::new(TestHasher, 100);
        let actor = [4u8; 16];
        for t in 0..4u64 {
            log.append(t, actor, "x", "ok");
        }
        log.entries_mut().remove(1);
        assert!(log.verify().is_err());
    }

    #[test]
    fn trimming_keeps_the_chain_verifiable() {
        let mut log = AuditLog::new(TestHasher, 3);
        let actor = [4u8; 16];
        for t in 0..10u64 {
            log.append(t, actor, "event", "ok");
        }
        assert_eq!(log.len(), 3);
        assert_eq!(log.entries()[0].seq, 7);
        assert_eq!(log.verify(), Ok(()));
        assert!(!log.is_empty());
    }
}
