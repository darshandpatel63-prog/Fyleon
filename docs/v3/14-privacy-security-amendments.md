# Privacy and security amendments (G20 and reconciliation)

The owner's round-2 choices (Firebase, AdMob, Razorpay, Remote Config, notifications) conflict with the earlier "no ads, no analytics, no server data" wording. This file records **exactly what changes and what must stay true**. The security core of [../v2/12](../v2/12-security-privacy-threat-model.md) is unchanged.

## 1. What changes

| Earlier rule | New position |
|---|---|
| `BLUEPRINT.md` s19: no unnecessary advertising SDKs | Ads allowed on phones and tablets only, with the isolation rules in [06](06-ads-admob-plan.md) |
| Round 1: user data never goes to any server | **Session data still never does.** Accounts and billing records go to Firebase. Nothing else |
| `BLUEPRINT.md` s19: no unnecessary analytics | Aggregated counters only ([09](09-owner-control-center.md)); optional analytics off by default |

## 2. What must stay true

1. **Screens, files, clipboard, camera, microphone, input, keys, device lists and paired-device names never reach Firebase, AdMob or Razorpay.**
2. The remote-control engine works with **no account and no ads**.
3. A paired-device connection is **end-to-end encrypted** and never passes plaintext through any server.
4. Ad code runs only on screens listed as ad-safe, and cannot read the vault, keys, clipboard or screen.
5. No card data is stored by us. Razorpay checkout hosts it.
6. Lock keys are never in the repo or app (see [08](08-premium-lock-four-layer.md)).

## 3. Updated data map (additions to [../v2/19](../v2/19-data-map-permissions-keys.md))

| Data | Class | Where | Leaves device? |
|---|---|---|---|
| Account email, uid, display name | C2 | Firebase Auth/Firestore | Yes, to Firebase only |
| Plan, expiry, entitlement | C2 | Firestore | Yes |
| Payment records (ids, amount, status, dates) | C3 | Firestore | Yes (server writes) |
| Device list for the lease (profile name, platform, lease dates) | C2 | Firestore | Yes |
| Lease and vault keys | C4 | Server master; device secure storage | Lease content only, encrypted to that device |
| Advertising ID, ad interaction | C2 | AdMob (Google) | Yes, only on ad-capable devices with consent |
| FCM token | C2 | Firebase | Yes |
| Aggregated daily counters | C1 | Firestore | Yes (no per-user trail) |
| App Check / integrity tokens | C2 | Google | Yes |
| Nicknames, templates, audit log, clipboard history | C3 | **Local only** | **No** |

### Third-party register

| Party | Sees | Purpose |
|---|---|---|
| Google (Firebase, AdMob, Play) | Items above | Accounts, config, notifications, ads |
| Razorpay | Payer details at checkout | Payments |
| Apple | For iOS purchases and tracking prompts | Store rules |

## 4. Consent and law

| Item | Plan |
|---|---|
| Ad consent | Google's consent platform; non-personalised ads when consent is refused where allowed |
| Privacy policy | Update the developer site's policy to name Firebase, AdMob, Razorpay, the data above, retention and deletion |
| Data rights (India's DPDP Act, EU rules) | Access, correction, deletion in the app; grievance contact on the site |
| Children | Not directed at children; age gate wording and store declarations accordingly |
| Data retention | Payment records as required by tax law; everything else deleted with the account |
| Store forms | Data safety (Play) and privacy labels (Apple) match this map |

## 5. New threats (add to the register as T-31 and later)

| ID | Threat | Controls |
|---|---|---|
| T-31 | Fake purchase or forged webhook | Signature check, amount and plan check, idempotency, server-only writes |
| T-32 | Premium flag patching | Server-authoritative leases, four-layer vault ([08](08-premium-lock-four-layer.md)) |
| T-33 | Lease sharing and farming | Device limit, anomaly detection, bans |
| T-34 | Malicious or leaking ad SDK | Isolation, no ads near sensitive screens, pinned versions, kill switches |
| T-35 | Malicious ad content or click fraud | Ad review/blocking in AdMob, caps, no accidental-click placements |
| T-36 | Owner account takeover | Two-factor, backup codes, admin biometric, claim checks, audit |
| T-37 | Notification phishing via forged push | Only the project's sender, no action without opening, verified links |
| T-38 | Firestore rule mistakes | Rules tests in CI, deny by default |
| T-39 | Account takeover of a user | Email verification, strong passwords, rate limits, re-auth for purchases |
| T-40 | Remote Config tampering | Config is signed by Google; secrets never stored in config |
| T-41 | Zip-apply workflow abuse (malicious zip) | Path checks, protected workflow folder, branch protection and 2FA on the repo |
| T-42 | Controller input injection (game mode) | Capability, focus lock, dead-man release |

Regression map additions: billing and lock changes run T-31 to T-34 and T-39; ads changes run T-34, T-35; control-centre changes run T-36, T-38, T-40; workflow changes run T-41.

## 6. Data safety between devices (G20)

Everything in [../v2/12](../v2/12-security-privacy-threat-model.md) stays: mutual authentication, forward secrecy, per-pair keys, private discovery, process isolation, scam protections, Security Health Check. Added for round 2: **ads never share a process or memory with the Rust core**, and **game-controller packets are authenticated and sequence-checked** like any other stream.

## Round 6 update (2026-10-18): corrected data map

This **replaces** the account rows in section 3 that listed a device list, push tokens and per-device counters.

| Data | Where | Note |
|---|---|---|
| Account email, uid, verified, created, banned | Firebase | Login |
| Plan, expiry, status | Firebase | Premium tracking |
| Payment records | Firebase | History for user and owner |
| Plan catalogue, owner audit, premium counters | Firebase | Owner tools |
| Device roster, profile cards, certificates, nicknames, permissions, ceiling consents | **Devices only** | Never uploaded |
| Advertising ID and ad interaction | AdMob (Google), phones only | Consent required |
| Notification tokens | Google's service | We use topics and do not store tokens |
