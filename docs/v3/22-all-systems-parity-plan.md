# All systems, not only Android: parity plan (round 5, G48-G50)

Owner reminder (2026-10-18): the product is built for **every type of system and device**, not only Android. Where earlier files used Android examples (signing key, store, biometrics, push), this file gives the **equivalent for every system** and marks the honest differences. It extends [02 of v2](../v2/02-device-support-matrix.md), [19](19-release-packaging-formats.md) and [21](21-account-device-profiles-auto-link-limits.md).

## 1. Principles

1. **One product, every system.** A feature is "done" only when its status on each system is written down: Full, Adapted, Limited or Not available.
2. **Same rules everywhere:** deny-by-default permissions, per-device profile, auto-link with zero permissions, plan limits 5 / 11 / 18 / unlimited, security always free.
3. **Native glue per system, one Rust core.** Differences live only in thin adapters ([../v2/14](../v2/14-architecture-stack.md)).
4. **No system is a second-class citizen in the plan.** Android is simply the first one that can be tested (the owner owns only an Android phone), which is a testing fact, not a product choice.

## 2. Account, keys and approval on every system

| System | Sign-in method | Secure key and biometric | How an approval prompt reaches it |
|---|---|---|---|
| Android phone/tablet | Firebase SDK (Google, email) | Keystore/StrongBox, strong biometric | Push, LAN or Bluetooth direct |
| iPhone/iPad | Firebase SDK; an equivalent privacy-preserving login option such as Sign in with Apple is required by App Store rules when other third-party logins exist (*verify*) | Secure Enclave, Face ID/Touch ID | Push, LAN direct |
| macOS | Firebase SDK (same Apple stack) | Secure Enclave/Keychain, Touch ID | Push, LAN direct |
| Windows | Firebase **REST API through the Rust core** if the SDK is incomplete (*verify at Phase 1*); Google sign-in through the system browser (loopback) | TPM-backed keys, Windows Hello | LAN direct; adaptive check while the app is open; shown when the app opens |
| Linux | Firebase **REST through the Rust core** (no official SDK, verified in the 2026 search); Google sign-in through the browser | Secret Service/TPM; fingerprint readers vary, so **password/PIN fallback** | LAN direct; adaptive check while open; shown when the app opens |
| ChromeOS | Android app path | Keystore | Push |
| Android TV / Fire TV | **Sign in with the phone** (the TV shows a code, a phone approves); no typing on the TV | Keystore (biometric usually absent, PIN/phone approval used) | Shown on TV; phone approves |
| Wear OS / watchOS | No separate sign-in: **companion of the phone**. The watch approves or refuses requests | Phone's keys; watch confirms | Push through the phone |
| Raspberry Pi / small Linux hubs | Same as Linux, headless: pair by the phone approving a code | File key with passphrase if no secure store | LAN direct |

Notes:

- Official Firebase client support is strongest on Android, iOS, macOS and web; **Windows is partial and Linux has no official SDK** (checked 2026-10-18). The plan therefore routes account and roster calls through **the Rust core using Firebase's public REST interfaces**, so every desktop system behaves the same. Phase 1 must verify each call.
- Push notifications (Firebase Cloud Messaging) are used where the platform supports them. **Desktop systems without push** rely on direct LAN/Bluetooth delivery first, then a **low-frequency check only while the app is open** (kept small for the free tier), then the prompt shows when the app is next opened.
- Watches and TVs: whether they **count toward the device limit** is decision **D-32** (recommended: watches do not count, they are companions; TVs count).

## 3. Money and store rules per system

| System | Ads (AdMob) | Billing | Store or direct |
|---|---|---|---|
| Android | Yes | Google Play Billing on Play; Razorpay for direct APK (see D-14) | Play (`.aab`), direct (`.apk`) |
| iOS/iPadOS | Yes | Apple in-app purchase | App Store only (no direct install) |
| Windows | No (house promotions) | Store's own commerce allowed, so Razorpay possible | Microsoft Store (`.msix`), direct installer |
| macOS | No | Razorpay for direct builds; Apple rules apply to the Mac App Store | Direct notarized; Mac App Store likely limited |
| Linux | No | Razorpay (account-based) | Flathub, Snap, direct packages |
| Android TV | Not planned | Same as Android | Play TV, direct APK |
| Wear OS | No | Through the phone account | Play |

Because the subscription lives on the **account**, buying on one system activates every system. A user may buy on Android and use Windows and Linux without paying again, even though those systems show no ads.

## 4. Signing identities per system (replaces "Android key" thinking)

| System | Identity that proves the build is ours | Free? |
|---|---|---|
| Android | **Own app signing key** (D-26); Play uses it, direct APKs use it | Free (Play account fee separate) |
| Windows | Store signs MSIX for free; direct installer unsigned unless a paid certificate is bought | Free via Store |
| Linux | Signed checksums and repository keys; Flatpak/Snap store signing | Free |
| macOS | Developer ID and notarization | Paid (Apple account) |
| iOS | Apple-managed signing | Paid (Apple account) |
| TV / Wear | Same as Android | Same |

All private keys live **only** in encrypted CI secrets and offline backups, never in the repository. The key register in [../v2/19](../v2/19-data-map-permissions-keys.md) gets one row per system when each build exists.

## 5. Per-system feature status table (to be filled as work proceeds)

Each feature file in `docs/v2` and `docs/v3` already lists limits per system. At the first release the **tested-status list** (`TESTED-STATUS.txt` in every zip, see [19](19-release-packaging-formats.md)) states for **each system and feature**: Tested on a real device, Built but untested, Planned, or Not available. Only Android is tested on a real device today; everything else must be labelled honestly.

## 6. Device ceiling the user can raise (G48)

Owner answer: the **100-device safety ceiling for Ultra Premium+ stays as the default, but the user can allow more**.

- Only **Ultra Premium+** (unlimited) can raise the ceiling. **Free, Premium and Premium+ limits are plan limits and cannot be raised by permission**, otherwise the plans would mean nothing.
- Flow: Settings, Devices, **Raise device ceiling**: a warning (more devices means more load and a larger attack surface), then **biometric on an approved device** and typing a confirmation word. The user picks a new ceiling (for example 250, 500, 1000, or a custom number).
- The server part records `deviceCeiling` after verifying the request and puts it into the signed lease; peers enforce it.
- An **absolute technical cap** exists for free-tier safety (Remote Config `absolute_device_cap`, default **1000**, changeable by the owner). Raising it is an owner decision because every device writes about one small record a day.
- Each raise is recorded in the local audit log. If the plan lapses, the ceiling returns to the plan limit and extra devices become **Paused**, not deleted.

## 7. Decisions (round 5)

| ID | Decision | Result |
|---|---|---|
| D-28 | Auto-link default on | **Confirmed** ("Ha") |
| D-29 | New devices need approval | **Confirmed** ("Ha") |
| D-30 | Safety ceiling | **100 by default; Ultra users may raise it with explicit permission**; absolute cap 1000 (owner-adjustable) |
| D-31 | Limit counts devices in one network | **Confirmed** ("Ha") |
| D-32 (new) | Do watches count toward the limit? | Open; recommended: no |
| D-33 (new) | Login option required by Apple rules | Open; verify at iOS phase; Sign in with Apple likely needed |

(The owner's "Ha" was read as yes to all three round-4 questions, with the change to the ceiling. Correct this if that was not the intent.)

## 8. Acceptance

For every system in the plan, a status line exists for sign-in, auto-link, approval delivery, limits, billing and build output; no feature is described as working on a system where it has not been tested; the Ultra ceiling can be raised only with biometric confirmation and never on a lower plan.

## Round 6 update (2026-10-18)

- Section 2: approval prompts do **not** use stored push tokens any more; they travel over direct channels (same network, hub, or a one-time QR). Push is used only for the owner's general update messages through topics.
- Section 6 is **replaced**: the Ultra ceiling is asked at the **101st device**, approved on the user's own device, stored on devices only, shown as **25+ (Unlimited)**; no Firebase field and no owner-controlled cap. See [21](21-account-device-profiles-auto-link-limits.md) (Round 6).
- D-30 final: default 100, user permission from their own device, no server involvement.
