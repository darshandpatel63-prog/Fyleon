# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import discovery_model as d

A = bytes(range(1, 17))
B = bytes(range(100, 116))
SECRET = bytes(range(32))
KEY_HEX = "2f77c8177f1f631fa54bb7ce58c5bbb0c1c9d029673b6e3269555cacd34238ba"
TAG_HEX = "5665a4695cd04e94db404d96511ae44b"
BEACON_HEX = "015665a4695cd04e94db404d96511ae44bb9f0"


class TagTests(unittest.TestCase):
    def test_known_answers(self):
        key = d.discovery_key(SECRET)
        self.assertEqual(key.hex(), KEY_HEX)
        tag = d.beacon_tag(key, 5, B)
        self.assertEqual(tag.hex(), TAG_HEX)
        self.assertEqual(d.encode_beacon(tag, 47600).hex(), BEACON_HEX)

    def test_tag_changes_with_slot_sender_and_key(self):
        key = d.discovery_key(SECRET)
        base = d.beacon_tag(key, 5, B)
        self.assertEqual(base, d.beacon_tag(key, 5, B))
        self.assertNotEqual(base, d.beacon_tag(key, 6, B))
        self.assertNotEqual(base, d.beacon_tag(key, 5, A))
        other = d.discovery_key(SECRET[:-1] + bytes([SECRET[-1] ^ 1]))
        self.assertNotEqual(base, d.beacon_tag(other, 5, B))

    def test_beacon_round_trip_and_errors(self):
        tag = bytes(range(16))
        self.assertEqual(d.decode_beacon(d.encode_beacon(tag, 1234)), (tag, 1234))
        with self.assertRaises(ValueError):
            d.decode_beacon(b"\x01" * 5)
        with self.assertRaises(ValueError):
            d.decode_beacon(bytes([2]) + tag + b"\x00\x01")
        with self.assertRaises(ValueError):
            d.decode_beacon(d.encode_beacon(tag, 0))


class MatcherTests(unittest.TestCase):
    def setUp(self):
        self.key = d.discovery_key(SECRET)
        self.m = d.Matcher(A)
        self.m.add_peer(7, B, self.key)

    def test_peer_is_recognised_in_the_slots_before_now_and_after(self):
        tag = d.beacon_tag(self.key, 10, B)
        for now in (9 * 300, 10 * 300, 11 * 300 + 299):
            self.assertEqual(self.m.recognize(tag, now), 7)
        self.assertIsNone(self.m.recognize(tag, 8 * 300 + 299))
        self.assertIsNone(self.m.recognize(tag, 12 * 300))

    def test_own_echo_strangers_and_removed_peers_are_not_recognised(self):
        own = d.beacon_tag(self.key, 10, A)
        self.assertIsNone(self.m.recognize(own, 10 * 300))
        self.assertIsNone(self.m.recognize(bytes(16), 10 * 300))
        stranger = d.beacon_tag(d.discovery_key(bytes(32)), 10, B)
        self.assertIsNone(self.m.recognize(stranger, 10 * 300))
        tag = d.beacon_tag(self.key, 10, B)
        self.m.remove_peer(7)
        self.assertIsNone(self.m.recognize(tag, 10 * 300))


class SightingTests(unittest.TestCase):
    def test_recent_forget_and_purge(self):
        book = d.SightingBook()
        book.observe(7, "192.168.1.20:47600", 1000)
        self.assertEqual(book.recent(7, 1120), (1000, "192.168.1.20:47600"))
        self.assertIsNone(book.recent(7, 1121))
        book.observe(8, "192.168.1.21:47600", 1100)
        book.purge(1200)
        self.assertIsNone(book.recent(7, 1200))
        self.assertIsNotNone(book.recent(8, 1200))
        book.forget(8)
        self.assertIsNone(book.recent(8, 1200))


if __name__ == "__main__":
    unittest.main()
