// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! One file transfer between two paired devices, as pure logic (docs/v3/31, docs/v2/09).
//! No file system, no network, no clock, no hashing and no unsafe code: the platform reads and
//! writes the files, computes the SHA-256 of a whole file and moves the bytes of the messages.
//!
//! * [`message`]: the eight messages of a transfer and their strict wire format.
//! * [`receiver`]: the receiving side. It is the security boundary: it checks every name, size and
//!   limit of an offer before anything is allocated, asks the user, writes only the chunks it asked
//!   for, and calls a file complete only when every chunk is there and the hash matches.
//! * [`sender`]: the sending side, driven by the platform at its own pace (`next_work`), so a slow
//!   disk or network never makes the program read ahead without limit.
//!
//! The rules about names, paths, sizes and chunk maps come from `rld_transfer` and are not copied.

pub mod message;
pub mod receiver;
pub mod sender;
