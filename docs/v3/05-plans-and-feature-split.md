# Plans and feature split (G12, G13)

Three paid plans plus Free. **The owner sets names, prices, periods and the feature matrix from Firebase** ([09](09-owner-control-center.md)); this file is the starting proposal.

## Golden rules

1. **Security is never a paid feature.** Encryption, pairing safety, revocation, Disconnect, Panic, Security Health Check, audit log are free for everyone.
2. **Core use stays free**: connect, view, basic control, basic file transfer, clipboard text.
3. Paid features are convenience, scale and polish.
4. **The premium switch is OFF** until the whole app is complete and the owner turns it on (see section 5). Until then everyone has the Free plan with all non-premium features, and no plan screen appears.
5. Limits are product choices, not server costs, because user data and traffic do not pass through our servers.

## Proposed matrix

> **Superseded in part by the Round 4 matrix at the end of this file** (new device limits and a more generous Free plan). Kept for history.

| Area | Free (with ads) | Premium | Premium+ | Ultra Premium+ |
|---|---|---|---|---|
| Ads | All formats, capped | No banner, interstitial or app-open; rewarded optional | No ads | No ads |
| Devices in one network | 3 | 6 | 12 | 16+ |
| Simultaneous sessions | 1 | 2 | 4 | 8 |
| Max quality | 720p / 30 fps | 1080p / 60 | 1440p / 60 | 4K / 120 where hardware allows |
| Keyboard and mouse | Full keyboard, touchpad | + air mouse, macros | + software KVM across devices | All |
| Clipboard | Current + 10 items, 30 min | 50 items, pins, 24 h | 200 items, sync filters | Unlimited, rules |
| File transfer | Up to 500 MB per file | Unlimited size, queue, folders | + folder sync | + cross-device search |
| Internet access to home PC | Direct path only | + relay when available | + unattended access, Wake Proxy | + multi-hub, priority routing |
| App policy (per-app visibility) | Basic (3 apps) | 10 apps | Unlimited | Unlimited + schedules |
| Media | Camera snapshot | + screen record | + remote camera/mic, cast | + speaker multi-room, webcam mode |
| Phone desktop mode | - | - | Mirror tier | Full desktop tiers |
| Game controller | 1 layout, 2 profiles | 5 profiles, gyro aim | Unlimited profiles, sharing | + macros-free pro layouts, TV profiles |
| Guest sessions | - | 1 / day | Unlimited | Unlimited + audit |
| Themes and animations | 3 themes | All themes | + seasonal, key styles | + custom key styles, early themes |
| Notifications mirroring | - | - | Yes | Yes |
| Audit log export | - | - | Yes | Yes |
| Support | Community | Email | Priority email | Priority + early access |

## Billing periods (owner decides)

Monthly, 3 months, yearly, and optionally **lifetime** (careful: lifetime plus a lock that expires needs an explicit rule). Free trial lengths and introductory prices are Remote Config values.

## Paywall and UX

- Plan screen: three tilting 3D cards, one highlighted; clear "what you get"; price in rupees from Firebase; **restore purchase** button; link to payment history.
- Locked features show a small lock chip, never a blocking pop-up in the middle of a session.
- Rewarded ads can unlock a premium perk for a short time ([06](06-ads-admob-plan.md)).
- No dark patterns: cancel path is visible; renewal date and price always shown.

## 5. The OFF switch

| Layer | Switch | Default |
|---|---|---|
| Compile-time | `PREMIUM_COMPILED_IN` | true (code exists and is tested) |
| Remote | `premium_enabled` in Remote Config | **false** |
| Local safety | If Remote Config cannot be read, premium stays off | - |

While OFF: no plan screen, no price, no sign-in prompt for billing, no ad removal; all code and the lock exist but are not reachable from the UI. The owner flips `premium_enabled` after the "app complete" gate. This lets the full physical code be written and tested now (G13).

## Consumer-law reminders

Show price including tax where required, state the renewal terms, allow cancellation, honour refund rules, keep invoices in payment history. Verify India consumer and payment rules before launch (legal review, decision D-11).

---

## Round 4 matrix (2026-10-18) — use this one

Owner changes: device limits **5 / 11 / 18 / unlimited**, and the Free plan must be **good enough that people download and keep the app**. The Free plan now covers a normal household completely; paid plans add scale, automation and polish. **Security stays free** and **account auto-link is free on every plan** ([21](21-account-device-profiles-auto-link-limits.md)).

| Area | Free (with ads) | Premium | Premium+ | Ultra Premium+ |
|---|---|---|---|---|
| **Devices in the network** | **5** | **11** | **18** | **Unlimited** (tested 25+, safety ceiling 100) |
| Simultaneous sessions | 2 | 4 | 8 | 16 |
| Max quality | 1080p / 30 fps | 1080p / 60 | 1440p / 60 | 4K / 120 where hardware allows |
| Keyboard and mouse | Full keyboard, touchpad, **air mouse** | + macros, custom layouts | + software KVM across devices | All |
| Clipboard | Current + 20 items, 1 hour | 100 items, pins, 24 h | 300 items, rules | Unlimited, rules |
| File transfer | Up to **2 GB** per file, queue | Unlimited size, folders | + folder sync | + cross-device search |
| Internet access to a home PC | Direct path and your own hub | + Wake Proxy | + unattended access | + multi-hub routing |
| App policy (per-app visibility) | 5 apps | 20 apps | Unlimited | Unlimited + schedules |
| Media | Remote camera snapshot, speaker to one device, screen record up to 5 min | + unlimited recording, cast | + live remote camera and microphone | + webcam mode, multi-room speakers |
| Phone desktop mode | Mirror (tier A) | + window mode | + tier B virtual display | All tiers |
| Game controller | 2 layouts, 3 profiles, gyro off | 8 profiles, gyro | Unlimited, sharing | + TV profiles |
| Guest sessions | 1 per week | 1 per day | Unlimited | Unlimited + audit |
| Notification mirroring | 1 app | 5 apps | All apps | All apps |
| Themes and animations | 4 themes, standard animations | All themes | + seasonal, key styles | + custom key styles, early themes |
| Audit log | View on device | View on device | + export | + export |
| Ads | All formats, capped | No banner, interstitial or app-open; rewarded optional | None | None |
| Support | Community | Email | Priority email | Priority + early access |

Notes:

- Free keeps the things that make the app *feel* good on day one: air mouse, full keyboard, 2 sessions, 1080p, big files, 5 devices, account auto-link, game controller, all security.
- Every number is a **Remote Config value** the owner can change without an app update ([09](09-owner-control-center.md)).
- A plan change takes effect on the next lease renewal on each device ([08](08-premium-lock-four-layer.md)); downgrades pause (never delete) devices above the new limit.
- The premium switch is still **OFF** until the app is complete ([05 section 5](#5-the-off-switch)); until then every user effectively has Free plus no ads configured.

**Round 5 note:** the Ultra Premium+ "unlimited" safety ceiling is 100 by default and the user may raise it with permission ([22](22-all-systems-parity-plan.md) section 6). Lower plans cannot raise their limits.

**Round 6 note:** the Ultra plan shows **"25+ (Unlimited)"**; the permission step at the 101st device is handled on the user's own devices ([21](21-account-device-profiles-auto-link-limits.md)).


## Round 7 note (2026-10-29)

Two new features follow existing rows: **PC mouse and keyboard on the phone** (G56) sits with the *Keyboard and mouse* row (window mode with the Free keyboard and touchpad, cross-edge KVM with the KVM row); the **game keymap** (G57) sits with the *Game controller* row (same profile counts). Proposed only; premium stays OFF. See [27](27-pc-input-to-phone-and-game-keymap.md).
