// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Clipboard sync between two paired devices, as pure logic (docs/v3/32, docs/v2/09).
//! No operating-system clipboard, no network, no clock (time is passed in) and no unsafe code.
//!
//! * [`message`]: the two messages (`Push` an item, `Reply` to it) and their strict wire format.
//! * [`session`]: one `ClipSession` per paired device. It decides what is pushed (using the rules of
//!   `rld_clipboard`, which are not copied), stores what arrives, answers every push, limits how fast
//!   a peer may push, and forgets pending replies when the connection drops.
//!
//! A sensitive item has no wire form: it is never sent, not even on purpose.

pub mod message;
pub mod session;
