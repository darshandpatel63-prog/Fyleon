# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of shared/xfer: the wire messages and the two state machines (sender and receiver)
of one file transfer (docs/v3/31). Built on the rules in transfer_model.py (shared/transfer).

Pure logic: no files, no network, no hashing. The platform reads and writes files and supplies hashes.
Development tool only, never shipped.

Wire message = kind u8 | transfer_id u64 | body (all numbers big endian):
  1 Offer       chunk_size u32 | file_count u16 | per file: path_len u16, path (UTF-8), size u64
  2 Accept      (nothing)
  3 Reject      reason u8
  4 Want        file_index u32 | map_len u32 | map
  5 Chunk       file_index u32 | chunk_index u32 | data_len u32 | data
  6 FileEnd     file_index u32 | hash 32 bytes
  7 FileResult  file_index u32 | ok u8 (0 or 1)
  8 Cancel      reason u8
"""
import struct
from collections import namedtuple

import transfer_model as t

MIN_CHUNK = 16 * 1024
MAX_CHUNK = 1024 * 1024
DEFAULT_CHUNK = 256 * 1024
MAX_FILES = 10000
MAX_MAP_BYTES = 1024 * 1024

USER_CANCELLED = 0
DECLINED = 1
POLICY = 2
INVALID = 3
BUSY = 4
NO_SPACE = 5
PROTOCOL = 6
FAILED = 7
MAX_REASON = 7


class XferError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


class Refuse(Exception):
    """An offer that the receiver refuses; `reason` is one of the reason codes above."""

    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


Offer = namedtuple("Offer", "transfer_id chunk_size files")  # files: list of (path str, size int)
Accept = namedtuple("Accept", "transfer_id")
Reject = namedtuple("Reject", "transfer_id reason")
Want = namedtuple("Want", "transfer_id file_index map")
Chunk = namedtuple("Chunk", "transfer_id file_index chunk_index data")
FileEnd = namedtuple("FileEnd", "transfer_id file_index hash")
FileResult = namedtuple("FileResult", "transfer_id file_index ok")
Cancel = namedtuple("Cancel", "transfer_id reason")


def encode(msg):
    tid = struct.pack(">Q", msg.transfer_id)
    if isinstance(msg, Offer):
        if msg.chunk_size < MIN_CHUNK or msg.chunk_size > MAX_CHUNK:
            raise XferError("BadChunkSize")
        if not msg.files or len(msg.files) > MAX_FILES:
            raise XferError("BadFileCount")
        out = bytes([1]) + tid + struct.pack(">IH", msg.chunk_size, len(msg.files))
        for path, size in msg.files:
            raw = path.encode("utf-8")
            if not raw or len(raw) > t.MAX_PATH_BYTES:
                raise XferError("InvalidField")
            out += struct.pack(">H", len(raw)) + raw + struct.pack(">Q", size)
        return out
    if isinstance(msg, Accept):
        return bytes([2]) + tid
    if isinstance(msg, Reject):
        _check_reason(msg.reason)
        return bytes([3]) + tid + bytes([msg.reason])
    if isinstance(msg, Want):
        if len(msg.map) > MAX_MAP_BYTES:
            raise XferError("TooLarge")
        return bytes([4]) + tid + struct.pack(">II", msg.file_index, len(msg.map)) + msg.map
    if isinstance(msg, Chunk):
        if not msg.data or len(msg.data) > MAX_CHUNK:
            raise XferError("TooLarge")
        return bytes([5]) + tid + struct.pack(">III", msg.file_index, msg.chunk_index, len(msg.data)) + msg.data
    if isinstance(msg, FileEnd):
        if len(msg.hash) != 32:
            raise XferError("InvalidField")
        return bytes([6]) + tid + struct.pack(">I", msg.file_index) + msg.hash
    if isinstance(msg, FileResult):
        return bytes([7]) + tid + struct.pack(">IB", msg.file_index, 1 if msg.ok else 0)
    if isinstance(msg, Cancel):
        _check_reason(msg.reason)
        return bytes([8]) + tid + bytes([msg.reason])
    raise XferError("InvalidField")


def _check_reason(reason):
    if reason < 0 or reason > MAX_REASON:
        raise XferError("InvalidField")


class _Reader:
    def __init__(self, buf):
        self.buf, self.pos = buf, 0

    def take(self, n):
        if self.pos + n > len(self.buf):
            raise XferError("Truncated")
        out = self.buf[self.pos:self.pos + n]
        self.pos += n
        return out

    def u8(self):
        return self.take(1)[0]

    def u16(self):
        return struct.unpack(">H", self.take(2))[0]

    def u32(self):
        return struct.unpack(">I", self.take(4))[0]

    def u64(self):
        return struct.unpack(">Q", self.take(8))[0]

    def finished(self):
        return self.pos == len(self.buf)


def decode(data):
    r = _Reader(bytes(data))
    kind = r.u8()
    if kind < 1 or kind > 8:
        raise XferError("UnknownKind")
    tid = r.u64()
    if kind == 1:
        chunk_size = r.u32()
        if chunk_size < MIN_CHUNK or chunk_size > MAX_CHUNK:
            raise XferError("BadChunkSize")
        count = r.u16()
        if count == 0 or count > MAX_FILES:
            raise XferError("BadFileCount")
        files = []
        for _ in range(count):
            plen = r.u16()
            if plen == 0 or plen > t.MAX_PATH_BYTES:
                raise XferError("InvalidField")
            try:
                path = r.take(plen).decode("utf-8")
            except UnicodeDecodeError:
                raise XferError("InvalidField")
            files.append((path, r.u64()))
        msg = Offer(tid, chunk_size, files)
    elif kind == 2:
        msg = Accept(tid)
    elif kind == 3:
        reason = r.u8()
        _check_reason(reason)
        msg = Reject(tid, reason)
    elif kind == 4:
        fi = r.u32()
        mlen = r.u32()
        if mlen > MAX_MAP_BYTES:
            raise XferError("TooLarge")
        msg = Want(tid, fi, r.take(mlen))
    elif kind == 5:
        fi = r.u32()
        ci = r.u32()
        dlen = r.u32()
        if dlen == 0 or dlen > MAX_CHUNK:
            raise XferError("TooLarge")
        msg = Chunk(tid, fi, ci, r.take(dlen))
    elif kind == 6:
        fi = r.u32()
        msg = FileEnd(tid, fi, r.take(32))
    elif kind == 7:
        fi = r.u32()
        ok = r.u8()
        if ok > 1:
            raise XferError("InvalidField")
        msg = FileResult(tid, fi, ok == 1)
    else:
        reason = r.u8()
        _check_reason(reason)
        msg = Cancel(tid, reason)
    if not r.finished():
        raise XferError("TrailingBytes")
    return msg


# ---------------------------------------------------------------- receiver

Limits = namedtuple("Limits", "max_files max_total_bytes max_file_bytes")
OfferSummary = namedtuple("OfferSummary", "transfer_id file_count total_bytes names risks")

IDLE, OFFERED, RECEIVING, FINISHED, ABORTED = "Idle", "Offered", "Receiving", "Finished", "Aborted"
PENDING, HASHING, VERIFIED, FILE_FAILED = "Pending", "Hashing", "Verified", "Failed"


def summary_has_executable(s):
    return "Executable" in s.risks


class _RecvFile:
    def __init__(self, path, size, chunks):
        self.path, self.size, self.chunks = path, size, chunks
        self.map = t.ChunkMap(chunks)
        self.expected = None
        self.status = PENDING


class Receiver:
    """One Receiver handles exactly one transfer. Actions are tuples:
    ("Send", msg) ("AskUser", summary) ("CreatePartial", idx, path, size, resume) ("Write", idx, offset, data)
    ("ComputeHash", idx) ("Finalize", idx, path) ("DeletePartial", idx, path) ("Finished", verified, failed)
    ("Aborted", reason)"""

    def __init__(self, limits):
        self.limits = limits
        self.state = IDLE
        self.transfer_id = 0
        self.chunk_size = 0
        self.files = []
        self.summary = None

    def chunk_map_bytes(self, idx):
        if idx < 0 or idx >= len(self.files):
            return None
        return self.files[idx].map.to_bytes()

    def on_message(self, msg, free_space):
        if self.state in (FINISHED, ABORTED):
            return []
        if self.state == IDLE:
            if isinstance(msg, Offer):
                return self._on_offer(msg, free_space)
            self.transfer_id = msg.transfer_id
            return self._end(PROTOCOL, True)
        if msg.transfer_id != self.transfer_id:
            return self._end(PROTOCOL, True)
        if isinstance(msg, Cancel):
            return self._end(msg.reason, False)
        if self.state == OFFERED:
            return self._end(PROTOCOL, True)
        if isinstance(msg, Chunk):
            return self._on_chunk(msg)
        if isinstance(msg, FileEnd):
            return self._on_file_end(msg)
        return self._end(PROTOCOL, True)

    def _check_offer(self, msg, free_space):
        """Returns (files, summary) or raises Refuse(reason code)."""
        if msg.chunk_size < MIN_CHUNK or msg.chunk_size > MAX_CHUNK or not msg.files:
            raise Refuse(INVALID)
        paths, entries = [], []
        for path, size in msg.files:
            try:
                comps = t.sanitize_path(path)
            except t.TransferError:
                raise Refuse(INVALID)
            paths.append(comps)
            entries.append((comps, size))
        try:
            t.validate_manifest(entries, self.limits.max_files, self.limits.max_total_bytes, self.limits.max_file_bytes)
        except t.TransferError:
            raise Refuse(POLICY)
        total = sum(size for _, size in msg.files)
        try:
            t.check_space(free_space, total)
        except t.TransferError:
            raise Refuse(NO_SPACE)
        # Only now (sizes are bounded) are the chunk maps allocated.
        files, risks = [], []
        for comps, size in entries:
            files.append(_RecvFile(comps, size, t.chunk_count(size, msg.chunk_size)))
            risks.append(t.file_risk(comps[-1]))
        summary = OfferSummary(msg.transfer_id, len(files), total, [p for p, _ in msg.files], risks)
        return files, summary

    def _on_offer(self, msg, free_space):
        self.transfer_id = msg.transfer_id
        try:
            files, summary = self._check_offer(msg, free_space)
        except Refuse as e:
            self.state = ABORTED
            return [("Send", Reject(self.transfer_id, e.reason)), ("Aborted", e.reason)]
        self.chunk_size = msg.chunk_size
        self.files = files
        self.summary = summary
        self.state = OFFERED
        return [("AskUser", summary)]

    def accept(self, confirm_risky, resume):
        """resume: list (one entry per file) of None or the saved chunk map bytes of an earlier attempt."""
        if self.state != OFFERED:
            raise XferError("WrongState")
        if summary_has_executable(self.summary) and not confirm_risky:
            raise XferError("NeedsConfirm")
        self.state = RECEIVING
        actions = [("Send", Accept(self.transfer_id))]
        for i, f in enumerate(self.files):
            resumed = False
            if i < len(resume) and resume[i] is not None:
                try:
                    f.map = t.ChunkMap.from_bytes(f.chunks, resume[i])
                    resumed = True
                except t.TransferError:
                    actions.append(("DeletePartial", i, f.path))
            actions.append(("CreatePartial", i, f.path, f.size, resumed))
            actions.append(("Send", Want(self.transfer_id, i, f.map.to_bytes())))
        return actions

    def decline(self):
        if self.state != OFFERED:
            return []
        self.state = ABORTED
        return [("Send", Reject(self.transfer_id, DECLINED)), ("Aborted", DECLINED)]

    def cancel(self):
        if self.state == OFFERED:
            return self.decline()
        if self.state == RECEIVING:
            return self._end(USER_CANCELLED, True)
        return []

    def connection_lost(self):
        """Partial files stay on disk so that the transfer can be resumed."""
        if self.state in (OFFERED, RECEIVING):
            self.state = ABORTED
            return [("Aborted", FAILED)]
        return []

    def _on_chunk(self, msg):
        fi = msg.file_index
        if fi >= len(self.files):
            return self._end(PROTOCOL, True)
        f = self.files[fi]
        ci = msg.chunk_index
        if f.status != PENDING or ci >= f.chunks:
            return self._end(PROTOCOL, True)
        expected = self.chunk_size if ci + 1 < f.chunks else f.size - ci * self.chunk_size
        if len(msg.data) != expected:
            return self._end(PROTOCOL, True)
        actions = []
        if f.map.mark(ci):
            actions.append(("Write", fi, ci * self.chunk_size, msg.data))
        self._maybe_hash(fi, actions)
        return actions

    def _on_file_end(self, msg):
        fi = msg.file_index
        if fi >= len(self.files):
            return self._end(PROTOCOL, True)
        f = self.files[fi]
        if f.status != PENDING or f.expected is not None:
            return self._end(PROTOCOL, True)
        f.expected = bytes(msg.hash)
        actions = []
        self._maybe_hash(fi, actions)
        return actions

    def _maybe_hash(self, fi, actions):
        f = self.files[fi]
        if f.status == PENDING and f.expected is not None and f.map.is_complete():
            f.status = HASHING
            actions.append(("ComputeHash", fi))

    def file_hash(self, idx, actual):
        if self.state != RECEIVING or idx < 0 or idx >= len(self.files) or self.files[idx].status != HASHING:
            return []
        f = self.files[idx]
        try:
            t.finish(f.map, f.expected, bytes(actual))
            ok = True
        except t.TransferError:
            ok = False
        actions = []
        if ok:
            f.status = VERIFIED
            actions.append(("Finalize", idx, f.path))
        else:
            f.status = FILE_FAILED
            actions.append(("DeletePartial", idx, f.path))
        actions.append(("Send", FileResult(self.transfer_id, idx, ok)))
        if all(x.status in (VERIFIED, FILE_FAILED) for x in self.files):
            self.state = FINISHED
            verified = sum(1 for x in self.files if x.status == VERIFIED)
            actions.append(("Finished", verified, len(self.files) - verified))
        return actions

    def _end(self, reason, tell_sender):
        actions = []
        if tell_sender:
            actions.append(("Send", Cancel(self.transfer_id, reason)))
        if self.state == RECEIVING:
            for i, f in enumerate(self.files):
                if f.status in (PENDING, HASHING):
                    actions.append(("DeletePartial", i, f.path))
        self.state = ABORTED
        actions.append(("Aborted", reason))
        return actions


# ---------------------------------------------------------------- sender

S_OFFERED, S_SENDING, S_FINISHED, S_ABORTED = "Offered", "Sending", "Finished", "Aborted"


class _SendFile:
    def __init__(self, size, chunks):
        self.size, self.chunks = size, chunks
        self.wanted = False
        self.todo = []          # chunk indexes still to read, last element = next one
        self.hash_asked = False
        self.end_sent = False
        self.result = None


class Sender:
    """Actions: ("Send", msg) ("Rejected", reason) ("Aborted", reason) ("FileDone", idx, ok) ("Finished", ok, failed)
    Work for the platform: ("Read", idx, chunk_index, offset, length) and ("Hash", idx)."""

    def __init__(self, transfer_id, chunk_size, files):
        if chunk_size < MIN_CHUNK or chunk_size > MAX_CHUNK:
            raise XferError("BadChunkSize")
        if not files or len(files) > MAX_FILES:
            raise XferError("BadFileCount")
        self.transfer_id, self.chunk_size = transfer_id, chunk_size
        self.specs = list(files)
        self.files = []
        for path, size in files:
            try:
                t.sanitize_path(path)
            except t.TransferError:
                raise XferError("BadPath")
            self.files.append(_SendFile(size, t.chunk_count(size, chunk_size)))
        self.state = S_OFFERED

    def offer(self):
        return Offer(self.transfer_id, self.chunk_size, list(self.specs))

    def on_message(self, msg):
        if self.state in (S_FINISHED, S_ABORTED):
            return []
        if msg.transfer_id != self.transfer_id:
            return self._end(PROTOCOL, True)
        if isinstance(msg, Cancel):
            return self._end(msg.reason, False)
        if self.state == S_OFFERED:
            if isinstance(msg, Accept):
                self.state = S_SENDING
                return []
            if isinstance(msg, Reject):
                self.state = S_ABORTED
                return [("Rejected", msg.reason)]
            return self._end(PROTOCOL, True)
        if isinstance(msg, Want):
            return self._on_want(msg)
        if isinstance(msg, FileResult):
            return self._on_result(msg)
        return self._end(PROTOCOL, True)

    def _on_want(self, msg):
        if msg.file_index >= len(self.files):
            return self._end(PROTOCOL, True)
        f = self.files[msg.file_index]
        if f.wanted:
            return self._end(PROTOCOL, True)
        try:
            m = t.ChunkMap.from_bytes(f.chunks, msg.map)
        except t.TransferError:
            return self._end(PROTOCOL, True)
        f.todo = list(reversed(m.missing()))
        f.wanted = True
        return []

    def _on_result(self, msg):
        if msg.file_index >= len(self.files):
            return self._end(PROTOCOL, True)
        f = self.files[msg.file_index]
        if not f.end_sent or f.result is not None:
            return self._end(PROTOCOL, True)
        f.result = msg.ok
        actions = [("FileDone", msg.file_index, msg.ok)]
        if all(x.result is not None for x in self.files):
            self.state = S_FINISHED
            ok = sum(1 for x in self.files if x.result)
            actions.append(("Finished", ok, len(self.files) - ok))
        return actions

    def next_work(self):
        if self.state != S_SENDING:
            return None
        for i, f in enumerate(self.files):
            if not f.wanted:
                continue
            if f.todo:
                ci = f.todo.pop()
                offset = ci * self.chunk_size
                length = min(self.chunk_size, f.size - offset)
                return ("Read", i, ci, offset, length)
            if not f.hash_asked:
                f.hash_asked = True
                return ("Hash", i)
        return None

    def chunk(self, idx, chunk_index, data):
        if self.state != S_SENDING or idx >= len(self.files) or not self.files[idx].wanted:
            raise XferError("WrongState")
        f = self.files[idx]
        if chunk_index >= f.chunks:
            raise XferError("OutOfRange")
        expected = self.chunk_size if chunk_index + 1 < f.chunks else f.size - chunk_index * self.chunk_size
        if len(data) != expected:
            raise XferError("BadLength")
        return Chunk(self.transfer_id, idx, chunk_index, bytes(data))

    def file_hash(self, idx, hash32):
        if self.state != S_SENDING or idx >= len(self.files):
            raise XferError("WrongState")
        f = self.files[idx]
        if not f.hash_asked or f.end_sent:
            raise XferError("WrongState")
        if len(hash32) != 32:
            raise XferError("InvalidField")
        f.end_sent = True
        return FileEnd(self.transfer_id, idx, bytes(hash32))

    def cancel(self):
        if self.state in (S_OFFERED, S_SENDING):
            return self._end(USER_CANCELLED, True)
        return []

    def connection_lost(self):
        if self.state in (S_OFFERED, S_SENDING):
            self.state = S_ABORTED
            return [("Aborted", FAILED)]
        return []

    def _end(self, reason, tell_peer):
        actions = []
        if tell_peer:
            actions.append(("Send", Cancel(self.transfer_id, reason)))
        self.state = S_ABORTED
        actions.append(("Aborted", reason))
        return actions
