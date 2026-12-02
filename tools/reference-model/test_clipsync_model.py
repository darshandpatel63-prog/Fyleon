# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import clipboard_model as c
import clipsync_model as s

PEER_A = bytes([1]) * 16
PEER_B = bytes([2]) * 16

# Known answers. The same strings are constants in shared/clipsync/src/message.rs.
KAT_PUSH_TEXT = "01000000000000000500000000026869"
KAT_PUSH_IMAGE = "0100000000000000060200000003000102"
KAT_PUSH_FILES = "010000000000000007030000000161"
KAT_REPLY = "02000000000000000500"
KAT_REPLY_FAST = "02000000000000000904"


def clip():
    return c.Clipboard(100, 5, 86400, 1800)


def pushes(actions):
    return [a[1] for a in actions if a[0] == "Send" and isinstance(a[1], s.Push)]


class WireTests(unittest.TestCase):
    def test_known_answers(self):
        cases = [
            (s.Push(5, "Text", b"hi"), KAT_PUSH_TEXT),
            (s.Push(6, "Image", bytes([0, 1, 2])), KAT_PUSH_IMAGE),
            (s.Push(7, "FileList", b"a"), KAT_PUSH_FILES),
            (s.Reply(5, s.STORED), KAT_REPLY),
            (s.Reply(9, s.TOO_FAST), KAT_REPLY_FAST),
        ]
        for msg, kat in cases:
            self.assertEqual(s.encode(msg).hex(), kat)
            self.assertEqual(s.decode(bytes.fromhex(kat)), msg)

    def test_decode_refuses_bad_input(self):
        def kind_of(data):
            with self.assertRaises(s.ClipSyncError) as e:
                s.decode(data)
            return e.exception.kind

        seq = bytes(7) + bytes([5])
        self.assertEqual(kind_of(b""), "Truncated")
        self.assertEqual(kind_of(bytes([0]) + seq), "UnknownKind")
        self.assertEqual(kind_of(bytes([3]) + seq), "UnknownKind")
        self.assertEqual(kind_of(bytes.fromhex(KAT_PUSH_TEXT)[:-1]), "Truncated")
        self.assertEqual(kind_of(bytes.fromhex(KAT_PUSH_TEXT) + b"x"), "TrailingBytes")
        self.assertEqual(kind_of(bytes.fromhex(KAT_REPLY) + b"x"), "TrailingBytes")
        self.assertEqual(kind_of(bytes([1]) + seq + bytes([4]) + (1).to_bytes(4, "big") + b"x"), "UnknownItemKind")
        self.assertEqual(kind_of(bytes([1]) + seq + bytes([0]) + (0).to_bytes(4, "big")), "EmptyData")
        self.assertEqual(kind_of(bytes([1]) + seq + bytes([2]) + (s.MAX_DATA + 1).to_bytes(4, "big")), "TooLarge")
        self.assertEqual(kind_of(bytes([1]) + seq + bytes([0]) + (1).to_bytes(4, "big") + bytes([0xFF])), "InvalidUtf8")
        self.assertEqual(kind_of(bytes([1]) + seq + bytes([1]) + (2).to_bytes(4, "big") + bytes([0xC3, 0x28])), "InvalidUtf8")
        self.assertEqual(kind_of(bytes([2]) + seq + bytes([5])), "UnknownResult")
        # an image may contain any bytes
        self.assertEqual(s.decode(bytes([1]) + seq + bytes([2]) + (1).to_bytes(4, "big") + bytes([0xFF])).data, bytes([0xFF]))

    def test_encode_refuses_bad_input(self):
        for msg in [s.Push(1, "Text", b""), s.Push(1, "Image", bytes(s.MAX_DATA + 1)), s.Push(1, "Text", bytes([0xFF])),
                    s.Reply(1, 5)]:
            with self.assertRaises(s.ClipSyncError):
                s.encode(msg)

    def test_largest_legal_push_round_trips(self):
        msg = s.Push(2**64 - 1, "Image", bytes(s.MAX_DATA))
        self.assertEqual(s.decode(s.encode(msg)), msg)


class SendTests(unittest.TestCase):
    def test_shared_copy_is_pushed_and_stored(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        acts = a.local_copy(cb, "Text", b"hello", False, 10)
        self.assertEqual(acts, [("Send", s.Push(1, "Text", b"hello"))])
        self.assertEqual(cb.current(10)["origin"], "Local")
        self.assertEqual(a.pending, [1])
        acts = a.local_copy(cb, "Text", b"again", False, 11)
        self.assertEqual(acts, [("Send", s.Push(2, "Text", b"again"))])
        self.assertEqual(a.pending, [1, 2])

    def test_send_only_mode_pushes(self):
        cb, a = clip(), s.ClipSession(PEER_A, "SendOnly", "Shared")
        self.assertEqual(len(pushes(a.local_copy(cb, "Text", b"x", False, 0))), 1)

    def test_nothing_is_pushed_when_it_must_not_be(self):
        for mode, share in [("Off", "Shared"), ("ReceiveOnly", "Shared"), ("Both", "Separate"), ("SendOnly", "Separate")]:
            cb, a = clip(), s.ClipSession(PEER_A, mode, share)
            self.assertEqual(a.local_copy(cb, "Text", b"x", False, 0), [], (mode, share))
            self.assertEqual(len(cb.history(0)), 1)  # still kept in the local history

    def test_sensitive_is_never_pushed(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        self.assertEqual(a.local_copy(cb, "Text", b"password", True, 0), [])
        self.assertEqual(cb.preview(cb.current(0)["id"]), "\u2022" * 6)
        self.assertEqual(a.pending, [])
        with self.assertRaises(s.ClipSyncError) as e:
            a.send_now(cb, cb.current(0)["id"], 1)
        self.assertEqual(e.exception.kind, "Sensitive")

    def test_too_big_suggests_a_file_transfer(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        acts = a.local_copy(cb, "Text", bytes(c.MAX_SYNC["Text"] + 1), False, 0)
        self.assertEqual(acts, [("SuggestFileTransfer", cb.current(0)["id"])])
        acts = a.local_copy(cb, "Image", bytes(c.MAX_SYNC["Image"]), False, 1)  # exactly at the limit
        self.assertEqual(len(pushes(acts)), 1)

    def test_empty_or_broken_text_is_not_pushed(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        self.assertEqual(a.local_copy(cb, "Text", b"", False, 0), [])
        self.assertEqual(a.local_copy(cb, "Text", bytes([0xFF, 0xFE]), False, 1), [])
        self.assertEqual(a.local_copy(cb, "RichText", bytes([0xC3, 0x28]), False, 2), [])
        self.assertEqual(len(pushes(a.local_copy(cb, "Image", bytes([0xFF]), False, 3))), 1)

    def test_send_now_works_in_separate_mode(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Separate")
        a.local_copy(cb, "Text", b"later", False, 0)
        item_id = cb.current(0)["id"]
        self.assertEqual(a.send_now(cb, item_id, 1), [("Send", s.Push(1, "Text", b"later"))])

    def test_send_now_errors(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Separate")

        def kind_of(fn):
            with self.assertRaises(s.ClipSyncError) as e:
                fn()
            return e.exception.kind

        self.assertEqual(kind_of(lambda: a.send_now(cb, 99, 0)), "ItemNotFound")
        cb.copy("Text", b"from a", False, PEER_A, 0)
        self.assertEqual(kind_of(lambda: a.send_now(cb, cb.current(0)["id"], 1)), "BackToOrigin")
        # an item that came from another peer may be sent on purpose
        cb.copy("Text", b"from b", False, PEER_B, 2)
        self.assertEqual(len(pushes(a.send_now(cb, cb.current(2)["id"], 3))), 1)
        off = s.ClipSession(PEER_A, "ReceiveOnly", "Shared")
        self.assertEqual(kind_of(lambda: off.send_now(cb, cb.current(2)["id"], 3)), "NotAllowed")
        cb.copy("Text", bytes([0xFF]), False, "Local", 4)
        self.assertEqual(kind_of(lambda: a.send_now(cb, cb.current(4)["id"], 5)), "InvalidData")
        big = c.Clipboard(100, 5, 86400, 1800)
        big.copy("Text", bytes(c.MAX_SYNC["Text"] + 1), False, "Local", 0)
        self.assertEqual(a.send_now(big, big.current(0)["id"], 1), [("SuggestFileTransfer", big.current(0)["id"])])

    def test_expired_item_cannot_be_sent(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Separate")
        a.local_copy(cb, "Text", b"old", False, 0)
        item_id = cb.current(0)["id"]
        with self.assertRaises(s.ClipSyncError) as e:
            a.send_now(cb, item_id, 5000)
        self.assertEqual(e.exception.kind, "ItemNotFound")

    def test_modes_can_be_changed_while_the_session_lives(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Off", "Shared")
        self.assertEqual(a.local_copy(cb, "Text", b"one", False, 0), [])
        a.mode = "Both"
        self.assertEqual(len(pushes(a.local_copy(cb, "Text", b"two", False, 1))), 1)
        a.share_mode = "Separate"
        self.assertEqual(a.local_copy(cb, "Text", b"three", False, 2), [])

    def test_pending_list_is_bounded(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        for i in range(s.MAX_PENDING + 1):
            a.local_copy(cb, "Text", f"t{i}".encode(), False, i)
        self.assertEqual(len(a.pending), s.MAX_PENDING)
        self.assertEqual(a.pending[0], 2)  # the oldest was dropped
        self.assertEqual(a.on_message(cb, s.Reply(1, s.STORED), 99), [])


class ReceiveTests(unittest.TestCase):
    def test_accepted_push_is_stored_and_answered(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        acts = b.on_message(cb, s.Push(5, "Text", b"hi"), 100)
        self.assertEqual(acts[0], ("Send", s.Reply(5, s.STORED)))
        self.assertEqual(acts[1][0], "Received")
        item = cb.current(100)
        self.assertEqual((item["data"], item["origin"], item["sensitive"]), (b"hi", PEER_A, False))
        self.assertEqual(acts[1], ("Received", item["id"], "Text", True))
        self.assertEqual(pushes(acts), [])  # nothing is forwarded: no echo

    def test_separate_mode_keeps_it_in_history_only(self):
        cb, b = clip(), s.ClipSession(PEER_A, "ReceiveOnly", "Separate")
        acts = b.on_message(cb, s.Push(5, "Text", b"hi"), 100)
        self.assertEqual(acts[1][3], False)

    def test_not_allowed(self):
        for mode in ["Off", "SendOnly"]:
            cb, b = clip(), s.ClipSession(PEER_A, mode, "Shared")
            self.assertEqual(b.on_message(cb, s.Push(5, "Text", b"hi"), 0), [("Send", s.Reply(5, s.NOT_ALLOWED))])
            self.assertEqual(len(cb.history(0)), 0)

    def test_too_large_and_bad_data(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        big = s.Push(1, "Text", bytes(c.MAX_SYNC["Text"] + 1))
        self.assertEqual(b.on_message(cb, big, 0), [("Send", s.Reply(1, s.TOO_LARGE))])
        file_list = s.Push(2, "FileList", bytes(c.MAX_SYNC["FileList"] + 1))
        self.assertEqual(b.on_message(cb, file_list, 0), [("Send", s.Reply(2, s.TOO_LARGE))])
        self.assertEqual(b.on_message(cb, s.Push(3, "Text", bytes([0xFF])), 0), [("Send", s.Reply(3, s.BAD_DATA))])
        self.assertEqual(b.on_message(cb, s.Push(4, "Text", b""), 0), [("Send", s.Reply(4, s.BAD_DATA))])
        self.assertEqual(len(cb.history(0)), 0)

    def test_a_received_item_is_never_marked_sensitive(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        b.on_message(cb, s.Push(1, "Text", b"x"), 0)
        self.assertFalse(cb.current(0)["sensitive"])

    def test_rate_limit(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        for i in range(s.RATE_MAX_ITEMS):
            acts = b.on_message(cb, s.Push(i, "Text", f"t{i}".encode()), 100)
            self.assertEqual(acts[0], ("Send", s.Reply(i, s.STORED)))
        acts = b.on_message(cb, s.Push(50, "Text", b"one too many"), 105)
        self.assertEqual(acts, [("Send", s.Reply(50, s.TOO_FAST))])
        self.assertEqual(len(cb.history(105)), s.RATE_MAX_ITEMS)
        acts = b.on_message(cb, s.Push(51, "Text", b"later"), 100 + s.RATE_WINDOW_SECS)  # the window has passed
        self.assertEqual(acts[0], ("Send", s.Reply(51, s.STORED)))

    def test_refused_pushes_do_not_use_up_the_rate_limit(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        for i in range(30):
            b.on_message(cb, s.Push(i, "Text", bytes([0xFF])), 0)
        self.assertEqual(b.on_message(cb, s.Push(99, "Text", b"ok"), 0)[0], ("Send", s.Reply(99, s.STORED)))

    def test_same_item_twice_is_one_history_entry(self):
        cb, b = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        b.on_message(cb, s.Push(1, "Text", b"same"), 0)
        b.on_message(cb, s.Push(2, "Text", b"same"), 1)
        self.assertEqual(len(cb.history(1)), 1)

    def test_reply_is_matched_to_a_pending_push(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        a.local_copy(cb, "Text", b"x", False, 0)
        self.assertEqual(a.on_message(cb, s.Reply(1, s.NOT_ALLOWED), 1), [("PeerReply", 1, s.NOT_ALLOWED)])
        self.assertEqual(a.pending, [])
        self.assertEqual(a.on_message(cb, s.Reply(1, s.STORED), 2), [])  # a second reply is ignored
        self.assertEqual(a.on_message(cb, s.Reply(77, s.STORED), 2), [])  # an unknown one too

    def test_disconnect_wipes_what_came_from_the_peer(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        a.local_copy(cb, "Text", b"mine", False, 0)
        a.on_message(cb, s.Push(1, "Text", b"theirs"), 1)
        cb.copy("Text", b"other peer", False, PEER_B, 2)
        a.on_disconnect(cb, True)
        self.assertEqual(sorted(i["data"] for i in cb.history(3)), [b"mine", b"other peer"])
        self.assertEqual((a.pending, a.recent), ([], []))

    def test_disconnect_without_wipe_keeps_everything(self):
        cb, a = clip(), s.ClipSession(PEER_A, "Both", "Shared")
        a.on_message(cb, s.Push(1, "Text", b"theirs"), 1)
        a.on_disconnect(cb, False)
        self.assertEqual(len(cb.history(2)), 1)


class TwoDevicesTests(unittest.TestCase):
    def test_copy_on_one_device_arrives_on_the_other_through_bytes(self):
        cb_a, cb_b = clip(), clip()
        a = s.ClipSession(PEER_B, "Both", "Shared")  # A's session for peer B
        b = s.ClipSession(PEER_A, "Both", "Shared")  # B's session for peer A
        acts = a.local_copy(cb_a, "Text", "n\u00e4mn".encode("utf-8"), False, 10)
        wire = s.encode(acts[0][1])
        replies = b.on_message(cb_b, s.decode(wire), 11)
        self.assertEqual(cb_b.current(11)["data"], "n\u00e4mn".encode("utf-8"))
        back = a.on_message(cb_a, s.decode(s.encode(replies[0][1])), 12)
        self.assertEqual(back, [("PeerReply", 1, s.STORED)])
        # the item that came from B is not sent back to B
        self.assertEqual(cb_b.current(11)["origin"], PEER_A)
        self.assertEqual(pushes(replies), [])


if __name__ == "__main__":
    unittest.main()
