# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import input_model as m

# Known answer. The same string is a constant in shared/input/src/event.rs.
KAT = "060100040102fffd00050401000602686903ffff0001050000ff88"
EVENTS = [("key", 4, True), ("move", -3, 5), ("button", 1, False), ("text", "hi"),
          ("abs", 65535, 1), ("wheel", 0, -120)]


def kind(fn, *a):
    try:
        fn(*a)
    except m.InputError as e:
        return e.kind
    return None


class PacketTests(unittest.TestCase):
    def test_known_answer(self):
        self.assertEqual(m.encode_packet(EVENTS).hex(), KAT)

    def test_refused_values(self):
        self.assertEqual(kind(m.encode_packet, []), "Empty")
        self.assertEqual(kind(m.encode_packet, [("key", 4, True)] * 65), "TooMany")
        self.assertEqual(kind(m.encode_packet, [("key", 3, True)]), "BadKey")
        self.assertEqual(kind(m.encode_packet, [("key", 232, True)]), "BadKey")
        self.assertEqual(kind(m.encode_packet, [("button", 6, True)]), "BadButton")
        self.assertEqual(kind(m.encode_packet, [("move", -32768, 0)]), "BadValue")
        self.assertEqual(kind(m.encode_packet, [("text", "")]), "BadText")
        self.assertEqual(kind(m.encode_packet, [("text", "a\nb")]), "BadText")
        self.assertEqual(kind(m.encode_packet, [("text", "x" * 65)]), "BadText")
        self.assertIsNotNone(m.encode_packet([("text", "x" * 64)]))


class RateTests(unittest.TestCase):
    def test_token_bucket(self):
        steps = [(1000, 10), (1000, 1), (1001, 1), (1010, 9), (1010, 1), (500, 1), (10_000_000, 11), (10_000_000, 10)]
        self.assertEqual(m.rate_allow_sequence(10, 1000, steps),
                         [True, False, True, True, False, False, False, True])


if __name__ == "__main__":
    unittest.main()
