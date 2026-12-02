# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of plan limits, lease validity and the vault state machine
(docs/v3/05 Round 4 matrix, docs/v3/08). Mirrors shared/premium.
No cryptography here: layer checks are inputs. Development tool only.
"""
GB = 1024 ** 3
PLANS = ["Free", "Premium", "PremiumPlus", "UltraPremiumPlus"]
# None means unlimited. Fields: devices, sessions, height, fps, clip_items, clip_ttl, clip_pins,
# file_bytes, policy_apps, game_profiles, guests_per_week, notif_apps, themes, ads
LIMITS = {
    "Free": dict(devices=5, sessions=2, height=1080, fps=30, clip_items=21, clip_ttl=3600, clip_pins=0,
                 file_bytes=2 * GB, policy_apps=5, game_profiles=3, guests_per_week=1, notif_apps=1,
                 themes=4, ads="All"),
    "Premium": dict(devices=11, sessions=4, height=1080, fps=60, clip_items=100, clip_ttl=86400, clip_pins=5,
                    file_bytes=None, policy_apps=20, game_profiles=8, guests_per_week=7, notif_apps=5,
                    themes=None, ads="Reduced"),
    "PremiumPlus": dict(devices=18, sessions=8, height=1440, fps=60, clip_items=300, clip_ttl=86400, clip_pins=20,
                        file_bytes=None, policy_apps=None, game_profiles=None, guests_per_week=None,
                        notif_apps=None, themes=None, ads="None"),
    "UltraPremiumPlus": dict(devices=None, sessions=16, height=2160, fps=120, clip_items=None, clip_ttl=86400,
                             clip_pins=None, file_bytes=None, policy_apps=None, game_profiles=None,
                             guests_per_week=None, notif_apps=None, themes=None, ads="None"),
}


def limits_for(plan):
    return LIMITS[plan]


def effective_plan(premium_enabled, vault_open, lease_plan):
    return lease_plan if (premium_enabled and vault_open) else "Free"


def trusted_now(last_server_time, elapsed_since_sync, wall_now):
    return max(wall_now, last_server_time + elapsed_since_sync)


class LeaseError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def check_lease(lease, this_device, now, offline, grace, signature_ok=True):
    if lease["device"] != this_device:
        raise LeaseError("WrongDevice")
    if not signature_ok:
        raise LeaseError("BadSignature")
    if now < lease["not_before"]:
        raise LeaseError("NotYetValid")
    if now < lease["not_after"]:
        return lease["plan"]
    if offline and now < lease["not_after"] + grace:
        return lease["plan"]
    raise LeaseError("Expired")


class Vault:
    def __init__(self, premium_enabled, max_failures=3, lockout=300):
        self.premium_enabled, self.max_failures, self.lockout = premium_enabled, max_failures, lockout
        self.passed, self.failures, self.locked_until, self.open = 0, 0, 0, False

    def submit(self, layer, ok, now):
        """layer is 1..4. Returns 'Open', 'Opening' or raises LeaseError-like strings."""
        if not self.premium_enabled:
            raise LeaseError("PremiumOff")
        if now < self.locked_until:
            raise LeaseError("Locked")
        if self.open:
            raise LeaseError("AlreadyOpen")
        out_of_order = layer != self.passed + 1
        if out_of_order or not ok:
            self._fail(now)
            raise LeaseError("OutOfOrder" if out_of_order else "LayerFailed")
        self.passed += 1
        if self.passed == 4:
            self.open, self.failures = True, 0
            return "Open"
        return "Opening"

    def _fail(self, now):
        self.passed = 0
        self.failures += 1
        if self.failures >= self.max_failures:
            self.locked_until, self.failures = now + self.lockout, 0

    def close(self):
        self.open, self.passed = False, 0

    def tick(self, lease_valid):
        if self.open and not lease_valid:
            self.close()
