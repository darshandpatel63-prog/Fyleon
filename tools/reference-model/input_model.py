# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the input packet format (shared/input/src/event.rs, docs/v3/27).

packet = count u8 (1..=64) | event*
event  = 1 key:    code u16 BE (4..=231) | down u8 (0 or 1)
         2 move:   dx i16 BE | dy i16 BE      (-32768 is refused)
         3 abs:    x u16 BE | y u16 BE
         4 button: button u8 (1..=5) | down u8 (0 or 1)
         5 wheel:  dx i16 BE | dy i16 BE      (-32768 is refused)
         6 text:   len u8 (1..=64) | UTF-8 bytes without control characters
"""
import struct

MAX_EVENTS = 64
MAX_TEXT = 64


class InputError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def _check(event):
    kind = event[0]
    if kind == "key" and not (4 <= event[1] <= 231):
        raise InputError("BadKey")
    if kind in ("move", "wheel") and -32768 in (event[1], event[2]):
        raise InputError("BadValue")
    if kind == "button" and not (1 <= event[1] <= 5):
        raise InputError("BadButton")
    if kind == "text":
        raw = event[1].encode("utf-8")
        if not raw or len(raw) > MAX_TEXT or any(ord(c) < 32 or 127 <= ord(c) < 160 for c in event[1]):
            raise InputError("BadText")


def encode_packet(events):
    if not events:
        raise InputError("Empty")
    if len(events) > MAX_EVENTS:
        raise InputError("TooMany")
    out = bytes([len(events)])
    for e in events:
        _check(e)
        kind = e[0]
        if kind == "key":
            out += bytes([1]) + struct.pack(">H", e[1]) + bytes([1 if e[2] else 0])
        elif kind == "move":
            out += bytes([2]) + struct.pack(">hh", e[1], e[2])
        elif kind == "abs":
            out += bytes([3]) + struct.pack(">HH", e[1], e[2])
        elif kind == "button":
            out += bytes([4, e[1], 1 if e[2] else 0])
        elif kind == "wheel":
            out += bytes([5]) + struct.pack(">hh", e[1], e[2])
        elif kind == "text":
            raw = e[1].encode("utf-8")
            out += bytes([6, len(raw)]) + raw
    return out


def rate_allow_sequence(capacity, refill_per_sec, steps):
    """Token bucket in milli-tokens. steps = [(now_ms, n)], returns the list of booleans."""
    cap = capacity * 1000
    tokens = cap
    last = 0
    out = []
    for now, n in steps:
        elapsed = max(now - last, 0)
        if now > last:
            last = now
        tokens = min(tokens + elapsed * refill_per_sec, cap)
        need = n * 1000
        if tokens >= need:
            tokens -= need
            out.append(True)
        else:
            out.append(False)
    return out
