# shared/discovery

Reserved. Private discovery on LAN, Bluetooth, Wi-Fi Direct. See docs/v2/04. Status: Planned. No code in documentation-only mode.


## Status (2026-10-30)

`rld-discovery` is now a real crate (pure logic, no sockets, no clock): `beacon.rs` (19-byte presence beacon: version, 16-byte rotating tag, port; 5-minute slots) and `peers.rs` (`Matcher` recognises only paired devices, slots before, now and after; `SightingBook` keeps at most one entry per pair; `Discovery::on_packet` ties them together and stores nothing for strangers or our own echo). The tag is made in `rld-crypto` (`discovery_key`, `beacon_tag`, HKDF-SHA256) from a pair secret that only the two paired devices hold. Python model: `tools/reference-model/discovery_model.py`. Status: **Built-untested** until the next `ci-check`. mDNS, UDP broadcast and Bluetooth LE sending and listening are platform work and are **Planned**.
