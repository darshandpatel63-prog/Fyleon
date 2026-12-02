# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import health_model as h

NOW = 100_000_000  # same value as the Rust test; keeps day arithmetic non-negative


def ids(report):
    return [f[0] for f in report["findings"]]


def sev(report, fid):
    return next(s for i, s, _ in report["findings"] if i == fid)


class HealthTests(unittest.TestCase):
    def test_healthy_device_scores_100(self):
        r = h.evaluate(h.healthy(NOW))
        self.assertEqual((r["findings"], r["actions"], r["score"], r["level"]), ([], [], 100, "Good"))

    def test_integrity_failure_is_critical_and_disables_unattended(self):
        i = h.healthy(NOW); i["app_integrity"] = "Failed"; i["unattended"] = True
        r = h.evaluate(i)
        self.assertEqual(sev(r, "AppIntegrityFailed"), h.CRITICAL)
        self.assertIn("DisableUnattendedAccess", r["actions"])
        self.assertIn("RestrictSensitiveCapabilities", r["actions"])
        self.assertEqual(r["level"], "Poor")
        i["unattended"] = False
        self.assertNotIn("DisableUnattendedAccess", h.evaluate(i)["actions"])

    def test_rooted_severity_depends_on_unattended(self):
        i = h.healthy(NOW); i["modified_device"] = "Yes"
        self.assertEqual(sev(h.evaluate(i), "DeviceModified"), h.WARNING)
        i["unattended"] = True
        self.assertEqual(sev(h.evaluate(i), "DeviceModified"), h.CRITICAL)
        i["modified_device"] = "Unknown"
        self.assertNotIn("DeviceModified", ids(h.evaluate(i)))

    def test_os_patch_age_thresholds(self):
        i = h.healthy(NOW)
        i["os_patch_age_days"] = 120
        self.assertEqual(h.evaluate(i)["findings"], [])
        i["os_patch_age_days"] = 121
        self.assertEqual(sev(h.evaluate(i), "OsPatchesOld"), h.WARNING)
        i["os_patch_age_days"] = 366
        self.assertEqual(sev(h.evaluate(i), "OsPatchesVeryOld"), h.CRITICAL)
        i["os_patch_age_days"] = None
        self.assertEqual(h.evaluate(i)["findings"], [])

    def test_stale_pairings_and_revoke_suggestion(self):
        i = h.healthy(NOW)
        day = 86400
        i["pairings"] = [(1, NOW - 10 * day), (2, NOW - 40 * day), (3, NOW - 100 * day), (4, NOW - 200 * day)]
        r = h.evaluate(i)
        self.assertEqual(sev(r, "StalePairings"), h.WARNING)
        self.assertIn(("SuggestRevoke", (3, 4)), r["actions"])
        i["pairings"] = [(1, NOW - 10 * day), (2, NOW - 40 * day)]
        r = h.evaluate(i)
        self.assertEqual(sev(r, "StalePairings"), h.INFO)
        self.assertEqual(r["actions"], [])

    def test_unexpected_ports_critical(self):
        i = h.healthy(NOW); i["unexpected_ports"] = 2
        r = h.evaluate(i)
        self.assertEqual(sev(r, "UnexpectedPorts"), h.CRITICAL)
        self.assertIn("ClosePorts", r["actions"])

    def test_anomaly_triggers(self):
        i = h.healthy(NOW); i["repeated_denials"] = 2
        self.assertNotIn("AnomalyDetected", ids(h.evaluate(i)))
        i["repeated_denials"] = 3
        self.assertIn("RequireReapproval", h.evaluate(i)["actions"])
        i = h.healthy(NOW); i["new_network_odd_hours"] = True
        self.assertNotIn("AnomalyDetected", ids(h.evaluate(i)))  # only matters when unattended
        i["unattended"] = True
        self.assertIn("AnomalyDetected", ids(h.evaluate(i)))

    def test_screen_lock_and_disk(self):
        i = h.healthy(NOW); i["screen_lock"] = False; i["disk_encrypted"] = "No"
        r = h.evaluate(i)
        self.assertEqual(sev(r, "ScreenLockOff"), h.WARNING)
        self.assertEqual(sev(r, "DiskNotEncrypted"), h.INFO)
        i["unattended"] = True
        r = h.evaluate(i)
        self.assertEqual(sev(r, "ScreenLockOff"), h.CRITICAL)
        self.assertEqual(sev(r, "DiskNotEncrypted"), h.WARNING)
        self.assertIn("DisableUnattendedAccess", r["actions"])

    def test_misc_findings(self):
        i = h.healthy(NOW)
        i["key_age_days"] = 400; i["clock_skew_secs"] = -301; i["advisory_list_age_days"] = None
        i["advisories_matching"] = 1; i["unused_grants"] = 4; i["indicator_mismatch"] = True
        r = h.evaluate(i)
        for fid in ("KeyRotationDue", "ClockSkew", "AdvisoryListStale", "AdvisoriesMatch", "UnusedPermissions", "IndicatorMismatch"):
            self.assertIn(fid, ids(r))
        for a in ("PromptKeyRotation", "RefreshAdvisories", "UpdateApp", "RestrictSensitiveCapabilities"):
            self.assertIn(a, r["actions"])

    def test_score_and_level_math(self):
        i = h.healthy(NOW); i["os_patch_age_days"] = 200  # one warning
        r = h.evaluate(i)
        self.assertEqual((r["score"], r["level"]), (90, "Good"))
        i["key_age_days"] = 400  # two warnings
        r = h.evaluate(i)
        self.assertEqual((r["score"], r["level"]), (80, "Fair"))
        i = h.healthy(NOW); i["debugger_attached"] = True  # one critical: 70 -> capped to Poor
        r = h.evaluate(i)
        self.assertEqual((r["score"], r["level"]), (70, "Poor"))
        i["unexpected_ports"] = 1; i["indicator_mismatch"] = True
        r = h.evaluate(i)
        self.assertEqual((r["score"], r["level"]), (10, "Critical"))
        i["app_integrity"] = "Failed"; i["app_version_too_old"] = True
        self.assertEqual(h.evaluate(i)["score"], 0)

    def test_schedule(self):
        self.assertTrue(h.should_run(None, 5, "Timer"))
        self.assertFalse(h.should_run(100, 100 + h.CHECK_INTERVAL_SECS - 1, "Timer"))
        self.assertTrue(h.should_run(100, 100 + h.CHECK_INTERVAL_SECS, "Timer"))
        self.assertFalse(h.should_run(100, 129, "NetworkChange"))
        self.assertTrue(h.should_run(100, 130, "NetworkChange"))
        self.assertTrue(h.should_run(100, 130, "PermissionChange"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
