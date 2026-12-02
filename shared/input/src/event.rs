// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Input events and their wire format.
//!
//! `packet = count u8 (1 to 64) | event*`; every event starts with a type byte:
//! 1 key (code u16 BE, down u8), 2 pointer move (dx i16 BE, dy i16 BE), 3 absolute pointer (x u16,
//! y u16, in 0 to 65535 of the screen), 4 button (button u8, down u8), 5 wheel (dx i16, dy i16),
//! 6 text (len u8, UTF-8 bytes). Key codes are USB keyboard usages 4 to 231. Buttons: 1 left,
//! 2 right, 3 middle, 4 back, 5 forward. Everything is checked on both sides of the wire.

pub const MAX_EVENTS_PER_PACKET: usize = 64;
pub const MAX_TEXT_BYTES: usize = 64;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InputError {
    BadKey,
    BadButton,
    BadText,
    BadValue,
    BadFlag,
    Empty,
    TooMany,
    Truncated,
    UnknownType,
    TrailingBytes,
    TooManyPressed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InputEvent {
    Key { code: u16, down: bool },
    PointerMove { dx: i16, dy: i16 },
    PointerAbs { x: u16, y: u16 },
    Button { button: u8, down: bool },
    Wheel { dx: i16, dy: i16 },
    Text { text: String },
}

impl InputEvent {
    pub fn validate(&self) -> Result<(), InputError> {
        match self {
            InputEvent::Key { code, .. } => {
                if (4u16..=231u16).contains(code) {
                    Ok(())
                } else {
                    Err(InputError::BadKey)
                }
            }
            InputEvent::PointerMove { dx, dy } | InputEvent::Wheel { dx, dy } => {
                if *dx == i16::MIN || *dy == i16::MIN {
                    Err(InputError::BadValue)
                } else {
                    Ok(())
                }
            }
            InputEvent::PointerAbs { .. } => Ok(()),
            InputEvent::Button { button, .. } => {
                if (1u8..=5u8).contains(button) {
                    Ok(())
                } else {
                    Err(InputError::BadButton)
                }
            }
            InputEvent::Text { text } => {
                if text.is_empty() || text.len() > MAX_TEXT_BYTES || text.chars().any(|c| c.is_control()) {
                    Err(InputError::BadText)
                } else {
                    Ok(())
                }
            }
        }
    }
}

pub fn encode_packet(events: &[InputEvent]) -> Result<Vec<u8>, InputError> {
    if events.is_empty() {
        return Err(InputError::Empty);
    }
    if events.len() > MAX_EVENTS_PER_PACKET {
        return Err(InputError::TooMany);
    }
    let mut out: Vec<u8> = vec![events.len() as u8];
    for event in events {
        event.validate()?;
        match event {
            InputEvent::Key { code, down } => {
                out.push(1);
                out.extend_from_slice(&code.to_be_bytes());
                out.push(u8::from(*down));
            }
            InputEvent::PointerMove { dx, dy } => {
                out.push(2);
                out.extend_from_slice(&dx.to_be_bytes());
                out.extend_from_slice(&dy.to_be_bytes());
            }
            InputEvent::PointerAbs { x, y } => {
                out.push(3);
                out.extend_from_slice(&x.to_be_bytes());
                out.extend_from_slice(&y.to_be_bytes());
            }
            InputEvent::Button { button, down } => {
                out.push(4);
                out.push(*button);
                out.push(u8::from(*down));
            }
            InputEvent::Wheel { dx, dy } => {
                out.push(5);
                out.extend_from_slice(&dx.to_be_bytes());
                out.extend_from_slice(&dy.to_be_bytes());
            }
            InputEvent::Text { text } => {
                out.push(6);
                out.push(text.len() as u8);
                out.extend_from_slice(text.as_bytes());
            }
        }
    }
    Ok(out)
}

struct Reader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], InputError> {
        let data: &'a [u8] = self.data;
        let end = self.pos.checked_add(n).ok_or(InputError::Truncated)?;
        if end > data.len() {
            return Err(InputError::Truncated);
        }
        let slice = &data[self.pos..end];
        self.pos = end;
        Ok(slice)
    }

    fn u8(&mut self) -> Result<u8, InputError> {
        Ok(self.take(1)?[0])
    }

    fn u16(&mut self) -> Result<u16, InputError> {
        let b = self.take(2)?;
        Ok(u16::from_be_bytes([b[0], b[1]]))
    }

    fn i16(&mut self) -> Result<i16, InputError> {
        let b = self.take(2)?;
        Ok(i16::from_be_bytes([b[0], b[1]]))
    }

    fn flag(&mut self) -> Result<bool, InputError> {
        match self.u8()? {
            0 => Ok(false),
            1 => Ok(true),
            _ => Err(InputError::BadFlag),
        }
    }
}

/// Reads a packet strictly: every length is checked, every event is validated, nothing may follow.
pub fn decode_packet(data: &[u8]) -> Result<Vec<InputEvent>, InputError> {
    let mut r = Reader { data, pos: 0 };
    let count = usize::from(r.u8()?);
    if count == 0 {
        return Err(InputError::Empty);
    }
    if count > MAX_EVENTS_PER_PACKET {
        return Err(InputError::TooMany);
    }
    let mut events: Vec<InputEvent> = Vec::with_capacity(count);
    for _ in 0..count {
        let event = match r.u8()? {
            1 => {
                let code = r.u16()?;
                let down = r.flag()?;
                InputEvent::Key { code, down }
            }
            2 => {
                let dx = r.i16()?;
                let dy = r.i16()?;
                InputEvent::PointerMove { dx, dy }
            }
            3 => {
                let x = r.u16()?;
                let y = r.u16()?;
                InputEvent::PointerAbs { x, y }
            }
            4 => {
                let button = r.u8()?;
                let down = r.flag()?;
                InputEvent::Button { button, down }
            }
            5 => {
                let dx = r.i16()?;
                let dy = r.i16()?;
                InputEvent::Wheel { dx, dy }
            }
            6 => {
                let len = usize::from(r.u8()?);
                if len == 0 || len > MAX_TEXT_BYTES {
                    return Err(InputError::BadText);
                }
                let raw = r.take(len)?;
                let text = String::from_utf8(raw.to_vec()).map_err(|_| InputError::BadText)?;
                InputEvent::Text { text }
            }
            _ => return Err(InputError::UnknownType),
        };
        event.validate()?;
        events.push(event);
    }
    if r.pos != data.len() {
        return Err(InputError::TrailingBytes);
    }
    Ok(events)
}

#[cfg(test)]
mod tests {
    use super::*;

    // Same constant as tools/reference-model/test_input_model.py
    const KAT: &str = "060100040102fffd00050401000602686903ffff0001050000ff88";

    fn sample() -> Vec<InputEvent> {
        vec![
            InputEvent::Key { code: 4, down: true },
            InputEvent::PointerMove { dx: -3, dy: 5 },
            InputEvent::Button { button: 1, down: false },
            InputEvent::Text { text: "hi".to_string() },
            InputEvent::PointerAbs { x: 65535, y: 1 },
            InputEvent::Wheel { dx: 0, dy: -120 },
        ]
    }

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    #[test]
    fn known_answer_from_the_python_model_and_round_trip() {
        let bytes = encode_packet(&sample()).unwrap();
        assert_eq!(hex(&bytes), KAT);
        assert_eq!(decode_packet(&bytes).unwrap(), sample());
    }

    #[test]
    fn encode_refuses_bad_values() {
        assert_eq!(encode_packet(&[]), Err(InputError::Empty));
        let many = vec![InputEvent::Key { code: 4, down: true }; 65];
        assert_eq!(encode_packet(&many), Err(InputError::TooMany));
        let one = |e: InputEvent| encode_packet(&[e]);
        assert_eq!(one(InputEvent::Key { code: 3, down: true }), Err(InputError::BadKey));
        assert_eq!(one(InputEvent::Key { code: 232, down: true }), Err(InputError::BadKey));
        assert_eq!(one(InputEvent::Button { button: 6, down: true }), Err(InputError::BadButton));
        assert_eq!(one(InputEvent::Button { button: 0, down: true }), Err(InputError::BadButton));
        assert_eq!(one(InputEvent::PointerMove { dx: i16::MIN, dy: 0 }), Err(InputError::BadValue));
        assert_eq!(one(InputEvent::Wheel { dx: 0, dy: i16::MIN }), Err(InputError::BadValue));
        assert_eq!(one(InputEvent::Text { text: String::new() }), Err(InputError::BadText));
        assert_eq!(one(InputEvent::Text { text: "a\nb".to_string() }), Err(InputError::BadText));
        assert_eq!(one(InputEvent::Text { text: "x".repeat(65) }), Err(InputError::BadText));
        assert!(one(InputEvent::Text { text: "x".repeat(64) }).is_ok());
    }

    #[test]
    fn decode_refuses_damaged_packets() {
        assert_eq!(decode_packet(&[]), Err(InputError::Truncated));
        assert_eq!(decode_packet(&[0]), Err(InputError::Empty));
        assert_eq!(decode_packet(&[65]), Err(InputError::TooMany));
        assert_eq!(decode_packet(&[1, 9]), Err(InputError::UnknownType));
        assert_eq!(decode_packet(&[1, 1, 0, 4, 2]), Err(InputError::BadFlag));
        assert_eq!(decode_packet(&[1, 1, 0, 3, 1]), Err(InputError::BadKey));
        assert_eq!(decode_packet(&[1, 1, 0, 4]), Err(InputError::Truncated));
        assert_eq!(decode_packet(&[1, 4, 6, 1]), Err(InputError::BadButton));
        assert_eq!(decode_packet(&[1, 2, 0x80, 0, 0, 0]), Err(InputError::BadValue));
        assert_eq!(decode_packet(&[1, 6, 0]), Err(InputError::BadText));
        assert_eq!(decode_packet(&[1, 6, 1, 0x0a]), Err(InputError::BadText));
        assert_eq!(decode_packet(&[1, 6, 2, 0xff, 0xfe]), Err(InputError::BadText));
        assert_eq!(decode_packet(&[1, 6, 65]), Err(InputError::BadText));
        let mut with_tail = encode_packet(&sample()).unwrap();
        with_tail.push(0);
        assert_eq!(decode_packet(&with_tail), Err(InputError::TrailingBytes));
    }

    #[test]
    fn nothing_panics_on_arbitrary_bytes() {
        for first in 0u8..=255 {
            for second in [0u8, 1, 2, 3, 4, 5, 6, 7, 0x80, 0xff] {
                for len in 0usize..12 {
                    let mut data = vec![first, second];
                    data.extend(std::iter::repeat(0xa5u8).take(len));
                    let _ = decode_packet(&data);
                }
            }
        }
    }
}
