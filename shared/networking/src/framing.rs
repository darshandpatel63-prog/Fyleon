// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Frames on a byte stream: `length u16 BE | payload` (payload 1 to 65535 bytes, the largest size of
//! one Noise message). A zero length is a protocol error. The reader keeps less than one frame
//! of data after each call, so a peer cannot make it grow.

pub const MAX_FRAME_PAYLOAD: usize = 65535;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FrameError {
    Empty,
    TooLarge,
    Broken,
}

pub fn encode_frame(payload: &[u8]) -> Result<Vec<u8>, FrameError> {
    if payload.is_empty() {
        return Err(FrameError::Empty);
    }
    if payload.len() > MAX_FRAME_PAYLOAD {
        return Err(FrameError::TooLarge);
    }
    let mut out: Vec<u8> = Vec::with_capacity(2 + payload.len());
    out.extend_from_slice(&(payload.len() as u16).to_be_bytes());
    out.extend_from_slice(payload);
    Ok(out)
}

#[derive(Debug, Default)]
pub struct FrameReader {
    buf: Vec<u8>,
    broken: bool,
}

impl FrameReader {
    pub fn new() -> Self {
        FrameReader::default()
    }

    /// Bytes waiting for the rest of their frame.
    pub fn buffered(&self) -> usize {
        self.buf.len()
    }

    /// Adds received bytes and returns every frame that is now complete.
    pub fn push(&mut self, data: &[u8]) -> Result<Vec<Vec<u8>>, FrameError> {
        if self.broken {
            return Err(FrameError::Broken);
        }
        self.buf.extend_from_slice(data);
        let mut frames: Vec<Vec<u8>> = Vec::new();
        let mut pos: usize = 0;
        loop {
            if self.buf.len() - pos < 2 {
                break;
            }
            let len = usize::from(u16::from_be_bytes([self.buf[pos], self.buf[pos + 1]]));
            if len == 0 {
                self.broken = true;
                self.buf.clear();
                return Err(FrameError::Empty);
            }
            if self.buf.len() - pos - 2 < len {
                break;
            }
            frames.push(self.buf[pos + 2..pos + 2 + len].to_vec());
            pos += 2 + len;
        }
        self.buf = self.buf.split_off(pos);
        Ok(frames)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn known_answer_from_the_python_model() {
        assert_eq!(encode_frame(&[1, 2, 3]).unwrap(), vec![0, 3, 1, 2, 3]);
        let mut big = vec![9u8; 300];
        big[0] = 1;
        let framed = encode_frame(&big).unwrap();
        assert_eq!(&framed[..3], &[0x01, 0x2c, 1]);
        assert_eq!(framed.len(), 302);
    }

    #[test]
    fn limits() {
        assert_eq!(encode_frame(&[]), Err(FrameError::Empty));
        assert_eq!(encode_frame(&vec![0u8; MAX_FRAME_PAYLOAD + 1]), Err(FrameError::TooLarge));
        assert!(encode_frame(&vec![0u8; MAX_FRAME_PAYLOAD]).is_ok());
    }

    #[test]
    fn frames_are_rebuilt_from_pieces_of_any_size() {
        let mut stream: Vec<u8> = Vec::new();
        let payloads: Vec<Vec<u8>> = vec![vec![1u8; 5], vec![2u8; 1], vec![3u8; 1000]];
        for p in &payloads {
            stream.extend_from_slice(&encode_frame(p).unwrap());
        }
        for size in [1usize, 2, 3, 7, 999, 100_000] {
            let mut reader = FrameReader::new();
            let mut got: Vec<Vec<u8>> = Vec::new();
            for piece in stream.chunks(size) {
                got.extend(reader.push(piece).unwrap());
            }
            assert_eq!(got, payloads, "chunk size {}", size);
            assert_eq!(reader.buffered(), 0);
        }
    }

    #[test]
    fn partial_frame_stays_buffered_and_never_grows_beyond_one_frame() {
        let mut reader = FrameReader::new();
        let framed = encode_frame(&vec![7u8; 500]).unwrap();
        assert!(reader.push(&framed[..100]).unwrap().is_empty());
        assert_eq!(reader.buffered(), 100);
        let rest = reader.push(&framed[100..]).unwrap();
        assert_eq!(rest.len(), 1);
        assert_eq!(reader.buffered(), 0);
    }

    #[test]
    fn a_zero_length_frame_kills_the_reader() {
        let mut reader = FrameReader::new();
        assert_eq!(reader.push(&[0, 0, 1, 2]), Err(FrameError::Empty));
        assert_eq!(reader.push(&[0, 1, 5]), Err(FrameError::Broken));
        assert_eq!(reader.buffered(), 0);
    }
}
