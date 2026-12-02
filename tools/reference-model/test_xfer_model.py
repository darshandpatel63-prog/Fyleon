# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import xfer_model as x

CHUNK = x.MIN_CHUNK  # 16384: small, so that a few KB of test data already needs several chunks
LIMITS = x.Limits(max_files=100, max_total_bytes=10**9, max_file_bytes=10**9)

# Known answers. The same strings are constants in shared/xfer/src/message.rs.
KAT_OFFER = "0100000000000000070000400000010005612e7478740000000000000003"
KAT_ACCEPT = "020000000000000007"
KAT_REJECT = "03000000000000000701"
KAT_WANT = "040000000000000007000000010000000105"
KAT_CHUNK = "050000000000000007000000010000000200000003616263"
KAT_FILE_END = "06000000000000000700000001000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
KAT_FILE_RESULT = "0700000000000000070000000101"
KAT_CANCEL = "08000000000000000700"


def test_hash(data):
    """A stand-in for SHA-256 (the platform supplies the real hash). Same function as in the Rust tests."""
    out = bytearray(32)
    for i, b in enumerate(data):
        out[i % 32] = (out[i % 32] * 31 + b + i) & 0xFF
    return bytes(out)


def sample(seed, n):
    return bytes((i * seed + 7) % 251 for i in range(n))


class Disk:
    """The receiver's platform side, in memory."""

    def __init__(self):
        self.partials = {}
        self.finals = {}
        self.deleted = []

    def apply(self, receiver, actions, to_sender, log):
        pending = list(actions)
        while pending:
            a = pending.pop(0)
            kind = a[0]
            if kind == "Send":
                to_sender.append(a[1])
            elif kind == "CreatePartial":
                _, i, _path, size, resumed = a
                if not resumed or i not in self.partials:
                    self.partials[i] = bytearray(size)
            elif kind == "Write":
                _, i, off, data = a
                self.partials[i][off:off + len(data)] = data
            elif kind == "ComputeHash":
                pending.extend(receiver.file_hash(a[1], test_hash(bytes(self.partials[a[1]]))))
            elif kind == "Finalize":
                self.finals["/".join(a[2])] = bytes(self.partials.pop(a[1]))
            elif kind == "DeletePartial":
                self.partials.pop(a[1], None)
                self.deleted.append(a[1])
            else:
                log.append(a)


class Result:
    pass


def run(sender, receiver, sources, disk, free=10**12, accept=True, confirm=True, resume=None, tamper=None,
        max_chunks=None):
    """Moves messages between the two machines until nothing more happens. Every message goes through
    encode and decode, so only bytes cross. max_chunks stops delivery after that many Chunk messages."""
    res = Result()
    res.rlog, res.slog, res.delivered, res.stopped = [], [], 0, False
    to_receiver, to_sender = [sender.offer()], []
    while True:
        progress = False
        while True:
            w = sender.next_work()
            if w is None:
                break
            progress = True
            if w[0] == "Read":
                _, i, ci, off, ln = w
                to_receiver.append(sender.chunk(i, ci, sources[i][off:off + ln]))
            else:
                to_receiver.append(sender.file_hash(w[1], test_hash(sources[w[1]])))
        while to_receiver:
            progress = True
            m = x.decode(x.encode(to_receiver.pop(0)))
            if isinstance(m, x.Chunk):
                if max_chunks is not None and res.delivered >= max_chunks:
                    res.stopped = True
                    return res
                res.delivered += 1
                if tamper is not None:
                    m = tamper(m)
            acts = receiver.on_message(m, free)
            disk.apply(receiver, acts, to_sender, res.rlog)
            if any(a[0] == "AskUser" for a in acts):
                if accept:
                    more = receiver.accept(confirm, resume or [])
                else:
                    more = receiver.decline()
                disk.apply(receiver, more, to_sender, res.rlog)
        while to_sender:
            progress = True
            m = x.decode(x.encode(to_sender.pop(0)))
            res.slog.extend(sender.on_message(m))
        if not progress:
            return res


def new_pair(files, limits=LIMITS, tid=7):
    specs = [(p, len(d)) for p, d in files]
    return x.Sender(tid, CHUNK, specs), x.Receiver(limits), [d for _, d in files]


class WireTests(unittest.TestCase):
    def test_known_answers(self):
        h = bytes(range(32))
        cases = [
            (x.Offer(7, 16384, [("a.txt", 3)]), KAT_OFFER),
            (x.Accept(7), KAT_ACCEPT),
            (x.Reject(7, 1), KAT_REJECT),
            (x.Want(7, 1, bytes([5])), KAT_WANT),
            (x.Chunk(7, 1, 2, b"abc"), KAT_CHUNK),
            (x.FileEnd(7, 1, h), KAT_FILE_END),
            (x.FileResult(7, 1, True), KAT_FILE_RESULT),
            (x.Cancel(7, 0), KAT_CANCEL),
        ]
        for msg, kat in cases:
            self.assertEqual(x.encode(msg).hex(), kat)
            self.assertEqual(x.decode(bytes.fromhex(kat)), msg)

    def test_decode_refuses_bad_input(self):
        def kind_of(data):
            with self.assertRaises(x.XferError) as c:
                x.decode(data)
            return c.exception.kind

        good = bytes.fromhex(KAT_CHUNK)
        self.assertEqual(kind_of(b""), "Truncated")
        self.assertEqual(kind_of(bytes([0]) + bytes(8)), "UnknownKind")
        self.assertEqual(kind_of(bytes([9]) + bytes(8)), "UnknownKind")
        self.assertEqual(kind_of(good[:-1]), "Truncated")
        self.assertEqual(kind_of(good + b"x"), "TrailingBytes")
        self.assertEqual(kind_of(bytes.fromhex(KAT_ACCEPT) + b"x"), "TrailingBytes")
        self.assertEqual(kind_of(bytes.fromhex(KAT_REJECT)[:-1] + bytes([8])), "InvalidField")
        self.assertEqual(kind_of(bytes.fromhex(KAT_FILE_RESULT)[:-1] + bytes([2])), "InvalidField")
        # Offer with chunk size 100, zero files, empty path, bad UTF-8
        tid = bytes(7) + bytes([7])
        self.assertEqual(kind_of(bytes([1]) + tid + (100).to_bytes(4, "big") + bytes([0, 1])), "BadChunkSize")
        self.assertEqual(kind_of(bytes([1]) + tid + (16384).to_bytes(4, "big") + bytes([0, 0])), "BadFileCount")
        self.assertEqual(kind_of(bytes([1]) + tid + (16384).to_bytes(4, "big") + bytes([0, 1, 0, 0])), "InvalidField")
        bad_utf8 = bytes([1]) + tid + (16384).to_bytes(4, "big") + bytes([0, 1, 0, 1, 0xFF]) + bytes(8)
        self.assertEqual(kind_of(bad_utf8), "InvalidField")
        # Chunk with data_len 0 and with data_len over the limit (the data itself is never read)
        head = bytes([5]) + tid + (0).to_bytes(4, "big") + (0).to_bytes(4, "big")
        self.assertEqual(kind_of(head + (0).to_bytes(4, "big")), "TooLarge")
        self.assertEqual(kind_of(head + (x.MAX_CHUNK + 1).to_bytes(4, "big")), "TooLarge")
        # Want with a map length over the limit
        want = bytes([4]) + tid + (0).to_bytes(4, "big") + (x.MAX_MAP_BYTES + 1).to_bytes(4, "big")
        self.assertEqual(kind_of(want), "TooLarge")

    def test_encode_refuses_bad_input(self):
        for msg in [x.Offer(1, 100, [("a", 1)]), x.Offer(1, CHUNK, []), x.Offer(1, CHUNK, [("", 1)]),
                    x.Offer(1, CHUNK, [("a" * 1025, 1)]), x.Reject(1, 8), x.Cancel(1, 9), x.Chunk(1, 0, 0, b""),
                    x.Chunk(1, 0, 0, bytes(x.MAX_CHUNK + 1)), x.FileEnd(1, 0, bytes(31))]:
            with self.assertRaises(x.XferError):
                x.encode(msg)


class FlowTests(unittest.TestCase):
    def files(self):
        return [("docs/a.txt", sample(3, 40000)), ("b.bin", sample(5, CHUNK)), ("empty.txt", b""),
                ("c.bin", sample(11, CHUNK * 2 + 1))]

    def test_whole_transfer(self):
        files = self.files()
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        res = run(sender, receiver, sources, disk)
        for path, data in files:
            self.assertEqual(disk.finals[path], data)
        self.assertEqual(disk.partials, {})
        self.assertEqual(receiver.state, x.FINISHED)
        self.assertEqual(sender.state, x.S_FINISHED)
        self.assertIn(("Finished", 4, 0), res.rlog)
        self.assertIn(("Finished", 4, 0), res.slog)
        ask = [a for a in res.rlog if a[0] == "AskUser"][0][1]
        self.assertEqual((ask.file_count, ask.total_bytes), (4, 40000 + CHUNK + 0 + CHUNK * 2 + 1))
        self.assertEqual(ask.names, ["docs/a.txt", "b.bin", "empty.txt", "c.bin"])
        self.assertEqual(res.delivered, 3 + 1 + 0 + 3)

    def test_corrupted_chunk_fails_only_that_file(self):
        files = self.files()
        sender, receiver, sources = new_pair(files)
        disk = Disk()

        def tamper(m):
            if m.file_index == 3 and m.chunk_index == 1:
                return x.Chunk(m.transfer_id, m.file_index, m.chunk_index, bytes([m.data[0] ^ 1]) + m.data[1:])
            return m

        res = run(sender, receiver, sources, disk, tamper=tamper)
        self.assertNotIn("c.bin", disk.finals)
        self.assertEqual(sorted(disk.finals), ["b.bin", "docs/a.txt", "empty.txt"])
        self.assertEqual(disk.deleted, [3])
        self.assertIn(("Finished", 3, 1), res.rlog)
        self.assertIn(("FileDone", 3, False), res.slog)
        self.assertIn(("Finished", 3, 1), res.slog)

    def test_resume_sends_only_missing_chunks(self):
        files = [("big.bin", sample(13, CHUNK * 6 + 100)), ("small.txt", sample(2, 500))]
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        first = run(sender, receiver, sources, disk, max_chunks=3)
        self.assertTrue(first.stopped)
        saved = [receiver.chunk_map_bytes(0), receiver.chunk_map_bytes(1)]
        receiver.connection_lost()
        sender.connection_lost()
        self.assertEqual(receiver.state, x.ABORTED)
        self.assertIn(0, disk.partials)  # the partial file stays
        # second attempt: new machines, same transfer id, same files, saved maps
        sender2, receiver2, _ = new_pair(files)
        second = run(sender2, receiver2, sources, disk, resume=saved)
        self.assertEqual(second.delivered, 7 + 1 - 3)  # 7 chunks of big.bin plus 1 of small.txt, minus 3 kept
        for path, data in files:
            self.assertEqual(disk.finals[path], data)
        self.assertEqual(receiver2.state, x.FINISHED)

    def test_resume_with_bad_map_starts_that_file_again(self):
        files = [("f.bin", sample(9, CHUNK * 2))]
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        res = run(sender, receiver, sources, disk, resume=[bytes([1, 2, 3])])
        self.assertEqual(res.delivered, 2)
        self.assertEqual(disk.finals["f.bin"], files[0][1])
        self.assertIn(0, disk.deleted)

    def test_all_chunks_kept_only_hash_remains(self):
        files = [("f.bin", sample(9, CHUNK * 2))]
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        disk.partials[0] = bytearray(files[0][1])  # everything is already on disk
        res = run(sender, receiver, sources, disk, resume=[bytes([3])])
        self.assertEqual(res.delivered, 0)
        self.assertEqual(disk.finals["f.bin"], files[0][1])

    def test_duplicate_chunk_is_ignored(self):
        files = [("f.bin", sample(9, CHUNK * 2))]
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        log, to_sender = [], []
        disk.apply(receiver, receiver.on_message(sender.offer(), 10**12), to_sender, log)
        disk.apply(receiver, receiver.accept(True, []), to_sender, log)
        c0 = x.Chunk(7, 0, 0, files[0][1][:CHUNK])
        a1 = receiver.on_message(c0, 10**12)
        a2 = receiver.on_message(c0, 10**12)
        self.assertEqual([a[0] for a in a1], ["Write"])
        self.assertEqual(a2, [])
        self.assertEqual(receiver.state, x.RECEIVING)

    def test_executable_needs_second_tap(self):
        files = [("setup.exe", sample(1, 100)), ("ok.txt", sample(2, 100))]
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        acts = receiver.on_message(sender.offer(), 10**12)
        self.assertEqual(acts[0][1].risks, ["Executable", "Normal"])
        with self.assertRaises(x.XferError) as c:
            receiver.accept(False, [])
        self.assertEqual(c.exception.kind, "NeedsConfirm")
        self.assertEqual(receiver.state, x.OFFERED)  # still waiting, nothing was sent
        self.assertTrue(receiver.accept(True, []))
        with self.assertRaises(x.XferError) as c:
            receiver.accept(True, [])
        self.assertEqual(c.exception.kind, "WrongState")

    def test_archive_does_not_need_second_tap(self):
        files = [("a.zip", sample(1, 100))]
        sender, receiver, sources = new_pair(files)
        acts = receiver.on_message(sender.offer(), 10**12)
        self.assertEqual(acts[0][1].risks, ["Archive"])
        self.assertTrue(receiver.accept(False, []))

    def test_decline(self):
        files = self.files()
        sender, receiver, sources = new_pair(files)
        disk = Disk()
        res = run(sender, receiver, sources, disk, accept=False)
        self.assertEqual(receiver.state, x.ABORTED)
        self.assertEqual(sender.state, x.S_ABORTED)
        self.assertIn(("Rejected", x.DECLINED), res.slog)
        self.assertEqual(disk.finals, {})
        self.assertEqual(disk.partials, {})
        self.assertEqual(res.delivered, 0)


class RefusalTests(unittest.TestCase):
    def refuse(self, offer, reason, limits=LIMITS, free=10**12):
        receiver = x.Receiver(limits)
        acts = receiver.on_message(offer, free)
        self.assertEqual(acts, [("Send", x.Reject(offer.transfer_id, reason)), ("Aborted", reason)])
        self.assertEqual(receiver.state, x.ABORTED)
        self.assertEqual(receiver.files, [])
        self.assertEqual(receiver.on_message(x.Chunk(offer.transfer_id, 0, 0, b"x"), free), [])

    def test_bad_paths_are_invalid(self):
        for bad in ["../x", "a/../b", "/etc/passwd", "\\win", "a//b", "a/", "con.txt", "x\u202etxt.exe", "a:b",
                    "a" * 300, "/".join(["d"] * 17) + "/f"]:
            self.refuse(x.Offer(1, CHUNK, [(bad, 5)]), x.INVALID)

    def test_bad_chunk_size_or_no_files_is_invalid(self):
        self.refuse(x.Offer(1, 100, [("a", 1)]), x.INVALID)
        self.refuse(x.Offer(1, x.MAX_CHUNK + 1, [("a", 1)]), x.INVALID)
        self.refuse(x.Offer(1, CHUNK, []), x.INVALID)

    def test_limits_are_policy_refusals(self):
        small = x.Limits(max_files=2, max_total_bytes=1000, max_file_bytes=600)
        self.refuse(x.Offer(1, CHUNK, [("a", 1), ("b", 1), ("c", 1)]), x.POLICY, small)
        self.refuse(x.Offer(1, CHUNK, [("a", 700)]), x.POLICY, small)
        self.refuse(x.Offer(1, CHUNK, [("a", 600), ("b", 600)]), x.POLICY, small)
        self.refuse(x.Offer(1, CHUNK, [("A.txt", 1), ("a.TXT", 1)]), x.POLICY)  # same name, other case
        self.refuse(x.Offer(1, CHUNK, [("a", 1), ("a/b", 1)]), x.POLICY)  # file and folder with the same name

    def test_huge_size_is_refused_before_anything_is_allocated(self):
        self.refuse(x.Offer(1, CHUNK, [("a", 2**60)]), x.POLICY)
        self.refuse(x.Offer(1, CHUNK, [("a", 2**64 - 1)]), x.POLICY)

    def test_not_enough_space(self):
        reserve = 64 * 1024 * 1024
        self.refuse(x.Offer(1, CHUNK, [("a", 1000)]), x.NO_SPACE, free=1000 + reserve - 1)
        receiver = x.Receiver(LIMITS)
        acts = receiver.on_message(x.Offer(1, CHUNK, [("a", 1000)]), 1000 + reserve)
        self.assertEqual(acts[0][0], "AskUser")

    def test_message_before_offer_is_a_violation(self):
        receiver = x.Receiver(LIMITS)
        self.assertEqual(receiver.on_message(x.Chunk(5, 0, 0, b"x"), 10**12),
                         [("Send", x.Cancel(5, x.PROTOCOL)), ("Aborted", x.PROTOCOL)])


class ViolationTests(unittest.TestCase):
    def started(self, accept=True):
        files = [("f.bin", sample(9, CHUNK * 2 + 10)), ("g.bin", sample(4, 20))]
        sender, receiver, sources = new_pair(files)
        disk, log, to_sender = Disk(), [], []
        disk.apply(receiver, receiver.on_message(sender.offer(), 10**12), to_sender, log)
        if accept:
            disk.apply(receiver, receiver.accept(True, []), to_sender, log)
        return sender, receiver, files, disk

    def assert_aborted_with_cancel(self, acts, receiver):
        self.assertIn(("Send", x.Cancel(7, x.PROTOCOL)), acts)
        self.assertIn(("Aborted", x.PROTOCOL), acts)
        self.assertEqual(receiver.state, x.ABORTED)

    def test_chunk_before_accept(self):
        _, receiver, files, _ = self.started(accept=False)
        acts = receiver.on_message(x.Chunk(7, 0, 0, files[0][1][:CHUNK]), 10**12)
        self.assert_aborted_with_cancel(acts, receiver)

    def test_wrong_chunk_length(self):
        _, receiver, files, _ = self.started()
        acts = receiver.on_message(x.Chunk(7, 0, 0, files[0][1][:CHUNK - 1]), 10**12)
        self.assert_aborted_with_cancel(acts, receiver)

    def test_last_chunk_must_have_the_exact_remainder(self):
        _, receiver, files, _ = self.started()
        acts = receiver.on_message(x.Chunk(7, 0, 2, bytes(11)), 10**12)
        self.assert_aborted_with_cancel(acts, receiver)
        _, receiver, files, _ = self.started()
        acts = receiver.on_message(x.Chunk(7, 0, 2, files[0][1][CHUNK * 2:]), 10**12)
        self.assertEqual([a[0] for a in acts], ["Write"])

    def test_index_out_of_range(self):
        for msg in [x.Chunk(7, 0, 3, b"x"), x.Chunk(7, 2, 0, b"x"), x.FileEnd(7, 2, bytes(32))]:
            _, receiver, _, _ = self.started()
            self.assert_aborted_with_cancel(receiver.on_message(msg, 10**12), receiver)

    def test_wrong_transfer_id(self):
        _, receiver, files, _ = self.started()
        acts = receiver.on_message(x.Chunk(8, 0, 0, files[0][1][:CHUNK]), 10**12)
        self.assertIn(("Send", x.Cancel(7, x.PROTOCOL)), acts)
        self.assertEqual(receiver.state, x.ABORTED)

    def test_file_end_twice(self):
        _, receiver, _, _ = self.started()
        self.assertEqual(receiver.on_message(x.FileEnd(7, 0, bytes(32)), 10**12), [])
        self.assert_aborted_with_cancel(receiver.on_message(x.FileEnd(7, 0, bytes(32)), 10**12), receiver)

    def test_unexpected_message_kinds(self):
        for msg in [x.Offer(7, CHUNK, [("z", 1)]), x.Accept(7), x.Want(7, 0, bytes(1)), x.FileResult(7, 0, True)]:
            _, receiver, _, _ = self.started()
            self.assert_aborted_with_cancel(receiver.on_message(msg, 10**12), receiver)

    def test_chunk_after_file_is_complete_and_ended(self):
        sender, receiver, files, disk = self.started()
        data = files[1][1]
        receiver.on_message(x.Chunk(7, 1, 0, data), 10**12)
        receiver.on_message(x.FileEnd(7, 1, test_hash(data)), 10**12)  # now Hashing
        acts = receiver.on_message(x.Chunk(7, 1, 0, data), 10**12)
        self.assert_aborted_with_cancel(acts, receiver)

    def test_file_hash_called_in_a_wrong_state_does_nothing(self):
        _, receiver, _, _ = self.started()
        self.assertEqual(receiver.file_hash(0, bytes(32)), [])
        self.assertEqual(receiver.file_hash(9, bytes(32)), [])
        self.assertEqual(receiver.state, x.RECEIVING)

    def test_sender_cancel_deletes_partials(self):
        _, receiver, files, disk = self.started()
        receiver.on_message(x.Chunk(7, 0, 0, files[0][1][:CHUNK]), 10**12)
        acts = receiver.on_message(x.Cancel(7, x.USER_CANCELLED), 10**12)
        self.assertEqual(acts, [("DeletePartial", 0, ["f.bin"]), ("DeletePartial", 1, ["g.bin"]),
                                ("Aborted", x.USER_CANCELLED)])
        self.assertEqual(receiver.state, x.ABORTED)

    def test_receiver_cancel_tells_the_sender_and_deletes_partials(self):
        _, receiver, _, _ = self.started()
        acts = receiver.cancel()
        self.assertEqual(acts[0], ("Send", x.Cancel(7, x.USER_CANCELLED)))
        self.assertIn(("DeletePartial", 0, ["f.bin"]), acts)
        self.assertEqual(acts[-1], ("Aborted", x.USER_CANCELLED))
        self.assertEqual(receiver.cancel(), [])

    def test_cancel_while_offered_is_a_decline(self):
        _, receiver, _, _ = self.started(accept=False)
        self.assertEqual(receiver.cancel(), [("Send", x.Reject(7, x.DECLINED)), ("Aborted", x.DECLINED)])

    def test_verified_files_are_not_deleted_on_cancel(self):
        _, receiver, files, _ = self.started()
        data = files[1][1]
        receiver.on_message(x.Chunk(7, 1, 0, data), 10**12)
        receiver.on_message(x.FileEnd(7, 1, test_hash(data)), 10**12)
        receiver.file_hash(1, test_hash(data))
        acts = receiver.cancel()
        self.assertIn(("DeletePartial", 0, ["f.bin"]), acts)
        self.assertNotIn(("DeletePartial", 1, ["g.bin"]), acts)

    def test_connection_lost_keeps_partials(self):
        _, receiver, _, _ = self.started()
        self.assertEqual(receiver.connection_lost(), [("Aborted", x.FAILED)])
        self.assertEqual(receiver.state, x.ABORTED)
        self.assertEqual(receiver.connection_lost(), [])


class SenderTests(unittest.TestCase):
    def test_new_refuses_bad_input(self):
        for args, kind in [((1, 100, [("a", 1)]), "BadChunkSize"), ((1, CHUNK, []), "BadFileCount"),
                           ((1, CHUNK, [("../a", 1)]), "BadPath"), ((1, CHUNK, [("/a", 1)]), "BadPath")]:
            with self.assertRaises(x.XferError) as c:
                x.Sender(*args)
            self.assertEqual(c.exception.kind, kind)

    def accepted(self, specs):
        sender = x.Sender(7, CHUNK, specs)
        sender.on_message(x.Accept(7))
        return sender

    def test_no_work_before_accept_or_want(self):
        sender = x.Sender(7, CHUNK, [("a", CHUNK * 2)])
        self.assertIsNone(sender.next_work())
        sender.on_message(x.Accept(7))
        self.assertIsNone(sender.next_work())

    def test_work_order_reads_then_hash(self):
        sender = self.accepted([("a", CHUNK * 2 + 5), ("b", 0)])
        sender.on_message(x.Want(7, 1, b""))
        sender.on_message(x.Want(7, 0, bytes([0])))
        work = []
        while True:
            w = sender.next_work()
            if w is None:
                break
            work.append(w)
        self.assertEqual(work, [("Read", 0, 0, 0, CHUNK), ("Read", 0, 1, CHUNK, CHUNK), ("Read", 0, 2, CHUNK * 2, 5),
                                ("Hash", 0), ("Hash", 1)])

    def test_resume_map_skips_chunks(self):
        sender = self.accepted([("a", CHUNK * 3)])
        sender.on_message(x.Want(7, 0, bytes([0b101])))
        self.assertEqual(sender.next_work(), ("Read", 0, 1, CHUNK, CHUNK))
        self.assertEqual(sender.next_work(), ("Hash", 0))
        self.assertIsNone(sender.next_work())

    def test_chunk_and_hash_checks(self):
        sender = self.accepted([("a", CHUNK + 3)])
        sender.on_message(x.Want(7, 0, bytes([0])))
        with self.assertRaises(x.XferError):
            sender.chunk(0, 0, bytes(CHUNK - 1))
        with self.assertRaises(x.XferError):
            sender.chunk(0, 2, bytes(3))
        with self.assertRaises(x.XferError):
            sender.chunk(1, 0, bytes(CHUNK))
        self.assertEqual(sender.chunk(0, 1, b"abc").data, b"abc")
        with self.assertRaises(x.XferError):
            sender.file_hash(0, bytes(32))  # the hash was not asked for yet
        sender.next_work(), sender.next_work(), sender.next_work()
        with self.assertRaises(x.XferError):
            sender.file_hash(0, bytes(31))
        self.assertEqual(sender.file_hash(0, bytes(32)).file_index, 0)
        with self.assertRaises(x.XferError):
            sender.file_hash(0, bytes(32))  # only once

    def test_violations_end_the_transfer(self):
        cases = [
            ("want twice", [x.Want(7, 0, bytes([0])), x.Want(7, 0, bytes([0]))]),
            ("want out of range", [x.Want(7, 5, bytes([0]))]),
            ("want with wrong map length", [x.Want(7, 0, bytes(2))]),
            ("want with stray bits", [x.Want(7, 0, bytes([0b100]))]),
            ("result before the end", [x.FileResult(7, 0, True)]),
            ("accept twice", [x.Accept(7)]),
            ("wrong id", [x.Want(8, 0, bytes([0]))]),
        ]
        for name, msgs in cases:
            sender = self.accepted([("a", CHUNK * 2)])
            acts = []
            for m in msgs:
                acts = sender.on_message(m)
            self.assertIn(("Aborted", x.PROTOCOL), acts, name)
            self.assertEqual(sender.state, x.S_ABORTED, name)
            self.assertIsNone(sender.next_work(), name)

    def test_reject_and_cancel_from_the_receiver(self):
        sender = x.Sender(7, CHUNK, [("a", 1)])
        self.assertEqual(sender.on_message(x.Reject(7, x.NO_SPACE)), [("Rejected", x.NO_SPACE)])
        self.assertEqual(sender.state, x.S_ABORTED)
        sender = self.accepted([("a", 1)])
        self.assertEqual(sender.on_message(x.Cancel(7, x.USER_CANCELLED)), [("Aborted", x.USER_CANCELLED)])

    def test_sender_cancel_and_connection_lost(self):
        sender = self.accepted([("a", 1)])
        self.assertEqual(sender.cancel(), [("Send", x.Cancel(7, x.USER_CANCELLED)), ("Aborted", x.USER_CANCELLED)])
        self.assertEqual(sender.cancel(), [])
        sender = self.accepted([("a", 1)])
        self.assertEqual(sender.connection_lost(), [("Aborted", x.FAILED)])


if __name__ == "__main__":
    unittest.main()
