# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Executable reference model of the Phase 1 rules (development tool, NOT shipped).

It exists because the assistant's build environment has no Rust compiler.
The model encodes the same rules as shared/protocol, shared/permissions and
shared/identity (docs/v2/05, 06, 14; docs/v3/02, 21) so the rules and the
known-answer test vectors can be verified before the Rust code is compiled in CI.
"""
import hashlib
import struct

# ---------------------------------------------------------------- protocol
PROTOCOL_VERSION = 1
HEADER_LEN = 31
MAX_PAYLOAD = 64 * 1024
MAX_CAPABILITIES = 64


class DecodeError(Exception):
    pass


def encode(session_id, message_id, counter, kind, payload):
    if len(payload) > MAX_PAYLOAD:
        raise ValueError("payload too large")
    return struct.pack(">HQQQBI", PROTOCOL_VERSION, session_id, message_id, counter, kind, len(payload)) + payload


def encode_hello(device_id, caps):
    assert len(device_id) == 16 and len(caps) <= MAX_CAPABILITIES
    return struct.pack(">16sH", device_id, len(caps)) + b"".join(struct.pack(">H", c) for c in caps)


def decode(data):
    """Return (session_id, message_id, counter, kind, payload) or raise DecodeError."""
    if len(data) < HEADER_LEN:
        raise DecodeError("truncated")
    version, session_id, message_id, counter, kind, length = struct.unpack(">HQQQBI", data[:HEADER_LEN])
    if version != PROTOCOL_VERSION:
        raise DecodeError("bad version")
    if length > MAX_PAYLOAD:
        raise DecodeError("payload too large")
    total = HEADER_LEN + length
    if len(data) < total:
        raise DecodeError("truncated")
    if len(data) > total:
        raise DecodeError("trailing bytes")
    if kind not in (1, 2, 3, 4, 5, 6, 7):
        raise DecodeError("unknown kind")
    return session_id, message_id, counter, kind, data[HEADER_LEN:total]


class ReplayWindow:
    def __init__(self):
        self.highest = 0
        self.bitmap = 0
        self.started = False

    def check_and_update(self, counter):
        mask64 = (1 << 64) - 1
        if not self.started:
            self.started, self.highest, self.bitmap = True, counter, 1
            return True
        if counter > self.highest:
            shift = counter - self.highest
            self.bitmap = 0 if shift >= 64 else (self.bitmap << shift) & mask64
            self.bitmap |= 1
            self.highest = counter
            return True
        offset = self.highest - counter
        if offset >= 64:
            return False
        bit = 1 << offset
        if self.bitmap & bit:
            return False
        self.bitmap |= bit
        return True


# ------------------------------------------------------------- permissions
CAPS = {
    "ViewScreen": 1, "ViewAudio": 2, "Record": 3, "Pointer": 10, "Keyboard": 11, "Gamepad": 12,
    "AssistantTrigger": 13, "FileBrowse": 20, "FileRead": 21, "FileWrite": 22, "FileDelete": 23,
    "ClipboardReceive": 30, "ClipboardSend": 31, "Camera": 40, "Microphone": 41, "Speaker": 42,
    "Cast": 43, "DeviceInfo": 50, "NotificationMirror": 51, "Power": 52, "Wake": 53, "TaskList": 54,
    "Terminal": 55, "UnattendedAccess": 56, "AllowChain": 60,
}
SENSITIVE = {"Camera", "Microphone", "Terminal", "FileDelete", "UnattendedAccess", "AllowChain"}


class DevicePermissions:
    def __init__(self):
        self.template = None
        self.overrides = {}
        self.expiries = {}
        self.trusted = set()
        self.locked = False

    def apply_template(self, grants):
        if self.locked:
            raise PermissionError("locked")
        self.template = set(grants)

    def reset_to_template(self):
        self.overrides.clear()
        self.expiries.clear()

    def set_override(self, cap, grant):
        if self.locked and grant:
            raise PermissionError("locked")
        self.overrides[cap] = grant

    def allowed(self, cap, now):
        if self.locked:
            return False
        until = self.expiries.get(cap)
        if until is not None and now >= until:
            return False
        if cap in self.overrides:
            return self.overrides[cap]
        return cap in (self.template or set())

    def decision(self, cap, now):
        if not self.allowed(cap, now):
            return "Deny"
        if cap in SENSITIVE and cap not in self.trusted:
            return "Prompt"
        return "Allow"

    def source(self, cap):
        if cap in self.overrides:
            return "Overridden"
        if cap in (self.template or set()):
            return "Inherited"
        return "None"


def inbound_decision(mode, device, blocked, trusted, admins):
    if device in blocked:
        return "Refuse"
    if mode == "DoNotDisturb":
        return "Allow" if (device in admins and device in trusted) else "Refuse"
    if mode == "AutoAcceptTrusted":
        return "Allow" if device in trusted else "Prompt"
    return "Prompt"


# ---------------------------------------------------------------- identity
class Pairing:
    def __init__(self, pid, auto_reconnect=True, strict=False):
        self.id, self.state = pid, "Connected"
        self.auto_reconnect, self.strict = auto_reconnect, strict
        self.link_up, self.away_since = True, None

    def apply(self, event, now=0):
        frm = self.state
        if event == "LinkLost":
            self.link_up = False
        if event == "LinkRestored":
            self.link_up = True
        resume = "Connected" if self.link_up else "Away"
        inv, none = "InvalidateKeys", "None"
        table = {
            "Connected": {
                "LinkLost": None,  # handled below
                "LinkRestored": ("Connected", none), "UserReconnect": ("Connected", none),
                "UserPause": ("Paused", none), "UserDisconnect": ("Disconnected", inv),
                "UserBlock": ("Blocked", inv), "SecurityFinding": ("NeedsReview", none),
            },
            "Away": {
                "LinkLost": ("Away", none),
                "LinkRestored": ("Connected", none) if self.auto_reconnect else ("Away", none),
                "UserReconnect": (resume, none), "UserPause": ("Paused", none),
                "UserDisconnect": ("Disconnected", inv), "UserBlock": ("Blocked", inv),
                "SecurityFinding": ("NeedsReview", none),
            },
            "Paused": {
                "LinkLost": ("Paused", none), "LinkRestored": ("Paused", none),
                "UserResume": (resume, none), "UserDisconnect": ("Disconnected", inv),
                "UserBlock": ("Blocked", inv), "SecurityFinding": ("NeedsReview", none),
            },
            "Disconnected": {"LinkLost": ("Disconnected", none), "LinkRestored": ("Disconnected", none),
                             "UserBlock": ("Blocked", none)},
            "Blocked": {"LinkLost": ("Blocked", none), "LinkRestored": ("Blocked", none),
                        "UserUnblock": ("Disconnected", none)},
            "NeedsReview": {
                "LinkLost": ("NeedsReview", none), "LinkRestored": ("NeedsReview", none),
                "ReviewApproved": (resume, none), "UserDisconnect": ("Disconnected", inv),
                "UserBlock": ("Blocked", inv),
            },
        }
        if frm == "Connected" and event == "LinkLost":
            if self.strict:
                result = ("Disconnected", inv)
            else:
                self.away_since = now
                result = ("Away", none)
        else:
            result = table[frm].get(event)
            if result is None:
                raise ValueError(f"not allowed: {frm} + {event}")
        self.state = result[0]
        if self.state == "Connected":
            self.away_since = None
        return result

    def reconnect_kind(self, now, window):
        if self.state != "Away":
            return None
        if self.away_since is not None and now - self.away_since <= window:
            return "Resume"
        return "Rehandshake"


class InviteStore:
    MAX_TTL = 300
    MIN_SECRET = 16

    def __init__(self):
        self.live, self.used = {}, {}

    @staticmethod
    def _h(secret):
        return hashlib.sha256(secret).digest()

    def issue(self, secret, now, ttl):
        if ttl == 0 or ttl > self.MAX_TTL:
            raise ValueError("BadTtl")
        if len(secret) < self.MIN_SECRET:
            raise ValueError("WeakSecret")
        h = self._h(secret)
        if h in self.live or h in self.used:
            raise ValueError("AlreadyIssued")
        self.live[h] = now + ttl

    def redeem(self, secret, now):
        h = self._h(secret)
        if h in self.used:
            raise ValueError("AlreadyUsed")
        if h not in self.live:
            raise ValueError("Unknown")
        exp = self.live.pop(h)
        self.used[h] = exp
        if now > exp:
            raise ValueError("Expired")


class AttemptLimiter:
    def __init__(self, max_failures, lockout):
        self.max, self.lockout, self.failures, self.locked_until = max_failures, lockout, 0, 0

    def allow(self, now):
        return now >= self.locked_until

    def record_failure(self, now):
        if now < self.locked_until:
            return
        self.failures += 1
        if self.failures >= self.max:
            self.locked_until, self.failures = now + self.lockout, 0

    def record_success(self):
        self.failures = 0


def encode_pair_secret(session_id, message_id, counter, secret):
    """Kind 7: the pair secret, sent once inside the encrypted channel (docs/v2/05 step 5)."""
    assert len(secret) == 32
    return encode(session_id, message_id, counter, 7, secret)


def decode_pair_secret(payload):
    """Payload rules of kind 7: exactly 32 bytes and not all zero."""
    if len(payload) != 32 or payload == bytes(32):
        raise DecodeError("invalid pair secret")
    return payload
