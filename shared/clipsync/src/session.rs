// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The clipboard session with one paired device (docs/v3/32, tools/reference-model/clipsync_model.py).
//!
//! One `ClipSession` per peer. It never touches the operating-system clipboard, a network or a
//! clock: the platform passes in the device's `Clipboard`, the time, and the messages, and does what
//! the returned actions say.
//!
//! What is pushed to the peer is decided by `rld_clipboard::decide_send` (mode of the peer, size
//! limit of the kind, sensitive items never) and, for automatic pushes, by the share mode:
//! `Shared` pushes every new local copy, `Separate` pushes nothing unless the user sends an item on
//! purpose (`send_now`). An item that came from a peer is never pushed back to that peer, and
//! received items are never pushed on automatically, so two devices cannot bounce a copy back and
//! forth.
//!
//! What arrives is decided by `rld_clipboard::decide_receive`, then checked again here (valid text,
//! not empty), then limited in speed (at most `RATE_MAX_ITEMS` accepted items in `RATE_WINDOW_SECS`
//! seconds from one peer). Every push gets exactly one `Reply`, so the sender can tell the user.
//! A received item is stored in the history as "from that peer" and is never marked sensitive.
//! Whether it also replaces the real clipboard is the platform's choice; the action says what the
//! share mode suggests (`apply`).

use crate::message::{payload_ok, ClipSyncError, Message, ReplyResult};
use rld_clipboard::{
    decide_receive, decide_send, BlockReason, Clipboard, DeviceId, ItemKind, Origin, PeerMode, ReceiveDecision,
    RejectReason, SendDecision, ShareMode,
};

/// How many pushes may wait for a reply at the same time (the oldest is forgotten).
pub const MAX_PENDING: usize = 16;
pub const RATE_WINDOW_SECS: u64 = 10;
pub const RATE_MAX_ITEMS: usize = 10;

/// What the platform must do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ClipAction {
    /// Hand this message to the carrier.
    Send(Message),
    /// An item from the peer is now in the history. `apply` is true in `Shared` mode: put it on the
    /// real clipboard. In `Separate` mode it stays in the history only.
    Received { item_id: u64, kind: ItemKind, apply: bool },
    /// The item is too big for the clipboard: offer to send it as a file instead.
    SuggestFileTransfer { item_id: u64 },
    /// The peer answered one of our pushes.
    PeerReply { seq: u64, result: ReplyResult },
}

#[derive(Debug)]
pub struct ClipSession {
    peer: DeviceId,
    mode: PeerMode,
    share_mode: ShareMode,
    next_seq: u64,
    /// Sequence numbers of pushes that wait for a reply, oldest first.
    pending: Vec<u64>,
    /// Times (seconds) of the items accepted from the peer in the last window.
    recent: Vec<u64>,
}

impl ClipSession {
    pub fn new(peer: DeviceId, mode: PeerMode, share_mode: ShareMode) -> ClipSession {
        ClipSession { peer, mode, share_mode, next_seq: 1, pending: Vec::new(), recent: Vec::new() }
    }

    pub fn peer(&self) -> DeviceId {
        self.peer
    }

    pub fn mode(&self) -> PeerMode {
        self.mode
    }

    pub fn share_mode(&self) -> ShareMode {
        self.share_mode
    }

    pub fn set_mode(&mut self, mode: PeerMode) {
        self.mode = mode;
    }

    pub fn set_share_mode(&mut self, share_mode: ShareMode) {
        self.share_mode = share_mode;
    }

    pub fn pending_seqs(&self) -> Vec<u64> {
        self.pending.clone()
    }

    pub fn recent_count(&self) -> usize {
        self.recent.len()
    }

    /// The user copied something on this device. It always goes into the local history; in `Shared`
    /// mode it may also be pushed (or a file transfer suggested).
    pub fn local_copy(
        &mut self,
        cb: &mut Clipboard,
        kind: ItemKind,
        data: Vec<u8>,
        sensitive: bool,
        now: u64,
    ) -> Vec<ClipAction> {
        if self.share_mode != ShareMode::Shared {
            cb.copy(kind, data, sensitive, Origin::Local, now);
            return Vec::new();
        }
        // a sensitive item is never copied a second time in memory: it is never sent
        let for_push = if sensitive { Vec::new() } else { data.clone() };
        let item_id = cb.copy(kind, data, sensitive, Origin::Local, now);
        match self.decide(item_id, kind, for_push, sensitive, false) {
            Ok(actions) => actions,
            Err(_) => Vec::new(),
        }
    }

    /// The user chose to send one item to this peer, whatever the share mode.
    pub fn send_now(&mut self, cb: &Clipboard, item_id: u64, now: u64) -> Result<Vec<ClipAction>, ClipSyncError> {
        let found: Option<(ItemKind, Vec<u8>, bool, Origin)> =
            cb.history(now).into_iter().find(|i| i.id == item_id).map(|i| {
                let data = if i.sensitive { Vec::new() } else { i.data.clone() };
                (i.kind, data, i.sensitive, i.origin)
            });
        let (kind, data, sensitive, origin) = match found {
            Some(t) => t,
            None => return Err(ClipSyncError::ItemNotFound),
        };
        if origin == Origin::Peer(self.peer) {
            return Err(ClipSyncError::BackToOrigin);
        }
        self.decide(item_id, kind, data, sensitive, true)
    }

    fn decide(
        &mut self,
        item_id: u64,
        kind: ItemKind,
        data: Vec<u8>,
        sensitive: bool,
        on_purpose: bool,
    ) -> Result<Vec<ClipAction>, ClipSyncError> {
        match decide_send(self.mode, kind, data.len(), sensitive) {
            SendDecision::Blocked(BlockReason::NotAllowed) => {
                if on_purpose {
                    Err(ClipSyncError::NotAllowed)
                } else {
                    Ok(Vec::new())
                }
            }
            SendDecision::Blocked(BlockReason::Sensitive) => {
                if on_purpose {
                    Err(ClipSyncError::Sensitive)
                } else {
                    Ok(Vec::new())
                }
            }
            SendDecision::UseFileTransfer => Ok(vec![ClipAction::SuggestFileTransfer { item_id }]),
            SendDecision::Send => {
                if !payload_ok(kind, &data) {
                    if on_purpose {
                        return Err(ClipSyncError::InvalidData);
                    }
                    return Ok(Vec::new());
                }
                let seq = self.next_seq;
                self.next_seq += 1;
                self.pending.push(seq);
                if self.pending.len() > MAX_PENDING {
                    self.pending.remove(0);
                }
                Ok(vec![ClipAction::Send(Message::Push { seq, kind, data })])
            }
        }
    }

    /// One message from the peer.
    pub fn on_message(&mut self, cb: &mut Clipboard, msg: &Message, now: u64) -> Vec<ClipAction> {
        match msg {
            Message::Push { seq, kind, data } => self.on_push(cb, *seq, *kind, data, now),
            Message::Reply { seq, result } => self.on_reply(*seq, *result),
        }
    }

    fn answer(seq: u64, result: ReplyResult) -> Vec<ClipAction> {
        vec![ClipAction::Send(Message::Reply { seq, result })]
    }

    fn on_push(&mut self, cb: &mut Clipboard, seq: u64, kind: ItemKind, data: &[u8], now: u64) -> Vec<ClipAction> {
        match decide_receive(self.mode, kind, data.len()) {
            ReceiveDecision::Reject(RejectReason::NotAllowed) => return ClipSession::answer(seq, ReplyResult::NotAllowed),
            ReceiveDecision::Reject(RejectReason::TooLarge) => return ClipSession::answer(seq, ReplyResult::TooLarge),
            ReceiveDecision::Accept => {}
        }
        if !payload_ok(kind, data) {
            return ClipSession::answer(seq, ReplyResult::BadData);
        }
        self.recent.retain(|t| now < t.saturating_add(RATE_WINDOW_SECS));
        if self.recent.len() >= RATE_MAX_ITEMS {
            return ClipSession::answer(seq, ReplyResult::TooFast);
        }
        self.recent.push(now);
        let item_id = cb.copy(kind, data.to_vec(), false, Origin::Peer(self.peer), now);
        vec![
            ClipAction::Send(Message::Reply { seq, result: ReplyResult::Stored }),
            ClipAction::Received { item_id, kind, apply: self.share_mode == ShareMode::Shared },
        ]
    }

    fn on_reply(&mut self, seq: u64, result: ReplyResult) -> Vec<ClipAction> {
        match self.pending.iter().position(|s| *s == seq) {
            Some(p) => {
                self.pending.remove(p);
                vec![ClipAction::PeerReply { seq, result }]
            }
            None => Vec::new(),
        }
    }

    /// The connection to the peer ended. Waiting replies are forgotten. With `wipe_from_peer`
    /// (the owner's "wipe on disconnect" setting) every item that came from this peer is deleted.
    pub fn on_disconnect(&mut self, cb: &mut Clipboard, wipe_from_peer: bool) {
        self.pending.clear();
        self.recent.clear();
        if wipe_from_peer {
            cb.wipe_from_peer(&self.peer);
        }
    }
}
