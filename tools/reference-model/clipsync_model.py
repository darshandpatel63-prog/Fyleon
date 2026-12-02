# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of shared/clipsync: the clipboard messages between two paired devices and the
per-peer session (docs/v3/32). Built on the rules in clipboard_model.py (shared/clipboard).

Pure logic: no operating-system clipboard, no network, no clock (time is passed in).
Development tool only, never shipped.

Wire message = kind u8 | seq u64 | body (big endian):
  1 Push   item_kind u8 (0 Text, 1 RichText, 2 Image, 3 FileList) | data_len u32 | data
  2 Reply  result u8 (0 Stored, 1 NotAllowed, 2 TooLarge, 3 BadData, 4 TooFast)
A sensitive item has no wire form at all: it is never sent.
"""
import struct
from collections import namedtuple

import clipboard_model as c

KIND_CODE = {"Text": 0, "RichText": 1, "Image": 2, "FileList": 3}
KIND_NAME = {v: k for k, v in KIND_CODE.items()}
MAX_DATA = c.MAX_SYNC["Image"]

STORED, NOT_ALLOWED, TOO_LARGE, BAD_DATA, TOO_FAST = 0, 1, 2, 3, 4
MAX_RESULT = 4

MAX_PENDING = 16
RATE_WINDOW_SECS = 10
RATE_MAX_ITEMS = 10


class ClipSyncError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


Push = namedtuple("Push", "seq kind data")
Reply = namedtuple("Reply", "seq result")


def is_text(kind):
    return kind in ("Text", "RichText")


def payload_ok(kind, data):
    """Not empty, and text kinds must be valid UTF-8."""
    if not data:
        return False
    if is_text(kind):
        try:
            data.decode("utf-8")
        except UnicodeDecodeError:
            return False
    return True


def encode(msg):
    seq = struct.pack(">Q", msg.seq)
    if isinstance(msg, Push):
        if not msg.data:
            raise ClipSyncError("EmptyData")
        if len(msg.data) > MAX_DATA:
            raise ClipSyncError("TooLarge")
        if not payload_ok(msg.kind, msg.data):
            raise ClipSyncError("InvalidUtf8")
        return bytes([1]) + seq + bytes([KIND_CODE[msg.kind]]) + struct.pack(">I", len(msg.data)) + msg.data
    if isinstance(msg, Reply):
        if msg.result < 0 or msg.result > MAX_RESULT:
            raise ClipSyncError("UnknownResult")
        return bytes([2]) + seq + bytes([msg.result])
    raise ClipSyncError("UnknownKind")


class _Reader:
    def __init__(self, buf):
        self.buf, self.pos = buf, 0

    def take(self, n):
        if self.pos + n > len(self.buf):
            raise ClipSyncError("Truncated")
        out = self.buf[self.pos:self.pos + n]
        self.pos += n
        return out


def decode(data):
    r = _Reader(bytes(data))
    kind = r.take(1)[0]
    if kind not in (1, 2):
        raise ClipSyncError("UnknownKind")
    seq = struct.unpack(">Q", r.take(8))[0]
    if kind == 1:
        code = r.take(1)[0]
        if code not in KIND_NAME:
            raise ClipSyncError("UnknownItemKind")
        n = struct.unpack(">I", r.take(4))[0]
        if n == 0:
            raise ClipSyncError("EmptyData")
        if n > MAX_DATA:
            raise ClipSyncError("TooLarge")
        body = r.take(n)
        if not payload_ok(KIND_NAME[code], body):
            raise ClipSyncError("InvalidUtf8")
        msg = Push(seq, KIND_NAME[code], body)
    else:
        result = r.take(1)[0]
        if result > MAX_RESULT:
            raise ClipSyncError("UnknownResult")
        msg = Reply(seq, result)
    if r.pos != len(r.buf):
        raise ClipSyncError("TrailingBytes")
    return msg


class ClipSession:
    """One session per paired device. Actions are tuples:
    ("Send", msg) ("Received", item_id, kind, apply) ("SuggestFileTransfer", item_id) ("PeerReply", seq, result)"""

    def __init__(self, peer, mode, share_mode):
        self.peer, self.mode, self.share_mode = peer, mode, share_mode
        self.next_seq = 1
        self.pending = []
        self.recent = []

    def local_copy(self, cb, kind, data, sensitive, now):
        item_id = cb.copy(kind, data, sensitive, "Local", now)
        if self.share_mode != "Shared":
            return []
        return self._decide(item_id, kind, data, sensitive, False)

    def send_now(self, cb, item_id, now):
        item = next((i for i in cb.history(now) if i["id"] == item_id), None)
        if item is None:
            raise ClipSyncError("ItemNotFound")
        if item["origin"] == self.peer:
            raise ClipSyncError("BackToOrigin")
        return self._decide(item_id, item["kind"], item["data"], item["sensitive"], True)

    def _decide(self, item_id, kind, data, sensitive, on_purpose):
        d = c.decide_send(self.mode, kind, len(data), sensitive)
        if d == "Blocked:NotAllowed":
            if on_purpose:
                raise ClipSyncError("NotAllowed")
            return []
        if d == "Blocked:Sensitive":
            if on_purpose:
                raise ClipSyncError("Sensitive")
            return []
        if d == "UseFileTransfer":
            return [("SuggestFileTransfer", item_id)]
        if not payload_ok(kind, data):
            if on_purpose:
                raise ClipSyncError("InvalidData")
            return []
        seq = self.next_seq
        self.next_seq += 1
        self.pending.append(seq)
        if len(self.pending) > MAX_PENDING:
            self.pending.pop(0)
        return [("Send", Push(seq, kind, bytes(data)))]

    def on_message(self, cb, msg, now):
        if isinstance(msg, Push):
            return self._on_push(cb, msg, now)
        return self._on_reply(msg)

    def _on_push(self, cb, msg, now):
        d = c.decide_receive(self.mode, msg.kind, len(msg.data))
        if d == "Reject:NotAllowed":
            return [("Send", Reply(msg.seq, NOT_ALLOWED))]
        if d == "Reject:TooLarge":
            return [("Send", Reply(msg.seq, TOO_LARGE))]
        if not payload_ok(msg.kind, msg.data):
            return [("Send", Reply(msg.seq, BAD_DATA))]
        self.recent = [t for t in self.recent if now < t + RATE_WINDOW_SECS]
        if len(self.recent) >= RATE_MAX_ITEMS:
            return [("Send", Reply(msg.seq, TOO_FAST))]
        self.recent.append(now)
        item_id = cb.copy(msg.kind, bytes(msg.data), False, self.peer, now)
        return [("Send", Reply(msg.seq, STORED)), ("Received", item_id, msg.kind, self.share_mode == "Shared")]

    def _on_reply(self, msg):
        if msg.seq not in self.pending:
            return []
        self.pending.remove(msg.seq)
        return [("PeerReply", msg.seq, msg.result)]

    def on_disconnect(self, cb, wipe_from_peer):
        self.pending = []
        self.recent = []
        if wipe_from_peer:
            cb.wipe_from_peer(self.peer)
