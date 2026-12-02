// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Putting frames back together under the **drop-late** rule (docs/v2/13, class P2).
//!
//! * A frame is delivered as soon as all its packets are here, if it is newer than the last frame
//!   delivered. Older frames and late packets are dropped, never queued.
//! * A frame that never completes (lost packets, 200 ms timeout, or pushed out because too many
//!   frames are in flight) makes later frames undecodable. From then on delta frames are dropped
//!   until a key frame arrives, and a key frame is requested (at most once per second).
//! * Memory is bounded whatever the peer sends: at most 8 frames in flight, at most 4 MiB each.
//! * Frame numbers wrap around (serial-number arithmetic), so a long session never breaks.

use crate::packet::{VideoPacket, MAX_FRAME_BYTES};
use std::collections::BTreeMap;

pub const MAX_PENDING: usize = 8;
pub const FRAME_TIMEOUT_MS: u64 = 200;
pub const KEYFRAME_REQUEST_GAP_MS: u64 = 1000;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub id: u32,
    pub timestamp_ms: u32,
    pub keyframe: bool,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Output {
    Frame(Frame),
    /// Ask the sender for a key frame (already limited to once per second here).
    NeedKeyframe,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Stats {
    pub frames_delivered: u64,
    /// Frame numbers that were skipped between two delivered frames.
    pub frames_lost: u64,
    pub frames_dropped_waiting_keyframe: u64,
    pub late_or_duplicate_packets: u64,
    pub bad_packets: u64,
}

impl Stats {
    /// Loss in parts per thousand between an earlier reading and this one.
    pub fn loss_permille_since(&self, earlier: &Stats) -> u16 {
        let delivered = self.frames_delivered.saturating_sub(earlier.frames_delivered);
        let lost = self.frames_lost.saturating_sub(earlier.frames_lost);
        let total = delivered + lost;
        if total == 0 {
            return 0;
        }
        (lost.saturating_mul(1000) / total).min(1000) as u16
    }
}

fn newer(a: u32, b: u32) -> bool {
    a != b && a.wrapping_sub(b) < 0x8000_0000
}

struct Pending {
    count: u16,
    keyframe: bool,
    timestamp_ms: u32,
    first_seen_ms: u64,
    parts: Vec<Option<Vec<u8>>>,
    received: u16,
    bytes: usize,
}

pub struct Reassembler {
    pending: BTreeMap<u32, Pending>,
    last_delivered: Option<u32>,
    need_keyframe: bool,
    last_request_ms: Option<u64>,
    stats: Stats,
}

impl Default for Reassembler {
    fn default() -> Self {
        Reassembler::new()
    }
}

impl Reassembler {
    pub fn new() -> Reassembler {
        Reassembler {
            pending: BTreeMap::new(),
            last_delivered: None,
            need_keyframe: false,
            last_request_ms: None,
            stats: Stats::default(),
        }
    }

    pub fn stats(&self) -> Stats {
        self.stats
    }

    pub fn pending_frames(&self) -> usize {
        self.pending.len()
    }

    fn oldest_pending(&self) -> Option<u32> {
        let mut oldest: Option<u32> = None;
        for id in self.pending.keys() {
            oldest = match oldest {
                None => Some(*id),
                Some(o) => {
                    if newer(o, *id) {
                        Some(*id)
                    } else {
                        Some(o)
                    }
                }
            };
        }
        oldest
    }

    fn maybe_request(&mut self, now_ms: u64, out: &mut Vec<Output>) {
        if !self.need_keyframe {
            return;
        }
        let due = match self.last_request_ms {
            None => true,
            Some(t) => now_ms.saturating_sub(t) >= KEYFRAME_REQUEST_GAP_MS,
        };
        if due {
            self.last_request_ms = Some(now_ms);
            out.push(Output::NeedKeyframe);
        }
    }

    /// Adds one packet that was received at `now_ms` and returns what became ready.
    pub fn push(&mut self, now_ms: u64, packet: VideoPacket) -> Vec<Output> {
        let mut out: Vec<Output> = Vec::new();
        if let Some(last) = self.last_delivered {
            if !newer(packet.frame_id, last) {
                self.stats.late_or_duplicate_packets += 1;
                return out;
            }
        }
        if !self.pending.contains_key(&packet.frame_id) {
            if self.pending.len() >= MAX_PENDING {
                match self.oldest_pending() {
                    Some(oldest) if newer(packet.frame_id, oldest) => {
                        self.pending.remove(&oldest);
                        self.need_keyframe = true;
                    }
                    _ => {
                        self.stats.late_or_duplicate_packets += 1;
                        return out;
                    }
                }
            }
            self.pending.insert(
                packet.frame_id,
                Pending {
                    count: packet.count,
                    keyframe: packet.keyframe,
                    timestamp_ms: packet.timestamp_ms,
                    first_seen_ms: now_ms,
                    parts: vec![None; usize::from(packet.count)],
                    received: 0,
                    bytes: 0,
                },
            );
        }
        let complete = match self.pending.get_mut(&packet.frame_id) {
            None => return out,
            Some(p) => {
                if p.count != packet.count
                    || p.keyframe != packet.keyframe
                    || p.timestamp_ms != packet.timestamp_ms
                {
                    self.stats.bad_packets += 1;
                    return out;
                }
                let index = usize::from(packet.index);
                if index >= p.parts.len() || p.parts[index].is_some() {
                    self.stats.late_or_duplicate_packets += 1;
                    return out;
                }
                if p.bytes + packet.payload.len() > MAX_FRAME_BYTES {
                    self.stats.bad_packets += 1;
                    return out;
                }
                p.bytes += packet.payload.len();
                p.parts[index] = Some(packet.payload);
                p.received += 1;
                p.received == p.count
            }
        };
        if complete {
            if let Some(p) = self.pending.remove(&packet.frame_id) {
                self.deliver(packet.frame_id, p, &mut out);
            }
        }
        self.maybe_request(now_ms, &mut out);
        out
    }

    fn deliver(&mut self, id: u32, p: Pending, out: &mut Vec<Output>) {
        // frames that are still pending and older than this one are given up
        let older: Vec<u32> = self.pending.keys().copied().filter(|k| newer(id, *k)).collect();
        for k in older {
            self.pending.remove(&k);
        }
        match self.last_delivered {
            Some(last) => {
                let missing = id.wrapping_sub(last).wrapping_sub(1);
                if missing > 0 {
                    self.stats.frames_lost += u64::from(missing).min(1000);
                    self.need_keyframe = true;
                }
            }
            None => {
                if !p.keyframe {
                    self.need_keyframe = true;
                }
            }
        }
        self.last_delivered = Some(id);
        let mut data: Vec<u8> = Vec::with_capacity(p.bytes);
        for part in p.parts.into_iter().flatten() {
            data.extend_from_slice(&part);
        }
        if self.need_keyframe && !p.keyframe {
            self.stats.frames_dropped_waiting_keyframe += 1;
            return;
        }
        if p.keyframe {
            self.need_keyframe = false;
        }
        self.stats.frames_delivered += 1;
        out.push(Output::Frame(Frame { id, timestamp_ms: p.timestamp_ms, keyframe: p.keyframe, data }));
    }

    /// Call regularly (for example every 20 ms): gives up on frames that did not complete in time.
    pub fn poll(&mut self, now_ms: u64) -> Vec<Output> {
        let mut out: Vec<Output> = Vec::new();
        let expired: Vec<u32> = self
            .pending
            .iter()
            .filter(|(_, p)| now_ms.saturating_sub(p.first_seen_ms) >= FRAME_TIMEOUT_MS)
            .map(|(id, _)| *id)
            .collect();
        for id in expired {
            self.pending.remove(&id);
            self.need_keyframe = true;
        }
        self.maybe_request(now_ms, &mut out);
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::packet::packetize;

    fn frame_packets(id: u32, key: bool, size: usize) -> Vec<VideoPacket> {
        let data: Vec<u8> = (0..size).map(|i| ((i % 200) as u8).wrapping_add(id as u8)).collect();
        packetize(id, id.wrapping_mul(16), key, &data, 1000).unwrap()
    }

    fn frames(out: &[Output]) -> Vec<u32> {
        out.iter()
            .filter_map(|o| match o {
                Output::Frame(f) => Some(f.id),
                Output::NeedKeyframe => None,
            })
            .collect()
    }

    fn asks(out: &[Output]) -> usize {
        out.iter().filter(|o| **o == Output::NeedKeyframe).count()
    }

    fn push_all(r: &mut Reassembler, now: u64, id: u32, key: bool, size: usize) -> Vec<Output> {
        let mut out: Vec<Output> = Vec::new();
        for p in frame_packets(id, key, size) {
            out.extend(r.push(now, p));
        }
        out
    }

    #[test]
    fn frames_are_put_together_whatever_the_packet_order() {
        let mut r = Reassembler::new();
        let packets = frame_packets(1, true, 2500);
        let expected: Vec<u8> = (0..2500usize).map(|i| ((i % 200) as u8).wrapping_add(1)).collect();
        let mut got: Vec<Output> = Vec::new();
        for p in packets.into_iter().rev() {
            got.extend(r.push(100, p));
        }
        assert_eq!(frames(&got), vec![1]);
        match &got[0] {
            Output::Frame(f) => {
                assert_eq!(f.data, expected);
                assert!(f.keyframe);
                assert_eq!(f.timestamp_ms, 16);
            }
            other => panic!("expected a frame, got {:?}", other),
        }
        assert_eq!(r.pending_frames(), 0);
        assert_eq!(r.stats().frames_delivered, 1);
    }

    #[test]
    fn a_delta_frame_first_is_dropped_and_a_key_frame_is_requested() {
        let mut r = Reassembler::new();
        let out = push_all(&mut r, 100, 1, false, 500);
        assert_eq!(frames(&out), Vec::<u32>::new());
        assert_eq!(asks(&out), 1);
        assert_eq!(r.stats().frames_dropped_waiting_keyframe, 1);
        assert_eq!(frames(&push_all(&mut r, 150, 2, true, 500)), vec![2]);
        assert_eq!(frames(&push_all(&mut r, 160, 3, false, 500)), vec![3]);
    }

    #[test]
    fn a_lost_frame_makes_delta_frames_wait_for_the_next_key_frame() {
        let mut r = Reassembler::new();
        assert_eq!(frames(&push_all(&mut r, 100, 1, true, 800)), vec![1]);
        // frame 2 never arrives; frame 3 is a delta frame
        let out = push_all(&mut r, 140, 3, false, 800);
        assert_eq!(frames(&out), Vec::<u32>::new());
        assert_eq!(asks(&out), 1);
        assert_eq!(r.stats().frames_lost, 1);
        assert_eq!(frames(&push_all(&mut r, 160, 4, false, 800)), Vec::<u32>::new());
        assert_eq!(frames(&push_all(&mut r, 180, 5, true, 800)), vec![5]);
        assert_eq!(frames(&push_all(&mut r, 200, 6, false, 800)), vec![6]);
        // delivered: frames 1, 5, 6 (3); lost: frame 2 (1) -> 1 of 4 = 250 per thousand
        assert_eq!(r.stats().loss_permille_since(&Stats::default()), 250);
    }

    #[test]
    fn late_and_duplicate_packets_are_dropped() {
        let mut r = Reassembler::new();
        let first = frame_packets(5, true, 800);
        for p in first.clone() {
            r.push(100, p);
        }
        // the same frame again, and an older frame (one packet each)
        for p in first {
            assert!(r.push(110, p).is_empty());
        }
        for p in frame_packets(4, true, 800) {
            assert!(r.push(120, p).is_empty());
        }
        assert_eq!(r.stats().late_or_duplicate_packets, 2);
        assert_eq!(r.stats().frames_delivered, 1);
        // a duplicate inside a frame that is still being collected
        let two = frame_packets(6, true, 1500);
        r.push(130, two[0].clone());
        r.push(131, two[0].clone());
        assert_eq!(r.stats().late_or_duplicate_packets, 3);
    }

    #[test]
    fn a_frame_that_does_not_complete_times_out_and_key_frame_requests_are_limited() {
        let mut r = Reassembler::new();
        let packets = frame_packets(1, true, 2500);
        r.push(1000, packets[0].clone());
        assert_eq!(r.pending_frames(), 1);
        assert!(r.poll(1199).is_empty());
        let out = r.poll(1200);
        assert_eq!(asks(&out), 1);
        assert_eq!(r.pending_frames(), 0);
        assert_eq!(asks(&r.poll(1500)), 0);
        assert_eq!(asks(&r.poll(2199)), 0);
        assert_eq!(asks(&r.poll(2200)), 1);
    }

    #[test]
    fn memory_stays_bounded() {
        let mut r = Reassembler::new();
        for id in 1u32..=50 {
            let packets = frame_packets(id, true, 2500);
            r.push(100 + u64::from(id), packets[0].clone());
            assert!(r.pending_frames() <= MAX_PENDING);
        }
        assert_eq!(r.pending_frames(), MAX_PENDING);
        // a frame that is older than everything in flight is refused
        let old = frame_packets(1, true, 2500);
        r.push(200, old[0].clone());
        assert_eq!(r.pending_frames(), MAX_PENDING);
    }

    #[test]
    fn inconsistent_packets_are_counted_and_ignored() {
        let mut r = Reassembler::new();
        let a = frame_packets(1, true, 2500);
        r.push(100, a[0].clone());
        let mut wrong_count = a[1].clone();
        wrong_count.count = 4;
        assert!(r.push(101, wrong_count).is_empty());
        let mut wrong_flag = a[1].clone();
        wrong_flag.keyframe = false;
        assert!(r.push(102, wrong_flag).is_empty());
        assert_eq!(r.stats().bad_packets, 2);
        assert!(r.push(103, a[1].clone()).is_empty());
        assert_eq!(frames(&r.push(104, a[2].clone())), vec![1]);
    }

    #[test]
    fn frame_numbers_wrap_around() {
        let mut r = Reassembler::new();
        assert_eq!(frames(&push_all(&mut r, 100, u32::MAX, true, 300)), vec![u32::MAX]);
        assert_eq!(frames(&push_all(&mut r, 120, 0, true, 300)), vec![0]);
        assert_eq!(frames(&push_all(&mut r, 140, 1, true, 300)), vec![1]);
        assert_eq!(r.stats().frames_lost, 0);
        // an old number after the wrap is late
        assert!(push_all(&mut r, 160, u32::MAX, true, 300).is_empty());
    }

    #[test]
    fn a_wild_gap_is_counted_but_capped() {
        let mut r = Reassembler::new();
        push_all(&mut r, 100, 1, true, 300);
        push_all(&mut r, 120, 1_000_000, true, 300);
        assert_eq!(r.stats().frames_lost, 1000);
    }
}
