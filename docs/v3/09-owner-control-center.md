# Owner control centre (G21-G25)

The owner controls prices, plans, switches, notifications and sees graphs **from Firebase**, with no custom website (the app is not web). Two surfaces: the **Firebase console** and an **owner-only Admin screen inside the app**.

## 1. Who is the owner

One Firebase account (the owner's) has the admin role. In the app the **Admin screen appears only** for a signed-in account that carries an owner **custom claim** set once from the console (or the server component). It is hidden for everyone else and the server re-checks every admin action. Admin actions need a fresh biometric. Two-factor on the owner's Google and Firebase accounts is mandatory.

## 2. What the owner can control

| Area | Control | Mechanism |
|---|---|---|
| Plans and prices | Create/edit/disable plans; names, rupee prices, periods, feature lists, trial length, intro offers, promo codes | `plans/{planId}` documents plus Remote Config |
| New packs | Add a new plan without an app update | Same; the app renders plans from data |
| Premium master switch | `premium_enabled` | Remote Config |
| Ads | Master switch; per format; per placement; caps; per platform; house promotions | Remote Config |
| Feature flags | Turn any feature on/off remotely (kill switches for risky features) | Remote Config |
| Force update | `min_version`, `recommended_version`, message, store link | Remote Config |
| Maintenance / announcements | Banner or blocking notice with text in 3 languages | Remote Config |
| Notifications | Send general update messages to all apps, or a topic (language, platform, plan) | Firebase Cloud Messaging console or Admin screen |
| Users | Look up by email or uid; see plan, payments, devices; grant or extend a subscription; revoke; ban a device or account | Admin screen plus server component |
| Refunds and disputes | Mark refunded, revoke lease, add note | Server component |
| Themes and seasonal events | Enable a seasonal theme and dates | Remote Config |
| Limits | Free device cap, session cap, quality cap per plan | Remote Config |
| Lease settings | Lease length, offline grace, device limit per plan | Remote Config |
| Security | Rotate lease signing key, publish key list, kill switch for a vulnerable app version | Server component |
| Broadcast safety | "Disconnect-all advisory": ask clients to show a security notice (never an automatic disconnect of user sessions) | Remote Config plus notification |

All changes are **audited** (who, when, old value, new value) in `admin_audit/{id}`.

## 3. Graphs and numbers (free-tier friendly)

Per-user event tracking would break the privacy promise and the free tier. Instead the server component and the app write **aggregated daily counters**:

```
stats/daily/{yyyyMMdd}: newAccounts, activeAccounts, activeDevices,
  paidActive{free,premium,premiumPlus,ultra}, newSubs, renewals, cancels, refunds,
  grossRupees, adsShown{format}, adsClicked{format}, sessionsStarted, versionHistogram{...}
```

The in-app **Admin screen** draws: revenue by day/month, active subscribers by plan, churn, new vs returning, trial conversions, platform and version split, ad impressions per format, notification reach. It reads about 30-90 small documents per view, cached. Ad revenue in rupees is read in the AdMob console (linked to the same owner). The Firebase console remains available for raw data.

Optional later (owner decision D-17): Google Analytics for Firebase with consent, only if the owner wants funnels; default **off** to honour the privacy promise.

## 4. Extra controls added by the planner (G25)

| Control | Why |
|---|---|
| Promo and gift codes (percent, fixed, time-limited, single-use) | Marketing without code changes |
| Referral perk (optional) | Growth, owner-controlled |
| Scheduled changes | "Festival sale from date A to date B" |
| A/B pricing (percent of users) | Learn the best price without new builds |
| Staged feature rollout (percentage) | Safer launches |
| Emergency **premium pause** | Stops new purchases quickly if a billing bug appears |
| Grace and pro-rating rules | Fair handling of upgrades and downgrades |
| Abuse list | Block abusive accounts, lease farming |
| Support notes per user | Faster help |
| Crash and health summary (opt-in, redacted) | Fix problems early |
| Export of payments (CSV) for accounting | Tax and records |
| Backup of plan data | Disaster recovery |

## 5. Notifications

| Item | Plan |
|---|---|
| Channel | Firebase Cloud Messaging (free) |
| Targeting | All, topic (language, platform, plan, version), single user |
| Content | Title, body, optional deep link; shown only if the user allowed notifications |
| Safety | Messages never carry secrets; the app never performs actions from a notification without the user opening it; app verifies the deep link target before use |
| Respect | A "Do not disturb for updates" setting; frequency cap controlled by the owner |

## 6. Free-tier guardrails

Remote Config for everything read often; Firestore for per-user and plan data; counters batched daily; no listeners on large collections; indexes minimal; cache everywhere. A quota monitor in the Admin screen warns at 70% of daily reads and writes.

## 7. Disaster recovery

If the owner's account is locked or lost, the whole business side stops. Required: two-factor with backup codes stored offline, a second trusted owner account with limited rights, exported plan and payment backups, a documented recovery runbook (kept private, not in this public-by-mistake repo).

## 8. Acceptance

Owner changes a price and a new plan in the console; a fresh install shows it within a day (or on next fetch) with no update. A flag turns ads off for one placement. A notification reaches test devices. Non-owner accounts cannot read admin data or write plan data (rules tests). Admin actions create audit entries.

## Round 6 update (2026-10-18): narrower data, same controls

- **User lookup** shows email, plan, expiry and payments. It **does not show devices** (none are stored).
- **Graphs** use only account and premium data: subscribers per plan, new, renewals, cancellations, refunds, revenue, plans ending soon, accounts created. The earlier counters for active devices, versions, sessions and ad impressions are **removed**; ad numbers are read in the AdMob console and app versions in the store consoles.
- **No control for the device ceiling** exists here: the Ultra user decides from their own device ([21](21-account-device-profiles-auto-link-limits.md)). The `absolute_device_cap` idea is dropped.
- Limits per plan (5 / 11 / 18 / unlimited), prices, switches, notifications and the other controls above stay.
