# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the device-network rules (docs/v3/21, 22, Round 6).

Mirrors shared/network. Development tool only, never shipped.
"""
import hashlib

FREE, PREMIUM, PREMIUM_PLUS, ULTRA = "Free", "Premium", "PremiumPlus", "UltraPremiumPlus"
LIMITS = {FREE: 5, PREMIUM: 11, PREMIUM_PLUS: 18, ULTRA: None}
DEFAULT_ULTRA_CEILING = 100
REQUEST_TTL = 600  # 10 minutes


def limit_label(plan):
    n = LIMITS[plan]
    return str(n) if n is not None else "25+ (Unlimited)"


def cert_bytes(device, issuer, serial):
    return b"RLD-MEMBER-v1" + device + issuer + serial.to_bytes(8, "big")


def test_sign(signer, msg):
    return hashlib.sha256(signer + msg).digest()


def test_verify(signer, msg, sig):
    return test_sign(signer, msg) == sig


class JoinError(Exception):
    def __init__(self, kind, detail=None):
        super().__init__(kind if detail is None else f"{kind}:{detail}")
        self.kind, self.detail = kind, detail


class Roster:
    def __init__(self, first):
        self.members = {first: {"status": "Approved", "seq": 0, "admin": True, "link_blocked": False}}
        self.next_seq = 1
        self.auto_link = True
        self.ceiling = DEFAULT_ULTRA_CEILING
        self.extra_left = 0
        self.all_until_off = False
        self.requests = {}  # device -> expires_at

    def approved_count(self):
        return sum(1 for m in self.members.values() if m["status"] == "Approved")

    def request_join(self, device, now):
        self.requests = {d: e for d, e in self.requests.items() if e > now}
        m = self.members.get(device)
        if m and m["status"] in ("Approved", "Paused"):
            raise JoinError("AlreadyMember")
        if device in self.requests:
            raise JoinError("AlreadyPending")
        self.requests[device] = now + REQUEST_TTL

    def check_capacity(self, plan):
        count, limit = self.approved_count(), LIMITS[plan]
        if limit is not None:
            if count >= limit:
                raise JoinError("LimitReached", limit)
            return
        if self.all_until_off or count < self.ceiling or self.extra_left > 0:
            return
        raise JoinError("NeedsConsent", count + 1)

    def approve(self, plan, approver, cert, now):
        a = self.members.get(approver)
        if not a or a["status"] != "Approved" or not a["admin"]:
            raise JoinError("NotAdmin")
        device, issuer, serial, sig = cert
        if issuer != approver:
            raise JoinError("WrongIssuer")
        exp = self.requests.get(device)
        if exp is None:
            raise JoinError("NoPendingRequest")
        if now >= exp:
            del self.requests[device]
            raise JoinError("RequestExpired")
        if not test_verify(issuer, cert_bytes(device, issuer, serial), sig):
            raise JoinError("BadCertificate")
        self.check_capacity(plan)
        count = self.approved_count()
        if LIMITS[plan] is None and not self.all_until_off and count >= self.ceiling and self.extra_left > 0:
            self.extra_left -= 1
        del self.requests[device]
        self.members[device] = {"status": "Approved", "seq": self.next_seq, "admin": False, "link_blocked": False}
        self.next_seq += 1

    def refuse(self, device):
        self.requests.pop(device, None)

    def grant_consent(self, scope, n=0):
        if scope == "ThisOne":
            self.extra_left += 1
        elif scope == "PlusN":
            self.extra_left += n
        elif scope == "AllUntilOff":
            self.all_until_off = True

    def revoke_consent(self):
        self.extra_left, self.all_until_off = 0, False

    def remove(self, admin, target):
        a = self.members.get(admin)
        if not a or a["status"] != "Approved" or not a["admin"]:
            raise JoinError("NotAdmin")
        t = self.members.get(target)
        if not t:
            raise JoinError("UnknownDevice")
        admins = [d for d, m in self.members.items() if m["admin"] and m["status"] == "Approved"]
        if t["admin"] and admins == [target]:
            raise JoinError("LastAdmin")
        t["status"], t["admin"] = "Removed", False

    def apply_plan(self, plan):
        limit = LIMITS[plan]
        if limit is None:
            return []
        approved = sorted((m["seq"], d) for d, m in self.members.items() if m["status"] == "Approved")
        paused = [d for _, d in approved[limit:]]
        for d in paused:
            self.members[d]["status"] = "Paused"
        return paused

    def pause(self, device):
        m = self.members[device]
        if m["status"] == "Approved":
            m["status"] = "Paused"

    def resume(self, plan, device):
        m = self.members.get(device)
        if not m or m["status"] != "Paused":
            raise JoinError("NotPaused")
        self.check_capacity(plan)
        m["status"] = "Approved"

    def are_linked(self, a, b):
        if a == b or not self.auto_link:
            return False
        ma, mb = self.members.get(a), self.members.get(b)
        if not ma or not mb:
            return False
        ok = lambda m: m["status"] == "Approved" and not m["link_blocked"]
        return ok(ma) and ok(mb)


class RequestGate:
    def __init__(self, max_per_hour=3, max_refusals=3, block_secs=86400):
        self.max_per_hour, self.max_refusals, self.block_secs = max_per_hour, max_refusals, block_secs
        self.window, self.refusals, self.blocked_until = [], {}, {}

    def check(self, device, now):
        self.window = [t for t in self.window if now - t < 3600]
        if self.blocked_until.get(device, 0) > now:
            raise JoinError("DeviceBlocked")
        if len(self.window) >= self.max_per_hour:
            raise JoinError("RateLimited")
        self.window.append(now)

    def record_refusal(self, device, now):
        self.refusals[device] = self.refusals.get(device, 0) + 1
        if self.refusals[device] >= self.max_refusals:
            self.blocked_until[device] = now + self.block_secs
            del self.refusals[device]


def plan_live_links(candidates, max_live):
    ordered = sorted(candidates, key=lambda c: (-c[1], c[0]))
    return [d for d, _ in ordered[:max_live]]
