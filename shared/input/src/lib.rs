// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! The pure logic behind "the computer's mouse and keyboard also work on the phone, and can play
//! phone games" (G56, G57, docs/v3/27). No I/O, no clock of its own, no unsafe code.
//!
//! * [`event`]: input events, strict validation and the wire format (a packet holds 1 to 64 events).
//! * [`guard`]: a rate limit against flooding and a tracker that releases every pressed key and
//!   button when the session stops, so nothing stays stuck on the phone.
//! * [`keymap`]: a per-game profile that turns keys and mouse movement into touch actions (tap,
//!   virtual joystick from the movement keys, mouse look), with strict validation.
//!
//! What this crate does not do: capturing the computer's keyboard, injecting touches on the phone
//! (a platform control path, decision D-38), or deciding who may send input (the permissions crate
//! and the `Input` grant do that).

pub mod event;
pub mod guard;
pub mod keymap;
