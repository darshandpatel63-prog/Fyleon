// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The sender and the receiver talk only through bytes (every message is encoded and decoded), with
//! an in-memory "disk" on the receiving side. Same cases as tools/reference-model/test_xfer_model.py.

use rld_transfer::FileRisk;
use rld_xfer::message::{reason, FileSpec, Message, XferError, MAX_CHUNK, MIN_CHUNK};
use rld_xfer::receiver::{Limits, OfferSummary, Receiver, RecvAction, RecvState};
use rld_xfer::sender::{SendAction, SendState, SendWork, Sender};
use std::collections::BTreeMap;

const CHUNK: u32 = MIN_CHUNK; // 16384: small, so that a few KB of test data already needs several chunks
const FREE: u64 = 1_000_000_000_000;
const RESERVE: u64 = 64 * 1024 * 1024;

fn limits() -> Limits {
    Limits { max_files: 100, max_total_bytes: 1_000_000_000, max_file_bytes: 1_000_000_000 }
}

/// A stand-in for SHA-256 (the platform supplies the real hash). Same function as in the Python tests.
fn test_hash(data: &[u8]) -> [u8; 32] {
    let mut out = [0u8; 32];
    for (i, b) in data.iter().enumerate() {
        out[i % 32] = out[i % 32].wrapping_mul(31).wrapping_add(*b).wrapping_add(i as u8);
    }
    out
}

fn sample(seed: usize, n: usize) -> Vec<u8> {
    (0..n).map(|i| ((i * seed + 7) % 251) as u8).collect()
}

fn chunk_msg(tid: u64, file_index: u32, chunk_index: u32, data: Vec<u8>) -> Message {
    Message::Chunk { transfer_id: tid, file_index, chunk_index, data }
}

fn path_of(name: &str) -> Vec<String> {
    vec![name.to_string()]
}

#[derive(Default)]
struct Disk {
    partials: BTreeMap<usize, Vec<u8>>,
    finals: BTreeMap<String, Vec<u8>>,
    deleted: Vec<usize>,
}

impl Disk {
    /// Does what the actions say, like the platform would. `AskUser`, `Finished` and `Aborted` go to `log`.
    fn apply(
        &mut self,
        receiver: &mut Receiver,
        actions: Vec<RecvAction>,
        to_sender: &mut Vec<Message>,
        log: &mut Vec<RecvAction>,
    ) {
        let mut pending: Vec<RecvAction> = actions;
        while !pending.is_empty() {
            let a = pending.remove(0);
            match a {
                RecvAction::Send(m) => to_sender.push(m),
                RecvAction::CreatePartial { file_index, size, resume, .. } => {
                    if !resume || !self.partials.contains_key(&file_index) {
                        self.partials.insert(file_index, vec![0u8; size as usize]);
                    }
                }
                RecvAction::Write { file_index, offset, data } => {
                    let buf = self.partials.get_mut(&file_index).unwrap();
                    let start = offset as usize;
                    buf[start..start + data.len()].copy_from_slice(&data);
                }
                RecvAction::ComputeHash { file_index } => {
                    let h = test_hash(self.partials.get(&file_index).unwrap());
                    let more = receiver.file_hash(file_index, h);
                    pending.extend(more);
                }
                RecvAction::Finalize { file_index, path } => {
                    let data = self.partials.remove(&file_index).unwrap();
                    self.finals.insert(path.join("/"), data);
                }
                RecvAction::DeletePartial { file_index, .. } => {
                    self.partials.remove(&file_index);
                    self.deleted.push(file_index);
                }
                other => log.push(other),
            }
        }
    }
}

struct Opts {
    free: u64,
    accept: bool,
    confirm: bool,
    resume: Vec<Option<Vec<u8>>>,
    tamper: Option<fn(Message) -> Message>,
    max_chunks: Option<usize>,
}

fn opts() -> Opts {
    Opts { free: FREE, accept: true, confirm: true, resume: Vec::new(), tamper: None, max_chunks: None }
}

struct Run {
    rlog: Vec<RecvAction>,
    slog: Vec<SendAction>,
    delivered: usize,
    stopped: bool,
}

fn roundtrip(m: &Message) -> Message {
    Message::decode(&m.encode().unwrap()).unwrap()
}

/// Moves messages between the two machines until nothing more happens. Every message goes through
/// encode and decode, so only bytes cross. `max_chunks` stops delivery after that many Chunk messages.
fn run(sender: &mut Sender, receiver: &mut Receiver, sources: &[Vec<u8>], disk: &mut Disk, o: &Opts) -> Run {
    let mut res = Run { rlog: Vec::new(), slog: Vec::new(), delivered: 0, stopped: false };
    let mut to_receiver: Vec<Message> = vec![sender.offer()];
    let mut to_sender: Vec<Message> = Vec::new();
    loop {
        let mut progress = false;
        while let Some(w) = sender.next_work() {
            progress = true;
            match w {
                SendWork::Read { file_index, chunk_index, offset, len } => {
                    let start = offset as usize;
                    let data = sources[file_index][start..start + len].to_vec();
                    to_receiver.push(sender.chunk(file_index, chunk_index, data).unwrap());
                }
                SendWork::Hash { file_index } => {
                    to_receiver.push(sender.file_hash(file_index, test_hash(&sources[file_index])).unwrap());
                }
            }
        }
        while !to_receiver.is_empty() {
            progress = true;
            let mut m = roundtrip(&to_receiver.remove(0));
            let is_chunk = matches!(m, Message::Chunk { .. });
            if is_chunk {
                if let Some(max) = o.max_chunks {
                    if res.delivered >= max {
                        res.stopped = true;
                        return res;
                    }
                }
                res.delivered += 1;
                if let Some(f) = o.tamper {
                    m = f(m);
                }
            }
            let acts = receiver.on_message(&m, o.free);
            let asked = acts.iter().any(|a| matches!(a, RecvAction::AskUser(_)));
            disk.apply(receiver, acts, &mut to_sender, &mut res.rlog);
            if asked {
                let more = if o.accept { receiver.accept(o.confirm, &o.resume).unwrap() } else { receiver.decline() };
                disk.apply(receiver, more, &mut to_sender, &mut res.rlog);
            }
        }
        while !to_sender.is_empty() {
            progress = true;
            let m = roundtrip(&to_sender.remove(0));
            let acts = sender.on_message(&m);
            res.slog.extend(acts);
        }
        if !progress {
            return res;
        }
    }
}

fn new_pair(files: &[(&str, Vec<u8>)]) -> (Sender, Receiver, Vec<Vec<u8>>) {
    let specs: Vec<FileSpec> =
        files.iter().map(|(p, d)| FileSpec { path: p.to_string(), size: d.len() as u64 }).collect();
    let sources: Vec<Vec<u8>> = files.iter().map(|(_, d)| d.clone()).collect();
    (Sender::new(7, CHUNK, specs).unwrap(), Receiver::new(limits()), sources)
}

fn files() -> Vec<(&'static str, Vec<u8>)> {
    vec![
        ("docs/a.txt", sample(3, 40000)),
        ("b.bin", sample(5, CHUNK as usize)),
        ("empty.txt", Vec::new()),
        ("c.bin", sample(11, CHUNK as usize * 2 + 1)),
    ]
}

fn ask_of(log: &[RecvAction]) -> OfferSummary {
    log.iter()
        .find_map(|a| match a {
            RecvAction::AskUser(s) => Some(s.clone()),
            _ => None,
        })
        .unwrap()
}

fn flip(m: Message) -> Message {
    match m {
        Message::Chunk { transfer_id, file_index, chunk_index, data } => {
            let mut data = data;
            if file_index == 3 && chunk_index == 1 {
                data[0] ^= 1;
            }
            Message::Chunk { transfer_id, file_index, chunk_index, data }
        }
        other => other,
    }
}

// ------------------------------------------------------------------ whole flows

#[test]
fn whole_transfer() {
    let files = files();
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let res = run(&mut sender, &mut receiver, &sources, &mut disk, &opts());
    for (path, data) in &files {
        assert_eq!(disk.finals.get(*path), Some(data));
    }
    assert_eq!(disk.finals.len(), 4);
    assert!(disk.partials.is_empty());
    assert_eq!(receiver.state(), RecvState::Finished);
    assert_eq!(sender.state(), SendState::Finished);
    assert!(res.rlog.contains(&RecvAction::Finished { verified: 4, failed: 0 }));
    assert!(res.slog.contains(&SendAction::Finished { ok: 4, failed: 0 }));
    let ask = ask_of(&res.rlog);
    assert_eq!(ask.file_count, 4);
    assert_eq!(ask.total_bytes, 40000 + CHUNK as u64 + 0 + CHUNK as u64 * 2 + 1);
    assert_eq!(ask.names, vec!["docs/a.txt", "b.bin", "empty.txt", "c.bin"]);
    assert_eq!(res.delivered, 3 + 1 + 0 + 3);
}

#[test]
fn corrupted_chunk_fails_only_that_file() {
    let files = files();
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut o = opts();
    o.tamper = Some(flip);
    let res = run(&mut sender, &mut receiver, &sources, &mut disk, &o);
    assert!(!disk.finals.contains_key("c.bin"));
    assert_eq!(disk.finals.keys().cloned().collect::<Vec<String>>(), vec!["b.bin", "docs/a.txt", "empty.txt"]);
    assert_eq!(disk.deleted, vec![3usize]);
    assert!(res.rlog.contains(&RecvAction::Finished { verified: 3, failed: 1 }));
    assert!(res.slog.contains(&SendAction::FileDone { file_index: 3, ok: false }));
    assert!(res.slog.contains(&SendAction::Finished { ok: 3, failed: 1 }));
}

#[test]
fn resume_sends_only_missing_chunks() {
    let files = vec![("big.bin", sample(13, CHUNK as usize * 6 + 100)), ("small.txt", sample(2, 500))];
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut o = opts();
    o.max_chunks = Some(3);
    let first = run(&mut sender, &mut receiver, &sources, &mut disk, &o);
    assert!(first.stopped);
    let saved = vec![receiver.chunk_map_bytes(0), receiver.chunk_map_bytes(1)];
    receiver.connection_lost();
    sender.connection_lost();
    assert_eq!(receiver.state(), RecvState::Aborted);
    assert!(disk.partials.contains_key(&0)); // the partial file stays

    // second attempt: new machines, same transfer id, same files, saved maps
    let (mut sender2, mut receiver2, _) = new_pair(&files);
    let mut o2 = opts();
    o2.resume = saved;
    let second = run(&mut sender2, &mut receiver2, &sources, &mut disk, &o2);
    assert_eq!(second.delivered, 7 + 1 - 3); // 7 chunks of big.bin plus 1 of small.txt, minus the 3 kept
    for (path, data) in &files {
        assert_eq!(disk.finals.get(*path), Some(data));
    }
    assert_eq!(receiver2.state(), RecvState::Finished);
}

#[test]
fn resume_with_bad_map_starts_that_file_again() {
    let files = vec![("f.bin", sample(9, CHUNK as usize * 2))];
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut o = opts();
    o.resume = vec![Some(vec![1u8, 2, 3])];
    let res = run(&mut sender, &mut receiver, &sources, &mut disk, &o);
    assert_eq!(res.delivered, 2);
    assert_eq!(disk.finals.get("f.bin"), Some(&files[0].1));
    assert!(disk.deleted.contains(&0));
}

#[test]
fn all_chunks_kept_only_hash_remains() {
    let files = vec![("f.bin", sample(9, CHUNK as usize * 2))];
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    disk.partials.insert(0, files[0].1.clone()); // everything is already on disk
    let mut o = opts();
    o.resume = vec![Some(vec![3u8])];
    let res = run(&mut sender, &mut receiver, &sources, &mut disk, &o);
    assert_eq!(res.delivered, 0);
    assert_eq!(disk.finals.get("f.bin"), Some(&files[0].1));
}

#[test]
fn duplicate_chunk_is_ignored() {
    let files = vec![("f.bin", sample(9, CHUNK as usize * 2))];
    let (sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut to_sender: Vec<Message> = Vec::new();
    let mut log: Vec<RecvAction> = Vec::new();
    let acts = receiver.on_message(&sender.offer(), FREE);
    disk.apply(&mut receiver, acts, &mut to_sender, &mut log);
    let more = receiver.accept(true, &[]).unwrap();
    disk.apply(&mut receiver, more, &mut to_sender, &mut log);
    let c0 = chunk_msg(7, 0, 0, sources[0][..CHUNK as usize].to_vec());
    let a1 = receiver.on_message(&c0, FREE);
    let a2 = receiver.on_message(&c0, FREE);
    assert_eq!(a1.len(), 1);
    assert!(matches!(a1[0], RecvAction::Write { .. }));
    assert!(a2.is_empty());
    assert_eq!(receiver.state(), RecvState::Receiving);
}

#[test]
fn executable_needs_second_tap() {
    let files = vec![("setup.exe", sample(1, 100)), ("ok.txt", sample(2, 100))];
    let (sender, mut receiver, _) = new_pair(&files);
    let acts = receiver.on_message(&sender.offer(), FREE);
    assert_eq!(ask_of(&acts).risks, vec![FileRisk::Executable, FileRisk::Normal]);
    assert_eq!(receiver.accept(false, &[]).unwrap_err(), XferError::NeedsConfirm);
    assert_eq!(receiver.state(), RecvState::Offered); // still waiting, nothing was sent
    assert!(receiver.accept(true, &[]).is_ok());
    assert_eq!(receiver.accept(true, &[]).unwrap_err(), XferError::WrongState);
}

#[test]
fn archive_does_not_need_second_tap() {
    let files = vec![("a.zip", sample(1, 100))];
    let (sender, mut receiver, _) = new_pair(&files);
    let acts = receiver.on_message(&sender.offer(), FREE);
    assert_eq!(ask_of(&acts).risks, vec![FileRisk::Archive]);
    assert!(receiver.accept(false, &[]).is_ok());
}

#[test]
fn decline() {
    let files = files();
    let (mut sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut o = opts();
    o.accept = false;
    let res = run(&mut sender, &mut receiver, &sources, &mut disk, &o);
    assert_eq!(receiver.state(), RecvState::Aborted);
    assert_eq!(sender.state(), SendState::Aborted);
    assert!(res.slog.contains(&SendAction::Rejected { reason: reason::DECLINED }));
    assert!(disk.finals.is_empty());
    assert!(disk.partials.is_empty());
    assert_eq!(res.delivered, 0);
}

// ------------------------------------------------------------------ offers that are refused

fn offer(chunk: u32, list: &[(&str, u64)]) -> Message {
    let files: Vec<FileSpec> = list.iter().map(|(p, s)| FileSpec { path: p.to_string(), size: *s }).collect();
    Message::Offer { transfer_id: 1, chunk_size: chunk, files }
}

fn refuse(msg: Message, code: u8, lim: Limits, free: u64) {
    let mut receiver = Receiver::new(lim);
    let acts = receiver.on_message(&msg, free);
    assert_eq!(
        acts,
        vec![
            RecvAction::Send(Message::Reject { transfer_id: 1, reason: code }),
            RecvAction::Aborted { reason: code }
        ]
    );
    assert_eq!(receiver.state(), RecvState::Aborted);
    assert!(receiver.summary().is_none());
    assert!(receiver.chunk_map_bytes(0).is_none());
    assert!(receiver.on_message(&chunk_msg(1, 0, 0, vec![1u8]), free).is_empty());
}

#[test]
fn bad_paths_are_invalid() {
    let mut bad: Vec<String> = vec![
        "../x",
        "a/../b",
        "/etc/passwd",
        "\\win",
        "a//b",
        "a/",
        "con.txt",
        "x\u{202e}txt.exe",
        "a:b",
    ]
    .into_iter()
    .map(|s| s.to_string())
    .collect();
    bad.push("a".repeat(300));
    bad.push(format!("{}/f", vec!["d"; 17].join("/")));
    for p in bad {
        refuse(offer(CHUNK, &[(p.as_str(), 5)]), reason::INVALID, limits(), FREE);
    }
}

#[test]
fn bad_chunk_size_or_no_files_is_invalid() {
    refuse(offer(100, &[("a", 1)]), reason::INVALID, limits(), FREE);
    refuse(offer(MAX_CHUNK + 1, &[("a", 1)]), reason::INVALID, limits(), FREE);
    refuse(offer(CHUNK, &[]), reason::INVALID, limits(), FREE);
}

#[test]
fn limits_are_policy_refusals() {
    let small = Limits { max_files: 2, max_total_bytes: 1000, max_file_bytes: 600 };
    refuse(offer(CHUNK, &[("a", 1), ("b", 1), ("c", 1)]), reason::POLICY, small, FREE);
    refuse(offer(CHUNK, &[("a", 700)]), reason::POLICY, small, FREE);
    refuse(offer(CHUNK, &[("a", 600), ("b", 600)]), reason::POLICY, small, FREE);
    // the same name in another letter case, and a name that is both a file and a folder
    refuse(offer(CHUNK, &[("A.txt", 1), ("a.TXT", 1)]), reason::POLICY, limits(), FREE);
    refuse(offer(CHUNK, &[("a", 1), ("a/b", 1)]), reason::POLICY, limits(), FREE);
}

#[test]
fn huge_size_is_refused_before_anything_is_allocated() {
    refuse(offer(CHUNK, &[("a", 1u64 << 60)]), reason::POLICY, limits(), FREE);
    refuse(offer(CHUNK, &[("a", u64::MAX)]), reason::POLICY, limits(), FREE);
}

#[test]
fn not_enough_space() {
    refuse(offer(CHUNK, &[("a", 1000)]), reason::NO_SPACE, limits(), 1000 + RESERVE - 1);
    let mut receiver = Receiver::new(limits());
    let acts = receiver.on_message(&offer(CHUNK, &[("a", 1000)]), 1000 + RESERVE);
    assert!(matches!(acts[0], RecvAction::AskUser(_)));
}

#[test]
fn message_before_offer_is_a_violation() {
    let mut receiver = Receiver::new(limits());
    let acts = receiver.on_message(&chunk_msg(5, 0, 0, vec![1u8]), FREE);
    assert_eq!(
        acts,
        vec![
            RecvAction::Send(Message::Cancel { transfer_id: 5, reason: reason::PROTOCOL }),
            RecvAction::Aborted { reason: reason::PROTOCOL }
        ]
    );
}

// ------------------------------------------------------------------ the other side misbehaves

/// A receiver that has seen an offer of f.bin (2 full chunks and 10 bytes) and g.bin (20 bytes).
fn started(accept: bool) -> (Receiver, Vec<Vec<u8>>) {
    let files = vec![("f.bin", sample(9, CHUNK as usize * 2 + 10)), ("g.bin", sample(4, 20))];
    let (sender, mut receiver, sources) = new_pair(&files);
    let mut disk = Disk::default();
    let mut to_sender: Vec<Message> = Vec::new();
    let mut log: Vec<RecvAction> = Vec::new();
    let acts = receiver.on_message(&sender.offer(), FREE);
    disk.apply(&mut receiver, acts, &mut to_sender, &mut log);
    if accept {
        let more = receiver.accept(true, &[]).unwrap();
        disk.apply(&mut receiver, more, &mut to_sender, &mut log);
    }
    (receiver, sources)
}

fn assert_protocol_abort(acts: &[RecvAction], receiver: &Receiver) {
    assert!(acts.contains(&RecvAction::Send(Message::Cancel { transfer_id: 7, reason: reason::PROTOCOL })));
    assert!(acts.contains(&RecvAction::Aborted { reason: reason::PROTOCOL }));
    assert_eq!(receiver.state(), RecvState::Aborted);
}

#[test]
fn chunk_before_accept() {
    let (mut r, src) = started(false);
    let acts = r.on_message(&chunk_msg(7, 0, 0, src[0][..CHUNK as usize].to_vec()), FREE);
    assert_protocol_abort(&acts, &r);
}

#[test]
fn wrong_chunk_length() {
    let (mut r, src) = started(true);
    let acts = r.on_message(&chunk_msg(7, 0, 0, src[0][..CHUNK as usize - 1].to_vec()), FREE);
    assert_protocol_abort(&acts, &r);
}

#[test]
fn last_chunk_must_have_the_exact_remainder() {
    let (mut r, _) = started(true);
    let acts = r.on_message(&chunk_msg(7, 0, 2, vec![0u8; 11]), FREE);
    assert_protocol_abort(&acts, &r);
    let (mut r, src) = started(true);
    let acts = r.on_message(&chunk_msg(7, 0, 2, src[0][CHUNK as usize * 2..].to_vec()), FREE);
    assert_eq!(acts.len(), 1);
    assert!(matches!(acts[0], RecvAction::Write { .. }));
}

#[test]
fn index_out_of_range() {
    let msgs = vec![
        chunk_msg(7, 0, 3, vec![1u8]),
        chunk_msg(7, 2, 0, vec![1u8]),
        Message::FileEnd { transfer_id: 7, file_index: 2, hash: [0u8; 32] },
    ];
    for m in msgs {
        let (mut r, _) = started(true);
        let acts = r.on_message(&m, FREE);
        assert_protocol_abort(&acts, &r);
    }
}

#[test]
fn wrong_transfer_id() {
    let (mut r, src) = started(true);
    let acts = r.on_message(&chunk_msg(8, 0, 0, src[0][..CHUNK as usize].to_vec()), FREE);
    assert_protocol_abort(&acts, &r);
}

#[test]
fn file_end_twice() {
    let (mut r, _) = started(true);
    let end = Message::FileEnd { transfer_id: 7, file_index: 0, hash: [0u8; 32] };
    assert!(r.on_message(&end, FREE).is_empty());
    let acts = r.on_message(&end, FREE);
    assert_protocol_abort(&acts, &r);
}

#[test]
fn unexpected_message_kinds() {
    let msgs = vec![
        offer(CHUNK, &[("z", 1)]),
        Message::Accept { transfer_id: 7 },
        Message::Want { transfer_id: 7, file_index: 0, map: vec![1u8] },
        Message::FileResult { transfer_id: 7, file_index: 0, ok: true },
    ];
    for m in msgs {
        let m = match m {
            Message::Offer { chunk_size, files, .. } => Message::Offer { transfer_id: 7, chunk_size, files },
            other => other,
        };
        let (mut r, _) = started(true);
        let acts = r.on_message(&m, FREE);
        assert_protocol_abort(&acts, &r);
    }
}

#[test]
fn chunk_after_file_is_complete_and_ended() {
    let (mut r, src) = started(true);
    let data = src[1].clone();
    r.on_message(&chunk_msg(7, 1, 0, data.clone()), FREE);
    let end = Message::FileEnd { transfer_id: 7, file_index: 1, hash: test_hash(&data) };
    let acts = r.on_message(&end, FREE); // now Hashing
    assert_eq!(acts, vec![RecvAction::ComputeHash { file_index: 1 }]);
    let acts = r.on_message(&chunk_msg(7, 1, 0, data), FREE);
    assert_protocol_abort(&acts, &r);
}

#[test]
fn file_hash_called_in_a_wrong_state_does_nothing() {
    let (mut r, _) = started(true);
    assert!(r.file_hash(0, [0u8; 32]).is_empty());
    assert!(r.file_hash(9, [0u8; 32]).is_empty());
    assert_eq!(r.state(), RecvState::Receiving);
}

#[test]
fn sender_cancel_deletes_partials() {
    let (mut r, src) = started(true);
    r.on_message(&chunk_msg(7, 0, 0, src[0][..CHUNK as usize].to_vec()), FREE);
    let acts = r.on_message(&Message::Cancel { transfer_id: 7, reason: reason::USER_CANCELLED }, FREE);
    assert_eq!(
        acts,
        vec![
            RecvAction::DeletePartial { file_index: 0, path: path_of("f.bin") },
            RecvAction::DeletePartial { file_index: 1, path: path_of("g.bin") },
            RecvAction::Aborted { reason: reason::USER_CANCELLED },
        ]
    );
    assert_eq!(r.state(), RecvState::Aborted);
}

#[test]
fn receiver_cancel_tells_the_sender_and_deletes_partials() {
    let (mut r, _) = started(true);
    let acts = r.cancel();
    assert_eq!(acts[0], RecvAction::Send(Message::Cancel { transfer_id: 7, reason: reason::USER_CANCELLED }));
    assert!(acts.contains(&RecvAction::DeletePartial { file_index: 0, path: path_of("f.bin") }));
    assert_eq!(acts.last(), Some(&RecvAction::Aborted { reason: reason::USER_CANCELLED }));
    assert!(r.cancel().is_empty());
}

#[test]
fn cancel_while_offered_is_a_decline() {
    let (mut r, _) = started(false);
    assert_eq!(
        r.cancel(),
        vec![
            RecvAction::Send(Message::Reject { transfer_id: 7, reason: reason::DECLINED }),
            RecvAction::Aborted { reason: reason::DECLINED }
        ]
    );
}

#[test]
fn verified_files_are_not_deleted_on_cancel() {
    let (mut r, src) = started(true);
    let data = src[1].clone();
    r.on_message(&chunk_msg(7, 1, 0, data.clone()), FREE);
    r.on_message(&Message::FileEnd { transfer_id: 7, file_index: 1, hash: test_hash(&data) }, FREE);
    let done = r.file_hash(1, test_hash(&data));
    assert!(done.contains(&RecvAction::Finalize { file_index: 1, path: path_of("g.bin") }));
    let acts = r.cancel();
    assert!(acts.contains(&RecvAction::DeletePartial { file_index: 0, path: path_of("f.bin") }));
    assert!(!acts.contains(&RecvAction::DeletePartial { file_index: 1, path: path_of("g.bin") }));
}

#[test]
fn connection_lost_keeps_partials() {
    let (mut r, _) = started(true);
    assert_eq!(r.connection_lost(), vec![RecvAction::Aborted { reason: reason::FAILED }]);
    assert_eq!(r.state(), RecvState::Aborted);
    assert!(r.connection_lost().is_empty());
}

// ------------------------------------------------------------------ the sender

fn specs(list: &[(&str, u64)]) -> Vec<FileSpec> {
    list.iter().map(|(p, s)| FileSpec { path: p.to_string(), size: *s }).collect()
}

fn accepted(list: &[(&str, u64)]) -> Sender {
    let mut sender = Sender::new(7, CHUNK, specs(list)).unwrap();
    sender.on_message(&Message::Accept { transfer_id: 7 });
    sender
}

fn want(tid: u64, file_index: u32, map: Vec<u8>) -> Message {
    Message::Want { transfer_id: tid, file_index, map }
}

#[test]
fn sender_new_refuses_bad_input() {
    assert_eq!(Sender::new(1, 100, specs(&[("a", 1)])).unwrap_err(), XferError::BadChunkSize);
    assert_eq!(Sender::new(1, CHUNK, Vec::new()).unwrap_err(), XferError::BadFileCount);
    assert_eq!(Sender::new(1, CHUNK, specs(&[("../a", 1)])).unwrap_err(), XferError::BadPath);
    assert_eq!(Sender::new(1, CHUNK, specs(&[("/a", 1)])).unwrap_err(), XferError::BadPath);
}

#[test]
fn no_work_before_accept_or_want() {
    let mut sender = Sender::new(7, CHUNK, specs(&[("a", CHUNK as u64 * 2)])).unwrap();
    assert!(sender.next_work().is_none());
    sender.on_message(&Message::Accept { transfer_id: 7 });
    assert_eq!(sender.state(), SendState::Sending);
    assert!(sender.next_work().is_none());
}

#[test]
fn work_order_reads_then_hash() {
    let mut sender = accepted(&[("a", CHUNK as u64 * 2 + 5), ("b", 0)]);
    sender.on_message(&want(7, 1, Vec::new()));
    sender.on_message(&want(7, 0, vec![0u8]));
    let mut work: Vec<SendWork> = Vec::new();
    while let Some(w) = sender.next_work() {
        work.push(w);
    }
    let c = CHUNK as usize;
    assert_eq!(
        work,
        vec![
            SendWork::Read { file_index: 0, chunk_index: 0, offset: 0, len: c },
            SendWork::Read { file_index: 0, chunk_index: 1, offset: c as u64, len: c },
            SendWork::Read { file_index: 0, chunk_index: 2, offset: c as u64 * 2, len: 5 },
            SendWork::Hash { file_index: 0 },
            SendWork::Hash { file_index: 1 },
        ]
    );
}

#[test]
fn resume_map_skips_chunks() {
    let mut sender = accepted(&[("a", CHUNK as u64 * 3)]);
    sender.on_message(&want(7, 0, vec![0b101u8]));
    let c = CHUNK as usize;
    assert_eq!(sender.next_work(), Some(SendWork::Read { file_index: 0, chunk_index: 1, offset: c as u64, len: c }));
    assert_eq!(sender.next_work(), Some(SendWork::Hash { file_index: 0 }));
    assert_eq!(sender.next_work(), None);
}

#[test]
fn chunk_and_hash_checks() {
    let mut sender = accepted(&[("a", CHUNK as u64 + 3)]);
    sender.on_message(&want(7, 0, vec![0u8]));
    assert_eq!(sender.chunk(0, 0, vec![0u8; CHUNK as usize - 1]).unwrap_err(), XferError::BadLength);
    assert_eq!(sender.chunk(0, 2, vec![0u8; 3]).unwrap_err(), XferError::OutOfRange);
    assert_eq!(sender.chunk(1, 0, vec![0u8; CHUNK as usize]).unwrap_err(), XferError::WrongState);
    assert_eq!(sender.chunk(0, 1, b"abc".to_vec()).unwrap(), chunk_msg(7, 0, 1, b"abc".to_vec()));
    // the hash was not asked for yet
    assert_eq!(sender.file_hash(0, [0u8; 32]).unwrap_err(), XferError::WrongState);
    sender.next_work();
    sender.next_work();
    assert_eq!(sender.next_work(), Some(SendWork::Hash { file_index: 0 }));
    let end = sender.file_hash(0, [9u8; 32]).unwrap();
    assert_eq!(end, Message::FileEnd { transfer_id: 7, file_index: 0, hash: [9u8; 32] });
    // only once
    assert_eq!(sender.file_hash(0, [9u8; 32]).unwrap_err(), XferError::WrongState);
}

fn violates(name: &str, msgs: Vec<Message>) {
    let mut sender = accepted(&[("a", CHUNK as u64 * 2)]);
    let mut acts: Vec<SendAction> = Vec::new();
    for m in msgs {
        acts = sender.on_message(&m);
    }
    assert!(acts.contains(&SendAction::Aborted { reason: reason::PROTOCOL }), "{}", name);
    assert_eq!(sender.state(), SendState::Aborted, "{}", name);
    assert!(sender.next_work().is_none(), "{}", name);
}

#[test]
fn violations_end_the_transfer() {
    violates("want twice", vec![want(7, 0, vec![0u8]), want(7, 0, vec![0u8])]);
    violates("want out of range", vec![want(7, 5, vec![0u8])]);
    violates("want with wrong map length", vec![want(7, 0, vec![0u8; 2])]);
    violates("want with stray bits", vec![want(7, 0, vec![0b100u8])]);
    violates("result before the end", vec![Message::FileResult { transfer_id: 7, file_index: 0, ok: true }]);
    violates("accept twice", vec![Message::Accept { transfer_id: 7 }]);
    violates("wrong id", vec![want(8, 0, vec![0u8])]);
}

#[test]
fn reject_and_cancel_from_the_receiver() {
    let mut sender = Sender::new(7, CHUNK, specs(&[("a", 1)])).unwrap();
    assert_eq!(
        sender.on_message(&Message::Reject { transfer_id: 7, reason: reason::NO_SPACE }),
        vec![SendAction::Rejected { reason: reason::NO_SPACE }]
    );
    assert_eq!(sender.state(), SendState::Aborted);
    let mut sender = accepted(&[("a", 1)]);
    assert_eq!(
        sender.on_message(&Message::Cancel { transfer_id: 7, reason: reason::USER_CANCELLED }),
        vec![SendAction::Aborted { reason: reason::USER_CANCELLED }]
    );
}

#[test]
fn sender_cancel_and_connection_lost() {
    let mut sender = accepted(&[("a", 1)]);
    assert_eq!(
        sender.cancel(),
        vec![
            SendAction::Send(Message::Cancel { transfer_id: 7, reason: reason::USER_CANCELLED }),
            SendAction::Aborted { reason: reason::USER_CANCELLED }
        ]
    );
    assert!(sender.cancel().is_empty());
    let mut sender = accepted(&[("a", 1)]);
    assert_eq!(sender.connection_lost(), vec![SendAction::Aborted { reason: reason::FAILED }]);
}
