// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The presence beacon: `version u8 | tag 16 | port u16 BE` (19 bytes).

use rld_crypto::{beacon_tag, CryptoError};
use rld_identity::DeviceId;

pub const BEACON_VERSION: u8 = 1;
pub const BEACON_LEN: usize = 19;
/// A tag is valid for one slot of this many seconds.
pub const EPOCH_SECS: u64 = 300;

pub fn epoch_of(now: u64) -> u64 {
    now / EPOCH_SECS
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BeaconError {
    BadLength,
    UnsupportedVersion,
    BadPort,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Beacon {
    pub tag: [u8; 16],
    pub port: u16,
}

impl Beacon {
    pub fn encode(&self) -> [u8; BEACON_LEN] {
        let mut out = [0u8; BEACON_LEN];
        out[0] = BEACON_VERSION;
        out[1..17].copy_from_slice(&self.tag);
        out[17..19].copy_from_slice(&self.port.to_be_bytes());
        out
    }

    pub fn decode(data: &[u8]) -> Result<Beacon, BeaconError> {
        if data.len() != BEACON_LEN {
            return Err(BeaconError::BadLength);
        }
        if data[0] != BEACON_VERSION {
            return Err(BeaconError::UnsupportedVersion);
        }
        let mut tag = [0u8; 16];
        tag.copy_from_slice(&data[1..17]);
        let port = u16::from_be_bytes([data[17], data[18]]);
        if port == 0 {
            return Err(BeaconError::BadPort);
        }
        Ok(Beacon { tag, port })
    }
}

/// The beacon this device announces for ONE paired device. Announce only for pairs that are Away
/// and want to reconnect, so the number of beacons does not reveal how many pairs exist.
pub fn make_beacon(
    key: &[u8; 32],
    own_id: &DeviceId,
    port: u16,
    now: u64,
) -> Result<Beacon, CryptoError> {
    let tag = beacon_tag(key, epoch_of(now), own_id)?;
    Ok(Beacon { tag, port })
}

#[cfg(test)]
mod tests {
    use super::*;
    use rld_crypto::discovery_key;

    // Same constant as tools/reference-model/test_discovery_model.py
    const BEACON_HEX: &str = "015665a4695cd04e94db404d96511ae44bb9f0";

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    #[test]
    fn known_answer_from_the_python_model() {
        let mut secret = [0u8; 32];
        for (i, b) in secret.iter_mut().enumerate() {
            *b = i as u8;
        }
        let mut sender = [0u8; 16];
        for (i, b) in sender.iter_mut().enumerate() {
            *b = 100 + i as u8;
        }
        let key = discovery_key(&secret).unwrap();
        let tag = beacon_tag(&key, 5, &sender).unwrap();
        assert_eq!(hex(&Beacon { tag, port: 47600 }.encode()), BEACON_HEX);
        // make_beacon uses the slot of "now": 5 * 300 + 17 is slot 5
        let made = make_beacon(&key, &sender, 47600, 5 * EPOCH_SECS + 17).unwrap();
        assert_eq!(made.tag, tag);
    }

    #[test]
    fn round_trip_and_errors() {
        let beacon = Beacon { tag: [9u8; 16], port: 1234 };
        assert_eq!(Beacon::decode(&beacon.encode()), Ok(beacon));
        assert_eq!(Beacon::decode(&[1u8; 18]), Err(BeaconError::BadLength));
        assert_eq!(Beacon::decode(&[1u8; 20]), Err(BeaconError::BadLength));
        let mut other_version = beacon.encode();
        other_version[0] = 2;
        assert_eq!(Beacon::decode(&other_version), Err(BeaconError::UnsupportedVersion));
        let no_port = Beacon { tag: [9u8; 16], port: 0 };
        assert_eq!(Beacon::decode(&no_port.encode()), Err(BeaconError::BadPort));
    }

    #[test]
    fn slots_change_every_five_minutes() {
        assert_eq!(epoch_of(0), 0);
        assert_eq!(epoch_of(299), 0);
        assert_eq!(epoch_of(300), 1);
    }
}
