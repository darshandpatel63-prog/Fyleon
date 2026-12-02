# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the pairing QR content (shared/identity/src/qr.rs, docs/v2/05).

Independent check: Base32 comes from Python's standard library, not from a copy of the Rust code.
Layout: version u8 | inviter 16 | expires_at u64 BE | scope u16 BE | secret_len u8 | secret
        | hint_count u8 | (hint_len u8 | hint ASCII)*
Text form: "RLD1:" + Base32 (RFC 4648, upper case, no padding).
"""
import base64
import struct

PREFIX = "RLD1:"
VERSION = 1
MAX_HINTS = 4
MAX_HINT_LEN = 64
MIN_SECRET = 16
MAX_SECRET = 64
MAX_INVITE_TTL = 300
SKEW = 30


class QrError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def _validate(inviter, secret, hints):
    if len(inviter) != 16:
        raise QrError("BadInviter")
    if not (MIN_SECRET <= len(secret) <= MAX_SECRET):
        raise QrError("BadSecretLength")
    if len(hints) > MAX_HINTS:
        raise QrError("TooManyHints")
    for h in hints:
        raw = h.encode("ascii") if h.isascii() else b"\x00"
        if not (1 <= len(raw) <= MAX_HINT_LEN) or not all(0x21 <= b <= 0x7E for b in raw):
            raise QrError("BadHint")


def b32_encode(data):
    return base64.b32encode(data).decode("ascii").rstrip("=")


def b32_decode(text):
    if not text or any(c not in "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567" for c in text.upper()):
        if text == "":
            return b""
        return None
    pad = (-len(text)) % 8
    try:
        data = base64.b32decode(text.upper() + "=" * pad)
    except Exception:
        return None
    # canonical form only: re-encoding must give the same text
    if b32_encode(data) != text.upper():
        return None
    return data


def encode(inviter, secret, expires_at, scope, hints):
    _validate(inviter, secret, hints)
    out = bytes([VERSION]) + inviter + struct.pack(">Q", expires_at) + struct.pack(">H", scope)
    out += bytes([len(secret)]) + secret + bytes([len(hints)])
    for h in hints:
        raw = h.encode("ascii")
        out += bytes([len(raw)]) + raw
    return PREFIX + b32_encode(out)


def decode(text):
    if not text.startswith(PREFIX):
        raise QrError("BadPrefix")
    data = b32_decode(text[len(PREFIX):])
    if data is None:
        raise QrError("BadEncoding")
    pos = 0

    def take(n):
        nonlocal pos
        if pos + n > len(data):
            raise QrError("Truncated")
        chunk = data[pos:pos + n]
        pos += n
        return chunk

    if take(1)[0] != VERSION:
        raise QrError("UnsupportedVersion")
    inviter = take(16)
    expires_at = struct.unpack(">Q", take(8))[0]
    scope = struct.unpack(">H", take(2))[0]
    slen = take(1)[0]
    if not (MIN_SECRET <= slen <= MAX_SECRET):
        raise QrError("BadSecretLength")
    secret = take(slen)
    count = take(1)[0]
    if count > MAX_HINTS:
        raise QrError("TooManyHints")
    hints = []
    for _ in range(count):
        hlen = take(1)[0]
        if not (1 <= hlen <= MAX_HINT_LEN):
            raise QrError("BadHint")
        raw = take(hlen)
        if not all(0x21 <= b <= 0x7E for b in raw):
            raise QrError("BadHint")
        hints.append(raw.decode("ascii"))
    if pos != len(data):
        raise QrError("TrailingBytes")
    return dict(inviter=inviter, secret=secret, expires_at=expires_at, scope=scope, hints=hints)


def check_time(expires_at, now):
    if now > expires_at + SKEW:
        raise QrError("Expired")
    if expires_at > now + MAX_INVITE_TTL + SKEW:
        raise QrError("TooFarInFuture")
