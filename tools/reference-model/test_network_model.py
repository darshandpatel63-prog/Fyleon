# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import network_model as n
from network_model import Roster, JoinError, RequestGate

A = bytes([1]) * 16


def dev(i):
    return bytes([i % 256, (i // 256) % 256]) + bytes(14)


def join(r, plan, device, now=0, approver=A, serial=1):
    r.request_join(device, now)
    sig = n.test_sign(approver, n.cert_bytes(device, approver, serial))
    r.approve(plan, approver, (device, approver, serial, sig), now)


def kind(fn, *a, **k):
    try:
        fn(*a, **k)
    except JoinError as e:
        return (e.kind, e.detail)
    return None


class PlanTests(unittest.TestCase):
    def test_limits_and_label(self):
        self.assertEqual([n.LIMITS[p] for p in (n.FREE, n.PREMIUM, n.PREMIUM_PLUS, n.ULTRA)], [5, 11, 18, None])
        self.assertEqual(n.limit_label(n.FREE), "5")
        self.assertEqual(n.limit_label(n.ULTRA), "25+ (Unlimited)")


class JoinTests(unittest.TestCase):
    def test_first_device_is_admin(self):
        r = Roster(A)
        self.assertEqual(r.approved_count(), 1)
        self.assertTrue(r.members[A]["admin"])

    def test_join_flow_and_rejections(self):
        r = Roster(A)
        b = dev(2)
        self.assertEqual(kind(r.approve, n.FREE, A, (b, A, 1, b"x"), 0), ("NoPendingRequest", None))
        r.request_join(b, 0)
        self.assertEqual(kind(r.request_join, b, 1), ("AlreadyPending", None))
        stranger = dev(9)
        sig = n.test_sign(stranger, n.cert_bytes(b, stranger, 1))
        self.assertEqual(kind(r.approve, n.FREE, stranger, (b, stranger, 1, sig), 1), ("NotAdmin", None))
        sig = n.test_sign(A, n.cert_bytes(b, A, 1))
        self.assertEqual(kind(r.approve, n.FREE, A, (b, dev(7), 1, sig), 1), ("WrongIssuer", None))
        bad = bytes(32)
        self.assertEqual(kind(r.approve, n.FREE, A, (b, A, 1, bad), 1), ("BadCertificate", None))
        self.assertEqual(kind(r.approve, n.FREE, A, (b, A, 1, sig), 600), ("RequestExpired", None))
        r.request_join(b, 1000)
        r.approve(n.FREE, A, (b, A, 1, sig), 1001)
        self.assertEqual(r.members[b]["status"], "Approved")
        self.assertEqual(kind(r.request_join, b, 1002), ("AlreadyMember", None))
        self.assertEqual(kind(r.approve, n.FREE, A, (b, A, 1, sig), 1003), ("NoPendingRequest", None))


class LimitTests(unittest.TestCase):
    def fill(self, plan, total):
        r = Roster(A)
        for i in range(2, total + 1):
            join(r, plan, dev(i))
        return r

    def test_fixed_limits(self):
        for plan, limit in ((n.FREE, 5), (n.PREMIUM, 11), (n.PREMIUM_PLUS, 18)):
            r = self.fill(plan, limit)
            self.assertEqual(r.approved_count(), limit)
            extra = dev(500)
            r.request_join(extra, 0)
            sig = n.test_sign(A, n.cert_bytes(extra, A, 1))
            self.assertEqual(kind(r.approve, plan, A, (extra, A, 1, sig), 1), ("LimitReached", limit))

    def test_ultra_asks_at_101st_device_on_the_users_own_device(self):
        r = self.fill(n.ULTRA, 100)
        self.assertEqual(r.approved_count(), 100)
        d101 = dev(1001)
        r.request_join(d101, 0)
        sig = n.test_sign(A, n.cert_bytes(d101, A, 1))
        self.assertEqual(kind(r.approve, n.ULTRA, A, (d101, A, 1, sig), 1), ("NeedsConsent", 101))
        r.grant_consent("ThisOne")
        r.approve(n.ULTRA, A, (d101, A, 1, sig), 2)
        self.assertEqual(r.approved_count(), 101)
        d102 = dev(1002)
        r.request_join(d102, 3)
        sig2 = n.test_sign(A, n.cert_bytes(d102, A, 1))
        self.assertEqual(kind(r.approve, n.ULTRA, A, (d102, A, 1, sig2), 4), ("NeedsConsent", 102))
        r.grant_consent("PlusN", 3)  # one is used by the 102nd, two remain
        r.approve(n.ULTRA, A, (d102, A, 1, sig2), 5)
        self.assertEqual(r.approved_count(), 102)
        for i in (1003, 1004):
            join(r, n.ULTRA, dev(i), now=10)
        self.assertEqual(r.approved_count(), 104)
        d105 = dev(1005)
        r.request_join(d105, 20)
        sig3 = n.test_sign(A, n.cert_bytes(d105, A, 1))
        self.assertEqual(kind(r.approve, n.ULTRA, A, (d105, A, 1, sig3), 21), ("NeedsConsent", 105))
        r.grant_consent("AllUntilOff")
        r.approve(n.ULTRA, A, (d105, A, 1, sig3), 22)
        join(r, n.ULTRA, dev(1006), now=30)
        r.revoke_consent()
        d107 = dev(1007)
        r.request_join(d107, 40)
        sig4 = n.test_sign(A, n.cert_bytes(d107, A, 1))
        self.assertEqual(kind(r.approve, n.ULTRA, A, (d107, A, 1, sig4), 41), ("NeedsConsent", 106 + 1))

    def test_lower_plans_cannot_be_raised_by_consent(self):
        r = self.fill(n.FREE, 5)
        r.grant_consent("AllUntilOff")
        extra = dev(600)
        r.request_join(extra, 0)
        sig = n.test_sign(A, n.cert_bytes(extra, A, 1))
        self.assertEqual(kind(r.approve, n.FREE, A, (extra, A, 1, sig), 1), ("LimitReached", 5))

    def test_downgrade_pauses_newest_and_resume_needs_room(self):
        r = self.fill(n.ULTRA, 8)
        paused = r.apply_plan(n.FREE)
        self.assertEqual(paused, [dev(6), dev(7), dev(8)])
        self.assertEqual(r.approved_count(), 5)
        self.assertEqual(r.members[A]["status"], "Approved")
        self.assertEqual(kind(r.resume, n.FREE, dev(6)), ("LimitReached", 5))
        r.pause(dev(5))
        r.resume(n.FREE, dev(6))
        self.assertEqual(r.members[dev(6)]["status"], "Approved")
        self.assertEqual(r.apply_plan(n.ULTRA), [])


class LinkTests(unittest.TestCase):
    def test_auto_link_rules(self):
        r = Roster(A)
        b, c = dev(2), dev(3)
        join(r, n.FREE, b)
        self.assertTrue(r.are_linked(A, b))
        self.assertFalse(r.are_linked(A, c))  # unknown
        r.request_join(c, 0)
        self.assertFalse(r.are_linked(A, c))  # pending
        r.members[b]["link_blocked"] = True
        self.assertFalse(r.are_linked(A, b))  # per-device switch
        r.members[b]["link_blocked"] = False
        r.auto_link = False
        self.assertFalse(r.are_linked(A, b))  # global switch
        r.auto_link = True
        self.assertFalse(r.are_linked(A, A))

    def test_remove_and_last_admin(self):
        r = Roster(A)
        b = dev(2)
        join(r, n.FREE, b)
        self.assertEqual(kind(r.remove, A, A), ("LastAdmin", None))
        self.assertEqual(kind(r.remove, b, A), ("NotAdmin", None))
        r.remove(A, b)
        self.assertFalse(r.are_linked(A, b))
        join(r, n.FREE, b, now=100)  # must be approved again
        self.assertTrue(r.are_linked(A, b))


class GateTests(unittest.TestCase):
    def test_rate_limit(self):
        g = RequestGate(max_per_hour=3)
        for t in (0, 1, 2):
            g.check(dev(2), t)
        self.assertEqual(kind(g.check, dev(2), 3), ("RateLimited", None))
        g.check(dev(2), 3700)

    def test_refusals_block_device(self):
        g = RequestGate(max_refusals=3, block_secs=100)
        for t in (0, 1, 2):
            g.record_refusal(dev(2), t)
        self.assertEqual(kind(g.check, dev(2), 50), ("DeviceBlocked", None))
        g.check(dev(2), 200)

    def test_live_links(self):
        c = [(dev(1), 5), (dev(2), 9), (dev(3), 9), (dev(4), 1)]
        self.assertEqual(n.plan_live_links(c, 2), [dev(2), dev(3)])


if __name__ == "__main__":
    unittest.main(verbosity=2)
