// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Clipboard manager rules (docs/v2/09, docs/v3/05).
//!
//! Pure logic: no operating-system clipboard, no network, no clock (time is
//! passed in). Sensitive items are masked, short-lived and never shared.

pub type DeviceId = [u8; 16];

pub const MIN_TTL_SECS: u64 = 300;
pub const SENSITIVE_TTL_SECS: u64 = 60;
pub const MAX_SYNC_TEXT: usize = 1024 * 1024;
pub const MAX_SYNC_RICH_TEXT: usize = 1024 * 1024;
pub const MAX_SYNC_IMAGE: usize = 8 * 1024 * 1024;
pub const MAX_SYNC_FILE_LIST: usize = 64 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ItemKind {
    Text,
    RichText,
    Image,
    FileList,
}

impl ItemKind {
    pub fn max_sync(self) -> usize {
        match self {
            ItemKind::Text => MAX_SYNC_TEXT,
            ItemKind::RichText => MAX_SYNC_RICH_TEXT,
            ItemKind::Image => MAX_SYNC_IMAGE,
            ItemKind::FileList => MAX_SYNC_FILE_LIST,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            ItemKind::Text => "Text",
            ItemKind::RichText => "RichText",
            ItemKind::Image => "Image",
            ItemKind::FileList => "FileList",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Origin {
    Local,
    Peer(DeviceId),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClipItem {
    pub id: u64,
    pub kind: ItemKind,
    pub data: Vec<u8>,
    pub sensitive: bool,
    pub origin: Origin,
    pub created: u64,
    pub pinned: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClipError {
    Unknown,
    PinLimit,
}

/// Requested lifetime clamped between 5 minutes and the plan maximum.
pub fn effective_ttl(requested_secs: u64, plan_max_secs: u64) -> u64 {
    requested_secs.min(plan_max_secs).max(MIN_TTL_SECS)
}

fn item_expired(ttl: u64, item: &ClipItem, now: u64) -> bool {
    if item.pinned {
        return false;
    }
    let life = if item.sensitive { ttl.min(SENSITIVE_TTL_SECS) } else { ttl };
    now >= item.created.saturating_add(life)
}

pub struct Clipboard {
    items: Vec<ClipItem>,
    next_id: u64,
    max_items: Option<usize>,
    max_pins: usize,
    ttl: u64,
}

impl Clipboard {
    /// `max_items` counts unpinned items including the current one (None = unlimited).
    pub fn new(max_items: Option<usize>, max_pins: usize, plan_max_ttl_secs: u64, requested_ttl_secs: u64) -> Self {
        Clipboard {
            items: Vec::new(),
            next_id: 1,
            max_items,
            max_pins,
            ttl: effective_ttl(requested_ttl_secs, plan_max_ttl_secs),
        }
    }

    pub fn ttl_secs(&self) -> u64 {
        self.ttl
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    /// Record a copy. Copying the same thing again refreshes the top item instead
    /// of adding a duplicate. Returns the item id.
    pub fn copy(&mut self, kind: ItemKind, data: Vec<u8>, sensitive: bool, origin: Origin, now: u64) -> u64 {
        if let Some(top) = self.items.last_mut() {
            if top.kind == kind && top.data == data && top.sensitive == sensitive && top.origin == origin {
                top.created = now;
                return top.id;
            }
        }
        let id = self.next_id;
        self.next_id += 1;
        self.items.push(ClipItem { id, kind, data, sensitive, origin, created: now, pinned: false });
        if let Some(max) = self.max_items {
            loop {
                let unpinned = self.items.iter().filter(|i| !i.pinned).count();
                if unpinned <= max {
                    break;
                }
                match self.items.iter().position(|i| !i.pinned) {
                    Some(p) => {
                        self.items.remove(p);
                    }
                    None => break,
                }
            }
        }
        id
    }

    /// Newest first, expired items hidden. Pinned items are included.
    pub fn history(&self, now: u64) -> Vec<&ClipItem> {
        let ttl = self.ttl;
        self.items.iter().rev().filter(|i| !item_expired(ttl, i, now)).collect()
    }

    pub fn current(&self, now: u64) -> Option<&ClipItem> {
        let ttl = self.ttl;
        self.items.iter().rev().find(|i| !item_expired(ttl, i, now))
    }

    pub fn expire(&mut self, now: u64) {
        let ttl = self.ttl;
        self.items.retain(|i| !item_expired(ttl, i, now));
    }

    pub fn pin(&mut self, id: u64) -> Result<(), ClipError> {
        let max_pins = self.max_pins;
        let pinned_count = self.items.iter().filter(|i| i.pinned).count();
        match self.items.iter_mut().find(|i| i.id == id) {
            None => Err(ClipError::Unknown),
            Some(item) => {
                if item.pinned {
                    return Ok(());
                }
                if pinned_count >= max_pins {
                    return Err(ClipError::PinLimit);
                }
                item.pinned = true;
                Ok(())
            }
        }
    }

    pub fn unpin(&mut self, id: u64) {
        for i in self.items.iter_mut() {
            if i.id == id {
                i.pinned = false;
            }
        }
    }

    pub fn remove(&mut self, id: u64) {
        self.items.retain(|i| i.id != id);
    }

    pub fn clear_all(&mut self) {
        self.items.clear();
    }

    /// Used on disconnect or revoke when "wipe what came from this device" is on.
    pub fn wipe_from_peer(&mut self, peer: &DeviceId) {
        let origin = Origin::Peer(*peer);
        self.items.retain(|i| i.origin != origin);
    }

    /// What the history list may show. Sensitive items are always masked.
    pub fn preview(&self, id: u64) -> Option<String> {
        let item = self.items.iter().find(|i| i.id == id)?;
        if item.sensitive {
            return Some("\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}".to_string());
        }
        match item.kind {
            ItemKind::Text | ItemKind::RichText => {
                Some(String::from_utf8_lossy(&item.data).chars().take(80).collect::<String>())
            }
            other => Some(format!("[{}: {} bytes]", other.name(), item.data.len())),
        }
    }
}

/// What this device allows toward one peer (default is Off).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PeerMode {
    Off,
    SendOnly,
    ReceiveOnly,
    Both,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShareMode {
    /// Local copies go to allowed peers automatically.
    Shared,
    /// Nothing is sent unless the user sends it on purpose.
    Separate,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlockReason {
    NotAllowed,
    Sensitive,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendDecision {
    Send,
    /// Too big for the clipboard: offer a file transfer instead.
    UseFileTransfer,
    Blocked(BlockReason),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RejectReason {
    NotAllowed,
    TooLarge,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReceiveDecision {
    Accept,
    Reject(RejectReason),
}

pub fn decide_send(mode: PeerMode, kind: ItemKind, size: usize, sensitive: bool) -> SendDecision {
    if mode == PeerMode::Off || mode == PeerMode::ReceiveOnly {
        return SendDecision::Blocked(BlockReason::NotAllowed);
    }
    if sensitive {
        return SendDecision::Blocked(BlockReason::Sensitive);
    }
    if size > kind.max_sync() {
        return SendDecision::UseFileTransfer;
    }
    SendDecision::Send
}

pub fn decide_receive(mode: PeerMode, kind: ItemKind, size: usize) -> ReceiveDecision {
    if mode == PeerMode::Off || mode == PeerMode::SendOnly {
        return ReceiveDecision::Reject(RejectReason::NotAllowed);
    }
    if size > kind.max_sync() {
        return ReceiveDecision::Reject(RejectReason::TooLarge);
    }
    ReceiveDecision::Accept
}

/// Which peers get a fresh local copy automatically. Items that came from a
/// peer are never forwarded, so two devices cannot bounce a copy back and forth.
pub fn auto_targets(
    share_mode: ShareMode,
    kind: ItemKind,
    size: usize,
    sensitive: bool,
    origin: &Origin,
    peers: &[(DeviceId, PeerMode)],
) -> Vec<DeviceId> {
    if share_mode != ShareMode::Shared || *origin != Origin::Local {
        return Vec::new();
    }
    peers
        .iter()
        .filter(|(_, mode)| decide_send(*mode, kind, size, sensitive) == SendDecision::Send)
        .map(|(id, _)| *id)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const A: DeviceId = [1u8; 16];
    const B: DeviceId = [2u8; 16];
    const C: DeviceId = [3u8; 16];
    const D: DeviceId = [4u8; 16];

    fn free() -> Clipboard {
        Clipboard::new(Some(21), 0, 3600, 1800)
    }

    fn premium() -> Clipboard {
        Clipboard::new(Some(100), 5, 86_400, 1800)
    }

    fn text(cb: &mut Clipboard, s: &str, sensitive: bool, origin: Origin, now: u64) -> u64 {
        cb.copy(ItemKind::Text, s.as_bytes().to_vec(), sensitive, origin, now)
    }

    fn sorted_ids(cb: &Clipboard, now: u64) -> Vec<u64> {
        let mut v: Vec<u64> = cb.history(now).iter().map(|i| i.id).collect();
        v.sort();
        v
    }

    #[test]
    fn current_and_history_order() {
        let mut cb = premium();
        let a = text(&mut cb, "one", false, Origin::Local, 0);
        let b = text(&mut cb, "two", false, Origin::Local, 1);
        assert_eq!(cb.current(2).unwrap().id, b);
        let order: Vec<u64> = cb.history(2).iter().map(|i| i.id).collect();
        assert_eq!(order, vec![b, a]);
    }

    #[test]
    fn dedupe_only_against_the_top_item() {
        let mut cb = premium();
        let a = text(&mut cb, "x", false, Origin::Local, 0);
        assert_eq!(text(&mut cb, "x", false, Origin::Local, 5), a);
        assert_eq!(cb.len(), 1);
        text(&mut cb, "y", false, Origin::Local, 6);
        assert_ne!(text(&mut cb, "x", false, Origin::Local, 7), a);
        assert_eq!(cb.len(), 3);
    }

    #[test]
    fn ttl_expiry_pin_and_sensitive_life() {
        let mut cb = premium();
        let a = text(&mut cb, "normal", false, Origin::Local, 0);
        let p = text(&mut cb, "pinned", false, Origin::Local, 0);
        let s = text(&mut cb, "secret", true, Origin::Local, 0);
        cb.pin(p).unwrap();
        let mut all = vec![a, p, s];
        all.sort();
        assert_eq!(sorted_ids(&cb, 59), all);
        let mut ap = vec![a, p];
        ap.sort();
        assert_eq!(sorted_ids(&cb, 60), ap); // sensitive gone after 60 seconds
        assert_eq!(sorted_ids(&cb, 1799), ap);
        assert_eq!(sorted_ids(&cb, 1800), vec![p]); // default 30 minutes
        cb.expire(10_000);
        assert_eq!(cb.len(), 1);
    }

    #[test]
    fn eviction_keeps_pinned_items() {
        let mut cb = Clipboard::new(Some(3), 2, 86_400, 86_400);
        let first = text(&mut cb, "1", false, Origin::Local, 0);
        cb.pin(first).unwrap();
        for n in 2..8u64 {
            text(&mut cb, &n.to_string(), false, Origin::Local, n);
        }
        let unpinned: Vec<&ClipItem> = cb.history(8).into_iter().filter(|i| !i.pinned).collect();
        assert_eq!(unpinned.len(), 3);
        assert!(cb.history(8).iter().any(|i| i.id == first));
        let data: Vec<Vec<u8>> = unpinned.iter().rev().map(|i| i.data.clone()).collect();
        assert_eq!(data, vec![b"5".to_vec(), b"6".to_vec(), b"7".to_vec()]);
    }

    #[test]
    fn pin_limits() {
        let mut cb = free();
        let a = text(&mut cb, "a", false, Origin::Local, 0);
        assert_eq!(cb.pin(a), Err(ClipError::PinLimit)); // Free has no pins
        assert_eq!(cb.pin(999), Err(ClipError::Unknown));
        let mut p = premium();
        let ids: Vec<u64> = (0..6u64).map(|n| text(&mut p, &format!("item{}", n), false, Origin::Local, n)).collect();
        for id in &ids[..5] {
            p.pin(*id).unwrap();
        }
        assert_eq!(p.pin(ids[5]), Err(ClipError::PinLimit));
        assert_eq!(p.pin(ids[0]), Ok(())); // already pinned
        p.unpin(ids[0]);
        assert_eq!(p.pin(ids[5]), Ok(()));
    }

    #[test]
    fn ttl_is_clamped() {
        assert_eq!(effective_ttl(86_400, 3600), 3600);
        assert_eq!(effective_ttl(60, 3600), 300);
        assert_eq!(effective_ttl(1800, 86_400), 1800);
        assert_eq!(effective_ttl(10, 100), 300);
        assert_eq!(free().ttl_secs(), 1800);
    }

    #[test]
    fn previews_mask_sensitive_items() {
        let mut cb = premium();
        let s = text(&mut cb, "hunter2", true, Origin::Local, 0);
        let t = text(&mut cb, "hello", false, Origin::Local, 1);
        let img = cb.copy(ItemKind::Image, vec![0u8; 10], false, Origin::Local, 2);
        assert!(!cb.preview(s).unwrap().contains("hunter2"));
        assert_eq!(cb.preview(t), Some("hello".to_string()));
        assert_eq!(cb.preview(img), Some("[Image: 10 bytes]".to_string()));
        assert_eq!(cb.preview(999), None);
    }

    #[test]
    fn wipe_and_clear() {
        let mut cb = premium();
        text(&mut cb, "mine", false, Origin::Local, 0);
        text(&mut cb, "theirs", false, Origin::Peer(A), 1);
        text(&mut cb, "other", false, Origin::Peer(B), 2);
        cb.wipe_from_peer(&A);
        let data: Vec<Vec<u8>> = cb.history(3).iter().rev().map(|i| i.data.clone()).collect();
        assert_eq!(data, vec![b"mine".to_vec(), b"other".to_vec()]);
        cb.clear_all();
        assert!(cb.is_empty());
    }

    #[test]
    fn send_matrix() {
        use BlockReason::*;
        use SendDecision::*;
        assert_eq!(decide_send(PeerMode::Off, ItemKind::Text, 5, false), Blocked(NotAllowed));
        assert_eq!(decide_send(PeerMode::ReceiveOnly, ItemKind::Text, 5, false), Blocked(NotAllowed));
        assert_eq!(decide_send(PeerMode::SendOnly, ItemKind::Text, 5, false), Send);
        assert_eq!(decide_send(PeerMode::Both, ItemKind::Text, 5, false), Send);
        assert_eq!(decide_send(PeerMode::Both, ItemKind::Text, 5, true), Blocked(Sensitive));
        assert_eq!(decide_send(PeerMode::Both, ItemKind::Text, MAX_SYNC_TEXT + 1, false), UseFileTransfer);
        assert_eq!(decide_send(PeerMode::Both, ItemKind::Text, MAX_SYNC_TEXT, false), Send);
        assert_eq!(decide_send(PeerMode::Both, ItemKind::Image, 9 * 1024 * 1024, false), UseFileTransfer);
    }

    #[test]
    fn receive_matrix() {
        use ReceiveDecision::*;
        use RejectReason::*;
        assert_eq!(decide_receive(PeerMode::Off, ItemKind::Text, 5), Reject(NotAllowed));
        assert_eq!(decide_receive(PeerMode::SendOnly, ItemKind::Text, 5), Reject(NotAllowed));
        assert_eq!(decide_receive(PeerMode::ReceiveOnly, ItemKind::Text, 5), Accept);
        assert_eq!(decide_receive(PeerMode::Both, ItemKind::FileList, MAX_SYNC_FILE_LIST + 1), Reject(TooLarge));
    }

    #[test]
    fn auto_targets_rules() {
        let peers = vec![
            (A, PeerMode::Both),
            (B, PeerMode::ReceiveOnly),
            (C, PeerMode::SendOnly),
            (D, PeerMode::Off),
        ];
        assert_eq!(auto_targets(ShareMode::Shared, ItemKind::Text, 5, false, &Origin::Local, &peers), vec![A, C]);
        assert!(auto_targets(ShareMode::Separate, ItemKind::Text, 5, false, &Origin::Local, &peers).is_empty());
        assert!(auto_targets(ShareMode::Shared, ItemKind::Text, 5, true, &Origin::Local, &peers).is_empty());
        assert!(auto_targets(ShareMode::Shared, ItemKind::Text, 5, false, &Origin::Peer(B), &peers).is_empty());
    }
}
