// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Session layer: pure logic, no network and no clock of its own (callers pass `now`).
//!
//! * [`reconnect`]: when to try again after a pair went "Away" (docs/v3/02, G1 and G2).
//! * [`table`]: the host-visible list of live sessions, the resume rules and the connection log
//!   (docs/v2/04 "Network change handling", docs/v3/02 rule 5: a reconnect never widens permissions).
//!
//! Replay protection lives in `rld_protocol::ReplayWindow` (used by `rld_crypto::SecureChannel`);
//! the pair state machine lives in `rld_identity::pairing`. This crate uses both and adds nothing
//! to the cryptography.

pub mod reconnect;
pub mod table;
