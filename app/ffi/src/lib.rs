// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![deny(unsafe_code)]
//! The C interface of the app (docs/v3/35). The Flutter app loads this library with `dart:ffi`.
//!
//! * [`platform`]: the storage and randomness that the Rust core needs (a folder of small files).
//! * [`core`]: pairing (the QR ceremony, with the invite as text), the first live link and ping,
//!   all on one worker thread. Commands go in as text lines, events come out as text lines.
//! * [`ffi`]: the five `extern "C"` functions. This is the ONLY module with unsafe code. Every pointer
//!   and length is checked, nothing panics across the boundary, and no secret ever crosses it: the
//!   app sees six-digit codes, safety numbers, names, states, and the invite text (which the user
//!   shows to the other device on purpose).
//!
//! Everything else in this crate is safe Rust and is tested without the C functions.

pub mod core;
#[allow(unsafe_code)]
pub mod ffi;
pub mod platform;
