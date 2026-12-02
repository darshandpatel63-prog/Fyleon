// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Private discovery (docs/v2/12, docs/v2/04): pure logic, no sockets and no clock.
//!
//! * [`beacon`]: the 19-byte presence announcement (version, 16-byte rotating tag, port).
//! * [`peers`]: recognise the beacons of paired devices only, and remember where they were seen.
//!
//! Why it leaks nothing useful: the tag is keyed with a secret that only the two paired devices
//! hold, it changes every 5 minutes and is different for every sender. A stranger sees 16
//! random-looking bytes, no device id, no name. The tag is only a hint that a paired device may be
//! near; every connection still needs the full handshake with identity pinning.
//!
//! The network side (mDNS, UDP broadcast, Bluetooth LE) is platform work and comes later; it only
//! has to hand received bytes and the sender's address to [`peers::Discovery::on_packet`].

pub mod beacon;
pub mod peers;
