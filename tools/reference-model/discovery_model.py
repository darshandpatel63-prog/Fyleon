# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of private discovery (shared/crypto discovery_key and beacon_tag, shared/discovery).

HKDF-SHA256 is written here with Python's hmac module (RFC 5869), so it is an independent
check of the Rust `hkdf` calls. No secrets are real; the test values are fixed on purpose.
"""
import hashlib
import hmac

EPOCH_SECS = 300
BEACON_VERSION = 1
BEACON_LEN = 19
SIGHTING_TTL_DEFAULT = 120


def hkdf(salt, ikm, info, n):
    prk = hmac.new(salt, ikm, hashlib.sha256).digest()
    out, block, counter = b"", b"", 1
    while len(out) < n:
        block = hmac.new(prk, block + info + bytes([counter]), hashlib.sha256).digest()
        out += block
        counter += 1
    return out[:n]


def discovery_key(pair_secret):
    return hkdf(b"RLD-DISC-v1", pair_secret, b"RLD-discovery-key", 32)


def beacon_tag(key, epoch, sender):
    return hkdf(b"RLD-BEACON-v1", key, epoch.to_bytes(8, "big") + sender, 16)


def epoch_of(now):
    return now // EPOCH_SECS


def encode_beacon(tag, port):
    return bytes([BEACON_VERSION]) + tag + port.to_bytes(2, "big")


def decode_beacon(data):
    if len(data) != BEACON_LEN:
        raise ValueError("BadLength")
    if data[0] != BEACON_VERSION:
        raise ValueError("UnsupportedVersion")
    port = int.from_bytes(data[17:19], "big")
    if port == 0:
        raise ValueError("BadPort")
    return data[1:17], port


class Matcher:
    """Recognises beacons of known peers for the slots before, now and after."""

    def __init__(self, own_id):
        self.own_id = own_id
        self.peers = {}  # pair_id -> (peer_id, key)

    def add_peer(self, pair_id, peer_id, key):
        self.peers[pair_id] = (peer_id, key)

    def remove_peer(self, pair_id):
        self.peers.pop(pair_id, None)

    def recognize(self, tag, now):
        e = epoch_of(now)
        for pair_id, (peer_id, key) in self.peers.items():
            for slot in range(max(e - 1, 0), e + 2):
                if hmac.compare_digest(beacon_tag(key, slot, peer_id), tag):
                    return pair_id
        return None


class SightingBook:
    def __init__(self):
        self.items = {}  # pair_id -> (last_seen, endpoint)

    def observe(self, pair_id, endpoint, now):
        self.items[pair_id] = (now, endpoint)

    def recent(self, pair_id, now, ttl=SIGHTING_TTL_DEFAULT):
        item = self.items.get(pair_id)
        if item and now - item[0] <= ttl:
            return item
        return None

    def forget(self, pair_id):
        self.items.pop(pair_id, None)

    def purge(self, now, ttl=SIGHTING_TTL_DEFAULT):
        for pair_id in [p for p, (t, _) in self.items.items() if now - t > ttl]:
            del self.items[pair_id]
