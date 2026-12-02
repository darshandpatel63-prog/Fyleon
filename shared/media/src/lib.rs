// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! The pure logic of screen sharing (docs/v2/13): no I/O, no clock of its own, no libraries, no
//! unsafe code. Capturing, encoding, decoding and drawing are platform work.
//!
//! * [`packet`]: cut an encoded frame into small packets and read them back, strictly.
//! * [`reassemble`]: put frames together again under the **drop-late** rule (old frames are never
//!   queued), ask for a key frame when a loss makes later frames undecodable, and keep memory
//!   bounded whatever the peer sends.
//! * [`rate`]: an adaptive plan (bitrate, frames per second, resolution) that goes down fast when
//!   the network is bad and up slowly when it is good ("drop resolution or frame rate first, never
//!   freeze").
//!
//! All numbers are design values, not measurements; they are to be tuned on the real devices.

pub mod packet;
pub mod rate;
pub mod reassemble;
