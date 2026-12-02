# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the Security Health Check rules (docs/v2/12 section 7).

Mirrors shared/health. Inputs are supplied by platform adapters; the engine
itself never touches the OS, a clock or the network. Development tool only.
"""
INFO, WARNING, CRITICAL = 0, 1, 2

OS_PATCH_WARN_DAYS = 120
OS_PATCH_CRIT_DAYS = 365
KEY_ROTATION_DAYS = 365
STALE_INFO_DAYS = 30
STALE_WARN_DAYS = 90
CLOCK_SKEW_WARN_SECS = 300
ADVISORY_STALE_DAYS = 30
ANOMALY_DENIALS = 3
CHECK_INTERVAL_SECS = 6 * 3600
MIN_EVENT_GAP_SECS = 30


def healthy(now):
    return {
        "now": now, "app_integrity": "Ok", "app_version_too_old": False,
        "os_supported": True, "os_patch_age_days": 10, "modified_device": "No",
        "debugger_attached": False, "secure_storage": True, "key_age_days": 30,
        "pairings": [], "unattended": False, "unexpected_ports": 0,
        "unused_grants": 0, "request_burst": False, "repeated_denials": 0,
        "new_network_odd_hours": False, "advisories_matching": 0,
        "advisory_list_age_days": 1, "screen_lock": True, "disk_encrypted": "Yes",
        "clock_skew_secs": 0, "indicator_mismatch": False,
    }


def evaluate(i):
    findings, actions = [], []

    def add(fid, sev, count=0):
        findings.append((fid, sev, count))

    def act(a):
        if a not in actions:
            actions.append(a)

    un = i["unattended"]

    def disable_if_unattended():
        if un:
            act("DisableUnattendedAccess")

    if i["app_integrity"] == "Failed":
        add("AppIntegrityFailed", CRITICAL); act("RestrictSensitiveCapabilities"); disable_if_unattended()
    elif i["app_integrity"] == "Unknown":
        add("AppIntegrityUnknown", INFO)
    if i["app_version_too_old"]:
        add("AppVersionTooOld", CRITICAL); act("UpdateApp")
    if not i["os_supported"]:
        add("OsUnsupported", WARNING)
    age = i["os_patch_age_days"]
    if age is not None:
        if age > OS_PATCH_CRIT_DAYS:
            add("OsPatchesVeryOld", CRITICAL); disable_if_unattended()
        elif age > OS_PATCH_WARN_DAYS:
            add("OsPatchesOld", WARNING)
    if i["modified_device"] == "Yes":
        add("DeviceModified", CRITICAL if un else WARNING)
        act("RestrictSensitiveCapabilities"); disable_if_unattended()
    if i["debugger_attached"]:
        add("DebuggerAttached", CRITICAL); act("RestrictSensitiveCapabilities")
    if not i["secure_storage"]:
        add("NoSecureStorage", CRITICAL); act("RestrictSensitiveCapabilities"); disable_if_unattended()
    if i["key_age_days"] > KEY_ROTATION_DAYS:
        add("KeyRotationDue", WARNING); act("PromptKeyRotation")

    warn_ids = [pid for pid, last in i["pairings"] if (i["now"] - last) // 86400 > STALE_WARN_DAYS]
    info_ids = [pid for pid, last in i["pairings"]
                if STALE_INFO_DAYS < (i["now"] - last) // 86400 <= STALE_WARN_DAYS]
    if warn_ids:
        add("StalePairings", WARNING, len(warn_ids)); act(("SuggestRevoke", tuple(warn_ids)))
    elif info_ids:
        add("StalePairings", INFO, len(info_ids))

    if i["unexpected_ports"] > 0:
        add("UnexpectedPorts", CRITICAL, i["unexpected_ports"]); act("ClosePorts"); disable_if_unattended()
    if i["unused_grants"] > 0:
        add("UnusedPermissions", INFO, i["unused_grants"])
    if i["request_burst"] or i["repeated_denials"] >= ANOMALY_DENIALS or (un and i["new_network_odd_hours"]):
        add("AnomalyDetected", WARNING); act("RequireReapproval")
    if i["advisories_matching"] > 0:
        add("AdvisoriesMatch", WARNING, i["advisories_matching"]); act("UpdateApp")
    adv = i["advisory_list_age_days"]
    if adv is None or adv > ADVISORY_STALE_DAYS:
        add("AdvisoryListStale", INFO); act("RefreshAdvisories")
    if not i["screen_lock"]:
        add("ScreenLockOff", CRITICAL if un else WARNING); disable_if_unattended()
    if i["disk_encrypted"] == "No":
        add("DiskNotEncrypted", WARNING if un else INFO)
    if abs(i["clock_skew_secs"]) > CLOCK_SKEW_WARN_SECS:
        add("ClockSkew", WARNING)
    if i["indicator_mismatch"]:
        add("IndicatorMismatch", CRITICAL); act("RestrictSensitiveCapabilities"); disable_if_unattended()

    crit = sum(1 for _, s, _ in findings if s == CRITICAL)
    warn = sum(1 for _, s, _ in findings if s == WARNING)
    info = sum(1 for _, s, _ in findings if s == INFO)
    score = max(0, 100 - 30 * crit - 10 * warn - 2 * info)
    level = "Good" if score >= 90 else "Fair" if score >= 70 else "Poor" if score >= 40 else "Critical"
    if crit > 0 and level in ("Good", "Fair"):
        level = "Poor"
    return {"findings": findings, "actions": actions, "score": score, "level": level}


def should_run(last_run, now, trigger):
    if last_run is None:
        return True
    gap = now - last_run
    if trigger == "Timer":
        return gap >= CHECK_INTERVAL_SECS
    return gap >= MIN_EVENT_GAP_SECS
