// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Same cases as tools/reference-model/test_clipsync_model.py.

use rld_clipboard::{
    Clipboard, ItemKind, Origin, PeerMode, ShareMode, MAX_SYNC_FILE_LIST, MAX_SYNC_IMAGE, MAX_SYNC_TEXT,
};
use rld_clipsync::message::{ClipSyncError, Message, ReplyResult};
use rld_clipsync::session::{ClipAction, ClipSession, MAX_PENDING, RATE_MAX_ITEMS, RATE_WINDOW_SECS};

const PEER_A: [u8; 16] = [1u8; 16];
const PEER_B: [u8; 16] = [2u8; 16];

fn clip() -> Clipboard {
    Clipboard::new(Some(100), 5, 86400, 1800)
}

fn push(seq: u64, kind: ItemKind, data: &[u8]) -> Message {
    Message::Push { seq, kind, data: data.to_vec() }
}

fn reply(seq: u64, result: ReplyResult) -> Message {
    Message::Reply { seq, result }
}

fn send(m: Message) -> ClipAction {
    ClipAction::Send(m)
}

fn pushes(actions: &[ClipAction]) -> Vec<Message> {
    actions
        .iter()
        .filter_map(|a| match a {
            ClipAction::Send(m) => match m {
                Message::Push { .. } => Some(m.clone()),
                _ => None,
            },
            _ => None,
        })
        .collect()
}

// ------------------------------------------------------------------ sending

#[test]
fn shared_copy_is_pushed_and_stored() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    let acts = a.local_copy(&mut cb, ItemKind::Text, b"hello".to_vec(), false, 10);
    assert_eq!(acts, vec![send(push(1, ItemKind::Text, b"hello"))]);
    assert_eq!(cb.current(10).unwrap().origin, Origin::Local);
    assert_eq!(a.pending_seqs(), vec![1u64]);
    let acts = a.local_copy(&mut cb, ItemKind::Text, b"again".to_vec(), false, 11);
    assert_eq!(acts, vec![send(push(2, ItemKind::Text, b"again"))]);
    assert_eq!(a.pending_seqs(), vec![1u64, 2u64]);
}

#[test]
fn send_only_mode_pushes() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::SendOnly, ShareMode::Shared);
    let acts = a.local_copy(&mut cb, ItemKind::Text, b"x".to_vec(), false, 0);
    assert_eq!(pushes(&acts).len(), 1);
}

#[test]
fn nothing_is_pushed_when_it_must_not_be() {
    let cases = [
        (PeerMode::Off, ShareMode::Shared),
        (PeerMode::ReceiveOnly, ShareMode::Shared),
        (PeerMode::Both, ShareMode::Separate),
        (PeerMode::SendOnly, ShareMode::Separate),
    ];
    for (mode, share) in cases {
        let mut cb = clip();
        let mut a = ClipSession::new(PEER_A, mode, share);
        assert!(a.local_copy(&mut cb, ItemKind::Text, b"x".to_vec(), false, 0).is_empty());
        assert_eq!(cb.history(0).len(), 1); // still kept in the local history
    }
}

#[test]
fn sensitive_is_never_pushed() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    assert!(a.local_copy(&mut cb, ItemKind::Text, b"password".to_vec(), true, 0).is_empty());
    let id = cb.current(0).unwrap().id;
    assert_eq!(cb.preview(id).unwrap(), "\u{2022}".repeat(6));
    assert!(a.pending_seqs().is_empty());
    assert_eq!(a.send_now(&cb, id, 1).unwrap_err(), ClipSyncError::Sensitive);
}

#[test]
fn too_big_suggests_a_file_transfer() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    let acts = a.local_copy(&mut cb, ItemKind::Text, vec![b'a'; MAX_SYNC_TEXT + 1], false, 0);
    let id = cb.current(0).unwrap().id;
    assert_eq!(acts, vec![ClipAction::SuggestFileTransfer { item_id: id }]);
    // exactly at the limit is still pushed
    let acts = a.local_copy(&mut cb, ItemKind::Image, vec![0u8; MAX_SYNC_IMAGE], false, 1);
    assert_eq!(pushes(&acts).len(), 1);
}

#[test]
fn empty_or_broken_text_is_not_pushed() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    assert!(a.local_copy(&mut cb, ItemKind::Text, Vec::new(), false, 0).is_empty());
    assert!(a.local_copy(&mut cb, ItemKind::Text, vec![0xFF, 0xFE], false, 1).is_empty());
    assert!(a.local_copy(&mut cb, ItemKind::RichText, vec![0xC3, 0x28], false, 2).is_empty());
    let acts = a.local_copy(&mut cb, ItemKind::Image, vec![0xFF], false, 3);
    assert_eq!(pushes(&acts).len(), 1);
}

#[test]
fn send_now_works_in_separate_mode() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Separate);
    a.local_copy(&mut cb, ItemKind::Text, b"later".to_vec(), false, 0);
    let id = cb.current(0).unwrap().id;
    assert_eq!(a.send_now(&cb, id, 1).unwrap(), vec![send(push(1, ItemKind::Text, b"later"))]);
}

#[test]
fn send_now_errors() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Separate);
    assert_eq!(a.send_now(&cb, 99, 0).unwrap_err(), ClipSyncError::ItemNotFound);
    cb.copy(ItemKind::Text, b"from a".to_vec(), false, Origin::Peer(PEER_A), 0);
    let id = cb.current(0).unwrap().id;
    assert_eq!(a.send_now(&cb, id, 1).unwrap_err(), ClipSyncError::BackToOrigin);
    // an item that came from another peer may be sent on purpose
    cb.copy(ItemKind::Text, b"from b".to_vec(), false, Origin::Peer(PEER_B), 2);
    let id = cb.current(2).unwrap().id;
    assert_eq!(pushes(&a.send_now(&cb, id, 3).unwrap()).len(), 1);
    let mut off = ClipSession::new(PEER_A, PeerMode::ReceiveOnly, ShareMode::Shared);
    assert_eq!(off.send_now(&cb, id, 3).unwrap_err(), ClipSyncError::NotAllowed);
    cb.copy(ItemKind::Text, vec![0xFF], false, Origin::Local, 4);
    let id = cb.current(4).unwrap().id;
    assert_eq!(a.send_now(&cb, id, 5).unwrap_err(), ClipSyncError::InvalidData);
    let mut big = clip();
    big.copy(ItemKind::Text, vec![b'a'; MAX_SYNC_TEXT + 1], false, Origin::Local, 0);
    let id = big.current(0).unwrap().id;
    assert_eq!(a.send_now(&big, id, 1).unwrap(), vec![ClipAction::SuggestFileTransfer { item_id: id }]);
}

#[test]
fn expired_item_cannot_be_sent() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Separate);
    a.local_copy(&mut cb, ItemKind::Text, b"old".to_vec(), false, 0);
    let id = cb.current(0).unwrap().id;
    assert_eq!(a.send_now(&cb, id, 5000).unwrap_err(), ClipSyncError::ItemNotFound);
}

#[test]
fn pending_list_is_bounded() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    for i in 0..(MAX_PENDING + 1) {
        a.local_copy(&mut cb, ItemKind::Text, format!("t{}", i).into_bytes(), false, i as u64);
    }
    assert_eq!(a.pending_seqs().len(), MAX_PENDING);
    assert_eq!(a.pending_seqs()[0], 2); // the oldest was dropped
    assert!(a.on_message(&mut cb, &reply(1, ReplyResult::Stored), 99).is_empty());
}

// ------------------------------------------------------------------ receiving

#[test]
fn accepted_push_is_stored_and_answered() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    let acts = b.on_message(&mut cb, &push(5, ItemKind::Text, b"hi"), 100);
    let item = cb.current(100).unwrap().clone();
    assert_eq!(
        acts,
        vec![
            send(reply(5, ReplyResult::Stored)),
            ClipAction::Received { item_id: item.id, kind: ItemKind::Text, apply: true }
        ]
    );
    assert_eq!(item.data, b"hi".to_vec());
    assert_eq!(item.origin, Origin::Peer(PEER_A));
    assert!(!item.sensitive);
    assert!(pushes(&acts).is_empty()); // nothing is forwarded: no echo
}

#[test]
fn separate_mode_keeps_it_in_history_only() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::ReceiveOnly, ShareMode::Separate);
    let acts = b.on_message(&mut cb, &push(5, ItemKind::Text, b"hi"), 100);
    let id = cb.current(100).unwrap().id;
    assert_eq!(acts[1], ClipAction::Received { item_id: id, kind: ItemKind::Text, apply: false });
}

#[test]
fn not_allowed() {
    for mode in [PeerMode::Off, PeerMode::SendOnly] {
        let mut cb = clip();
        let mut b = ClipSession::new(PEER_A, mode, ShareMode::Shared);
        let acts = b.on_message(&mut cb, &push(5, ItemKind::Text, b"hi"), 0);
        assert_eq!(acts, vec![send(reply(5, ReplyResult::NotAllowed))]);
        assert_eq!(cb.history(0).len(), 0);
    }
}

#[test]
fn too_large_and_bad_data() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    let big = push(1, ItemKind::Text, &vec![b'a'; MAX_SYNC_TEXT + 1]);
    assert_eq!(b.on_message(&mut cb, &big, 0), vec![send(reply(1, ReplyResult::TooLarge))]);
    let files = push(2, ItemKind::FileList, &vec![0u8; MAX_SYNC_FILE_LIST + 1]);
    assert_eq!(b.on_message(&mut cb, &files, 0), vec![send(reply(2, ReplyResult::TooLarge))]);
    let broken = push(3, ItemKind::Text, &[0xFF]);
    assert_eq!(b.on_message(&mut cb, &broken, 0), vec![send(reply(3, ReplyResult::BadData))]);
    let empty = push(4, ItemKind::Text, &[]);
    assert_eq!(b.on_message(&mut cb, &empty, 0), vec![send(reply(4, ReplyResult::BadData))]);
    assert_eq!(cb.history(0).len(), 0);
}

#[test]
fn a_received_item_is_never_marked_sensitive() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    b.on_message(&mut cb, &push(1, ItemKind::Text, b"x"), 0);
    assert!(!cb.current(0).unwrap().sensitive);
}

#[test]
fn rate_limit() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    for i in 0..RATE_MAX_ITEMS {
        let text = format!("t{}", i);
        let acts = b.on_message(&mut cb, &push(i as u64, ItemKind::Text, text.as_bytes()), 100);
        assert_eq!(acts[0], send(reply(i as u64, ReplyResult::Stored)));
    }
    let acts = b.on_message(&mut cb, &push(50, ItemKind::Text, b"one too many"), 105);
    assert_eq!(acts, vec![send(reply(50, ReplyResult::TooFast))]);
    assert_eq!(cb.history(105).len(), RATE_MAX_ITEMS);
    // the window has passed
    let acts = b.on_message(&mut cb, &push(51, ItemKind::Text, b"later"), 100 + RATE_WINDOW_SECS);
    assert_eq!(acts[0], send(reply(51, ReplyResult::Stored)));
}

#[test]
fn refused_pushes_do_not_use_up_the_rate_limit() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    for i in 0..30u64 {
        b.on_message(&mut cb, &push(i, ItemKind::Text, &[0xFF]), 0);
    }
    assert_eq!(b.recent_count(), 0);
    let acts = b.on_message(&mut cb, &push(99, ItemKind::Text, b"ok"), 0);
    assert_eq!(acts[0], send(reply(99, ReplyResult::Stored)));
}

#[test]
fn same_item_twice_is_one_history_entry() {
    let mut cb = clip();
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    b.on_message(&mut cb, &push(1, ItemKind::Text, b"same"), 0);
    b.on_message(&mut cb, &push(2, ItemKind::Text, b"same"), 1);
    assert_eq!(cb.history(1).len(), 1);
}

#[test]
fn reply_is_matched_to_a_pending_push() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    a.local_copy(&mut cb, ItemKind::Text, b"x".to_vec(), false, 0);
    let acts = a.on_message(&mut cb, &reply(1, ReplyResult::NotAllowed), 1);
    assert_eq!(acts, vec![ClipAction::PeerReply { seq: 1, result: ReplyResult::NotAllowed }]);
    assert!(a.pending_seqs().is_empty());
    // a second reply and an unknown one are ignored
    assert!(a.on_message(&mut cb, &reply(1, ReplyResult::Stored), 2).is_empty());
    assert!(a.on_message(&mut cb, &reply(77, ReplyResult::Stored), 2).is_empty());
}

#[test]
fn disconnect_wipes_what_came_from_the_peer() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    a.local_copy(&mut cb, ItemKind::Text, b"mine".to_vec(), false, 0);
    a.on_message(&mut cb, &push(1, ItemKind::Text, b"theirs"), 1);
    cb.copy(ItemKind::Text, b"other peer".to_vec(), false, Origin::Peer(PEER_B), 2);
    a.on_disconnect(&mut cb, true);
    let mut data: Vec<Vec<u8>> = cb.history(3).iter().map(|i| i.data.clone()).collect();
    data.sort();
    assert_eq!(data, vec![b"mine".to_vec(), b"other peer".to_vec()]);
    assert!(a.pending_seqs().is_empty());
    assert_eq!(a.recent_count(), 0);
}

#[test]
fn disconnect_without_wipe_keeps_everything() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared);
    a.on_message(&mut cb, &push(1, ItemKind::Text, b"theirs"), 1);
    a.on_disconnect(&mut cb, false);
    assert_eq!(cb.history(2).len(), 1);
}

#[test]
fn modes_can_be_changed_while_the_session_lives() {
    let mut cb = clip();
    let mut a = ClipSession::new(PEER_A, PeerMode::Off, ShareMode::Shared);
    assert!(a.local_copy(&mut cb, ItemKind::Text, b"one".to_vec(), false, 0).is_empty());
    a.set_mode(PeerMode::Both);
    assert_eq!(pushes(&a.local_copy(&mut cb, ItemKind::Text, b"two".to_vec(), false, 1)).len(), 1);
    a.set_share_mode(ShareMode::Separate);
    assert!(a.local_copy(&mut cb, ItemKind::Text, b"three".to_vec(), false, 2).is_empty());
    assert_eq!((a.mode(), a.share_mode(), a.peer()), (PeerMode::Both, ShareMode::Separate, PEER_A));
}

// ------------------------------------------------------------------ two devices, only bytes cross

#[test]
fn copy_on_one_device_arrives_on_the_other_through_bytes() {
    let mut cb_a = clip();
    let mut cb_b = clip();
    let mut a = ClipSession::new(PEER_B, PeerMode::Both, ShareMode::Shared); // A's session for peer B
    let mut b = ClipSession::new(PEER_A, PeerMode::Both, ShareMode::Shared); // B's session for peer A
    let text = "n\u{e4}mn";
    let acts = a.local_copy(&mut cb_a, ItemKind::Text, text.as_bytes().to_vec(), false, 10);
    let wire = match &acts[0] {
        ClipAction::Send(m) => m.encode().unwrap(),
        _ => panic!("no push"),
    };
    let replies = b.on_message(&mut cb_b, &Message::decode(&wire).unwrap(), 11);
    assert_eq!(cb_b.current(11).unwrap().data, text.as_bytes().to_vec());
    assert_eq!(cb_b.current(11).unwrap().origin, Origin::Peer(PEER_A));
    let reply_wire = match &replies[0] {
        ClipAction::Send(m) => m.encode().unwrap(),
        _ => panic!("no reply"),
    };
    let back = a.on_message(&mut cb_a, &Message::decode(&reply_wire).unwrap(), 12);
    assert_eq!(back, vec![ClipAction::PeerReply { seq: 1, result: ReplyResult::Stored }]);
    assert!(pushes(&replies).is_empty()); // the item that came from A is not sent back to A
}
