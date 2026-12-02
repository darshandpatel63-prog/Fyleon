# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import model as m

SECRET = bytes(range(1, 33))
# Known answer. The same string is a constant in shared/protocol/src/lib.rs.
KAT_PAIRSECRET = "000100000000000000070000000000000009000000000000000b07000000200102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20"


class PairSecretMessageTests(unittest.TestCase):
    def test_known_answer(self):
        self.assertEqual(m.encode_pair_secret(7, 9, 11, SECRET).hex(), KAT_PAIRSECRET)

    def test_decode_gives_kind_7_and_the_secret(self):
        session_id, message_id, counter, kind, payload = m.decode(bytes.fromhex(KAT_PAIRSECRET))
        self.assertEqual((session_id, message_id, counter, kind), (7, 9, 11, 7))
        self.assertEqual(m.decode_pair_secret(payload), SECRET)

    def test_bad_payloads_are_refused(self):
        with self.assertRaises(m.DecodeError):
            m.decode_pair_secret(bytes(32))
        with self.assertRaises(m.DecodeError):
            m.decode_pair_secret(SECRET[:-1])
        with self.assertRaises(m.DecodeError):
            m.decode_pair_secret(SECRET + b"\x01")


if __name__ == "__main__":
    unittest.main()
