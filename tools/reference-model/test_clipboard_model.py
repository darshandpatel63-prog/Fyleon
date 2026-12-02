# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import clipboard_model as c

FREE = dict(max_items=21, max_pins=0, plan_max_ttl=3600, requested_ttl=1800)
PREMIUM = dict(max_items=100, max_pins=5, plan_max_ttl=86400, requested_ttl=1800)


def kind(fn, *a):
    try:
        fn(*a)
    except c.ClipError as e:
        return e.kind
    return None


class HistoryTests(unittest.TestCase):
    def test_current_and_history_order(self):
        cb = c.Clipboard(**PREMIUM)
        a = cb.copy("Text", b"one", False, "Local", 0)
        b = cb.copy("Text", b"two", False, "Local", 1)
        self.assertEqual(cb.current(2)["id"], b)
        self.assertEqual([i["id"] for i in cb.history(2)], [b, a])

    def test_dedupe_top_only(self):
        cb = c.Clipboard(**PREMIUM)
        a = cb.copy("Text", b"x", False, "Local", 0)
        self.assertEqual(cb.copy("Text", b"x", False, "Local", 5), a)
        self.assertEqual(len(cb.items), 1)
        cb.copy("Text", b"y", False, "Local", 6)
        self.assertNotEqual(cb.copy("Text", b"x", False, "Local", 7), a)  # not the top any more
        self.assertEqual(len(cb.items), 3)

    def test_ttl_expiry_pin_and_sensitive(self):
        cb = c.Clipboard(**PREMIUM)
        a = cb.copy("Text", b"normal", False, "Local", 0)
        p = cb.copy("Text", b"pinned", False, "Local", 0)
        s = cb.copy("Text", b"secret", True, "Local", 0)
        cb.pin(p)
        ids = lambda now: sorted(i["id"] for i in cb.history(now))
        self.assertEqual(ids(59), sorted([a, p, s]))
        self.assertEqual(ids(60), sorted([a, p]))            # sensitive gone after 60 s
        self.assertEqual(ids(1799), sorted([a, p]))
        self.assertEqual(ids(1800), [p])                     # default TTL 30 min
        cb.expire(10_000)
        self.assertEqual([i["id"] for i in cb.items], [p])

    def test_eviction_keeps_pins(self):
        cb = c.Clipboard(max_items=3, max_pins=2, plan_max_ttl=86400, requested_ttl=86400)
        first = cb.copy("Text", b"1", False, "Local", 0)
        cb.pin(first)
        for n in range(2, 8):
            cb.copy("Text", str(n).encode(), False, "Local", n)
        unpinned = [i for i in cb.items if not i["pinned"]]
        self.assertEqual(len(unpinned), 3)
        self.assertTrue(any(i["id"] == first for i in cb.items))
        self.assertEqual([i["data"] for i in unpinned], [b"5", b"6", b"7"])

    def test_pin_limit_and_free_plan(self):
        cb = c.Clipboard(**FREE)
        a = cb.copy("Text", b"a", False, "Local", 0)
        self.assertEqual(kind(cb.pin, a), "PinLimit")
        self.assertEqual(kind(cb.pin, 999), "Unknown")
        cb2 = c.Clipboard(**PREMIUM)
        ids = [cb2.copy("Text", bytes([65 + n]), False, "Local", n) for n in range(6)]
        for i in ids[:5]:
            cb2.pin(i)
        self.assertEqual(kind(cb2.pin, ids[5]), "PinLimit")
        cb2.pin(ids[0])  # already pinned: fine
        cb2.unpin(ids[0])
        cb2.pin(ids[5])

    def test_ttl_clamp(self):
        self.assertEqual(c.effective_ttl(86400, 3600), 3600)
        self.assertEqual(c.effective_ttl(60, 3600), 300)
        self.assertEqual(c.effective_ttl(1800, 86400), 1800)
        self.assertEqual(c.effective_ttl(10, 100), 300)

    def test_preview_masks_sensitive(self):
        cb = c.Clipboard(**PREMIUM)
        s = cb.copy("Text", b"hunter2", True, "Local", 0)
        t = cb.copy("Text", b"hello", False, "Local", 1)
        img = cb.copy("Image", b"\x00" * 10, False, "Local", 2)
        self.assertNotIn("hunter2", cb.preview(s))
        self.assertEqual(cb.preview(t), "hello")
        self.assertEqual(cb.preview(img), "[Image: 10 bytes]")
        self.assertIsNone(cb.preview(999))

    def test_wipe_and_clear(self):
        cb = c.Clipboard(**PREMIUM)
        cb.copy("Text", b"mine", False, "Local", 0)
        cb.copy("Text", b"theirs", False, "peerA", 1)
        cb.copy("Text", b"other", False, "peerB", 2)
        cb.wipe_from_peer("peerA")
        self.assertEqual([i["data"] for i in cb.items], [b"mine", b"other"])
        cb.clear_all()
        self.assertEqual(cb.items, [])


class SyncTests(unittest.TestCase):
    def test_send_matrix(self):
        self.assertEqual(c.decide_send("Off", "Text", 5, False), "Blocked:NotAllowed")
        self.assertEqual(c.decide_send("ReceiveOnly", "Text", 5, False), "Blocked:NotAllowed")
        self.assertEqual(c.decide_send("SendOnly", "Text", 5, False), "Send")
        self.assertEqual(c.decide_send("Both", "Text", 5, False), "Send")
        self.assertEqual(c.decide_send("Both", "Text", 5, True), "Blocked:Sensitive")
        self.assertEqual(c.decide_send("Both", "Text", 1024 * 1024 + 1, False), "UseFileTransfer")
        self.assertEqual(c.decide_send("Both", "Text", 1024 * 1024, False), "Send")
        self.assertEqual(c.decide_send("Both", "Image", 9 * 1024 * 1024, False), "UseFileTransfer")

    def test_receive_matrix(self):
        self.assertEqual(c.decide_receive("Off", "Text", 5), "Reject:NotAllowed")
        self.assertEqual(c.decide_receive("SendOnly", "Text", 5), "Reject:NotAllowed")
        self.assertEqual(c.decide_receive("ReceiveOnly", "Text", 5), "Accept")
        self.assertEqual(c.decide_receive("Both", "FileList", 64 * 1024 + 1), "Reject:TooLarge")

    def test_auto_targets(self):
        peers = [("a", "Both"), ("b", "ReceiveOnly"), ("c", "SendOnly"), ("d", "Off")]
        self.assertEqual(c.auto_targets("Shared", "Text", 5, False, "Local", peers), ["a", "c"])
        self.assertEqual(c.auto_targets("Separate", "Text", 5, False, "Local", peers), [])
        self.assertEqual(c.auto_targets("Shared", "Text", 5, True, "Local", peers), [])        # sensitive
        self.assertEqual(c.auto_targets("Shared", "Text", 5, False, "peerX", peers), [])      # no echo


if __name__ == "__main__":
    unittest.main(verbosity=2)
