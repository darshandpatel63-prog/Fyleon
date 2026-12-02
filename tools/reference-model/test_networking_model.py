# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import networking_model as n


def kind(fn, *a):
    try:
        fn(*a)
    except n.FrameError as e:
        return e.kind
    return None


class FramingTests(unittest.TestCase):
    def test_known_answers(self):
        self.assertEqual(n.encode_frame(bytes([1, 2, 3])), bytes([0, 3, 1, 2, 3]))
        big = bytes([1]) + bytes([9] * 299)
        framed = n.encode_frame(big)
        self.assertEqual(framed[:3], bytes([0x01, 0x2C, 1]))
        self.assertEqual(len(framed), 302)

    def test_limits(self):
        self.assertEqual(kind(n.encode_frame, b""), "Empty")
        self.assertEqual(kind(n.encode_frame, bytes(n.MAX_FRAME_PAYLOAD + 1)), "TooLarge")
        self.assertEqual(len(n.encode_frame(bytes(n.MAX_FRAME_PAYLOAD))), n.MAX_FRAME_PAYLOAD + 2)

    def test_frames_are_rebuilt_from_pieces_of_any_size(self):
        payloads = [bytes([1] * 5), bytes([2]), bytes([3] * 1000)]
        stream = b"".join(n.encode_frame(p) for p in payloads)
        for size in (1, 2, 3, 7, 999, 100000):
            reader = n.FrameReader()
            got = []
            for i in range(0, len(stream), size):
                got.extend(reader.push(stream[i:i + size]))
            self.assertEqual(got, payloads, size)
            self.assertEqual(len(reader.buf), 0)

    def test_partial_frame_stays_buffered(self):
        reader = n.FrameReader()
        framed = n.encode_frame(bytes([7] * 500))
        self.assertEqual(reader.push(framed[:100]), [])
        self.assertEqual(len(reader.buf), 100)
        self.assertEqual(len(reader.push(framed[100:])), 1)
        self.assertEqual(len(reader.buf), 0)

    def test_zero_length_frame_kills_the_reader(self):
        reader = n.FrameReader()
        self.assertEqual(kind(reader.push, bytes([0, 0, 1, 2])), "Empty")
        self.assertEqual(kind(reader.push, bytes([0, 1, 5])), "Broken")
        self.assertEqual(len(reader.buf), 0)


if __name__ == "__main__":
    unittest.main()
