# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import qr_model as q

INVITER = bytes(range(1, 17))
SECRET = b"RLD-test-secret-0123456789abcdef"
HINTS = ["192.168.1.20:47600", "mdns"]
EXPIRES = 1_700_000_300
SCOPE = 3
# Known answer. The same string is a constant in the Rust test shared/identity/src/qr.rs.
KNOWN_ANSWER = "RLD1:AEAQEAYEAUDAOCAJBIFQYDIOB4IAAAAAABSVH4RMAABSAUSMIQWXIZLTOQWXGZLDOJSXILJQGEZDGNBVGY3TQOLBMJRWIZLGAIJDCOJSFYYTMOBOGEXDEMB2GQ3TMMBQARWWI3TT"


def kind(fn, *a):
    try:
        fn(*a)
    except q.QrError as e:
        return e.kind
    return None


def raw_text(data):
    return q.PREFIX + q.b32_encode(data)


def raw_of(text):
    return q.b32_decode(text[len(q.PREFIX):])


class Base32Tests(unittest.TestCase):
    def test_rfc4648_vectors(self):
        for plain, enc in [(b"", ""), (b"f", "MY"), (b"fo", "MZXQ"), (b"foo", "MZXW6"),
                           (b"foob", "MZXW6YQ"), (b"fooba", "MZXW6YTB"), (b"foobar", "MZXW6YTBOI")]:
            self.assertEqual(q.b32_encode(plain), enc)
            self.assertEqual(q.b32_decode(enc), plain)

    def test_bad_input_is_refused(self):
        for bad in ["M", "MZX", "MZXW6Y", "M1", "M0", "M8", "M9", "MY=", "M Y", "MZ"]:
            self.assertIsNone(q.b32_decode(bad), bad)

    def test_lower_case_is_accepted(self):
        self.assertEqual(q.b32_decode("mzxw6ytboi"), b"foobar")


class PayloadTests(unittest.TestCase):
    def test_known_answer(self):
        self.assertEqual(q.encode(INVITER, SECRET, EXPIRES, SCOPE, HINTS), KNOWN_ANSWER)

    def test_round_trip(self):
        d = q.decode(KNOWN_ANSWER)
        self.assertEqual(d["inviter"], INVITER)
        self.assertEqual(d["secret"], SECRET)
        self.assertEqual(d["expires_at"], EXPIRES)
        self.assertEqual(d["scope"], SCOPE)
        self.assertEqual(d["hints"], HINTS)

    def test_no_hints_is_fine(self):
        d = q.decode(q.encode(INVITER, SECRET, EXPIRES, 0, []))
        self.assertEqual(d["hints"], [])

    def test_encode_refuses_bad_values(self):
        self.assertEqual(kind(q.encode, INVITER, SECRET[:15], EXPIRES, 0, []), "BadSecretLength")
        self.assertEqual(kind(q.encode, INVITER, b"x" * 65, EXPIRES, 0, []), "BadSecretLength")
        self.assertEqual(kind(q.encode, INVITER, SECRET, EXPIRES, 0, ["a"] * 5), "TooManyHints")
        self.assertEqual(kind(q.encode, INVITER, SECRET, EXPIRES, 0, ["x" * 65]), "BadHint")
        self.assertEqual(kind(q.encode, INVITER, SECRET, EXPIRES, 0, ["has space"]), "BadHint")
        self.assertEqual(kind(q.encode, INVITER, SECRET, EXPIRES, 0, [""]), "BadHint")

    def test_decode_refuses_damaged_input(self):
        self.assertEqual(kind(q.decode, "XYZ1:" + KNOWN_ANSWER[5:]), "BadPrefix")
        self.assertEqual(kind(q.decode, "RLD1:1"), "BadEncoding")
        data = raw_of(KNOWN_ANSWER)
        self.assertEqual(kind(q.decode, raw_text(bytes([2]) + data[1:])), "UnsupportedVersion")
        self.assertEqual(kind(q.decode, raw_text(data + b"\x00")), "TrailingBytes")
        self.assertEqual(kind(q.decode, raw_text(data[:-3])), "Truncated")
        self.assertEqual(kind(q.decode, raw_text(data[:27] + bytes([8]) + data[28:])), "BadSecretLength")
        hint_count_at = 28 + len(SECRET)
        self.assertEqual(kind(q.decode, raw_text(data[:hint_count_at] + bytes([5]) + data[hint_count_at + 1:])),
                         "TooManyHints")

    def test_time_checks(self):
        q.check_time(1000, 1000)
        q.check_time(1000, 1030)
        self.assertEqual(kind(q.check_time, 1000, 1031), "Expired")
        q.check_time(1000 + 330, 1000)
        self.assertEqual(kind(q.check_time, 1000 + 331, 1000), "TooFarInFuture")


if __name__ == "__main__":
    unittest.main()
