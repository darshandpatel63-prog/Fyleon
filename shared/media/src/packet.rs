// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Video packets. One datagram = one packet:
//!
//! `kind u8 (1) | frame_id u32 BE | index u16 BE | count u16 BE | flags u8 | timestamp_ms u32 BE | payload`
//!
//! `flags` bit 0 = key frame, all other bits must be 0. The payload is 1 to 1100 bytes (it must fit
//! in a QUIC datagram together with the secure channel's overhead). A frame has 1 to 4096 packets
//! and at most 4 MiB. Everything is checked when reading.

pub const KIND_VIDEO: u8 = 1;
pub const HEADER_LEN: usize = 14;
pub const MAX_PAYLOAD: usize = 1100;
pub const MAX_PACKETS_PER_FRAME: usize = 4096;
pub const MAX_FRAME_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MediaError {
    Empty,
    TooLarge,
    BadPayloadSize,
    BadKind,
    BadHeader,
    Truncated,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VideoPacket {
    pub frame_id: u32,
    pub index: u16,
    pub count: u16,
    pub keyframe: bool,
    pub timestamp_ms: u32,
    pub payload: Vec<u8>,
}

impl VideoPacket {
    fn check(&self) -> Result<(), MediaError> {
        if self.count == 0 || usize::from(self.count) > MAX_PACKETS_PER_FRAME || self.index >= self.count {
            return Err(MediaError::BadHeader);
        }
        if self.payload.is_empty() || self.payload.len() > MAX_PAYLOAD {
            return Err(MediaError::BadPayloadSize);
        }
        Ok(())
    }

    pub fn encode(&self) -> Result<Vec<u8>, MediaError> {
        self.check()?;
        let mut out: Vec<u8> = Vec::with_capacity(HEADER_LEN + self.payload.len());
        out.push(KIND_VIDEO);
        out.extend_from_slice(&self.frame_id.to_be_bytes());
        out.extend_from_slice(&self.index.to_be_bytes());
        out.extend_from_slice(&self.count.to_be_bytes());
        out.push(u8::from(self.keyframe));
        out.extend_from_slice(&self.timestamp_ms.to_be_bytes());
        out.extend_from_slice(&self.payload);
        Ok(out)
    }

    pub fn decode(data: &[u8]) -> Result<VideoPacket, MediaError> {
        if data.len() <= HEADER_LEN {
            return Err(MediaError::Truncated);
        }
        if data[0] != KIND_VIDEO {
            return Err(MediaError::BadKind);
        }
        let frame_id = u32::from_be_bytes([data[1], data[2], data[3], data[4]]);
        let index = u16::from_be_bytes([data[5], data[6]]);
        let count = u16::from_be_bytes([data[7], data[8]]);
        let flags = data[9];
        if flags & !1u8 != 0 {
            return Err(MediaError::BadHeader);
        }
        let timestamp_ms = u32::from_be_bytes([data[10], data[11], data[12], data[13]]);
        let packet = VideoPacket {
            frame_id,
            index,
            count,
            keyframe: flags & 1 == 1,
            timestamp_ms,
            payload: data[HEADER_LEN..].to_vec(),
        };
        packet.check()?;
        Ok(packet)
    }
}

/// Cuts one encoded frame into packets of at most `max_payload` bytes.
pub fn packetize(
    frame_id: u32,
    timestamp_ms: u32,
    keyframe: bool,
    data: &[u8],
    max_payload: usize,
) -> Result<Vec<VideoPacket>, MediaError> {
    if data.is_empty() {
        return Err(MediaError::Empty);
    }
    if data.len() > MAX_FRAME_BYTES {
        return Err(MediaError::TooLarge);
    }
    if max_payload == 0 || max_payload > MAX_PAYLOAD {
        return Err(MediaError::BadPayloadSize);
    }
    let count = (data.len() + max_payload - 1) / max_payload;
    if count > MAX_PACKETS_PER_FRAME {
        return Err(MediaError::TooLarge);
    }
    let mut out: Vec<VideoPacket> = Vec::with_capacity(count);
    for (i, chunk) in data.chunks(max_payload).enumerate() {
        out.push(VideoPacket {
            frame_id,
            index: i as u16,
            count: count as u16,
            keyframe,
            timestamp_ms,
            payload: chunk.to_vec(),
        });
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    // Same constant as tools/reference-model/test_media_model.py
    const KAT: &str = "01000000070001000301000003e8616263";

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    fn sample() -> VideoPacket {
        VideoPacket { frame_id: 7, index: 1, count: 3, keyframe: true, timestamp_ms: 1000, payload: b"abc".to_vec() }
    }

    #[test]
    fn known_answer_from_the_python_model_and_round_trip() {
        let bytes = sample().encode().unwrap();
        assert_eq!(hex(&bytes), KAT);
        assert_eq!(VideoPacket::decode(&bytes).unwrap(), sample());
    }

    #[test]
    fn packetize_cuts_and_numbers() {
        let data: Vec<u8> = (0..2500u32).map(|i| (i % 251) as u8).collect();
        let packets = packetize(9, 5, false, &data, 1100).unwrap();
        assert_eq!(packets.len(), 3);
        assert_eq!(packets[0].payload.len(), 1100);
        assert_eq!(packets[1].payload.len(), 1100);
        assert_eq!(packets[2].payload.len(), 300);
        assert!(packets.iter().enumerate().all(|(i, p)| usize::from(p.index) == i && p.count == 3 && p.frame_id == 9));
        let joined: Vec<u8> = packets.iter().flat_map(|p| p.payload.clone()).collect();
        assert_eq!(joined, data);
        assert_eq!(packetize(1, 1, true, &[1u8; 1100], 1100).unwrap().len(), 1);
        assert_eq!(packetize(1, 1, true, &[1u8; 1101], 1100).unwrap().len(), 2);
    }

    #[test]
    fn packetize_refuses_bad_input() {
        assert_eq!(packetize(1, 1, true, &[], 1100), Err(MediaError::Empty));
        assert_eq!(packetize(1, 1, true, &[1u8; 10], 0), Err(MediaError::BadPayloadSize));
        assert_eq!(packetize(1, 1, true, &[1u8; 10], 1101), Err(MediaError::BadPayloadSize));
        let huge = vec![0u8; MAX_FRAME_BYTES + 1];
        assert_eq!(packetize(1, 1, true, &huge, 1100), Err(MediaError::TooLarge));
        // 5000 bytes in packets of 1 byte would need more than 4096 packets
        let big = vec![0u8; 5000];
        assert_eq!(packetize(1, 1, true, &big, 1), Err(MediaError::TooLarge));
    }

    #[test]
    fn decode_refuses_damaged_packets() {
        let good = sample().encode().unwrap();
        assert_eq!(VideoPacket::decode(&good[..HEADER_LEN]), Err(MediaError::Truncated));
        assert_eq!(VideoPacket::decode(&[]), Err(MediaError::Truncated));
        let mut kind = good.clone();
        kind[0] = 2;
        assert_eq!(VideoPacket::decode(&kind), Err(MediaError::BadKind));
        let mut flags = good.clone();
        flags[9] = 2;
        assert_eq!(VideoPacket::decode(&flags), Err(MediaError::BadHeader));
        let mut index = good.clone();
        index[5] = 0;
        index[6] = 3;
        assert_eq!(VideoPacket::decode(&index), Err(MediaError::BadHeader));
        let mut zero_count = good.clone();
        zero_count[7] = 0;
        zero_count[8] = 0;
        assert_eq!(VideoPacket::decode(&zero_count), Err(MediaError::BadHeader));
        let mut big_count = good.clone();
        big_count[7] = 0x20;
        assert_eq!(VideoPacket::decode(&big_count), Err(MediaError::BadHeader));
        let mut long = good.clone();
        long.extend(std::iter::repeat(0u8).take(MAX_PAYLOAD));
        assert_eq!(VideoPacket::decode(&long), Err(MediaError::BadPayloadSize));
    }

    #[test]
    fn nothing_panics_on_arbitrary_bytes() {
        for first in 0u8..=255 {
            for len in 0usize..24 {
                let mut data = vec![first];
                data.extend(std::iter::repeat(0x5au8).take(len));
                let _ = VideoPacket::decode(&data);
            }
        }
    }
}
