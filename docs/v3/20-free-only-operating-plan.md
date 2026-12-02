# Free-only operating plan (round 3 decision)

Owner decision, 2026-10-18: build the **whole panel and app on free services**. Pay **no money for data storage** and add **no card to Firebase**. Tell the owner what is free and use only that.

## 1. What is free and will be used (checked 2026-10-18)

| Service | Used for | Free allowance (verify before launch) | Card needed? |
|---|---|---|---|
| Firebase **Spark** | Authentication (Google, email + password), Firestore, Remote Config, Cloud Messaging (notifications), App Check | Firestore about 1 GB, 50k reads and 20k writes per day. A product that passes its free quota is **switched off until the next day**, nothing is billed | No |
| **Cloudflare Workers Free** | The small server part: Razorpay webhook, order creation, lease signing, Play purchase check | 100,000 requests a day, 10 ms CPU per request; "no credit card required" | No |
| GitHub Free | Private repo, the zip-apply workflow, Releases | 2,000 Actions minutes a month, 500 MB artifact storage | No |
| Google AdMob | Ads on phones | Free, you earn money | No |
| Razorpay | Payments | No monthly fee is assumed; **a per-payment fee** is deducted; KYC needed. Verify the current fee | No card needed for the app |
| Microsoft Store | Windows store build | **Registration free** for individuals and companies; free MSIX signing | No |
| Flathub, Snap Store | Linux store builds | Free | No |
| Developer site (existing) | Privacy policy, terms, `app-ads.txt`, deletion page | Already hosted | No |

## 2. What is **not** free (cannot be avoided)

| Item | Cost | Needed for | Zero-budget way |
|---|---|---|---|
| Google Play developer account | **$25 one time**, paid by card | Putting the `.aab` on Google Play. A new **personal** account also needs a **closed test with 12 testers for 14 days** before production | Ship the **direct APK** first (free); add Play later |
| Apple Developer Program | **$99 a year** | iOS, macOS notarization, Mac App Store | Defer all Apple targets |
| Windows code-signing certificate | Paid | A signed direct installer | Use the **Store MSIX** (free signing) |
| Android developer verification | May need registration with ID and a small fee (verify) | Installing direct APKs on certified devices in the rolled-out regions | Register when it applies |
| Payment fees to Razorpay / Google | A share of each sale | Selling plans | Built into prices |

Because of these, the **first release set** under zero budget is: **Android APK (direct), Windows (Store or unsigned installer), Linux (all formats)**. `.aab` is produced from day one so uploading to Play needs only the $25 account later.

## 3. Why a server part is still required, and how it stays free

- **Firebase Spark cannot run Cloud Functions** (verified), and **Blaze needs a card**, so it is **not used**.
- Payments cannot be trusted if the app itself says "I paid". Someone must check the payment **with a secret the app does not have**. That is the only job of the **Cloudflare Worker**.
- This replaces option A and fixes option B in [07](07-accounts-billing-entitlements.md) as the **chosen** design (decision D-15 resolved).

### Worker design under the free limits

| Endpoint | Job | CPU/requests note |
|---|---|---|
| `POST /order` | Create a Razorpay order for `uid` + `planId`, price read from Firestore | Few calls per purchase |
| `POST /webhook/razorpay` | Verify the webhook signature, check amount and plan, write payment and entitlement to Firestore, idempotent | HMAC is cheap (well under 10 ms) |
| `POST /lease` | After App Check and Firebase sign-in checks, return a signed lease for one device | One call per device per day |
| `POST /play-verify` | Check a Google Play purchase token (if Play Billing is used) | Rare |

- To save CPU (10 ms cap), use a fast signature scheme (Ed25519) for leases and **cache the Google access token** for Firestore in the Worker's free key-value storage instead of signing a new token every time.
- If the free daily request limit is ever hit, the Worker stops answering until the next day. The app is built for that: leases last **24 hours** plus a **72-hour grace** ([08](08-premium-lock-four-layer.md)), so paying users keep working. Purchases made during an outage are completed from Razorpay's retry of the webhook.
- All secrets (Razorpay secret, webhook secret, lease signing key, Firebase service-account key) are **Worker encrypted secrets**, never in the repo or the app.
- The Worker code is kept in the **private repo** (TypeScript, tiny) and deployed by the owner; a deployment workflow is **not** added now (one-workflow rule).

## 4. What is dropped or changed because of free-only

| Item | Decision |
|---|---|
| Cloud Functions, Cloud Storage, phone-SMS login, Firebase Extensions, BigQuery | **Not used** |
| Google Analytics for Firebase | Off by default; the owner graphs come from small daily counters |
| A project-run relay server (R3 in [../v2/04](../v2/04-connectivity-offline-online.md)) | **Not offered**; internet access uses direct paths, the owner's home hub or the owner's own always-on device |
| Per-user cloud backups | None |
| Apple builds | Deferred until an Apple account is justified |

## 5. Cost watch (owner checklist)

1. Keep Firebase on **Spark**; never click "Upgrade".
2. Keep GitHub billing **spending limit = 0**.
3. Check Firestore usage weekly in the console; the in-app Admin screen shows a 70% warning.
4. Delete old Actions artifacts; build only when needed.
5. Do not enable paid Cloudflare plans; a Workers outage is acceptable for one day, a bill is not.

## 6. Honest risks of free-only

Free tiers can **change** their limits or terms; Spark stops a product at quota instead of scaling; Workers CPU is tight; no card means no automatic upgrade when the app grows. The design therefore caches heavily and fails safe. If the business grows, moving to a paid plan is a **later owner decision**, not a rewrite.

## Round 6 update (2026-10-18)

The Worker no longer counts devices and Firestore no longer receives device records, so free-tier usage drops sharply. The Worker's jobs are: create orders, verify payment webhooks, update plan and expiry, and sign per-device leases from a valid account and plan. See [21](21-account-device-profiles-auto-link-limits.md) (Round 6).

## Update 2026-11-18

Build workflow (D-45): manual only, Releases instead of Actions artifacts, no third-party actions, keep the Actions budget at $0. Prices checked 2026-11-18: Linux $0.006 and Windows $0.010 per minute from the included $12 a month; 500 MB artifact storage not used. Details: `docs/v3/34-build-workflow.md`.
