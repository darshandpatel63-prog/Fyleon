# Accounts, billing and entitlements (G14, G15, G16, G19, G23)

## 1. Principles

- The app works **fully without an account**. An account exists only to carry a **subscription** across devices (G16).
- Firebase stores **account and billing records only**: email, user id, plan, payments, device list for the lease limit. **Never** screens, files, clipboard, keys, passwords, paired-device lists or session traffic.
- The client is never trusted for entitlements. A subscription is real only if the **server side** says so and signs it ([08](08-premium-lock-four-layer.md)).
- No card or UPI data touches our app or database; Razorpay's hosted checkout handles it.

## 2. Sign-in (Firebase Authentication)

| Method | Rules |
|---|---|
| Google account | Allowed; email already verified by Google |
| Email + password | **Email verification is mandatory** before any purchase, restore or lease. Strong password rule, rate limiting, "forgot password" flow |
| Anything else | Not offered (phone/SMS login needs Blaze and costs money) |
| Account deletion | In-app "Delete my account" erases profile and entitlements; payment records needed by tax law are kept as the law requires and the user is told. A public deletion-request page on the developer site is also needed for store policy |

Firebase **App Check** (Play Integrity on Android, App Attest on iOS) is enabled so only the genuine app can call our backend. Free; verify its current limits at build time.

## 3. Firestore data (minimal, free-tier friendly)

> **Round 6 correction:** the `users/{uid}/devices/{deviceId}` line below is **removed**. Firebase keeps **no device data**. See the final section of this file.

```
users/{uid}                       profile: email, createdAt, plan, planUntil, lang
users/{uid}/payments/{paymentId}  provider, providerPaymentId, orderId, subscriptionId,
                                  planId, amount, currency, status, createdAt, periodStart,
                                  periodEnd, invoiceNo, refundStatus
users/{uid}/devices/{deviceId}    name (profile name), platform, firstSeen, lastLease, leaseUntil
plans/{planId}                    owner-controlled: name, price, period, features, active
stats/daily/{yyyyMMdd}            aggregated counters only (see 09)
flags/…                           Remote Config holds switches; Firestore only for large lists
```

Security rules (summary): a user can **read** only their own `users/{uid}` tree; **no client can write** `plan`, `planUntil`, `payments` or `devices.leaseUntil`; only the server component writes them. `plans` readable by signed-in users, writable only by the owner account. Rules are tested with the emulator in CI.

## 4. Payment flow (Razorpay)

1. User taps a plan. App asks the **server component** to create a Razorpay order or subscription for that `uid` and `planId`; the **price comes from `plans/{planId}`**, never from the app.
2. Razorpay hosted checkout opens; the user pays.
3. Razorpay calls the **webhook** of the server component with the result. The component **verifies the signature**, checks amount, currency and plan, and writes `payments/{id}` and updates `plan` and `planUntil` in a transaction. It is **idempotent** (duplicate webhooks do nothing).
4. The app, signed in, gets the entitlement change and requests a **lease** ([08](08-premium-lock-four-layer.md)).
5. Renewals, failures, cancellations, refunds and chargebacks arrive as webhooks and update the same records; a refund or chargeback revokes the lease.

The user sees **Payment history**: date, plan, amount, status, transaction id, invoice number, receipt link, period. The owner sees the same data per user in Firebase (G15).

## 5. Store policy caveat (important)

Verified 2026-10-18 from news reports: Google Play requires Google Play billing for digital goods outside India; in India developers may use Play billing, **user choice billing** next to it, or consumption-only apps, and Play billing supports UPI Autopay. Apple requires its own in-app purchase on iOS.

| Distribution | Recommended payment |
|---|---|
| Google Play (India) | Razorpay **only if** enrolled in the allowed alternative billing path and the listing/policy rules are met; otherwise Play billing |
| Google Play (other countries) | Google Play billing |
| Direct APK, Windows, macOS, Linux | Razorpay |
| iOS | Apple in-app purchase |

Design: a `PaymentProvider` interface with **Razorpay**, **Google Play Billing** and **Apple IAP** implementations, all ending in the **same entitlement document**. Which one is shown depends on platform and region. Owner decision **D-14**. Policies change; verify at release.

## 6. Where the server component runs (free-tier reality)

Verified: the Firebase **Spark** plan **cannot deploy Cloud Functions**; **Blaze** keeps the same free quotas but needs a billing account (no charge within the free quota; budget alerts and spend caps advisable). Cloud Storage also needs Blaze since February 2026 (we do not use it).

| Option | Cost | Notes |
|---|---|---|
| A. Firebase Blaze with a low budget alert | Free within quota; card required | Simplest, one console |
| B. A small free serverless host for the webhook and lease signing, writing to Firestore | Free tier of that host (verify terms allow commercial use) | One more service to secure |
| C. No server (verify payments in the app) | Free | **Rejected**: anyone could fake a payment; breaks the lock |

Owner decision **D-15**. Whatever is chosen, the secrets (Razorpay key secret, webhook secret, lease signing key) live in the host's secret store, never in the repo or app.

## 7. Free-tier budget (design target)

Firestore free quota is roughly 1 GB storage, 50k reads and 20k writes a day (verified from several 2026 guides; recheck on the official page). Plan:

| Action | Reads/writes | Frequency |
|---|---|---|
| App start (signed in) | 1 read (`users/{uid}`) cached | Once a day max |
| Lease renewal | 1 function call, 1 write | Every 24 h per device |
| Plans screen | 1 read of `plans` (cached 24 h) | Rare |
| Payment history | 1 list read, paged | On open |
| Daily counters | 1 write per device per day (batched) | Daily |

Roughly 5 operations per user per day means thousands of daily users fit the free tier. Anything unauthenticated is cached or served through Remote Config (which is free and does not count against Firestore).

## 8. New-device sign-in (G16, G19)

Signing in on a new device creates `users/{uid}/devices/{deviceId}`, checks the **device limit of the plan**, and issues a lease **for that device only**, with an expiry. Offer two modes (owner decision): **lease renews while signed in** (default) or **one-time unlock until plan end with a timer**. In both, the lock closes by itself when the plan or lease expires. The owner never has permanent access to anyone's premium state.

## Round 3 update (2026-10-18): the server part is decided

Owner rule: **no card, no paid plan**. So the Firebase **Blaze** option (A) is **rejected** and option B becomes the chosen design: a tiny **Cloudflare Workers Free** service verifies Razorpay payments, creates orders and signs leases, and writes to Firestore on Spark. Details, free limits and the fail-safe behaviour are in [20](20-free-only-operating-plan.md). Decision D-15 is resolved; D-14 (which payment provider on which store) is still open.

## Round 4 update (2026-10-18)

The `users/{uid}/devices/{deviceId}` document now holds the **device profile card, public key, approval status, membership certificate, push token and coarse last-seen day** (see [21](21-account-device-profiles-auto-link-limits.md)). A profile is created at sign-in **whether or not a plan exists**. The plan is on `users/{uid}` and applies to **every approved device** through that device's own lease. Device limits per plan: 5, 11, 18, unlimited.

## Round 6 update (2026-10-18): final Firestore contents

```
users/{uid}                       email, createdAt, verified, banned, planId, planUntil, status
users/{uid}/payments/{paymentId}  transaction id, plan, amount, currency, status, dates, invoice no, refund status
plans/{planId}                    owner catalogue
stats/{period}                    premium counters computed from the two collections above
admin_audit/{id}                  owner actions
```

There is **no device, roster, key, token or usage data** in Firebase ([21](21-account-device-profiles-auto-link-limits.md), Round 6). Reads and writes fall because devices no longer write daily records; only sign-in, plan changes and payments touch Firestore.
