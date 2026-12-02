# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import media_model as m

# Known answer. The same string is a constant in shared/media/src/packet.rs.
KAT = "01000000070001000301000003e8616263"


class PacketTests(unittest.TestCase):
    def test_known_answer(self):
        self.assertEqual(m.encode_packet(7, 1, 3, True, 1000, b"abc").hex(), KAT)

    def test_packetize(self):
        data = bytes(i % 251 for i in range(2500))
        packets = m.packetize(9, 5, False, data, 1100)
        self.assertEqual(len(packets), 3)
        self.assertEqual([len(p) - 14 for p in packets], [1100, 1100, 300])
        self.assertEqual(b"".join(p[14:] for p in packets), data)
        self.assertEqual(len(m.packetize(1, 1, True, bytes(1100), 1100)), 1)
        self.assertEqual(len(m.packetize(1, 1, True, bytes(1101), 1100)), 2)

    def test_refused(self):
        for args, kind in [((1, 1, True, b"", 1100), "Empty"), ((1, 1, True, bytes(10), 0), "BadPayloadSize"),
                           ((1, 1, True, bytes(10), 1101), "BadPayloadSize"),
                           ((1, 1, True, bytes(m.MAX_FRAME + 1), 1100), "TooLarge"),
                           ((1, 1, True, bytes(5000), 1), "TooLarge")]:
            with self.assertRaises(m.MediaError) as cm:
                m.packetize(*args)
            self.assertEqual(cm.exception.kind, kind)


class ControllerTests(unittest.TestCase):
    def test_start(self):
        self.assertEqual(m.Controller("balanced").plan(), (3000, 30, 100))
        self.assertEqual(m.Controller("smooth").plan(), (2000, 60, 50))
        self.assertEqual(m.Controller("sharp").plan(), (4000, 30, 100))

    def test_down_fast_with_cooldown(self):
        c = m.Controller("balanced")
        self.assertEqual(c.report(1, 60, 20)[0], 2250)
        self.assertEqual(c.report(2, 60, 20)[0], 2250)
        self.assertEqual(c.report(3, 60, 20)[0], 1688)
        self.assertEqual(c.report(5, 25, 20)[0], 1520)

    def test_up_slowly(self):
        c = m.Controller("balanced")
        for s in range(1, 5):
            self.assertEqual(c.report(s, 0, 20)[0], 3000)
        self.assertEqual(c.report(5, 0, 20)[0], 3300)
        for s in range(6, 10):
            self.assertEqual(c.report(s, 5, 20)[0], 3300)
        self.assertEqual(c.report(10, 5, 20)[0], 3630)

    def test_middle_loss_resets_the_streak(self):
        c = m.Controller("balanced")
        for s in range(1, 5):
            c.report(s, 0, 20)
        self.assertEqual(c.report(5, 15, 20)[0], 3000)
        for s in range(6, 10):
            self.assertEqual(c.report(s, 0, 20)[0], 3000)
        self.assertEqual(c.report(10, 0, 20)[0], 3300)

    def test_delay(self):
        c = m.Controller("balanced")
        c.report(1, 0, 20)
        self.assertEqual(c.report(2, 0, 61)[0], 2700)
        self.assertEqual(c.report(4, 12, 90)[0], 2025)

    def test_floor_and_ceiling(self):
        c = m.Controller("smooth")
        now = 0
        for _ in range(40):
            now += 3
            c.report(now, 200, 50)
        self.assertEqual(c.plan(), (400, 30, 50))
        up = m.Controller("smooth")
        for s in range(1, 401):
            up.report(s, 0, 20)
        self.assertEqual(up.plan(), (6000, 60, 100))

    def test_ladders(self):
        self.assertEqual(m.ladder("smooth", 1500), (60, 50))
        self.assertEqual(m.ladder("sharp", 1500), (20, 100))
        self.assertEqual(m.ladder("balanced", 1500), (30, 75))
        self.assertEqual(m.ladder("balanced", 500), (15, 50))


if __name__ == "__main__":
    unittest.main()
