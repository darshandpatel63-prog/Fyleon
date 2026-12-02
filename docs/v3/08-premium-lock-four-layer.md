# Four-layer premium lock (G13, G17, G18, G19)

## 1. Honest framing

The owner wants a lock that **cannot be opened by just flipping "premium = true"**, whose key lives on the owner's Firebase side, with 3-4 layers, numbers, biometrics, equations and a key-pattern part, that **closes by itself**, cannot be **duplicated**, and works on any device after signing in with the paying account.

What is achievable: a **server-authoritative, time-limited, device-bound lease** protected by four independent layers. What is **not** achievable: a lock nobody can ever bypass. Code that runs on a user's own phone or PC can be attacked by someone who controls that device (root, debugger, hooking). The layers raise the cost, make cracks short-lived, and let the owner **ban and expire** them. The plan says this plainly and never promises "unbreakable".

Also: because the repository may be public, **no secret may ever be in the repo or the app**. The security of the lock comes from keys the server holds, not from hiding the algorithm (design must stay safe even if every line of the app is read).

## 2. Parts

| Part | Where | Role |
|---|---|---|
| **Entitlement Authority** | Server component ([07](07-accounts-billing-entitlements.md) option A or B) | Verifies payment, holds the master secrets, signs leases |
| **Lease** | Sent to one device for one account | Time-limited bundle of key material and a signed statement: uid, deviceId, planId, `notBefore`, `notAfter`, nonce |
| **Premium Vault** | Rust core on the device | Holds the premium capability keys, encrypted; opened only through the four layers |
| **Hardware keys** | Android Keystore / StrongBox, Apple Secure Enclave, Windows TPM | Non-exportable keys that never leave the device |
| **Gates** | Features check `vault.isOpen(capability)` | Premium features cannot run unless the vault is open |

The Flutter UI never holds keys. The `premium = true` flag does not exist as a trusted value anywhere.

## 3. The four layers

Each layer produces a **separate key part**. The vault key is derived from **all four** (HKDF over the four parts plus the lease context). Missing or wrong part = decryption fails with no hint which layer failed.

### Layer 1 — Number lock

- Server issues a one-time **numeric key sheet** inside the lease: a set of digits and positions derived from `(uid, deviceId, planId, window)` and the server's master secret.
- The device must **recompute and match** the numeric key using the lease nonce (like dialling a combination). Wrong digits = no Layer 2.
- Purpose: stops simple copying of lease files between accounts or devices.
- Layer 2 material is encrypted so it **cannot be read until Layer 1 succeeds**.

### Layer 2 — Biometric lock A

- A hardware-backed key **requires fresh strong biometric authentication per use** (Android BiometricPrompt with a crypto object, Apple Face ID/Touch ID with Keychain access control, Windows Hello where available).
- Its key part is released only after the biometric succeeds, so a patched app cannot skip the check: without the user's biometric the hardware refuses to decrypt.
- **Honest limit:** the OS does not let an app demand "fingerprint" or "iris" specifically. The app requests the **strong biometric class**, and the user's enrolled method is used. Devices without biometrics use the device PIN as the fallback (clearly shown as weaker).

### Layer 3 — Equation challenge plus biometric B

- The server includes in each lease a **challenge program**: 1-2 small equations or short computations with fresh random parameters (a tiny, versioned, non-Turing-complete expression format), plus a nonce.
- The Rust core evaluates it and returns the answer as part of the key derivation. Parameters change every lease, so recorded answers cannot be replayed.
- A **second, separate hardware key** (different key from Layer 2, authentication required every time, no reuse window) needs another biometric check. Two different keys and two prompts, not one check counted twice.
- Honest limit: equations add friction and variation, not secrecy. Their strength comes from being **bound to the server's fresh parameters and to the hardware key**.

### Layer 4 — Pattern (pin-tumbler) lock

- Like a real key's cuts: the vault stores a **lock pattern** (a vector of tumbler positions) derived from `(uid, deviceId, planId, expiry bucket)`.
- The lease carries the **key cuts**. Only the cuts that match the pattern let the final AEAD decryption succeed; any mismatch yields authentication failure, not a partial result (no oracle).
- Because the pattern binds the **account, the device and the plan**, a key from another account, device or plan does not turn.
- The pattern includes a plan-tier part, so a Premium key cannot open Ultra features.

## 4. Open and close

| Event | What happens |
|---|---|
| Payment verified | Authority marks entitlement; device requests a lease over an App-Check-protected call |
| Lease received | Core runs L1, L2 (biometric A), L3 (equations + biometric B), L4 (pattern) |
| All pass | Vault opens **only the capabilities that the plan includes**; unlock animation plays |
| Normal use | The vault stays open until `notAfter`; short leases (default 24 h, renewed silently while online) |
| Offline | Works until `notAfter` plus a small **grace** (owner setting, default 72 h) using a monotonic clock plus the last server time seen; then closes |
| Expiry, cancel, refund, chargeback, ban | Next renewal fails; vault key is **zeroed**; lock closes automatically even if the app never talks to the server again |
| App update or tamper signal | Vault closes and asks for a fresh lease |
| Sign-out | Vault zeroed immediately |

The server cannot "keep" access: the owner holds the master secret, but a lease is useless without that account's device hardware and biometrics, and always expires. The owner sees entitlement status, not users' content (G19, "no permanent access").

## 5. New device, copies and sharing

- **New device sign-in:** a new lease for that device, if the plan's device limit allows. Old devices keep working until their own expiry or until the owner or user removes them.
- **Copying the app or its data to another phone** fails: the hardware keys do not move, L2/L3 do not decrypt, L4 pattern does not match.
- **Sharing one account** is limited by the plan's device limit and by anomaly checks (lease requests from too many devices or places).
- **Offline reinstall** needs a network once to get a lease.

## 6. Reverse-engineering resistance (defence in depth)

| Measure | Purpose |
|---|---|
| Server-authoritative leases, short life | A cracked copy expires; fixes ship fast |
| Hardware-bound, non-exportable keys; key attestation | Defeats copying keys |
| Biometric-gated keys | Defeats scripted skipping of the prompt |
| Premium logic in the **Rust core**, stripped and built with hardening flags; Flutter code obfuscated | Raises effort (not secrecy) |
| App integrity and device integrity checks (Play Integrity, App Attest); App Check on backend calls | Rejects repackaged or emulated clients |
| Multiple distributed checks at feature use, not one flag | No single patch point |
| **Peer verification:** other devices in a session check the lease signature before enabling premium session features | A cracked device cannot grant premium features to others |
| Randomised challenge versions and build-specific constants | Short-lived generic cracks |
| Tamper response: close vault, show a neutral message, record locally, report only if the owner enabled integrity reporting | Cost to attacker, no user spying |
| Rate limits, anomaly detection, ban list on the server | Stops mass abuse |

**Residual risk (documented):** a determined attacker with a rooted or modified device can still hook the running app after a legitimate unlock and abuse features during the lease. We reduce this with short leases, integrity signals, peer checks and bans, but we do not claim it is impossible.

## 7. Failure and fairness

Server down: grace period keeps paying users working. Clock changed: monotonic clock plus last server time, never wall clock alone. Payment disputes: owner can extend or revoke from the control centre. Biometric not available: PIN fallback with an honest note. Nothing in the lock may lock a user out of **security functions** (Disconnect, Panic, Security Health) or of Free features.

## 8. Build-time rule while premium is OFF

The vault and all four layers are written and tested. `premium_enabled=false` ([05](05-plans-and-feature-split.md)) means no UI reaches them. A full end-to-end test runs in CI with a **test payment** and a **test Authority**, never real secrets.

## 9. Key register entries (no values)

Added in [../v2/19](../v2/19-data-map-permissions-keys.md) style: Authority master secret, lease signing key (public part embedded in the app, private part on the server), webhook secret, Razorpay key secret, L2 and L3 hardware keys, lease content keys. Rotation plan: signing key rotated on schedule and on suspicion; the app trusts a **list of public keys** so rotation never breaks old installs.

## 10. Acceptance (Phase 19 gate)

Forging `premium = true` does not open the vault. A lease for another account, device or plan fails at Layer 4. Replayed leases fail at Layer 3. Skipped biometric fails at Layer 2. Expired lease zeroes the vault with no network. Refund revokes within one renewal. Copying app data to a second phone fails. Peers reject a premium session request without a valid lease.

## Round 4 update (2026-10-18)

The lease also carries the signed claims `planId`, `deviceLimit` and `networkId`. Peers use `deviceLimit` and the membership certificate to refuse a device that exceeds the plan. Each device of an account has its **own lease** (and its own hardware keys), so one subscription opens the lock on all approved devices while a copied app on a stranger's phone stays locked.

## Round 6 update (2026-10-18)

The server does not know or count devices. A lease is issued to any valid signed-in account whose plan is active; `deviceLimit` is a plan claim enforced by the devices themselves. Any anomaly rule that needed a server device count is removed (optional D-34).

## Implementation note (2026-10-18)

The state logic of this design (plan limits, lease validity with offline grace and clock-rewind protection, the in-order four-layer vault with lockout, and the OFF switch) is in `shared/premium` (built, untested) and verified in the reference model. The real layer checks, the lease-signing server and the payment flow are not written. See [23](23-implementation-status.md).
