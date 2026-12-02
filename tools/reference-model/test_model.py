# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import random
import unittest

import model as m


class ProtocolTests(unittest.TestCase):
    def test_known_answers(self):
        ping = m.encode(7, 9, 11, 2, (1).to_bytes(8, "big"))
        hello = m.encode(7, 9, 11, 1, m.encode_hello(bytes([3] * 16), [1, 2, 10]))
        capres = m.encode(7, 9, 11, 6, (40).to_bytes(2, "big") + b"\x01")
        print("KAT_PING =", ping.hex())
        print("KAT_HELLO =", hello.hex())
        print("KAT_CAPRES =", capres.hex())
        self.assertEqual(len(ping), 31 + 8)
        self.assertEqual(len(hello), 31 + 16 + 2 + 6)
        self.assertEqual(m.decode(ping), (7, 9, 11, 2, (1).to_bytes(8, "big")))

    def test_rejects(self):
        ping = m.encode(7, 9, 11, 2, (1).to_bytes(8, "big"))
        for n in range(len(ping)):
            with self.assertRaises(m.DecodeError):
                m.decode(ping[:n])
        with self.assertRaises(m.DecodeError):
            m.decode(ping + b"\x00")
        bad_version = bytes([0, 9]) + ping[2:]
        with self.assertRaises(m.DecodeError):
            m.decode(bad_version)
        unknown = ping[:26] + bytes([200]) + ping[27:]
        with self.assertRaises(m.DecodeError):
            m.decode(unknown)
        big = ping[:27] + (m.MAX_PAYLOAD + 1).to_bytes(4, "big") + ping[31:]
        with self.assertRaises(m.DecodeError):
            m.decode(big)

    def test_random_never_crashes(self):
        rnd = random.Random(1)
        valid = m.encode(7, 9, 11, 1, m.encode_hello(bytes([5] * 16), [1, 2, 3]))
        for _ in range(5000):
            data = bytes(rnd.randrange(256) for _ in range(rnd.randrange(80)))
            try:
                m.decode(data)
            except m.DecodeError:
                pass
            mutated = bytearray(valid)
            mutated[rnd.randrange(len(mutated))] = rnd.randrange(256)
            try:
                m.decode(bytes(mutated))
            except m.DecodeError:
                pass

    def test_replay_window(self):
        w = m.ReplayWindow()
        self.assertTrue(w.check_and_update(10))
        self.assertFalse(w.check_and_update(10))
        self.assertTrue(w.check_and_update(9))
        self.assertFalse(w.check_and_update(9))
        self.assertTrue(w.check_and_update(11))
        self.assertTrue(w.check_and_update(200))
        self.assertFalse(w.check_and_update(10))
        self.assertFalse(w.check_and_update(200))


class PermissionTests(unittest.TestCase):
    def test_deny_by_default_and_template(self):
        p = m.DevicePermissions()
        self.assertFalse(p.allowed("ViewScreen", 0))
        p.apply_template({"ViewScreen", "Pointer"})
        self.assertTrue(p.allowed("ViewScreen", 0))
        self.assertEqual(p.source("ViewScreen"), "Inherited")
        self.assertFalse(p.allowed("Keyboard", 0))

    def test_override_and_update_inherited_only(self):
        p = m.DevicePermissions()
        p.apply_template({"ViewScreen", "Pointer"})
        p.set_override("Pointer", False)
        p.set_override("Keyboard", True)
        self.assertFalse(p.allowed("Pointer", 0))
        self.assertTrue(p.allowed("Keyboard", 0))
        self.assertEqual(p.source("Pointer"), "Overridden")
        p.apply_template({"ViewScreen", "Pointer", "ClipboardSend"})  # update inherited only
        self.assertFalse(p.allowed("Pointer", 0))  # override kept
        self.assertTrue(p.allowed("ClipboardSend", 0))
        p.reset_to_template()
        self.assertTrue(p.allowed("Pointer", 0))
        self.assertFalse(p.allowed("Keyboard", 0))

    def test_sensitive_prompts_unless_trusted(self):
        p = m.DevicePermissions()
        p.apply_template({"Camera", "ViewScreen"})
        self.assertEqual(p.decision("Camera", 0), "Prompt")
        self.assertEqual(p.decision("ViewScreen", 0), "Allow")
        self.assertEqual(p.decision("Microphone", 0), "Deny")
        p.trusted.add("Camera")
        self.assertEqual(p.decision("Camera", 0), "Allow")

    def test_expiry_and_lock(self):
        p = m.DevicePermissions()
        p.apply_template({"ViewScreen"})
        p.expiries["ViewScreen"] = 100
        self.assertTrue(p.allowed("ViewScreen", 99))
        self.assertFalse(p.allowed("ViewScreen", 100))
        q = m.DevicePermissions()
        q.locked = True
        with self.assertRaises(PermissionError):
            q.apply_template({"ViewScreen"})
        with self.assertRaises(PermissionError):
            q.set_override("ViewScreen", True)
        q.set_override("ViewScreen", False)  # denying is always allowed
        self.assertFalse(q.allowed("ViewScreen", 0))

    def test_inbound(self):
        a, b, c = b"a", b"b", b"c"
        blocked, trusted, admins = {c}, {a, b}, {a}
        self.assertEqual(m.inbound_decision("AskEveryTime", a, blocked, trusted, admins), "Prompt")
        self.assertEqual(m.inbound_decision("AutoAcceptTrusted", b, blocked, trusted, admins), "Allow")
        self.assertEqual(m.inbound_decision("AutoAcceptTrusted", b"z", blocked, trusted, admins), "Prompt")
        self.assertEqual(m.inbound_decision("DoNotDisturb", a, blocked, trusted, admins), "Allow")
        self.assertEqual(m.inbound_decision("DoNotDisturb", b, blocked, trusted, admins), "Refuse")
        self.assertEqual(m.inbound_decision("AskEveryTime", c, blocked, trusted, admins), "Refuse")


class PairingTests(unittest.TestCase):
    def test_power_cycle_reconnects_without_prompt(self):  # G1, G2
        p = m.Pairing(1)
        self.assertEqual(p.apply("LinkLost", 10), ("Away", "None"))
        self.assertEqual(p.reconnect_kind(20, 600), "Resume")
        self.assertEqual(p.reconnect_kind(10_000, 600), "Rehandshake")
        self.assertEqual(p.apply("LinkRestored", 30), ("Connected", "None"))

    def test_strict_mode_drops_to_disconnected(self):
        p = m.Pairing(1, strict=True)
        self.assertEqual(p.apply("LinkLost", 1), ("Disconnected", "InvalidateKeys"))

    def test_user_disconnect_is_final(self):
        p = m.Pairing(1)
        self.assertEqual(p.apply("UserDisconnect"), ("Disconnected", "InvalidateKeys"))
        self.assertEqual(p.apply("LinkRestored"), ("Disconnected", "None"))  # never auto-reconnects
        for ev in ("UserReconnect", "UserResume", "ReviewApproved"):
            with self.assertRaises(ValueError):
                p.apply(ev)

    def test_pause_resume(self):
        p = m.Pairing(1)
        self.assertEqual(p.apply("UserPause"), ("Paused", "None"))
        p.apply("LinkLost", 5)
        self.assertEqual(p.state, "Paused")
        self.assertEqual(p.apply("UserResume"), ("Away", "None"))  # link is down
        self.assertEqual(p.apply("LinkRestored"), ("Connected", "None"))

    def test_auto_reconnect_off_waits_for_user(self):
        p = m.Pairing(1, auto_reconnect=False)
        p.apply("LinkLost", 1)
        self.assertEqual(p.apply("LinkRestored"), ("Away", "None"))
        self.assertEqual(p.apply("UserReconnect"), ("Connected", "None"))

    def test_block_unblock_needs_new_pairing(self):
        p = m.Pairing(1)
        self.assertEqual(p.apply("UserBlock"), ("Blocked", "InvalidateKeys"))
        self.assertEqual(p.apply("UserUnblock"), ("Disconnected", "None"))
        with self.assertRaises(ValueError):
            p.apply("UserReconnect")

    def test_security_finding_review(self):
        p = m.Pairing(1)
        self.assertEqual(p.apply("SecurityFinding"), ("NeedsReview", "None"))
        self.assertEqual(p.apply("LinkLost", 1), ("NeedsReview", "None"))
        self.assertEqual(p.apply("ReviewApproved"), ("Away", "None"))

    def test_select_two_of_four(self):  # acceptance in docs/v3/02
        pairs = [m.Pairing(i) for i in range(4)]
        for p in pairs[:2]:
            p.apply("UserDisconnect")
        self.assertEqual([p.state for p in pairs], ["Disconnected", "Disconnected", "Connected", "Connected"])


class InviteTests(unittest.TestCase):
    def test_single_use_and_expiry(self):
        s = m.InviteStore()
        secret = b"0123456789abcdef"
        s.issue(secret, 100, 300)
        s.redeem(secret, 150)
        with self.assertRaisesRegex(ValueError, "AlreadyUsed"):
            s.redeem(secret, 151)
        s.issue(b"fedcba9876543210", 100, 60)
        with self.assertRaisesRegex(ValueError, "Expired"):
            s.redeem(b"fedcba9876543210", 161)
        with self.assertRaisesRegex(ValueError, "Unknown"):
            s.redeem(b"never-issued-secret", 1)

    def test_bad_inputs(self):
        s = m.InviteStore()
        with self.assertRaisesRegex(ValueError, "BadTtl"):
            s.issue(b"0123456789abcdef", 0, 301)
        with self.assertRaisesRegex(ValueError, "BadTtl"):
            s.issue(b"0123456789abcdef", 0, 0)
        with self.assertRaisesRegex(ValueError, "WeakSecret"):
            s.issue(b"short", 0, 60)

    def test_limiter(self):
        l = m.AttemptLimiter(3, 60)
        for t in (0, 1, 2):
            self.assertTrue(l.allow(t))
            l.record_failure(t)
        self.assertFalse(l.allow(3))
        self.assertTrue(l.allow(62))


if __name__ == "__main__":
    unittest.main(verbosity=2)
