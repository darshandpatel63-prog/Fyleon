# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import premium_model as p
from premium_model import LeaseError

D1, D2 = b"dev1", b"dev2"


def err(fn, *a, **k):
    try:
        fn(*a, **k)
    except LeaseError as e:
        return e.kind
    return None


def lease(plan="Premium", nb=100, na=1000, dev=D1):
    return {"plan": plan, "not_before": nb, "not_after": na, "device": dev}


class LimitTests(unittest.TestCase):
    def test_round4_matrix_key_numbers(self):
        self.assertEqual([p.limits_for(x)["devices"] for x in p.PLANS], [5, 11, 18, None])
        self.assertEqual([p.limits_for(x)["sessions"] for x in p.PLANS], [2, 4, 8, 16])
        self.assertEqual(p.limits_for("Free")["file_bytes"], 2 * p.GB)
        self.assertEqual(p.limits_for("Free")["clip_pins"], 0)
        self.assertEqual(p.limits_for("Free")["clip_items"], 21)
        self.assertEqual(p.limits_for("UltraPremiumPlus")["fps"], 120)

    def test_higher_plans_are_never_worse(self):
        inf = float("inf")
        num = lambda v: inf if v is None else v
        for field in ("devices", "sessions", "height", "fps", "clip_items", "clip_ttl", "clip_pins",
                      "file_bytes", "policy_apps", "game_profiles", "guests_per_week", "notif_apps", "themes"):
            values = [num(p.limits_for(x)[field]) for x in p.PLANS]
            self.assertEqual(values, sorted(values), field)

    def test_premium_switch_off_means_free_for_everyone(self):
        self.assertEqual(p.effective_plan(False, True, "UltraPremiumPlus"), "Free")
        self.assertEqual(p.effective_plan(True, False, "UltraPremiumPlus"), "Free")
        self.assertEqual(p.effective_plan(True, True, "Premium"), "Premium")


class LeaseTests(unittest.TestCase):
    def test_validity_window_and_grace(self):
        l = lease()
        self.assertEqual(err(p.check_lease, l, D1, 99, False, 0), "NotYetValid")
        self.assertEqual(p.check_lease(l, D1, 100, False, 0), "Premium")
        self.assertEqual(p.check_lease(l, D1, 999, False, 0), "Premium")
        self.assertEqual(err(p.check_lease, l, D1, 1000, False, 259200), "Expired")      # online: no grace
        self.assertEqual(p.check_lease(l, D1, 1000 + 259199, True, 259200), "Premium")   # offline grace 72 h
        self.assertEqual(err(p.check_lease, l, D1, 1000 + 259200, True, 259200), "Expired")

    def test_wrong_device_and_signature(self):
        self.assertEqual(err(p.check_lease, lease(), D2, 500, False, 0), "WrongDevice")
        self.assertEqual(err(p.check_lease, lease(), D1, 500, False, 0, False), "BadSignature")

    def test_clock_cannot_be_wound_back(self):
        self.assertEqual(p.trusted_now(5000, 100, 4000), 5100)   # wall clock set back: ignored
        self.assertEqual(p.trusted_now(5000, 100, 9000), 9000)   # forward only shortens the lease
        self.assertEqual(err(p.check_lease, lease(na=5050), D1, p.trusted_now(5000, 100, 1), False, 0), "Expired")


class VaultTests(unittest.TestCase):
    def test_must_pass_all_four_layers_in_order(self):
        v = p.Vault(True)
        self.assertEqual([v.submit(i, True, 0) for i in (1, 2, 3)], ["Opening"] * 3)
        self.assertFalse(v.open)
        self.assertEqual(v.submit(4, True, 0), "Open")
        self.assertTrue(v.open)
        self.assertEqual(err(v.submit, 1, True, 1), "AlreadyOpen")

    def test_skipping_or_failing_resets(self):
        v = p.Vault(True)
        v.submit(1, True, 0)
        self.assertEqual(err(v.submit, 3, True, 0), "OutOfOrder")   # skipped layer 2
        self.assertEqual(v.passed, 0)
        v.submit(1, True, 0)
        self.assertEqual(err(v.submit, 2, False, 0), "LayerFailed")  # biometric refused
        self.assertEqual(v.passed, 0)
        self.assertFalse(v.open)

    def test_lockout_after_repeated_failures(self):
        v = p.Vault(True, max_failures=3, lockout=300)
        for t in range(3):
            err(v.submit, 1, False, t)
        self.assertEqual(err(v.submit, 1, True, 10), "Locked")
        self.assertEqual(v.submit(1, True, 303), "Opening")

    def test_premium_off_blocks_everything(self):
        v = p.Vault(False)
        self.assertEqual(err(v.submit, 1, True, 0), "PremiumOff")
        self.assertFalse(v.open)

    def test_closes_when_lease_ends_or_on_close(self):
        v = p.Vault(True)
        for i in (1, 2, 3, 4):
            v.submit(i, True, 0)
        v.tick(True)
        self.assertTrue(v.open)
        v.tick(False)
        self.assertFalse(v.open)
        for i in (1, 2, 3, 4):
            v.submit(i, True, 5)
        v.close()
        self.assertFalse(v.open)
        self.assertEqual(v.passed, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
